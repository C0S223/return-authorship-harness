"""Write the kit's .claude/settings.json into a project, for ADOPT.md steps 3 and 5.

    python3 <kit>/scripts/adopt_settings.py <project> [--allow-host HOST ...] [--write]

The output is the kit's settings whole, with its two README.md entries renamed to
HARNESS.md and each --allow-host host added to sandbox.network.allowedDomains.
Nothing of the project's own settings file is carried over. Without --write it
prints the output, then under NOT CARRIED OVER every setting of theirs the output
lacks, and writes nothing. With --write it writes <project>/.claude/settings.json
and nothing else. Standard library only.
"""
import argparse
import json
import re
import sys
from pathlib import Path

KIT = Path(__file__).resolve().parent.parent / ".claude" / "settings.json"
RENAMES = {"Edit(/README.md)": "Edit(/HARNESS.md)", "./README.md": "./HARNESS.md"}
MISSING = object()


class Parser(argparse.ArgumentParser):
    def error(self, message):
        self.exit(2, "adopt_settings.py: %s\n" % message)


def host(value):
    if not re.fullmatch(r"[a-z0-9]([a-z0-9.-]*[a-z0-9])?", value):
        raise argparse.ArgumentTypeError("not a plain lowercase hostname: %r" % value)
    return value


def lost(theirs, ours, path):
    """Each leaf of theirs that ours lacks, as (dotted path, value)."""
    if isinstance(theirs, dict) and theirs:
        ours = ours if isinstance(ours, dict) else {}
        for key, value in theirs.items():
            yield from lost(value, ours.get(key, MISSING), path + [key])
    elif isinstance(theirs, list) and theirs:
        ours = ours if isinstance(ours, list) else []
        for value in theirs:
            if value not in ours:
                yield ".".join(path), value
    elif ours is MISSING or theirs != ours:
        yield ".".join(path), theirs


def main():
    parser = Parser(prog="adopt_settings.py")
    parser.add_argument("project")
    parser.add_argument("--allow-host", action="append", default=[], type=host)
    parser.add_argument("--write", action="store_true")
    args = parser.parse_args()
    project = Path(args.project)
    if not project.is_dir():
        parser.error("not an existing directory: %s" % project)
    out = json.loads(KIT.read_text(encoding="utf-8"))
    out["permissions"]["deny"] = [RENAMES.get(e, e) for e in out["permissions"]["deny"]]
    fs = out["sandbox"]["filesystem"]
    fs["denyWrite"] = [RENAMES.get(e, e) for e in fs["denyWrite"]]
    domains = out["sandbox"]["network"]["allowedDomains"]
    domains += [h for h in dict.fromkeys(args.allow_host) if h not in domains]
    text = json.dumps(out, indent=2) + "\n"
    target = project / ".claude" / "settings.json"
    link = next((p for p in (target.parent, target) if p.is_symlink()), None)
    odd = next((p for p, ok in ((target.parent, Path.is_dir), (target, Path.is_file))
                if p.exists() and not ok(p)), None)
    # A hard link: writing the file would change the other path linked to it too.
    hard = target if not link and target.is_file() and target.stat().st_nlink > 1 else None
    if args.write:
        if project.resolve() == KIT.parent.parent:
            parser.error("that is the kit itself, not a project: %s" % project)
        if link:
            parser.error("will not write through a symlink: %s" % link)
        if odd:
            parser.error("will not replace what is not a %s: %s"
                         % ("folder" if odd == target.parent else "file", odd))
        if hard:
            parser.error("will not write through a hard link: %s" % hard)
        target.parent.mkdir(exist_ok=True)
        target.write_text(text, encoding="utf-8", newline="\n")
        print("wrote %s" % target)
        return
    if link:
        print("adopt_settings.py: %s is a symlink; --write will refuse it" % link,
              file=sys.stderr)
    elif odd:
        print("adopt_settings.py: %s is not a %s; --write will refuse it"
              % (odd, "folder" if odd == target.parent else "file"), file=sys.stderr)
    elif hard:
        print("adopt_settings.py: %s is a hard link; --write will refuse it" % hard,
              file=sys.stderr)
    print(text, end="")
    print("NOT CARRIED OVER")
    if odd == target:
        print("nothing read: their .claude/settings.json is not a file")
        return
    if not target.is_file():
        print("nothing: the project has no .claude/settings.json")
        return
    try:
        theirs = json.loads(target.read_bytes())
    except ValueError:
        print("all of it: their .claude/settings.json is not valid JSON")
        return
    if not isinstance(theirs, dict):
        print("all of it: their .claude/settings.json is not a JSON object")
        return
    lines = ["%s: %s" % (path, json.dumps(value)) for path, value in lost(theirs, out, [])]
    print("\n".join(lines) if lines else "nothing: every setting of theirs is in the output")


if __name__ == "__main__":
    main()
