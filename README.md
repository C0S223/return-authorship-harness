# return-authorship-harness

A starter kit that keeps you in charge of an AI coding agent. It is a short written
contract (`CLAUDE.md`), a settings file that turns on the protections Claude Code and
Codex already have, and a probe that shows what those protections do on your machine.

How the harness this kit is drawn from works, on the Return Authorship site:
<https://returnauthorship.com/projects/try-the-harness/>

## What you need

- Claude Code or Codex.
- Git and Bash, and a GitHub account.
- Python 3.11 or newer, named `python3`, `python` or `python3.11`, for the probe and the
  tests.
- On Linux or WSL2: `bubblewrap` and `socat`, for the sandbox.
- `jq`, for the context-size reminder (`.claude/hooks/auto-compact/`). Without it the
  reminder stays silent and its tests are skipped.

## Get started

**On Linux**, install the sandbox tools first. On Debian or Ubuntu: `sudo apt update && sudo
apt install bubblewrap socat jq`. On another distribution, install the same three with its
own package tool. **On Windows**, use WSL2, not Windows itself: these settings ask Claude
Code to refuse to start there (see the table below). In Ubuntu under WSL2, run the same
command first, and
clone into your Linux home folder (`~`), not under `/mnt/c`. **On a Mac**, check
`python3 --version`: a stock Mac has 3.9, and this kit needs 3.11 or newer (python.org,
or `brew install python@3.13 jq`).

1. On GitHub, click **Use this template**, choose **Private**, and create the copy under
   your own account.
2. Clone your copy (download it to your computer: GitHub's green **Code** button shows how),
   open it in Claude Code, and say: **read SETUP.md and set me up**. For
   Codex, say **read CODEX-SETUP.md and set me up**.
3. The agent asks whether you want the quick path (check the tools, run the tests, see
   what your machine enforces) or the full one, which adds the rule on your main branch
   and the optional board. It walks you through one step at a time, and stops whenever a
   step is yours to do.
4. After setup, say **onboard me** for a short tour.

**Already have a repository?** You do not need a new one. Clone this kit to a folder
outside your project, open your own project in Claude Code, and say: **read `<path to the
kit>/ADOPT.md` and add the kit to this repo**. The agent copies in the contract, the
settings, the probe and the two reviewers on a branch, and asks before it touches a file
you already have. This path is newer than the template and has had less use.

## What protects you, and what does not

This kit adds no guard of its own. It switches on the platform's, and says where there is
none. `.claude/settings.json` asks Claude Code for the following; `python3
scripts/safety_probe.py`, run through the agent's own shell, shows what your machine
enforces. A setting is a request. Only a PASS on one of the probe's act rows shows that an
act was refused.

| Where the agent runs | Shell commands | What to know |
|---|---|---|
| macOS, Linux, WSL2 | Claude Code's sandbox: writes only inside the project and one git folder two levels up (the main checkout's, when this copy is a worktree; otherwise whatever `.git` folder sits two levels above the project, if there is one), no writes to the protected paths below, no reads of `~/.ssh`, `~/.aws` or `~/.gnupg`, network only to the hosts listed in the settings | Linux and WSL2 need `bubblewrap` and `socat` installed. The settings ask Claude Code to refuse to start if the sandbox cannot. Starting proves nothing: only the probe's act rows do. On macOS the settings also turn on `enableWeakerNetworkIsolation`, which lets sandboxed commands reach the system's certificate service. It is on because a trial of these settings on a Mac, in the source copy this kit is drawn from, found `gh` failing certificate checks inside the sandbox without it and working with it. The record of that trial is not in this repository. The cost: Claude Code's settings reference says this "reduces security by opening a potential data exfiltration path through the trust service". |
| Native Windows | No sandbox exists | The settings ask Claude Code to refuse to start. Its sandboxing guide says that with this setting "Claude Code exits at startup on those machines". This kit has no run on Windows on record. Use WSL2 or a cloud session. |
| A cloud session | Not contained inside the container | Claude Code's settings reference says a session in an Anthropic-hosted environment "can start anyway, with a warning, and doesn't enforce your `sandbox.filesystem` or `sandbox.network` rules". The one cloud session probed, with the source copy this kit is drawn from, had a shell that wrote outside the project, opened the protected paths for writing and reached the network. Your own files are not there, and that is the protection. Treat anything you put in the container as readable by the agent. |

Asked for wherever Claude Code loads these settings (of these, the probe script tests
only the sandbox's no-write list):

- **File tools.** Deny rules stop the agent's Edit and Write tools changing the protected
  paths: `CLAUDE.md`, `AGENTS.md`, `README.md`, `.claude/`, `.codex/`, `.agents/`, `roles/`,
  `graphs/`, `.githooks/`, `.github/`, `.git/config` and `.git/hooks`. The
  `safety-probe` skill has a hand check for these. The same paths are on the sandbox's
  no-write list, so where the sandbox runs, a shell command that would change a file under
  one of them, a git command included, should be refused; the probe's `protected-write`
  rows test that. Your yes does not lift a deny rule: where these hold, you make the
  change yourself. A pull request can still change `.github/`: your read of the diff guards
  the test workflow.
- **Prompts.** These tools ask you first, unless you run in a mode that skips prompts:
  `CronCreate`, the scheduled-task connector's create, update and run, and the remote
  connector's create-trigger and create-session (exact names: `.claude/settings.json`). No
  rule here covers a wake, a loop, any other sub-agent, or a session or schedule started
  from a shell command. Denied outright: the `RemoteTrigger` tool, the remote connector's
  send-later, watch-url and update-trigger, browser scripting and browser batches, the
  catch-all agent, the `Workflow` tool and the `claude plugin` command.
- **Your main branch.** A GitHub ruleset, which you set up in `SETUP.md`, makes every
  change to the main branch arrive as a pull request with the tests run on it. It does not
  decide who merges: an agent using your GitHub login can merge its own pull request,
  change the ruleset, and change the test workflow in that same pull request. Only the
  contract tells it not to. An account on the ruleset's bypass list skips it, and GitHub
  may not enforce rulesets on a private repository on a free plan.

Not protected anywhere:

- **Connectors.** Mail, drives and other services the agent reaches through a connector
  are outside the sandbox. Only the permission prompt stands there.
- **Everything else the shell can read.** Only three folders are closed to reading. Any
  other file on the machine can be read, and sent to the allowed hosts.
- **Environment variables.** A sandboxed command inherits every environment variable the
  agent was started with, tokens included, and can send them to the allowed hosts. Keep a
  token out by not exporting it in the shell or profile that starts the agent: run `env`
  there first and unset what an agent should not see. Claude Code can also strip the
  credentials it recognizes from the commands it starts
  (`CLAUDE_CODE_SUBPROCESS_ENV_SCRUB=1`); this kit does not set it and has not probed it.
- **The agent's web tools.** They are not the shell and are not held to that host list.
- **Uncommitted work.** If a shell command destroys work you have not committed, nothing
  here brings it back. Claude Code's rewind restores only edits made with its file tools.
- **The contract.** `CLAUDE.md` is text. The agent is told to follow it; nothing makes it.

### Codex: asked for, not probed

`.codex/config.toml` asks for Codex's own sandbox: writes inside the workspace, no network
for commands run inside the sandbox, approval on request. Codex's web search, MCP servers
and connectors are not covered by that network setting. This kit has not probed it, and
the probe script does not reach it.

## What is inside

- `CLAUDE.md` and `AGENTS.md`: the same contract under the two names the agents read.
  `AGENTS.md` is an exact copy, so its first line also reads `# CLAUDE.md`.
- `.claude/settings.json`, `.codex/config.toml`: the platform protections this kit turns on.
  The first also sets two environment values and runs the context-size reminder after
  each tool call.
- `scripts/safety_probe.py`: tries each forbidden act from the agent's shell and reports
  PASS, FAIL or SKIP.
- `.claude/agents/`, `roles/`: two reviewers and two helpers you can ask for. `roles/` holds
  longer prompts for three of them and one for drafting a pull request description.
- `.claude/skills/`, `graphs/grill.md`: optional workflows.
- `scripts/run_tests.py`: runs the tests; GitHub runs it on each pull request. On a fresh
  copy these are the kit's own tests, so a green check says nothing yet about your code.
  It also runs Python tests you add under `tests/`; `ONBOARDING.md` step 5 says what
  other tests need.
- `scripts/cloud-setup.sh`: for a cloud environment's setup script, if you choose to use
  it. It makes `python` resolve to `python3` and does nothing else.
- `docs/`: the two notes the context-size reminder points to.
- `handoffs/auto/`: where that reminder's resume notes are kept. Reviews are filed under
  `grills/` and finished work under `work/`; each folder appears when first used.
- History from earlier versions, much of it about machinery this kit no longer has, is out
  of the tree and still in git:
  <https://github.com/C0S223/return-authorship-harness/tree/aa763e5c6b1bc7c9808bef44ccaa730ab2877167>. The file
  `work/6877-safety-cut/REPORT.md` there says what changes for a copy made from an earlier
  version.

## Feedback

Tried it? Say where it confused you or broke: open an issue at
<https://github.com/C0S223/return-authorship-harness/issues>. The repository is public, so
leave out anything private.

## License

MIT. See `LICENSE`.
