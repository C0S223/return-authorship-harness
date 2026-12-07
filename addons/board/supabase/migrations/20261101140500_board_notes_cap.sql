-- Notes cap. Replaces three board functions (api_merge_note, api_note, api_triage) in
-- place and adds two helpers; signatures, grants and the 8192-character field bound are
-- unchanged. No data edit, no new table.
--
-- 1. Close-note room. board.api_note refuses once the merged notes would pass
--    board.api_notes_room() = 8192 - board.api_close_reserve(), where the reserve is one
--    closing line at its largest: the api_now() timestamp, ' - ', a 300-character note
--    and the joining newline (25 + 3 + 300 + 1 = 329, so the room is 7863). Every row
--    whose notes were written only through api_note and api_triage therefore keeps room
--    for a board_close note. api_close may still fill the field to 8192.
-- 2. Refusal text. The oversize, per-note and triage-note refusals name a work/<id>-<slug>/
--    file in the repository that owns the item, or a note in your notes store.
-- 3. Early warning. A successful api_note that leaves the notes above 75% of 8192
--    (6144 characters) adds notes_chars, notes_remaining (characters left before the
--    close-note reserve) and a one-line warning to its reply.
--
-- The new refusal writes note-refused with bound 'reserve' and chars = the length the
-- merged notes would have had.

CREATE FUNCTION board.api_close_reserve() RETURNS int
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
    SELECT length(board.api_now() || ' - ') + 300 + 1 $$;

CREATE FUNCTION board.api_notes_room() RETURNS int
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
    SELECT 8192 - board.api_close_reserve() $$;

CREATE OR REPLACE FUNCTION board.api_merge_note(p_item bigint, p_existing text, p_text text,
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
            'ceiling. Write the long content to a work/%s-<slug>/ file in the repository '
            'that owns the item, or a note in your notes store, then append a one-line pointer note',
            length(p_text), p_item);
    ELSIF strpos(p_text, chr(10)) > 0 OR strpos(p_text, chr(13)) > 0 THEN
        PERFORM board.api_event(p_item, 'note-refused', board.api_detail(
            jsonb_build_object('bound', 'newline', 'chars', length(p_text))));
        refusal := 'text must not contain a newline';
    ELSIF length(p_text) > 300 THEN
        PERFORM board.api_event(p_item, 'note-refused', board.api_detail(
            jsonb_build_object('bound', 'note', 'chars', length(p_text))));
        refusal := format('note is %s characters; the per-note cap is 300. Write the '
            'long content to a work/%s-<slug>/ file in the repository that owns the item, '
            'or a note in your notes store, then append a one-line pointer note',
            length(p_text), p_item);
    ELSIF length(merged) > 8192 THEN
        PERFORM board.api_event(p_item, 'note-refused', board.api_detail(
            jsonb_build_object('bound', 'total', 'chars', length(merged))));
        refusal := format('item %s notes would exceed 8192 characters', p_item);
    END IF;
    IF refusal IS NOT NULL THEN merged := NULL; END IF;
END $$;

CREATE OR REPLACE FUNCTION board.api_note(p jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE v_id bigint; v_text text; v_existing text; m record; v_room int; v_len int;
        v_reply jsonb;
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
    -- Keep room for one board_close note (see the header). api_merge_note's 8192 total still
    -- stands behind this for the close path.
    v_room := board.api_notes_room();
    v_len := length(m.merged);
    IF v_len > v_room THEN
        PERFORM board.api_event(v_id, 'note-refused', board.api_detail(
            jsonb_build_object('bound', 'reserve', 'chars', v_len)));
        RETURN jsonb_build_object('refused', format('item %s notes would be %s characters, '
            'past the %s open to notes (the last %s of 8192 are kept for a closing note). '
            'Write further content to a work/%s-<slug>/ file in the repository that owns '
            'the item, or a note in your notes store; board_close can still add a closing note',
            v_id, v_len, v_room, 8192 - v_room, v_id));
    END IF;
    UPDATE board.items SET notes = m.merged WHERE id = v_id;
    PERFORM board.api_event(v_id, 'annotated', board.api_detail(
        jsonb_build_object('chars', length(v_text))));
    v_reply := jsonb_build_object('ok', true, 'item_id', v_id);
    IF v_len > 6144 THEN  -- 75% of 8192
        v_reply := v_reply || jsonb_build_object(
            'notes_chars', v_len, 'notes_remaining', v_room - v_len,
            'warning', format('item %s notes are %s of 8192 characters; %s remain for '
                'notes (the last %s are kept for a closing note). Put long content in a '
                'work/ file or a note in your notes store', v_id, v_len, v_room - v_len, 8192 - v_room));
    END IF;
    RETURN v_reply;
END $$;

-- api_triage: only the triage-note refusal text changes.
CREATE OR REPLACE FUNCTION board.api_triage(p jsonb) RETURNS jsonb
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
            'per-note cap is 300. Write the long content to a work/%s-<slug>/ file in the '
            'repository that owns the item, or a note in your notes store, then triage with a '
            'one-line pointer note', length(v_notes), v_id));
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

-- The two new helpers get the same grant shape as the rest of board.api_*.
REVOKE ALL ON FUNCTION board.api_close_reserve(), board.api_notes_room()
    FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION board.api_close_reserve(), board.api_notes_room() TO service_role;
