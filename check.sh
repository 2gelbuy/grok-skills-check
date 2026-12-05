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

files = [f for f in sorted(repo.rglob("SKILL.md")) if ".git" not in f.parts]
if not files:
    print("FAIL    no SKILL.md files found"); sys.exit(1)
bad = 0
names = {}
for f in files:
    rel = str(f.relative_to(repo))
    hit = next((s for p, s in by_path.items() if p.endswith("/" + rel)), None)
    fm = frontmatter(f.read_text(encoding="utf-8"))
    problem = None
    if hit is not None:
        names.setdefault(hit["name"], []).append(rel)
    if hit is None:
        problem = "not discovered by Grok Build (check the frontmatter YAML)"
    elif fm is None:
        problem = f"no frontmatter: Grok uses body text as the description: {hit['description'][:70]!r}"
    elif not fm.get("description"):
        problem = f"no description: Grok uses body text instead: {hit['description'][:70]!r}"
    if problem:
        bad += 1
        print(f"FAIL    {rel}: {problem}")
    else:
        print(f"ok      {rel} -> {hit['name']}")
for name, rels in sorted(names.items()):
    if len(rels) > 1:
        bad += len(rels)
        print(f"FAIL    {name}: same skill name in {', '.join(rels)}; Grok loads both and /{name} is ambiguous")
print(f"{max(len(files) - bad, 0)}/{len(files)} skills discovered with their own description by grok {inspect.get('grokVersion', '?')}")
sys.exit(1 if bad else 0)
PY
