---
title: gx ignore
description: ".gitignore templates, added idempotently"
sidebar:
  order: 50
---

.gitignore templates, added idempotently.

## Usage

```powershell
gx ignore <templates...>
gx ignore -List
```

## Options

| Option | Description |
| --- | --- |
| `-List` | show templates (built in + from the config) |
| `-Live / -IT` | select one gitignore template to add |

## Examples

```powershell
gx ignore node os
gx ignore -List
gx ignore -Live
```

## Notes

- Each block is marked "# gx:<name>" so re-running adds nothing twice. Warns about tracked files that now match.
- Menus require a terminal and reject CI, -Quiet, -Json and -PassThru; Escape cancels. Tab cycles the display mode; type to filter.
