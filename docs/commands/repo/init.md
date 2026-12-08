---
title: gx init
description: "git init, scaffolds, optional first commit, then setup"
order: 20
---

# `gx init`

git init, scaffolds, optional first commit, then setup.

## Usage

```powershell
gx init [-Message "first commit"] [-Push] [-Gitignore node,os] [-Readme] [-License MIT]
```

## Options

| Option | Description |
| --- | --- |
| `-Message text` | stage everything and commit (the secrets guard applies) |
| `-Push` | push -u; on GitLab the push creates the project |
| `-Gitignore names` | templates to include (default: secrets, os, editor) |
| `-NoIgnore` | do not create a .gitignore |
| `-Readme / -License MIT` | create README.md / LICENSE if missing |
| `-Branch b` | initial branch (default main) |

## Examples

```powershell
gx init -Message "chore: init" -Push
gx init -Gitignore powershell -Readme -License MIT -Message "chore: init"
```

## Notes

- -DryRun creates nothing.

::: tip Terminal help
Run `gx help init` or `gx init -Help` in your terminal for this reference, or `gx help repo` for all commands in this section.
:::
