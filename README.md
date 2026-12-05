# grok-skills-check

[![test](https://github.com/2gelbuy/grok-skills-check/actions/workflows/test.yml/badge.svg)](https://github.com/2gelbuy/grok-skills-check/actions/workflows/test.yml)

A GitHub Action and shell script that installs your agent skills repo into a clean [Grok Build](https://github.com/xai-org/grok-build), the way a user would, and fails if any `SKILL.md` is not discovered, has no description of its own, or shares its name with another skill.

## Why

Grok Build does not reject a skill without a `description`. It quietly takes the first paragraph of the body as the description. Grok decides when to use a skill from that text, so the skill then fires on the wrong requests or never fires at all, and nothing warns you:

```
FAIL    skills/hello/SKILL.md: no description: Grok uses body text instead: 'Reply with one short greeting in the language of the request.'
0/1 skills discovered with their own description by grok 1.0.92
```

Grok Build also loads two skills with the same `name` side by side, with no warning, so `/name` no longer says which one runs. `grok plugin validate` passes in both cases.

The check makes no model calls, needs no xAI account, and costs nothing. It runs `grok plugin install` and `grok inspect --json` in a throwaway home folder, so your own Grok config, and any Claude Code or Cursor skills, stay out of the result.

## Use in GitHub Actions

```yaml
name: grok-skills
on: [push, pull_request]
jobs:
  check:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: 2gelbuy/grok-skills-check@v1.2.0
        # with:
        #   path: .            # folder to check
        #   grok-version: ""   # pin a Grok CLI version, empty for latest stable
```

## Use locally

Needs the Grok CLI (`curl -fsSL https://x.ai/cli/install.sh | bash`) and Python 3.

```bash
./check.sh path/to/your-skills-repo
```

Exit code 0 means every skill was found with its own description. Exit code 1 means at least one skill failed.

## What it checks

- Every `SKILL.md` in the repo shows up in `grok inspect` after `grok plugin install <repo> --trust`.
- Each one has YAML frontmatter with a `description`, so Grok does not fall back to the body text.
- Copies of a skill for other agents (`.cursor/`, `.agents/`, ...) and `template`, `test` or `example` folders are skipped unless Grok picks them up, and each skill is counted once by name.
- No two skills share a name. Grok loads both without a warning, and `/<name>` then points at whichever it picks.
- If the repo has a `.claude-plugin/` or `.grok-plugin/` manifest, `grok plugin validate` passes.

Works with Claude Code style plugin repos (`.claude-plugin/marketplace.json`) and with plain `skills/<name>/SKILL.md` repos.

## Used by

- [kz-marketing-skills](https://github.com/2gelbuy/kz-marketing-skills)
- [google-yandex-2gis-local-seo-skill](https://github.com/2gelbuy/google-yandex-2gis-local-seo-skill)

## License

MIT
