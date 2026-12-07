-- seat_inbox re-checks the occupant before it bumps last_seen.
--
-- 20261205213000_seats.sql checks the occupant when seat_inbox starts, then later runs
-- `update public.seats set last_seen = now() where name = p_seat`. A call from an occupant
-- that a takeover replaced in between (a call already in flight) could still bump the new
-- occupant's last_seen. seat_send already re-checks (`and occupant = p_occupant`); this
-- gives seat_inbox the same re-check. Only that one update changes.

-- seat_inbox: the seat's unread messages, oldest first. Reading marks nothing: a message
-- stays unread until the caller names its id in p_ack, or replies to it with seat_send.
-- Acks name ids, never a range: ids are taken at insert and a lower id can commit after a
-- higher one, so "everything up to N" could mark read a message nobody was shown. A lost
-- reply loses no mail. p_ack only touches this seat's mail. p_reply_to narrows the result
-- to replies to one message. p_touch false is for a caller that polls and should not
-- write last_seen on every poll. The last_seen update re-checks the occupant, as seat_send's
-- does, so a call already in flight when a takeover commits skips it.
create or replace function public.seat_inbox(p_seat text, p_occupant text, p_ack bigint[] default null, p_reply_to bigint default null, p_limit integer default 20, p_touch boolean default true)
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
    update public.seats set last_seen = now() where name = p_seat and occupant = p_occupant;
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

revoke all on function public.seat_inbox(text, text, bigint[], bigint, integer, boolean) from public, anon, authenticated;
grant execute on function public.seat_inbox(text, text, bigint[], bigint, integer, boolean) to service_role;

-- PostgREST picks up the new definition without a restart.
NOTIFY pgrst, 'reload schema';
