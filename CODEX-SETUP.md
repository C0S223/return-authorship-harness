# Set up the local Codex app or CLI

**Reader: the agent helping the person.** Walk through one step at a time and explain the
result plainly. Follow `AGENTS.md`. A **STOP** requires the person's action or answer;
never perform it for them. This guide installs nothing and changes no machine setting.

What protects the person here is Codex's own sandbox and approval prompts. This kit ships
no Codex hooks and has not probed Codex: say so, and do not call the setup protected
because the configuration parses.

1. Run `codex --version`, `git --version`, `python3 --version` (or `python --version`) and
   `jq --version`. Python must be 3.11 or newer. Ubuntu 22.04 has 3.10: after
   `sudo apt update && sudo apt install python3.11` it is named `python3.11`, so use that
   name wherever a step says `python3`. Missing tools: **STOP**, say what is
   missing and let the person install it. `jq` is optional: without it the context-size
   reminder's tests are skipped.
2. Run `git remote get-url origin` and show the person the result. If it says
   `No such remote`, this copy is not on GitHub yet: say so, and that step 6 waits for a
   repository. Otherwise **STOP:** they check
   that this copy is in their own account and is private. If it is a clone of the public
   template itself, they make their own private copy on GitHub first (**Use this
   template**, then **Private**) and clone it. Then they open that copy in Codex and you
   start again at step 1. Do not alter remotes, GitHub settings or credentials. Then
   follow `SETUP.md` step 2, **A push hook left by an older copy**, with them.
3. **STOP:** have the person read `AGENTS.md` and `.codex/config.toml` before trusting the
   project. The config asks for `approval_policy = "on-request"`,
   `sandbox_mode = "workspace-write"` and `network_access = false`. That last one keeps
   commands run inside the sandbox off the network. It does not cover Codex's web search,
   MCP servers or connectors, nor a command the person approves to run outside the
   sandbox. Settings with a higher priority, or command-line flags, can override a
   project's defaults.
4. After they trust the project and restart the client, check the effective settings with
   them: CLI `/status`, or the app's permission controls, should show the same three
   values. If they differ, **STOP** and say which one.
5. Run `python3 scripts/run_tests.py` and report every failure and skip. The config keeps
   sandboxed commands off the network: if a test fails for that reason, say so. Do not
   open the network to make it pass.
6. For the GitHub ruleset on the main branch, with the person, follow `SETUP.md` step 5
   only; then return here. If `gh` cannot reach GitHub from the sandbox, treat it as not
   run, and do not ask to run it outside the sandbox: what follows rests on their report.

Finish with what was actually observed: the effective sandbox mode, approval policy and
network setting, the test result, and `SETUP.md` step 5's conclusion on the ruleset: every
change arrives as a pull request; the same except from a login on the bypass list; no pull
request required, but a red `gate` still stops a merge; could not be confirmed; or nothing
on GitHub stops a push or merge. Name anything not checked.
