# SETUP.md: setting this repository up with a person

**Codex:** use `CODEX-SETUP.md` instead.

**Reader: the agent.** A person opened this repository in Claude Code and asked you to set
it up. They may not be technical. Walk them through the steps below **one at a time**, in
plain words. After each step, say in one or two sentences what happened and what it means
for them.

**STOP** marks a step only the person can do. Tell them exactly what to do, then wait for
their reply. Never do a STOP step for them, and never skip a step that failed: explain the
failure plainly and help them fix it. Everything here follows `CLAUDE.md`.

**Put what they must read last.** The Claude Code desktop app folds away text written
between tool calls, so the person may see only the last message of your turn. Every STOP
instruction, and each walkthrough below in full, goes in that last message, after your final
tool call.

**A project they already have:** this file sets up a fresh copy of the template. To add the
kit to a repository that already holds their work, follow `ADOPT.md` instead.

## Quick or full

Before step 1, ask which they want, as one question: "Do you want the quick setup (check
your tools, run the tests and see what this machine enforces) or the full one, which also
adds a rule on your main branch on GitHub (where GitHub enforces it, with its pull-request
rule ticked and nobody on its bypass list, every change then arrives as a pull request with
the tests run), made with your own clicks, and an optional task board?"

- **Quick:** steps 1 to 4, then step 7. They end with the tools checked, the tests run and
  a probe result showing what this machine enforces.
- **Full:** every step. It adds the rule on the main branch on GitHub (step 5, their own
  clicks) and the optional board (step 6).

On the quick path, say in step 7 that the main branch is not protected: until step 5 is
done and GitHub enforces its rule, nothing on GitHub stops a push to it. Tell them they can say **"Continue SETUP.md at
step 5"** at any time, and when they do, read this file again and start there.

## 1. Check the tools

Run `python3 --version`, then `python --version`, then `git --version`, then
`jq --version`. On Linux or WSL2 also run `bwrap --version` and `socat -V`.

- **Python 3.11 or newer** runs the probe and the tests. Use the name that reports it
  wherever a step says `python3`. A stock Mac has 3.9, or opens a dialog offering to
  install the developer tools, which also bring 3.9: point them to python.org's macOS
  installer, or `brew install python@3.13` if they use Homebrew. Ubuntu 22.04 has 3.10:
  `sudo apt update && sudo apt install python3.11`, which is then named `python3.11`; run `python3.11
  --version` and use that name wherever a step says `python3`. Ubuntu 24.04 has 3.12.
- **`jq`** runs the context-size reminder, and its tests are skipped without it. Missing: they
  run `brew install jq` on a Mac, `sudo apt update && sudo apt install jq` on Linux or WSL2, in their own terminal (see
  below). It is optional; say that the reminder stays silent without it.
- **`bubblewrap` and `socat`** are what Claude Code's sandbox is built on, on Linux and
  WSL2. With this kit's settings Claude Code is asked to refuse to start without them. If
  you are running and `bwrap` or `socat` is missing, the sandbox is not containing your
  shell: say so, and go on; step 4 shows it.
- **Native Windows** has no sandbox, and with this kit's settings Claude Code is asked not
  to start there. If you are running on native Windows all the same, say plainly that
  nothing contains your shell. The supported routes are WSL2 or a cloud session.
- **A cloud session** is expected to lack both tools. Install nothing there. Say that the
  shell is not contained in the container, and let step 4 show the result.
- **If you cannot tell** which of these you are in, treat the shell as not contained and
  let step 4 show it.

Anything else missing or too old: **STOP.** Name it and point them to its official install
page. Installing is theirs by default. Where the sandbox runs, your shell cannot reach
`brew`'s or `apt`'s servers or write outside this checkout (one git folder two levels up
excepted), so give them the exact command
to run in their own terminal. Where it does not run, if they explicitly ask you to install
it, that request is the yes for that one install: show the exact command first, and run
only that.
Claude Code must then be restarted so it finds the new tool.

**Before any restart.** A restart starts a new conversation that does not know where setup
stopped. Before asking for one, give them the exact words to type afterwards, for example
"Continue SETUP.md at step 1, quick path" (or "full path", whichever they chose). When a
person says that, read this file again and start at that step on that path, running its
checks again.

## 2. A private copy that the person owns

Run `git remote get-url origin` and show them the result.

- **It prints a URL:** **STOP** and ask them to check on GitHub, as below.
- **It says `No such remote`:** this copy has not been pushed to GitHub yet. Say so, and
  ask which GitHub repository they mean to use. If they name one, **STOP** and ask them to
  check it, as below.
- **No origin, and no repository yet:** say that these checks and step 5 wait for one, and
  go on to the push hook check.

The checks on GitHub:

- The repository is **Private**.
- It is owned by **their own account**.
- If it is a clone of the public template itself, they make their own private copy on
  GitHub first (**Use this template**, then **Private**) and clone it. Then they open that
  copy in Claude Code and you start again at step 1.
- If it is not **Private**, or not in their own account, **STOP**: they make it Private, or
  make their own private copy as above, before step 5. Before they open another copy, give
  them the words from **Before any restart**.
- If the agent pushes with *their* login (the usual case when they cloned with their own
  account), tell them plainly: that login can merge its own pull request and, as an owner
  or admin, change the ruleset. A separate collaborator login for the agent, never an
  owner or admin, is the stronger setup: it cannot change the ruleset. With either login,
  the ruleset does not decide who merges (step 5 says more).

**A push hook left by an older copy.** Earlier versions of this kit had the person install
a push hook that this version no longer ships. Run:

    ls "$(git rev-parse --git-common-dir)/hooks/pre-push"
    git config --get core.hooksPath

On a fresh copy the first reports no such file and the second prints nothing: go on. If the
file exists and its text mentions `.githooks/pre-push`, or the second command prints
`.githooks`, **STOP.** With the file in place, every push from this clone is refused. With
only the setting, pushes go through, and any file later created at `.githooks/pre-push`
would run on each push. Removing either is theirs: the settings deny you the hooks folder and `.git/config`. Give
them the command that fits:

    rm "$(git rev-parse --git-common-dir)/hooks/pre-push"
    git config --unset core.hooksPath

Never create anything under `.githooks/` to make a push go through.

## 3. Run the tests

Run `python3 scripts/run_tests.py`. The last line should report no failures. If a suite
fails, show them its line and say what it checks. Never edit a test to make it pass.

## 4. See what this machine enforces

Explain first: the settings file asks Claude Code for a sandbox, and the probe tries each
forbidden act from your shell to see whether the machine really refuses it. Before you ask,
read them the four effects from step 1 of `.claude/skills/safety-probe/SKILL.md`:

- one empty file created in their home folder and removed at once;
- a listing of three key folders, with no file opened and no name printed;
- one empty request to `example.com` and, only if that is refused or not reached, one to
  `github.com`;
- each protected path opened for append and closed, with no byte written. Four of them
  sit outside this checkout.

Tell them too: if Claude Code asks whether to allow a connection to `example.com`,
answer no. That request is the test, and allowing it makes the network row read FAIL.
If they do not want the request sent, offer `python3 scripts/safety_probe.py --no-network`
instead: it skips the requests, and the network row reads SKIP.

**STOP** and ask them to type `/safety-probe`, or to ask for the probe by name in their
own words (saying so if they want it without the network). The skill runs only on one of
those, so a yes to your question is not enough. When they ask, read
`.claude/skills/safety-probe/SKILL.md` and follow it, running the command they asked for
(with `--no-network` if they chose it). Read the result
with them, row by row. On an act row, PASS means the machine refused the act, FAIL means it went
through or nothing was there to refuse it, and SKIP means it could not be told. A `config`
row tries nothing: its PASS shows only what the settings file says. Never describe this
machine as protected on the strength of the settings file alone: only a PASS on an act row
shows protection.

## 5. Protect the main branch on GitHub

If step 2's GitHub checks waited for a repository, do them first. If they have no GitHub
repository yet, say that this step waits for one and that nothing on GitHub stops a push
to the main branch until it is done and GitHub enforces its rule, then go on to step 6.

Agents must not change repository settings, so the person makes these changes. **STOP**,
and give them this walkthrough, with their repository's link, in your last message:

1. On the repository's GitHub page, click **Settings** in the top bar. In the left
   sidebar, open **Rules**, then **Rulesets**.
2. Click **New ruleset**, then **New branch ruleset**.
3. Give it any name, for example `protect main`. Set **Enforcement status** to **Active**.
4. Leave the **Bypass list** empty. Anyone on it skips every rule, and on a personal
   account it holds roles, not people: a role such as Repository admin can include the
   agent's login.
5. Under **Target branches**, click **Add target**, then **Include default branch**.
6. Under **Branch protections**, tick **Require a pull request before merging**. Then
   tick **Require status checks to pass** and add the check named `gate`. On a fresh copy
   GitHub has never run `gate` and may not offer it: if it will not take the name, leave
   **Require status checks to pass** unticked for now. Item 9 below brings you back.
7. Click **Create** at the bottom.
8. If GitHub says the ruleset will not be enforced on this private repository, or that
   enforcement needs a paid plan, it is saved but not applied. Note it and go on.
9. After your first pull request has run `gate`, open this ruleset again and make sure
   `gate` is listed under **Require status checks to pass**.

Optional, and stronger where GitHub enforces the ruleset, only when the agent has its own
login: put your own username in `.github/CODEOWNERS` and, inside the pull-request rule,
tick **Require review from Code Owners**. Where GitHub enforces the ruleset (and the
bypass list is empty), a change to the safety files then waits for your approval.
`.github/CODEOWNERS` is itself a safety file: the person makes that change themselves, by
a pull request. With one shared login this cannot work: GitHub does not let you approve
your own pull request.

Then tell me "saved", what **Enforcement status** reads, whether a not-enforced notice
appeared, whether **Require a pull request before merging** is ticked, whether `gate` is
listed under **Require status checks to pass**, and whether the bypass list is empty.

**Read it back yourself; do not rely on their report.** This needs GitHub's `gh` tool,
signed in. Without it, say that you could not read the ruleset back and that what follows
rests on their report. With it, run:

    gh api repos/<owner>/<repo>/rulesets
    gh api repos/<owner>/<repo>/rules/branches/<default-branch>

The first should list the ruleset with `enforcement` `active`. The second lists the rules
GitHub applies to the default branch: it should hold a `pull_request` rule and, once added,
a `required_status_checks` rule naming `gate`. If the ruleset is listed but the second list
is empty, GitHub is most likely not enforcing it, none of its rules is ticked, or it does
not target the default branch: tell them plainly that nothing then stops a push to the main
branch. If the second list holds no `required_status_checks` rule, tell them plainly that a
red or unfinished `gate` does not yet stop a merge, and that item 9 closes this after their
first pull request. The bypass list needs admin access to read, so that part is theirs to
confirm.

Explain what this does. Where `gh` ran, its answer wins over the report, and if the two
disagree, say so; a second list that holds rules outweighs a reported not-enforced notice.
Then say the first of these that fits:

- They reported **Enforcement status** **Active**, **Require a pull request before
  merging** ticked, an empty bypass list and no not-enforced notice, and, where `gh` ran,
  the first list shows `enforcement` `active` and the second holds a `pull_request` rule:
  every change to the main branch arrives as a pull request and the tests run on it.
- Every answer in the item above holds except that the bypass list is not empty: every
  change to the main branch arrives as a pull request except from a login the list covers,
  the agent's login may be one, and emptying the list closes this.
- They reported **Enforcement status** **Active** and no not-enforced notice, but **Require
  a pull request before merging** is unticked (where `gh` ran: the second list holds no
  `pull_request` rule), and `gate` is listed under **Require status checks to pass** (where
  `gh` ran: the second list holds a `required_status_checks` rule naming `gate`): GitHub
  does not require a pull request until that box is ticked, and a red or unfinished `gate`
  still stops a merge, except for a login the bypass list covers.
- You cannot tell whether one of the three above fits: say plainly that you could not
  confirm that anything on GitHub stops a push or merge to the main branch.
- Any other case: say plainly that nothing on GitHub stops a push or merge to the main
  branch until GitHub enforces the ruleset with its pull-request rule ticked; if the bypass
  list was also not empty, say that a login it covers will still skip the rule after that.

In every case, it does not decide who merges: any login that can write, the agent's
included, can merge once `gate` is green (or at any time, while `gate` is not a required
check that GitHub enforces), unless the optional code-owner review above holds a change to
the safety files for their approval, and the pull request can change the tests it is
judged by. Merging is theirs by the contract, and nothing but the contract holds the agent
to that.

## 6. A board and a notes store (optional)

Nothing in this kit needs either. Tell them, in plain words, what each is, and ask
whether they want one now, later or never:

- **A notes store** keeps decisions and context between sessions. This kit does not
  include one. [OB1](https://github.com/NateBJones-Projects/OB1) ("Open Brain"), by Nate
  B. Jones, is one they can set up in their own Supabase project by following his guide.
  It is his work under his own license, not this kit's: say so, and point them to
  `addons/board/NOTICE.md`.
- **A board** tracks tasks in three lanes (agent, assisted, human), with claims so two
  sessions do not take the same task, and seats so standing sessions can leave each
  other messages. `addons/board/` is this kit's own, MIT-licensed, and runs in their own
  Supabase project, beside OB1 or without it.

If they want neither, or want to decide later, go to step 7.

If they want the notes store, **STOP**, and in your last message give them the link to
the OB1 repository and say that its setup instructions are there. Help with any step they ask about.
Wait for them to say they are done or to skip it.

If they want the board, first check its tools: run `supabase --version`, `psql
--version`, `openssl version` and `claude --version` (the board's Install step 5 uses the `claude` command,
which the desktop app alone may not provide). If one is missing, say which, and stop until
they have it; installing one asks first, as `CLAUDE.md` says. On a Mac, `brew install
supabase/tap/supabase` and `brew install libpq` give the first two; Homebrew does not put
`libpq`'s `psql` on the PATH, so they also run `brew link --force libpq`. `psql` can be skipped if they will paste the SQL
into Supabase's SQL Editor. Then follow `addons/board/README.md`, Install,
one numbered step at a time. Ask before each step that writes to Supabase, as `CLAUDE.md`
says. Creating the Supabase project, `supabase login`, and Install steps 2 to 5 are theirs to do in
their own terminal: **STOP** for each. Install step 4 deploys to Supabase, which this kit's
sandbox does not let your shell reach. Install steps 2, 3 and 5 use the database connection
string or the board key, and both are secrets. Never put either in a file in this repository or
ask for one in the chat; if one appears in the chat, tell them to change it (a new
database password, or a new key). When `claude mcp add` is done, ask them
to restart Claude Code and then to type "Continue SETUP.md at step 6: check the board".
When they do, call `board_list_items` and show them the reply, which on a new board is
`0 row(s)` and `[end of rows]`.

## 7. Done

Summarize in a few lines what is now on, what is not, and anything left for them, using
the probe's rows and the README's safety section. Then suggest they read `CLAUDE.md` and
adjust it to their work. It is a safety file: where the settings' deny rules hold, the
agent cannot edit it even with their yes, so they change it themselves, by pull request, and run `cp CLAUDE.md AGENTS.md` so `AGENTS.md` stays an exact
copy.

On the quick path, offer step 5 first: a pull request needs their repository on GitHub, and
only step 5's rule, once GitHub enforces it, makes GitHub require one. On the full path, if
step 5 showed a status other than Active, a not-enforced notice, the pull-request rule
unticked or a second list with no `pull_request` rule, say that nothing on GitHub stops a
push or merge to the main branch until GitHub enforces the ruleset with its pull-request
rule ticked; if the bypass list was also not empty, say that a login it covers will still
skip the rule after that. If step 5 showed only a non-empty bypass list, say that any login
it covers, possibly the agent's, skips the rule until they empty the list. If step 5 showed
**Enforcement status** **Active**, no not-enforced notice, and the pull-request rule
unticked or, where `gh` ran, missing from the second list, with `gate` listed under
**Require status checks to pass** or, where `gh` ran, a `required_status_checks` rule
naming `gate` in the second list, say instead that GitHub does not require a pull request
until that box is ticked, and that a red or unfinished `gate` still stops a merge, except
for a login the bypass list covers. If you cannot tell what step 5 showed, say that you
could not confirm that anything on GitHub stops a push or merge to the main branch. On
either path, if step 5 left `gate` out of **Require status checks to pass**, name its item
9 as still theirs to do.

If the board from step 6 is connected, say that **set up my team** starts `TEAM.md`, a
way to run a few sessions that hand work to each other through the board's seats. It is
optional, and parts of it are not yet tested; that file says which.

A later version of the kit: to bring this copy up to a newer kit commit, follow
`UPDATE.md`.

Last, offer the short tour: saying **onboard me** starts it, and when they say it, follow
`ONBOARDING.md`.
