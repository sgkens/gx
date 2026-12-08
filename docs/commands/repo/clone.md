---
title: gx clone
description: "clone with the env token, then run setup and cd into it"
order: 30
---

# `gx clone`

clone with the env token, then run setup and cd into it.

## Usage

```powershell
gx clone <repo | ns/repo | url> [-Dir path] [-NoCd]
```

## Options

| Option | Description |
| --- | --- |
| `-Dir path` | target folder |
| `-NoCd` | stay in the current folder |
| `-Server / -OriginType / -TokenVar` | as for setup |

## Examples

```powershell
gx clone helm-core
gx clone group/sub/tool -Dir tool
gx clone https://gitlab.com/ns/repo.git
```

## Notes

- A bare name uses your namespace. A token embedded in a URL you paste is not stored.
