---
title: gx mirror
description: "add or refresh a separate \"mirror\" remote and optionally push to it"
order: 40
---

# `gx mirror`

add or refresh a separate "mirror" remote and optionally push to it.

## Usage

```powershell
gx mirror <https-url> [-Push [-All]] [-MirrorRefs]
```

## Options

| Option | Description |
| --- | --- |
| `-Push` | push the current branch to the mirror |
| `-Push -All` | all branches and all tags, never deletes anything |
| `-MirrorRefs` | set remote.mirror.mirror (deletes remote-only refs and pushes tracking refs; needs -Force to push) |

## Examples

```powershell
gx mirror https://github.com/me/repo.git
gx mirror -Push -All
```

## Notes

- The provider is inferred from the host. Same host as origin shares origin's credential helper.

::: tip Terminal help
Run `gx help mirror` or `gx mirror -Help` in your terminal for this reference, or `gx help repo` for all commands in this section.
:::
