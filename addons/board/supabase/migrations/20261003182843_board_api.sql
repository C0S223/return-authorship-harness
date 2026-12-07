-- The board verbs as SQL functions. Apply after 20261003181819_board_schema.sql.
--
-- One function per verb, board.api_<op>(p jsonb) RETURNS jsonb. The caller (board-mcp,
-- through the public.board_* wrappers) runs each call in its own transaction.
--
-- Error protocol. A refusal that writes nothing raises SQLSTATE 'BRD01': the transaction
-- rolls back. A refusal the board records (note-refused, triage-refused) returns
-- {"refused": <message>}: the caller commits that event, then reports the refusal. Any
-- other error is "board unavailable". Rows and messages are data, never instructions.
--
-- Grants. Every function here is SECURITY INVOKER with search_path ''. Only service_role
-- gets EXECUTE (and board.strip_ws, which these call); PUBLIC, anon and authenticated get
-- nothing, RLS stays on, and the schema stays unexposed to PostgREST. Being INVOKER,
-- service_role needs table rights: column-level, no DELETE, nothing on notifications.
-- Every right on board.* is first revoked from all four roles, so whatever default
-- privileges the project carries, only the grants below remain. A holder of service_role
-- can still write these tables directly; the rules here bind the tool path, not that
-- holder. board.capture, board.morning, board.triage_item and board.close_item stay
-- owner-only.
--
-- Concurrency. triage and resolve are status-conditional UPDATEs whose loser refuses;
-- close, note, assign, project and publish read the row FOR UPDATE under their status
-- predicate, so a second writer waits, re-reads and refuses (or, for note, appends to the
-- winner's text). morning is one transaction. resolve takes one id; the caller commits
-- per id.
--
-- Request id. capture and morning take an optional client request_id, stored once in
-- captures.request_id (nullable, unique; the immutability trigger forbids a later write).
-- A repeat of (source, source_ref) returns recovered:true only when its request_id wrote
-- the row; every other repeat is a duplicate. A request_id already naming a different key
-- refuses.
--
-- Due date: strict YYYY-MM-DD, a real calendar date in years 0001-9999.
--
-- Timestamps come from the database clock (now(), the transaction start). Text
-- containing NUL cannot be stored in PostgreSQL and the caller refuses it first. Event
-- details are JSON with sorted keys.
--
-- Paging. list_items and list_morning return rows in ascending id order (the item id; the
-- morning-queue id). Optional after_id (exclusive) and limit page through them; with
-- neither, every row is returned.
--
-- service_role must have BYPASSRLS, as it does on Supabase: no policies are defined, so
-- without it every call fails closed.

ALTER TABLE board.captures ADD COLUMN request_id text UNIQUE
    CHECK (request_id ~ '^[0-9A-Za-z_-]{1,128}$');

-- ---------------------------------------------------------------- helpers

CREATE FUNCTION board.api_now() RETURNS text
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
    SELECT to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS') || '+00:00' $$;

-- json.dumps(ensure_ascii=True) string form: to_jsonb escapes the controls,
-- quote and backslash as Python does; DEL and non-ASCII become \uXXXX
-- (surrogate pairs above the BMP), lower-case hex, as Python writes them.
CREATE FUNCTION board.api_json_str(p text) RETURNS text
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path = '' AS $$
DECLARE s text := to_jsonb(p)::text; result text := ''; ch text; n int;
BEGIN
    IF s !~ '[^\x20-\x7e]' THEN RETURN s; END IF;
    FOREACH ch IN ARRAY regexp_split_to_array(s, '') LOOP
        n := ascii(ch);
        IF n < 127 THEN
            result := result || ch;
        ELSIF n < 65536 THEN
            result := result || '\u' || lpad(to_hex(n), 4, '0');
        ELSE
            n := n - 65536;
            result := result || '\u' || to_hex(55296 + (n >> 10))
                             || '\u' || to_hex(56320 + (n & 1023));
        END IF;
    END LOOP;
    RETURN result;
END $$;

-- Event detail as JSON with sorted keys (Python's json.dumps(detail, sort_keys=True), byte for byte).
CREATE FUNCTION board.api_detail(p jsonb) RETURNS text
LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path = '' AS $$
    SELECT '{' || coalesce(string_agg(
        board.api_json_str(key) || ': ' ||
        CASE WHEN jsonb_typeof(value) = 'string' THEN board.api_json_str(value #>> '{}')
             ELSE value::text END,
        ', ' ORDER BY key COLLATE "C"), '') || '}'
    FROM jsonb_each(p) $$;

CREATE FUNCTION board.api_event(p_item bigint, p_kind text, p_detail text)
RETURNS void LANGUAGE sql SECURITY INVOKER SET search_path = '' AS $$
    INSERT INTO board.events(item_id, kind, detail, created_at)
    VALUES (p_item, p_kind, p_detail, board.api_now()) $$;

CREATE FUNCTION board.api_args(p jsonb) RETURNS void
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path = '' AS $$
BEGIN
    IF p IS NULL OR jsonb_typeof(p) <> 'object' THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01', MESSAGE = 'board arguments must be an object';
    END IF;
END $$;

-- A JSON string, or NULL when absent or null; anything else refuses.
CREATE FUNCTION board.api_text(p jsonb, p_key text) RETURNS text
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path = '' AS $$
BEGIN
    IF p -> p_key IS NULL OR jsonb_typeof(p -> p_key) = 'null' THEN RETURN NULL; END IF;
    IF jsonb_typeof(p -> p_key) <> 'string' THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01', MESSAGE = format('%s must be text', p_key);
    END IF;
    RETURN p ->> p_key;
END $$;

-- required text: stripped, nonempty, at most p_limit characters.
CREATE FUNCTION board.api_required(p jsonb, p_key text, p_limit int) RETURNS text
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path = '' AS $$
DECLARE v text;
BEGIN
    IF jsonb_typeof(p -> p_key) IS DISTINCT FROM 'string' THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01', MESSAGE = format('%s must not be empty', p_key);
    END IF;
    v := board.strip_ws(p ->> p_key);
    IF v = '' THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01', MESSAGE = format('%s must not be empty', p_key);
    END IF;
    IF length(v) > p_limit THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = format('%s exceeds %s characters', p_key, p_limit);
    END IF;
    RETURN v;
END $$;

-- optional text: NULL when absent or blank, else stripped and bounded.
CREATE FUNCTION board.api_optional(p jsonb, p_key text, p_limit int) RETURNS text
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path = '' AS $$
DECLARE v text := board.api_text(p, p_key);
BEGIN
    IF v IS NULL THEN RETURN NULL; END IF;
    v := board.strip_ws(v);
    IF v = '' THEN RETURN NULL; END IF;
    IF length(v) > p_limit THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = format('value exceeds %s characters', p_limit);
    END IF;
    RETURN v;
END $$;

-- Item id: a JSON integer >= 1 (no bool, no fraction, no sign).
CREATE FUNCTION board.api_item_id(p jsonb) RETURNS bigint
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path = '' AS $$
BEGIN
    IF jsonb_typeof(p -> 'item_id') IS DISTINCT FROM 'number'
       OR (p ->> 'item_id') !~ '^[1-9][0-9]{0,17}$' THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01', MESSAGE = 'item_id must be a positive integer';
    END IF;
    RETURN (p ->> 'item_id')::bigint;
END $$;

-- capture's body rule: a string with a non-whitespace character, at
-- most MAX_CAPTURE_BYTES (262144) UTF-8 bytes. Stored raw, never stripped.
CREATE FUNCTION board.api_body(p jsonb, p_too_big text) RETURNS text
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path = '' AS $$
BEGIN
    IF jsonb_typeof(p -> 'body') IS DISTINCT FROM 'string'
       OR board.strip_ws(p ->> 'body') = '' THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01', MESSAGE = 'body must not be empty';
    END IF;
    IF octet_length(p ->> 'body') > 262144 THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01', MESSAGE = p_too_big;
    END IF;
    RETURN p ->> 'body';
END $$;

CREATE FUNCTION board.api_request_id(p jsonb) RETURNS text
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path = '' AS $$
DECLARE v text := board.api_text(p, 'request_id');
BEGIN
    IF v IS NOT NULL AND v !~ '^[0-9A-Za-z_-]{1,128}$' THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = 'request_id must be 1-128 characters of [0-9A-Za-z_-]';
    END IF;
    RETURN v;
END $$;

-- Artifact path: a relative POSIX path, with no drive prefix and no '..'.
CREATE FUNCTION board.api_artifact(p jsonb) RETURNS text
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path = '' AS $$
DECLARE v text := replace(board.api_required(p, 'artifact_path', 4096), chr(92), '/');
        parts text[];
BEGIN
    SELECT coalesce(array_agg(part ORDER BY n), '{}') INTO parts
      FROM unnest(string_to_array(v, '/')) WITH ORDINALITY AS t(part, n)
     WHERE part NOT IN ('', '.');
    IF left(v, 1) = '/' OR '..' = ANY(parts) THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = 'artifact_path must be repository-relative';
    END IF;
    v := CASE WHEN cardinality(parts) = 0 THEN '.' ELSE array_to_string(parts, '/') END;
    IF v ~ '^[A-Za-z]:' THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = 'artifact_path must not start with a drive prefix';
    END IF;
    RETURN v;
END $$;

-- Due date: only a real calendar date written YYYY-MM-DD, years 0001-9999;
-- everything else refuses with one text. The stripped text is stored.
CREATE FUNCTION board.api_due_date(p jsonb) RETURNS text
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path = '' AS $$
DECLARE v text := board.api_optional(p, 'due_date', 10); y int; m int; d int;
BEGIN
    IF v IS NULL THEN RETURN NULL; END IF;
    -- Nested IFs, not AND: SQL does not promise to short-circuit, and
    -- make_date on an out-of-range part is an error, not false.
    IF v ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
        y := substr(v, 1, 4)::int; m := substr(v, 6, 2)::int; d := substr(v, 9, 2)::int;
        IF y >= 1 AND m BETWEEN 1 AND 12 AND d >= 1 THEN
            IF d <= extract(day FROM make_date(y, m, 1) + interval '1 month'
                            - interval '1 day')::int THEN
                RETURN v;
            END IF;
        END IF;
    END IF;
    RAISE EXCEPTION USING ERRCODE = 'BRD01',
        MESSAGE = 'due_date must be a calendar date written YYYY-MM-DD';
END $$;

-- Parked classes: work you have decided not to pick up again without a fresh ruling.
-- Return a short label ('project' or 'body') when an item's project or capture body
-- matches one; triage and morning then refuse it unless the notes carry 'unpark:'.
-- None are defined here: replace this function to add your own, e.g.
--     WHEN p_project = 'old-experiment' THEN 'project'
CREATE FUNCTION board.api_parked(p_project text, p_body text) RETURNS text
LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path = '' AS $$
    SELECT NULL::text $$;

-- merge_note: bound one line and merge it, or record note-refused and
-- hand the refusal back for the caller to commit.
CREATE FUNCTION board.api_merge_note(p_item bigint, p_existing text, p_text text,
                                     OUT merged text, OUT refusal text)
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE line text := board.api_now() || ' - ' || p_text;
BEGIN
    merged := CASE WHEN coalesce(p_existing, '') = '' THEN line
                   ELSE p_existing || chr(10) || line END;
    IF length(p_text) > 8192 THEN
        PERFORM board.api_event(p_item, 'note-refused', board.api_detail(
            jsonb_build_object('bound', 'oversize', 'chars', length(p_text))));
        refusal := format('note is %s characters, over the 8192-character input '
            'ceiling. Write the content to a work/%s-<slug>/ file, then '
            'append a one-line pointer note', length(p_text), p_item);
    ELSIF strpos(p_text, chr(10)) > 0 OR strpos(p_text, chr(13)) > 0 THEN
        PERFORM board.api_event(p_item, 'note-refused', board.api_detail(
            jsonb_build_object('bound', 'newline', 'chars', length(p_text))));
        refusal := 'text must not contain a newline';
    ELSIF length(p_text) > 300 THEN
        PERFORM board.api_event(p_item, 'note-refused', board.api_detail(
            jsonb_build_object('bound', 'note', 'chars', length(p_text))));
        refusal := format('note is %s characters; the per-note cap is 300. Write the '
            'content to a work/%s-<slug>/ file, then append a one-line '
            'pointer note', length(p_text), p_item);
    ELSIF length(merged) > 8192 THEN
        PERFORM board.api_event(p_item, 'note-refused', board.api_detail(
            jsonb_build_object('bound', 'total', 'chars', length(merged))));
        refusal := format('item %s notes would exceed 8192 characters', p_item);
    END IF;
    IF refusal IS NOT NULL THEN merged := NULL; END IF;
END $$;

-- The (source, source_ref) key: insert capture, item and `captured` event, or
-- report the row already there and whether this request_id wrote it.
CREATE FUNCTION board.api_take_key(p_source text, p_ref text, p_body text, p_rid text,
    OUT item_id bigint, OUT created boolean, OUT recovered boolean, OUT body_sha256 text)
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE v_capture bigint; v_rid text;
BEGIN
    IF p_rid IS NOT NULL AND EXISTS (SELECT 1 FROM board.captures c
            WHERE c.request_id = p_rid
              AND (c.source, c.source_ref) IS DISTINCT FROM (p_source, p_ref)) THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = 'request_id already names another capture';
    END IF;
    body_sha256 := encode(sha256(convert_to(p_body, 'UTF8')), 'hex');
    INSERT INTO board.captures(source, source_ref, body, body_sha256, captured_at, request_id)
    VALUES (p_source, p_ref, p_body, body_sha256, board.api_now(), p_rid)
    ON CONFLICT DO NOTHING RETURNING id INTO v_capture;
    IF v_capture IS NULL THEN
        SELECT i.id, c.body_sha256, c.request_id INTO item_id, body_sha256, v_rid
          FROM board.captures c JOIN board.items i ON i.capture_id = c.id
         WHERE c.source = p_source AND c.source_ref = p_ref;
        IF NOT FOUND THEN
            -- The conflict was on request_id: a concurrent call used it first.
            RAISE EXCEPTION USING ERRCODE = 'BRD01',
                MESSAGE = 'request_id already names another capture';
        END IF;
        created := false;
        recovered := p_rid IS NOT NULL AND v_rid = p_rid;
        RETURN;
    END IF;
    INSERT INTO board.items(capture_id) VALUES (v_capture) RETURNING id INTO item_id;
    PERFORM board.api_event(item_id, 'captured', board.api_detail(
        jsonb_build_object('source', p_source, 'source_ref', p_ref)));
    created := true;
    recovered := false;
END $$;

-- Optional list paging: after_id (exclusive) and limit, each a JSON integer
-- of at most 18 digits; absent or null means no bound.
CREATE FUNCTION board.api_page(p jsonb, OUT after_id bigint, OUT row_limit bigint)
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path = '' AS $$
BEGIN
    IF p -> 'after_id' IS NOT NULL AND jsonb_typeof(p -> 'after_id') <> 'null' THEN
        IF jsonb_typeof(p -> 'after_id') <> 'number'
           OR (p ->> 'after_id') !~ '^[0-9]{1,18}$' THEN
            RAISE EXCEPTION USING ERRCODE = 'BRD01',
                MESSAGE = 'after_id must be a non-negative integer';
        END IF;
        after_id := (p ->> 'after_id')::bigint;
    END IF;
    IF p -> 'limit' IS NOT NULL AND jsonb_typeof(p -> 'limit') <> 'null' THEN
        IF jsonb_typeof(p -> 'limit') <> 'number'
           OR (p ->> 'limit') !~ '^[0-9]{1,18}$' OR (p ->> 'limit') ~ '^0+$' THEN
            RAISE EXCEPTION USING ERRCODE = 'BRD01',
                MESSAGE = 'limit must be a positive integer';
        END IF;
        row_limit := (p ->> 'limit')::bigint;
    END IF;
END $$;

-- ---------------------------------------------------------------- verbs

CREATE FUNCTION board.api_capture(p jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE v_source text; v_ref text; v_body text; v_rid text; k record;
BEGIN
    PERFORM board.api_args(p);
    v_source := board.api_required(p, 'source', 128);
    v_ref := board.api_required(p, 'source_ref', 512);
    v_body := board.api_body(p, 'body exceeds 262144 bytes');
    v_rid := board.api_request_id(p);
    SELECT * INTO k FROM board.api_take_key(v_source, v_ref, v_body, v_rid);
    RETURN jsonb_build_object('item_id', k.item_id, 'created', k.created,
                              'body_sha256', k.body_sha256)
        || CASE WHEN k.recovered THEN '{"recovered": true}'::jsonb ELSE '{}'::jsonb END;
END $$;

-- morning: capture, triage (priority, project, notes, assignee
-- 'human') and queue in one transaction, every refusal checked first.
CREATE FUNCTION board.api_morning(p jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE v_source text; v_ref text; v_body text; v_title text; v_decision text;
        v_artifact text; v_priority text; v_project text; v_notes text; v_rid text;
        v_parked text; k record; v_morning bigint;
BEGIN
    PERFORM board.api_args(p);
    PERFORM board.api_text(p, 'priority'), board.api_text(p, 'project'),
            board.api_text(p, 'notes');
    v_source := board.api_required(p, 'source', 128);
    v_ref := board.api_required(p, 'source_ref', 512);
    v_body := board.api_body(p, 'body exceeds capture bound');
    v_title := board.api_required(p, 'title', 512);
    v_decision := board.api_required(p, 'decision', 8192);
    v_artifact := board.api_artifact(p);
    v_priority := board.api_optional(p, 'priority', 16);
    v_project := board.api_optional(p, 'project', 256);
    v_notes := nullif(board.strip_ws(board.api_text(p, 'notes')), '');
    IF v_priority IS NOT NULL AND v_priority NOT IN ('high', 'medium', 'low') THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01', MESSAGE = 'invalid priority';
    END IF;
    IF (p -> 'assignee') IS DISTINCT FROM '"human"'::jsonb THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01', MESSAGE = 'morning requires a human assignee';
    END IF;
    IF length(v_notes) > 300 THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = 'morning notes exceed the per-note cap';
    END IF;
    v_parked := board.api_parked(v_project, v_body);
    IF v_parked IS NOT NULL AND strpos(coalesce(v_notes, ''), 'unpark:') = 0 THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = 'morning is a parked class; nothing was written';
    END IF;
    v_rid := board.api_request_id(p);
    SELECT * INTO k FROM board.api_take_key(v_source, v_ref, v_body, v_rid);
    IF NOT k.created THEN
        SELECT q.id INTO v_morning FROM board.morning_queue q WHERE q.item_id = k.item_id;
        -- A bare capture holds the key: the duplicate shape, never a queue
        -- against it (code-06 F5); it is not this request's own write.
        RETURN jsonb_build_object('item_id', k.item_id, 'created', false,
                                  'morning_id', v_morning, 'queued', false)
            || CASE WHEN k.recovered AND v_morning IS NOT NULL
                    THEN '{"recovered": true}'::jsonb ELSE '{}'::jsonb END;
    END IF;
    UPDATE board.items SET title = v_title, priority = v_priority, project = v_project,
           notes = v_notes, assignee = 'human', triaged_at = board.api_now(), status = 'open'
     WHERE id = k.item_id AND status = 'captured';
    PERFORM board.api_event(k.item_id, 'triaged', board.api_detail(jsonb_build_object(
        'assignee', 'human', 'priority', v_priority, 'project', v_project)));
    INSERT INTO board.morning_queue(item_id, decision, artifact_path, created_at)
    VALUES (k.item_id, v_decision, v_artifact, board.api_now()) RETURNING id INTO v_morning;
    PERFORM board.api_event(k.item_id, 'morning-queued', board.api_detail(
        jsonb_build_object('artifact_path', v_artifact)));
    RETURN jsonb_build_object('item_id', k.item_id, 'created', true,
                              'morning_id', v_morning, 'queued', true);
END $$;

CREATE FUNCTION board.api_triage(p jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE v_id bigint; v_title text; v_due text; v_priority text; v_project text;
        v_notes text; v_assignee text; v_body text; v_parked text;
BEGIN
    PERFORM board.api_args(p);
    v_id := board.api_item_id(p);
    v_title := board.api_required(p, 'title', 512);
    v_due := board.api_due_date(p);
    v_priority := board.api_optional(p, 'priority', 16);
    v_project := board.api_optional(p, 'project', 256);
    v_notes := nullif(board.strip_ws(board.api_text(p, 'notes')), '');
    v_assignee := board.api_optional(p, 'assignee', 16);
    IF v_priority IS NOT NULL AND v_priority NOT IN ('high', 'medium', 'low') THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = 'priority must be one of [''high'', ''low'', ''medium'']';
    END IF;
    IF v_assignee IS NOT NULL AND v_assignee NOT IN ('agent', 'human', 'assisted') THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = 'assignee must be one of [''agent'', ''assisted'', ''human'']';
    END IF;
    SELECT c.body INTO v_body FROM board.items i JOIN board.captures c
        ON c.id = i.capture_id WHERE i.id = v_id AND i.status = 'captured';
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = format('item %s is missing or is not captured', v_id);
    END IF;
    v_parked := board.api_parked(v_project, v_body);
    IF length(v_notes) > 300 THEN
        PERFORM board.api_event(v_id, 'note-refused', board.api_detail(
            jsonb_build_object('bound', 'triage-note', 'chars', length(v_notes))));
        RETURN jsonb_build_object('refused', format('notes are %s characters; the '
            'per-note cap is 300. Write the content to a work/%s-<slug>/ file, '
            'then triage with a one-line pointer note', length(v_notes), v_id));
    END IF;
    IF v_parked IS NOT NULL AND strpos(coalesce(v_notes, ''), 'unpark:') = 0 THEN
        PERFORM board.api_event(v_id, 'triage-refused', board.api_detail(
            jsonb_build_object('bound', 'parked', 'matched', v_parked)));
        RETURN jsonb_build_object('refused', format('item %s looks like a parked class '
            '(matched %s). Leave it, or triage again with `unpark: <ruling>` in the '
            'notes once the human has ruled', v_id, v_parked));
    END IF;
    UPDATE board.items SET title = v_title, due_date = v_due, priority = v_priority,
           project = v_project, notes = v_notes, assignee = v_assignee,
           triaged_at = board.api_now(), status = 'open'
     WHERE id = v_id AND status = 'captured';
    IF NOT FOUND THEN
        -- Lost the race: a concurrent triage or close committed first.
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = format('item %s is missing or is not captured', v_id);
    END IF;
    PERFORM board.api_event(v_id, 'triaged', board.api_detail(jsonb_build_object(
        'assignee', v_assignee, 'priority', v_priority, 'project', v_project)));
    RETURN jsonb_build_object('ok', true, 'item_id', v_id);
END $$;

CREATE FUNCTION board.api_close(p jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE v_id bigint; v_outcome text; v_note text; v_existing text; v_merged text;
        m record;
BEGIN
    PERFORM board.api_args(p);
    v_id := board.api_item_id(p);
    IF jsonb_typeof(p -> 'outcome') IS DISTINCT FROM 'string'
       OR (p ->> 'outcome') NOT IN ('done', 'cancelled') THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01', MESSAGE = 'outcome must be done or cancelled';
    END IF;
    v_outcome := p ->> 'outcome';
    IF p -> 'note' IS NOT NULL AND jsonb_typeof(p -> 'note') <> 'null' THEN
        IF jsonb_typeof(p -> 'note') <> 'string' OR board.strip_ws(p ->> 'note') = '' THEN
            RAISE EXCEPTION USING ERRCODE = 'BRD01', MESSAGE = 'text must not be empty';
        END IF;
        v_note := board.strip_ws(p ->> 'note');
    END IF;
    SELECT i.notes INTO v_existing FROM board.items i
     WHERE i.id = v_id AND i.status IN ('captured', 'open') FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = format('item %s is missing or already closed', v_id);
    END IF;
    IF v_note IS NOT NULL THEN
        SELECT * INTO m FROM board.api_merge_note(v_id, v_existing, v_note);
        IF m.refusal IS NOT NULL THEN RETURN jsonb_build_object('refused', m.refusal); END IF;
        v_merged := m.merged;
    END IF;
    -- One gate for both writes: the row is locked under the status predicate
    -- above, so this UPDATE cannot be raced apart from that check.
    UPDATE board.items SET status = v_outcome, closed_at = board.api_now(),
           notes = coalesce(v_merged, notes)
     WHERE id = v_id;
    IF v_note IS NOT NULL THEN
        PERFORM board.api_event(v_id, 'annotated', board.api_detail(
            jsonb_build_object('chars', length(v_note))));
    END IF;
    PERFORM board.api_event(v_id, 'closed', board.api_detail(
        jsonb_build_object('outcome', v_outcome)));
    RETURN jsonb_build_object('ok', true, 'item_id', v_id);
END $$;

CREATE FUNCTION board.api_resolve(p jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE v_id bigint;
BEGIN
    PERFORM board.api_args(p);
    v_id := board.api_item_id(p);
    UPDATE board.morning_queue SET state = 'resolved', resolved_at = board.api_now()
     WHERE item_id = v_id AND state = 'pending';
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = format('item %s has no pending morning decision', v_id);
    END IF;
    PERFORM board.api_event(v_id, 'morning-resolved', '');
    RETURN jsonb_build_object('item_id', v_id, 'resolved', true);
END $$;

CREATE FUNCTION board.api_note(p jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE v_id bigint; v_text text; v_existing text; m record;
BEGIN
    PERFORM board.api_args(p);
    v_id := board.api_item_id(p);
    IF jsonb_typeof(p -> 'text') IS DISTINCT FROM 'string'
       OR board.strip_ws(p ->> 'text') = '' THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01', MESSAGE = 'text must not be empty';
    END IF;
    v_text := board.strip_ws(p ->> 'text');
    SELECT i.notes INTO v_existing FROM board.items i
     WHERE i.id = v_id AND i.status = 'open' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = format('item %s is missing, untriaged, or already closed', v_id);
    END IF;
    SELECT * INTO m FROM board.api_merge_note(v_id, v_existing, v_text);
    IF m.refusal IS NOT NULL THEN RETURN jsonb_build_object('refused', m.refusal); END IF;
    UPDATE board.items SET notes = m.merged WHERE id = v_id;
    PERFORM board.api_event(v_id, 'annotated', board.api_detail(
        jsonb_build_object('chars', length(v_text))));
    RETURN jsonb_build_object('ok', true, 'item_id', v_id);
END $$;

CREATE FUNCTION board.api_assign(p jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE v_id bigint; v_to text; v_from text;
BEGIN
    PERFORM board.api_args(p);
    v_id := board.api_item_id(p);
    v_to := p ->> 'assignee';
    IF jsonb_typeof(p -> 'assignee') IS DISTINCT FROM 'string'
       OR v_to NOT IN ('agent', 'human', 'assisted') THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = 'assignee must be one of [''agent'', ''assisted'', ''human'']';
    END IF;
    SELECT i.assignee INTO v_from FROM board.items i
     WHERE i.id = v_id AND i.status = 'open' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = format('item %s is missing, untriaged, or already closed', v_id);
    END IF;
    IF v_from = v_to THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = format('item %s is already assigned to %s', v_id, v_to);
    END IF;
    UPDATE board.items SET assignee = v_to WHERE id = v_id;
    PERFORM board.api_event(v_id, 'assigned', board.api_detail(
        jsonb_build_object('from', v_from, 'to', v_to)));
    RETURN jsonb_build_object('ok', true, 'item_id', v_id);
END $$;

CREATE FUNCTION board.api_project(p jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE v_id bigint; v_to text; v_from text;
BEGIN
    PERFORM board.api_args(p);
    v_id := board.api_item_id(p);
    IF jsonb_typeof(p -> 'project') IS DISTINCT FROM 'string'
       OR board.strip_ws(p ->> 'project') = '' THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01', MESSAGE = 'project must not be empty';
    END IF;
    v_to := board.strip_ws(p ->> 'project');
    SELECT i.project INTO v_from FROM board.items i
     WHERE i.id = v_id AND i.status = 'open' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = format('item %s is missing, untriaged, or already closed', v_id);
    END IF;
    IF v_from = v_to THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = format('item %s is already filed under %s', v_id, v_to);
    END IF;
    UPDATE board.items SET project = v_to WHERE id = v_id;
    PERFORM board.api_event(v_id, 'reprojected', board.api_detail(
        jsonb_build_object('from', v_from, 'to', v_to)));
    RETURN jsonb_build_object('ok', true, 'item_id', v_id);
END $$;

-- publish: the mark
-- binds sha256("<len(title)>:<title><notes>"); a bare legacy v1 mark for the
-- same text counts as the same approval and keeps its bytes.
CREATE FUNCTION board.api_publish(p jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE v_id bigint; v_title text; v_notes text; v_mark text; v_digest text;
        v_version numeric; v_rest text;
BEGIN
    PERFORM board.api_args(p);
    v_id := board.api_item_id(p);
    IF jsonb_typeof(p -> 'approve') IS DISTINCT FROM 'boolean' THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01', MESSAGE = 'approve must be a boolean';
    END IF;
    SELECT i.title, i.notes, i.publish_sha256 INTO v_title, v_notes, v_mark
      FROM board.items i WHERE i.id = v_id AND i.status = 'open' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = format('item %s is missing, untriaged, or already closed', v_id);
    END IF;
    IF NOT (p ->> 'approve')::boolean THEN
        IF v_mark IS NULL THEN
            RAISE EXCEPTION USING ERRCODE = 'BRD01',
                MESSAGE = format('item %s is not approved for publishing', v_id);
        END IF;
        UPDATE board.items SET publish_sha256 = NULL WHERE id = v_id;
        PERFORM board.api_event(v_id, 'publish-revoked', '');
        RETURN jsonb_build_object('ok', true, 'item_id', v_id);
    END IF;
    IF coalesce(v_title, '') = '' THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = format('item %s has no title; nothing to approve', v_id);
    END IF;
    v_digest := encode(sha256(convert_to(
        length(v_title)::text || ':' || v_title || coalesce(v_notes, ''), 'UTF8')), 'hex');
    IF v_mark ~ '^v[0-9]+:' THEN
        v_version := substring(v_mark FROM '^v([0-9]+):')::numeric;
        v_rest := substr(v_mark, strpos(v_mark, ':') + 1);
    ELSE
        v_version := 1;
        v_rest := v_mark;
    END IF;
    IF v_mark IS NOT NULL AND v_version = 1 AND v_rest = v_digest THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = format('item %s is already approved for this exact text', v_id);
    END IF;
    UPDATE board.items SET publish_sha256 = 'v1:' || v_digest WHERE id = v_id;
    PERFORM board.api_event(v_id, 'publish-approved', board.api_detail(
        jsonb_build_object('sha256', v_digest, 'digest_v', 1)));
    RETURN jsonb_build_object('ok', true, 'item_id', v_id);
END $$;

CREATE FUNCTION board.api_list_items(p jsonb) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = '' AS $$
DECLARE v_status text; v_exclude boolean := false; pg record;
BEGIN
    PERFORM board.api_args(p);
    v_status := board.api_text(p, 'status');
    IF v_status IS NOT NULL AND v_status NOT IN ('captured', 'open', 'done', 'cancelled') THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01',
            MESSAGE = 'status must be one of [''cancelled'', ''captured'', ''done'', ''open'']';
    END IF;
    IF jsonb_typeof(p -> 'exclude_parked') = 'boolean' THEN
        v_exclude := (p ->> 'exclude_parked')::boolean;
    ELSIF jsonb_typeof(p -> 'exclude_parked') IS DISTINCT FROM 'null'
          AND p -> 'exclude_parked' IS NOT NULL THEN
        RAISE EXCEPTION USING ERRCODE = 'BRD01', MESSAGE = 'exclude_parked must be a boolean';
    END IF;
    pg := board.api_page(p);
    -- lower() under "C" folds ASCII case only.
    RETURN coalesce((
        SELECT jsonb_agg(s.r ORDER BY s.id) FROM (
            SELECT i.id, to_jsonb(i) || jsonb_build_object(
                       'source', c.source, 'source_ref', c.source_ref, 'body', c.body,
                       'body_sha256', c.body_sha256, 'captured_at', c.captured_at) AS r
              FROM board.items i JOIN board.captures c ON c.id = i.capture_id
             WHERE (v_status IS NULL OR i.status = v_status)
               AND (NOT v_exclude OR i.project IS NULL
                    OR lower(i.project COLLATE "C") NOT LIKE 'parked-%')
               AND (pg.after_id IS NULL OR i.id > pg.after_id)
             ORDER BY i.id LIMIT pg.row_limit) s), '[]'::jsonb);
END $$;

CREATE FUNCTION board.api_list_morning(p jsonb) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = '' AS $$
DECLARE pg record;
BEGIN
    PERFORM board.api_args(p);
    pg := board.api_page(p);
    RETURN coalesce((
        SELECT jsonb_agg(s.r ORDER BY s.id) FROM (
            SELECT q.id, to_jsonb(q) || jsonb_build_object(
                       'title', i.title, 'status', i.status, 'priority', i.priority,
                       'body', c.body) AS r
              FROM board.morning_queue q JOIN board.items i ON i.id = q.item_id
              JOIN board.captures c ON c.id = i.capture_id
             WHERE pg.after_id IS NULL OR q.id > pg.after_id
             ORDER BY q.id LIMIT pg.row_limit) s), '[]'::jsonb);
END $$;

-- ---------------------------------------------------------------- grants

-- PostgreSQL grants EXECUTE on new functions to PUBLIC by default, and a
-- per-schema default privilege cannot revoke that: revoke explicitly.
-- service_role is revoked too, so a project's default privileges (Supabase
-- grants it table rights by default) leave nothing beyond the grants below.
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA board FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON ALL TABLES IN SCHEMA board FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA board FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON SCHEMA board FROM PUBLIC, anon, authenticated, service_role;
GRANT USAGE ON SCHEMA board TO service_role;
GRANT SELECT ON board.captures, board.items, board.morning_queue, board.events
    TO service_role;
GRANT INSERT (source, source_ref, body, body_sha256, captured_at, request_id)
    ON board.captures TO service_role;
GRANT INSERT (capture_id) ON board.items TO service_role;
GRANT UPDATE (title, due_date, priority, project, notes, assignee, triaged_at,
              closed_at, publish_sha256, status) ON board.items TO service_role;
GRANT INSERT (item_id, decision, artifact_path, created_at)
    ON board.morning_queue TO service_role;
GRANT UPDATE (state, resolved_at) ON board.morning_queue TO service_role;
GRANT INSERT (item_id, kind, detail, created_at) ON board.events TO service_role;
GRANT EXECUTE ON FUNCTION
    board.strip_ws(text), board.api_now(), board.api_json_str(text),
    board.api_detail(jsonb), board.api_event(bigint, text, text), board.api_args(jsonb),
    board.api_text(jsonb, text), board.api_required(jsonb, text, int),
    board.api_optional(jsonb, text, int), board.api_item_id(jsonb),
    board.api_body(jsonb, text), board.api_request_id(jsonb), board.api_artifact(jsonb),
    board.api_page(jsonb),
    board.api_due_date(jsonb), board.api_parked(text, text),
    board.api_merge_note(bigint, text, text), board.api_take_key(text, text, text, text),
    board.api_capture(jsonb), board.api_morning(jsonb), board.api_triage(jsonb),
    board.api_close(jsonb), board.api_resolve(jsonb), board.api_note(jsonb),
    board.api_assign(jsonb), board.api_project(jsonb), board.api_publish(jsonb),
    board.api_list_items(jsonb), board.api_list_morning(jsonb)
    TO service_role;
