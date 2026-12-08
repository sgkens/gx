---
title: gx branch
description: "list branches with tracking state; clean up merged or gone ones"
order: 70
---

# `gx branch`

list branches with tracking state; clean up merged or gone ones.

## Usage

```powershell
gx branch [-All]
gx branch -Clean
gx branch -Delete <name> [-Force]
```

## Options

| Option | Description |
| --- | --- |
| `-All` | include remote branches |
| `-Clean` | delete local branches merged into the default branch, or whose upstream is gone |
| `-Delete name` | git branch -d (safe); -Force = -D |
| `-Force` | with -Clean: also delete gone-but-unmerged branches |
| `-Live / -IT` | list branches, then select one to switch; -All includes remote branches |

## Examples

```powershell
gx branch
gx branch -Clean -DryRun
gx branch -Delete wip/x -Force
gx branch -Live
```

## Notes

- Never deletes the current or default branch.
- Menus require a terminal and reject CI, -Quiet, -Json and -PassThru; Escape cancels. Tab cycles the display mode; type to filter.

::: tip Terminal help
Run `gx help branch` or `gx branch -Help` in your terminal for this reference, or `gx help everyday` for all commands in this section.
:::
