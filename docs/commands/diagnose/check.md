---
title: gx check
description: "does the token work, and does the repo exist? (git ls-remote, no API)"
order: 10
---

# `gx check`

does the token work, and does the repo exist? (git ls-remote, no API).

## Usage

```powershell
gx check [-Remote r]
```

## Options

| Option | Description |
| --- | --- |
| `-Remote r` | check one remote (default: all) |

## Examples

```powershell
gx check
gx check -Remote mirror
```

## Notes

- Never prompts. On GitLab, "not found" may just mean the first push has not created the project yet.
