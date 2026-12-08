---
title: gx stage
description: "stage selected changes, tracked changes, everything, or intent-to-add paths"
order: 90
---

# `gx stage`

stage selected changes, tracked changes, everything, or intent-to-add paths.

## Usage

```powershell
gx stage <paths...>
gx stage -All | -Tracked | -Patch
gx stage <paths...> -Intent
```

## Options

| Option | Description |
| --- | --- |
| `-All` | stage all tracked and untracked changes |
| `-Tracked` | stage modifications and deletions of tracked files |
| `-Patch` | interactively select hunks in Git's native terminal UI |
| `-Intent` | mark untracked paths for review without staging their content |

## Examples

```powershell
gx stage src/app.ps1
gx stage -All
gx stage new-file.ps1 -Intent
gx stage src/app.ps1 -Patch
```

## Notes

- Explicit paths are literal, including names with brackets or a leading dash.
