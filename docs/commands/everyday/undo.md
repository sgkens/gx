---
title: gx undo
description: "soft-undo the last commit(s): changes stay staged"
order: 110
---

# `gx undo`

soft-undo the last commit(s): changes stay staged.

## Usage

```powershell
gx undo [-Count n] [-Force]
```

## Options

| Option | Description |
| --- | --- |
| `-Count n` | how many commits |
| `-Force` | allow it when the commit is already on the upstream (you will need a force push later) |

## Examples

```powershell
gx undo
gx undo -Count 2
```

## Notes

- Follows first-parent history and stops if a shallow boundary hides the required parent.

::: tip Terminal help
Run `gx help undo` or `gx undo -Help` in your terminal for this reference, or `gx help everyday` for all commands in this section.
:::
