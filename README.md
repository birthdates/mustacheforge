# MustacheForge

[![CI](https://github.com/birthdates/mustacheforge/actions/workflows/ci.yml/badge.svg)](https://github.com/birthdates/mustacheforge/actions/workflows/ci.yml)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)

An enhanced, zero-dependency fork of [mustache/mustache](https://github.com/mustache/mustache) (Ruby) adding **static template analysis**, **line/column syntax validation**, **built-in & custom lambda helpers**, **local snippet persistence**, a **CLI toolkit**, and an **interactive Web Studio**.

## Quick Start

```bash
# Run the full test suite (121 tests, zero external gems required)
make test

# Run the rendering benchmark
make bench

# Launch the interactive Web Studio (http://127.0.0.1:4567)
make serve
```

## Why I built this

Classic `mustache` in Ruby is wonderfully minimal, but working with real templates often leaves you wishing for:
- Clear **line and column diagnostics** instead of opaque syntax errors
- **Missing-key detection** before shipping a broken email or invoice
- Reusable **formatting helpers** (`upper`, `currency`, `slug`, `capitalize`, etc.) without breaking Mustache compatibility
- A fast, local **live preview studio** to test templates with preloaded sample data and save snippets offline

MustacheForge keeps 100% compatibility with all 112 upstream Mustache tests while layering these tools cleanly on top using only the Ruby standard library.

## Features

| Feature | Description |
| :--- | :--- |
| **Static Analyzer** | Extracts variables, sections, inverted sections, partials, comments, tag counts, and max nesting depth (`Mustache::Analyzer.analyze`) |
| **Syntax Validator** | Line/column error reporting for unclosed tags, mismatched sections, and empty tag names (`Mustache::Analyzer.validate`) |
| **Strict Missing-Key Check** | Detects template variables absent from a JSON/Hash context (`Mustache::Analyzer.missing_keys` / `--strict`) |
| **Partial Path Safety** | Rejects `..` and absolute path traversal in partial names (`Mustache::Analyzer.safe_partial_name?`) |
| **Helpers Plugin System** | Extensible `Mustache::Helpers` registry with built-ins: `upper`, `lower`, `capitalize`, `trim`, `reverse`, `slug`, `currency`, `truncate`, `json` |
| **Local Snippet Store** | Atomic JSON persistence at `~/.mustacheforge/snippets.json`, preloaded with Invoice, Changelog, and Welcome Email demos |
| **Interactive Web Studio** | WEBrick-powered split-pane editor with live HTML/Raw preview, AST inspector, dark/light theme, keyboard shortcuts (`?`, `Ctrl/Cmd+Enter`, `Ctrl/Cmd+S`) |
| **Enhanced CLI** | `render`, `validate`, `inspect`, `bench`, and `serve` subcommands in `bin/mustacheforge` |

## CLI Examples

```bash
# Validate a template with line/column diagnostics
./bin/mustacheforge validate template.mustache

# Inspect variables, sections, and partials as JSON
./bin/mustacheforge inspect template.mustache

# Render strictly (exits non-zero if any key is missing)
./bin/mustacheforge render template.mustache -d '{"name":"Ada"}' --strict

# Launch the interactive Web Studio
./bin/mustacheforge serve --port 4567
```

## License

Upgraded to **GNU General Public License v3.0 (GPL-3.0)** in [LICENSE](LICENSE). Upstream MIT attribution is preserved in [LICENSE-UPSTREAM](LICENSE-UPSTREAM).
