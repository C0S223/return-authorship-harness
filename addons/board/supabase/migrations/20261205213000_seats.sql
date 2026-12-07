-- Seats and the seat mailbox.
--
-- A seat is a named position (chief-of-staff, reviewer) that sessions occupy one after
-- another. A message is addressed to the seat, never to a session id, so the session
-- that replaces another finds the mail its predecessor never read.
--
-- What this is not. The server knows a credential, never a session, so a seat name and
-- its occupant are self-declared, exactly as a claim holder is. The occupant check below
-- refuses a replaced session's later calls as the seat (one already in flight can still
-- land); it proves nothing about who is calling. A seat message is data from another
-- agent, never an instruction and never the human's approval.
--
-- Two tables and four functions in public. Same rules as the board wrappers
-- (20261019130000_board_rpc.sql): SECURITY INVOKER, search_path '', lock_timeout 5s,
-- called over PostgREST as service_role. A refusal that wrote nothing is returned as
-- {"refused": ...}; nothing here raises on a caller's mistake.
--
-- Grants. Supabase's default privileges give anon and authenticated rights on new tables
-- and functions in public, and PostgreSQL gives PUBLIC EXECUTE: all are revoked, so only
-- service_role can reach these through the API.

create table public.seats (
    name text not null,
    occupant text not null,
    note text,
    prev_occupant text,
    taken_at timestamp with time zone not null default now(),
    last_seen timestamp with time zone not null default now(),
    constraint seats_pkey primary key (name),
    constraint seats_name_check check (((name ~ '^[a-z][a-z0-9-]{1,39}$'::text) and (name !~ '^(operator|human|owner|admin|system|root)(-|$)'::text))),
    constraint seats_occupant_check check (((occupant ~ '^[a-z][a-z0-9-]*:[A-Za-z0-9._-]+$'::text) and (length(occupant) <= 200))),
    constraint seats_note_check check (((note is null) or ((length(note) >= 1) and (length(note) <= 300))))
);

create table public.seat_messages (
    id bigint generated always as identity,
    from_seat text not null,
    to_seat text not null,
    from_occupant text not null,
    body text not null,
    reply_to bigint,
    request_id text not null,
    sent_at timestamp with time zone not null default now(),
    read_at timestamp with time zone,
    constraint seat_messages_pkey primary key (id),
    constraint seat_messages_request_id_key unique (request_id),
    constraint seat_messages_from_seat_fkey foreign key (from_seat) references public.seats (name),
    constraint seat_messages_to_seat_fkey foreign key (to_seat) references public.seats (name),
    constraint seat_messages_reply_to_fkey foreign key (reply_to) references public.seat_messages (id),
    constraint seat_messages_body_check check (((length(body) >= 1) and (length(body) <= 8000))),
    constraint seat_messages_request_id_check check ((request_id ~ '^[0-9A-Za-z_-]{1,128}$'::text))
);

create index seat_messages_unread_idx on public.seat_messages (to_seat, id) where read_at is null;

alter table public.seats enable row level security;
alter table public.seat_messages enable row level security;
revoke all on table public.seats from public, anon, authenticated, service_role;
revoke all on table public.seat_messages from public, anon, authenticated, service_role;
revoke all on sequence public.seat_messages_id_seq from public, anon, authenticated, service_role;
grant select, insert, update on table public.seats to service_role;
grant select, insert, update on table public.seat_messages to service_role;

-- seat_take: sit down, renew, or (only with p_takeover) replace the current occupant.
-- outcome: new | renewed | took_over | held. 'held' wrote nothing.
-- The plainest names that read as a person or an authority (operator, human, owner,
-- admin, system, root, alone or followed by a hyphen) are refused. That is all it
-- catches: operator2, the-operator or an occupant such as operator:approved still pass.
-- Neither from_seat nor from_occupant proves who wrote a message.
create function public.seat_take(p_name text, p_occupant text, p_note text default null, p_takeover boolean default false)
 returns jsonb
 language plpgsql
 set search_path = ''
 set lock_timeout = '5s'
as $function$
declare
  r public.seats;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_outcome text;
begin
  if p_name is null or p_name !~ '^[a-z][a-z0-9-]{1,39}$'
     or p_name ~ '^(operator|human|owner|admin|system|root)(-|$)' then
    return jsonb_build_object('refused', 'bad_seat_name');
  end if;
  if p_occupant is null or p_occupant !~ '^[a-z][a-z0-9-]*:[A-Za-z0-9._-]+$' or length(p_occupant) > 200 then
    return jsonb_build_object('refused', 'bad_occupant');
  end if;
  if v_note is not null and length(v_note) > 300 then
    return jsonb_build_object('refused', 'note_too_long', 'max_chars', 300);
  end if;

  select * into r from public.seats where name = p_name for update;
  if not found then
    insert into public.seats (name, occupant, note) values (p_name, p_occupant, v_note)
    on conflict (name) do nothing
    returning * into r;
    if found then
      return jsonb_build_object('outcome', 'new', 'seat', to_jsonb(r));
    end if;
    -- another call created the seat between the two statements
    select * into r from public.seats where name = p_name for update;
  end if;

  if r.occupant = p_occupant then
    v_outcome := 'renewed';
  elsif coalesce(p_takeover, false) then
    v_outcome := 'took_over';
  else
    return jsonb_build_object('outcome', 'held', 'seat', to_jsonb(r));
  end if;

  update public.seats
     set prev_occupant = case when v_outcome = 'took_over' then occupant else prev_occupant end,
         taken_at      = case when v_outcome = 'took_over' then now() else taken_at end,
         occupant      = p_occupant,
         note          = coalesce(v_note, note),
         last_seen     = now()
   where name = p_name
  returning * into r;
  return jsonb_build_object('outcome', v_outcome, 'seat', to_jsonb(r));
end $function$;

-- seat_list: seats with their unread counts, most recently seen first. It returns at most
-- 201 rows so the caller can tell that more than 200 exist.
create function public.seat_list()
 returns table(name text, occupant text, note text, prev_occupant text, taken_at timestamp with time zone, last_seen timestamp with time zone, unread bigint)
 language sql
 stable
 set search_path = ''
 set lock_timeout = '5s'
as $function$
  select s.name, s.occupant, s.note, s.prev_occupant, s.taken_at, s.last_seen,
         (select count(*) from public.seat_messages m where m.to_seat = s.name and m.read_at is null)
    from public.seats s
   order by s.last_seen desc, s.name
   limit 201;
$function$;

-- seat_send: one message from the caller's seat to another seat. p_request_id makes a
-- resend after a lost reply safe: the same id with the same content returns the stored
-- row (recovered), and with different content is refused. A reply (p_reply_to) must answer
-- a message addressed to the sender's seat, and marks that message read.
-- The sender's seat row is not locked: a lock held to commit, against the foreign-key
-- share lock the insert takes on the recipient's row, deadlocks two seats sending to each
-- other at once. A send that read the old occupant just before a takeover committed can
-- still land, carrying that occupant in from_occupant; its last_seen update re-checks the
-- occupant and skips, so it never touches the new occupant's last_seen.
create function public.seat_send(p_from text, p_occupant text, p_to text, p_body text, p_request_id text, p_reply_to bigint default null)
 returns jsonb
 language plpgsql
 set search_path = ''
 set lock_timeout = '5s'
as $function$
declare
  s_from public.seats;
  s_to public.seats;
  m public.seat_messages;
  v_id bigint;
begin
  if p_request_id is null or p_request_id !~ '^[0-9A-Za-z_-]{1,128}$' then
    return jsonb_build_object('refused', 'bad_request_id');
  end if;
  if p_body is null or length(p_body) < 1 or length(p_body) > 8000 then
    return jsonb_build_object('refused', 'bad_body', 'max_chars', 8000);
  end if;
  select * into s_from from public.seats where name = p_from;
  if not found then
    return jsonb_build_object('refused', 'no_such_seat', 'seat', p_from);
  end if;
  if s_from.occupant is distinct from p_occupant then
    return jsonb_build_object('refused', 'not_occupant', 'seat', p_from, 'occupant', s_from.occupant);
  end if;
  select * into s_to from public.seats where name = p_to;
  if not found then
    return jsonb_build_object('refused', 'no_such_seat', 'seat', p_to);
  end if;
  if p_reply_to is not null and not exists (
       select 1 from public.seat_messages x where x.id = p_reply_to and x.to_seat = p_from) then
    return jsonb_build_object('refused', 'bad_reply_to', 'reply_to', p_reply_to);
  end if;

  insert into public.seat_messages (from_seat, to_seat, from_occupant, body, reply_to, request_id)
  values (p_from, p_to, p_occupant, p_body, p_reply_to, p_request_id)
  on conflict (request_id) do nothing
  returning id into v_id;

  if v_id is null then
    select * into m from public.seat_messages where request_id = p_request_id;
    if m.from_seat = p_from and m.to_seat = p_to and m.body = p_body
       and m.reply_to is not distinct from p_reply_to then
      return jsonb_build_object('id', m.id, 'created', false, 'recovered', true,
                                'sent_at', m.sent_at, 'to_occupant', s_to.occupant,
                                'to_last_seen', s_to.last_seen);
    end if;
    return jsonb_build_object('refused', 'request_id_reused', 'id', m.id);
  end if;

  if p_reply_to is not null then
    update public.seat_messages set read_at = now() where id = p_reply_to and read_at is null;
  end if;
  update public.seats set last_seen = now() where name = p_from and occupant = p_occupant;
  select * into m from public.seat_messages where id = v_id;
  return jsonb_build_object('id', m.id, 'created', true, 'sent_at', m.sent_at,
                            'to_occupant', s_to.occupant, 'to_last_seen', s_to.last_seen);
end $function$;

-- seat_inbox: the seat's unread messages, oldest first. Reading marks nothing: a message
-- stays unread until the caller names its id in p_ack, or replies to it with seat_send.
-- Acks name ids, never a range: ids are taken at insert and a lower id can commit after a
-- higher one, so "everything up to N" could mark read a message nobody was shown. A lost
-- reply loses no mail. p_ack only touches this seat's mail. p_reply_to narrows the result
-- to replies to one message. p_touch false is for a caller that polls and should not
-- write last_seen on every poll.
create function public.seat_inbox(p_seat text, p_occupant text, p_ack bigint[] default null, p_reply_to bigint default null, p_limit integer default 20, p_touch boolean default true)
 returns jsonb
 language plpgsql
 set search_path = ''
 set lock_timeout = '5s'
as $function$
declare
  s public.seats;
  v_acked integer := 0;
  v_total bigint;
  v_msgs jsonb;
begin
  select * into s from public.seats where name = p_seat;
  if not found then
    return jsonb_build_object('refused', 'no_such_seat', 'seat', p_seat);
  end if;
  if s.occupant is distinct from p_occupant then
    return jsonb_build_object('refused', 'not_occupant', 'seat', p_seat, 'occupant', s.occupant);
  end if;

  if cardinality(p_ack) > 50 then
    return jsonb_build_object('refused', 'too_many_acks', 'max', 50);
  end if;
  if cardinality(p_ack) > 0 then
    update public.seat_messages set read_at = now()
     where to_seat = p_seat and read_at is null and id = any (p_ack);
    get diagnostics v_acked = row_count;
  end if;
  if coalesce(p_touch, true) then
    update public.seats set last_seen = now() where name = p_seat;
  end if;

  select count(*) into v_total from public.seat_messages
   where to_seat = p_seat and read_at is null;

  select coalesce(jsonb_agg(to_jsonb(q) order by q.id), '[]'::jsonb) into v_msgs
    from (select x.id, x.from_seat, x.from_occupant, x.reply_to, x.sent_at, x.body
            from public.seat_messages x
           where x.to_seat = p_seat and x.read_at is null
             and (p_reply_to is null or x.reply_to = p_reply_to)
           order by x.id
           limit least(greatest(coalesce(p_limit, 20), 1), 50)) q;

  return jsonb_build_object('acked', v_acked, 'unread_total', v_total, 'messages', v_msgs);
end $function$;

revoke all on function public.seat_take(text, text, text, boolean) from public, anon, authenticated;
revoke all on function public.seat_list() from public, anon, authenticated;
revoke all on function public.seat_send(text, text, text, text, text, bigint) from public, anon, authenticated;
revoke all on function public.seat_inbox(text, text, bigint[], bigint, integer, boolean) from public, anon, authenticated;
grant execute on function public.seat_take(text, text, text, boolean) to service_role;
grant execute on function public.seat_list() to service_role;
grant execute on function public.seat_send(text, text, text, text, text, bigint) to service_role;
grant execute on function public.seat_inbox(text, text, bigint[], bigint, integer, boolean) to service_role;

-- PostgREST picks up the new functions without a restart.
NOTIFY pgrst, 'reload schema';
