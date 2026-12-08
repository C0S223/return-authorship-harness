#!/usr/bin/env python3
"""The auto-compact hooks keep to what macOS's /bin/bash (3.2) can run.

Why: check.sh once wrote its state with ${RAW0/"$OLD"/"..."}. Bash 3.2 keeps
quotes in a pattern substitution's replacement literally, so the hook wrote
broken JSON and repeated the reminder (fixed in b56f5af). A run on a Mac with
bash 3.2.57 found that test_auto_compact.sh, as `run_tests.py` runs it, does not
fail if that bug returns.

What this proves, on the installed bash:
- Behaviour. Bash 4.3 and later emulate the old rule when BASH_COMPAT is 4.2 or
  lower: the replacement inside a double-quoted ${x/pat/rep} keeps its quotes.
  The two tick writes in check.sh run under BASH_COMPAT=3.2, and the state file
  must still be valid JSON holding the right tick. A canary first checks that
  this bash really keeps the quotes in that mode; if not, the case skips loudly.
  On a real bash 3.2 the canary passes natively and the case runs there too.
- Syntax. A text scan of the hook scripts for the known-bad construct and for
  syntax newer than 3.2 that BASH_COMPAT does not refuse (bash 5 accepts
  declare -A and mapfile in any compat mode).

What it does not prove: it is not a run on bash 3.2. The compat mode emulates
the rules bash documents, not every 3.2 difference. The scan is a text matcher
over single lines: it misses a construct split across lines or spelled outside
its listed rows, and a replacement whose first quote comes after a `}`, such as
${x/a/${y}"z"}. It names only the rows below.

Point it at another copy of the hooks with AC_DIR, as test_auto_compact.sh does.
"""
import json
import os
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
D = Path(os.environ.get("AC_DIR") or ROOT / ".claude" / "hooks" / "auto-compact")
if not D.is_absolute():
    D = ROOT / D
BASH = shutil.which("bash")

_NAME = r"([A-Za-z_][A-Za-z0-9_]*|[0-9]+|[@*])"
_DECL = r"\b(declare|typeset|local|readonly)(\s+-[a-zA-Z]+)*\s+-[a-zA-Z]*"
# name: (pattern, [every spelling it must catch]). The rows other than the
# first are carried from the scan this kit had in tests/test_log_escape.py.
ROWS = {
    "quote in a pattern substitution's replacement (kept literally by 3.2)": (
        r"\$\{" + _NAME + r"(\[[^]]*\])?//?" + r"""("(\\.|[^"\\])*"|'[^']*'|[^/"'}])*/[^}"']*["']""",
        ['printf %s "${RAW0/"$OLD"/"${BASH_REMATCH[1]}$1 $(( N0 + 1 )) $T0\\""}"',
         'printf %s "${RAW0/"${BASH_REMATCH[0]}"/"$TICK"}"', "K=\"${x//a/'b'}\"",
         'K="${x/a/b"c"}"', 'K="${a[0]/#x/"y"}"']),
    "associative array or declare -g, 4.0/4.2": (_DECL + "[Ag]",
        ["local -A seen", "declare -gA m", "typeset -r -A m", "declare -g G=1"]),
    "mapfile, readarray or coproc, 4.0": (r"\b(mapfile|readarray|coproc)\b",
        ["mapfile -t L < f", "readarray L", "coproc cat"]),
    "case modification, 4.0": (r"\$\{" + _NAME + r"(\[[^]]*\])?(,,?|\^\^?)",
        ['x="${x,,}"', 'K="${1,,}"', 'K="${x^}"', 'K="${a[0]^^}"']),
    "&>>, 4.0": (r"&>>", ["echo x &>> f", 'OUT="$(cmd &>> f)"']),
    "|&, 4.0": (r"\|&(?![]])", ["cmd |& tee f", "cmd|&tee f"]),
    "negative array index, 4.3": (r"\$\{[#!]?[A-Za-z_][A-Za-z0-9_]*\[\s*-|"
                                  r"(^|[\s;&|(])[A-Za-z_][A-Za-z0-9_]*\[\s*-[^]]*\]\+?=",
        ['echo "${a[-1]}"', 'K="${a[-$n]}"', "a[-1]=x", 'K="${#a[-1]}"']),
}

# Valid 3.2 lines near the rows, among them the hooks' own current spellings.
LOOKALIKES = [
    'case "${RAW0//[[:space:]]/}" in', 'echo "${x/#a/b}"', 'K="${x//[-]/_}"',
    'printf "%s%s%s" "${RAW0%%"$M"*}" "$TICK" "${RAW0#*"$M"}"', 'x="${x:-a}"',
    'x="${a[${#a[@]}-1]}"', "RE='[^|;&]'", "a[-_]*", "local x=1", "declare -r x=1",
    'M="${BASH_REMATCH[0]}"  # split, not ${/}: see the bash 3.2 note above',
]


def scan(paths):
    hits = []
    for p in paths:
        for n, line in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
            if line.lstrip().startswith("#"):
                continue
            hits += ["%s:%d %s: %s" % (p.name, n, name, line.strip()[:80])
                     for name, (pat, _) in ROWS.items() if re.search(pat, line)]
    return hits


class HookSyntaxScan(unittest.TestCase):
    def test_each_row_catches_every_listed_spelling(self):
        for name, (pat, examples) in ROWS.items():
            for ex in examples:
                with self.subTest(name=name, example=ex):
                    self.assertRegex(ex, pat)

    def test_lookalikes_are_not_flagged(self):
        for line in LOOKALIKES:
            for name, (pat, _) in ROWS.items():
                with self.subTest(line=line, name=name):
                    self.assertNotRegex(line, pat)

    def test_no_hook_uses_a_listed_construct(self):
        hooks = sorted(D.glob("*.sh"))
        self.assertIn("check.sh", [h.name for h in hooks])
        self.assertEqual(scan(hooks), [])


@unittest.skipIf(BASH is None or shutil.which("jq") is None, "bash or jq not on PATH")
class TickWritesUnderBash32Rules(unittest.TestCase):
    def setUp(self):
        env = dict(os.environ, BASH_COMPAT="3.2")
        canary = subprocess.run([BASH, "-c", """R=axb; echo "${R/x/"Y"}" """],
                                capture_output=True, text=True, env=env).stdout.strip()
        if canary != 'a"Y"b':
            self.skipTest("this bash does not emulate 3.2's replacement quoting "
                          "(BASH_COMPAT=3.2 printed %r)" % canary)
        t = Path(tempfile.mkdtemp(prefix="bash32-tick-"))
        self.addCleanup(shutil.rmtree, t, ignore_errors=True)
        self.state, self.transcript = t / "state.json", t / "t.jsonl"
        self.transcript.write_text(json.dumps({"isSidechain": False, "message": {"usage": {
            "input_tokens": 1000, "cache_creation_input_tokens": 9000,
            "cache_read_input_tokens": 90000}}}) + "\n", encoding="utf-8")
        self.env = dict(env, AUTO_COMPACT_STATE_FILE=str(self.state),
                        CLAUDE_CODE_AUTO_COMPACT_WINDOW="350000")

    def call(self, every):
        payload = json.dumps({"session_id": "sB", "transcript_path": str(self.transcript)})
        r = subprocess.run([BASH, str(D / "check.sh")], input=payload, capture_output=True,
                           text=True, env=dict(self.env, AUTO_COMPACT_CHECK_EVERY=every))
        self.assertEqual(r.returncode, 0, r.stderr)

    def tick(self):
        raw = self.state.read_text(encoding="utf-8")
        try:
            return json.loads(raw).get("@ac-tick")
        except ValueError:
            self.fail("state file is not JSON: %r" % raw)

    def test_the_gate_bumps_the_tick_and_keeps_json(self):
        self.state.write_text("{}", encoding="utf-8")
        self.call("8")  # seeds the tick by insertion
        self.call("8")  # sampled out: rewrites the tick in place
        self.assertEqual(self.tick(), "sB 1 100000")

    def test_a_reseed_over_an_old_tick_keeps_json(self):
        self.state.write_text('{"@ac-tick": "old 0 1"}', encoding="utf-8")
        self.call("1")  # does the work and replaces the old tick
        self.assertEqual(self.tick(), "sB 0 100000")


if __name__ == "__main__":
    unittest.main()
