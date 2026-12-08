---
title: gx status
description: "branch, ahead/behind, changes, stash, in-progress state, remotes and auth"
order: 10
---

# `gx status`

branch, ahead/behind, changes, stash, in-progress state, remotes and auth.

## Usage

```powershell
gx [status] [-Detail Full]
```

## Options

| Option | Description |
| --- | --- |
| `-Detail Full` | list every changed file (default shows the first 10) |

## Examples

```powershell
gx
gx status -Detail Full
gx status -Json | ConvertFrom-Json
```

## Notes

- Flags a remote that still carries a plaintext token, and an env var that is not set in this shell.
