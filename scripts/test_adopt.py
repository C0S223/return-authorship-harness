"""ADOPT.md tells an agent which kit files to copy into another repository and
which names to change in the copies. This pins those statements to the tree, so
a renamed file or a second `README.md` mention cannot make the guide wrong
silently.

    python scripts/test_adopt.py
"""
import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GUIDE = (ROOT / "ADOPT.md").read_text(encoding="utf-8")
SETTINGS = (ROOT / ".claude" / "settings.json").read_text(encoding="utf-8")


def copy_list():
    block = re.search(r"```copy-list\n(.*?)```", GUIDE, re.S)
    return block.group(1).split() if block else []


class Adopt(unittest.TestCase):
    def test_every_listed_file_exists(self):
        paths = copy_list()
        self.assertTrue(paths, "no copy-list block found in ADOPT.md")
        self.assertEqual([p for p in paths if not (ROOT / p).is_file()], [])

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

    def test_the_renames_the_guide_describes_match_the_tree(self):
        # Step 5: the settings name the README in exactly these two places.
        self.assertEqual(SETTINGS.count("README.md"), 2)
        self.assertEqual(SETTINGS.count('"Edit(/README.md)"'), 1)
        self.assertEqual(SETTINGS.count('"./README.md"'), 1)
        # Step 4: the contract names it once, under the heading the guide gives.
        contract = (ROOT / "CLAUDE.md").read_text(encoding="utf-8")
        self.assertEqual(contract.count("README.md"), 1)
        section = contract.split("## What actually protects you")[1].split("\n## ")[0]
        self.assertIn("README.md", section)


if __name__ == "__main__":
    unittest.main()
