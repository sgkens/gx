---
title: gx semver
description: "next SemVer calculated from Conventional Commits in Git history"
order: 40
---

# `gx semver`

next SemVer calculated from Conventional Commits in Git history.

## Usage

```powershell
gx semver [-TagSuffix suffix] [-Base tag]
gx semver [-MinorTypes feat] [-PatchTypes fix,perf]
```

## Options

| Option | Description |
| --- | --- |
| `-TagSuffix suffix` | literal tag suffix; overrides config semver.tagSuffix (alias: -Prefex) |
| `-Base tag` | explicit matching release tag, including outside the current branch history |
| `-MinorTypes types` | commit types that bump MINOR (default: feat) |
| `-PatchTypes types` | commit types that bump PATCH (default: fix, perf) |

## Examples

```powershell
gx semver
gx semver -TagSuffix "-release"
gx semver -TagSuffix "-release" -Base v0.43.7-release
gx semver -MinorTypes feat,docs -PatchTypes fix
gx semver -Json | ConvertFrom-Json
```

## Additional Examples

```powershell
gx semver                                          # next version, uses defaults
gx semver -TagSuffix '-release'                     # select release-suffixed tags
gx semver -TagSuffix ''                             # stable tags only, overriding config
gx semver -Base v0.43.7-release                      # explicit baseline after a history rewrite
gx semver -MinorTypes feat,docs -PatchTypes fix    # custom bump rules
gx semver -PassThru                                # result object: Data.semver
gx semver -Json | ConvertFrom-Json                 # machine-readable
```

## Notes

- Scans from the nearest reachable stable SemVer tag (vX.Y.Z or X.Y.Z) to HEAD.
- When no stable tags exist, X.Y.Z-release and vX.Y.Z-release tags are detected automatically.
- Set semver.tagSuffix in config to select a tag family by default; null keeps automatic detection, empty string selects stable tags only.
- A suffix selects that release-tag family; without -Base, the tag must be reachable from HEAD.
- One bump is applied per release regardless of how many commits of that type exist.
- Result is stored in -PassThru Data.semver for scripting.

::: tip Terminal help
Run `gx help semver` or `gx semver -Help` in your terminal for this reference, or `gx help diagnose` for all commands in this section.
:::
