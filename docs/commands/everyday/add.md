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

## Additional Examples

```powershell
gx add -Add @('one.txt', 'two words.txt')
gx add -All                       # also: gx add -AddAll
gx add -Tracked                   # tracked modifications and deletions only
gx diff -Staged                   # inspect the index
gx commit "feat: update parser"   # commit what was staged earlier
```

## Notes

- No message or commit type is required. Existing staged changes are preserved. The secrets guard still runs when committing.

::: tip Terminal help
Run `gx help add` or `gx add -Help` in your terminal for this reference, or `gx help everyday` for all commands in this section.
:::
