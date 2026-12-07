"""The board add-on's claim error mapping (addons/board).

claim_item answers CLAIM REFUSED for a bad argument and CLAIMS UNAVAILABLE for
anything else. The mapping keys on CHECK constraint names, so a renamed
constraint would silently turn a refusal back into "state unknown".

- test_rules_match_constraints: the names in CLAIM_FIELD_RULES (index.ts) are
  exactly the claims CHECK constraints a caller can fail (claims.sql). Stdlib.
- test_mapping_under_node: runs the handler block from index.ts, unchanged,
  on the error messages PostgreSQL returns. Needs Node 22.6+ for
  --experimental-strip-types; skipped, and said so, without it.
"""
import json
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BOARD = ROOT / "addons" / "board"
INDEX = BOARD / "supabase" / "functions" / "board-mcp" / "index.ts"
CLAIMS_SQL = BOARD / "supabase" / "migrations" / "20261003181000_claims.sql"

# The one CHECK the caller cannot reach: the function sets state itself.
NOT_CALLER_SET = {"claims_state_check"}


def rule_names():
    src = INDEX.read_text(encoding="utf-8")
    block = re.search(r"const CLAIM_FIELD_RULES[^{]*\{(.*?)\n\s*\};", src, re.S)
    assert block, "CLAIM_FIELD_RULES not found in index.ts"
    return set(re.findall(r"^\s*([a-z_]+):", block.group(1), re.M))


def handler_block():
    lines = INDEX.read_text(encoding="utf-8").splitlines()
    start = next(i for i, l in enumerate(lines) if "const CLAIM_FIELD_RULES" in l)
    msg = next(i for i, l in enumerate(lines) if "CLAIMS UNAVAILABLE: state unknown" in l)
    end = next(i for i in range(msg, len(lines)) if lines[i].strip() == "};")
    return "\n".join(lines[start:end + 1])


def node_strips_types():
    node = shutil.which("node")
    if not node:
        return None
    probe = subprocess.run([node, "--experimental-strip-types", "-e", "const x: number = 1"],
                           capture_output=True, text=True)
    return node if probe.returncode == 0 else None


def pg_check(name):
    return f'new row for relation "claims" violates check constraint "{name}"'


class ClaimErrors(unittest.TestCase):
    def test_rules_match_constraints(self):
        sql = CLAIMS_SQL.read_text(encoding="utf-8")
        checks = set(re.findall(r"constraint (claims_[a-z_]+_check) check", sql))
        self.assertTrue(checks, "no CHECK constraints found in claims.sql")
        self.assertEqual(rule_names(), checks - NOT_CALLER_SET)

    def test_mapping_under_node(self):
        node = node_strips_types()
        if not node:
            self.skipTest("Node 22.6+ (--experimental-strip-types) not found")
        cases = [["23514", pg_check(n), True] for n in sorted(rule_names())] + [
            ["23514", pg_check("claims_state_check"), False],
            ["22021", 'invalid byte sequence for encoding "UTF8": 0x00', True],
            ["P0001", "ttl_min must be 1..1440, got -5", False],
            ["42501", "permission denied for table claims", False],
            ["", "fetch failed", False],
        ]
        script = (
            "const claimText = (t: string, _e = false) => t;\n"
            "const boardLogFailure = (..._a: unknown[]) => {};\n"
            + handler_block() + "\n"
            + f"const cases = {json.dumps(cases)};\n"
            "const out = cases.map(([code, message]) =>"
            " claimUnavailable('claim_item', 0, { code, message }));\n"
            "out.push(claimUnavailable('claim_item', 0, undefined));\n"
            "console.log(JSON.stringify(out));\n"
        )
        with tempfile.TemporaryDirectory() as d:
            f = Path(d) / "mapping.ts"
            f.write_text(script, encoding="utf-8")
            run = subprocess.run([node, "--experimental-strip-types", str(f)],
                                 capture_output=True, text=True)
        self.assertEqual(run.returncode, 0, run.stderr)
        out = json.loads(run.stdout.strip().splitlines()[-1])
        for (code, message, want_refused), got in zip(cases, out):
            with self.subTest(code=code, message=message):
                self.assertEqual(got.startswith("CLAIM REFUSED: "), want_refused, got)
                self.assertNotIn(message, got)
                if not want_refused:
                    self.assertTrue(got.startswith("CLAIMS UNAVAILABLE: "), got)
        self.assertTrue(out[-1].startswith("CLAIMS UNAVAILABLE: "), out[-1])


if __name__ == "__main__":
    unittest.main()
