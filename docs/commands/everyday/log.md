---
title: gx log
description: "graph log in the same palette; Compact or Full metadata"
order: 110
---

# `gx log`

graph log in the same palette; Compact or Full metadata.

## Usage

```powershell
gx log [paths] [options]
```

## Options

| Option | Description |
| --- | --- |
| `-Detail Full` | adds author + email + dates, committer, signature status and indented message body |
| `-All` | every branch and tag |
| `-Branch ref` | log another ref |
| `-Count n` | default 25; 0 = unlimited |
| `-Author x / -Me` | filter by author / by your git email |
| `-Grep text` | message contains text (case-insensitive) |
| `-Since / -Until` | date filters (2.weeks, 2026-01-01) |
| `-Merges / -NoMerges` | only / without merge commits |
| `-Stat` | per-commit file stats |
| `-NoPager` | print straight to the terminal |
| `-Live / -IT` | select a branch or tag to inspect with the existing log options |

## Examples

```powershell
gx log
gx log -Detail Full -All -Count 10
gx log src/app.ps1
gx log -Me -Since 1.week -Grep fix
gx log -Live
```

## Notes

- One path uses --follow (renames) and drops the graph.
- Menus require a terminal and reject CI, -Quiet, -Json and -PassThru; Escape cancels. Tab cycles the display mode; type to filter.

::: tip Terminal help
Run `gx help log` or `gx log -Help` in your terminal for this reference, or `gx help everyday` for all commands in this section.
:::
