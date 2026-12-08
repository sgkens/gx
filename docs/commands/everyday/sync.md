---
title: gx sync
description: "fetch --prune, fast-forward if that is safe, report where you stand"
order: 60
---

# `gx sync`

fetch --prune, fast-forward if that is safe, report where you stand.

## Usage

```powershell
gx sync [-All] [-Rebase | -Merge] [-Autostash] [-Push]
```

## Options

| Option | Description |
| --- | --- |
| `-All` | fetch every remote |
| `-Push` | push when you are ahead afterwards |
| `-Rebase / -Merge` | how to integrate when both sides moved (otherwise sync stops and tells you) |

## Examples

```powershell
gx sync
gx sync -Rebase -Push
```

## Notes

- Reports local branches whose upstream was deleted (gx branch -Clean removes them). Exit code is 1 when diverged.

::: tip Terminal help
Run `gx help sync` or `gx sync -Help` in your terminal for this reference, or `gx help everyday` for all commands in this section.
:::
