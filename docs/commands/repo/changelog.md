---
title: gx changelog
description: "generate or prepend Conventional Commit release notes"
order: 80
---

# `gx changelog`

generate or prepend Conventional Commit release notes.

## Usage

```powershell
gx changelog [-Base ref] [-To ref] [-File CHANGELOG.md] [-DryRun]
```

## Options

| Option | Description |
| --- | --- |
| `-Base / -To` | commit or tag range (default: latest tag..HEAD) |
| `-Name heading` | section heading (default: Unreleased or -To) |
| `-File path` | write or prepend the section to a changelog file |

## Examples

```powershell
gx changelog
gx changelog -File CHANGELOG.md
gx changelog -Base v0.1.0 -To v0.2.0
```

## Notes

- Groups breaking changes, feat, fix, perf, refactor, docs, and other commits.
