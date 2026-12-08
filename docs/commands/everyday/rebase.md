---
title: gx rebase
description: "replay the current branch safely onto a base, with guided conflict recovery"
order: 80
---

# `gx rebase`

replay the current branch safely onto a base, with guided conflict recovery.

## Usage

```powershell
gx rebase [base] [-Autostash] [-Interactive] [-UpdateRefs]
gx rebase -Continue | -Abort | -Skip
```

## Options

| Option | Description |
| --- | --- |
| `-Autostash` | stash tracked changes around the rebase and restore them afterwards |
| `-Interactive` | open Git's native interactive rebase todo editor (terminal only) |
| `-UpdateRefs` | move other local refs that point into the rewritten commits |
| `-Continue / -Skip / -Abort` | continue after resolving, omit the current commit, or restore the original branch |

## Examples

```powershell
gx rebase
gx rebase origin/main -Autostash
gx rebase -Interactive main
gx rebase -Continue
```

## Notes

- Without a base, gx uses the repository default branch. Conflicts list their files and the exact recovery commands.
- For scripted -Continue, explicitly set GIT_EDITOR to a non-interactive editor command.

::: tip Terminal help
Run `gx help rebase` or `gx rebase -Help` in your terminal for this reference, or `gx help everyday` for all commands in this section.
:::
