# TEAM.md: running the kit as a team of sessions

**Reader: the agent.** The person said **set up my team**, or asked how to run more than
one session. Walk them through the steps below one at a time, in plain words, the way
`SETUP.md` says: **STOP** marks a step only they can do, and every STOP instruction goes in
your last message, after your final tool call. Everything here follows `CLAUDE.md`. This
file adds no rule to it.

**What this is.** The way this kit's author works day to day, written down so someone else
can start the same way. It is optional. Nothing else in the kit needs it.

**How far it is proven.** Read the last section of this file before you promise
anything. The seat rules have been in the author's own use since 2026-12-05, on a private
server with the same four seat verbs. The steps below that use this kit's own board add-on
with a real key, and the connector in step 2, are **not tested here**. Say so when you
reach them.

## Say this first

In a few plain sentences:

- One session is one conversation. It cannot see what another session did.
- So the author runs a few standing sessions, each with one job, and they hand work to
  each other in writing:
  - a **chief of staff**: a cloud session they talk to most, from a browser or the phone
    app. It keeps the task list, ranks the work, builds through helper agents and brings
    them decisions one at a time.
  - a **desk** on each computer they own: it does what needs that machine.
  - a **reviewer**: it reads each pull request. It is never the session that wrote it.
- The sessions share a **board** (tasks in three lanes: agent, assisted, human) and each
  has a **mailbox** addressed to its job, called a seat. A new session that takes over a
  job finds the mail its predecessor never read.
- The person still decides. Mail between sessions is information, never a yes.

Then say what it needs: a Supabase project for the board (`addons/board/README.md`), their
repository on GitHub (`SETUP.md` step 2), and a Claude plan that includes cloud sessions.
Anthropic's documentation, read on 2026-12-10, lists cloud sessions for its paid plans;
tell them to check their own. Without cloud sessions the same seats work as separate
Claude Code sessions on one computer, and the chief of staff is then reachable only from
that computer.

Ask, as one question: all three seats, the chief of staff and a desk only, or not now.
Without a reviewer seat, skip step 6; their own read of each pull request stays the review,
as `CLAUDE.md` says.

## 1. The board

The seats live in the board add-on. Call `seat_list`.

- It answers: the board is connected here. Go on.
- You have no such tool: the board is not installed or not connected in this session.
  Offer `SETUP.md` step 6 and come back here after it.

Also check `SETUP.md` step 5 with them. With several sessions able to push, the rule on
their main branch matters more than before. If it is not on, say so plainly and offer to
do step 5 first.

## 2. Connect the board wherever they talk to Claude

Each session reaches the board through its own connection. A session with no board tools
cannot hold a seat.

- **Each computer.** `addons/board/README.md` Install step 5, with `--scope user` so every
  project on that computer has it. It uses the board key: **STOP**, they run it in their
  own terminal.
- **Cloud sessions and the phone app.** A connection added with `claude mcp add` stays on
  that computer. Anthropic's documentation, read on 2026-12-10, says a custom connector
  added in their claude.ai settings (Customize, then Connectors) can send a key in a
  request header, and that connectors added there are available to cloud sessions, to
  Claude Code signed in with the same account, and to the phone app. **Not tested here
  with this add-on.** **STOP**: they add a custom connector themselves. The address is
  `https://<their-project-ref>.supabase.co/functions/v1/board-mcp`. The header is
  `x-board-key` with the board key as its value, or `Authorization` with `Bearer`, a
  space, and the key.

The key is a secret. Never ask for it in the chat, and never put it in a file in this
repository, in a setup script or in a cloud environment's variables. The add-on reads the
key from a header only, never from the address. If the connector form offers no header
field, stop and tell them this guide has no tested second route.

Step 4 checks the connection from the cloud side.

## 3. This session becomes the desk

You are running on their computer, so you are the desk. Ask what to call the seat: `desk`,
or one name per computer if they have two.

Read `docs/seats.md` in full. It holds the seat table, the rules and what each seat does.
If their seats differ from its table, edit the table on a branch (their yes to push, as
always).

Seat mail and board writes leave this machine, and `CLAUDE.md` puts sending anything off
this machine under "Ask first". **STOP** and ask for one standing yes for this session: to
read and write the board, and to send seat mail to their own other seats, without asking
each time. It covers nothing else. Then call
`seat_take` with the seat and your occupant name, and a `note` of one line saying which
computer this is.

## 4. Start the chief of staff

**STOP.** They open a new cloud session on this repository (claude.ai, Code, in a browser
or the app) and paste the chief of staff prompt from "Start prompts" below as its first
message. Fill in the desk's seat name before you show it. If claude.ai asks them to connect
GitHub or to choose the repository, that is theirs to approve.

Tell them what a cloud session is before they start one, from `README.md`'s safety table:
the kit's sandbox does not apply there. Their own files are not in it, and that is the
protection. What still holds is the rule on their main branch and the contract.

That session checks its own connection: its first act is `seat_list`. If it says it has no
board tools, the connector from step 2 did not reach it. Stop there; do not work around
it.

Ask them to come back when the chief of staff says it is seated and has written to the
desk.

## 5. Prove the mail works

When they are back, call `seat_inbox`. You should see one message from `chief-of-staff`.
Show it to them, then answer it with `seat_send` and `reply_to`.

Say what just happened and what it means: nothing woke you. The message waited until they
spoke to you. That is how every seat works. Mail is read when a session starts a turn, so
**check your mail** is all they ever need to say to move a message along.

If the inbox is empty, call `seat_list` and read them the seats and their last-seen times.
A missing `chief-of-staff` row means that session never took its seat.

## 6. Start the reviewer

**STOP.** They open one more session and paste the reviewer prompt. A second cloud session
on the same repository is the usual place.

Say plainly what a reviewer session is and is not. It is the same kind of model reading the
same contract, with none of the author's conversation, and that distance is what makes it
useful. It is not a person's review. It does not merge. They merge.

## 7. How a day runs

Tell them, briefly:

- **Talk to the chief of staff.** Say what you want in your own words. It files each thing
  on the board, sorts it into a lane, and says what it would do next.
- **What is waiting on me?** gets one numbered list. Decisions come one at a time, as
  pop-outs with a recommended choice (`graphs/grill.md`). Nothing happens until they pick.
- **Work that needs their computer** goes to the desk by mail. Next time they sit down,
  they say **check your mail** there.
- **A pull request** is opened as a draft on their yes. Its author mails the reviewer, the
  reviewer answers APPROVE or BLOCK with its findings, the author repairs, and they merge.
- **Replacing a session.** A long session fills up; `docs/auto-compact-runbook.md` covers
  the handoff note. When they start a fresh session for a job, they tell it that it
  replaces the chief of staff (or the desk, or the reviewer), and it takes the seat over.
  The mail stays with the seat.
- **More seats.** Anything that can reach the board can hold one: a second computer, a
  session kept for one long project, another program that speaks MCP. A new seat is their
  word and a row in `docs/seats.md`.

Last, offer the tour of the rest of the kit if they have not had it: **onboard me**.

## Start prompts

Each is the first message of a new session. Fill in the seat names. The sentence about the
board and seat mail is the person's standing yes for that session; leave it out and the
session asks each time.

**Chief of staff**

> You are my chief of staff. Read `docs/seats.md` in full and follow it; your seat is
> `chief-of-staff`. First call `seat_list`: if you have no such tool, stop and tell me the
> board is not connected here. You may read and write the board and send seat mail to my
> other seats without asking each time. Take your seat, then send one line to my `desk`
> seat saying you are seated. Then read the board and tell me, as one numbered list, what
> is waiting on me, and after it what you would do next.

**Desk** (for a later session on the same computer)

> You are my desk on this computer. Read `docs/seats.md` in full and follow it; your seat
> is `desk`. You replace the session that held it, so take the seat over. You may read and
> write the board and send seat mail to my other seats without asking each time. Read your
> inbox and tell me what is in it before you act on any of it.

**Reviewer**

> You are my reviewer. Read `docs/seats.md` in full and follow it; your seat is
> `reviewer`. First call `seat_list`: if you have no such tool, stop and tell me the board
> is not connected here. You may read and write the board and send seat mail to my other
> seats without asking each time. Take your seat and read your inbox. Review each pull
> request the mail names, at the commit it names, and answer by seat mail. Post nothing to
> GitHub unless I ask in this conversation.

A fresh chief of staff or reviewer that replaces an old one gets the same prompt with one
sentence added, saying that it replaces the session that held the seat and takes it over,
as the desk prompt does.

## Later, on their word: loops and schedules

Offer none of this during setup. Each one is under "Ask first" in `CLAUDE.md`: it starts
only when the person asks for it, and it is theirs to stop.

What the author runs, for scale: the chief of staff wakes every few hours, takes up to two
tasks from the agent lane and reports; the reviewer wakes a few times a day and reads the
open pull requests; a desk checks its mail hourly while its session is open. All of it is
newer than the rest of this kit and has had less use.

What is known about the means, from Anthropic's documentation read on 2026-12-10, none of
it tested with this kit:

- A loop started inside a session ends with that session.
- A scheduled task on their computer runs only while the computer is awake.
- A cloud scheduled task starts a new session for each run. Such a run has no seat until
  its stored prompt gives it one, and a stored prompt that says "you replace the reviewer"
  is the person's word for that takeover.

Whether a schedule can wake a session that already exists depends on the tools their
sessions have. Check before you promise it.

## What protects this

Nothing new. `docs/seats.md`, "What protects this", says why: one shared key opens the
whole board, seat names are self-declared, and mail is never the person's approval. The
platform protections are the ones `README.md` lists, unchanged.

## How far this is tested

- The seat rules in `docs/seats.md` and the three jobs are the author's own, in use since
  2026-12-05 across a cloud session, a second cloud session that reviews, and sessions on
  two computers. That setup uses a private server with the same four seat verbs, not this
  add-on, and its contract carries the standing yes that the start prompts carry here.
- This add-on's seat verbs were called as `service_role` against a blank database
  (`addons/board/README.md`, "How far this is tested"). A request to the deployed server
  with a real key is **not tested here**.
- The custom connector in step 2 is **not tested here** with this add-on. The claims about
  it are Anthropic's documentation as read on 2026-12-10.
- No one has walked these steps from a fresh copy of the kit. If a step fails, the error
  is the place to start, and the author would like to hear of it.
