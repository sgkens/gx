---
title: gx mr
description: "list, create, or update hosted merge/pull requests"
order: 160
---

# `gx mr`

list, create, or update hosted merge/pull requests.

## Usage

```powershell
gx mr list [-Count n]
gx mr create [-Title text] [-Body text] [-Base branch]
gx mr update <number> [-Title text] [-Body text]
```

## Options

| Option | Description |
| --- | --- |
| `-Remote name / -OriginType provider` | choose the repository and provider |
| `-Base branch` | target branch (default: repository default branch) |
| `-Title / -Body / -TokenVar / -DryRun` | request fields, token override, or preview |

## Examples

```powershell
gx mr list
gx mr create -Title "feat: add list" -Base main
gx mr update 7 -Title "fix: CI"
```

## Additional Examples

```powershell
gx mr list [-Count 25]
gx mr create [-Title "feat: add list"] [-Body "Details"] [-Base main]
gx mr update 7 [-Title "fix: CI"] [-Body "Updated"]
```

## Notes

- Supports GitLab, GitHub, Gitea, and Forgejo using the same provider tokens as gx issue.

::: tip Terminal help
Run `gx help mr` or `gx mr -Help` in your terminal for this reference, or `gx help everyday` for all commands in this section.
:::
