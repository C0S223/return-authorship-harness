# ADOPT.md: adding this kit to a repository the person already has

**Reader: the agent.** A person has a project of their own and wants this kit's contract and
protections in it, without starting a new repository from the template. They cloned this kit
somewhere outside their project, opened **their own project** in Claude Code, and asked you
to read this file. What `SETUP.md` says about **STOP**, about one step at a time and about
putting what they must read in your last message applies here too.

Two folders are in play. **The kit** is the folder this file is in. **The project** is the
folder Claude Code is open in. You read from the kit and write only into the project. If
this file is inside the folder Claude Code is open in, they have opened the kit itself:
**STOP** and ask them to open their own project instead.

Say at the start that this path is newer than the template path and has had less use, and
ask them to report what confuses them or breaks (the kit's `README.md`, Feedback).

## 1. Check that this machine can run it

The kit's settings ask Claude Code to refuse to start where its sandbox cannot run. Once
they are in the project, that applies to the project.

- **Native Windows:** **STOP.** There is no sandbox there, so adding the settings would ask
  Claude Code not to start in their project. The supported route is the project inside
  WSL2. Add nothing.
- **Linux or WSL2:** run `bwrap --version` and `socat -V`. If either is missing, **STOP**:
  they install `bubblewrap` and `socat` first.
- Run `python3 --version` (or `python --version`). The probe needs 3.11 or newer. `jq` is
  optional: without it the context-size reminder stays silent.
- Run `git status --short` in the project. If it prints anything, **STOP**: they commit or
  set aside their own work first, so this change can be read, and undone, by itself.

Then make a branch in the project for this change.

## 2. Show them what will be added

These are the files, by their path in the kit. Each goes to the same path in the project,
except the kit's `README.md`, which goes in as `HARNESS.md`.

```copy-list
CLAUDE.md
AGENTS.md
README.md
.claude/settings.json
.claude/hooks/auto-compact/check.sh
.claude/hooks/auto-compact/resume.sh
.claude/skills/safety-probe/SKILL.md
.claude/agents/adversarial-reviewer.md
.claude/agents/senior-engineer.md
roles/senior-engineer.md
scripts/safety_probe.py
docs/auto-compact-runbook.md
docs/conventions/handoff-read-side.md
handoffs/auto/.gitkeep
```

Say in plain words what each group is: the contract under its two names; the kit's README,
kept as the page that says what protects them; the settings that ask for the sandbox and the
permission rules; the context-size reminder the settings run, with its two notes and the
folder it writes to; the probe and its skill; the two reviewers.

Nothing else comes over: not the kit's tests, its pull-request check, its other skills and
helpers, or the board add-on. Step 8 says what that leaves out.

**STOP** and ask their yes to the list.

## 3. Files the project already has

Check every destination path. Never overwrite one. For each that exists, **STOP** and rule
on it with them:

- **`CLAUDE.md` or `AGENTS.md`.** Their project notes stay. Draft one file: the kit's
  contract first, whole and unchanged apart from step 4's edit, then their own text under a
  heading `## This project`. Where their text and the contract disagree, name each place
  and let them rule; do not reconcile it for them. Show them the draft. `AGENTS.md` then
  becomes an exact copy of `CLAUDE.md`; if their `AGENTS.md` said something their
  `CLAUDE.md` did not, carry it into `## This project` first.
- **`.claude/settings.json`.** Draft a merge: both `deny` lists, both `ask` lists, the
  kit's `sandbox` block whole, their hooks beside the kit's two, their `env` values beside
  the kit's. If their file allows something the kit denies, name it and let them rule. Show
  them the merged file.
- **Any other path on the list.** Show them both files and ask which stays.

## 4. Copy everything except the settings

Copy each file on the list, apart from `.claude/settings.json`, with these changes:

- The kit's `README.md` is written to the project as `HARNESS.md`. Their own README is
  left alone.
- In the project's `CLAUDE.md`, the section "What actually protects you" names `README.md`
  once. Change that one name to `HARNESS.md`, and add this sentence to the end of the
  section: "Where another kit file names `README.md`, it means `HARNESS.md`." Then make
  `AGENTS.md` an exact copy of `CLAUDE.md`.
- Add `.claude/hooks/auto-compact/state.json` to the project's `.gitignore`.

## 5. The settings, last

Once the settings are in the project, the file tools may refuse changes to the files they
protect, so this file goes in last and already edited.

- The kit's settings protect its own `README.md` in two places: `"Edit(/README.md)"` under
  `permissions.deny` and `"./README.md"` under `sandbox.filesystem.denyWrite`. In the
  project's copy, change both to name `HARNESS.md`. Their own README stays editable.
- Read them the `allowedDomains` list under `sandbox.network`: with the sandbox on, shell
  commands reach only those hosts. Ask whether their build or tests need another one, such
  as a package registry. Add only a host they name.

Write the file, then show them `git status --short` and `git diff --stat`.

## 6. Commit, then restart

Commit the change on the branch. Do not push: that asks first (`CLAUDE.md`, Ask first).

**STOP.** The settings load when Claude Code starts, so they restart it in the project. A
restart starts a new conversation that knows none of this. Before they restart, give them
the exact words to type afterwards, with the kit's real path filled in: "Read
`<path to the kit>/ADOPT.md` and continue at step 7". If Claude Code will not start, that is
a result: the sandbox cannot run on this machine, and `git switch` back to their main
branch brings back a project that starts.

## 7. See what this machine enforces

Follow the kit's `SETUP.md` step 4, in the project: read them the four effects, **STOP**
for their yes, run the probe through the `safety-probe` skill and read the rows with them.
Never call the project protected on the strength of the settings file alone.

## 8. What this did not add

Tell them, in a few lines:

- **The branch is not merged.** Merging it is theirs. Pushing it asks first.
- **No rule on the main branch.** The kit's `SETUP.md` step 5 applies to any GitHub
  repository. Where it names the check `gate`, they use the name of their own check, or
  leave that box unticked if they have none.
- **No pull-request check.** The kit's `gate` runs the kit's own tests and was not copied.
  Their own tests and their own check stay as they were.
- **Codex.** If they use Codex too, copy the kit's `.codex/config.toml` the same way (a
  file already there is theirs to rule on, as in step 3), then follow the kit's
  `CODEX-SETUP.md` steps 3 and 4.
- **The rest of the kit**: the other skills and helpers, `graphs/grill.md`, the board
  add-on and `ONBOARDING.md`'s tour are in the kit's folder. A tour step that names a file
  the project does not have does not apply.

Then ask what confused them or broke, and point them to the kit's `README.md`, Feedback.
