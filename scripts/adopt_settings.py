"""Merge the kit's .claude/settings.json into a project's, for ADOPT.md step 5.

    python3 <kit>/scripts/adopt_settings.py <project> [--allow-host HOST ...] [--write]

Every key from both files survives. Lists are joined (the kit's entries first, then
theirs that are not already there). Where both set the same key to different values,
the kit's value is kept and the line is printed under RULE for the person to rule on.
The kit's two README.md entries are renamed to HARNESS.md. Without --write it only
prints the merged file and the RULE lines; with --write it writes the file.
Standard library only.
"""
import json
import sys
from pathlib import Path

KIT = Path(__file__).resolve().parent.parent / ".claude" / "settings.json"
RENAMES = {"Edit(/README.md)": "Edit(/HARNESS.md)", "./README.md": "./HARNESS.md"}


def merge(kit, theirs, path, rule):
    if isinstance(kit, dict) and isinstance(theirs, dict):
        out = dict(kit)
        for key, value in theirs.items():
            out[key] = merge(kit[key], value, path + [key], rule) if key in kit else value
        return out
    if isinstance(kit, list) and isinstance(theirs, list):
        return kit + [v for v in theirs if v not in kit]
    if kit != theirs:
        rule.append("%s: theirs %s, kit's %s kept"
                    % (".".join(path), json.dumps(theirs), json.dumps(kit)))
    return kit


def main(argv):
    write = "--write" in argv
    argv = [a for a in argv if a != "--write"]
    hosts = [argv[i + 1] for i, a in enumerate(argv) if a == "--allow-host"]
    project = Path(argv[0])
    kit = json.loads(KIT.read_text(encoding="utf-8"))
    kit["permissions"]["deny"] = [RENAMES.get(e, e) for e in kit["permissions"]["deny"]]
    fs = kit["sandbox"]["filesystem"]
    fs["denyWrite"] = [RENAMES.get(e, e) for e in fs["denyWrite"]]
    domains = kit["sandbox"]["network"]["allowedDomains"]
    domains += [h for h in hosts if h not in domains]
    target = project / ".claude" / "settings.json"
    theirs = json.loads(target.read_text(encoding="utf-8")) if target.is_file() else {}
    rule = []
    merged = merge(kit, theirs, [], rule)
    for entry in theirs.get("permissions", {}).get("allow", []):
        rule.append("permissions.allow: theirs %s kept; check it does not lift a kit deny"
                    % json.dumps(entry))
    if "defaultMode" in theirs.get("permissions", {}):
        rule.append("permissions.defaultMode: theirs %s kept; check it does not skip prompts"
                    % json.dumps(theirs["permissions"]["defaultMode"]))
    for key in theirs.get("sandbox", {}):
        rule.append("sandbox.%s: theirs is in the merged file; rule on it" % key)
    text = json.dumps(merged, indent=2) + "\n"
    if write:
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text, encoding="utf-8")
        print("wrote %s" % target)
    else:
        print(text, end="")
    for line in rule:
        print("RULE " + line)


if __name__ == "__main__":
    main(sys.argv[1:])
