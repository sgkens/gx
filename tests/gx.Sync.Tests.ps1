#Requires -Version 7.3
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

Describe 'gx.Sync' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
        Initialize-GxTestSandbox (Split-Path $PSScriptRoot -Parent)
        . $script:GxFile
        Initialize-GxTestProviderToken
    }

    AfterAll {
        Reset-GxTestSandbox
    }

    BeforeEach {
        Enter-GxTestEach
    }

    Describe 'push, pull and sync' {
        It 'says so when there is nothing to push' {
            New-Linked 'pu-none' | Out-Null
            $r = gx push -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (Row $r 'push').Value | Should -Match 'nothing to push'
        }
        It 'pushes commits and shows what went with Quiet=<Quiet>' -ForEach @(
            @{ Quiet = $true }; @{ Quiet = $false }
        ) {
            $name = 'pu-go-' + $Quiet
            New-Linked $name | Out-Null
            Add-Commit 'f.txt' '1' 'local'
            $r = gx push -PassThru -Quiet:$Quiet
            $r.Ok | Should -BeTrue
            (($r.Rows | Where-Object Level -eq 'detail').Value -join "`n") | Should -Match 'local'
            (git rev-parse HEAD) | Should -Be (git -C (Join-Path $script:Sandbox "remotes/$name.git") rev-parse main)
        }
        It 'sets the upstream for a new branch' {
            New-Linked 'pu-new' | Out-Null
            git checkout -q -b feat/z; Add-Commit 'f.txt' '1' 'z'
            (gx push -PassThru -Quiet).Ok | Should -BeTrue
            (git rev-parse --abbrev-ref '@{u}') | Should -Be 'origin/feat/z'
        }
        It '-DryRun prints the push (with merge-request options) and pushes nothing' {
            New-Linked 'pu-dry' | Out-Null
            Add-Commit 'f.txt' '1' 'local'
            $r = gx push -Mr -CiSkip -DryRun -PassThru -Quiet
            $r.Ok | Should -BeTrue
            AnyText $r 'merge_request.create' | Should -BeTrue
            AnyText $r 'ci.skip' | Should -BeTrue
            (git -C (Join-Path $script:Sandbox 'remotes/pu-dry.git') rev-list --count main) | Should -Be '1'
        }
        It '-Force is --force-with-lease, never a bare --force' {
            New-Linked 'pu-force' | Out-Null
            Add-Commit 'f.txt' '1' 'local'
            $r = gx push -Force -DryRun -PassThru -Quiet
            AnyText $r 'force-with-lease' | Should -BeTrue
            ($r.Rows.Value -join ' ') | Should -Not -Match '--force(?!-with-lease)'
        }
        It 'translates a rejected push' {
            New-Linked 'pu-rej' | Out-Null
            $b = Join-Path $script:Sandbox 'work/pu-rej-b'
            gx clone pu-rej -Dir $b -NoCd -Quiet
            Set-Location $b; Add-Commit 'b.txt' '1' 'from b'; git push -q 2>&1 | Out-Null
            Set-Location (Join-Path $script:Sandbox 'work/pu-rej'); Add-Commit 'a.txt' '1' 'from a'
            $r = gx push -PassThru -Quiet
            $r.Ok | Should -BeFalse
            AnyText $r 'rejected' | Should -BeTrue
        }
        It 'pull fast-forwards' {
            New-Linked 'pl-ff' | Out-Null
            $b = Join-Path $script:Sandbox 'work/pl-ff-b'
            gx clone pl-ff -Dir $b -NoCd -Quiet
            Set-Location $b; Add-Commit 'b.txt' '1' 'from b'; git push -q 2>&1 | Out-Null
            Set-Location (Join-Path $script:Sandbox 'work/pl-ff')
            (gx pull -PassThru -Quiet).Ok | Should -BeTrue
            (git log -1 --format=%s) | Should -Be 'from b'
        }
        It 'sync stops (exit 1) when the branches diverged, and -Rebase resolves it' {
            New-Linked 'sy-div' | Out-Null
            $a = Get-Location
            $b = Join-Path $script:Sandbox 'work/sy-div-b'
            gx clone sy-div -Dir $b -NoCd -Quiet
            Set-Location $b; Add-Commit 'b.txt' '1' 'from b'; git push -q 2>&1 | Out-Null
            Set-Location $a.Path; Add-Commit 'a.txt' '1' 'from a'
            $r = gx sync -PassThru -Quiet
            $r.Ok | Should -BeFalse
            $LASTEXITCODE | Should -Be 1
            AnyText $r 'diverged' | Should -BeTrue
            (gx sync -Rebase -PassThru -Quiet).Ok | Should -BeTrue
            (git log --format=%s -3) | Should -Contain 'from b'
        }
        It 'sync reports local branches whose upstream is gone' {
            New-Linked 'sy-gone' | Out-Null
            git checkout -q -b feat/old; Add-Commit 'f.txt' '1' 'old'; git push -q -u origin feat/old 2>&1 | Out-Null
            git checkout -q main
            git -C (Join-Path $script:Sandbox 'remotes/sy-gone.git') branch -q -D feat/old
            $r = gx sync -PassThru -Quiet
            AnyText $r 'gone' | Should -BeTrue
        }
    }
    Describe 'pull edge cases' {
        It 'pull -Merge succeeds when branches diverge' {
            New-Linked 'plm-div' | Out-Null
            $a = Get-Location
            $b = Join-Path $script:Sandbox 'work/plm-div-b'
            gx clone plm-div -Dir $b -NoCd -Quiet
            Set-Location $b; Add-Commit 'b.txt' '1' 'from b'; git push -q 2>&1 | Out-Null
            Set-Location $a.Path; Add-Commit 'a.txt' '1' 'from a'
            (gx pull -Merge -PassThru -Quiet).Ok | Should -BeTrue
            (git log -1 --format=%s) | Should -Match 'Merge'
        }

        It 'pull reports diverged when ff-only and no merge flag' {
            New-Linked 'plff-div' | Out-Null
            $a = Get-Location
            $b = Join-Path $script:Sandbox 'work/plff-div-b'
            gx clone plff-div -Dir $b -NoCd -Quiet
            Set-Location $b; Add-Commit 'b.txt' '1' 'from b'; git push -q 2>&1 | Out-Null
            Set-Location $a.Path; Add-Commit 'a.txt' '1' 'from a'
            $r = gx pull -PassThru -Quiet
            $r.Ok | Should -BeFalse
            AnyText $r 'diverged' | Should -BeTrue
        }

        It 'pull -Autostash stashes and restores local changes' {
            New-Linked 'pl-stash' | Out-Null
            $a = Get-Location
            $b = Join-Path $script:Sandbox 'work/pl-stash-b'
            gx clone pl-stash -Dir $b -NoCd -Quiet
            Set-Location $b; Add-Commit 'b.txt' '1' 'remote'; git push -q 2>&1 | Out-Null
            Set-Location $a.Path
            Add-Content readme.md 'local-unstaged'
            (gx pull -Autostash -Rebase -PassThru -Quiet).Ok | Should -BeTrue
        }
    }
    Describe 'push edge cases' {
        It 'overwrites local tag counterparts while preserving branches and remote-only tags' {
            New-Linked 'pu-tags-only-force' | Out-Null
            $target = Join-Path $script:Sandbox 'remotes/pu-tags-only-force.git'
            $remoteHead = git -C $target rev-parse main
            git tag -a release -m 'old annotation'
            git tag light
            git push -q origin --tags 2>&1 | Out-Null
            git -C $target tag remote-only main
            Add-Commit 'next.txt' 'next' 'unpublished branch commit'
            git tag -f -a release -m 'replacement annotation' 2>&1 | Out-Null
            git tag -f light 2>&1 | Out-Null
            git tag new-tag
            git config remote.origin.push 'refs/heads/main:refs/heads/main'
            $r = gx push -TagsOnly -Force -PassThru -Quiet
            $r.Ok | Should -BeTrue
            foreach ($tag in 'release', 'light', 'new-tag') {
                (git -C $target rev-parse "refs/tags/$tag") | Should -Be (git rev-parse "refs/tags/$tag")
            }
            (git -C $target rev-parse refs/tags/remote-only) | Should -Be $remoteHead
            (git -C $target rev-parse main) | Should -Be $remoteHead
            (git for-each-ref '--format=%(refname)' refs/tags/) | Should -Not -Contain 'refs/tags/remote-only'
        }

        It 'refuses replacement without Force and returns failure' {
            New-Linked 'pu-tags-only-reject' | Out-Null
            $target = Join-Path $script:Sandbox 'remotes/pu-tags-only-reject.git'
            git tag release
            git push -q origin --tags 2>&1 | Out-Null
            $oldTag = git rev-parse refs/tags/release
            Add-Commit 'next.txt' 'next' 'new commit'
            git tag -f release 2>&1 | Out-Null
            $r = gx push -TagsOnly -PassThru -Quiet
            $r.Ok | Should -BeFalse
            (git -C $target rev-parse refs/tags/release) | Should -Be $oldTag
        }

        It 'previews tag replacement without changing either repository' {
            New-Linked 'pu-tags-only-dry' | Out-Null
            $target = Join-Path $script:Sandbox 'remotes/pu-tags-only-dry.git'
            git tag release
            git push -q origin --tags 2>&1 | Out-Null
            $oldTag = git rev-parse refs/tags/release
            Add-Commit 'next.txt' 'next' 'new commit'
            git tag -f release 2>&1 | Out-Null
            $localTag = git rev-parse refs/tags/release
            $r = gx push -TagsOnly -Force -DryRun -CommandTrace -PassThru -Quiet
            $r.Ok | Should -BeTrue
            $pushes = @($r.Data.trace | Where-Object Command -Like 'git push *')
            $pushes.Count | Should -Be 1
            $pushes[0].Executed | Should -BeFalse
            $pushes[0].Command | Should -Match '--force origin refs/tags/\*:refs/tags/\*'
            (git -C $target rev-parse refs/tags/release) | Should -Be $oldTag
            (git rev-parse refs/tags/release) | Should -Be $localTag
        }

        It 'pushes to the selected remote from detached HEAD without an upstream' {
            New-Linked 'pu-tags-only-detached' | Out-Null
            $target = New-Remote 'pu-tags-only-target'
            git remote add mirror 'https://gitlab.com/sgkens/pu-tags-only-target.git'
            git config --remove-section branch.main
            git checkout -q --detach
            git tag release
            $r = gx push -TagsOnly -Remote mirror -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (git -C $target rev-parse refs/tags/release) | Should -Be (git rev-parse refs/tags/release)
            @(git -C $target for-each-ref '--format=%(refname)' refs/heads/).Count | Should -Be 0
            @(git -C (Join-Path $script:Sandbox 'remotes/pu-tags-only-detached.git') tag).Count | Should -Be 0
        }

        It 'does nothing when there are no local tags, including with Force' {
            New-Linked 'pu-tags-only-empty' | Out-Null
            $target = Join-Path $script:Sandbox 'remotes/pu-tags-only-empty.git'
            $remoteHead = git -C $target rev-parse main
            Add-Commit 'next.txt' 'next' 'new commit'
            $r = gx push -TagsOnly -Force -PassThru -Quiet -CommandTrace
            $r.Ok | Should -BeTrue
            @($r.Data.trace | Where-Object Command -Like 'git push *').Count | Should -Be 0
            (git -C $target rev-parse main) | Should -Be $remoteHead
        }

        It 'accepts TagsOnly through the direct script and produces JSON' {
            New-Linked 'pu-tags-only-script' | Out-Null
            git tag release
            $output = & $script:Pwsh -NoLogo -NoProfile -File $script:GxFile push -TagsOnly -Force -Json
            $LASTEXITCODE | Should -Be 0
            ($output -join "`n" | ConvertFrom-Json).Ok | Should -BeTrue
            (git -C (Join-Path $script:Sandbox 'remotes/pu-tags-only-script.git') rev-parse refs/tags/release) | Should -Be (git rev-parse refs/tags/release)
        }

        It 'rejects branch-only options with TagsOnly before pushing' {
            New-Linked 'pu-tags-only-options' | Out-Null
            git tag release
            foreach ($option in 'Mr', 'Open') {
                $options = @{ $option = $true }
                $r = gx push -TagsOnly @options -PassThru -Quiet -CommandTrace
                $r.Ok | Should -BeFalse
                @($r.Data.trace | Where-Object Command -Like 'git push *').Count | Should -Be 0
            }
            (gx sync -TagsOnly -Push -PassThru -Quiet).Ok | Should -BeFalse
            foreach ($argument in 'release', '-NotAnOption') {
                $r = gx push -TagsOnly -Force $argument -PassThru -Quiet -CommandTrace
                $r.Ok | Should -BeFalse
                @($r.Data.trace | Where-Object Command -Like 'git push *').Count | Should -Be 0
            }
        }

        It 'reports missing and unavailable tag destinations as failures' {
            New-Linked 'pu-tags-only-unavailable' | Out-Null
            git tag release
            (gx push -TagsOnly -Remote missing -PassThru -Quiet).Ok | Should -BeFalse
            Remove-Item (Join-Path $script:Sandbox 'remotes/pu-tags-only-unavailable.git') -Recurse -Force
            (gx push -TagsOnly -Force -PassThru -Quiet).Ok | Should -BeFalse
        }

        It 'pushes to an explicit remote even when the upstream is already current' {
            New-Linked 'pu-explicit' | Out-Null
            $target = New-Remote 'pu-explicit-target'
            git remote add mirror 'https://gitlab.com/sgkens/pu-explicit-target.git'
            $upstream = git rev-parse --abbrev-ref '@{u}'
            $r = gx push -Remote mirror -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (git -C $target rev-parse main) | Should -Be (git rev-parse HEAD)
            (git rev-parse --abbrev-ref '@{u}') | Should -Be $upstream
        }

        It 'contacts the remote when local tracking refs say it is current' {
            New-Linked 'pu-stale' | Out-Null
            $target = Join-Path $script:Sandbox 'remotes/pu-stale.git'
            git -C $target update-ref -d refs/heads/main
            $r = gx push -PassThru -Quiet -CommandTrace
            $r.Ok | Should -BeTrue
            (git -C $target rev-parse main) | Should -Be (git rev-parse HEAD)
            @($r.Data.trace | Where-Object { $_.Command -match '^git push(?: |$)' -and $_.Executed }).Count | Should -Be 1
        }

        It 'validates GitLab-only options even when there are no new commits' {
            [void](New-Remote 'pu-options-gh' -Url 'https://github.com/sgkens/pu-options-gh.git')
            New-TestRepo 'pu-options-gh' -Commit | Out-Null
            git remote add origin 'https://github.com/sgkens/pu-options-gh.git'
            git push -q -u origin main 2>&1 | Out-Null
            foreach ($option in 'Mr', 'CiSkip') {
                $options = @{ $option = $true }
                (gx push @options -PassThru -Quiet).Ok | Should -BeFalse
            }
        }

        It 'does not report success when an apparently current remote is unavailable' {
            New-Linked 'pu-unavailable' | Out-Null
            Remove-Item (Join-Path $script:Sandbox 'remotes/pu-unavailable.git') -Recurse -Force
            (gx push -PassThru -Quiet).Ok | Should -BeFalse
        }

        It 'push -Tags pushes annotated tags' {
            New-Linked 'pu-tags' | Out-Null
            git tag -a v9.0.0 -m 'release'
            (gx push -Tags -PassThru -Quiet).Ok | Should -BeTrue
            (git -C (Join-Path $script:Sandbox 'remotes/pu-tags.git') tag -l) | Should -Contain 'v9.0.0'
        }

        It 'push -Force warns about force-with-lease' {
            New-Linked 'pu-force-real' | Out-Null
            Add-Commit 'f.txt' '1' 'local'
            $r = gx push -Force -PassThru -Quiet
            $r.Ok | Should -BeTrue
            HasRow $r 'force' 'warn' | Should -BeTrue
        }

        It 'push -Mr fails when the remote is not GitLab' {
            [void](New-Remote 'pu-mr-gh' -Url 'https://github.com/sgkens/pu-mr-gh.git')
            New-TestRepo 'pu-mr-gh' -Commit | Out-Null
            git remote add origin 'https://github.com/sgkens/pu-mr-gh.git'
            git push -q -u origin main 2>&1 | Out-Null
            Add-Commit 'f.txt' '1' 'local'
            (gx push -Mr -PassThru -Quiet).Ok | Should -BeFalse
        }
    }
    Describe 'branch, switch, rebase and undo' {
        It 'lists branches in the result data' {
            New-Linked 'b-list' | Out-Null
            git branch -q feat/a
            $r = gx branch -PassThru -Quiet
            $r.Ok | Should -BeTrue
            ($r.Data.branches | ForEach-Object { $_.Name }) | Should -Contain 'feat/a'
        }
        It '-Clean deletes merged branches only, and -DryRun deletes nothing' {
            New-Linked 'b-clean' | Out-Null
            git branch -q merged
            git checkout -q -b wip; Add-Commit 'f.txt' '1' 'wip'; git checkout -q main
            $r = gx branch -Clean -DryRun -PassThru -Quiet
            (git branch --list merged) | Should -Not -BeNullOrEmpty
            AnyText $r 'would' | Should -BeTrue
            (gx branch -Clean -PassThru -Quiet).Ok | Should -BeTrue
            (git branch --list merged) | Should -BeNullOrEmpty
            (git branch --list wip) | Should -Not -BeNullOrEmpty
        }
        It 'never deletes the current or default branch' {
            New-Linked 'b-prot' | Out-Null
            git checkout -q -b other
            (gx branch -Delete other -PassThru -Quiet).Ok | Should -BeFalse
            (gx branch -Delete main -PassThru -Quiet).Ok | Should -BeFalse
            (git branch --list main) | Should -Not -BeNullOrEmpty
        }
        It 'refuses to delete an unmerged branch without -Force' {
            New-Linked 'b-unm' | Out-Null
            git checkout -q -b wip; Add-Commit 'f.txt' '1' 'wip'; git checkout -q main
            (gx branch -Delete wip -PassThru -Quiet).Ok | Should -BeFalse
            (gx branch -Delete wip -Force -PassThru -Quiet).Ok | Should -BeTrue
        }
        It 'switch creates a branch from -Base and switches to an existing one' {
            New-Linked 'sw1' | Out-Null
            (gx switch feat/x -Create -PassThru -Quiet).Ok | Should -BeTrue
            (git branch --show-current) | Should -Be 'feat/x'
            (gx switch main -PassThru -Quiet).Ok | Should -BeTrue
            (gx switch nope -PassThru -Quiet).Ok | Should -BeFalse
        }
        It 'switch tracks a branch that only exists on the remote' {
            New-Linked 'sw2' | Out-Null
            $b = Join-Path $script:Sandbox 'work/sw2-b'
            gx clone sw2 -Dir $b -NoCd -Quiet
            Set-Location $b; git checkout -q -b feat/remote; Add-Commit 'f.txt' '1' 'r'; git push -q -u origin feat/remote 2>&1 | Out-Null
            Set-Location (Join-Path $script:Sandbox 'work/sw2'); git fetch -q
            (gx switch feat/remote -PassThru -Quiet).Ok | Should -BeTrue
            (git rev-parse --abbrev-ref '@{u}') | Should -Be 'origin/feat/remote'
        }
        It 'rebases onto the default branch and exposes structured result data' {
            New-TestRepo 'rb-success' -Commit | Out-Null
            git switch -qc feature; Add-Commit 'feature.txt' 'feature' 'feature work'
            git switch -q main; Add-Commit 'main.txt' 'main' 'main work'
            git switch -q feature
            $r = gx rebase -PassThru -Quiet
            $r.Ok | Should -BeTrue
            $r.Data.rebase.Action | Should -Be 'start'
            $r.Data.rebase.Base | Should -Be 'main'
            $r.Data.rebase.State | Should -BeNullOrEmpty
            (git merge-base HEAD main) | Should -Be (git rev-parse main)
        }
        It 'reports conflicts and abort restores the original branch state' {
            New-TestRepo 'rb-abort' -Commit | Out-Null
            Set-Content shared.txt base; git add shared.txt; git commit -qm shared
            git switch -qc feature; Set-Content shared.txt feature; git commit -qam feature
            $original = git rev-parse HEAD
            git switch -q main; Set-Content shared.txt main; git commit -qam main
            git switch -q feature
            $r = gx rebase main -PassThru -Quiet
            $r.Ok | Should -BeFalse
            $r.Data.rebase.State | Should -Be 'rebase in progress'
            $r.Data.rebase.Conflicts | Should -Contain 'shared.txt'
            AnyText $r 'gx rebase -Continue' | Should -BeTrue
            (gx rebase -Abort -PassThru -Quiet).Ok | Should -BeTrue
            (git branch --show-current) | Should -Be 'feature'
            (git rev-parse HEAD) | Should -Be $original
        }
        It 'continues after conflict resolution with an explicitly configured script editor' {
            New-TestRepo 'rb-continue' -Commit | Out-Null
            Set-Content shared.txt base; git add shared.txt; git commit -qm shared
            git switch -qc feature; Set-Content shared.txt feature; git commit -qam feature
            git switch -q main; Set-Content shared.txt main; git commit -qam main
            git switch -q feature
            (gx rebase main -PassThru -Quiet).Ok | Should -BeFalse
            Set-Content shared.txt resolved; git add shared.txt
            $savedEditor = $env:GIT_EDITOR
            try {
                $env:GIT_EDITOR = 'true'
                (gx rebase -Continue -PassThru -Quiet).Ok | Should -BeTrue
            } finally { $env:GIT_EDITOR = $savedEditor }
            (git branch --show-current) | Should -Be 'feature'
            (git merge-base HEAD main) | Should -Be (git rev-parse main)
        }
        It 'skips a conflicting commit and completes the rebase' {
            New-TestRepo 'rb-skip' -Commit | Out-Null
            Set-Content shared.txt base; git add shared.txt; git commit -qm shared
            git switch -qc feature; Set-Content shared.txt feature; git commit -qam feature
            git switch -q main; Set-Content shared.txt main; git commit -qam main
            git switch -q feature
            (gx rebase main -PassThru -Quiet).Ok | Should -BeFalse
            (gx rebase -Skip -PassThru -Quiet).Ok | Should -BeTrue
            (Get-Content shared.txt -Raw).Trim() | Should -Be 'main'
            (git rev-parse HEAD) | Should -Be (git rev-parse main)
        }
        It 'autostashes tracked changes and restores them after rebasing' {
            New-TestRepo 'rb-autostash' -Commit | Out-Null
            git switch -qc feature; Add-Commit 'feature.txt' 'feature' 'feature work'
            git switch -q main; Add-Commit 'main.txt' 'main' 'main work'
            git switch -q feature; Add-Content readme.md 'local edit'
            AnyText (gx rebase main -PassThru -Quiet) 'use -Autostash' | Should -BeTrue
            $r = gx rebase main -Autostash -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (Get-Content readme.md -Raw) | Should -Match 'local edit'
            (git status --porcelain) | Should -Match 'readme.md'
        }
        It 'rejects detached HEAD, invalid bases and incompatible lifecycle actions' {
            New-TestRepo 'rb-preflight' -Commit | Out-Null
            (gx rebase missing -PassThru -Quiet).Ok | Should -BeFalse
            git checkout -q --detach HEAD
            AnyText (gx rebase main -PassThru -Quiet) 'detached HEAD' | Should -BeTrue
            git switch -q main
            AnyText (gx rebase -Continue -Abort -PassThru -Quiet) 'mutually exclusive' | Should -BeTrue
        }
        It 'keeps dry-run non-mutating and includes optional git flags' {
            New-TestRepo 'rb-dry' -Commit | Out-Null
            git switch -qc feature; Add-Commit 'feature.txt' 'feature' 'feature work'
            git switch -q main; Add-Commit 'main.txt' 'main' 'main work'
            git switch -q feature
            $before = git rev-parse HEAD
            $r = gx rebase main -Autostash -Interactive -UpdateRefs -DryRun -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (git rev-parse HEAD) | Should -Be $before
            AnyText $r '--autostash' | Should -BeTrue
            AnyText $r '--interactive' | Should -BeTrue
            AnyText $r '--update-refs' | Should -BeTrue
        }
        It 'refuses interactive rebase and an implicit continue editor outside a terminal' {
            New-TestRepo 'rb-noninteractive' -Commit | Out-Null
            AnyText (gx rebase main -Interactive -PassThru -Quiet) 'interactive terminal' | Should -BeTrue
            Set-Content shared.txt base; git add shared.txt; git commit -qm shared
            git switch -qc feature; Set-Content shared.txt feature; git commit -qam feature
            git switch -q main; Set-Content shared.txt main; git commit -qam main
            git switch -q feature
            (gx rebase main -PassThru -Quiet).Ok | Should -BeFalse
            $savedEditor = $env:GIT_EDITOR
            try {
                $env:GIT_EDITOR = $null
                AnyText (gx rebase -Continue -PassThru -Quiet) 'may open an editor' | Should -BeTrue
            } finally { $env:GIT_EDITOR = $savedEditor }
            (gx rebase -Abort -PassThru -Quiet).Ok | Should -BeTrue
        }
        It 'stages only the selected literal paths and reports the index' {
            New-TestRepo 'st-selected' -Commit | Out-Null
            Set-Content one.txt one; Set-Content two.txt two
            $r = gx stage one.txt -PassThru -Quiet
            $r.Ok | Should -BeTrue
            $r.Data.staging.StagedCount | Should -Be 1
            (git diff --cached --name-only) | Should -Contain 'one.txt'
            ((git status --porcelain) -join "`n") | Should -Match '\?\? two.txt'
        }
        It 'restores gx add with positional paths, -Add, and literal wildcard characters' {
            New-TestRepo 'add-restored' -Commit | Out-Null
            Set-Content -LiteralPath '[a].txt' 'literal'
            Set-Content -LiteralPath 'a.txt' 'wildcard match'
            Set-Content -LiteralPath 'two words.txt' 'spaces'
            $result = gx add '[a].txt' -Add 'two words.txt' -Quiet -PassThru
            $result.Ok | Should -BeTrue
            $result.Mode | Should -Be 'Add'
            $result.Data.add.Paths | Should -Be @('[a].txt', 'two words.txt')
            @(git diff --cached --name-only) | Should -Be @('[a].txt', 'two words.txt')
        }
        It 'restores -Tracked and -AddAll and previews without changing the index' {
            New-TestRepo 'add-legacy-flags' -Commit | Out-Null
            Add-Content readme.md 'tracked update'
            Set-Content selected.txt 'new'
            (gx add -Tracked -Quiet -PassThru).Ok | Should -BeTrue
            @(git diff --cached --name-only) | Should -Be @('readme.md')
            (gx add selected.txt -All -Quiet -PassThru).Ok | Should -BeFalse
            (gx add -AddAll -DryRun -Quiet -PassThru).Ok | Should -BeTrue
            @(git diff --cached --name-only) | Should -Be @('readme.md')
            (gx add -AddAll -Quiet -PassThru).Ok | Should -BeTrue
            @(git diff --cached --name-only) | Should -Be @('readme.md', 'selected.txt')
        }
        It 'supports all, tracked-only and intent-to-add staging' {
            New-TestRepo 'st-modes' -Commit | Out-Null
            Add-Content readme.md tracked; Set-Content new.txt new
            (gx stage -Tracked -PassThru -Quiet).Ok | Should -BeTrue
            (git diff --cached --name-only) | Should -Contain 'readme.md'
            (git diff --cached --name-only) | Should -Not -Contain 'new.txt'
            (gx stage new.txt -Intent -PassThru -Quiet).Ok | Should -BeTrue
            (git diff --name-only) | Should -Contain 'new.txt'
            gx unstage -Quiet
            (gx stage -All -PassThru -Quiet).Ok | Should -BeTrue
            (git diff --cached --name-only) | Should -Contain 'new.txt'
        }
        It 'treats a filename beginning with a dash as a path, not an option' {
            New-TestRepo 'st-dash' -Commit | Out-Null
            Set-Content -LiteralPath './-odd.txt' -Value 'odd'
            (gx stage '-odd.txt' -PassThru -Quiet).Ok | Should -BeTrue
            (git diff --cached --name-only) | Should -Contain '-odd.txt'
            (gx unstage '-odd.txt' -PassThru -Quiet).Ok | Should -BeTrue
            (git diff --cached --name-only) | Should -Not -Contain '-odd.txt'
        }
        It 'does not expand bracket pathspecs when staging or unstaging a literal file' {
            New-TestRepo 'st-brackets' -Commit | Out-Null
            Set-Content -LiteralPath 'item[1].txt' -Value 'literal'
            Set-Content 'item1.txt' 'different'
            (gx stage 'item[1].txt' -PassThru -Quiet).Ok | Should -BeTrue
            @(git diff --cached --name-only) | Should -HaveCount 1
            @(git diff --cached --name-only) | Should -Contain 'item[1].txt'
            git add -- item1.txt
            (gx unstage 'item[1].txt' -PassThru -Quiet).Ok | Should -BeTrue
            @(git diff --cached --name-only) | Should -HaveCount 1
            @(git diff --cached --name-only) | Should -Contain 'item1.txt'
        }
        It 'unstages selected paths or the whole index without changing files' {
            New-TestRepo 'unstage-head' -Commit | Out-Null
            Set-Content one.txt one; Set-Content two.txt two; git add -- one.txt two.txt
            (gx unstage one.txt -PassThru -Quiet).Ok | Should -BeTrue
            (git diff --cached --name-only) | Should -Not -Contain 'one.txt'
            (Get-Content one.txt -Raw).Trim() | Should -Be 'one'
            (gx unstage -PassThru -Quiet).Ok | Should -BeTrue
            (git diff --cached --name-only) | Should -BeNullOrEmpty
            (Get-Content two.txt -Raw).Trim() | Should -Be 'two'
        }
        It 'unstages safely before the first commit and preserves worktree content' {
            New-TestRepo 'unstage-unborn' | Out-Null
            Set-Content first.txt first; git add -- first.txt
            (gx unstage -PassThru -Quiet).Ok | Should -BeTrue
            (git diff --cached --name-only) | Should -BeNullOrEmpty
            (Get-Content first.txt -Raw).Trim() | Should -Be 'first'
            (git status --porcelain) | Should -Match '\?\? first.txt'
        }
        It 'validates staging selectors and interactive terminal requirements' {
            New-TestRepo 'st-guard' -Commit | Out-Null
            Set-Content one.txt one
            AnyText (gx stage -PassThru -Quiet) 'provide paths' | Should -BeTrue
            AnyText (gx stage -All -Tracked -PassThru -Quiet) 'mutually exclusive' | Should -BeTrue
            AnyText (gx stage one.txt -Patch -PassThru -Quiet) 'interactive terminal' | Should -BeTrue
            git add one.txt
            AnyText (gx unstage one.txt -Patch -PassThru -Quiet) 'interactive terminal' | Should -BeTrue
        }
        It 'previews patch staging and unstaging without changing the index' {
            New-TestRepo 'st-dry' -Commit | Out-Null
            Add-Content readme.md changed
            $stage = gx stage readme.md -Patch -DryRun -PassThru -Quiet
            $stage.Ok | Should -BeTrue
            AnyText $stage 'add --patch -- readme.md' | Should -BeTrue
            (git diff --cached --name-only) | Should -BeNullOrEmpty
            git add readme.md
            $unstage = gx unstage readme.md -Patch -DryRun -PassThru -Quiet
            $unstage.Ok | Should -BeTrue
            AnyText $unstage 'restore --staged --patch -- readme.md' | Should -BeTrue
            (git diff --cached --name-only) | Should -Contain 'readme.md'
        }
        It 'refuses patch unstaging before the first commit' {
            New-TestRepo 'unstage-unborn-patch' | Out-Null
            Set-Content first.txt first; git add first.txt
            AnyText (gx unstage first.txt -Patch -PassThru -Quiet) 'before the first commit' | Should -BeTrue
        }
        It 'undo soft-resets commits and keeps the changes staged' {
            New-Linked 'u1' | Out-Null
            Add-Commit 'a.txt' '1' 'one'; Add-Commit 'b.txt' '1' 'two'
            (gx undo -Count 2 -PassThru -Quiet).Ok | Should -BeTrue
            (git log -1 --format=%s) | Should -Be 'chore: seed'
            (git diff --cached --name-only) | Should -Contain 'a.txt'
        }
        It 'undo refuses a commit that is already on the upstream, unless -Force' {
            New-Linked 'u2' | Out-Null
            (gx undo -PassThru -Quiet).Ok | Should -BeFalse
            (gx undo -Force -PassThru -Quiet).Ok | Should -BeTrue
        }
        It 'preserves the current branch when undo reaches a shallow boundary' {
            $source = New-TestRepo 'u-shallow-source' -Commit
            Add-Commit file.txt data 'second'
            $clone = Join-Path $script:Sandbox 'u-shallow-clone'
            git clone -q --depth 1 ([uri]::new($source).AbsoluteUri) $clone
            Set-Location $clone
            git rev-parse --is-shallow-repository | Should -Be 'true'
            $head = git rev-parse HEAD
            $r = gx undo -Force -PassThru -Quiet
            $r.Ok | Should -BeFalse
            AnyText $r 'deepen the repository' | Should -BeTrue
            (git rev-parse HEAD) | Should -Be $head
        }
        It 'counts first-parent commits when undoing a merge' {
            New-TestRepo 'u-merge-history' -Commit | Out-Null
            git switch -qc side
            Add-Commit side.txt first 'side one'
            Add-Commit side.txt second 'side two'
            git switch -q main
            Add-Commit main.txt first 'main one'
            $prior = git rev-parse HEAD
            git merge --no-ff -qm merge side
            $r = gx undo -PassThru -Quiet
            $r.Ok | Should -BeTrue
            ($r.Rows | Where-Object Level -eq detail).Value | Should -Match 'merge'
            (git rev-parse HEAD) | Should -Be $prior
        }
        It 'tracks the requested remote when several remotes have the same branch' {
            New-TestRepo 'sw-explicit-remote' -Commit | Out-Null
            git remote add origin https://example.invalid/origin.git
            git remote add mirror https://example.invalid/mirror.git
            git update-ref refs/remotes/origin/topic HEAD
            git update-ref refs/remotes/mirror/topic HEAD
            git config checkout.defaultRemote origin
            $r = gx switch topic -Remote mirror -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (git rev-parse --abbrev-ref '@{u}') | Should -Be 'mirror/topic'
        }
        It 'undo works on the very first commit' {
            New-TestRepo 'u3' -Commit | Out-Null
            (gx undo -PassThru -Quiet).Ok | Should -BeTrue
            git rev-parse --verify -q HEAD 2>$null | Should -BeNullOrEmpty
            (git diff --cached --name-only) | Should -Contain 'readme.md'
        }
    }
    Describe 'branch and switch edge cases' {
        It 'builds picker choices from local and remote-only branches' {
            New-Linked 'sw-choices' | Out-Null
            git branch feat/local
            git branch feat/remote
            git push -q origin feat/remote 2>&1 | Out-Null
            git branch -D feat/remote 2>&1 | Out-Null
            $choices = @(_GxSwitchChoices 'origin')
            ($choices | Where-Object Target -eq 'main').Current | Should -BeTrue
            ($choices | Where-Object Target -eq 'feat/local').Scope | Should -Be 'local'
            ($choices | Where-Object Target -eq 'feat/remote').Scope | Should -Be 'remote'
        }

        It 'navigates and filters the dependency-free picker' {
            $choices = @(
                [pscustomobject]@{ Target = 'main'; Scope = 'local'; Current = $true; Subject = 'main branch' },
                [pscustomobject]@{ Target = 'feat/cache'; Scope = 'local'; Current = $false; Subject = 'cache work' }
            )
            $script:PickerKeys = [System.Collections.Generic.Queue[object]]::new()
            $script:PickerKeys.Enqueue([pscustomobject]@{ Key = 'F'; KeyChar = [char]'f' })
            $script:PickerKeys.Enqueue([pscustomobject]@{ Key = 'Enter'; KeyChar = [char]0 })
            Mock _GxReadPickerKey { $script:PickerKeys.Dequeue() }
            Mock _GxCanPrompt { $true }
            Mock _GxMenuEnter {}
            Mock _GxMenuLeave {}
            Mock _GxMenuSize { @{ Width = 80; Height = 24 } }
            Mock _GxMenuKeyAvailable { $true }
            Mock _GxMenuWrite {}
            _GxSelectBranch $choices | Should -Be 'feat/cache'
            Should -Invoke _GxMenuWrite -Times 2 -Exactly
            Should -Invoke _GxMenuLeave -Times 1 -Exactly
        }

        It 'uses the picker when no branch is supplied in an interactive terminal' {
            New-Linked 'sw-picker' | Out-Null
            git branch feat/picked
            Mock _GxCanPrompt { $true }
            Mock _GxSwitchChoices { @([pscustomobject]@{ Target = 'feat/picked'; Scope = 'local'; Current = $false; Subject = '' }) }
            Mock _GxSelectBranch { 'feat/picked' }
            gx switch | Out-Null
            $LASTEXITCODE | Should -Be 0
            (git branch --show-current) | Should -Be 'feat/picked'
            Should -Invoke _GxSelectBranch -Exactly 1
        }

        It 'treats picker cancellation as a successful no-op' {
            New-Linked 'sw-cancel' | Out-Null
            Mock _GxCanPrompt { $true }
            Mock _GxSwitchChoices { @([pscustomobject]@{ Target = 'main'; Scope = 'local'; Current = $true; Subject = '' }) }
            Mock _GxSelectBranch { $null }
            $output = (& { gx switch } 6>&1 | Out-String)
            $LASTEXITCODE | Should -Be 0
            $output | Should -Match 'cancelled'
            (git branch --show-current) | Should -Be 'main'
        }

        It 'preserves dry-run behavior after an interactive selection' {
            New-Linked 'sw-dry-picker' | Out-Null
            git branch feat/dry-picked
            Mock _GxCanPrompt { $true }
            Mock _GxSwitchChoices { @([pscustomobject]@{ Target = 'feat/dry-picked'; Scope = 'local'; Current = $false; Subject = '' }) }
            Mock _GxSelectBranch { 'feat/dry-picked' }
            $output = (& { gx switch -DryRun } 6>&1 | Out-String)
            $LASTEXITCODE | Should -Be 0
            $output | Should -Match 'switch -- feat/dry-picked'
            (git branch --show-current) | Should -Be 'main'
        }

        It 'never prompts without a branch in scripted output modes' {
            New-Linked 'sw-scripted' | Out-Null
            Mock _GxSelectBranch { throw 'must not prompt' }
            (gx switch -Quiet -PassThru).Ok | Should -BeFalse
            (gx switch -Json | ConvertFrom-Json).Ok | Should -BeFalse
            Should -Invoke _GxSelectBranch -Exactly 0
        }

        It 'branch -All includes remote-tracking refs' {
            New-Linked 'ba-all' | Out-Null
            $r = gx branch -All -PassThru -Quiet
            $r.Ok | Should -BeTrue
            ($r.Data.branches | ForEach-Object { $_.Name }) | Should -Contain 'origin/main'
        }

        It 'branch -Clean with -Force removes unmerged gone branches' {
            New-Linked 'bclf' | Out-Null
            git checkout -q -b feat/gone; Add-Commit 'g.txt' '1' 'gone'; git push -q -u origin feat/gone 2>&1 | Out-Null
            git checkout -q main
            # Delete the branch on the remote without merging
            git -C (Join-Path $script:Sandbox 'remotes/bclf.git') branch -q -D feat/gone
            git fetch -q --prune
            $r = gx branch -Clean -Force -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (git branch --list feat/gone) | Should -BeNullOrEmpty
        }

        It 'switch when already on the target branch says so' {
            New-Linked 'sw-same' | Out-Null
            $r = gx switch main -PassThru -Quiet
            $r.Ok | Should -BeTrue
            AnyText $r 'already on' | Should -BeTrue
        }

        It 'switch fails with a clear message for an invalid name' {
            New-Linked 'sw-inv' | Out-Null
            (gx switch 'bad name!' -PassThru -Quiet).Ok | Should -BeFalse
        }

        It 'switch -Create -Base creates branch from the specified base' {
            New-Linked 'sw-base' | Out-Null
            git tag v1
            (gx switch feat/based -Create -Base v1 -PassThru -Quiet).Ok | Should -BeTrue
            (git branch --show-current) | Should -Be 'feat/based'
        }
        It 'keeps git safety behavior when local changes would be overwritten' {
            New-Linked 'sw-dirty' | Out-Null
            git switch -q -c other
            Set-Content readme.md 'other branch'; git commit -qam 'other change'
            git switch -q main
            Set-Content readme.md 'local uncommitted change'
            $result = gx switch other -PassThru -Quiet
            $result.Ok | Should -BeFalse
            AnyText $result 'local changes would be overwritten' | Should -BeTrue
            (git branch --show-current) | Should -Be 'main'
        }
        It 'keeps branch rows within a narrow terminal width' {
            New-Linked 'ba-narrow' | Out-Null
            git switch -q -c 'feature/a-very-long-branch-name-for-layout-testing'
            Add-Commit 'long.txt' '1' 'feat: a deliberately long subject for terminal width testing'
            Mock _GxTerminalWidth { 60 }
            $output = @(& { gx branch } 6>&1 | ForEach-Object { $_.MessageData.ToString() })
            $branchLine = $output | Where-Object { $_ -match '^\s{2}\* feature/' } | Select-Object -First 1
            $branchLine | Should -Not -BeNullOrEmpty
            (Get-ClapVisibleLength $branchLine) | Should -BeLessOrEqual 60
            $branchLine | Should -Match '~'
        }
    }
}
