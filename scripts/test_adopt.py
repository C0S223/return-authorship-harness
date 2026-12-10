"""ADOPT.md tells an agent which kit files to copy into another repository and
which names to change in the copies, and scripts/adopt_settings.py merges the
settings. This pins those statements to the tree and the merge to its contract,
so a dropped file, a renamed target or a lost settings key cannot make the guide
wrong silently.

    python scripts/test_adopt.py
"""
import json
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GUIDE = (ROOT / "ADOPT.md").read_text(encoding="utf-8")
SETTINGS = (ROOT / ".claude" / "settings.json").read_text(encoding="utf-8")
MERGER = ROOT / "scripts" / "adopt_settings.py"

# The list is the guide's to change, but only together with this test.
EXPECTED = [
    "CLAUDE.md",
    "AGENTS.md",
    "README.md",
    ".claude/settings.json",
    ".claude/hooks/auto-compact/check.sh",
    ".claude/hooks/auto-compact/resume.sh",
    ".claude/skills/safety-probe/SKILL.md",
    ".claude/agents/adversarial-reviewer.md",
    ".claude/agents/senior-engineer.md",
    "roles/senior-engineer.md",
    "scripts/safety_probe.py",
    "docs/auto-compact-runbook.md",
    "docs/conventions/handoff-read-side.md",
    "handoffs/auto/.gitkeep",
]


def copy_list():
    block = re.search(r"```copy-list\n(.*?)```", GUIDE, re.S)
    return block.group(1).split() if block else []


def step(n):
    return GUIDE.split("\n## %d. " % n)[1].split("\n## ")[0]


def key_paths(value, path=()):
    """Every dict key path, and every list element under its list's path."""
    if isinstance(value, dict):
        for k, v in value.items():
            yield path + (k,)
            yield from key_paths(v, path + (k,))
    elif isinstance(value, list):
        for v in value:
            yield path + (json.dumps(v, sort_keys=True),)


class Adopt(unittest.TestCase):
    def test_the_copy_list_is_exactly_the_expected_one(self):
        self.assertEqual(copy_list(), EXPECTED)

    def test_every_listed_file_exists(self):
        self.assertEqual([p for p in EXPECTED if not (ROOT / p).is_file()], [])

    def test_every_hook_script_the_settings_run_is_listed(self):
        commands = [
            hook["command"]
            for groups in json.loads(SETTINGS)["hooks"].values()
            for group in groups
            for hook in group["hooks"]
        ]
        scripts = set(re.findall(r"\$CLAUDE_PROJECT_DIR/([\w./-]+)", " ".join(commands)))
        self.assertTrue(scripts, "no hook script found in the settings")
        self.assertEqual(scripts - set(copy_list()), set())

    def test_the_readme_goes_in_as_harness_md(self):
        self.assertIn("`README.md`, which goes in as `HARNESS.md`", step(2))
        self.assertIn("`README.md` is written to the project as `HARNESS.md`", step(4))
        self.assertIn("'**In this project:** this page is copied from the kit", step(4))
        self.assertIn("Change that one name to `HARNESS.md`", step(4))
        self.assertIn("it means `HARNESS.md`.", step(4))

    def test_the_contract_section_the_guide_names_holds_the_readme(self):
        name = re.search(r'the section "([^"]+)" names `README.md`', step(4)).group(1)
        contract = (ROOT / "CLAUDE.md").read_text(encoding="utf-8")
        self.assertEqual(contract.count("README.md"), 1)
        section = contract.split("\n## %s\n" % name)[1].split("\n## ")[0]
        self.assertIn("README.md", section)

    def test_the_settings_entries_the_guide_quotes_are_the_real_ones(self):
        quoted = re.findall(r'`("[^"`]*README\.md[^"`]*")`', step(5))
        self.assertEqual(sorted(quoted), sorted(['"Edit(/README.md)"', '"./README.md"']))
        self.assertEqual(SETTINGS.count("README.md"), 2)
        for q in quoted:
            self.assertEqual(SETTINGS.count(q), 1, q)

    def test_the_guide_runs_the_merge_script_and_offers_codex(self):
        self.assertTrue(MERGER.is_file())
        self.assertIn("python3 <path to the kit>/scripts/adopt_settings.py <project path>", step(3))
        self.assertIn("--write", step(5))
        self.assertIn("`.codex/config.toml`", step(2))
        self.assertTrue((ROOT / ".codex" / "config.toml").is_file())

    def test_the_merge_keeps_every_key_of_both_and_renames_the_readme(self):
        theirs = {
            "permissions": {
                "allow": ["Bash(npm test)"],
                "deny": ["Bash(rm:*)"],
                "defaultMode": "acceptEdits",
                "additionalDirectories": ["../shared"],
            },
            "sandbox": {
                "enabled": False,
                "excludedCommands": ["docker"],
                "network": {"allowedDomains": ["example.org"]},
            },
            "env": {"PYTHONUTF8": "0", "FOO": "1"},
            "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "echo hi"}]}]},
            "model": "opus",
        }
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / ".claude" / "settings.json"
            target.parent.mkdir()
            target.write_text(json.dumps(theirs), encoding="utf-8")
            run = subprocess.run(
                [sys.executable, str(MERGER), tmp, "--allow-host", "npm.example.com", "--write"],
                capture_output=True, text=True)
            self.assertEqual(run.returncode, 0, run.stderr)
            merged = json.loads(target.read_text(encoding="utf-8"))
        kit = json.loads(SETTINGS.replace("/README.md", "/HARNESS.md"))
        got = set(key_paths(merged))
        self.assertEqual(set(key_paths(kit)) - got, set())
        their_paths = set(key_paths(theirs))
        # A scalar they set that the kit also sets keeps its path, with the kit's value.
        self.assertEqual(their_paths - got, set())
        self.assertNotIn("README.md", json.dumps(merged))
        self.assertIn("npm.example.com", merged["sandbox"]["network"]["allowedDomains"])
        self.assertIs(merged["sandbox"]["enabled"], True)
        self.assertIs(merged["permissions"]["blockWritesOutsideWorkingDirectories"], True)
        self.assertEqual(merged["env"]["PYTHONUTF8"], "1")
        for expected in ("RULE sandbox.enabled: theirs false",
                         "RULE env.PYTHONUTF8:",
                         'RULE permissions.allow: theirs "Bash(npm test)"',
                         'RULE permissions.defaultMode: theirs "acceptEdits"',
                         "RULE sandbox.excludedCommands:"):
            self.assertIn(expected, run.stdout)

    def test_the_merge_without_a_settings_file_writes_the_kits_renamed(self):
        with tempfile.TemporaryDirectory() as tmp:
            run = subprocess.run([sys.executable, str(MERGER), tmp, "--write"],
                                 capture_output=True, text=True)
            self.assertEqual(run.returncode, 0, run.stderr)
            merged = json.loads((Path(tmp) / ".claude" / "settings.json").read_text(encoding="utf-8"))
        self.assertEqual(merged, json.loads(SETTINGS.replace("/README.md", "/HARNESS.md")))


if __name__ == "__main__":
    unittest.main()
