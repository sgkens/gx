#Requires -Version 7.3
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

Describe 'gx.Commit' {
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

    Describe 'standalone add' {
        It 'stages a string array without making a commit or including other files' {
            New-TestRepo 'add-array' -Commit | Out-Null
            Set-Content one.txt 'one'
            Set-Content 'two words.txt' 'two'
            Set-Content other.txt 'other'
            $head = git rev-parse HEAD
            $r = gx add -Add @('one.txt', 'two words.txt') -PassThru -Quiet
            $r.Ok | Should -BeTrue
            $r.Mode | Should -Be 'Add'
            @(git diff --cached --name-only) | Should -Be @('one.txt', 'two words.txt')
            (git rev-parse HEAD) | Should -Be $head
        }
        It 'accepts positional paths and preserves previously staged changes' {
            New-TestRepo 'add-positional' -Commit | Out-Null
            Set-Content existing.txt 'existing'; git add existing.txt
            Set-Content selected.txt 'selected'
            Set-Content untouched.txt 'untouched'
            (gx add selected.txt -PassThru -Quiet).Ok | Should -BeTrue
            @(git diff --cached --name-only) | Should -Be @('existing.txt', 'selected.txt')
        }
        It 'stages additions, modifications and deletions with <Flag> even from a subdirectory' -ForEach @(
            @{ Flag = 'All' }; @{ Flag = 'AddAll' }
        ) {
            New-TestRepo ('add-all-' + $Flag) -Commit | Out-Null
            Set-Content removed.txt 'remove'; git add removed.txt; git commit -qm 'chore: add removable file'
            Remove-Item removed.txt
            Add-Content readme.md 'modified'
            New-Item -ItemType Directory sub | Out-Null
            Set-Content new.txt 'new'
            Set-Location sub
            $flags = @{ $Flag = $true }
            (gx add @flags -PassThru -Quiet).Ok | Should -BeTrue
            @(git diff --cached --name-status) -join "`n" | Should -Match 'A\s+new.txt'
            @(git diff --cached --name-status) -join "`n" | Should -Match 'D\s+removed.txt'
            @(git diff --cached --name-status) -join "`n" | Should -Match 'M\s+readme.md'
        }
        It 'stages tracked changes and deletions while leaving new files alone' {
            New-TestRepo 'add-tracked' -Commit | Out-Null
            Set-Content removed.txt 'remove'; git add removed.txt; git commit -qm 'chore: tracked seed'
            Remove-Item removed.txt
            Add-Content readme.md 'modified'
            Set-Content new.txt 'new'
            (gx add -Tracked -PassThru -Quiet).Ok | Should -BeTrue
            @(git diff --cached --name-only) | Should -Be @('readme.md', 'removed.txt')
        }
        It 'supports an unborn branch and then commits the staged files separately' {
            New-TestRepo 'add-first' | Out-Null
            Set-Content first.txt 'first'
            (gx add first.txt -PassThru -Quiet).Ok | Should -BeTrue
            (git rev-list --all --count) | Should -Be '0'
            (gx commit -Message 'feat: first' -PassThru -Quiet).Ok | Should -BeTrue
            (git log -1 --format=%s) | Should -Be 'feat: first'
        }
        It 'treats path arguments as data including option-looking filenames' {
            New-TestRepo 'add-literal' -Commit | Out-Null
            Set-Content -LiteralPath '-option.txt' 'option'
            Set-Content -LiteralPath 'semi;colon.txt' 'punctuation'
            (gx add -Add @('-option.txt', 'semi;colon.txt') -PassThru -Quiet).Ok | Should -BeTrue
            @(git diff --cached --name-only) | Should -Be @('-option.txt', 'semi;colon.txt')
        }
        It 'prints a dry-run trace without changing the index' {
            New-TestRepo 'add-dry' -Commit | Out-Null
            Set-Content selected.txt 'selected'
            $r = gx add selected.txt -DryRun -CommandTrace -Quiet -PassThru
            $r.Ok | Should -BeTrue
            (git diff --cached --name-only) | Should -BeNullOrEmpty
            @($r.Data.trace | Where-Object { $_.Kind -eq 'dry' -and $_.Command -like 'git add *' }).Count | Should -Be 1
        }
        It 'reports missing paths and rejects ambiguous selections before staging' {
            New-TestRepo 'add-invalid' -Commit | Out-Null
            Set-Content selected.txt 'selected'
            (gx add absent.txt -Quiet -PassThru).Ok | Should -BeFalse
            (gx add -Quiet -PassThru).Ok | Should -BeFalse
            (gx add selected.txt -All -Quiet -PassThru).Ok | Should -BeFalse
            (gx add -All -Tracked -Quiet -PassThru).Ok | Should -BeFalse
            (git diff --cached --name-only) | Should -BeNullOrEmpty
        }
        It 'returns clean JSON and refuses operation outside a repository' {
            New-TestRepo 'add-json' -Commit | Out-Null
            Set-Content selected.txt 'selected'
            $r = gx add selected.txt -Json | ConvertFrom-Json
            $r.Ok | Should -BeTrue
            $r.Data.add.Paths | Should -Contain 'selected.txt'
            Set-Location $script:Sandbox
            $savedCeiling = $env:GIT_CEILING_DIRECTORIES
            $env:GIT_CEILING_DIRECTORIES = $script:Sandbox
            try { (gx add -All -PassThru -Quiet).Ok | Should -BeFalse }
            finally { $env:GIT_CEILING_DIRECTORIES = $savedCeiling }
        }
        It 'offers file completion for standalone add' {
            New-TestRepo 'add-completion' | Out-Null
            Set-Content selected.txt 'selected'
            (TabExpansion2 -inputScript 'gx add sele' -cursorColumn 11).CompletionMatches.CompletionText | Should -Contain 'selected.txt'
        }
    }
    Describe 'commit' {
        It 'takes bare words as the message, and reports the commit' {
            New-TestRepo 'c-basic' | Out-Null
            Set-Content a.txt 1
            $r = gx commit fix the parser bug -AddAll -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (git log -1 --format=%s) | Should -Be 'fix the parser bug'
            HasRow $r 'guard' 'ok' | Should -BeTrue
        }
        It 'builds a conventional prefix from -Type/-Scope and a body' {
            New-TestRepo 'c-conv' | Out-Null
            Set-Content a.txt 1
            (gx commit add cache -Type feat -Scope api -Body 'TTL is 5m' -AddAll -PassThru -Quiet).Ok | Should -BeTrue
            (git log -1 --format=%s) | Should -Be 'feat(api): add cache'
            ((git log -1 --format=%b) -join '').Trim() | Should -Be 'TTL is 5m'
        }
        It 'marks a breaking change with type!' {
            New-TestRepo 'c-bang' | Out-Null
            Set-Content a.txt 1
            gx commit drop v1 -Type 'feat!' -AddAll -Quiet
            (git log -1 --format=%s) | Should -Be 'feat!: drop v1'
        }
        It 'rejects <Case>' -ForEach @(
            @{ Case = 'an unknown type'; Opt = @{ Type = 'nonsense' }; Label = 'type' }
            @{ Case = 'a scope without a type'; Opt = @{ Scope = 'api' }; Label = 'scope' }
            @{ Case = 'a body without a message'; Opt = @{ Body = 'x'; Amend = $true }; Label = 'body' }
            @{ Case = 'an invalid scope'; Opt = @{ Type = 'feat'; Scope = 'a b' }; Label = 'scope' }
        ) {
            New-TestRepo ('c-rej-' + ($Case -replace ' ', '-')) | Out-Null
            Set-Content a.txt 1; git add -A
            $a = $Opt
            $msg = if ($Label -eq 'body') { '' } else { 'msg' }
            $r = if ($msg) { gx commit $msg @a -PassThru -Quiet } else { gx commit @a -PassThru -Quiet }
            $r.Ok | Should -BeFalse
            HasRow $r $Label 'fail' | Should -BeTrue
        }
        It 'requires a message' {
            New-TestRepo 'c-nomsg' | Out-Null
            (gx commit -PassThru -Quiet).Ok | Should -BeFalse
        }
        It 'exits 1 when there is nothing to commit' {
            New-TestRepo 'c-none' -Commit | Out-Null
            $r = gx commit nothing -PassThru -Quiet
            $r.Ok | Should -BeFalse
            $LASTEXITCODE | Should -Be 1
        }
        It 'survives quotes, dollars and unicode in the message' {
            New-TestRepo 'c-quote' | Out-Null
            Set-Content a.txt 1
            gx commit -Message 'fix: "quoted" $x # y caf' + [char]0xE9 -AddAll -Quiet
            (git log -1 --format=%s) | Should -Match 'fix: "quoted" \$x # y'
        }
        It '-Tracked commits tracked changes only and leaves new files alone' {
            New-TestRepo 'c-trk' -Commit | Out-Null
            Add-Content readme.md 'more'; Set-Content new.txt 'x'
            (gx commit tracked only -Tracked -PassThru -Quiet).Ok | Should -BeTrue
            (git show --name-only --format= HEAD) | Should -Be 'readme.md'
            (git status --porcelain) | Should -Match '\?\? new.txt'
        }
        It '-Add stages and commits only the selected paths' {
            New-TestRepo 'c-add' -Commit | Out-Null
            Add-Content readme.md 'leave this unstaged'
            Set-Content 'one.txt' 'one'
            Set-Content 'two words.txt' 'two'
            Set-Content 'leave.txt' 'leave'

            $r = gx commit selected files -Add @('one.txt', 'two words.txt') -PassThru -Quiet

            $r.Ok | Should -BeTrue
            @(git show --name-only --format= HEAD) | Should -Be @('one.txt', 'two words.txt')
            $status = (git status --porcelain) -join "`n"
            $status | Should -Match ' M readme.md'
            $status | Should -Match '\?\? leave.txt'
        }
        It '-Add reports a missing path and does not commit' {
            New-TestRepo 'c-add-missing' -Commit | Out-Null
            $before = git rev-parse HEAD

            $r = gx commit missing -Add absent.txt -PassThru -Quiet

            $r.Ok | Should -BeFalse
            HasRow $r 'add' 'fail' | Should -BeTrue
            git rev-parse HEAD | Should -Be $before
        }
        It '-DryRun commits nothing' {
            New-TestRepo 'c-dry' | Out-Null
            Set-Content a.txt 1
            $r = gx commit x -AddAll -DryRun -PassThru -Quiet
            $r.Ok | Should -BeTrue
            git rev-parse --verify -q HEAD 2>$null | Should -BeNullOrEmpty
        }
        It '-Add honours -DryRun without staging or committing' {
            New-TestRepo 'c-add-dry' | Out-Null
            Set-Content a.txt 1

            $r = gx commit x -Add a.txt -DryRun -PassThru -Quiet

            $r.Ok | Should -BeTrue
            git diff --cached --name-only | Should -BeNullOrEmpty
            git rev-parse --verify -q HEAD 2>$null | Should -BeNullOrEmpty
        }

        Context 'secrets and size guard' {
            It 'blocks <File> (<Why>)' -ForEach @(
                @{ File = '.env';                 Content = 'A=1';                                         Why = '.env file' }
                @{ File = 'app/.env.production';  Content = 'A=1';                                         Why = '.env file' }
                @{ File = 'server.pem';           Content = 'x';                                           Why = 'key / certificate' }
                @{ File = 'id_rsa';               Content = 'x';                                           Why = 'SSH private key' }
                @{ File = '.npmrc';               Content = 'x';                                           Why = 'credentials file' }
                @{ File = 'secrets.json';         Content = '{}';                                          Why = 'credentials / secrets' }
                @{ File = 'cfg.txt';              Content = 'x glpat-abcdefghijklmnopqrstuvwx';            Why = 'GitLab token' }
                @{ File = 'gh.txt';               Content = 'ghp_abcdefghijklmnopqrstuvwxyz0123456789';    Why = 'GitHub token' }
                @{ File = 'aws.txt';              Content = 'AKIAABCDEFGHIJKLMNOP';                        Why = 'AWS access key' }
                @{ File = 'k.txt';                Content = '-----BEGIN RSA PRIVATE KEY-----';             Why = 'private key block' }
            ) {
                New-TestRepo ('g-' + ([guid]::NewGuid().ToString('N').Substring(0, 6))) | Out-Null
                $dir = Split-Path $File -Parent; if ($dir) { New-Item -ItemType Directory $dir -Force | Out-Null }
                Set-Content $File $Content
                $r = gx commit try it -AddAll -PassThru -Quiet
                $r.Ok | Should -BeFalse
                HasRow $r 'guard' 'fail' | Should -BeTrue
                ($r.Data.guard -join ' | ') | Should -Match ([regex]::Escape($Why))
                ($r.Data.guard -join ' ') | Should -Not -Match 'abcdefghijklmnopqrstuvwx'
                git rev-parse --verify -q HEAD 2>$null | Should -BeNullOrEmpty
            }
            It 'allows .env.example and ordinary files' {
                New-TestRepo 'g-ok' | Out-Null
                Set-Content .env.example 'KEY='; Set-Content fine.txt 'hello'
                (gx commit fine -AddAll -PassThru -Quiet).Ok | Should -BeTrue
            }
            It 'detects the literal value of your own token variables' {
                $env:GITEA_API_KEY = 'plain-secret-value-12345'
                try {
                    New-TestRepo 'g-own' | Out-Null
                    Set-Content note.txt "token is plain-secret-value-12345"
                    $r = gx commit x -AddAll -PassThru -Quiet
                    $r.Ok | Should -BeFalse
                    ($r.Data.guard -join ' ') | Should -Match 'token env vars'
                    ($r.Rows.Value -join ' ') | Should -Not -Match 'plain-secret-value'
                } finally { $env:GITEA_API_KEY = $null }
            }
            It 'blocks a file over the size limit, including a hidden dotfile' {
                New-TestRepo 'g-big' | Out-Null
                [IO.File]::WriteAllBytes((Join-Path (Get-Location) '.hidden-big'), [byte[]]::new(6MB))
                $r = gx commit big -AddAll -PassThru -Quiet
                $r.Ok | Should -BeFalse
                ($r.Data.guard -join ' ') | Should -Match 'limit 5 MB'
            }
            It 'blocks an oversized indexed blob even after the worktree copy is replaced' {
                New-TestRepo 'g-indexed-size' -Commit | Out-Null
                [IO.File]::WriteAllBytes((Join-Path (Get-Location) 'asset.bin'), [byte[]]::new(6MB))
                git add -- asset.bin
                Set-Content asset.bin 'small worktree copy'
                $before = git rev-parse HEAD
                $r = gx commit 'try staged blob' -Quiet -PassThru
                $r.Ok | Should -BeFalse
                ($r.Data.guard -join ' ') | Should -Match 'asset.bin.*limit 5 MB'
                (git rev-parse HEAD) | Should -Be $before
            }
            It 'recognizes an added line beginning with two plus signs as content' {
                New-TestRepo 'g-plus-content' -Commit | Out-Null
                $env:GITEA_API_KEY = 'test-own-secret-gx-123'
                try {
                    Set-Content 'plain file.txt' "++ $env:GITEA_API_KEY"
                    git add -- 'plain file.txt'
                    $r = gx commit 'try added content' -Quiet -PassThru
                    $r.Ok | Should -BeFalse
                    ($r.Data.guard -join ' ') | Should -Match 'plain file.txt.*token env vars'
                    ($r | ConvertTo-Json -Depth 6) | Should -Not -Match 'test-own-secret-gx-123'
                } finally { $env:GITEA_API_KEY = $null }
            }
            It 'uses repository-relative allow paths when called from a subdirectory' {
                Write-GxConfig @{ guard = @{ allowPaths = @('fixture dir/*') } }
                try {
                    New-TestRepo 'g-subdir-allow' -Commit | Out-Null
                    New-Item -ItemType Directory 'fixture dir' | Out-Null
                    Set-Content 'fixture dir/.env' '-----BEGIN RSA PRIVATE KEY-----'
                    git add -A
                    Set-Location 'fixture dir'
                    (gx commit 'allowed fixture' -Quiet -PassThru).Ok | Should -BeTrue
                } finally { Reset-GxConfig }
            }
            It '-NoGuard overrides once and says so' {
                New-TestRepo 'g-no' | Out-Null
                Set-Content .env 'A=1'
                $r = gx commit override -AddAll -NoGuard -PassThru -Quiet
                $r.Ok | Should -BeTrue
                HasRow $r 'guard' 'warn' | Should -BeTrue
            }
            It 'honours guard.allowPaths from the config' {
                Write-GxConfig @{ guard = @{ allowPaths = @('fixtures/*') } }
                try {
                    New-TestRepo 'g-allow' | Out-Null
                    New-Item -ItemType Directory fixtures | Out-Null; Set-Content fixtures/.env 'A=1'
                    (gx commit fixture -AddAll -PassThru -Quiet).Ok | Should -BeTrue
                } finally { Reset-GxConfig }
            }
            It 'honours extra content patterns from the config' {
                Write-GxConfig @{ guard = @{ extraContentPatterns = @(@{ name = 'corp key'; re = 'corp_[a-z]{8}' }) } }
                try {
                    New-TestRepo 'g-extra' | Out-Null
                    Set-Content x.txt 'corp_abcdefgh'
                    $r = gx commit x -AddAll -PassThru -Quiet
                    $r.Ok | Should -BeFalse
                    ($r.Data.guard -join ' ') | Should -Match 'corp key'
                } finally { Reset-GxConfig }
            }
        }

        Context 'amend' {
            It 'refuses amend + push when HEAD is already on the upstream, unless -Force' {
                New-Linked 'am1' | Out-Null
                $r = gx commit -Amend -Message 'reworded' -Push -PassThru -Quiet
                $r.Ok | Should -BeFalse
                HasRow $r 'amend' 'fail' | Should -BeTrue
                (gx commit -Amend -Message 'reworded' -Push -Force -PassThru -Quiet).Ok | Should -BeTrue
                (git rev-parse HEAD) | Should -Be (git -C (Join-Path $script:Sandbox 'remotes/am1.git') rev-parse main)
            }
            It 'keeps the message when amending without one' {
                New-TestRepo 'am2' -Commit | Out-Null
                Add-Content readme.md 'more'
                (gx commit -Amend -AddAll -PassThru -Quiet).Ok | Should -BeTrue
                (git log -1 --format=%s) | Should -Be 'chore: seed'
            }
        }
    }
    Describe 'commit edge cases' {
        It 'commit with -NoVerify skips hooks' {
            New-TestRepo 'cv-nv' | Out-Null
            Set-Content a.txt 1
            # Write a hook that always fails
            $hookDir = '.git/hooks'; New-Item -ItemType Directory $hookDir -Force | Out-Null
            Set-Content "$hookDir/pre-commit" "#!/bin/sh`nexit 1"
            (Get-Item "$hookDir/pre-commit").Mode | Out-Null
            chmod +x "$hookDir/pre-commit"
            $r = gx commit hook test -AddAll -NoVerify -PassThru -Quiet
            $r.Ok | Should -BeTrue
        }

        It 'commit -Signoff adds a Signed-off-by trailer' {
            New-TestRepo 'cv-so' | Out-Null
            Set-Content a.txt 1
            gx commit signoff test -AddAll -Signoff -Quiet
            ((git log -1 --format=%B) -join "`n") | Should -Match 'Signed-off-by'
        }

        It 'commit shows working tree clean message when nothing staged' {
            New-TestRepo 'cv-clean' -Commit | Out-Null
            $r = gx commit nothing -PassThru -Quiet
            $r.Ok | Should -BeFalse
            AnyText $r 'clean|nothing staged' | Should -BeTrue
        }

        It 'commit lists unstaged files when nothing is staged' {
            New-TestRepo 'cv-list' | Out-Null
            Set-Content a.txt 1  # untracked, not staged
            $r = gx commit x -PassThru -Quiet
            $r.Ok | Should -BeFalse
            AnyText $r 'a.txt|stage with -Add|AddAll' | Should -BeTrue
        }

        It 'commit -Push with no origin remote fails cleanly' {
            New-TestRepo 'cv-nopush' | Out-Null
            Set-Content a.txt 1
            $r = gx commit push test -AddAll -Push -PassThru -Quiet
            $r.Ok | Should -BeFalse
        }
    }
    Describe 'status' {
        It 'reports a clean, tracking repository with env auth' {
            New-Linked 'st-clean' | Out-Null
            gx setup -Quiet
            $r = gx status -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (Row $r 'changes').Value | Should -Match 'clean'
            (Row $r 'branch').Value | Should -Match 'in sync'
            (Row $r 'auth').Value | Should -Match 'GITLAB_API_KEY'
        }
        It 'counts modified and untracked files' {
            New-Linked 'st-dirty' | Out-Null
            Add-Content readme.md x; Set-Content new.txt 1
            $r = gx status -PassThru -Quiet
            (Row $r 'changes').Level | Should -Be 'warn'
            (Row $r 'changes').Value | Should -Match '1 modified, 1 untracked'
        }
        It 'keeps coloured status values plain under NO_COLOR and in JSON' {
            New-TestRepo 'st-pastel-plain' -Commit | Out-Null
            Add-Content readme.md 'modified'
            Set-Content new.txt 'new'
            $display = gx status -Detail Full 6>&1 | Out-String
            $display.Contains([char]27) | Should -BeFalse
            $display | Should -Match '\?\?  new\.txt'
            $display | Should -Match 'M\s+readme\.md'
            $r = gx status -Json | ConvertFrom-Json
            $r.Ok | Should -BeTrue
            $r.Data.status.Modified | Should -Be 1
            $r.Data.status.Untracked | Should -Be 1
        }
        It 'separates staged paths and colours each working-tree state using the palette' {
            New-TestRepo 'st-groups' -Commit | Out-Null
            foreach ($file in 'staged-delete.txt', 'unstaged-delete.txt', 'both.txt') {
                Set-Content -LiteralPath $file 'base'
            }
            git add -- staged-delete.txt unstaged-delete.txt both.txt
            git commit -qm 'chore: seed status entries'
            git rm -- staged-delete.txt | Out-Null
            Remove-Item -LiteralPath unstaged-delete.txt
            Add-Content -LiteralPath both.txt 'staged'
            git add -- both.txt
            Add-Content -LiteralPath both.txt 'unstaged'
            Set-Content -LiteralPath intent.txt 'new'
            git add -N -- intent.txt
            Set-Content -LiteralPath new.txt 'untracked'

            Mock _GxUseColor { $true }
            Mock _GxUseTuiPanel { $false }
            $esc = [char]27
            try {
                $output = ((& { gx status } 6>&1) | ForEach-Object { $_.MessageData.ToString() }) -join "`n"
                $plain = $script:ClapAnsiPattern.Replace($output, '')
                $plain | Should -Match '(?m)^\s*Staged\n +M +both\.txt\n +D +staged-delete\.txt\n\n +Unstaged\n'
                $plain | Should -Match '(?m)^ +D +unstaged-delete\.txt\n\n +Untracked\n +\?\? +new\.txt$'
                $output | Should -Match "$esc\[38;5;114mD +staged-delete\.txt"
                $output | Should -Match "$esc\[38;5;203mD +unstaged-delete\.txt"
                $output | Should -Match "$esc\[38;5;216mM +both\.txt"
                $output | Should -Match "$esc\[38;5;81mA +intent\.txt"
                $output | Should -Match "$esc\[38;5;151m\?\? +new\.txt"

                Write-GxConfig @{ palette = @{ staged = 46; deleted = 196; modified = 208; created = 45; untracked = 51 } }
                $output = ((& { gx status } 6>&1) | ForEach-Object { $_.MessageData.ToString() }) -join "`n"
                $output | Should -Match "$esc\[38;5;46mD +staged-delete\.txt"
                $output | Should -Match "$esc\[38;5;196mD +unstaged-delete\.txt"
                $output | Should -Match "$esc\[38;5;208mM +both\.txt"
                $output | Should -Match "$esc\[38;5;45mA +intent\.txt"
                $output | Should -Match "$esc\[38;5;51m\?\? +new\.txt"
            } finally { Reset-GxConfig }
        }
        It 'shows ahead and behind' {
            New-Linked 'st-ahead' | Out-Null
            Add-Commit 'f.txt' '1' 'local'
            (Row (gx status -PassThru -Quiet) 'branch').Value | Should -Match 'ahead 1'
        }
        It 'warns when a remote still holds a plaintext token' {
            New-TestRepo 'st-plain' -Commit | Out-Null
            git remote add origin "https://sgkens:$($script:Token)@gitlab.com/sgkens/st-plain.git"
            $r = gx status -PassThru -Quiet
            ($r.Rows | Where-Object { $_.Level -eq 'warn' -and $_.Value -match 'plaintext|token' }) | Should -Not -BeNullOrEmpty
            ($r.Rows.Value -join ' ') | Should -Not -Match ([regex]::Escape($script:Token))
        }
        It 'reports a merge in progress with the conflict' {
            New-TestRepo 'st-merge' -Commit | Out-Null
            git checkout -q -b other; Set-Content readme.md 'other'; git commit -qam other
            git checkout -q main; Set-Content readme.md 'main'; git commit -qam main
            git merge other 2>&1 | Out-Null
            $r = gx status -PassThru -Quiet
            AnyText $r 'merge' | Should -BeTrue
            AnyText $r 'conflict|unmerged' | Should -BeTrue
        }
        It 'fails outside a repository' {
            $d = Join-Path $script:Sandbox 'not-a-repo'; New-Item -ItemType Directory $d -Force | Out-Null; Set-Location $d
            $env:GIT_CEILING_DIRECTORIES = $script:Sandbox
            try { (gx status -PassThru -Quiet).Ok | Should -BeFalse } finally { $env:GIT_CEILING_DIRECTORIES = $null }
        }
        It 'styles branch state and commit hash only in host output' {
            New-Linked 'st-style' | Out-Null
            $structured = gx status -PassThru -Quiet
            (Row $structured 'branch').Value | Should -Be 'main -> origin/main  [in sync]'
            (Row $structured 'branch').Value | Should -Not -Match "$([char]27)\["
            (Row $structured 'last commit').Value | Should -Not -Match "$([char]27)\["

            $script:GxRows = [System.Collections.Generic.List[object]]::new()
            $script:GxQuiet = $false
            $script:GxOk = $true
            $script:GxColorOn = $true
            try {
                $hostText = ((& { _GxStatus @{ Detail = 'Compact' } } 6>&1) | ForEach-Object { $_.MessageData.ToString() }) -join "`n"
                $hostText | Should -Match "$([char]27)\[3m"
                $hostText | Should -Match "$([char]27)\[38;5;$($script:GxConfig.Palette.ok)m\[in sync\]"
                $hostText | Should -Match "$([char]27)\[38;5;$($script:GxConfig.Palette.hash)m[0-9a-f]+"
            } finally {
                $script:GxColorOn = $false
                $script:GxQuiet = $false
            }
        }
    }
    Describe 'tag' {
        It 'lists tags and how many commits are unreleased' {
            New-Linked 't-list' | Out-Null
            git tag -a v1.0.0 -m 'one'; Add-Commit 'f.txt' '1' 'later'
            $r = gx tag -PassThru -Quiet
            $r.Ok | Should -BeTrue
            ($r.Data.tags | ForEach-Object Name) | Should -Contain 'v1.0.0'
            $r.Data.unreleased.Commits | Should -Be 1
            $r.Data.unreleased.Since | Should -Be 'v1.0.0'
        }
        It 'says so when there are no tags' {
            New-Linked 't-empty' | Out-Null
            (Row (gx tag -PassThru -Quiet) 'tags').Value | Should -Match 'none yet'
        }
        It 'creates an annotated tag with a default or given message' {
            New-Linked 't-new' | Out-Null
            (gx tag v0.1.0 -PassThru -Quiet).Ok | Should -BeTrue
            (git cat-file -t v0.1.0) | Should -Be 'tag'
            (git tag -l --format='%(contents:subject)' v0.1.0) | Should -Be 'snapshot'
            gx tag v0.2.0 -Message 'the second' -Quiet
            (git tag -l --format='%(contents:subject)' v0.2.0) | Should -Be 'the second'
        }
        It 'marks only the SemVer release qualifier as release by default' {
            New-Linked 't-release-annotation' | Out-Null
            foreach ($name in 'v1.2.3-release', '1.2.3-release+ci.4') {
                (gx tag $name -Quiet -PassThru).Ok | Should -BeTrue
                (git tag -l --format='%(contents:subject)' $name) | Should -Be 'release'
            }
            foreach ($name in 'v1.2.3-prerelease', 'v1.2.3-alpha.release', 'v1.2.3-release.1', 'nightly-release') {
                (gx tag $name -Quiet -PassThru).Ok | Should -BeTrue
                (git tag -l --format='%(contents:subject)' $name) | Should -Be 'snapshot'
            }
        }
        It 'uses custom annotation text even for release tags and keeps the legacy message option' {
            New-Linked 't-custom-annotation' | Out-Null
            (gx tag v2.0.0-release -Annotation 'Release notes for v2' -Message 'legacy text' -Quiet -PassThru).Ok | Should -BeTrue
            (git tag -l --format='%(contents:subject)' v2.0.0-release) | Should -Be 'Release notes for v2'
        }
        It '-Lightweight makes a lightweight tag' {
            New-Linked 't-lw' | Out-Null
            gx tag v0.0.1 -Lightweight -Quiet
            (git cat-file -t v0.0.1) | Should -Be 'commit'
        }
        It '-Bump computes the next version <Case>' -ForEach @(
            @{ Case = 'patch'; Kind = 'patch'; Want = 'v1.2.4' }
            @{ Case = 'minor'; Kind = 'minor'; Want = 'v1.3.0' }
            @{ Case = 'major'; Kind = 'major'; Want = 'v2.0.0' }
        ) {
            New-Linked ('t-bump-' + $Kind) | Out-Null
            git tag -a v1.2.3 -m x; git tag -a v1.0.0 -m old; git tag -a v1.2.3-rc1 -m pre
            (gx tag -Bump $Kind -PassThru -Quiet).Ok | Should -BeTrue
            (git tag -l $Want) | Should -Be $Want
            (git tag -l --format='%(contents:subject)' $Want) | Should -Be 'snapshot'
        }
        It '-Bump starts a series when there are no tags, and keeps the "v" style' {
            New-Linked 't-first' | Out-Null
            gx tag -Bump minor -Quiet
            (git tag -l) | Should -Contain 'v0.1.0'
            New-Linked 't-nov' | Out-Null
            git tag -a 2.0.0 -m x
            gx tag -Bump patch -Quiet
            (git tag -l) | Should -Contain '2.0.1'
        }
        It 'refuses a name together with -Bump, an invalid name, and a duplicate' {
            New-Linked 't-bad' | Out-Null
            (gx tag v1.0.0 -Bump patch -PassThru -Quiet).Ok | Should -BeFalse
            (gx tag 'bad name' -PassThru -Quiet).Ok | Should -BeFalse
            gx tag v1.0.0 -Quiet
            (gx tag v1.0.0 -PassThru -Quiet).Ok | Should -BeFalse
            (gx tag v1.0.0 -Force -PassThru -Quiet).Ok | Should -BeTrue
        }
        It 'refuses on a repository with no commits' {
            New-TestRepo 't-nocommit' | Out-Null
            (gx tag v1.0.0 -PassThru -Quiet).Ok | Should -BeFalse
        }
        It '-Push publishes the tag' {
            New-Linked 't-push' | Out-Null
            (gx tag v3.0.0 -Push -PassThru -Quiet).Ok | Should -BeTrue
            (git -C (Join-Path $script:Sandbox 'remotes/t-push.git') tag -l) | Should -Contain 'v3.0.0'
        }
        It '-Delete removes locally, and on the remote only with -Push -Force' {
            New-Linked 't-del' | Out-Null
            gx tag v1.0.0 -Push -Quiet
            (gx tag -Delete v1.0.0 -PassThru -Quiet).Ok | Should -BeTrue
            (git tag -l) | Should -BeNullOrEmpty
            (git -C (Join-Path $script:Sandbox 'remotes/t-del.git') tag -l) | Should -Contain 'v1.0.0'
            git tag v1.0.0
            (gx tag -Delete v1.0.0 -Push -PassThru -Quiet).Ok | Should -BeFalse
            (git tag -l v1.0.0) | Should -Be 'v1.0.0'
        }
    }
    Describe 'Get-SemVer' {
        BeforeEach {
            New-TestRepo ('sv-' + [guid]::NewGuid().ToString('N').Substring(0, 6)) | Out-Null
        }

        It 'returns 0.0.0 with no commits' {
            $r = Get-SemVer
            $r.Version       | Should -Be '0.0.0'
            $r.LastTag       | Should -BeNullOrEmpty
            $r.CommitsScanned | Should -Be 0
            $r.BumpType      | Should -Be 'none'
        }

        It 'bump=none when only chore commits exist' {
            Set-Content a.txt x; git add -A; git commit -qm 'chore: housekeeping'
            $r = Get-SemVer
            $r.Version  | Should -Be '0.0.0'
            $r.BumpType | Should -Be 'none'
        }

        It 'fix commit -> patch bump' {
            Set-Content a.txt x; git add -A; git commit -qm 'fix: correct null handling'
            $r = Get-SemVer
            $r.Version  | Should -Be '0.0.1'
            $r.BumpType | Should -Be 'patch'
        }

        It 'feat commit -> minor bump' {
            Set-Content a.txt x; git add -A; git commit -qm 'feat: new feature'
            $r = Get-SemVer
            $r.Version  | Should -Be '0.1.0'
            $r.BumpType | Should -Be 'minor'
        }

        It 'breaking-change footer -> major bump' {
            Set-Content a.txt x; git add -A
            git commit -qm "feat: big" -m "BREAKING CHANGE: removes old API"
            $r = Get-SemVer
            $r.Version  | Should -Be '1.0.0'
            $r.BumpType | Should -Be 'major'
        }

        It 'feat! (bang) -> major bump' {
            Set-Content a.txt x; git add -A; git commit -qm 'feat!: replace public API'
            $r = Get-SemVer
            $r.Version  | Should -Be '1.0.0'
            $r.BumpType | Should -Be 'major'
        }

        It 'perf commit -> patch bump (default PatchTypes includes perf)' {
            Set-Content a.txt x; git add -A; git commit -qm 'perf: faster sort'
            $r = Get-SemVer
            $r.Version  | Should -Be '0.0.1'
            $r.BumpType | Should -Be 'patch'
        }

        It 'highest bump wins: fix+feat -> minor' {
            Set-Content a.txt 1; git add -A; git commit -qm 'fix: patch a'
            Set-Content a.txt 2; git add -A; git commit -qm 'feat: new b'
            Set-Content a.txt 3; git add -A; git commit -qm 'fix: patch c'
            $r = Get-SemVer
            $r.Version  | Should -Be '0.1.0'
            $r.BumpType | Should -Be 'minor'
        }

        It 'anchors calculation to the nearest stable semver tag' {
            Set-Content a.txt 1; git add -A; git commit -qm 'feat: one'
            git tag -a v1.2.3 -m 'release'
            Set-Content a.txt 2; git add -A; git commit -qm 'fix: after tag'
            $r = Get-SemVer
            $r.Version  | Should -Be '1.2.4'
            $r.LastTag  | Should -Be 'v1.2.3'
            $r.BumpType | Should -Be 'patch'
        }

        It 'ignores pre-release tags and keeps looking' {
            Set-Content a.txt 1; git add -A; git commit -qm 'feat: one'
            git tag -a v1.0.0-rc.1 -m 'pre'
            Set-Content a.txt 2; git add -A; git commit -qm 'fix: after pre'
            $r = Get-SemVer
            # No stable tag found; all commits are scanned
            $r.LastTag | Should -BeNullOrEmpty
        }

        It 'respects a tag without a v prefix' {
            Set-Content a.txt 1; git add -A; git commit -qm 'feat: base'
            git tag -a 2.0.0 -m 'release'
            Set-Content a.txt 2; git add -A; git commit -qm 'fix: after'
            $r = Get-SemVer
            $r.Version  | Should -Be '2.0.1'
            $r.LastTag  | Should -Be '2.0.0'
        }

        It 'uses the selected release suffix on <Tag>' -ForEach @(
            @{ Tag = 'v0.43.7-release' }; @{ Tag = '0.43.7-release' }
        ) {
            git commit --allow-empty -qm 'feat: historical feature'
            git tag $Tag
            git commit --allow-empty -qm 'fix: after release'
            $r = Get-SemVer -TagSuffix '-release'
            $r.LastTag | Should -Be $Tag
            $r.Version | Should -Be '0.43.8'
            $r.CommitsScanned | Should -Be 1
        }

        It 'automatically detects release tags when no stable tags exist: <Tag>' -ForEach @(
            @{ Tag = 'v0.43.7-release' }; @{ Tag = '0.43.7-release' }
        ) {
            git commit --allow-empty -qm 'feat: historical feature'
            git tag $Tag
            git commit --allow-empty -qm 'fix: after release'
            $r = Get-SemVer
            $r.LastTag | Should -Be $Tag
            $r.Version | Should -Be '0.43.8'
            $r.CommitsScanned | Should -Be 1
        }

        It 'does not restart versioning when auto-detected release tags are unreachable' {
            git commit --allow-empty -qm 'chore: seed'
            git switch -qc release-line
            git commit --allow-empty -qm 'chore: release'
            git tag v0.43.7-release
            git switch -q main
            git commit --allow-empty -qm 'fix: current branch'
            { Get-SemVer } | Should -Throw '*v0.43.7-release*none is reachable*'
            (Get-SemVer -Base v0.43.7-release).Version | Should -Be '0.43.8'
            $r = gx semver -PassThru -Quiet
            $r.Ok | Should -BeFalse
            $r.Data.ContainsKey('semver') | Should -BeFalse
        }

        It 'matches suffixes literally and skips malformed or prerelease candidates' {
            git commit --allow-empty -qm 'feat: base'
            git tag v1.2.3-release.1
            git commit --allow-empty -qm 'fix: after release'
            git tag v9.0.0-releaseX1
            git tag v01.2.3-release.1
            git tag v2.0.0-release.1-rc.1
            $r = Get-SemVer -TagSuffix '-release.1'
            $r.LastTag | Should -Be 'v1.2.3-release.1'
            $r.Version | Should -Be '1.2.4'
        }

        It 'keeps default and suffixed tag families separate' {
            git commit --allow-empty -qm 'feat: seed'
            git tag v1.2.3
            git commit --allow-empty -qm 'fix: release fix'
            git tag v4.5.6-release
            (Get-SemVer).Version | Should -Be '1.2.4'
            (Get-SemVer -TagSuffix '-release').Version | Should -Be '4.5.6'
        }

        It 'requires an explicit base when matching tags are on another branch' {
            git commit --allow-empty -qm 'chore: seed'
            git switch -qc release-line
            git commit --allow-empty -qm 'chore: release'
            git tag v0.43.7-release
            git switch -q main
            git commit --allow-empty -qm 'feat: current branch feature'
            { Get-SemVer -TagSuffix '-release' } | Should -Throw '*none is reachable*'
            $r = Get-SemVer -TagSuffix '-release' -Base v0.43.7-release
            $r.LastTag | Should -Be 'v0.43.7-release'
            $r.Version | Should -Be '0.44.0'
            $r.CommitsScanned | Should -Be 1
        }

        It 'validates explicit bases as existing tags in the selected family' {
            git commit --allow-empty -qm 'chore: seed'
            git tag v1.2.3
            { Get-SemVer -Base main } | Should -Throw '*must be a release tag*'
            { Get-SemVer -Base v9.9.9 } | Should -Throw '*does not exist*'
            { Get-SemVer -TagSuffix '-release' -Base v1.2.3 } | Should -Throw '*must be a release tag*'
        }

        It 'reports incomplete shallow history instead of inventing a baseline' {
            git commit --allow-empty -qm 'feat: seed'
            $source = (Get-Location).Path
            $clone = Join-Path $script:Sandbox 'shallow-semver'
            git clone -q --depth 1 ([uri]::new($source, [UriKind]::Absolute).AbsoluteUri) $clone
            $LASTEXITCODE | Should -Be 0
            Set-Location $clone
            { Get-SemVer } | Should -Throw '*shallow checkout*'
        }

        It 'custom -PatchTypes and -MinorTypes are respected' {
            Set-Content a.txt x; git add -A; git commit -qm 'docs: update readme'
            $r = Get-SemVer -MinorTypes @('docs') -PatchTypes @('fix')
            $r.BumpType | Should -Be 'minor'
        }

        It 'throws when MinorTypes contains an empty value' {
            Set-Content a.txt x; git add -A; git commit -qm 'fix: something'
            { Get-SemVer -MinorTypes @('feat', '') } | Should -Throw
        }

        It 'throws when a type is in both MinorTypes and PatchTypes' {
            Set-Content a.txt x; git add -A; git commit -qm 'fix: something'
            { Get-SemVer -MinorTypes @('fix') -PatchTypes @('fix') } | Should -Throw
        }
    }
    Describe 'gx semver mode' {
        It 'uses the configured suffix and CLI overrides through <EntryPoint>' -ForEach @(
            @{ EntryPoint = 'function' }; @{ EntryPoint = 'script' }
        ) {
            try {
                Write-GxConfig @{ semver = @{ tagSuffix = '-release.1' } }
                New-TestRepo ('sem-config-' + $EntryPoint) -Commit | Out-Null
                git tag v1.2.3
                git tag v4.5.6-release.1
                git tag v7.8.9-other
                git commit --allow-empty -qm 'fix: after release'
                foreach ($case in @(
                    @{ Args = @{}; Tag = 'v4.5.6-release.1'; Version = '4.5.7' }
                    @{ Args = @{ TagSuffix = '-other' }; Tag = 'v7.8.9-other'; Version = '7.8.10' }
                    @{ Args = @{ Prefex = '-other' }; Tag = 'v7.8.9-other'; Version = '7.8.10' }
                    @{ Args = @{ TagSuffix = '' }; Tag = 'v1.2.3'; Version = '1.2.4' }
                )) {
                    $options = $case.Args
                    if ($EntryPoint -eq 'function') { $r = gx semver @options -PassThru -Quiet }
                    else {
                        $arguments = @('-NoLogo', '-NoProfile', '-File', $script:GxFile, 'semver', '-Json')
                        foreach ($key in $options.Keys) { $arguments += @("-$key", $options[$key]) }
                        $output = & $script:Pwsh @arguments
                        $LASTEXITCODE | Should -Be 0
                        $r = $output -join "`n" | ConvertFrom-Json
                    }
                    $r.Ok | Should -BeTrue
                    $r.Data.semver.LastTag | Should -Be $case.Tag
                    $r.Data.semver.Version | Should -Be $case.Version
                }
                $config = gx config -PassThru -Quiet
                $config.Data.config.Semver.TagSuffix | Should -Be '-release.1'
                (Row $config 'semver suffix').Value | Should -Be '-release.1'
            } finally { Reset-GxConfig }
        }

        It 'reloads suffix settings and distinguishes empty from automatic' {
            try {
                Write-GxConfig @{ semver = @{ tagSuffix = '-release' } }
                New-TestRepo 'sem-config-reload' -Commit | Out-Null
                git tag v4.5.6-release
                (gx semver -PassThru -Quiet).Data.semver.Version | Should -Be '4.5.6'
                @{ semver = @{ tagSuffix = '' } } | ConvertTo-Json | Set-Content $env:GX_CONFIG
                gx config -Reload -Quiet
                (gx semver -PassThru -Quiet).Data.semver.LastTag | Should -BeNullOrEmpty
                Write-GxConfig @{ semver = @{ tagSuffix = $null } }
                (gx semver -PassThru -Quiet).Data.semver.Version | Should -Be '4.5.6'
            } finally { Reset-GxConfig }
        }

        It 'reports invalid semver config <Case> and keeps automatic detection' -ForEach @(
            @{ Case = 'section'; Value = 'release'; Note = 'semver must be an object' }
            @{ Case = 'suffix'; Value = @{ tagSuffix = @('-release') }; Note = 'semver.tagSuffix must be a string or null' }
            @{ Case = 'unknown key'; Value = @{ tagSufix = '-release' }; Note = 'semver.tagSufix is not a known setting' }
        ) {
            try {
                Write-GxConfig @{ semver = $Value }
                $script:GxConfigState.Loaded | Should -BeTrue
                $script:GxConfigState.Notes | Should -Contain ($Note + $(if ($Case -ne 'unknown key') { '; using automatic tag detection' }))
                $script:GxConfig.Semver.TagSuffix | Should -BeNullOrEmpty
            } finally { Reset-GxConfig }
        }

        It 'auto-detects release tags through <EntryPoint>' -ForEach @(
            @{ EntryPoint = 'function' }; @{ EntryPoint = 'script' }
        ) {
            New-TestRepo ('sem-auto-release-' + $EntryPoint) -Commit | Out-Null
            git tag v0.43.7-release
            git commit --allow-empty -qm 'fix: after release'
            if ($EntryPoint -eq 'function') {
                $r = gx semver -PassThru -Quiet
            } else {
                $output = & $script:Pwsh -NoLogo -NoProfile -File $script:GxFile semver -Json
                $LASTEXITCODE | Should -Be 0
                $r = $output -join "`n" | ConvertFrom-Json
            }
            $r.Ok | Should -BeTrue
            $r.Data.semver.LastTag | Should -Be 'v0.43.7-release'
            $r.Data.semver.Version | Should -Be '0.43.8'
        }

        It 'forwards <Parameter> to the calculator through <EntryPoint>' -ForEach @(
            @{ Parameter = 'TagSuffix'; EntryPoint = 'function' }
            @{ Parameter = 'Prefex'; EntryPoint = 'function' }
            @{ Parameter = 'TagSuffix'; EntryPoint = 'script' }
            @{ Parameter = 'Prefex'; EntryPoint = 'script' }
        ) {
            New-TestRepo ('sem-suffix-' + $Parameter + '-' + $EntryPoint) -Commit | Out-Null
            git tag v0.43.7-release
            git commit --allow-empty -qm 'fix: regression'
            if ($EntryPoint -eq 'function') {
                $options = @{ $Parameter = '-release' }
                $r = gx semver @options -Base v0.43.7-release -PassThru -Quiet
            } else {
                $output = & $script:Pwsh -NoLogo -NoProfile -File $script:GxFile semver "-$Parameter" '-release' -Base v0.43.7-release -Json
                $LASTEXITCODE | Should -Be 0
                $r = $output -join "`n" | ConvertFrom-Json
            }
            $r.Ok | Should -BeTrue
            $r.Data.semver.Version | Should -Be '0.43.8'
            $r.Data.semver.LastTag | Should -Be 'v0.43.7-release'
        }

        It 'rejects unrecognised arguments instead of silently calculating a version' {
            New-TestRepo 'sem-unknown-argument' -Commit | Out-Null
            $r = gx semver -NotAnOption '-release' -PassThru -Quiet
            $r.Ok | Should -BeFalse
            HasRow $r 'semver' 'fail' | Should -BeTrue
            $r.Data.ContainsKey('semver') | Should -BeFalse
        }

        It 'reports version, last tag, bump and commits from a repo with a tag' {
            New-Linked 'sem1' | Out-Null
            git tag -a v1.0.0 -m 'base'
            Add-Commit 'a.txt' '1' 'feat: alpha'
            $r = gx semver -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (Row $r 'version').Value | Should -Be '1.1.0'
            (Row $r 'last tag').Value | Should -Be 'v1.0.0'
            (Row $r 'bump').Value | Should -Be 'minor'
            $r.Data.semver.Version | Should -Be '1.1.0'
        }

        It 'reports 0.0.0 / none for a fresh repo with no commits' {
            New-TestRepo 'sem2' | Out-Null
            $r = gx semver -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (Row $r 'version').Value | Should -Be '0.0.0'
            (Row $r 'bump').Value | Should -Be 'none'
        }

        It 'fails outside a git repository' {
            $d = Join-Path $script:Sandbox 'sem-noRepo'; New-Item -ItemType Directory $d -Force | Out-Null
            Set-Location $d
            $env:GIT_CEILING_DIRECTORIES = $script:Sandbox
            try { (gx semver -PassThru -Quiet).Ok | Should -BeFalse } finally { $env:GIT_CEILING_DIRECTORIES = $null }
        }

        It 'surfaces custom -MinorTypes and -PatchTypes' {
            New-TestRepo 'sem3' | Out-Null
            Add-Commit 'a.txt' '1' 'docs: update readme'
            $r = gx semver -MinorTypes docs -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (Row $r 'bump').Value | Should -Be 'minor'
        }
    }
    Describe 'rivet workflows (changelog, mr, commit -Live, sync-manifest)' {
        BeforeEach {
            New-TestRepo ('rivet-' + [guid]::NewGuid().ToString('N').Substring(0, 6)) -Commit | Out-Null
            $env:GX_TEST_FORGE_TOKEN = 'synthetic-mr-token'
        }
        AfterEach {
            Remove-Item Env:GX_TEST_FORGE_TOKEN -ErrorAction SilentlyContinue
            Reset-GxConfig
        }
        It 'generates and prepends Conventional Commit changelog sections' {
            Add-Commit 'a.txt' '1' 'feat(cli): add changelog'
            Add-Commit 'b.txt' '2' 'fix: handle empty tag'
            $r = gx changelog -File CHANGELOG.md -Name 'v0.2.0' -Quiet -PassThru
            $r.Ok | Should -BeTrue
            $r.Data.changelog.Count | Should -BeGreaterOrEqual 2
            $r.Data.changelog.Markdown | Should -Match '### Features'
            $r.Data.changelog.Markdown | Should -Match '### Fixes'
            Get-Content CHANGELOG.md -Raw | Should -Match '## v0\.2\.0'
        }
        It 'lists and creates merge/pull requests via provider API' {
            git remote add origin https://github.com/owner/repo.git
            git checkout -qb feat/api-mr
            Add-Commit 'mr.txt' '1' 'feat: api mr'
            Mock _GxIssueApi {
                if ($Method -eq 'Post') {
                    @{ number = 77; title = $Payload.title; html_url = 'https://github.com/owner/repo/pull/77' }
                } else {
                    @(@{ number = 10; title = 'Existing PR'; state = 'open'; head = @{ ref = 'feat/x' }; base = @{ ref = 'main' }; html_url = 'https://github.com/owner/repo/pull/10' })
                }
            }
            $list = gx mr list -TokenVar GX_TEST_FORGE_TOKEN -Quiet -PassThru
            $list.Ok | Should -BeTrue
            $list.Data.mr.Items.Count | Should -Be 1
            $list.Data.mr.Items[0].number | Should -Be 10

            $created = gx mr create -Title 'feat: api mr' -Body 'PR body' -TokenVar GX_TEST_FORGE_TOKEN -Quiet -PassThru
            $created.Ok | Should -BeTrue
            $created.Data.mr.Number | Should -Be 77
            $created.Data.mr.Sent.title | Should -Be 'feat: api mr'
            (Row $created 'sent').Value | Should -Match '"title":"feat: api mr"'

            $rawMr = gx mr create -Title 'feat: raw mr' -Body 'PR body' -TokenVar GX_TEST_FORGE_TOKEN -Raw
            $rawMr.Sent.title | Should -Be 'feat: raw mr'
            $rawMr.Number | Should -Be 77
        }
        It 'loads custom spinner types and validates spinner settings' {
            Write-GxConfig @{ spinner = @{ enabled = $true; type = 'custom'; intervalMs = 150; types = @{ custom = @('a', 'b', 'c') } } }
            $script:GxConfig.Spinner.Type | Should -Be 'custom'
            $script:GxConfig.Spinner.IntervalMs | Should -Be 150
            (_GxSpinnerOpts).Frames | Should -Be @('a', 'b', 'c')

            Write-GxConfig @{ spinner = @{ intervalMs = 5; type = 'missing' } }
            $script:GxConfig.Spinner.IntervalMs | Should -Be 100
            $script:GxConfig.Spinner.Type | Should -Be 'line'
            ($script:GxConfigState.Notes -join ' ') | Should -Match 'spinner\.intervalMs'
            ($script:GxConfigState.Notes -join ' ') | Should -Match 'spinner\.type'
        }
        It 'supports interactive commit -Live prompts and refuses non-interactive sessions' {
            Set-Content live.txt 'content'
            git add live.txt
            Mock _GxCanPrompt { $false }
            (gx commit -Live -Quiet -PassThru).Ok | Should -BeFalse

            Mock _GxCanPrompt { $true }
            Mock _GxCommitLivePrompt { @{ CommitType = 'feat'; Scope = 'ui'; Message = 'interactive commit'; Body = 'details' } }
            $r = gx commit -Live -Quiet -PassThru
            $r.Ok | Should -BeTrue
            (git log -1 --format=%s) | Should -Be 'feat(ui): interactive commit'
        }
        It 'syncs package.json and .psd1 versions when tagging with -SyncManifest' {
            '{"name":"demo","version":"0.1.0"}' | Set-Content package.json
            "@{`n    ModuleVersion = '0.1.0'`n}" | Set-Content demo.psd1
            git add package.json demo.psd1
            git commit -qm 'chore: seed manifests'
            $r = gx tag v0.2.0 -SyncManifest -Quiet -PassThru
            $r.Ok | Should -BeTrue
            (Get-Content package.json -Raw) | Should -Match '"version":"0\.2\.0"'
            (Get-Content demo.psd1 -Raw) | Should -Match "ModuleVersion = '0\.2\.0'"
        }
    }
}
