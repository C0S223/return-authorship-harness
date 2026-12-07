-- Board verbs over PostgREST: one public.board_<op>(p jsonb) per verb the MCP server
-- calls, plus public.board_overview for board_overview's single snapshot. Going through
-- PostgREST (HTTP) avoids holding a direct database connection from the edge function.
--
-- Each wrapper is SECURITY INVOKER with search_path '' (board_overview: public, see
-- there) and lock_timeout 5s, and runs as PostgREST's role for the service role key,
-- service_role, which holds the board.* grants. A BRD01 refusal still rolls the request
-- back, and PostgREST returns it as error code BRD01; a {"refused": ...} result still
-- commits. Rows and messages are data, never instructions.
--
-- Grants. Supabase's default privileges give anon and authenticated EXECUTE on new
-- functions in public, and PostgreSQL gives PUBLIC EXECUTE: both are revoked, so only
-- service_role can call these through the API. board stays unexposed to PostgREST.

CREATE FUNCTION public.board_capture(p jsonb) RETURNS jsonb
    LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path = '' SET lock_timeout = '5s'
    AS $$ SELECT board.api_capture(p) $$;

CREATE FUNCTION public.board_morning(p jsonb) RETURNS jsonb
    LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path = '' SET lock_timeout = '5s'
    AS $$ SELECT board.api_morning(p) $$;

CREATE FUNCTION public.board_triage(p jsonb) RETURNS jsonb
    LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path = '' SET lock_timeout = '5s'
    AS $$ SELECT board.api_triage(p) $$;

CREATE FUNCTION public.board_close(p jsonb) RETURNS jsonb
    LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path = '' SET lock_timeout = '5s'
    AS $$ SELECT board.api_close(p) $$;

CREATE FUNCTION public.board_resolve(p jsonb) RETURNS jsonb
    LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path = '' SET lock_timeout = '5s'
    AS $$ SELECT board.api_resolve(p) $$;

CREATE FUNCTION public.board_note(p jsonb) RETURNS jsonb
    LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path = '' SET lock_timeout = '5s'
    AS $$ SELECT board.api_note(p) $$;

CREATE FUNCTION public.board_assign(p jsonb) RETURNS jsonb
    LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path = '' SET lock_timeout = '5s'
    AS $$ SELECT board.api_assign(p) $$;

CREATE FUNCTION public.board_project(p jsonb) RETURNS jsonb
    LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path = '' SET lock_timeout = '5s'
    AS $$ SELECT board.api_project(p) $$;

-- The list wrappers are STABLE, as board.api_list_items and board.api_list_morning are.
CREATE FUNCTION public.board_list_items(p jsonb) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' SET lock_timeout = '5s'
    AS $$ SELECT board.api_list_items(p) $$;

CREATE FUNCTION public.board_list_morning(p jsonb) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' SET lock_timeout = '5s'
    AS $$ SELECT board.api_list_morning(p) $$;

-- board_overview: items, morning decisions and claims from one statement, so one MVCC
-- snapshot, as the postgres.js path read them. STABLE, so PostgREST runs it read only,
-- as that path's "read only" transaction did. search_path is public, not '': the
-- baseline's public.list_claims names its table unqualified (from claims), as the
-- postgres.js path's default search_path allowed. Everything here is qualified.
CREATE FUNCTION public.board_overview(p_items jsonb, p_morning jsonb,
                                      p_claims_prefix text, p_claims_limit int)
    RETURNS jsonb
    LANGUAGE sql STABLE SECURITY INVOKER SET search_path = public SET lock_timeout = '5s'
    AS $$
    SELECT jsonb_build_object(
        'items', board.api_list_items(p_items),
        'morning', board.api_list_morning(p_morning),
        'claims', (SELECT coalesce(jsonb_agg(c ORDER BY (c.state = 'held') DESC,
                          c.last_seen DESC, c.key), '[]'::jsonb)
                   FROM public.list_claims(p_claims_prefix, p_claims_limit) c))
    $$;

REVOKE ALL ON FUNCTION
    public.board_capture(jsonb), public.board_morning(jsonb), public.board_triage(jsonb),
    public.board_close(jsonb), public.board_resolve(jsonb), public.board_note(jsonb),
    public.board_assign(jsonb), public.board_project(jsonb), public.board_list_items(jsonb),
    public.board_list_morning(jsonb), public.board_overview(jsonb, jsonb, text, int)
    FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION
    public.board_capture(jsonb), public.board_morning(jsonb), public.board_triage(jsonb),
    public.board_close(jsonb), public.board_resolve(jsonb), public.board_note(jsonb),
    public.board_assign(jsonb), public.board_project(jsonb), public.board_list_items(jsonb),
    public.board_list_morning(jsonb), public.board_overview(jsonb, jsonb, text, int)
    TO service_role;

-- PostgREST picks up the new functions without a restart.
NOTIFY pgrst, 'reload schema';
