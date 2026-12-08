---
title: gx diff
description: "working tree, staged, branch-vs-main or ref-vs-ref, with moved-line colouring"
order: 120
---

# `gx diff`

working tree, staged, branch-vs-main or ref-vs-ref, with moved-line colouring.

## Usage

```powershell
gx diff [paths] [options]
```

## Options

| Option | Description |
| --- | --- |
| `-Staged` | index vs HEAD |
| `-Main` | this branch vs the default branch (merge-base, committed changes only) |
| `-Base ref` | like -Main but against any ref |
| `-Base a -To b` | a..b between two refs (tags, branches, commits) |
| `-Stat / -NameOnly` | summaries |
| `-Word` | word-level diff |
| `-NoPager` | print straight to the terminal |
| `-Live / -IT` | select a branch or tag as the comparison base |

## Examples

```powershell
gx diff
gx diff src/app.ps1 -Staged
gx diff -Main -Stat
gx diff -Base v1.0.0 -To v1.1.0 -NameOnly
gx diff -Live
```

## Notes

- The working-tree diff also lists new untracked files, which git diff never shows.
- Menus require a terminal and reject CI, -Quiet, -Json and -PassThru; Escape cancels. Tab cycles the display mode; type to filter.

::: tip Terminal help
Run `gx help diff` or `gx diff -Help` in your terminal for this reference, or `gx help everyday` for all commands in this section.
:::
