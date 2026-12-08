---
title: gx add
description: "stage files without making a commit"
order: 20
---

# `gx add`

stage files without making a commit.

## Usage

```powershell
gx add <paths>
gx add -Add path[,path...]
gx add -All | -AddAll | -Tracked
```

## Options

| Option | Description |
| --- | --- |
| `-Add paths` | array of selected files, directories or Git pathspecs |
| `-All / -AddAll` | stage additions, modifications and deletions across the repository |
| `-Tracked` | stage tracked modifications and deletions, leaving new files alone |

## Examples

```powershell
gx add src/parser.ps1 tests/parser.Tests.ps1
gx add -Add @("one.txt", "two words.txt")
gx add -All
gx commit "feat: update parser"
```

## Notes

- No message or commit type is required. Existing staged changes are preserved. The secrets guard still runs when committing.
