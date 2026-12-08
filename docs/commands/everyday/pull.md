---
title: gx pull
description: "fast-forward only by default; says what to do when the branches diverged"
order: 50
---

# `gx pull`

fast-forward only by default; says what to do when the branches diverged.

## Usage

```powershell
gx pull [-Rebase | -Merge] [-Autostash]
```

## Options

| Option | Description |
| --- | --- |
| `-Rebase` | git pull --rebase (linear history) |
| `-Merge` | git pull --no-rebase (merge commit) |
| `-Autostash` | stash local changes around the pull; warns if re-applying them conflicts |

## Examples

```powershell
gx pull
gx pull -Rebase -Autostash
```

::: tip Terminal help
Run `gx help pull` or `gx pull -Help` in your terminal for this reference, or `gx help everyday` for all commands in this section.
:::
