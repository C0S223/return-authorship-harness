# Board add-on (optional)

A task board, claims and seats for your agent sessions, in your own Supabase project.
Nothing in this kit needs it. `SETUP.md` step 6 offers it.

- **Board.** Items are captured, triaged to open in one of three lanes (`agent`,
  `assisted` or `human`), and closed as done or cancelled; a captured item can also be
  closed directly. Every board change is recorded as an event, and board items and
  events are never deleted. Notes are dated one-line entries, at most 300 characters
  each.
- **Claims.** A 24-hour lease on one board item, so two sessions do not work the same
  item. `claim_item` answers CLAIMED, HELD BY, DONE or COLLISION; CLAIM REFUSED for a
  bad argument, when nothing was written; or an error when the state is unknown. A released claim is deleted; one released as done is kept.
- **Seats.** Named positions (say `reviewer`) that sessions occupy one after another,
  with a mailbox addressed to the seat. Nothing wakes a session: it reads its inbox
  when it calls `seat_inbox`. `TEAM.md`, at the top of this kit, and `SEATS.md` in this
  folder show one way to use them.
- **Retro.** `board_unfiled` lists closed items that no periodic review has looked at
  yet, and `board_file` marks one as looked at.

## What it is not

- It is not a notes store and holds no "memory". For that, see
  [OB1](https://github.com/NateBJones-Projects/OB1) by Nate B. Jones, a separate
  project under its own license (see `NOTICE.md`). Its setup instructions are in that
  repository. The retro verbs' `thought_ids` field can hold the ids of notes kept
  there or in any other store. The two can share one Supabase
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
| `tests/check_privileges.sql` | A check, run after the migrations, that `anon`, `authenticated` and `PUBLIC` reach nothing |
| `SEATS.md` | The rules for sessions that hold a seat, read with `TEAM.md` at the top of this kit |

The tables are private: `anon`, `authenticated` and `PUBLIC` get nothing, and only
`service_role` (the edge function's key) can call the functions.

## Install

**You need:** a Supabase account; the Supabase CLI, signed in with `supabase login`;
`psql` (or the project's SQL Editor instead); `openssl`; and Claude Code.

**Two secrets.** The database connection string holds your database password, which
gets past every grant here. The key from step 3 opens the board. Keep both in your
password manager. Never put either in a file in this repository or in a chat with an
agent. Steps 2, 3 and 5 use them, so you run those yourself, in your own terminal.

Run step 4 yourself as well: it deploys to Supabase, which the kit's sandbox does not
let the agent's shell reach. Step 5 changes only Claude Code's settings on your machine.

1. **A Supabase project.** Use one you have or create a free one at supabase.com. If
   you set up OB1, you can use that project.
2. **The tables.** Either paste each file in `supabase/migrations/` into the project's
   SQL Editor, in filename order, and run it, then paste and run
   `tests/check_privileges.sql` last; or copy the connection string from the project's
   **Connect** button and run this from the top folder of this repository. Take the
   **Session pooler** string: the direct one needs IPv6, which many home networks lack.
   It contains `[YOUR-PASSWORD]`: replace that, brackets included, with the database
   password you chose when creating the project. A password with characters such as
   `@`, `#` or `/` must be percent-encoded in the string; one made of letters and digits
   avoids that. If you no longer have it, reset it under
   **Project Settings**, **Database**.

   Run the first line on its own and paste the connection string at its prompt (it is
   not shown or saved). Then run the rest:

   ```sh
   printf 'Connection string: '; read -rs DATABASE_URL; echo
   ```

   ```sh
   ok=1
   for f in addons/board/supabase/migrations/*.sql; do
     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f "$f" || { ok=0; break; }
   done
   [ "$ok" = 1 ] && psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f addons/board/tests/check_privileges.sql
   unset DATABASE_URL
   ```

   If `psql` says `No such file or directory` (bash) or `no matches found` (zsh), you
   are not in the top folder of this repository. Nothing was written: `cd` there and run
   both blocks again, starting with the `read` line.

   If `psql` cannot connect, nothing ran: fix the string and run both blocks again. If a
   file fails, the loop stops there and the check does not run. What ran before the
   failure stays in the database, so the files cannot simply be run again from the start. Read the error and
   fix the cause; on a new project that holds nothing else of yours, the simplest
   restart is a fresh project. The check must finish without an error; from `psql` it
   prints `privileges ok` (the SQL Editor shows only that no error came back). An error that starts `privilege leak` names what leaks: stop
   and fix that before going on.

3. **The key.** Run this yourself, in your own terminal, not through the agent, so the
   key never enters the chat. It makes a long random key, prints it once and stores it
   as a function secret. Your project ref is the code in the project's dashboard address,
   after `/project/`; it is also the first part of its API URL:

   ```sh
   cd addons/board
   supabase link --project-ref <your-project-ref>
   KEY="$(openssl rand -hex 32)"; echo "$KEY"
   supabase secrets set BOARD_MCP_KEY="$KEY"
   unset KEY
   ```

   Copy the printed key into your password manager. It never goes in git.
   Optionally limit the claims `board_overview` shows to one prefix:
   `supabase secrets set BOARD_CLAIM_PREFIX='acme/app#'`.
4. **The server.** From `addons/board`:

   ```sh
   supabase functions deploy board-mcp --no-verify-jwt
   ```

   `--no-verify-jwt` is needed because the key, not a Supabase sign-in, opens it. The
   server refuses every request until `BOARD_MCP_KEY` is set to 32 characters or more.
5. **Connect Claude Code.** Run this yourself too, from the top folder of the project
   you will use the board in (step 3 left you in `addons/board`: `cd` back first); add `--scope user` after `add` to have it in every
   project. Run the first line on its own and paste the key from step 3 at its prompt,
   so the key is not shown and stays out of your shell history. Then run the rest:

   ```sh
   printf 'Board key: '; read -rs KEY; echo
   ```

   ```sh
   claude mcp add --transport http board \
     https://<your-project-ref>.supabase.co/functions/v1/board-mcp \
     --header "Authorization: Bearer $KEY"
   unset KEY
   ```

   Claude Code keeps the key in its own settings on your machine. The server also
   accepts the key in an `x-board-key` header.

## How far this is tested

- The SQL was applied in order to a blank PostgreSQL database with Supabase's three
  roles stubbed, both with and without Supabase's default privileges. Capture, triage,
  note, close, file, claim, release, the seat verbs and `board_overview` were called as
  `service_role`, and `tests/check_privileges.sql` passed.
- The server was checked with the TypeScript compiler for syntax and local names only.
  Its claim error mapping is tested by `tests/test_board_claim_errors.py`, which runs
  the handler under Node (22.6 or later) on the errors PostgreSQL returns.
- An agent also applied the SQL in order to a new Supabase project, through Supabase's
  API and not through `psql` or the SQL Editor, and reported that
  `tests/check_privileges.sql` returned no error there; that one result was not run a
  second time. It reported deploying this copy's server files the same way. The server
  is listed as active there, and while `BOARD_MCP_KEY` was unset it answered an MCP
  `initialize` request with 401, whether the request carried no key or a wrong one.
- Not tested here: a request with a real key, the `supabase` commands in steps 3 and 4
  (`link`, `secrets set`, `functions deploy`), and the Claude Code connection in step 5.
  If one fails, the error is the place to start.

## License

MIT, as the rest of this kit. It was written by this kit's copyright holder (see
`LICENSE`), from a task system they built for their own agent sessions. It is not
derived from OB1 and does not need OB1 to run.
