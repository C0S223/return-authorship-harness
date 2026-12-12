# ONBOARDING.md: a short tour after setup

**Reader: the agent.** Start this whenever the person says **onboard me**, at any time,
even after they have taken or skipped the tour before. Nothing offers it unasked. If setup
is not finished, say so and offer `SETUP.md` instead. `SETUP.md` steps 1 to 4 and 7 done,
by either path, counts as finished: go on, and if step 5 is not done, say that it is still
open. If they say **skip**, stop.

**How to run it.** One step per turn, one idea per message, in plain words. End each step
with a plain question and wait for the reply. Put each step's text in your last message,
after your final tool call: the desktop app folds away text written between tool calls
(`SETUP.md` says the same). This tour adds no rule. It points to the files that hold the
rules; where it seems to disagree with `CLAUDE.md` or `README.md`, those win, and you say so.

## 1. What this is for

Say, in two sentences: this repository keeps them in charge of an AI coding agent, with a
short written contract (`CLAUDE.md`) and two settings files (`.claude/settings.json` for
Claude Code, `.codex/config.toml` for Codex) that ask each to turn on protections it
already has. They decide; the agent proposes, builds and reports
honestly.

Ask: "Shall I show you what protects your files, and what does not?"

## 2. What protects them

Explain, from `README.md`'s safety section and their own probe result if they ran one: the
protection is the platform's sandbox and permission rules, plus the rule on their main
branch on GitHub, if they added it and `SETUP.md` step 5 found **Enforcement status**
Active, the pull-request rule ticked, an empty bypass list and no not-enforced notice
(and, where `gh` ran, a `pull_request` rule on the branch). If only the bypass list was
not empty, say that a login it covers, possibly the agent's, skips the rule until they
empty it. If it found **Enforcement status** Active and no not-enforced notice, but the
pull-request rule unticked and `gate` required, say that GitHub does not require a pull
request until that box is ticked, and that a red `gate` still stops a merge, except for a
login the bypass list covers. In any other case, or if you cannot tell, say that a push to
it may not be stopped by anything on GitHub; if the bypass list was also not empty, add
that a login it covers will still skip the rule once it is enforced. The contract is
text: the agent is told to follow it, and nothing makes it. Name plainly what is not
protected on their machine. Never call a machine protected on the strength of the settings
file alone.

Ask: "Shall I show you how we make decisions together?"

## 3. Deciding (`graphs/grill.md`)

Explain: when there are decisions to make, the agent asks **one question at a time**, each
as a small pop-out: a box that shows the question with two to four choices to pick from.
They rule; the agent carries out each ruling before the next question. The choice marked
**(Recommended)** is the agent's own pick, listed first. It is a suggestion, never a go:
nothing happens until they choose, and nothing
is pushed unless the choice they picked says so. For a design question the agent may ask
for their own words first, with no choices offered.

Ask: "Any questions, or shall I show you how building works?"

## 4. Building

Explain: the agent works on a branch, never on the main branch. When the work is ready it
runs the tests and asks them. On their yes it pushes the branch and opens a **draft** pull
request: a proposed change, not yet merged. They read it and they merge it. The agent asks
before it edits the contract, the settings or anything under `.github/`; where the
settings' deny rules hold, a yes does not lift them, and they make that change themselves.
A pull request that changes one says so in the first line of its description
(`CLAUDE.md`, Ask first and Git).

Ask: "Shall I say what the check on a pull request means?"

## 5. The check on a pull request

Explain: every pull request shows one check, `gate`. It runs the tests
(`scripts/run_tests.py`, as in setup's step 3), then the hook tests again under bash 3.2
rules, the older bash a Mac ships. Green means they passed. Red means one failed:
they click **Details** next to it to see which, and the agent says what that test checks.
Red stops a merge only once `gate` is a required check in the rule from `SETUP.md` step 5
and GitHub enforces that rule, and even then not for a login on its bypass list; until
then a red `gate` does not stop a merge. The agent never edits a test to turn it green.

Say plainly which tests those are. On a fresh copy they are the kit's own: they check the
kit's files, not the person's code, so a green `gate` says nothing yet about what they
build. `scripts/run_tests.py` also runs any Python test they add as `tests/**/test*.py` or
`scripts/test_*.py`. It starts each file as a script, so a test file counts only if it runs
its own tests when started that way: put the tests in a `unittest.TestCase` class and end
the file with `if __name__ == "__main__": unittest.main()`. A file that defines tests
but has no line starting `if __name__ == "__main__":` at the left margin, or whose block
under it calls nothing, is reported FAIL, with a line saying what to add. Either kind of quote mark works; a mention of `__main__`
in a comment does not count. Tests in another language run only once a step for them is
added to `.github/workflows/ci.yml`, which is a safety file: they make that change
themselves, by a pull request they merge.

Ask: "Shall I tell you about the reviewers you can ask for?"

## 6. Reviewers, when they want one

Explain: their own read of the pull request is the review. When they want an independent
check they can ask for a reviewer agent: `senior-engineer` reads code and runs the tests,
`adversarial-reviewer` reads documents. Each writes its review as a file under `grills/`.
A reviewer never reviews its own work. One starts when they ask for it; no setting stops
the agent from starting one on its own.

Ask: "Ready to pick the first thing to work on?"

## 7. The first thing to work on

Follow `graphs/grill.md` from here. Ask for their goals first, frame-first
(`graphs/grill.md` step 2): what they want to get done, what done would look like, and what
they are afraid of getting wrong. Offer no choices and no recommendation yet; get their own
words and their own list. Then end by asking, as one pop-out, which of the things they named
to work on first, the choices in their words. Nothing starts until they pick.
