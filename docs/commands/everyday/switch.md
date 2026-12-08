---
title: gx switch
description: "pick or switch branches, tracking a remote branch or creating a new one"
order: 70
---

# `gx switch`

pick or switch branches, tracking a remote branch or creating a new one.

## Usage

```powershell
gx switch
gx switch <branch> [-Create [-Base <ref>]]
```

## Options

| Option | Description |
| --- | --- |
| `-Create` | make the branch if it does not exist |
| `-Base ref` | start point for -Create |
| `-Live / -IT` | select a local or remote branch; positional text starts the filter |

## Examples

```powershell
gx switch
gx switch main
gx switch feat/cache -Create
gx switch hotfix -Create -Base v1.2.0
gx switch -Live
```

## Notes

- With no branch, an interactive terminal opens the built-in selector. Scripts, CI, redirected output, -Quiet, -PassThru and -Json must provide a branch.
- Menus require a terminal and reject CI, -Quiet, -Json and -PassThru; Escape cancels. Tab cycles the display mode; type to filter.

::: tip Terminal help
Run `gx help switch` or `gx switch -Help` in your terminal for this reference, or `gx help everyday` for all commands in this section.
:::
