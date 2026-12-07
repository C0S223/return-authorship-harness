-- claims: a cross-session lock on board work. One row per board item key
-- ('<owner>/<repo>#<item id>'), held by one session as a 24-hour lease.
-- service_role only: the board-mcp function calls these through supabase.rpc.


create table public.claims (
    key text not null,
    title text not null,
    holder text not null,
    scope text not null,
    state text not null default 'held'::text,
    prev_holder text,
    claimed_at timestamp with time zone not null default now(),
    last_seen timestamp with time zone not null default now(),
    expires_at timestamp with time zone not null,
    constraint claims_pkey primary key (key),
    constraint claims_holder_check check ((holder ~ '^[a-z][a-z0-9-]*:[A-Za-z0-9._-]+$'::text)),
    constraint claims_key_check check ((key ~ '^[a-z0-9._-]+/[a-z0-9._-]+#[1-9][0-9]*$'::text)),
    constraint claims_scope_check check (((length(scope) >= 1) and (length(scope) <= 300))),
    constraint claims_state_check check ((state = any (array['held'::text, 'done'::text]))),
    constraint claims_title_check check (((length(title) >= 1) and (length(title) <= 200)))
);

alter table public.claims enable row level security;
revoke all on table public.claims from public, anon, authenticated, service_role;
grant select, insert, update, delete on table public.claims to service_role;

create or replace function public.claim_item(p_key text, p_title text, p_holder text, p_scope text, p_ttl_min integer default 1440)
 returns claims
 language plpgsql
 set search_path = public, pg_temp
as $function$
declare r claims;
begin
  if p_ttl_min is null or p_ttl_min not between 1 and 1440 then
    raise exception 'ttl_min must be 1..1440, got %', p_ttl_min;
  end if;
  insert into claims (key, title, holder, scope, expires_at)
  values (p_key, btrim(p_title), p_holder, p_scope, now() + make_interval(mins => p_ttl_min))
  on conflict (key) do update
    set holder      = excluded.holder,
        scope       = excluded.scope,
        last_seen   = now(),
        expires_at  = excluded.expires_at,
        prev_holder = case when claims.holder = excluded.holder then claims.prev_holder else claims.holder end,
        claimed_at  = case when claims.holder = excluded.holder then claims.claimed_at else now() end
    where claims.state = 'held'
      and claims.title = excluded.title
      and (claims.holder = excluded.holder or claims.expires_at < now());
  select * into r from claims where key = p_key;
  return r;
end $function$;

create or replace function public.list_claims(p_prefix text default ''::text, p_limit integer default 500)
 returns table(key text, title text, holder text, scope text, state text, prev_holder text, claimed_at timestamp with time zone, last_seen timestamp with time zone, expires_at timestamp with time zone, expired boolean)
 language sql
 stable
 set search_path = public, pg_temp
as $function$
  select c.key, c.title, c.holder, c.scope, c.state, c.prev_holder,
         c.claimed_at, c.last_seen, c.expires_at,
         c.state = 'held' and c.expires_at < now()
    from claims c
   where starts_with(c.key, p_prefix)
   order by (c.state = 'held') desc, c.last_seen desc
   limit least(greatest(p_limit, 1), 1000);
$function$;

create or replace function public.release_item(p_key text, p_holder text, p_done boolean default false)
 returns text
 language plpgsql
 set search_path = public, pg_temp
as $function$
declare r claims;
begin
  select * into r from claims where key = p_key for update;
  if not found then return 'no_claim'; end if;
  if r.holder <> p_holder then return 'held_by:' || r.holder; end if;
  if r.state = 'done' then return 'done'; end if;
  if p_done then
    update claims set state = 'done', last_seen = now() where key = p_key;
    return 'done';
  end if;
  delete from claims where key = p_key;
  return 'released';
end $function$;

revoke all on function public.claim_item(text, text, text, text, integer) from public, anon, authenticated;
revoke all on function public.list_claims(text, integer) from public, anon, authenticated;
revoke all on function public.release_item(text, text, boolean) from public, anon, authenticated;
grant execute on function public.claim_item(text, text, text, text, integer) to service_role;
grant execute on function public.list_claims(text, integer) to service_role;
grant execute on function public.release_item(text, text, boolean) to service_role;
