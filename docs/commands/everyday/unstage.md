---
title: gx unstage
description: "remove paths or selected hunks from the index while preserving worktree content"
order: 100
---

# `gx unstage`

remove paths or selected hunks from the index while preserving worktree content.

## Usage

```powershell
gx unstage [paths...] [-Patch]
```

## Options

| Option | Description |
| --- | --- |
| `-Patch` | interactively select staged hunks to remove from the index |

## Examples

```powershell
gx unstage
gx unstage src/app.ps1
gx unstage src/app.ps1 -Patch
```

## Notes

- With no paths, unstages the entire index. Before the first commit, gx uses an index-only removal that keeps every worktree file.
