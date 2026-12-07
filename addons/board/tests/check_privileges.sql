-- Run after all migrations, as the project's postgres user: psql -v ON_ERROR_STOP=1 -f check_privileges.sql
-- Fails (raises) if anon, authenticated or PUBLIC can use any table (or any column of
-- one), sequence or function the add-on created in public or board. Supabase's default privileges grant these roles
-- rights on new objects in public, so every migration must revoke them.
DO $$
DECLARE r record; bad text[] := '{}';
BEGIN
    FOR r IN
        SELECT c.oid, n.nspname, c.relname, c.relkind, role
        FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace,
             unnest(ARRAY['anon', 'authenticated', 'public']) AS role
        WHERE n.nspname IN ('public', 'board') AND c.relkind IN ('r', 'S')
          AND (c.relname IN ('claims', 'seats', 'seat_messages', 'seat_messages_id_seq')
               OR n.nspname = 'board')
    LOOP
        IF (r.relkind = 'r' AND (has_table_privilege(r.role, r.oid,
                'SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER')
             OR has_any_column_privilege(r.role, r.oid, 'SELECT, INSERT, UPDATE, REFERENCES')))
           OR (r.relkind = 'S' AND has_sequence_privilege(r.role, r.oid, 'USAGE, SELECT, UPDATE')) THEN
            bad := bad || format('%s on %I.%I', r.role, r.nspname, r.relname);
        END IF;
    END LOOP;
    FOR r IN
        SELECT p.oid, n.nspname, p.proname, role
        FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace,
             unnest(ARRAY['anon', 'authenticated', 'public']) AS role
        WHERE (n.nspname = 'board')
           OR (n.nspname = 'public' AND (p.proname LIKE 'board\_%' OR p.proname LIKE 'seat\_%'
               OR p.proname IN ('claim_item', 'list_claims', 'release_item')))
    LOOP
        IF has_function_privilege(r.role, r.oid, 'EXECUTE') THEN
            bad := bad || format('%s may execute %I.%I', r.role, r.nspname, r.proname);
        END IF;
    END LOOP;
    IF cardinality(bad) > 0 THEN
        RAISE EXCEPTION 'privilege leak: %', array_to_string(bad, '; ');
    END IF;
    RAISE NOTICE 'privileges ok: anon, authenticated and PUBLIC reach nothing the add-on created';
END $$;
