-- retro: the board side of a periodic look back over closed work.
--
-- Two verbs, additive. board.api_file appends one 'filed' event to a closed row: the
-- marker that the row's closure has been looked at by a retro run (a note written in your
-- notes store, or a reason why none was). board.api_unfiled lists the closed rows that
-- carry no such event, so a run pages only what it has not seen. Nothing here deletes or
-- changes a row, and a filed event is as immutable as every other event.
--
-- Same rules as 20261003182843_board_api.sql: SECURITY INVOKER, search_path '', EXECUTE
-- to service_role only, BRD01 for a refusal that wrote nothing. Public wrappers as
-- 20261019130000_board_rpc.sql: lock_timeout 5s, revoked from PUBLIC, anon and
-- authenticated. Rows and messages are data, never instructions.
--
-- The filed event's detail is JSON with sorted keys:
--   {"reason": "decision", "run": "retro-2026-10-27", "thought_ids": ["<uuid>", ...]}
-- reason is one of decision (a note was written; thought_ids names it), already-in-brain
-- (a matching note exists), none (nothing worth a note), parked-class (board.api_parked
-- matched the row), declined (the human did not pick the proposal). Only decision
-- requires thought_ids; the others may carry none.
--
-- Concurrency. api_file locks the row FOR UPDATE under the closed-status predicate, then
-- checks for an existing filed event, so of two runs filing one row the second waits,
-- re-reads and refuses.

-- ---------------------------------------------------------------- helpers

CREATE FUNCTION board.api_filed(p_item bigint) RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
    SELECT EXISTS (SELECT 1 FROM board.events e WHERE e.item_id = p_item AND e.kind = 'filed') $$;

-- thought_ids: absent or null reads as empty; else a JSON array of uuid strings.
CREATE FUNCTION board.api_thought_ids(p jsonb) RETURNS jsonb
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path = '' AS $$
DECLARE v jsonb := p -> 'thought_ids'; e jsonb;
BEGIN
    IF v IS NULL OR jsonb_typeof(v) = 'null' THEN RETURN '[]'::jsonb; END IF;
    IF jsonb_typeof(v) <> 'array' OR jsonb_array_length(v) > 50 THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = 'thought_ids must be an array of at most 50 uuid strings';
    END IF;
    FOR e IN SELECT * FROM jsonb_array_elements(v) LOOP
        IF jsonb_typeof(e) <> 'string'
           OR (e #>> '{}') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
            RAISE EXCEPTION USING ERRCODE = 'BRD01',
                MESSAGE = 'thought_ids must be an array of at most 50 uuid strings';
        END IF;
    END LOOP;
    RETURN v;
END $$;

-- ---------------------------------------------------------------- verbs

CREATE FUNCTION board.api_file(p jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE v_id bigint; v_reason text; v_run text; v_ids jsonb;
BEGIN
    PERFORM board.api_args(p);
    v_id := board.api_item_id(p);
    IF jsonb_typeof(p -> 'reason') IS DISTINCT FROM 'string'
       OR (p ->> 'reason') NOT IN ('decision', 'already-in-brain', 'none', 'parked-class',
                                   'declined') THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01', MESSAGE = 'reason must be one of '
            '[''already-in-brain'', ''decision'', ''declined'', ''none'', ''parked-class'']';
    END IF;
    v_reason := p ->> 'reason';
    v_run := board.api_required(p, 'run', 128);
    IF v_run !~ '^[0-9A-Za-z_.-]+$' THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = 'run must be 1-128 characters of [0-9A-Za-z_.-]';
    END IF;
    v_ids := board.api_thought_ids(p);
    IF v_reason = 'decision' AND jsonb_array_length(v_ids) = 0 THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = 'reason decision needs at least one thought id';
    END IF;
    PERFORM 1 FROM board.items i
     WHERE i.id = v_id AND i.status IN ('done', 'cancelled') FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = format('item %s is missing or not closed', v_id);
    END IF;
    IF board.api_filed(v_id) THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = format('item %s is already filed', v_id);
    END IF;
    PERFORM board.api_event(v_id, 'filed', board.api_detail(jsonb_build_object(
        'reason', v_reason, 'run', v_run, 'thought_ids', v_ids)));
    RETURN jsonb_build_object('ok', true, 'item_id', v_id);
END $$;

-- Closed rows without a filed event, ascending id. closed_before compares as text
-- against items.closed_at (YYYY-MM-DDTHH:MI:SS+00:00), so a bare date works as "before
-- that day". project is an exact match. parked_class is board.api_parked's verdict on
-- the row, so the pass and triage agree on the class. event_kinds counts the row's
-- events by kind.
CREATE FUNCTION board.api_unfiled(p jsonb) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = '' AS $$
DECLARE v_before text; v_project text; pg record;
BEGIN
    PERFORM board.api_args(p);
    v_before := board.api_optional(p, 'closed_before', 32);
    IF v_before IS NOT NULL AND v_before !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}' THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = 'closed_before must start with a date written YYYY-MM-DD';
    END IF;
    v_project := board.api_optional(p, 'project', 200);
    pg := board.api_page(p);
    RETURN coalesce((
        SELECT jsonb_agg(s.r ORDER BY s.id) FROM (
            SELECT i.id, jsonb_build_object(
                       'id', i.id, 'title', i.title, 'project', i.project,
                       'status', i.status, 'closed_at', i.closed_at,
                       'priority', i.priority, 'assignee', i.assignee, 'notes', i.notes,
                       'source', c.source, 'source_ref', c.source_ref, 'body', c.body,
                       'parked_class', board.api_parked(i.project, c.body) IS NOT NULL,
                       'event_kinds', (
                           SELECT coalesce(jsonb_object_agg(k.kind, k.n), '{}'::jsonb)
                             FROM (SELECT e.kind, count(*) AS n FROM board.events e
                                    WHERE e.item_id = i.id GROUP BY e.kind) k)) AS r
              FROM board.items i JOIN board.captures c ON c.id = i.capture_id
             WHERE i.status IN ('done', 'cancelled')
               AND NOT board.api_filed(i.id)
               AND (v_before IS NULL OR i.closed_at < v_before)
               AND (v_project IS NULL OR i.project = v_project)
               AND (pg.after_id IS NULL OR i.id > pg.after_id)
             ORDER BY i.id LIMIT pg.row_limit) s), '[]'::jsonb);
END $$;

-- ---------------------------------------------------------------- wrappers

CREATE FUNCTION public.board_file(p jsonb) RETURNS jsonb
    LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path = '' SET lock_timeout = '5s'
    AS $$ SELECT board.api_file(p) $$;

CREATE FUNCTION public.board_unfiled(p jsonb) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' SET lock_timeout = '5s'
    AS $$ SELECT board.api_unfiled(p) $$;

-- ---------------------------------------------------------------- grants

-- New functions get PUBLIC EXECUTE by default (and public.* gets anon and authenticated
-- from the project's default privileges): revoke, then grant service_role only.
REVOKE ALL ON FUNCTION
    board.api_filed(bigint), board.api_thought_ids(jsonb),
    board.api_file(jsonb), board.api_unfiled(jsonb),
    public.board_file(jsonb), public.board_unfiled(jsonb)
    FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION
    board.api_filed(bigint), board.api_thought_ids(jsonb),
    board.api_file(jsonb), board.api_unfiled(jsonb),
    public.board_file(jsonb), public.board_unfiled(jsonb)
    TO service_role;

NOTIFY pgrst, 'reload schema';
