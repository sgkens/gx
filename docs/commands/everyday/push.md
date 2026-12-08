---
title: gx push
description: "push with a commit preview; sets the upstream on a new branch"
order: 40
---

# `gx push`

push with a commit preview; sets the upstream on a new branch.

## Usage

```powershell
gx push [-Remote r] [-Tags] [-Mr] [-CiSkip] [-Open] [-Force]
gx push -TagsOnly [-Force] [-Remote r] [-DryRun]
```

## Options

| Option | Description |
| --- | --- |
| `-Mr` | GitLab: ask for a merge request via push options (-o merge_request.create) |
| `-CiSkip` | GitLab: -o ci.skip |
| `-Open` | open the merge/pull-request link that the server prints after the push |
| `-Tags` | also push tags |
| `-TagsOnly` | push all local tags without pushing branches; preserves remote-only tags |
| `-Force` | branch pushes use --force-with-lease; with -TagsOnly, overwrite remote tags using --force |
| `-Remote r` | push somewhere other than origin |

## Examples

```powershell
gx push
gx push -Mr -Open
gx push -Force
gx push -TagsOnly -Force -DryRun
gx push -TagsOnly -Force
```

## Additional Examples

```powershell
gx push -TagsOnly -Force -DryRun    # preview replacing remote tags from local tags
gx push -TagsOnly -Force            # apply the replacement to origin
gx push -TagsOnly -Force -Remote upstream
```

## Notes

- Failures are translated: auth, not found (with the push-to-create story per provider), permission, rejected, network.

::: tip Terminal help
Run `gx help push` or `gx push -Help` in your terminal for this reference, or `gx help everyday` for all commands in this section.
:::
