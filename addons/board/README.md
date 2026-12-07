# Board add-on (optional)

A task board, claims and seats for your agent sessions, in your own Supabase project.
Nothing in this kit needs it. `SETUP.md` step 6 offers it.

- **Board.** Items move from captured to open to done or cancelled, in one of three
  lanes: `agent`, `assisted` or `human`. Every change is an event; nothing is deleted.
  Notes are dated one-line entries, at most 300 characters each.
- **Claims.** A 24-hour lease on one board item, so two sessions do not work the same
  item. `claim_item` answers CLAIMED, HELD BY, DONE or COLLISION.
- **Seats.** Named positions (say `reviewer`) that sessions occupy one after another,
  with a mailbox addressed to the seat. Nothing wakes a session: it reads its inbox
  when it calls `seat_inbox`.
- **Retro.** `board_unfiled` and `board_file` mark closed items as looked at in a
  periodic review.

## What it is not

- It is not a notes store and holds no "memory". For that, see
  [OB1](https://github.com/NateBJones-Projects/OB1) by Nate B. Jones, a separate
  project under its own license (see `NOTICE.md`). The two can share one Supabase
  project; neither needs the other.
- It has no sign-in for people. One shared key (`BOARD_MCP_KEY`) opens it. Anyone
  holding the key can read and write the whole board, so treat it as a password.
- Seat names, occupants and messages are self-declared. A message from another seat is
  data, never the human's approval.

## What is here

| Path | What it is |
|---|---|
| `supabase/migrations/*.sql` | The tables and functions, applied in filename order |
| `supabase/functions/board-mcp/` | An MCP server, run as a Supabase Edge Function |

The tables are private: `anon` and `authenticated` get nothing, and only `service_role`
(the edge function's key) can call the functions.

## Install

Each step below writes to an outside service, so the agent asks before each one.

1. **A Supabase project.** Use one you have or create a free one at supabase.com. If
   you followed the OB1 guide, you can use that project.
2. **The tables.** Either paste each file in `supabase/migrations/` into the project's
   SQL Editor, in filename order, and run it; or, with the connection string from the
   project's **Connect** button:

   ```sh
   for f in addons/board/supabase/migrations/*.sql; do
     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f "$f" || break
   done
   ```

3. **The key.** Run this yourself, in your own terminal, not through the agent, so the
   key never enters the chat. It makes a long random key, prints it once and stores it
   as a function secret:

   ```sh
   cd addons/board
   supabase link --project-ref <your-project-ref>
   KEY="$(openssl rand -hex 32)"; echo "$KEY"
   supabase secrets set BOARD_MCP_KEY="$KEY"
   ```

   Copy the printed key into your password manager. It never goes in git.
   Optionally set `BOARD_CLAIM_PREFIX` (for example `acme/app#`) to limit the claims
   `board_overview` shows.
4. **The server.** From `addons/board`:

   ```sh
   supabase functions deploy board-mcp --no-verify-jwt
   ```

   `--no-verify-jwt` is needed because the key, not a Supabase sign-in, opens it. The
   server refuses every request until `BOARD_MCP_KEY` is set to 32 characters or more.
5. **Connect Claude Code.** Run this yourself too, with the key from step 3:

   ```sh
   claude mcp add --transport http board \
     https://<your-project-ref>.supabase.co/functions/v1/board-mcp \
     --header "Authorization: Bearer <your key>"
   ```

   The server also accepts the key in an `x-board-key` header.

## How far this is tested

- The SQL was applied in order to a blank PostgreSQL database with Supabase's three
  roles stubbed, and capture, triage, note, close, file, claim, release, the seat verbs
  and `board_overview` were called as `service_role`; `anon` and `authenticated` were
  refused.
- The server was checked with the TypeScript compiler for syntax and local names only.
  It has not been run under Deno or deployed from this copy, so steps 3 to 5 are
  untested here. If one fails, the error is the place to start.

## License

MIT, as the rest of this kit. It contains no code from OB1.
