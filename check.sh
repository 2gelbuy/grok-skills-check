#!/usr/bin/env bash
# Check that Grok Build installs a skills repo and discovers every SKILL.md in it.
# Usage: check.sh [repo-path]   (default: current directory)
set -euo pipefail

repo="$(cd "${1:-.}" && pwd)"
command -v grok >/dev/null || { echo "grok CLI not found (install: curl -fsSL https://x.ai/cli/install.sh | bash)" >&2; exit 2; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home" "$work/cwd"

# Isolated Grok home: no user config, no Claude/Cursor skills leaking in.
export HOME="$work/home"
export GROK_CLAUDE_SKILLS_ENABLED=false GROK_CURSOR_SKILLS_ENABLED=false

echo "grok $(grok --version | awk '{print $2}')"
if [ -d "$repo/.claude-plugin" ] || [ -d "$repo/.grok-plugin" ]; then
  grok plugin validate "$repo"
fi
grok plugin install "$repo" --trust >/dev/null
(cd "$work/cwd" && grok inspect --json) > "$work/inspect.json"

python3 - "$repo" "$work/inspect.json" <<'PY'
import json, pathlib, re, sys
repo, inspect = pathlib.Path(sys.argv[1]), json.load(open(sys.argv[2]))
skills = [s for s in inspect.get("skills", []) if (s.get("source") or {}).get("type") == "plugin"]
by_path = {}
for s in skills:
    path = s["source"].get("path", "")
    by_path[path] = s

def frontmatter(text):
    m = re.match(r"---\s*\n(.*?)\n---\s*(\n|$)", text, re.S)
    if not m:
        return None
    keys = {}
    for line in m.group(1).splitlines():
        k = re.match(r"([A-Za-z_-]+):\s*(.*)$", line)
        if k:
            keys[k.group(1)] = k.group(2).strip()
    return keys

SKIP_DIRS = {"template", "templates", "test", "tests", "fixtures", "example", "examples"}
files, extra = [], []
for f in sorted(repo.rglob("SKILL.md")):
    parts = f.relative_to(repo).parts[:-1]
    if ".git" in parts:
        continue
    # Copies for other agents (.cursor/, .agents/, ...) and templates count only if Grok picks them up.
    if any(p.startswith(".") or p.lower() in SKIP_DIRS for p in parts):
        extra.append(f)
    else:
        files.append(f)

def discovered(rel):
    return next((s for p, s in by_path.items() if p.endswith("/" + rel)), None)

files += [f for f in extra if discovered(str(f.relative_to(repo)))]
skipped = len(extra) - sum(1 for f in extra if f in files)
if not files:
    print("FAIL    no SKILL.md outside hidden, template and test folders"); sys.exit(1)
if skipped:
    print(f"skip    {skipped} SKILL.md in hidden, template or test folders")

# One skill can ship as several copies (one per agent); judge it once, by name.
groups = {}
for f in files:
    rel = str(f.relative_to(repo))
    fm = frontmatter(f.read_text(encoding="utf-8", errors="replace"))
    name = (fm or {}).get("name", "").strip("'\"") or f.parent.name
    groups.setdefault(name, []).append((rel, fm))

bad = 0
names = {}
for name, copies in sorted(groups.items()):
    found = [(rel, fm, hit) for rel, fm in copies for hit in [discovered(rel)] if hit is not None]
    rel = copies[0][0] if not found else found[0][0]
    problem = None
    if not found:
        problem = "not discovered by Grok Build (check the frontmatter YAML)"
    else:
        rel, fm, hit = found[0]
        for r, _, h in found:
            names.setdefault(h["name"], []).append(r)
        if fm is None:
            problem = f"no frontmatter: Grok uses body text as the description: {hit['description'][:70]!r}"
        elif not fm.get("description"):
            problem = f"no description: Grok uses body text instead: {hit['description'][:70]!r}"
    if problem:
        bad += 1
        print(f"FAIL    {rel}: {problem}")
    else:
        print(f"ok      {rel} -> {found[0][2]['name']}")
dups = 0
for name, rels in sorted(names.items()):
    if len(rels) > 1:
        dups += 1
        print(f"FAIL    {name}: same skill name in {', '.join(rels)}; Grok loads both and /{name} is ambiguous")
total = len(groups)
print(f"{max(total - bad - dups, 0)}/{total} skills discovered with their own description by grok {inspect.get('grokVersion', '?')}")
sys.exit(1 if bad or dups else 0)
PY
