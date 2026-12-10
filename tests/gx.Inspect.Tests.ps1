#Requires -Version 7.3
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

Describe 'gx.Inspect' {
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

    Describe 'hosted issues' {
        BeforeEach {
            New-TestRepo ('issue-' + [guid]::NewGuid().ToString('N').Substring(0, 6)) -Commit | Out-Null
            $env:GX_TEST_FORGE_TOKEN = 'synthetic-issue-token'
        }
        AfterEach {
            Remove-Item Env:GX_TEST_FORGE_TOKEN -ErrorAction SilentlyContinue
            Reset-GxConfig
        }
        It 'previews creation without an API call' {
            git remote add origin https://github.com/owner/repo.git
            Mock _GxIssueApi { throw 'unexpected API request' }
            $r = gx issue create -Title 'Feature Request' -Label feature -Assigned sgkens -Priority medium -DryRun -Quiet -PassThru
            $r.Ok | Should -BeTrue
            $r.Data.issue.Labels | Should -Be @('feature', 'priority:medium')
            Should -Invoke _GxIssueApi -Times 0 -Exactly
        }
        It 'creates a GitHub issue with assignees and priority labels' {
            git remote add origin https://github.com/owner/repo.git
            Mock _GxIssueApi {
                if ($Method -eq 'Post') {
                    @{ number = 42; title = $Payload.title; html_url = 'https://github.com/owner/repo/issues/42'
                       labels = @(@{ name = 'feature' }, @{ name = 'priority:medium' }); assignees = @(@{ login = 'sgkens' }) }
                } else { @{ name = 'valid-label' } }
            }
            $r = gx issue create -Title 'Feature Request' -Body 'Details' -Label feature -Assigned sgkens -Priority medium -Quiet -PassThru
            $r.Ok | Should -BeTrue
            $r.Data.issue.Issue.number | Should -Be 42
            Should -Invoke _GxIssueApi -Exactly -Times 2 -ParameterFilter { $Uri -like 'https://api.github.com/repos/owner/repo/labels/*' }
            Should -Invoke _GxIssueApi -Exactly -Times 1 -ParameterFilter {
                $Method -eq 'Post' -and $Headers.Authorization -like 'Bearer *' -and $Payload.body -eq 'Details' -and
                $Payload.assignees -contains 'sgkens' -and $Payload.labels -contains 'priority:medium'
            }
        }
        It 'creates a GitLab issue on a selected remote using an encoded project and numeric assignee' {
            git remote add origin https://github.com/owner/repo.git
            git remote add upstream https://gitlab.com/group/sub/repo.git
            Mock _GxIssueApi {
                if ($Uri -like '*/users?username=*') { @{ username = 'sgkens'; id = 7 } }
                else { @{ iid = 12; title = $Payload.title; labels = @('feature'); assignees = @(@{ username = 'sgkens' }) } }
            }
            $r = gx issue create -Remote upstream -Title 'A new issue' -Label feature -Assigned sgkens -Quiet -PassThru
            $r.Ok | Should -BeTrue
            $r.Data.issue.Issue.number | Should -Be 12
            Should -Invoke _GxIssueApi -Exactly -Times 1 -ParameterFilter {
                $Uri -eq 'https://gitlab.com/api/v4/projects/group%2Fsub%2Frepo/issues' -and
                $Headers.ContainsKey('PRIVATE-TOKEN') -and $Payload.assignee_ids -contains 7 -and $Payload.labels -eq 'feature'
            }
        }
        It 'resolves paged label IDs on <Provider>' -ForEach @(@{ Provider = 'gitea' }, @{ Provider = 'forgejo' }) {
            git remote add origin git@forge.example:owner/repo.git
            Write-GxConfig @{ hosts = @{ 'forge.example' = $Provider } }
            Mock _GxIssueApi {
                if ($Uri -like '*page=1*') { @{ id = 9; name = 'feature' } }
                elseif ($Uri -like '*page=2*') { @{ id = 11; name = 'priority:medium' } }
                else { @{ number = 4; title = $Payload.title; labels = @(@{ name = 'feature' }, @{ name = 'priority:medium' }) } }
            }
            $r = gx issue create -Title 'Feature' -Label feature -Priority medium -TokenVar GX_TEST_FORGE_TOKEN -Quiet -PassThru
            $r.Ok | Should -BeTrue
            $r.Data.issue.Issue.provider | Should -Be $Provider
            Should -Invoke _GxIssueApi -Exactly -Times 1 -ParameterFilter {
                $Uri -eq 'https://forge.example/api/v1/repos/owner/repo/issues' -and
                $Method -eq 'Post' -and $Headers.Authorization -like 'token *' -and
                $Payload.labels -contains 9 -and $Payload.labels -contains 11
            }
        }
        It 'downloads reusable Markdown and protects existing files' {
            git remote add origin https://github.com/owner/repo.git
            Mock _GxIssueApi {
                @{ number = 42; title = 'Quoted ''title'''; body = "First line`n`nSecond line"; state = 'open'
                   html_url = 'https://github.com/owner/repo/issues/42'; labels = @(@{ name = 'feature' }, @{ name = 'priority:medium' })
                   assignees = @(@{ login = 'sgkens' }) }
            }
            $r = gx issue pull 42 -Quiet -PassThru
            $r.Ok | Should -BeTrue
            Get-Content gx-issue-42.md -Raw | Should -Match '(?s)---.*"number": 42.*---\r?\nFirst line'
            (gx issue pull 42 -Quiet -PassThru).Ok | Should -BeFalse
            $draft = gx issue create -File gx-issue-42.md -Title 'New title' -Priority high -DryRun -Quiet -PassThru
            $draft.Ok | Should -BeTrue
            $draft.Data.issue.Title | Should -Be 'New title'
            $draft.Data.issue.Labels | Should -Contain 'feature'
            $draft.Data.issue.Labels | Should -Contain 'priority:high'
            $draft.Data.issue.Labels | Should -Not -Contain 'priority:medium'
            $draft.Data.issue.Assigned | Should -Contain 'sgkens'
            Should -Invoke _GxIssueApi -Exactly -Times 1
        }
        It 'lists open issues with IDs, titles, and labels while skipping pull requests' {
            git remote add origin https://github.com/owner/repo.git
            Mock _GxIssueApi {
                @(
                    @{ number = 7; title = 'Fix parser'; state = 'open'; html_url = 'https://github.com/owner/repo/issues/7'; labels = @(@{ name = 'bug' }, @{ name = 'priority:high' }); assignees = @() },
                    @{ number = 8; title = 'PR item'; state = 'open'; pull_request = @{ url = 'https://api.github.com/repos/owner/repo/pulls/8' }; labels = @(); assignees = @() },
                    @{ number = 9; title = 'Add list'; state = 'open'; html_url = 'https://github.com/owner/repo/issues/9'; labels = @(@{ name = 'feature' }); assignees = @(@{ login = 'sgkens' }) }
                )
            }
            $r = gx issue list -Quiet -PassThru
            $r.Ok | Should -BeTrue
            $r.Data.issue.Action | Should -Be 'list'
            $r.Data.issue.Issues.Count | Should -Be 2
            $r.Data.issue.Issues[0].number | Should -Be 7
            $r.Data.issue.Issues[0].labels | Should -Contain 'bug'
            $r.Data.issue.Issues[1].number | Should -Be 9
        }
        It 'opens a downloaded or pulled issue in the configured editor and refuses non-interactive sessions' {
            git remote add origin https://github.com/owner/repo.git
            Mock _GxIssueApi {
                @{ number = 15; title = 'Editor test'; body = 'Issue body'; state = 'open'
                   html_url = 'https://github.com/owner/repo/issues/15'; labels = @(@{ name = 'docs' }); assignees = @() }
            }
            Mock _GxCanPrompt { $false }
            (gx issue open 15 -Quiet -PassThru).Ok | Should -BeFalse

            Mock _GxCanPrompt { $true }
            Mock _GxOpenInEditor { }
            $r = gx issue open 15 -Quiet -PassThru
            $r.Ok | Should -BeTrue
            Test-Path gx-issue-15.md | Should -BeTrue
            Should -Invoke _GxOpenInEditor -Exactly -Times 1
            Should -Invoke _GxIssueApi -Exactly -Times 1

            $r2 = gx issue open 15 -Quiet -PassThru
            $r2.Ok | Should -BeTrue
            Should -Invoke _GxOpenInEditor -Exactly -Times 2
            Should -Invoke _GxIssueApi -Exactly -Times 1
        }
        It 'resolves configured editor path and defaults to zed when in PATH' {
            Write-GxConfig @{ editor = '/usr/local/bin/zed --wait' }
            (_GxResolveEditor) | Should -Be '/usr/local/bin/zed --wait'

            Reset-GxConfig
            $saved = @{ Gx = $env:GX_EDITOR; Vis = $env:VISUAL; Ed = $env:EDITOR }
            try {
                $env:GX_EDITOR = $null; $env:VISUAL = $null; $env:EDITOR = $null
                Mock Get-Command { [pscustomobject]@{ Name = 'zed' } } -ParameterFilter { $Name -eq 'zed' }
                (_GxResolveEditor) | Should -Be 'zed'
            } finally {
                $env:GX_EDITOR = $saved.Gx; $env:VISUAL = $saved.Vis; $env:EDITOR = $saved.Ed
            }
        }
        It 'pushes edited local Markdown front matter and body back to the provider' {
            git remote add origin https://gitlab.com/group/sub/repo.git
            @"
---
{
  "number": 21,
  "title": "Updated title",
  "labels": ["bug", "triage"]
}
---
Updated body content
"@ | Set-Content gx-issue-21.md
            Mock _GxIssueApi {
                @{ iid = 21; title = $Payload.title; description = $Payload.description; state = 'opened'
                   web_url = 'https://gitlab.com/group/sub/repo/-/issues/21'; labels = @('bug', 'triage'); assignees = @() }
            }
            $r = gx issue push -File gx-issue-21.md -Quiet -PassThru
            $r.Ok | Should -BeTrue
            $r.Data.issue.Issue.number | Should -Be 21
            $r.Data.issue.Sent.title | Should -Be 'Updated title'
            Should -Invoke _GxIssueApi -Exactly -Times 1 -ParameterFilter {
                $Method -eq 'Put' -and $Uri -eq 'https://gitlab.com/api/v4/projects/group%2Fsub%2Frepo/issues/21' -and
                $Payload.title -eq 'Updated title' -and $Payload.labels -eq 'bug,triage' -and $Payload.description -match 'Updated body content'
            }
        }
        It 'returns sent payload on issue create across normal, -PassThru, -Json, and -Raw' {
            git remote add origin https://github.com/owner/repo.git
            Mock _GxIssueApi {
                if ($Method -eq 'Post') {
                    @{ number = 55; title = $Payload.title; body = $Payload.body; state = 'open'
                       html_url = 'https://github.com/owner/repo/issues/55'; labels = @(@{ name = 'bug' }); assignees = @() }
                } else { @{ name = 'bug' } }
            }
            $pt = gx issue create -Title 'Confirm payload' -Body 'Body text' -Label bug -PassThru -Quiet
            $pt.Ok | Should -BeTrue
            $pt.Data.issue.Sent.title | Should -Be 'Confirm payload'
            (Row $pt 'sent').Value | Should -Match '"title":"Confirm payload"'

            $rawOut = gx issue create -Title 'Raw payload' -Body 'Body text' -Label bug -Raw
            $rawOut.Sent.title | Should -Be 'Raw payload'
            $rawOut.Issue.number | Should -Be 55

            $jsonOut = gx issue create -Title 'Json payload' -Label bug -Json | ConvertFrom-Json
            $jsonOut.Data.issue.Sent.title | Should -Be 'Json payload'
        }
    }
    Describe 'open' {
        BeforeEach {
            $script:OpenRepo = New-TestRepo ('o-' + [guid]::NewGuid().ToString('N').Substring(0, 6)) -Commit
        }
        It 'builds GitLab urls for <What>' -ForEach @(
            @{ What = 'repo';     Want = 'https://gitlab.com/sgkens/x$' }
            @{ What = 'mr';       Want = '/-/merge_requests$' }
            @{ What = 'new';      Want = '/-/merge_requests/new\?merge_request%5Bsource_branch%5D=main$' }
            @{ What = 'issues';   Want = '/-/issues$' }
            @{ What = 'ci';       Want = '/-/pipelines$' }
            @{ What = 'branch';   Want = '/-/tree/main$' }
            @{ What = 'commit';   Want = '/-/commit/[0-9a-f]{40}$' }
            @{ What = 'tags';     Want = '/-/tags$' }
            @{ What = 'releases'; Want = '/-/releases$' }
            @{ What = 'readme.md'; Want = '/-/blob/main/readme.md$' }
        ) {
            git remote add origin 'https://gitlab.com/sgkens/x.git'
            $r = gx open $What -Print -PassThru -Quiet
            $r.Ok | Should -BeTrue
            $r.Data.url | Should -Match $Want
        }
        It 'builds GitHub urls' {
            git remote add origin 'https://github.com/sgkens/x.git'
            (gx open mr -Print -PassThru -Quiet).Data.url | Should -Be 'https://github.com/sgkens/x/pulls'
            (gx open new -Print -PassThru -Quiet).Data.url | Should -Be 'https://github.com/sgkens/x/compare/main?expand=1'
            (gx open ci -Print -PassThru -Quiet).Data.url | Should -Be 'https://github.com/sgkens/x/actions'
            (gx open branch -Print -PassThru -Quiet).Data.url | Should -Be 'https://github.com/sgkens/x/tree/main'
        }
        It 'builds Gitea urls once the host is mapped in the config' {
            Write-GxConfig @{ hosts = @{ 'codeberg.org' = 'gitea' } }
            try {
                git remote add origin 'https://codeberg.org/u/x.git'
                (gx open new -Print -PassThru -Quiet).Data.url | Should -Be 'https://codeberg.org/u/x/compare/main...main'
                (gx open branch -Print -PassThru -Quiet).Data.url | Should -Be 'https://codeberg.org/u/x/src/branch/main'
            } finally { Reset-GxConfig }
        }
        It 'encodes a branch name with a slash' {
            git remote add origin 'https://gitlab.com/sgkens/x.git'
            git checkout -q -b 'feat/x#1'
            (gx open branch -Print -PassThru -Quiet).Data.url | Should -Match '/-/tree/feat/x%231$'
        }
        It 'explains an unknown host instead of guessing' {
            git remote add origin 'https://git.unknown.example/u/x.git'
            (gx open repo -Print -PassThru -Quiet).Data.url | Should -Be 'https://git.unknown.example/u/x'
            $r = gx open mr -Print -PassThru -Quiet
            $r.Ok | Should -BeFalse
            AnyText $r 'hosts' | Should -BeTrue
        }
        It 'rejects an unknown target and a missing remote' {
            git remote add origin 'https://gitlab.com/sgkens/x.git'
            (gx open nonsense -Print -PassThru -Quiet).Ok | Should -BeFalse
            git remote remove origin
            (gx open -Print -PassThru -Quiet).Ok | Should -BeFalse
        }
    }
    Describe 'sweep' {
        BeforeAll {
            $script:SweepRoot = Join-Path $script:Sandbox 'sweep'
        }
        BeforeEach {
            Remove-Item $script:SweepRoot -Recurse -Force -ErrorAction SilentlyContinue
            New-Item -ItemType Directory $script:SweepRoot | Out-Null
            foreach ($n in 'alpha', 'beta', 'gamma') {
                $d = Join-Path $script:SweepRoot $n; New-Item -ItemType Directory $d | Out-Null
                Set-Location $d; git init -q -b main; Set-Content r.md $n; git add -A; git commit -qm seed
            }
            Set-Location (Join-Path $script:SweepRoot 'alpha'); gx setup -Name alpha -Quiet
            Set-Location (Join-Path $script:SweepRoot 'beta');  Add-Content r.md dirty; git remote add origin 'https://gitlab.com/sgkens/beta.git'
            Set-Location (Join-Path $script:SweepRoot 'gamma'); git remote add origin "https://sgkens:$($script:Token)@gitlab.com/sgkens/gamma.git"
            Set-Location $script:Sandbox
        }
        It 'finds the repositories and classifies their state and auth' {
            $r = gx sweep $script:SweepRoot -PassThru -Quiet
            $r.Ok | Should -BeTrue
            $by = @{}; foreach ($i in $r.Data.sweep) { $by[$i.Name] = $i }
            $by.Keys.Count | Should -Be 3
            $by.alpha.Auth | Should -Be 'env'
            $by.beta.Modified | Should -Be 1
            $by.beta.Auth | Should -Be 'no helper'
            $by.gamma.Auth | Should -Be 'PLAINTEXT'
            HasRow $r 'plaintext' 'warn' | Should -BeTrue
            ($r.Rows.Value -join ' ') | Should -Not -Match ([regex]::Escape($script:Token))
        }
        It 'respects -Depth' {
            $deep = Join-Path $script:SweepRoot 'a/b/deep'; New-Item -ItemType Directory $deep -Force | Out-Null
            Set-Location $deep; git init -q -b main; Set-Location $script:Sandbox
            (gx sweep $script:SweepRoot -PassThru -Quiet).Data.sweep.Count | Should -Be 3
            (gx sweep $script:SweepRoot -Depth 3 -PassThru -Quiet).Data.sweep.Count | Should -Be 4
        }
        It 'warns instead of failing when nothing is found' {
            $e = Join-Path $script:Sandbox 'empty-root'; New-Item -ItemType Directory $e -Force | Out-Null
            $r = gx sweep $e -PassThru -Quiet
            HasRow $r 'sweep' 'warn' | Should -BeTrue
        }
        It '-Fix -DryRun changes nothing' {
            $r = gx sweep $script:SweepRoot -Fix -DryRun -PassThru -Quiet
            (git -C (Join-Path $script:SweepRoot 'gamma') config --local --get remote.origin.url) | Should -Match ([regex]::Escape($script:Token))
            AnyText $r 'would migrate' | Should -BeTrue
        }
        It '-Fix migrates a plaintext remote to the env helper' {
            $g = Join-Path $script:SweepRoot 'gamma'
            git -C $g config --local --add remote.origin.pushurl "https://sgkens:$($script:Token)@gitlab.com/sgkens/gamma.git"
            git -C $g config --local --add remote.origin.pushurl 'ssh://git@mirror.example:2222/sgkens/gamma'
            $r = gx sweep $script:SweepRoot -Fix -PassThru -Quiet
            @(git -C $g config --local --get-all remote.origin.pushurl) | Should -Contain 'ssh://git@mirror.example:2222/sgkens/gamma'
            (git -C $g config --local --get remote.origin.url) | Should -Be 'https://gitlab.com/sgkens/gamma.git'
            (git -C $g config --local -l) -join "`n" | Should -Not -Match ([regex]::Escape($script:Token))
            (git -C $g config --local -l) -join "`n" | Should -Match 'GITLAB_API_KEY'
            HasRow $r 'rotate' 'warn' | Should -BeTrue
            (gx sweep $script:SweepRoot -PassThru -Quiet).Data.sweep | Where-Object Name -eq 'gamma' | ForEach-Object Auth | Should -Be 'env'
        }
        It '-Fix leaves a repo alone when the env var is not set (it would stop working)' {
            $env:GITLAB_API_KEY = $null
            $r = gx sweep $script:SweepRoot -Fix -PassThru -Quiet
            (git -C (Join-Path $script:SweepRoot 'gamma') config --local --get remote.origin.url) | Should -Match ([regex]::Escape($script:Token))
            AnyText $r 'is not set' | Should -BeTrue
        }
        It '-Fix needs -Force when the embedded token differs from the env var' {
            $g = Join-Path $script:SweepRoot 'gamma'
            git -C $g remote set-url origin 'https://sgkens:glpat-SOMEONEELSESTOKEN123456@gitlab.com/sgkens/gamma.git'
            $r = gx sweep $script:SweepRoot -Fix -PassThru -Quiet
            (git -C $g config --local --get remote.origin.url) | Should -Match 'SOMEONEELSES'
            AnyText $r 'differs' | Should -BeTrue
            gx sweep $script:SweepRoot -Fix -Force -Quiet
            (git -C $g config --local --get remote.origin.url) | Should -Be 'https://gitlab.com/sgkens/gamma.git'
        }
        It 'takes its folders from the config "roots"' {
            Write-GxConfig @{ roots = @($script:SweepRoot) }
            try { (gx sweep -PassThru -Quiet).Data.sweep.Count | Should -Be 3 } finally { Reset-GxConfig }
        }
    }
    Describe 'log and diff' {
        AfterEach { Reset-GxConfig }

        BeforeEach {
            New-TestRepo ('l-' + [guid]::NewGuid().ToString('N').Substring(0, 6)) -Commit | Out-Null
            Add-Commit 'a.txt' '1' 'feat: alpha thing'
            Add-Commit 'b.txt' '1' 'fix: Beta thing'
            git checkout -q -b side; Add-Commit 's.txt' '1' 'side work'; git checkout -q main
            git merge --no-ff side -m 'Merge side' 2>&1 | Out-Null
        }
        It 'prints commits' {
            $o = gx log -Quiet -NoPager | Out-String
            $o | Should -Match 'alpha thing'
            $o | Should -Match 'Beta thing'
        }
        It 'wraps the full commit subject inside the interactive log panel' {
            Mock _GxUseTuiPanel { $true }
            Mock _GxUseColor { $false }
            $script:GxConfig.Tui.Width = 40
            $subject = ('long-' * 40) + 'log-line-end'
            Add-Commit 'long.txt' 'text' $subject
            $output = @(& { gx log -NoPager -Count 1 } 6>&1)
            $panel = @($output | ForEach-Object { $_.MessageData.ToString() })
            $panel[0] | Should -Match '^╭─ gx log\s+▸\s+main ─+╮$'
            $panel[-1] | Should -Match '^╰─+╯$'
            foreach ($line in $panel) { $line.Length | Should -Be 40 }
            ($panel[1..($panel.Count - 2)] | ForEach-Object { $_.Substring(2, 36) }) -join '' |
                Should -Match ([regex]::Escape($subject))
        }
        It 'preserves native Git log colours in an interactive session' {
            Mock _GxUseTuiPanel { $true }
            Mock _GxUseColor { $true }
            $script:GxConfig.Tui.Gradient.ColorMode = 'TrueColor'
            $output = @(& { gx log -NoPager -Count 1 } 6>&1)
            $commitLine = $output | ForEach-Object { $_.MessageData.ToString() } | Where-Object { $_ -match 'Merge side' }
            $commitLine | Should -Match "$([char]27)\[38;5;$($script:GxConfig.Palette.hash)m"
            $commitLine | Should -Match '│.*Merge side.*│'
        }
        It 'applies the configured subject, author, date, and body colours to an interactive log' {
            Mock _GxUseTuiPanel { $true }
            Mock _GxUseColor { $true }
            Write-GxConfig @{ palette = @{ subject = 75; author = 81; date = 109; body = 245 } }
            $esc = [char]27
            $panel = ((& { gx log -Detail Full -NoPager -Count 1 } 6>&1) | ForEach-Object { $_.MessageData.ToString() }) -join "`n"
            $panel | Should -Match "$esc\[38;5;75mMerge side"
            $panel | Should -Match "$esc\[38;5;81mTest User"
            $panel | Should -Match "$esc\[38;5;109m\d"
            $panel | Should -Match "$esc\[38;5;245m +author"
        }
        It 'streams the full log natively when borders are hidden' {
            Mock _GxUseTuiPanel { $true }
            $script:GxConfig.Tui.ShowBorder = $false
            (gx log -NoPager -Count 1 | Out-String) | Should -Match 'Merge side'
        }
        It 'renders the log directly when Git disables the log pager' {
            Mock _GxUseTuiPanel { $true }
            git config pager.log false
            $panel = ((& { gx log -Count 1 } 6>&1) | ForEach-Object { $_.MessageData.ToString() }) -join "`n"
            $panel | Should -Match '(?m)^│.*Merge side.*│$'
        }
        It 'sends the complete frame through Git paging when enabled' {
            Mock _GxUseTuiPanel { $true }
            $panel = gx log -Count 1 | Out-String
            $panel | Should -Match '(?m)^╭─ gx log'
            $panel | Should -Match '(?m)^│.*Merge side.*│$'
            $panel | Should -Match '(?m)^╰─+╯$'
        }
        It 'preserves full diff lines on the output stream with panels enabled' {
            Mock _GxUseTuiPanel { $true }
            $line = ('diff-' * 40) + 'diff-line-end'
            Add-Content a.txt $line
            $output = @(& { gx diff -NoPager } 6>&1)
            ($output | Where-Object { $_ -is [string] }) -join "`n" | Should -Match ([regex]::Escape("+$line"))
        }
        It '-Grep filters case-insensitively' {
            $o = gx log -Quiet -NoPager -Grep 'beta' | Out-String
            $o | Should -Match 'Beta thing'
            $o | Should -Not -Match 'alpha thing'
        }
        It '-Merges and -NoMerges split the history' {
            (gx log -Quiet -NoPager -Merges | Out-String) | Should -Match 'Merge side'
            (gx log -Quiet -NoPager -NoMerges | Out-String) | Should -Not -Match 'Merge side'
        }
        It '-Me limits to your email, -Author to another' {
            (gx log -Quiet -NoPager -Me | Out-String) | Should -Match 'alpha thing'
            (gx log -Quiet -NoPager -Author 'nobody-at-all' | Out-String) | Should -Not -Match 'alpha thing'
        }
        It '-Branch logs another ref, and rejects an unknown one' {
            (gx log -Quiet -NoPager -Branch side | Out-String) | Should -Match 'side work'
            (gx log -NoPager -Branch nope -PassThru -Quiet).Ok | Should -BeFalse
        }
        It '-Count limits the number of commits' {
            $o = gx log -Quiet -NoPager -Count 1 | Out-String
            ([regex]::Matches($o, 'thing|side work|Merge side|seed')).Count | Should -BeLessOrEqual 2
        }
        It '-Detail Full adds author and committer lines' {
            (gx log -Quiet -NoPager -Detail Full -Count 1 | Out-String) | Should -Match 'committer'
        }
        It 'colours subjects and full body lines using the configured palette' {
            git commit --allow-empty -qm 'feat: coloured subject' -m "First body line`n`nSecond body line"
            Write-GxConfig @{ palette = @{ subject = 121; body = 180 } }
            try {
                Mock _GxUseColor { $true }
                $full = gx log -Quiet -NoPager -Detail Full -Count 1 | Out-String
                $full | Should -Match ([regex]::Escape("$([char]27)[38;5;121mfeat: coloured subject"))
                $full | Should -Match ([regex]::Escape("$([char]27)[38;5;180m"))
                $full | Should -Match '    First body line'
                $full | Should -Match '    Second body line'
                $full | Should -Match 'author'
                $full | Should -Match 'committer'
                $compact = gx log -Quiet -NoPager -Count 1 | Out-String
                $compact | Should -Match 'coloured subject'
                $compact | Should -Not -Match 'First body line'
            } finally { Reset-GxConfig }
        }
        It 'colours commit previews while keeping result rows free of ANSI' {
            New-Linked 'coloured-preview' | Out-Null
            Add-Commit 'preview.txt' '1' 'feat: preview colours'
            Mock _GxUseColor { $true }
            $records = @(gx push -DryRun -PassThru 6>&1)
            $display = ($records | Where-Object { $_ -is [System.Management.Automation.InformationRecord] }) -join "`n"
            $display | Should -Match ([regex]::Escape("$([char]27)[38;5;252mfeat: preview colours"))
            $r = $records | Where-Object { $_.PSObject.Properties.Name -contains 'Ok' } | Select-Object -Last 1
            $r.Ok | Should -BeTrue
            ($r.Rows.Value -join '').Contains([char]27) | Should -BeFalse
        }
        It 'keeps full log bodies plain under NO_COLOR even when Git prefers colour' {
            git commit --allow-empty -qm 'feat: plain subject' -m 'Plain body line'
            git config --local color.ui always
            $full = gx log -Quiet -NoPager -Detail Full -Count 1 | Out-String
            $full | Should -Match 'plain subject'
            $full | Should -Match '    Plain body line'
            $full.Contains([char]27) | Should -BeFalse
        }
        It 'propagates a streamed git failure to the result and exit code' {
            New-TestRepo 'ld-fail' -Commit | Out-Null

            $all = @(gx log -Grep '[' -NoPager -Quiet -PassThru 2>$null)
            $r = $all | Where-Object { $_.PSObject.Properties.Name -contains 'Ok' } | Select-Object -Last 1

            $r.Ok | Should -BeFalse
            $r.ExitCode | Should -Be 1
            $LASTEXITCODE | Should -Be 1
        }
        It 'diff shows working-tree changes and lists untracked files it cannot show' {
            Add-Content a.txt 'changed'; Set-Content untracked.txt 'u'
            $o = gx diff -Quiet -NoPager | Out-String
            $o | Should -Match '\+changed'
            (gx diff -NoPager -PassThru -Quiet | Where-Object { $_ -is [pscustomobject] }).Rows | Where-Object Label -eq 'untracked' | Should -Not -BeNullOrEmpty
        }
        It 'diff -Staged shows only the index' {
            Add-Content a.txt 'staged-change'; git add a.txt; Add-Content b.txt 'unstaged-change'
            $o = gx diff -Quiet -NoPager -Staged | Out-String
            $o | Should -Match 'staged-change'
            $o | Should -Not -Match 'unstaged-change'
        }
        It 'diff -Base a -To b compares two refs tip to tip' {
            git tag t1 HEAD~2
            $o = gx diff -Quiet -NoPager -Base t1 -To HEAD -NameOnly | Out-String
            $o | Should -Match 'b.txt'
            (gx diff -Base t1 -PassThru -Quiet -To nope).Ok | Should -BeFalse
            (gx diff -To HEAD -PassThru -Quiet).Ok | Should -BeFalse
        }
        It 'diff -Word does not error' {
            Add-Content a.txt 'word change'
            { gx diff -Quiet -NoPager -Word | Out-Null } | Should -Not -Throw
        }
    }
    Describe 'diff edge cases' {
        BeforeEach {
            New-TestRepo ('df-' + [guid]::NewGuid().ToString('N').Substring(0, 6)) -Commit | Out-Null
            Add-Commit 'a.txt' 'v1' 'feat: first'; Add-Commit 'b.txt' 'v1' 'fix: second'
        }

        It 'diff -NameOnly with valid refs shows only file names' {
            git tag t0 HEAD~1
            $o = gx diff -NoPager -Quiet -Base t0 -To HEAD -NameOnly | Out-String
            $o | Should -Match 'b.txt'
            $o | Should -Not -Match '\+\+'
        }

        It 'diff -Stat shows insertion/deletion counts' {
            Add-Content a.txt 'changed'
            $o = gx diff -Quiet -NoPager -Stat | Out-String
            $o | Should -Match 'insertion|changed'
        }

        It 'diff -To without -Base fails with a clear message' {
            (gx diff -To HEAD -PassThru -Quiet).Ok | Should -BeFalse
        }
    }
    Describe 'check and doctor' {
        It 'check confirms a reachable remote' {
            New-Linked 'ck-ok' | Out-Null
            gx setup -Quiet
            $r = gx check -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (Row $r 'origin').Value | Should -Match 'reachable'
        }
        It 'check fails for an unreachable remote without hanging on a prompt' {
            New-TestRepo 'ck-bad' -Commit | Out-Null
            git remote add origin 'https://nonexistent.invalid/x/y.git'
            $r = gx check -PassThru -Quiet
            $r.Ok | Should -BeFalse
        }
        It 'doctor reports versions, identity and the token variable, never its value' {
            $r = gx doctor -PassThru -Quiet
            $r.Ok | Should -BeTrue
            HasRow $r 'git' 'ok' | Should -BeTrue
            (Row $r '$env:GITLAB_API_KEY').Value | Should -Match 'set \(\d+ chars\)'
            ($r.Rows.Value -join ' ') | Should -Not -Match ([regex]::Escape($script:Token))
        }
        It 'doctor -Fix sets only unset recommendations' {
            git config --global pull.ff false
            gx doctor -Fix -Quiet
            (git config --global --get pull.ff) | Should -Be 'false'
            (git config --global --get fetch.prune) | Should -Be 'true'
        }
        It 'doctor with an invalid config file reports it' {
            $path = Join-Path $script:Sandbox 'bad2.json'; Set-Content $path '{ nope'
            $env:GX_CONFIG = $path
            try { _GxLoadConfig 3>$null; (Row (gx doctor -PassThru -Quiet) 'gx config').Level | Should -Be 'fail' } finally { Reset-GxConfig }
        }
    }
    Describe 'check edge cases' {
        It 'check warns when the token variable is not set' {
            New-TestRepo 'ck-novar' -Commit | Out-Null
            git remote add origin 'https://gitlab.com/sgkens/ck-novar.git'
            gx setup -Quiet
            $env:GITLAB_API_KEY = $null
            try {
                $r = gx check -PassThru -Quiet
                ($r.Rows | Where-Object { $_.Level -eq 'warn' -and $_.Value -match 'GITLAB_API_KEY' }) | Should -Not -BeNullOrEmpty
            } finally { $env:GITLAB_API_KEY = $script:Token }
        }

        It 'check -Remote targets only the named remote' {
            New-Linked 'ck-named' | Out-Null
            gx setup -Quiet
            $r = gx check -Remote origin -PassThru -Quiet
            $r.Ok | Should -BeTrue
        }

        It 'check reports no remotes when none are configured' {
            New-TestRepo 'ck-none' -Commit | Out-Null
            $r = gx check -PassThru -Quiet
            HasRow $r 'remotes' 'warn' | Should -BeTrue
        }
    }
    Describe '_GxOpenUrl' {
        It 'returns false for a non-http url' {
            _GxOpenUrl 'ftp://example.com' | Should -BeFalse
        }

        It 'returns false for an empty string' {
            _GxOpenUrl '' | Should -BeFalse
        }

        It 'returns false for a bare path' {
            _GxOpenUrl '/tmp/some/path' | Should -BeFalse
        }
    }
}
