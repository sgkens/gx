![gx Logo](./gx.svg)

[![gitlab-license](https://img.shields.io/gitlab/license/sgkens/gx?style=flat-square&logo=gitlab&labelColor=%23000080&color=%230087ff&logoColor=%23ffffff)](https://gitlab.com/sgkens/gx)

[![gitlab-pipeline](https://img.shields.io/gitlab/pipeline-status/sgkens/gx?style=flat-square&logo=gitlab&labelColor=%23000080&color=%230087ff&logoColor=%23ffffff)](https://gitlab.com/sgkens/gx)
[![gitlab-issues](https://img.shields.io/gitlab/issues/open/sgkens/gx?style=flat-square&logo=gitlab&labelColor=%23000080&color=%230087ff&logoColor=%23ffffff)](https://gitlab.com/sgkens/gx)
[![codecov-gitlab](https://img.shields.io/codecov/c/gitlab/sgkens/gx?style=flat-square&logo=codecov&labelColor=%23000080&color=%230087ff&logoColor=%23ffffff)](https://img.shields.io/codecov/c/gitlab/sgkens/gx?style=flat-square&logo=codecov&labelColor=%23000080&color=%230087ff&logoColor=%23ffffff)

<details>
<summary><strong>📚Table of Contents</strong></summary>

- [What it does:](#what-it-does)
- [Contents](#contents)
- [Install](#install)
- [Quick start](#quick-start)
- [Command reference](#command-reference)
    - [everyday](#everyday)
        - [`gx status`](#gx-status)
        - [`gx commit`](#gx-commit)
        - [`gx push`](#gx-push)
        - [`gx pull`](#gx-pull)
        - [`gx sync`](#gx-sync)
        - [`gx branch`](#gx-branch)
        - [`gx switch`](#gx-switch)
        - [`gx rebase`](#gx-rebase)
        - [`gx add`](#gx-add)
        - [`gx stage`](#gx-stage)
        - [`gx unstage`](#gx-unstage)
        - [`gx undo`](#gx-undo)
        - [`gx tag`](#gx-tag)
        - [`gx log`](#gx-log)
        - [`gx diff`](#gx-diff)
        - [`gx open`](#gx-open)
    - [repo setup](#repo-setup)
        - [`gx setup`](#gx-setup)
        - [`gx init`](#gx-init)
        - [`gx clone`](#gx-clone)
        - [`gx mirror`](#gx-mirror)
        - [`gx ignore`](#gx-ignore)
        - [`gx config`](#gx-config)
        - [`gx gitconfig`](#gx-gitconfig)
        - [`gx issue`](#gx-issue)
    - [diagnose](#diagnose)
        - [`gx check`](#gx-check)
        - [`gx doctor`](#gx-doctor)
        - [`gx sweep`](#gx-sweep)
        - [`gx semver`](#gx-semver)
- [Command trace](#command-trace)
- [How tokens are handled](#how-tokens-are-handled)
- [Safety features](#safety-features)
- [Scripting](#scripting)
- [Config file](#config-file)
- [Environment variables](#environment-variables)
- [Tab completion](#tab-completion)
- [Testing](#testing)
- [Design decisions](#design-decisions)
- [Known limitations](#known-limitations)
- [Repository layout](#repository-layout)

</details>

## **What it does:**

> **Personal git quality-of-life for PowerShell.** One function, `gx`, that wraps the git you type all day, sets up
> HTTPS remotes so default `Env` storage keeps tokens out of `.git/config`, and blocks configured secret patterns before commit.

> Can be used as a standalone script or module.

- **Git only.** No GitLab/GitHub API calls, ever. Everything is `git` plus URLs built from your remote.
- **Tokens stay in environment variables by default.** A host-scoped credential helper reads them at push/pull time; plaintext URL storage requires explicit opt-in.
- **Safe by default.** Fast-forward-only pulls, `--force-with-lease` for branch pushes, a secrets/size guard on
  every commit, protected default branch, `-DryRun` on anything that changes state.
- **Scriptable.** Every mode sets `$LASTEXITCODE` and can return an object (`-PassThru`) or JSON (`-Json`). If `jq` is available, gx uses it to validate and format JSON; otherwise it returns PowerShell's JSON unchanged.
- **Direct script or module.** Run/dot-source `gx.ps1`, or import `gx.psd1` to expose only the public `gx` command. PowerShell 7.3+, git 2.28+ recommended.

```
 gx  commit  ▸ main
 [ ok ] staged           git add -A
        A     cfg.txt
 [fail] guard            1 risky item(s) in this commit - nothing committed
        cfg.txt : GitLab token in added lines
        unstage/remove them (or add to .gitignore), or override once with -NoGuard
```

> The output above is real, not a mock-up. The guard reports the _file and the kind of secret_ and never prints the
> secret itself.

```
❯ ./gx help || im gx; gx help || iex https://raw.githubusercontent.com/sgkens/gx/main/gx.ps1 help;

  ▄▀▀▀█ ▀▄ ▄▀     Git Executor (GX) v0.2.0 prerelease
  █   █  ▄▀▄  ▄▄  personal git QOL
   ▀▀▀█ ▀   ▀ ▀▀  Git workflows and issues | PowerShell 7.3+
   ▀▀▀            config: /home/sgkens/.gx.json

 usage   gx [mode] [words...] [options]     gx <mode> -Help  |  gx help <mode>
         quote a message that contains  # ; | & > < $  or a word starting with -   (PowerShell would eat it)

 ░░░▌ Everyday ░
   status   branch, ahead/behind, changes, stash, in-progress state, remotes and auth
             ☾ -Detail ☽
   add      stage files without making a commit
             ☾ -Add -All -AddAll -Tracked ☽
   commit   git commit -m with a conventional prefix, a staged summary and a secrets guard
             ☾ -Type -Scope -Body -Add -AddAll -Tracked -Amend -Push -Force -NoVerify -Signoff -Live -IT -NoGuard ☽
   push     push with a commit preview; sets the upstream on a new branch
             ☾ -Mr -CiSkip -Open -Tags -TagsOnly -Force -Remote ☽
   pull     fast-forward only by default; says what to do when the branches diverged
             ☾ -Rebase -Merge -Autostash ☽
   sync     fetch --prune, fast-forward if that is safe, report where you stand
             ☾ -All -Push -Rebase -Merge ☽
   switch   pick or switch branches, tracking a remote branch or creating a new one
             ☾ -Create -Base -Live -IT ☽
   branch   list branches with tracking state; clean up merged or gone ones
             ☾ -All -Clean -Delete -Force -Live -IT ☽
   rebase   replay the current branch safely onto a base, with guided conflict recovery
             ☾ -Autostash -Interactive -UpdateRefs -Continue -Skip -Abort ☽
   stage    stage selected changes, tracked changes, everything, or intent-to-add paths
             ☾ -All -Tracked -Patch -Intent ☽
   unstage  remove paths or selected hunks from the index while preserving worktree content
             ☾ -Patch ☽
   tag      list tags and unreleased commits, create annotated tags, bump semver
             ☾ -Bump -Annotation -Message -Lightweight -Base -Push -SyncManifest -Force -Count ☽
   undo     soft-undo the last commit(s): changes stay staged
             ☾ -Count -Force ☽
   log      graph log in the same palette; Compact or Full metadata
             ☾ -Detail -All -Branch -Count -Author -Me -Grep -Since -Until -Merges -NoMerges -Stat -NoPager -Live -IT ☽
   diff     working tree, staged, branch-vs-main or ref-vs-ref, with moved-line colouring
             ☾ -Staged -Main -Base -To -Stat -NameOnly -Word -NoPager -Live -IT ☽
   open     open the repo, merge requests, issues, pipelines, a branch, a file... in the browser
             ☾ -Print -Remote -OriginType -Live -IT ☽
   issue    list, open, create, pull, or push hosted issues
             ☾ -Remote -OriginType -TokenVar -Title -Body -Label -Assigned -Priority -Count -File -Force -DryRun ☽
   mr       list, create, or update hosted merge/pull requests
             ☾ -Remote -OriginType -Base -Title -Body -TokenVar -DryRun ☽

 ░░░▌ Repo Setup ░
   setup    origin (or another remote), push url and the env-reading credential helper
             ☾ -OriginType -Server -Name -Namespace -User -Remote -TokenVar -TokenStorage -PushUrl -Push -Force ☽
   init     git init, scaffolds, optional first commit, then setup
             ☾ -Message -Push -Gitignore -NoIgnore -Readme -License -Branch ☽
   clone    clone with the env token, then run setup and cd into it
             ☾ -Dir -NoCd -Server -OriginType -TokenVar ☽
   mirror   add or refresh a separate "mirror" remote and optionally push to it
             ☾ -Push -All -MirrorRefs ☽
   ignore   .gitignore templates, added idempotently
             ☾ -List -Live -IT ☽
   config   show the effective configuration, or write an example config file
             ☾ -Create -Reload ☽
   gitconfig read, change, or export scoped Git settings
             ☾ -Scope -Key -Value -File -IncludeSensitive -Force -DryRun ☽
   changelog generate or prepend Conventional Commit release notes
             ☾ -Base -To -Name -File ☽

 ░░░▌ Diagnose ░
   check    does the token work, and does the repo exist? (via git ls-remote)
             ☾ -Remote ☽
   doctor   versions, identity, credential helpers, token variables and a real credential test
             ☾ -Fix -Force ☽
   sweep    one table for many repos; finds and migrates plaintext tokens
             ☾ -Depth -Detail -Fix -TokenVar -Force ☽
   semver   next SemVer calculated from Conventional Commits in Git history
             ☾ -TagSuffix -Base -MinorTypes -PatchTypes ☽

 ░░░▌ Everywhere ░
   -DryRun    print the git commands that would change something instead of running them
   -Force     override a safety stop (the specific meaning is listed per mode)
   -Quiet     no output (the exit code and -PassThru still work)
   -CommandTrace show every git command the action runs, with exit code and timing (also in -PassThru Data.trace)
   -Debug     print masked commands before execution; retain them in Data.debug (PowerShell common parameter)
   -Live / -IT selection menus for switch, branch, log, diff, ignore and open; interactive terminal only
   -PassThru  also return a result object: Mode, Ok, ExitCode, Rows, Data
   -Json      print JSON, formatted through jq when available (implies -Quiet; not for log/diff)
   -Help      this screen, or gx <mode> -Help for one mode

 env   GITLAB_API_KEY  GITHUB_API_KEY  GITEA_API_KEY  FORGEJO_API_KEY
       GX_USER  GX_NAMESPACE  GX_CONFIG  GX_TRACE_LOG  NO_COLOR
 exit  0 = ok, 1 = anything failed or was refused (also in $LASTEXITCODE)
```

## **Install**

Requirements: **PowerShell 7.3+** (native argument passing was fixed in 7.3; Windows PowerShell 5.1 is not supported) and **git**.
On Windows, Git for Windows supplies the `sh` that git uses to run the credential helper.

`gx` can be loaded as a module or used directly:

|                                      | Command                                                             | What happens                                                                                                                                                   |
| ------------------------------------ | ------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Module** (recommended for sharing) | `Import-Module ./gx.psd1`                                           | exports `gx`; implementation helpers remain private                                                                                                            |
| **Dot-source** (single-file use)     | `. ./gx.ps1` then `gx status`                                       | defines the `gx` command and implementation helpers in your session                                                                                            |
| **Run it**                           | `./gx status` (Unix), `./gx.ps1 status`, `pwsh -File gx.ps1 status` | runs one command and exits; the exit code is passed through. Nothing stays defined and no `gx` command remains afterwards. With no arguments it shows the help |

> Running the file **cannot** define the command in your session: PowerShell discards what a script defines when it ends.
> That is why the file has to be _dot-sourced_ (note the leading `. `) to get `gx`.

```powershell
# 1. clone/copy the repository, then import the module from your profile
Add-Content $PROFILE 'Import-Module "$HOME/gx/gx.psd1"'

# 2. give it a token (any provider you use); persist these however you normally do
$env:GITLAB_API_KEY = '<personal access token>'      # gitlab.com
$env:GITHUB_API_KEY = '<personal access token>'      # github.com
$env:GITEA_API_KEY  = '<personal access token>'      # Gitea / Forgejo / Codeberg (needs -Server or a config "hosts" entry)

# 3. optional: your defaults (user, namespace, identity...)
gx config -Create        # writes ~/.gx.json with an example; edit it, then `gx config -Reload` to apply and verify

# 4. check the environment
gx doctor
```

**Windows: "running scripts is disabled" / nothing happens?** That is the execution policy, separate from the above. Either
`Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` once, and/or `Unblock-File ./gx.ps1` if the file was downloaded
(it carries a "from the internet" mark). Then dot-source it as shown.

`gx` is a real advanced function (`[CmdletBinding()]`): `-Verbose`, `-Debug`, `-ErrorAction` and friends work, and
`Get-Help gx -Examples` shows examples. It is not a script-level `param()` block, which is what lets one file offer both
uses without repeating ~95 parameters.

The defaults at the top of `gx.ps1` (`_GxDefaultConfig`) are the values I use; the config file overlays them, so you
normally never edit the script. The token needs whatever your provider requires to push to (and, for push-to-create, create
projects in) the namespace; gx does not need any API scope of its own because it never calls an API.

## Quick start

```powershell
# a new project, first commit, on GitLab (the push creates the project)
mkdir helm-core; cd helm-core
gx init -Message "chore: init" -Push -Readme -License MIT

# the everyday loop
gx                                   # where am I? branch, ahead/behind, changes, remote auth
gx commit add cache layer -Type feat -Scope api -Add src/cache.ps1,tests/cache.Tests.ps1
gx push -Mr -Open                    # push, ask GitLab for a merge request, open the link it prints
gx sync                              # fetch --prune, fast-forward if safe, say where you stand

# releases
gx tag                               # tags + how many commits are unreleased
gx tag -Bump minor -Push             # v1.2.3 -> v1.3.0, annotated, pushed
gx semver                            # next SemVer from Conventional Commits (no tag created)

# someone else's project / a fork
gx clone group/sub/tool
gx setup -Remote upstream -Namespace original-owner -Name tool

# housekeeping across everything you have checked out
gx sweep ~/src                       # one table: branch, sync, changes, auth
gx sweep ~/src -Fix                  # move any token out of .git/config
```

## Command reference

`gx help` shows the overview (with the logo, coloured), `gx <mode> -Help` or `gx help <mode>` one mode. This section mirrors
the in-tool help table (`$script:GxDocs`); tests ensure every command mode has in-tool documentation.

Every mode also accepts the common options:

| Option          |                                                                                                                                           |
| --------------- | ----------------------------------------------------------------------------------------------------------------------------------------- |
| `-DryRun`       | print the git commands that would change something instead of running them                                                                |
| `-Force`        | override a safety stop (the specific meaning is listed per mode)                                                                          |
| `-Quiet`        | no output (the exit code and `-PassThru` still work)                                                                                      |
| `-CommandTrace` | show every git command the action runs, with exit code and timing (also in `-PassThru` `Data.trace`); see [Command trace](#command-trace) |
| `-Debug` | print masked commands before execution; also available in `Data.debug` |
| `-Live` / `-IT` | use a selection menu for switch, branch, log, diff, ignore or open; requires an interactive terminal |
| `-PassThru`     | also return a result object: Mode, Ok, ExitCode, Rows, Data                                                                               |
| `-Json`         | print JSON, formatted through `jq` when available (implies `-Quiet`; not for log/diff)                                                    |
| `-Help`         | the overview, or `gx <mode> -Help` for one mode                                                                                           |

> **Quoting:** words after the mode are the message/paths, so `gx commit fix the bug` needs no quotes. Quote a message
> that contains `# ; | & > < $` or a word starting with `-`; PowerShell would otherwise cut it off.

### everyday

#### `gx status`

Branch, ahead/behind, changes, stash, in-progress state, remotes and auth.

File changes are grouped under **Staged**, **Unstaged**, **Untracked**, and **Conflicts** when present. A file with staged and unstaged edits appears in both groups. Staged changes, including deletions, are green. Unstaged deletions are red, modifications are orange, and new files are cyan. Set `palette.staged`, `palette.deleted`, `palette.modified`, `palette.created`, or `palette.untracked` in your config to override those colours.

```powershell
gx [status] [-Detail Full]
```

| Option         |                                                      |
| -------------- | ---------------------------------------------------- |
| `-Detail Full` | list every changed file (default shows the first 10) |

```powershell
gx
gx status -Detail Full
gx status -Json | ConvertFrom-Json
```

> Flags a remote that still carries a plaintext token, and an env var that is not set in this shell.

Status colours apply to both the status code and filename: tracked changes use pastel orange, new `??` files
use soft green, and conflicts stay red. Counts use the same colours. The branch/upstream and last-commit hash,
subject and date have separate accents. Git's two status columns still distinguish staged and working-tree changes.

#### `gx add`

Stage changes without creating a commit or supplying a message or type.

```powershell
gx add src/parser.ps1 tests/parser.Tests.ps1
gx add -Add @('one.txt', 'two words.txt')
gx add -All                       # also: gx add -AddAll
gx add -Tracked                   # tracked modifications and deletions only
gx diff -Staged                   # inspect the index
gx commit "feat: update parser"   # commit what was staged earlier
```

| Selection                  | Behaviour                                                                                              |
| -------------------------- | ------------------------------------------------------------------------------------------------------ |
| Positional paths or `-Add` | Files, directories or Git pathspecs; `-Add` accepts a string array.                                    |
| `-All` / `-AddAll`         | Stage additions, modifications and deletions throughout the repository, including from a subdirectory. |
| `-Tracked`                 | Stage tracked modifications and deletions, leaving new files alone.                                    |
| `-DryRun`                  | Show the command without changing the index.                                                           |

Choose paths, all changes, or tracked changes; those selections cannot be combined. Existing staged changes are
preserved. Ignored files follow Git's normal rules. The secrets guard runs when committing, including after a
separate `gx add`. `-PassThru`, `-Quiet`, `-Json` and `-CommandTrace` work as for other actions.

#### `gx commit`

Git commit -m with an optional conventional prefix, a staged summary and a secrets guard.
`-Add` and `-AddAll` stage before committing; omit them to commit changes already staged with `gx add` or Git.
All staged changes are committed, including files staged earlier; `-Add` selects what to stage first.
A message is required except for an amend, while `-Type` is optional.

```powershell
gx commit <message words> [options]
gx commit "message with # ; | & $" [options]
```

| Option                  |                                                                                             |
| ----------------------- | ------------------------------------------------------------------------------------------- |
| `-Type feat -Scope cli` | builds "feat(cli): message" (type must be in the known list; feat! marks a breaking change) |
| `-Body "text"`          | second paragraph of the message                                                             |
| `-Add path[,path...]`   | git add -- &lt;paths&gt; first (only the selected files or pathspecs)                       |
| `-AddAll`               | git add -A first (includes untracked files)                                                 |
| `-Tracked`              | commit tracked changes only, like git commit -a                                             |
| `-Amend`                | amend HEAD (no message = keep it); refuses -Push if HEAD is already on the upstream         |
| `-Push`                 | push afterwards (-u origin <branch> when there is no upstream)                              |
| `-Force`                | with -Amend -Push: push with --force-with-lease                                             |
| `-NoVerify / -Signoff`  | --no-verify / -s                                                                            |
| `-Live` / `-IT`         | interactively prompt for Conventional Commit type, scope, breaking flag, subject, and body   |
| `-NoGuard`              | skip the secrets and size guard for this commit                                             |

```powershell
gx commit fix the parser bug -Add src/parser.ps1
gx commit add cache -Type feat -Scope api -Body "TTL is 5m" -Add src/cache.ps1,tests/cache.Tests.ps1 -Push
gx commit -Amend -Message "better wording"
```

> The guard blocks .env files, keys, credentials files, files over 5 MB and token patterns, plus the literal value of your own token variables. It never prints what it matched.

> Quote a message that contains # ; | & > < $ or a word that starts with - : PowerShell would otherwise cut it off.

#### `gx push`

Push with a commit preview; sets the upstream on a new branch.

```powershell
gx push [-Remote r] [-Tags] [-Mr] [-CiSkip] [-Open] [-Force]
gx push -TagsOnly [-Force] [-Remote r] [-DryRun]
```

| Option      |                                                                            |
| ----------- | -------------------------------------------------------------------------- |
| `-Mr`       | GitLab: ask for a merge request via push options (-o merge_request.create) |
| `-CiSkip`   | GitLab: -o ci.skip                                                         |
| `-Open`     | open the merge/pull-request link that the server prints after the push     |
| `-Tags`     | also push tags                                                             |
| `-TagsOnly` | push all local tags without pushing branches; keep remote-only tags      |
| `-Force`    | branch pushes use `--force-with-lease`; with `-TagsOnly`, overwrite remote tags using `--force` |
| `-Remote r` | push somewhere other than origin                                           |

```powershell
gx push
gx push -Mr -Open
gx push -Force
gx push -TagsOnly -Force -DryRun    # preview replacing remote tags from local tags
gx push -TagsOnly -Force            # apply the replacement to origin
gx push -TagsOnly -Force -Remote upstream
```

`-TagsOnly` pushes the existing local tag objects, preserving annotations and signatures.
It supports detached HEAD and repositories without an upstream branch. It does not
recreate local tags, push branches, or delete remote-only tags. Omit `-Force` to push
new tags while letting Git reject replacements. `-DryRun` prints the planned Git
command without contacting the remote or changing refs; `-CommandTrace`, `-Json`,
and `-PassThru` also work. `-Mr` and `-Open` are branch options and cannot be used
with `-TagsOnly`. GitLab's `-CiSkip` remains available.

> Failures are translated: auth, not found (with the push-to-create story per provider), permission, rejected, network.

#### `gx pull`

Fast-forward only by default; says what to do when the branches diverged.

```powershell
gx pull [-Rebase | -Merge] [-Autostash]
```

| Option       |                                                                          |
| ------------ | ------------------------------------------------------------------------ |
| `-Rebase`    | git pull --rebase (linear history)                                       |
| `-Merge`     | git pull --no-rebase (merge commit)                                      |
| `-Autostash` | stash local changes around the pull; warns if re-applying them conflicts |

```powershell
gx pull
gx pull -Rebase -Autostash
```

#### `gx sync`

Fetch --prune, fast-forward if that is safe, report where you stand.

```powershell
gx sync [-All] [-Rebase | -Merge] [-Autostash] [-Push]
```

| Option             |                                                                             |
| ------------------ | --------------------------------------------------------------------------- |
| `-All`             | fetch every remote                                                          |
| `-Push`            | push when you are ahead afterwards                                          |
| `-Rebase / -Merge` | how to integrate when both sides moved (otherwise sync stops and tells you) |

```powershell
gx sync
gx sync -Rebase -Push
```

> Reports local branches whose upstream was deleted (gx branch -Clean removes them). Exit code is 1 when diverged.

#### `gx branch`

List branches with tracking state; clean up merged or gone ones.

```powershell
gx branch [-All]
gx branch -Clean
gx branch -Delete <name> [-Force]
```

| Option         |                                                                                 |
| -------------- | ------------------------------------------------------------------------------- |
| `-All`         | include remote branches                                                         |
| `-Clean`       | delete local branches merged into the default branch, or whose upstream is gone |
| `-Delete name` | git branch -d (safe); -Force = -D                                               |
| `-Force`       | with -Clean: also delete gone-but-unmerged branches                             |

```powershell
gx branch
gx branch -Clean -DryRun
gx branch -Delete wip/x -Force
```

> Never deletes the current or default branch.

#### `gx switch`

Pick from local and remote branches, switch directly by name, or create a new branch.

```powershell
gx switch
gx switch <branch> [-Create [-Base <ref>]]
```

With no branch argument, an interactive terminal opens the dependency-free selector. Type to filter, use Up/Down to move, Enter to switch, or Escape to cancel. Scripts, CI, redirected output, `-Quiet`, `-PassThru`, and `-Json` never prompt and must provide a branch name.

| Option      |                                      |
| ----------- | ------------------------------------ |
| `-Create`   | make the branch if it does not exist |
| `-Base ref` | start point for -Create              |

```powershell
gx switch
gx switch main
gx switch feat/cache -Create
gx switch hotfix -Create -Base v1.2.0
```

#### `gx rebase`

Replay the current branch onto the repository default branch or an explicit base, with guided conflict recovery.

```powershell
gx rebase [base] [-Autostash] [-Interactive] [-UpdateRefs]
gx rebase -Continue | -Abort | -Skip
```

| Option                         |                                                                 |
| ------------------------------ | --------------------------------------------------------------- |
| `-Autostash`                   | stash tracked changes around the rebase and restore them        |
| `-Interactive`                 | open Git's native rebase todo editor on an interactive terminal |
| `-UpdateRefs`                  | move other local refs that point into rewritten commits         |
| `-Continue`, `-Skip`, `-Abort` | continue after resolving, omit the current commit, or restore   |

```powershell
gx rebase
gx rebase origin/main -Autostash
gx rebase -Interactive main
gx rebase -Continue
```

Conflicts list each affected file and the exact continue, skip, and abort commands. Interactive rebases require a real terminal. For scripted `-Continue`, explicitly set `GIT_EDITOR` to a non-interactive command.

#### `gx stage`

Add selected changes to the index and show what remains.

```powershell
gx stage <paths...>
gx stage -All | -Tracked | -Patch
gx stage <paths...> -Intent
```

| Option     |                                                              |
| ---------- | ------------------------------------------------------------ |
| `-All`     | stage tracked and untracked changes                          |
| `-Tracked` | stage modifications and deletions of tracked files           |
| `-Patch`   | select hunks through Git's native interactive terminal UI    |
| `-Intent`  | make untracked paths visible to diff without staging content |

```powershell
gx stage src/app.ps1 tests/app.Tests.ps1
gx stage -All
gx stage new-file.ps1 -Intent
gx stage src/app.ps1 -Patch
```

Explicit paths are literal, including filenames with brackets or a leading dash. `-Patch` requires an interactive terminal, except when previewed with `-DryRun`.

#### `gx unstage`

Remove paths from the index without changing their worktree content.

```powershell
gx unstage [paths...] [-Patch]
```

With no paths, the complete index is unstaged. The command also works before the first commit, when `HEAD` does not exist.

```powershell
gx unstage
gx unstage src/app.ps1
gx unstage src/app.ps1 -Patch
```

#### `gx undo`

Soft-undo the last commit(s): changes stay staged.

```powershell
gx undo [-Count n] [-Force]
```

| Option     |                                                                                        |
| ---------- | -------------------------------------------------------------------------------------- |
| `-Count n` | how many commits                                                                       |
| `-Force`   | allow it when the commit is already on the upstream (you will need a force push later) |

```powershell
gx undo
gx undo -Count 2
```

> Counts commits along the current branch's first-parent history, so a merge counts as one commit. It can undo a root commit while on a branch and stops if shallow history hides the parent it needs.

#### `gx tag`

List tags and unreleased commits, create annotated tags, bump semver.

```powershell
gx tag
gx tag <name> [-Annotation text] [-Push]
gx tag -Bump patch|minor|major [-Push]
gx tag -Delete <name> [-Push -Force]
```

| Option          |                                                                       |
| --------------- | --------------------------------------------------------------------- |
| `-Bump kind`    | next version from the highest v1.2.3-style tag (keeps a v prefix)     |
| `-Annotation text` | custom annotation. Defaults to `snapshot`, or `release` for a SemVer tag with the `-release` suffix |
| `-Message text` | existing option for a custom annotation. `-Annotation` takes precedence when both are supplied |
| `-Lightweight`  | lightweight tag instead of annotated                                  |
| `-Base ref`     | tag a commit other than HEAD                                          |
| `-Push`         | push the tag                                                          |
| `-SyncManifest` | update `package.json` and `*.psd1` `ModuleVersion` to the tagged semver |
| `-Force`        | move an existing tag; with -Delete -Push, delete it on the remote too |
| `-Count n`      | how many tags to list (0 = all)                                       |

```powershell
gx tag
gx tag -Bump minor -Push
gx tag v2.0.0-release
gx tag v2.0.1 -Annotation "Fixes the export workflow" -Push
```

> The list ends with how many commits are unreleased since the last tag, which is your changelog starting point.

#### `gx log`

Graph log with coloured hashes, refs and subjects, soft cyan authors and muted teal dates. Full detail adds indented message bodies with a separate colour. Interactive log lines wrap inside the panel when borders are visible, and Git handles paging for both framed and plain output.

```powershell
gx log [paths] [options]
```

| Option                |                                                                                    |
| --------------------- | ---------------------------------------------------------------------------------- |
| `-Detail Full`        | adds author + email + dates, committer, signature status and indented message body |
| `-All`                | every branch and tag                                                               |
| `-Branch ref`         | log another ref                                                                    |
| `-Count n`            | default 25; 0 = unlimited                                                          |
| `-Author x / -Me`     | filter by author / by your git email                                               |
| `-Grep text`          | message contains text (case-insensitive)                                           |
| `-Since / -Until`     | date filters (2.weeks, 2026-01-01)                                                 |
| `-Merges / -NoMerges` | only / without merge commits                                                       |
| `-Stat`               | per-commit file stats                                                              |
| `-NoPager`            | print straight to the terminal                                                     |

```powershell
gx log
gx log -Detail Full -All -Count 10
gx log src/app.ps1
gx log -Me -Since 1.week -Grep fix
```

> One path uses --follow (renames) and drops the graph.

Panel border, width, padding, title placement and chrome gradient are configurable under `tui`. Set `tui.showBorder` to `false` to hide the frame, `tui.gradient.enabled` to `false` for a palette-coloured border, or `tui.enabled` to `false` for classic output.

#### `gx diff`

Working tree, staged, branch-vs-main or ref-vs-ref, with moved-line colouring.

```powershell
gx diff [paths] [options]
```

| Option              |                                                                        |
| ------------------- | ---------------------------------------------------------------------- |
| `-Staged`           | index vs HEAD                                                          |
| `-Main`             | this branch vs the default branch (merge-base, committed changes only) |
| `-Base ref`         | like -Main but against any ref                                         |
| `-Base a -To b`     | a..b between two refs (tags, branches, commits)                        |
| `-Stat / -NameOnly` | summaries                                                              |
| `-Word`             | word-level diff                                                        |
| `-NoPager`          | print straight to the terminal                                         |

```powershell
gx diff
gx diff src/app.ps1 -Staged
gx diff -Main -Stat
gx diff -Base v1.0.0 -To v1.1.0 -NameOnly
```

> The working-tree diff also lists new untracked files, which git diff never shows.

#### `gx open`

Open the repo, merge requests, issues, pipelines, a branch, a file... in the browser.

```powershell
gx open [repo|mr|new|issues|ci|branch|commit|tags|releases|<file>] [-Print]
```

| Option          |                                 |
| --------------- | ------------------------------- |
| `-Print`        | print the url only              |
| `-Remote r`     | use another remote              |
| `-OriginType t` | override the detected host type |

```powershell
gx open
gx open new
gx open ci -Print
gx open src/app.ps1
```

> URLs are built directly from the remote URL for GitLab, GitHub and Gitea/Forgejo (while `gx issue` and `gx mr` use provider APIs). Map self-hosted hosts under "hosts" in the config.

### repo setup

#### `gx setup`

Origin (or another remote), push url and the env-reading credential helper.

```powershell
gx setup [-Name repo] [-Namespace ns] [-Push] [options]
```

| Option                       |                                                                                                   |
| ---------------------------- | ------------------------------------------------------------------------------------------------- |
| `-OriginType t`              | gitlab \| github \| gitea \| custom (default from `originType`; inferred from an existing remote) |
| `-Server host[:port]`        | self-hosted server                                                                                |
| `-Name / -Namespace / -User` | override what is resolved from the remote or folder                                               |
| `-Remote name`               | configure a remote other than origin (e.g. upstream)                                              |
| `-TokenVar VAR`              | override the token environment variable for this setup                                            |
| `-TokenStorage`              | Env (default: clean url + helper) \| Url (plaintext, opt-in) \| Manager (your credential manager) |
| `-PushUrl url`               | separate push url; HTTP credentials require explicit `-TokenStorage Url`                          |
| `-Push`                      | push -u afterwards                                                                                |
| `-Force`                     | replace the selected remote's fetch and push defaults when changing host or repo                  |

```powershell
gx setup
gx setup -Push
gx setup -OriginType github -Force -Push
gx setup -Remote upstream -Namespace other -Name tool
gx setup -TokenStorage Url
```

> Migrates a remote that still has user:token@ in its URL. Fills user.name/email from the config identity when the repo has none.

An explicit `-OriginType` chooses that provider's host when switching providers. Use `-Server` for an explicit host. On a forced switch, fetch and push go to the new repository unless you supply a separate `-PushUrl`. Setup gives an untracked branch an upstream on the selected remote, and `-Push` publishes the branch through a regular Git push.

#### `gx init`

Git init, scaffolds, optional first commit, then setup.

```powershell
gx init [-Message "first commit"] [-Push] [-Gitignore node,os] [-Readme] [-License MIT]
```

| Option                   |                                                         |
| ------------------------ | ------------------------------------------------------- |
| `-Message text`          | stage everything and commit (the secrets guard applies) |
| `-Push`                  | push -u; on GitLab the push creates the project         |
| `-Gitignore names`       | templates to include (default: secrets, os, editor)     |
| `-NoIgnore`              | do not create a .gitignore                              |
| `-Readme / -License MIT` | create README.md / LICENSE if missing                   |
| `-Branch b`              | initial branch (default main)                           |

```powershell
gx init -Message "chore: init" -Push
gx init -Gitignore powershell -Readme -License MIT -Message "chore: init"
```

> -DryRun creates nothing.

#### `gx clone`

Clone with the env token, then run setup and cd into it.

```powershell
gx clone <repo | ns/repo | url> [-Dir path] [-NoCd]
```

| Option                              |                            |
| ----------------------------------- | -------------------------- |
| `-Dir path`                         | target folder              |
| `-NoCd`                             | stay in the current folder |
| `-Server / -OriginType / -TokenVar` | as for setup               |

```powershell
gx clone helm-core
gx clone group/sub/tool -Dir tool
gx clone https://gitlab.com/ns/repo.git
```

> A bare name uses your namespace. A token embedded in a URL you paste is not stored.

#### `gx mirror`

Add or refresh a separate "mirror" remote and optionally push to it.

```powershell
gx mirror <https-url> [-Push [-All]] [-MirrorRefs]
```

| Option        |                                                                                                    |
| ------------- | -------------------------------------------------------------------------------------------------- |
| `-Push`       | push the current branch to the mirror                                                              |
| `-Push -All`  | all branches and all tags, never deletes anything                                                  |
| `-MirrorRefs` | set remote.mirror.mirror (deletes remote-only refs and pushes tracking refs; needs -Force to push) |

```powershell
gx mirror https://github.com/me/repo.git
gx mirror -Push -All
```

> The provider is inferred from the host. Same host as origin shares origin's credential helper.

#### `gx ignore`

.gitignore templates, added idempotently.

```powershell
gx ignore <templates...>
gx ignore -List
```

| Option  |                                             |
| ------- | ------------------------------------------- |
| `-List` | show templates (built in + from the config) |

```powershell
gx ignore node os
gx ignore -List
```

> Each block is marked "# gx:<name>" so re-running adds nothing twice. Warns about tracked files that now match.

#### `gx config`

Show the effective configuration, or write an example config file.

```powershell
gx config [-Reload]
gx config reload
gx config -Create [-Force]
```

| Option    |                                                      |
| --------- | ---------------------------------------------------- |
| `-Create` | write ~/.gx.json (or $env:GX_CONFIG) with an example |
| `-Reload` | reload the file and show the effective settings      |

```powershell
gx config
gx config -Create
```

> The file overlays the defaults at the top of gx.ps1. Use `gx config reload` to reread edits in the current PowerShell session. The `pallete` spelling is accepted for existing files. Use `palette` in new files.

#### `gx gitconfig`

Read or edit Git settings at repository or user scope. `-Scope Local` is the default. `set` replaces the key's values, `add` appends a value, and `unset` removes all values for the key. Use `-DryRun` to preview a change.

```powershell
gx gitconfig list -Scope Global
gx gitconfig get user.email -Scope Local -Json
gx gitconfig set pull.ff -Value only -Scope Local
gx gitconfig add safe.directory -Value /path/to/repo -Scope Global
gx gitconfig unset pull.ff -Scope Local
gx gitconfig export -Scope Local -File repo-settings.ps1
```

`export` emits a replayable PowerShell script and can also write it to `-File`. It preserves repeated values and omits credential helpers, authorization headers, and recognised secrets unless you pass `-IncludeSensitive`. List and get redact those values by default.

#### `gx issue`

List, open, create, download, or push issues on the fetch repository for `-Remote`, which defaults to `origin`. GitHub, GitLab, Gitea, and Forgejo use their issue APIs. GX looks for the remote's configured token environment variable. Use `-TokenVar` to select another. Map self-hosted servers under `hosts` in GX config. The token needs issue read or write access for the operation you choose.

```powershell
gx issue list [-Label bug] [-Count 25]
gx issue open 42
gx issue create -Title 'Feature request' -Body 'The requested behaviour' -Label feature -Assigned sgkens -Priority medium -DryRun
gx issue pull 42
gx issue push -File gx-issue-42.md
gx issue create -File issue-draft.md
```

`list` displays open issue IDs, titles, and labels (skipping pull requests). `open <number>` pulls the issue Markdown file if not already present (or with `-Force`) and opens it using `"editor"` from GX config, `$env:GX_EDITOR`, `$env:VISUAL`, `$env:EDITOR`, `zed` (if on `PATH`), or `git core.editor`. `push` updates the remote issue from edited Markdown front matter and body. Priority is a label such as `priority:medium`. On GitHub, Gitea, and Forgejo, create the labels on the forge before using them here. `pull` saves `gx-issue-42.md` in the current folder unless you pass `-File`. It protects existing files unless you pass `-Force`.

#### `gx mr`

List, create, or update Merge Requests (GitLab) or Pull Requests (GitHub, Gitea, Forgejo) via provider APIs using the same token configuration as `gx issue`.

```powershell
gx mr list [-Count 25]
gx mr create [-Title "feat: add list"] [-Body "Details"] [-Base main]
gx mr update 7 [-Title "fix: CI"] [-Body "Updated"]
```

#### `gx changelog`

Generate or prepend Conventional Commit release notes grouped into `Breaking Changes`, `Features`, `Fixes`, `Performance`, `Refactors`, `Documentation`, and `Other`.

```powershell
gx changelog
gx changelog -Base v0.1.0 -To v0.2.0
gx changelog -File CHANGELOG.md -Name v0.2.0
```

### diagnose

#### `gx check`

Does the token work, and does the repo exist? (via `git ls-remote`).

```powershell
gx check [-Remote r]
```

| Option      |                                 |
| ----------- | ------------------------------- |
| `-Remote r` | check one remote (default: all) |

```powershell
gx check
gx check -Remote mirror
```

> Never prompts. On GitLab, "not found" may just mean the first push has not created the project yet.

#### `gx doctor`

Versions, identity, credential helpers, token variables and a real credential test.

```powershell
gx doctor [-Fix [-Force]]
```

| Option   |                                                          |
| -------- | -------------------------------------------------------- |
| `-Fix`   | apply recommended global git defaults (only where unset) |
| `-Force` | with -Fix: also overwrite existing values                |

```powershell
gx doctor
gx doctor -Fix
```

> Prints token lengths, never values.

#### `gx sweep`

One table for many repos; finds and migrates plaintext tokens.

```powershell
gx sweep [folders...] [-Depth n] [-Fix]
```

| Option          |                                                               |
| --------------- | ------------------------------------------------------------- |
| `-Depth n`      | how deep to look (default 2)                                  |
| `-Detail Full`  | list every remote per repo                                    |
| `-Fix`          | migrate remotes that hold a token to the env helper           |
| `-TokenVar VAR` | for hosts gx cannot infer                                     |
| `-Force`        | migrate even when the embedded token differs from the env var |

```powershell
gx sweep ~/src
gx sweep ~/src -Fix -DryRun
gx sweep -Depth 3
```

> -Fix never touches a repo whose env var is unset (it would stop working). Roots default to "roots" in the config.

#### `gx semver`

Calculates the **next SemVer version** from Conventional Commits in Git history without creating a tag.
Finds the nearest reachable stable tag (`vX.Y.Z` or `X.Y.Z`) and scans commits made after it.
When the repository has no stable tags, `vX.Y.Z-release` and `X.Y.Z-release` tags
are detected automatically. Use `-TagSuffix` to select another literal suffix.
Set `semver.tagSuffix` in your config to choose a default suffix; an explicit
`-TagSuffix` (or `-Prefex`) overrides that setting.
The highest change type determines the bump, applied exactly once.

```powershell
gx semver
gx semver [-TagSuffix suffix] [-Base tag]
gx semver [-MinorTypes feat] [-PatchTypes fix,perf]
```

| Option              |                                                       |
| ------------------- | ----------------------------------------------------- |
| `-TagSuffix suffix` | literal tag suffix, e.g. `-release` (alias: `-Prefex`) |
| `-Base tag` | explicit release-tag baseline, including outside HEAD's ancestry |
| `-MinorTypes types` | commit types that bump MINOR (default: `feat`)        |
| `-PatchTypes types` | commit types that bump PATCH (default: `fix`, `perf`) |

```powershell
gx semver                                          # next version, uses defaults
gx semver -TagSuffix '-release'                     # select release-suffixed tags
gx semver -TagSuffix ''                             # stable tags only, overriding config
gx semver -Base v0.43.7-release                      # explicit baseline after a history rewrite
gx semver -MinorTypes feat,docs -PatchTypes fix    # custom bump rules
gx semver -PassThru                                # result object: Data.semver
gx semver -Json | ConvertFrom-Json                 # machine-readable
```

> Scans from the nearest reachable stable SemVer tag to HEAD. One bump is applied per release
> regardless of how many commits of that type exist. The result is stored in `Data.semver` when
> using `-PassThru` or `-Json` for scripting and CI pipelines.
>
> Matching tags outside the current branch history cause an error instead of a
> reset to `0.0.0`. Fetch complete history and tags, then select a known release
> with `-Base` when working across rewritten or divergent histories. An explicit
> baseline scans `tag..HEAD`; review that range because rewritten commits can
> appear as new commits. The command does not fetch or move tags automatically.

## Interactive selection

`-Live` (alias `-IT`) opens the embedded GX menu adapted from Rivet's `smenu`.
Ordinary commands keep their current behaviour; `gx switch` without a branch
continues to open the menu automatically in a terminal.

```powershell
gx switch -IT                  # choose a local or remote branch
gx switch feature -Live        # start with a filter
gx branch -Live                # list local branches, then select one to switch
gx branch -All -IT             # include remote branches
gx log -Live -NoPager           # select a branch or tag to inspect
gx diff -Live -Stat             # select a comparison base
gx ignore -Live                # select a gitignore template to add
gx open -Live -Print            # select a destination and print its URL
```

Type to filter labels and descriptions; Backspace edits the filter. Up/Down,
Home/End and PageUp/PageDown navigate, Enter selects, and Escape cancels without
running the action. Tab or Shift+Tab cycles Card, Inline, Minimal and Pager;
PageUp/PageDown scroll the description in Pager mode. The menu redraws on resize,
remembers its display mode and last selection within the session, and restores
the terminal when it exits. It uses GX palette colours and respects `NO_COLOR`.
Live-menu colours and emphasis are configured under `palette.menu`; defaults use
grey italic descriptions and commit messages, pastel magenta hashes, bold pastel
cyan controls, a bold lavender title and a bold soft-green selection.

Menus reject CI, redirected input/output, `-Quiet`, `-Json` and `-PassThru` so
scripts cannot block waiting for input. `-DryRun` can be combined with selection:
the chosen action is previewed using its existing dry-run behaviour. Explicit
creation/deletion options, fixed log refs, and fixed diff bases cannot be mixed
with `-Live`; use the corresponding command directly instead.

## Command debugging

PowerShell already provides `-Debug` as a common parameter. GX uses it to print
the complete, masked Git command **before** execution and before Git's output.
The command writer is separate from ordinary result rows and from post-execution
timing traces; it does not open a PowerShell debug confirmation prompt.

```powershell
gx push -TagsOnly -Force -Debug -DryRun
gx status -Debug -CommandTrace
(gx semver -Debug -Quiet -PassThru).Data.debug
```

Captured Git calls, streaming writes, native log/diff/editor calls, semver reads,
credential-helper probes and browser launches use the debug writer. Arguments
are quoted for display, credential values are masked, and commands against other
folders include `-C`. Dry-run writes are labelled `[debug:dry]`. `-Quiet` and
`-Json` suppress debug display; `Data.debug` still contains the masked command
sequence, directory and `Planned` dry-run flag. `-Debug:$false` disables it.
Debug state is cleared after each invocation, including failures.

## Command trace

`-CommandTrace` works on every mode. It shows **every git command the action runs**, in order, with the exit code and how long it
took, so you can see exactly what a `gx` command did (or why it is slow):

```text
$ gx setup -Push -CommandTrace
  [trace] #01 read  exit 0      9 ms  git rev-parse --show-toplevel
  [trace] #02 read  exit 0      9 ms  git config --get remote.origin.url
  [trace] #03 read  exit 1      4 ms  git config --local --get-all credential.https://gitlab.com.helper
 ...
  [trace] #06 write exit 0      4 ms  git config --local --add credential.https://gitlab.com.helper '!f() { test $1 = get || ...
 ...
  [trace] #11 write exit 0     15 ms  git push -u origin main
  [trace] 11 git command(s): 7 read, 4 write, 0 live, 0 dry-run (not executed); 4 exited non-zero, 63 ms in git
```

- **Kinds:** `read` (captured, inspects state), `write` (changes something), `live` (streams to your terminal: `log`, `diff`), `dry`
  (a write that `-DryRun` printed instead of running: shown as _not run_), plus `file` / `open` for the few things gx does that are not git
  (writing `.gitignore`/config, launching a browser).
- **A non-zero exit is not necessarily a failure.** Reads probe: `git config --get` exits 1 when a key is unset, `rev-parse --verify` when a ref
  is missing. gx colours those as a warning and only marks a failing _write_ in red. Failed commands show the first lines of git's error underneath.
- **Everything is masked.** Commands and errors go through the same masking as the rest of gx (`user:****@`, and the value of your token
  variables). The `git credential fill` check in `gx doctor` is recorded as a command but its output, which contains the token, is not.
- **Structured:** `-PassThru`/`-Json` add `Data.trace`, an array of `{ Seq, Time, Action, Kind, Dir, Command, ExitCode, Ms, Executed, OutputLines, Error }`.
  With `-Quiet` nothing is printed but the data is still there:

  ```powershell
  (gx sync -CommandTrace -Quiet -PassThru).Data.trace | Where-Object Kind -eq write | Select-Object Ms, Command
  ```

- **Log file:** set `GX_TRACE_LOG` (or `"traceLog"` in the config) and each traced run is _appended_ to that file, one line per command with a
  timestamp and the action. Without the flag nothing is written.
  ```text
  2026-09-21T15:49:21+00:00  gx setup  [write] exit=0 15ms  git push -u origin main   (/home/me/src/helm-core)
  ```
- In `gx sweep`, each line also shows which repository the command ran in.
- Tracing is switched off again when the action ends (even if it throws), so it can never leak into tab completion.

## How tokens are handled

The problem: `git clone https://user:TOKEN@gitlab.com/...` stores the token in plaintext in `.git/config` of every
clone, where it is copied by backups, cloud-synced folders and screenshots, and shows up in `git remote -v`.

What `gx setup` does instead (`-TokenStorage Env`, the default):

```text
$ git config --local --get-regexp 'credential|remote.origin.url'
remote.origin.url https://gitlab.com/sgkens/demo.git
credential.https://gitlab.com.helper                                   <- empty entry: reset the helper chain for this host
credential.https://gitlab.com.helper !f() { test "$1" = get || return 0; pwsh -NoLogo -NoProfile -NonInteractive -EncodedCommand <encoded-reader>; : gx-token-var=GITLAB_API_KEY; }; f
```

- The remote URL is clean.
- The helper is **scoped to the host** and lives in the repo's local config, so it never overrides your global
  credential manager for other hosts.
- The token is read from `$env:GITLAB_API_KEY` **when git asks for it**. The value is not stored anywhere. Rotate the
  variable and every repo follows.
- If the variable is unset the helper prints a one-line reason and returns _nothing_ (instead of sending an empty
  password), so git fails with a clear message rather than a confusing 401.
- Values that end up inside the shell helper (host, user, variable name) are validated against injection.

The default `tokenHelperShell` is `PowerShell`: Git launches `pwsh` without profiles to read the inherited process
environment. The encoded command contains reader code and variable names only. It contains no token.
Set `"tokenHelperShell": "Sh"` in `~/.gx.json` to use a POSIX shell reader instead. Both readers use the same environment
on Windows and Linux; neither reads ordinary PowerShell variables such as `$GITHUB_API_KEY` or unexported Bash variables.
Re-run `gx setup` in each existing repo after changing the setting to replace its installed helper.

In the PowerShell session that runs `gx`, set the token before setup or push:

```powershell
# PowerShell on Windows or Linux; substitute your token locally.
$env:GITHUB_API_KEY = '<your-token>'
gx setup
gx push
```

When launching PowerShell from Bash, use `export GITHUB_API_KEY=...` before starting `pwsh`. An existing PowerShell
process does not pick up environment changes made later in another terminal. Use `gx doctor` to check presence and
credential resolution without printing the token. Normal `$GITHUB_API_KEY = ...` assignments do not set the environment.

| `-TokenStorage` | URL in `.git/config`              | Use when                                                    |
| --------------- | --------------------------------- | ----------------------------------------------------------- |
| `Env` (default) | clean                             | you keep tokens in environment variables                    |
| `Manager`       | clean, no local helper            | you prefer your OS credential manager (removes gx's helper) |
| `Url`           | **contains the token, plaintext** | you accept that (warns every time); opt-in only             |

**Migrating existing clones:** `gx setup` fixes the current repo; `gx sweep <folder> -Fix` does all of them. It never
touches a repo whose token variable is unset (it would stop working) and never silently switches accounts: if the
embedded token differs from the variable it stops unless you pass `-Force`. **Rotate any token that has ever sat in a
`.git/config`** that was synced or backed up; migrating does not un-leak it (`gx sweep -Fix` reminds you).

Tokens are also masked (`user:****@`) in every line gx prints and in `-PassThru`/`-Json` results, and `gx doctor` prints
token _lengths_, never values.

## Safety features

**Secrets and size guard (`gx commit`).** Looks at what is about to be committed and refuses configured risky names, sizes, and content patterns:

| Kind                   | Examples                                                                                                                                                                                                                                         |
| ---------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Files by name          | `.env`, `.env.production` (not `.env.example/.sample/.template/.dist`), `*.pem`, `*.key`, `*.p12`, `*.pfx`, `*.jks`, `*.kdbx`, `id_rsa`/`id_ed25519`..., `.netrc`, `.npmrc`, `.pypirc`, `.git-credentials`, `credentials.json`, `secrets.yml`... |
| Content of added lines | GitLab `glpat-...`, GitHub `ghp_/gho_/github_pat_...`, AWS `AKIA...`, Slack `xox?-...`, `-----BEGIN ... PRIVATE KEY-----`                                                                                                                        |
| Your own secrets       | the literal value of any of your token environment variables                                                                                                                                                                                     |
| Size                   | any file over 5 MB (including hidden dotfiles)                                                                                                                                                                                                   |

It reports `path : reason`, never the matched text. `-NoGuard` overrides once (and says so). Tune it in the config
(`guard.allowPaths`, `guard.extraContentPatterns`, `guard.maxFileMB`). `gx init` also writes a `.gitignore` covering secrets
_before_ the first commit, so `.env` is normally never staged at all; the guard is the second line of defence.

**Other guards**

- `pull`/`sync` are fast-forward-only by default and say what to do when the branches diverged (exit code 1). `-Rebase`,
  `-Merge`, `-Autostash` are explicit; a conflict while re-applying an autostash is reported rather than glossed over.
- `push -Force` uses `--force-with-lease` for branch pushes and warns on the default branch. `push -TagsOnly -Force` and
  `tag -Force -Push` when replacing an existing tag use `--force` for tags. `commit -Amend -Push` on a commit that is
  already upstream requires `-Force`.
- `undo` refuses when the commit is already on the upstream (unless `-Force`); it is a soft reset, so the changes stay staged.
- `branch -Delete/-Clean` never delete the current or default branch; unmerged branches need `-Force`.
- `setup` will not repoint an existing remote at a different host or repository without `-Force`.
- `tag -Delete -Push` (removing a published tag) needs `-Force`.
- `-DryRun` prints the exact git commands instead of running them, for every state-changing mode.
- Push/clone/fetch failures are translated into what actually happened (bad token, no permission, repo does not exist, non-fast-forward,
  network), with the provider-specific hint (for example why GitHub has no push-to-create while GitLab does).

## Scripting

```powershell
$r = gx status -PassThru -Quiet
$r.Ok            # $true / $false           (also: $LASTEXITCODE is 0 / 1)
$r.Mode          # 'Status'
$r.Rows          # every line gx would have printed: Level (ok|warn|fail|info|dry|run|detail), Label, Value
$r.Data          # mode-specific data: status, remotes, branches, tags, unreleased, url, sweep, check, guard, templates, config

gx sweep ~/src -Json | ConvertFrom-Json | ForEach-Object { $_.Data.sweep } | Where-Object Auth -eq PLAINTEXT
gx open ci -Print -PassThru -Quiet | ForEach-Object { $_.Data.url }

if ((gx commit "wip" -AddAll -PassThru -Quiet).Ok) { gx push -Quiet }
```

- `-Quiet` suppresses GX status rows but preserves the native `log`/`diff` stream; `$LASTEXITCODE` still works. `-Json` implies `-Quiet`, and `log`/`diff` refuse `-Json`.
- Tokens are masked in `Rows` and `Data` exactly as on screen.
- Colour: `NO_COLOR` is honoured and output that is redirected to a file/pipe is plain.

## ShellDock execution

Add, commit, clone, fetch, pull and push run through the embedded ShellDock worker, with a delayed ASCII spinner on
interactive terminals. `-Quiet`, `-Json`, redirected output and dry runs remain free of progress animation.
Git output streams as it arrives, with secret masking applied before display and each line recorded once.
Failures and command traces retain their existing result format.

[`New-ShellDock.psm1`](New-ShellDock.psm1) is the standalone source you can copy back to another module folder.
It requires no external UI helpers. After editing it, run `./tools/Sync-ShellDock.ps1` to update the embedded function.
See [ShellDock usage and parameters](ShellDock.md) for `-Stream`, spinner frames, gradient colours, arguments, timeouts and isolation behaviour.

## Config file

`~/.gx.json` (or the path in `$env:GX_CONFIG`) overlays the defaults at the top of `gx.ps1`. A complete example is in
[`gx.example.json`](gx.example.json); `gx config -Create` writes it, `gx config` shows the effective result and reports unknown
keys and bad patterns, `gx doctor` reports an unreadable file. A broken file is ignored with a warning; it never stops gx.

GX reads the config when it starts and before each command. Run `gx config` to check edits, or use the
compatible `gx config -Reload` form. `gx config -Create` writes the example file. Tokens stay in environment
variables. `providers.*.tokenVar` stores their names only.

For example, a minimal user config can contain:

```json
{
  "originType": "github",
  "semver": { "tagSuffix": "-release" },
  "providers": { "github": { "tokenVar": "GITHUB_API_KEY" } },
  "palette": { "subject": 252, "body": 250 }
}
```

`originType` supplies the provider for new remotes and bare clone names. Existing remote hosts are inferred.
An explicit `gx setup -OriginType github` selects GitHub's configured server; changing an existing GitLab remote
requires `-Force`. `-Server` overrides the server, including self-hosted installations. Setup stores repository
URLs and credential helpers in `.git/config`; it does not save command flags to the user config. There is no
automatic per-repository `.gx.json` overlay; use `$env:GX_CONFIG` to select another user config file.

When configuring an existing repository, `gx setup` checks `-TokenVar` first, then the provider's
configured `tokenVar`, then the saved helper, then the built-in default. After changing the provider's
variable, run `gx setup` in the existing repository to update its Git helper.

`semver.tagSuffix` is a literal suffix, such as `"-release"`. Set it to `null`
(the default) to keep automatic tag detection, or `""` to use stable tags only.
After editing, run `gx config -Reload`; `gx config` shows the selected suffix.
This setting affects `gx semver`; it does not rename tags or change `gx tag`.

| Key                                       | Meaning                                                                                                                        |
| ----------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------ |
| `user`, `namespace`, `branch`, `logCount` | your account, default namespace for bare repo names, initial/default branch, log length                                        |
| `originType`                              | `gitlab` (default), `github`, `gitea`, or `custom`; default for new remotes and bare clone names                               |
| `tokenHelperShell`                        | `PowerShell` (default, requires `pwsh` on PATH) or `Sh`; re-run `gx setup` to refresh existing helpers                         |
| `semver.tagSuffix`                        | default literal suffix for `gx semver`; `null` = automatic, `""` = stable tags only; `-TagSuffix` overrides it                 |
| `providers`                               | `gitlab`, `github`, `gitea`, or `forgejo` with `server` and `tokenVar`                                                         |
| `hosts`                                   | map a self-hosted host to a provider, e.g. `"git.corp.example": "gitlab"` (used for token variable, error hints and `gx open`) |
| `identity`, `identities`                  | `name`/`email` written to a repo's _local_ config on setup/clone/init **only if it has none**; `identities` is per host        |
| `commitTypes`, `commitTypesAdd`           | replace / extend the allowed conventional-commit types                                                                         |
| `guard`                                   | `enabled`, `maxFileMB`, `allowPaths` (wildcards the guard skips), `extraNamePatterns`, `extraContentPatterns` (`{name, re}`)   |
| `roots`                                   | default folders for `gx sweep`                                                                                                 |
| `traceLog`                                | file that `-CommandTrace` appends to (same as `$env:GX_TRACE_LOG`)                                                             |
| `gitignore`                               | `default` templates for `gx init`, and your own `templates`                                                                    |
| `recommended`                             | the global git settings `gx doctor -Fix` applies (only where unset)                                                            |
| `palette`                                 | xterm-256 colour codes (0–255) for general output, log, status, and config labels; `menu` contains live-menu colour and emphasis roles (see below) |
| `tui`                                     | all interactive GX panels: `enabled`, `showBorder`, border style, padding, sizing, title alignment, palette roles, and chrome `gradient` |

The file-status and log accents can be overridden independently: `palette.modified` defaults to `216`
(pastel orange), `palette.untracked` to `151` (soft green), `palette.author` to `117` (soft cyan), and
`palette.date` to `109` (muted teal). `NO_COLOR` and redirected output remain plain; result objects and JSON
never include display colours.

Live menus have independent roles under `palette.menu`, so styling them does not
change ordinary logs or status output:

| Role | Default colour (xterm-256) | Default emphasis |
| --- | --- | --- |
| `title` | `183` — pastel lavender | bold |
| `controls` | `117` — pastel cyan | bold |
| `label` | `252` — soft white | normal |
| `selected` | `151` — pastel green | bold |
| `description` | `244` — grey, including commit messages | italic |
| `hash` | `182` — pastel magenta | normal |
| `border` | `60` — muted slate blue | normal |

Each role accepts a colour number or a partial object containing `color`, `bold`
and `italic`. Colours must be integers from 0 to 255; emphasis values must be
JSON booleans. Unspecified properties retain their defaults. Invalid menu style
properties produce config notes and retain the corresponding defaults.

```json
{
  "palette": {
    "menu": {
      "hash": 182,
      "description": { "color": 244, "italic": true },
      "controls": { "color": 117, "bold": true },
      "selected": { "color": 151, "bold": true }
    }
  }
}
```

Run `gx config -Reload` after editing. The effective menu styles are available in
`(gx config -Quiet -PassThru).Data.config.MenuPalette`. `NO_COLOR` disables
colour, bold and italic styling together; selection data and labels stay plain.

Interactive GX messages use command-scoped panels. Native Git output streams between panels. TUI defaults are a rounded border, one cell of padding, terminal width capped at 120 columns, a left-aligned title, and a four-step horizontal cyan-to-magenta gradient around the frame. `width: 0` follows the terminal and `maxWidth: 0` removes the cap. `borderStyle` accepts `Rounded`, `Thin`, or `Double`. Palette roles accept any configured palette key or `none`. Redirected, `-Quiet`, `-Json`, and `-PassThru` output remains unframed.

Set `showBorder: false` to keep the title and content colours with no frame. The default is `true`.

The nested `gradient` object accepts `enabled`, `mode`, `steps` (2–6 colours including both endpoints), `start` and `end` RGB triples, and `colorMode` (`Auto`, `TrueColor`, `Xterm256`). In `Horizontal` mode, the left and right edges match their corners. `Vertical` shades both sides from top to bottom. `PerToken` colours connected shapes, so the connected frame shares one colour. Panel content keeps its own colours. `Auto` uses truecolor when the terminal advertises it and maps the palette to xterm-256 otherwise. `NO_COLOR` disables gradient and palette escapes. `gx config` reports invalid values and shows the effective gradient settings.

The `spinner` object configures ShellDock progress spinners for Git and API calls (`gx issue`, `gx mr`): `enabled` (`true`), `type` (`line`, `bounce`, `bar`, `dots`, `pulse`, or a custom key in `types`), `intervalMs` (`25`–`2000`, default `100`), and `types` (map of preset names to arrays of 1–8 printable ASCII frames). `gx issue create|push` and `gx mr create|update` also return the sent payload in normal output, `-Json`, `-PassThru`, and `-Raw`.

Built-in `.gitignore` templates: `secrets os editor powershell node python dotnet hugo jekyll eleventy php rust go`
(`gx ignore -List`). Blocks are marked `# gx:<name>` so re-applying adds nothing twice.

## Environment variables

| Variable                                                | Purpose                                                   |
| ------------------------------------------------------- | --------------------------------------------------------- |
| `GITLAB_API_KEY`, `GITHUB_A .. PI_KEY`, `GITEA_API_KEY` | tokens, read by the credential helper at use time         |
| `GX_USER`, `GX_NAMESPACE`                               | override `user` / `namespace`                             |
| `GX_CONFIG`                                             | path of the config file                                   |
| `GX_TRACE_LOG`                                          | file that `-CommandTrace` appends every traced command to |
| `NO_COLOR`                                              | disable colour                                            |

## Tab completion

`./gx.ps1` exposes its parameter metadata directly, so parameter names and `ValidateSet` values complete even in a clean session. Importing the module or dot-sourcing `gx.ps1` also registers the repository/config-aware completers for all three invocation forms: `gx`, `./gx.ps1`, and the extensionless `./gx` launcher. PowerShell treats `./gx` as a native command, so its completion registration requires the module or dot-sourced script to be loaded first.

- **Parameter names** complete natively: `gx commit fix -Ty<Tab>` -> `-Type`, `gx -Comm<Tab>` -> `-CommandTrace`. There are ~95 parameters, so
  press `Ctrl+Space` (PSReadLine's menu; that is its default binding on Windows) to browse them, or run `Set-PSReadLineKeyHandler -Key Tab -Function MenuComplete` to make Tab open the menu on any platform.
  `gx <mode> -Help` lists just the options that apply to a mode.
- **Values**, taken from the repository or your config (nothing is fetched from a server):

| Parameter                         | Completes                                                                                                         |
| --------------------------------- | ----------------------------------------------------------------------------------------------------------------- |
| mode (first word)                 | the modes                                                                                                         |
| `switch <branch>`, `-Branch`      | branches, including remote-only ones                                                                              |
| `-Base`, `-To`                    | branches, tags and remote refs                                                                                    |
| `tag <name>`, `tag -Delete`       | tags                                                                                                              |
| `branch -Delete`                  | branches                                                                                                          |
| `-Remote`                         | remotes                                                                                                           |
| `-Type`, `-Scope`                 | commit types; scopes already used in this repo's history (most used first)                                        |
| `-Author`                         | authors in recent history                                                                                         |
| `-Since`, `-Until`                | `1.week`, `2.weeks`, `yesterday`, today's date...                                                                 |
| `-Namespace`, `-Server`, `-User`  | from your config and this repo's remotes                                                                          |
| `-TokenVar`                       | environment variable **names** that look like tokens (the tooltip says whether it is set; values are never shown) |
| `ignore <template>`, `-Gitignore` | the `.gitignore` templates                                                                                        |
| `-License`                        | `MIT`                                                                                                             |
| `help <mode>`, `open <target>`    | modes / targets                                                                                                   |
| `diff`/`log` paths                | tracked and changed files                                                                                         |

Outside a repository the git-based completers return nothing (PowerShell then offers file names as usual), never git's error text.

## Testing

```powershell
Install-Module Pester -MinimumVersion 5.0 -Scope CurrentUser    # once
Invoke-Pester ./tests -Output Detailed
```

The tests run in a throw-away sandbox: a temp folder, a private global git config (`GIT_CONFIG_GLOBAL`), bare
repositories standing in for GitLab/GitHub through `url.<path>.insteadOf`, and fake tokens. **No network, and your real git
config and `~/.gx.json` are never read or written.** Coverage: URL parsing, masking, error translation, config loading,
the credential helper (a real `git credential fill`, with the variable set and unset), `setup` (idempotence, migration,
storage modes, injection validation, second remotes, identity), `init` scaffolds, `ignore`, `commit` and every guard rule,
`status`, `push`/`pull`/`sync` including divergence and rejected pushes, `branch`/`switch`/`rebase`/`stage`/`unstage`/`undo`, `tag` (bump, push, delete),
`open` URL building per provider, `sweep` including `-Fix`, `log`/`diff`, `clone`/`mirror`, `check`/`doctor`, the help system
(every mode documented, colour on and off), the scripting surface, running the file directly (argument forwarding, exit codes), command tracing (masking, log file, reset), and parameter completion.

GitHub Actions runs Pester and PSScriptAnalyzer on pull requests and pushes to `main` or `develop`. Pester enforces an 85% coverage floor and publishes the test and coverage reports. The analyzer job fails on error-level findings.

## Design decisions

- **`gx`, not `gitu`:** two keystrokes and not a PowerShell builtin alias.
- **Git for repository operations.** Setup, push, pull, and check use Git. Issue commands use the selected forge's API.
  The cost: no project creation on GitHub (push-to-create does not exist there) and no MR/PR state; `gx open` gets you to
  the page instead.
- **Environment-variable helper as the default.** Uses only git's documented credential-helper interface; see above.
- **Mirror is a separate `mirror` remote**, not extra push URLs on `origin`, so a failing mirror can never block a normal push.
  `remote.mirror.mirror=true` (which deletes remote-only refs) is opt-in behind `-MirrorRefs` and needs `-Force` to push;
  `mirror -Push -All` (all branches and tags, deletes nothing) is the safe default.
- **PowerShell 7.3+ only.** Native argument handling was fixed in 7.3; supporting 5.1 needed quoting shims that were the main
  source of bugs.
- **The help table is data** (`$script:GxDocs`): `gx help`, `gx <mode> -Help`, and `Get-Help gx` share one source, and a test fails if a mode is added without documentation.

## Known limitations

Stated plainly, so you know what has and has not been exercised:

- **Verified on Linux** (PowerShell 7.4.6, git 2.43). Windows and macOS paths (`Start-Process`/`open` for `gx open`, Git for
  Windows' `sh` for the helper, path handling) are written for them but **not run here**.
- **No real GitLab/GitHub/Gitea was contacted.** Remotes are simulated with local bare repositories. The provider-specific
  _error translations_ are tested against the messages those servers are known to send, and `push -Mr/-CiSkip` is tested as the
  git command it builds (`-DryRun`); a local remote does not honour push options, so the merge-request creation itself is unproven here.
- `gx open` only prints and launches URLs; its browser launch is untested (its URL building is tested for all three providers).
- With `gx commit -Tracked`, the size guard measures files in the working tree. If a Git clean filter can expand a file, stage it first and run `gx commit` so the guard measures the resulting Git blob.
- `gx sweep` runs repos one after another; on hundreds of repos it takes a while (`status` makes about 15 git calls and `doctor`
  about 20 - measured, not yet optimised).
- `log` streams native Git output when borders are hidden or output is redirected. `diff` always streams native Git output. Use `-NoPager` to bypass Git's pager.
- CI currently exercises Linux. Windows and macOS behavior still needs runners before claiming full cross-platform verification.

## Repository layout

`gx.ps1` stays standalone. Use the editor's region folding to navigate Git execution, the commit guard and index operations, individual commands, terminal rendering, configuration, and the public entry point.

```
gx.ps1               the tool (dot-source it)
gx.psm1 / gx.psd1    optional module wrapper and manifest
gx.example.json      a complete config example (also embedded in gx.ps1 for `gx config -Create`)
context-source/      TUI design references and source components used during implementation
tests/gx.Tests.ps1   Pester 5 suite
tools/Invoke-CI.ps1  Pester and coverage entry point
LICENSE              MIT license
```
