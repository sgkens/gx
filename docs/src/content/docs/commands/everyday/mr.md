---
title: gx mr
description: "list, create, or update hosted merge/pull requests"
sidebar:
  order: 160
---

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

## Notes

- Supports GitLab, GitHub, Gitea, and Forgejo using the same provider tokens as gx issue.
