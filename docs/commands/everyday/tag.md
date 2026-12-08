---
title: gx tag
description: "list tags and unreleased commits, create annotated tags, bump semver"
order: 100
---

# `gx tag`

list tags and unreleased commits, create annotated tags, bump semver.

## Usage

```powershell
gx tag
gx tag <name> [-Annotation text] [-Push]
gx tag -Bump patch|minor|major [-Push]
gx tag -Delete <name> [-Push -Force]
```

## Options

| Option | Description |
| --- | --- |
| `-Bump kind` | next version from the highest v1.2.3-style tag (keeps a v prefix) |
| `-Annotation / -Message text` | custom annotation (default snapshot, or release for a SemVer -release tag) |
| `-Lightweight` | lightweight tag instead of annotated |
| `-Base ref` | tag a commit other than HEAD |
| `-Push` | push the tag |
| `-SyncManifest` | sync package.json and *.psd1 ModuleVersion to the tagged semver |
| `-Force` | move an existing tag; with -Delete -Push, delete it on the remote too |
| `-Count n` | how many tags to list (0 = all) |

## Examples

```powershell
gx tag
gx tag -Bump minor -Push
gx tag v2.0.0-release
gx tag v2.0.0 -Annotation "The big one"
```

## Additional Examples

```powershell
gx tag v2.0.1 -Annotation "Fixes the export workflow" -Push
```

## Notes

- The list ends with how many commits are unreleased since the last tag, which is your changelog starting point.

::: tip Terminal help
Run `gx help tag` or `gx tag -Help` in your terminal for this reference, or `gx help everyday` for all commands in this section.
:::
