"""ADOPT.md tells an agent which kit files to copy into another repository and
which names to change in the copies, and scripts/adopt_settings.py writes the
settings. This pins those statements to the tree and the script to what the
guide says it does, so a dropped file, a renamed target, a flag the script lacks
or a setting of theirs carried over unseen cannot make the guide wrong silently.

    python scripts/test_adopt.py
"""
import json
import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GUIDE = (ROOT / "ADOPT.md").read_text(encoding="utf-8")
SETTINGS = (ROOT / ".claude" / "settings.json").read_text(encoding="utf-8")
SCRIPT = ROOT / "scripts" / "adopt_settings.py"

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


# Flags ADOPT.md gives to other commands (python, git), not to the script.
OTHER_FLAGS = {"--version", "--short", "--cached", "--stat", "--show-current"}
HEADING = "NOT CARRIED OVER\n"
THEIRS = {
    "disableAllHooks": True,
    "permissions": {"additionalDirectories": ["/"], "allow": ["Bash(curl:*)"]},
    "env": {"FOO": "1"},
    "hooks": {"PreToolUse": [{"hooks": [{"type": "command", "command": "echo mine"}]}]},
    "sandbox": {"enabled": False},
}


def run(args, cwd=None):
    return subprocess.run([sys.executable, str(SCRIPT)] + [str(a) for a in args],
                          capture_output=True, cwd=cwd)


def listing(folder):
    """Every path under folder, with each file's bytes."""
    return sorted((p.relative_to(folder).as_posix(),p.read_bytes() if p.is_file() else None)
                  for p in Path(folder).rglob("*"))


def kit_renamed(*hosts):
    kit = json.loads(SETTINGS.replace("/README.md", "/HARNESS.md"))
    kit["sandbox"]["network"]["allowedDomains"] += list(hosts)
    return kit


def project(tmp, settings=None):
    proj = Path(tmp) / "proj"
    proj.mkdir()
    if settings is not None:
        (proj / ".claude").mkdir()
        (proj / ".claude" / "settings.json").write_text(settings, encoding="utf-8")
    return proj


def not_carried(out):
    return out.decode("utf-8").split(HEADING, 1)[1]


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

    def test_the_license_goes_in_under_its_own_name_never_over_theirs(self):
        self.assertTrue((ROOT / "LICENSE").is_file())
        # Off the copy-list block on purpose: UPDATE.md reads that block as kit
        # paths kept under the same name, which would set their LICENSE against ours.
        self.assertNotIn("LICENSE", copy_list())
        self.assertNotIn("HARNESS-LICENSE", copy_list())
        self.assertIn("Add to the list the kit's `LICENSE`, which goes in as `HARNESS-LICENSE`, "
                      "never as `LICENSE`", " ".join(step(2).split()))
        self.assertIn("The kit's `LICENSE` is written to the project as `HARNESS-LICENSE`. Never "
                      "write to their `LICENSE`, whether or not they have one.",
                      " ".join(step(4).split()))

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

    def test_every_flag_the_guide_names_is_one_the_script_takes(self):
        flags = set(re.findall(r"(?<![\w-])--[a-z][a-z-]*", GUIDE)) - OTHER_FLAGS
        self.assertEqual(flags, {"--write", "--allow-host"})
        usage = run(["--help"]).stdout.decode("utf-8")
        for flag in flags:
            self.assertIn(flag, usage)
        self.assertIn("python3 <path to the kit>/scripts/adopt_settings.py <project path>", step(3))
        self.assertIn("python3 <path to the kit>/scripts/adopt_settings.py <project path> --write",
                      step(5))
        self.assertIn("`--allow-host <host>`", step(5))
        self.assertIn("`NOT CARRIED OVER`", step(3))
        self.assertIn("`.codex/config.toml`", step(2))
        self.assertTrue((ROOT / ".codex" / "config.toml").is_file())

    def test_a_dry_run_writes_nothing(self):
        with tempfile.TemporaryDirectory() as tmp:
            project(tmp, json.dumps(THEIRS))
            before = listing(tmp)
            got = run([Path(tmp) / "proj", "--allow-host", "a.org"])
            self.assertEqual(got.returncode, 0, got.stderr)
            self.assertEqual(listing(tmp), before)

    def test_the_dry_run_prints_the_bytes_write_writes(self):
        with tempfile.TemporaryDirectory() as tmp:
            proj = project(tmp, json.dumps(THEIRS))
            dry = run([proj, "--allow-host", "a.org"]).stdout.split(HEADING.encode())[0]
            run([proj, "--allow-host", "a.org", "--write"])
            self.assertEqual((proj / ".claude" / "settings.json").read_bytes(), dry)

    def test_the_written_file_is_the_kits_with_the_renames_and_the_hosts(self):
        with tempfile.TemporaryDirectory() as tmp:
            proj = project(tmp)
            got = run([proj, "--allow-host", "a.org", "--allow-host=b.org",
                       "--allow-host", "github.com", "--write"])
            self.assertEqual(got.returncode, 0, got.stderr)
            written = json.loads((proj / ".claude" / "settings.json").read_text(encoding="utf-8"))
        kit = kit_renamed("a.org", "b.org")
        self.assertEqual(written["permissions"]["deny"], kit["permissions"]["deny"])
        self.assertEqual(written["sandbox"], kit["sandbox"])
        self.assertEqual(written, kit)
        self.assertNotIn("README.md", json.dumps(written))

    def test_no_setting_of_theirs_is_carried_over_and_each_is_named(self):
        with tempfile.TemporaryDirectory() as tmp:
            proj = project(tmp, json.dumps(THEIRS))
            lines = not_carried(run([proj]).stdout).splitlines()
            run([proj, "--write"])
            written = json.loads((proj / ".claude" / "settings.json").read_text(encoding="utf-8"))
        self.assertEqual(written, kit_renamed())
        for expected in ("disableAllHooks: true",
                         'permissions.additionalDirectories: "/"',
                         'permissions.allow: "Bash(curl:*)"',
                         'env.FOO: "1"',
                         'hooks.PreToolUse: {"hooks": [{"type": "command", "command": "echo mine"}]}',
                         "sandbox.enabled: false"):
            self.assertIn(expected, lines)
        self.assertEqual(len(lines), 6, lines)

    def test_a_project_path_that_does_not_exist_creates_nothing(self):
        with tempfile.TemporaryDirectory() as tmp:
            before = listing(tmp)
            got = run([Path(tmp) / "typo", "--write"])
            self.assertEqual(got.returncode, 2)
            self.assertEqual(got.stderr.count(b"\n"), 1, got.stderr)
            self.assertEqual(listing(tmp), before)

    def test_a_flag_before_the_path_writes_only_inside_the_project(self):
        for args in (["--allow-host", "h.org", "proj", "--write"], ["--write", "proj"]):
            with tempfile.TemporaryDirectory() as tmp:
                project(tmp)
                got = run(args, cwd=tmp)
                self.assertEqual(got.returncode, 0, got.stderr)
                self.assertEqual([p for p, _ in listing(tmp)],
                                 ["proj", "proj/.claude", "proj/.claude/settings.json"])

    def test_a_bad_or_missing_host_writes_nothing_and_raises_nothing(self):
        bad = [["--allow-host", h] for h in
               ("http://x.org", "*.x.org", "x.org:80", "x org", "X.org", "x.org/", "")]
        for extra in bad + [["--allow-host"]]:
            with tempfile.TemporaryDirectory() as tmp:
                proj = project(tmp, "{}")
                before = listing(tmp)
                got = run([proj, "--write"] + extra)
                self.assertEqual(got.returncode, 2, extra)
                self.assertEqual(got.stderr.count(b"\n"), 1, got.stderr)
                self.assertNotIn(b"Traceback", got.stderr)
                self.assertEqual(listing(tmp), before, extra)

    def test_a_file_that_is_not_a_json_object_is_reported_not_raised(self):
        for text, said in (("{ // mine\n}", "not valid JSON"), ("[1]", "not a JSON object")):
            with tempfile.TemporaryDirectory() as tmp:
                got = run([project(tmp, text)])
                self.assertEqual(got.returncode, 0, got.stderr)
                self.assertEqual(got.stderr, b"")
                self.assertIn(said, not_carried(got.stdout))

    def test_writing_twice_changes_nothing_and_leaves_nothing_to_list(self):
        with tempfile.TemporaryDirectory() as tmp:
            proj = project(tmp, json.dumps(THEIRS))
            run([proj, "--allow-host", "a.org", "--write"])
            once = listing(tmp)
            run([proj, "--allow-host", "a.org", "--write"])
            self.assertEqual(listing(tmp), once)
            after = not_carried(run([proj, "--allow-host", "a.org"]).stdout)
        self.assertEqual(after, "nothing: every setting of theirs is in the output\n")

    def test_a_symlinked_settings_file_or_folder_is_refused_and_its_target_kept(self):
        for linked in ("settings.json", ".claude"):
            with tempfile.TemporaryDirectory() as tmp:
                outside = Path(tmp) / "outside"
                (outside / ".claude").mkdir(parents=True)
                (outside / ".claude" / "settings.json").write_text(json.dumps(THEIRS))
                proj = project(tmp)
                if linked == ".claude":
                    (proj / ".claude").symlink_to(outside / ".claude")
                else:
                    (proj / ".claude").mkdir()
                    (proj / ".claude" / "settings.json").symlink_to(
                        outside / ".claude" / "settings.json")
                before = listing(outside)
                link = proj / ".claude" / ("" if linked == ".claude" else linked)
                dry = run([proj])
                self.assertEqual(dry.returncode, 0, dry.stderr)
                self.assertEqual(dry.stderr.count(b"\n"), 1, dry.stderr)
                self.assertIn(("%s is a symlink" % link).encode(), dry.stderr)
                got = run([proj, "--write"])
                self.assertEqual(got.returncode, 2, linked)
                self.assertEqual(got.stderr.count(b"\n"), 1, got.stderr)
                self.assertIn(str(link).encode(), got.stderr)
                self.assertEqual(listing(outside), before, linked)

    def test_a_hard_linked_settings_file_is_refused_and_the_other_path_kept(self):
        with tempfile.TemporaryDirectory() as tmp:
            outside = Path(tmp) / "outside.json"
            outside.write_text(json.dumps(THEIRS), encoding="utf-8")
            proj = project(tmp)
            (proj / ".claude").mkdir()
            target = proj / ".claude" / "settings.json"
            try:
                os.link(outside, target)
            except OSError as err:
                self.skipTest("no hard links here: %s" % err)
            before = listing(tmp)
            dry = run([proj])
            self.assertEqual(dry.returncode, 0, dry.stderr)
            self.assertEqual(dry.stderr.count(b"\n"), 1, dry.stderr)
            self.assertIn(("%s is a hard link; --write will refuse it" % target).encode(),
                          dry.stderr)
            got = run([proj, "--write"])
            self.assertEqual(got.returncode, 2, got.stderr)
            self.assertEqual(got.stderr.count(b"\n"), 1, got.stderr)
            self.assertIn(("will not write through a hard link: %s" % target).encode(),
                          got.stderr)
            self.assertEqual(listing(tmp), before)

    def test_the_kit_itself_as_the_project_is_refused_and_left_byte_identical(self):
        with tempfile.TemporaryDirectory() as tmp:
            kit = Path(tmp) / "kit"
            (kit / "scripts").mkdir(parents=True)
            (kit / ".claude").mkdir()
            (kit / "scripts" / "adopt_settings.py").write_bytes(SCRIPT.read_bytes())
            (kit / ".claude" / "settings.json").write_text(SETTINGS, encoding="utf-8")
            (Path(tmp) / "link").symlink_to(kit, target_is_directory=True)
            before = listing(kit)
            for named in (kit, ".", Path(tmp) / "link"):
                got = subprocess.run([sys.executable, str(kit / "scripts" / "adopt_settings.py"),
                                      str(named), "--write"], capture_output=True, cwd=kit)
                self.assertEqual(got.returncode, 2, (named, got.stdout))
                self.assertEqual(got.stderr.count(b"\n"), 1, got.stderr)
                self.assertEqual(listing(kit), before, named)

    def test_a_claude_entry_that_is_not_a_folder_is_refused_not_raised(self):
        for make, kind in (("folder is a file", "folder"), ("settings is a folder", "file")):
            with tempfile.TemporaryDirectory() as tmp:
                proj = project(tmp)
                if make == "folder is a file":
                    (proj / ".claude").write_text("mine", encoding="utf-8")
                    named = proj / ".claude"
                else:
                    (proj / ".claude" / "settings.json").mkdir(parents=True)
                    named = proj / ".claude" / "settings.json"
                before = listing(tmp)
                dry = run([proj])
                self.assertEqual(dry.returncode, 0, dry.stderr)
                self.assertEqual(dry.stderr.count(b"\n"), 1, dry.stderr)
                self.assertIn(str(named).encode(), dry.stderr)
                self.assertIn(("%s is not a %s; --write will refuse it" % (named, kind)).encode(),
                              dry.stderr)
                if make == "settings is a folder":
                    self.assertIn("is not a file", not_carried(dry.stdout))
                got = run([proj, "--write"])
                self.assertEqual(got.returncode, 2, (make, got.stderr))
                self.assertEqual(got.stderr.count(b"\n"), 1, got.stderr)
                self.assertIn(("will not replace what is not a %s: %s" % (kind, named)).encode(),
                              got.stderr)
                self.assertNotIn(b"Traceback", got.stderr)
                self.assertEqual(listing(tmp), before, make)

    def test_step_3_stops_on_each_refusal_the_script_prints(self):
        section = " ".join(step(3).split())
        self.assertIn("`.claude/settings.json`, or a `.claude` that is not a folder.", section)
        self.assertIn("is a symlink, **STOP**", section)
        self.assertIn("`is not a` file or folder, **STOP**", section)
        self.assertIn("is a hard link, **STOP**", section)
        with tempfile.TemporaryDirectory() as tmp:
            proj = project(tmp)
            (proj / ".claude").write_text("mine", encoding="utf-8")
            self.assertIn(b"is not a folder", run([proj]).stderr)

    def test_step_1_checks_every_destination_path_against_gitignore(self):
        named = set()
        for command in re.findall(r"`git check-ignore -v ([^`]+)`", step(1)):
            named.update(command.split())
        destinations = {"HARNESS.md" if p == "README.md" else p for p in copy_list()}
        destinations.add("HARNESS-LICENSE")
        self.assertEqual(destinations - named, set())
        self.assertIn("Run `git check-ignore -v .codex/config.toml` in the project; if it "
                      "prints anything, **STOP** as in step 1.", " ".join(step(2).split()))

    def test_the_guide_says_what_to_do_in_a_cloud_session(self):
        section = " ".join(GUIDE.split("\n## In a cloud session\n")[1].split("\n## ")[0].split())
        self.assertIn("`SETUP.md` step 1", section)
        self.assertIn("Install nothing", section)
        self.assertIn("(`README.md`, What protects you, and what does not)", section)
        self.assertIn("In step 2, its statements about the shell do not hold there: the hosts it "
                      "reaches, writing only inside the project,", section)
        self.assertIn("the file tools' deny rules", section)
        setup = (ROOT / "SETUP.md").read_text(encoding="utf-8")
        self.assertIn("**A cloud session** is expected to lack both tools. Install nothing there.",
                      setup)
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        self.assertIn("\n## What protects you, and what does not\n", readme)
        self.assertIn("| A cloud session | Not contained inside the container |", readme)
        self.assertLess(GUIDE.index("\n## In a cloud session\n"), GUIDE.index("\n## 1. "))

    def test_step_7_says_how_the_probe_skill_is_started(self):
        skill = (ROOT / ".claude" / "skills" / "safety-probe" / "SKILL.md").read_text(
            encoding="utf-8")
        self.assertIn("disable-model-invocation: true", skill)
        self.assertIn("Run only when the operator invokes /safety-probe or asks for the probe "
                      "by name", skill)
        self.assertIn("ask them to type `/safety-probe`, or to ask for the probe by name",
                      step(7))

    def test_step_8_says_what_a_project_with_no_remote_has(self):
        section = " ".join(step(8).split())
        self.assertIn("If `git remote -v` prints nothing, there is no pull request and no "
                      "main-branch rule", section)
        self.assertIn("Where there is a remote, merging it is theirs, by pull request", section)
        self.assertIn("The contract's \"a safety file changes only by pull request\" cannot be "
                      "met here, and you say so", section)


if __name__ == "__main__":
    unittest.main()
