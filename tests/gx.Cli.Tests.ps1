#Requires -Version 7.3
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

Describe 'gx.Cli' {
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

    Describe 'scripting surface' {
        It '-PassThru returns Mode, Ok, ExitCode, Rows and Data' {
            New-Linked 'sc1' | Out-Null
            $r = gx status -PassThru -Quiet
            $r.Mode | Should -Be 'Status'
            $r.Ok | Should -BeTrue
            $r.ExitCode | Should -Be 0
            $r.Rows.Count | Should -BeGreaterThan 2
        }
        It '-Quiet prints nothing and still sets the exit code' {
            New-TestRepo 'sc2' | Out-Null
            $o = & { gx commit -Quiet } 6>&1
            $o | Should -BeNullOrEmpty
            $LASTEXITCODE | Should -Be 1
        }
        It '-Json prints parseable JSON and implies -Quiet' {
            New-Linked 'sc3' | Out-Null
            $j = gx status -Json
            $j | Should -Not -Match "$([char]27)\["
            $o = $j | ConvertFrom-Json
            $o.Mode | Should -Be 'Status'
            $o.Ok | Should -BeTrue
        }
        It '-Json uses jq when it is available' {
            New-Linked 'sc-jq' | Out-Null
            Mock _GxFindJq { '/test/jq' }
            Mock _GxInvokeJq {
                param($Path, $Json)
                [pscustomobject]@{ Ok = $true; Text = $Json }
            }
            $o = gx status -Json | ConvertFrom-Json
            $o.Ok | Should -BeTrue
            Should -Invoke _GxFindJq -Exactly 1
            Should -Invoke _GxInvokeJq -Exactly 1 -ParameterFilter { $Path -eq '/test/jq' }
        }
        It '-Json falls back when jq fails' {
            New-Linked 'sc-jq-fail' | Out-Null
            Mock _GxFindJq { '/test/jq' }
            Mock _GxInvokeJq { [pscustomobject]@{ Ok = $false; Text = $null } }
            $o = gx status -Json | ConvertFrom-Json
            $o.Ok | Should -BeTrue
        }
        It '-Json skips jq invocation when it is unavailable' {
            New-Linked 'sc-no-jq' | Out-Null
            Mock _GxFindJq { $null }
            Mock _GxInvokeJq { throw 'must not run' }
            $o = gx status -Json | ConvertFrom-Json
            $o.Ok | Should -BeTrue
            Should -Invoke _GxInvokeJq -Exactly 0
        }
        It 'keeps missing values plain in rows and highlights them for the host' {
            $script:GxRows = [System.Collections.Generic.List[object]]::new()
            $script:GxQuiet = $false
            $script:GxOk = $true
            $script:GxColorOn = $true
            try {
                $hostText = ((& { _GxRow 'warn' 'auth' 'env ($TOKEN) NOT SET in this session' } 6>&1) | ForEach-Object { $_.MessageData.ToString() }) -join "`n"
                $hostText | Should -Match "$([char]27)\[38;5;$($script:GxConfig.Palette.warn)mNOT SET$([char]27)\[0m"
                $script:GxRows[0].Value | Should -Be 'env ($TOKEN) NOT SET in this session'
                $script:GxRows[0].Value | Should -Not -Match "$([char]27)\["
            } finally {
                $script:GxColorOn = $false
                $script:GxQuiet = $false
            }
        }
        It '-Json is refused for log and diff' {
            New-Linked 'sc4' | Out-Null
            $global:LASTEXITCODE = 0
            gx log -Json -Quiet | Out-Null
            $LASTEXITCODE | Should -Be 1
        }
        It 'accepts the mode in any case' {
            New-Linked 'sc5' | Out-Null
            (gx STATUS -PassThru -Quiet).Ok | Should -BeTrue
        }
        It 'never leaks the token in any row of any mode it ran here' {
            New-TestRepo 'sc6' -Commit | Out-Null
            git remote add origin "https://sgkens:$($script:Token)@gitlab.com/sgkens/sc6.git"
            foreach ($m in 'status', 'setup', 'doctor', 'check') {
                $r = & { gx $m -PassThru -Quiet }
                ($r.Rows | ForEach-Object { "$($_.Label) $($_.Value)" }) -join ' ' | Should -Not -Match ([regex]::Escape($script:Token))
            }
        }
    }
    Describe 'tab completion' {
        It 'completes tag names and ignore templates' {
            New-Linked 'tc1' | Out-Null
            git tag -a v1.0.0 -m x; git tag -a v1.1.0 -m y
            (_GxCompleteTags 'v1.1' | ForEach-Object CompletionText) | Should -Contain 'v1.1.0'
            (_GxCompleteTemplates 'no' | ForEach-Object CompletionText) | Should -Contain 'node'
        }
        It 'completes branches' {
            New-Linked 'tc2' | Out-Null
            git branch -q feat/completion
            (_GxCompleteBranches 'feat/c' | ForEach-Object CompletionText) | Should -Contain 'feat/completion'
            (TabExpansion2 -inputScript 'gx rebase feat/c' -cursorColumn 16).CompletionMatches.CompletionText | Should -Contain 'feat/completion'
        }
        It 'completes the mode through the registered completer' {
            $c = TabExpansion2 -inputScript 'gx sw' -cursorColumn 5
            ($c.CompletionMatches | ForEach-Object CompletionText) | Should -Contain 'Switch'
        }
        It 'completes paths with standalone add' {
            New-TestRepo 'add-completion-tab' -Commit | Out-Null
            Set-Content selected.txt 'new'
            (TabExpansion2 -InputScript 'gx add sele' -CursorColumn 11).CompletionMatches.CompletionText |
                Should -Contain 'selected.txt'
        }
        It 'completes script parameters and ValidateSet values without loading gx first' {
            $output = & $script:Pwsh -NoLogo -NoProfile -Command @"
Set-Location '$((Split-Path $script:GxFile -Parent) -replace "'", "''")'
function Complete-Line([string]`$Line) { (TabExpansion2 `$Line `$Line.Length).CompletionMatches.CompletionText -join ',' }
Complete-Line './gx.ps1 -Mo'
Complete-Line './gx.ps1 sw'
Complete-Line './gx.ps1 setup -TokenStorage '
"@
            $output[0] | Should -Match '(^|,)-Mode(,|$)'
            $output[1] | Should -Match '(^|,)Switch(,|$)'
            $output[2] | Should -Match '(^|,)Env(,|$)'
        }
        It 'does not hang on incomplete parameters or double-dash tokens' {
            foreach ($line in @('gx log --', 'gx commit --', 'gx commit -', 'gx -')) {
                $ms = (Measure-Command { [void](TabExpansion2 -inputScript $line -cursorColumn $line.Length) }).TotalMilliseconds
                $ms | Should -BeLessThan 5000 -Because "$line must complete without hanging"
            }
        }
        It 'keeps the script and function parameter surfaces in sync' {
            $tokens = $null
            $errors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:GxFile, [ref]$tokens, [ref]$errors)
            $errors | Should -BeNullOrEmpty
            $functionAst = $ast.Find({
                param($node)
                $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'gx'
            }, $true)

            @($ast.ParamBlock.Parameters.Name.VariablePath.UserPath) |
                Should -Be @($functionAst.Body.ParamBlock.Parameters.Name.VariablePath.UserPath)
            foreach ($parameter in $ast.ParamBlock.Parameters) {
                $name = $parameter.Name.VariablePath.UserPath
                $counterpart = $functionAst.Body.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq $name }
                @($parameter.Attributes | ForEach-Object { $_.Extent.Text -replace '\s', '' }) |
                    Should -Be @($counterpart.Attributes | ForEach-Object { $_.Extent.Text -replace '\s', '' }) -Because "$name must accept the same types and values through both entry points"
            }
        }
        It 'has no duplicate top-level function definitions' {
            $tokens = $null; $errors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:GxFile, [ref]$tokens, [ref]$errors)
            $duplicates = $ast.EndBlock.Statements |
                Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] } |
                Group-Object Name | Where-Object Count -gt 1
            $duplicates | Should -BeNullOrEmpty -Because 'a later function silently replaces an earlier one'
        }
        It 'reuses gx completion for both direct launchers after gx is loaded' {
            foreach ($line in './gx.ps1 sw', './gx sw') {
                $matches = (TabExpansion2 -InputScript $line -CursorColumn $line.Length).CompletionMatches.CompletionText
                $matches | Should -Contain 'Switch'
            }
            foreach ($line in './gx.ps1 setup -Server ', './gx setup -Server ') {
                $matches = (TabExpansion2 -InputScript $line -CursorColumn $line.Length).CompletionMatches.CompletionText
                $matches | Should -Contain 'gitlab.com'
            }
        }
        It 'completes the reported command when gx resolves only to the native launcher' -Skip:$IsWindows {
            $root = (Split-Path $script:GxFile -Parent) -replace "'", "''"
            $output = & $script:Pwsh -NoLogo -NoProfile -Command @"
Set-Location '$root'
. ./gx.ps1
Remove-Item Function:gx
`$null = Get-Command ./gx -CommandType Application -ErrorAction Stop
`$env:PATH = "`$PWD`$([IO.Path]::PathSeparator)`$env:PATH"
foreach (`$prefix in "gx", "./gx", "& './gx'") {
    `$line = "`$prefix commit the commit message -type chore -scope -ad"
    (TabExpansion2 -InputScript `$line -CursorColumn `$line.Length).CompletionMatches.CompletionText -join ','
}
"@
            $LASTEXITCODE | Should -Be 0
            @($output).Count | Should -Be 3
            foreach ($line in $output) { $line -split ',' | Should -Contain '-Add' }
        }
    }
    Describe 'tab completion of parameters' {
        It 'completes parameter names, including after words' {
            (TabExpansion2 -inputScript 'gx -CommandT' -cursorColumn 12).CompletionMatches.CompletionText | Should -Contain '-CommandTrace'
            (TabExpansion2 -inputScript 'gx commit fix the bug -Ty' -cursorColumn 25).CompletionMatches.CompletionText | Should -Contain '-Type'
        }
        It 'offers nothing (not git''s error text) outside a repository' {
            $d = Join-Path $script:Sandbox 'comp-nowhere'; New-Item -ItemType Directory $d -Force | Out-Null; Set-Location $d
            $env:GIT_CEILING_DIRECTORIES = $script:Sandbox
            try {
                foreach ($f in { _GxCompleteBranches '' }, { _GxCompleteRefs '' }, { _GxCompleteTags '' }, { _GxCompleteRemotes '' }, { _GxCompleteFiles '' 'Diff' }, { _GxCompleteScope '' }, { _GxCompleteAuthor '' }) {
                    @(& $f) | Should -BeNullOrEmpty
                }
            } finally { $env:GIT_CEILING_DIRECTORIES = $null }
        }
        It 'completes values for the free-text parameters from the repository' {
            New-TestRepo 'comp-vals' | Out-Null
            git config user.name 'Ann Dev'
            foreach ($m in 'feat(api): a', 'feat(api): b', 'fix(cli): c', 'chore: d') { Set-Content f.txt $m; git add -A; git commit -qm $m }
            git remote add origin 'https://sgkens:x@git.corp.example/team/proj.git'
            $c = { param($s) @((TabExpansion2 -inputScript $s -cursorColumn $s.Length).CompletionMatches.CompletionText) }
            (& $c 'gx commit x -Scope ')[0] | Should -Be 'api'
            (& $c 'gx commit x -Scope ') | Should -Contain 'cli'
            (& $c 'gx log -Author ') | Should -Contain "'Ann Dev'"
            (& $c 'gx log -Since ') | Should -Contain '2.weeks'
            (& $c 'gx setup -Namespace ') | Should -Contain 'team'
            (& $c 'gx setup -Server ') | Should -Contain 'git.corp.example'
            (& $c 'gx setup -Server ') | Should -Contain 'gitlab.com'
            (& $c 'gx setup -User ') | Should -Contain 'sgkens'
            (& $c 'gx init -License ') | Should -Contain 'MIT'
            (& $c 'gx log -Branch m') | Should -Contain 'main'
            (& $c 'gx diff -Base main -To ') | Should -Contain 'main'
            (& $c 'gx commit x -Type f') | Should -Contain 'feat'
        }
        It 'completes token variable NAMES, never values' {
            $env:MY_SERVICE_TOKEN = 'hunter2-secret-value'
            try {
                $s = 'gx setup -TokenVar '
                $m = (TabExpansion2 -inputScript $s -cursorColumn $s.Length).CompletionMatches
                $m.CompletionText | Should -Contain 'MY_SERVICE_TOKEN'
                $m.CompletionText | Should -Contain 'GITLAB_API_KEY'
                (($m | ForEach-Object { $_.CompletionText + ' ' + $_.ToolTip }) -join ' ') | Should -Not -Match 'hunter2|TESTTOKEN'
                ($m | Where-Object CompletionText -eq 'MY_SERVICE_TOKEN').ToolTip | Should -Match 'set in this session'
            } finally { $env:MY_SERVICE_TOKEN = $null }
        }
    }
    Describe 'running the file directly' {
        BeforeAll {
            $script:Run = { param([string[]]$A) & $script:Pwsh -NoLogo -NoProfile -File $script:GxFile @A 2>&1 }
        }
        It './gx.ps1 <args> runs one command, in the current repo' {
            New-Linked 'run1' | Out-Null
            $o = (& $script:Run @('status')) -join "`n"
            $LASTEXITCODE | Should -Be 0
            $o | Should -Match 'gx\s+status'
            $o | Should -Match 'working tree clean'
        }
        It './gx <args> forwards to gx.ps1 and propagates success' -Skip:$IsWindows {
            New-Linked 'run-launcher' | Out-Null
            $o = (& $script:GxLauncher status) -join "`n"
            $LASTEXITCODE | Should -Be 0
            $o | Should -Match 'gx\s+status'
            $o | Should -Match 'working tree clean'
        }
        It 'forwards positional words, named parameters and switches' {
            New-TestRepo 'run2' | Out-Null
            Set-Content a.txt 1
            & $script:Run @('commit', 'fix', 'the', 'parser', 'bug', '-Type', 'fix', '-AddAll') | Out-Null
            $LASTEXITCODE | Should -Be 0
            (git log -1 --format=%s) | Should -Be 'fix: fix the parser bug'
        }
        It 'stages positional paths when the single-file script is executed directly' {
            New-TestRepo 'run-add' | Out-Null
            Set-Content one.txt 'one'
            Set-Content 'two words.txt' 'two'
            & $script:Run @('add', 'one.txt', 'two words.txt', '-Quiet') | Out-Null
            $LASTEXITCODE | Should -Be 0
            @(git diff --cached --name-only) | Should -Be @('one.txt', 'two words.txt')
            (git rev-list --all --count) | Should -Be '0'
        }
        It 'propagates the exit code (0 on success, 1 on failure)' {
            New-TestRepo 'run3' -Commit | Out-Null
            & $script:Run @('status', '-Quiet') | Out-Null;  $LASTEXITCODE | Should -Be 0
            & $script:Run @('commit', '-Quiet') | Out-Null;  $LASTEXITCODE | Should -Be 1
        }
        It 'with no arguments shows the help and how to get the command' {
            $o = (& $script:Run @()) -join "`n"
            $LASTEXITCODE | Should -Be 0
            $o | Should -Match 'personal git QOL'
            $o | Should -Match 'tip: .*defines the gx command'
        }
        It '-Json works through the script' {
            New-Linked 'run4' | Out-Null
            $j = (& $script:Run @('status', '-Json')) -join "`n" | ConvertFrom-Json
            $j.Mode | Should -Be 'Status'
            $j.Ok | Should -BeTrue
        }
        It 'accepts config -Reload through the script' {
            try {
                Write-GxConfig @{ branch = 'audit-branch'; originType = 'github' }
                $j = (& $script:Run @('config', '-Reload', '-Json')) -join "`n" | ConvertFrom-Json
                $LASTEXITCODE | Should -Be 0
                $j.Data.config.Loaded | Should -BeTrue
                $j.Data.config.Branch | Should -Be 'audit-branch'
                $j.Data.config.OriginType | Should -Be 'github'
            } finally { Reset-GxConfig }
        }
        It 'dot-sourcing defines the command and neither runs anything nor exits the host' {
            $o = & $script:Pwsh -NoLogo -NoProfile -Command ". '$($script:GxFile)'; 'defined=' + [bool](Get-Command gx -ErrorAction SilentlyContinue); 'still-alive'" 2>&1
            ($o -join ' ') | Should -Match 'defined=True'
            ($o -join ' ') | Should -Match 'still-alive'
        }
        It 'the gx command is a real advanced function (common parameters work)' {
            $c = Get-Command gx
            $c.CmdletBinding | Should -BeTrue
            $c.Parameters.Keys | Should -Contain 'Verbose'
            $c.Parameters.Keys | Should -Contain 'ErrorAction'
        }
    }
    Describe 'ShellDock Git integration' {
        It 'preserves commit failures, stderr and trace data without adding JSON noise' {
            New-TestRepo 'dock-hook' -Commit | Out-Null
            Set-Content file.txt 'pending'
            $hook = Join-Path (Get-Location).Path '.git/hooks/pre-commit'
            [IO.File]::WriteAllText($hook, "#!/bin/sh`necho hook-refused >&2`nexit 1`n", [Text.UTF8Encoding]::new($false))
            if (-not $IsWindows) { [IO.File]::SetUnixFileMode($hook, [IO.UnixFileMode]::UserRead -bor [IO.UnixFileMode]::UserWrite -bor [IO.UnixFileMode]::UserExecute) }
            $json = gx commit -Message 'chore: hook failure' -AddAll -Json -CommandTrace
            $r = $json | ConvertFrom-Json
            $r.Ok | Should -BeFalse
            @($r.Rows | Where-Object { $_.Value -eq 'hook-refused' }).Count | Should -Be 1
            $commitTrace = @($r.Data.trace | Where-Object { $_.Command -like 'git commit *' })
            $commitTrace.Count | Should -Be 1
            $commitTrace[0].ExitCode | Should -Be 1
            (git log -1 --format=%s) | Should -Be 'chore: seed'
        }
    }
    Describe 'module packaging' {
        It 'has a valid manifest whose version matches the runtime version' {
            $manifest = Join-Path (Split-Path $PSScriptRoot -Parent) 'gx.psd1'
            $data = Test-ModuleManifest $manifest

            $data.Version.ToString() | Should -Be $script:GxVersion
            $data.PrivateData.PSData.Prerelease | Should -Be $script:GxPrerelease
            $data.ExportedFunctions.Keys | Should -Contain 'gx'
        }
        It 'imports gx without exporting private helper functions' {
            $manifest = Join-Path (Split-Path $PSScriptRoot -Parent) 'gx.psd1'
            $output = & $script:Pwsh -NoLogo -NoProfile -Command "Import-Module '$manifest' -Force; 'gx=' + [bool](Get-Command gx -ErrorAction SilentlyContinue); 'helper=' + [bool](Get-Command _GxGit -ErrorAction SilentlyContinue); 'completion=' + ((TabExpansion2 -inputScript 'gx sw' -cursorColumn 5).CompletionMatches.CompletionText -join ',')" 2>&1

            ($output -join ' ') | Should -Match 'gx=True'
            ($output -join ' ') | Should -Match 'helper=False'
            ($output -join ' ') | Should -Match 'completion=.*Switch'
        }
    }
    Describe 'debug command writer' {
        It 'prints commands before streamed output and records them separately from trace' {
            New-Linked 'debug-order' | Out-Null
            Add-Commit 'debug.txt' 'next' 'debug commit'
            $screen = (& { gx push -Debug -CommandTrace } 6>&1 | ForEach-Object { $_.MessageData.ToString() }) -join "`n"
            $screen.IndexOf('[debug] git push') | Should -BeGreaterOrEqual 0
            $screen.IndexOf('[debug] git push') | Should -BeLessThan $screen.IndexOf('To /')
            $screen | Should -Match '\[trace\]'
            $script:GxDebug | Should -BeFalse
            $script:GxInvocationActive | Should -BeFalse
        }

        It 'masks secrets, quotes arguments and reports dry-run commands without polluting JSON' {
            New-TestRepo 'debug-masking' -Commit | Out-Null
            git remote add origin 'https://gitlab.com/sgkens/debug-masking.git'
            $output = gx setup -TokenStorage Url -Debug -DryRun -Json
            $output | Should -Not -Match ([regex]::Escape($script:Token))
            $r = $output | ConvertFrom-Json
            $r.Ok | Should -BeTrue
            @($r.Data.debug | Where-Object Planned).Count | Should -BeGreaterThan 0
            ($r.Data.debug.Command -join ' ') | Should -Match 'set-url origin https://sgkens:\*\*\*\*@'
            (_GxFormatCommand @('commit', '-m', "it's a test")) | Should -Be "git commit -m 'it''s a test'"
            (gx status -PassThru -Quiet).Data.ContainsKey('debug') | Should -BeFalse
        }

        It 'includes semver Git reads and native log commands' {
            New-TestRepo 'debug-semver' -Commit | Out-Null
            git tag v1.0.0
            $r = gx semver -Debug -PassThru -Quiet
            ($r.Data.debug.Command -join ' ') | Should -Match 'git describe'
            ($r.Data.debug.Command -join ' ') | Should -Match 'git log'
            Mock _GxGitLive { _GxDebugCommand $ArgList }
            $r = gx log -Debug -PassThru -Quiet -NoPager
            ($r.Data.debug.Command -join ' ') | Should -Match 'git --no-pager log'
        }

        It 'resets debug state after exceptions and supports Debug false' {
            New-TestRepo 'debug-state' -Commit | Out-Null
            (gx status -Debug:$false -PassThru -Quiet).Data.ContainsKey('debug') | Should -BeFalse
            Mock _GxStatus { throw 'test failure' }
            { gx status -Debug -Quiet } | Should -Throw '*test failure*'
            $script:GxDebug | Should -BeFalse
            $script:GxInvocationActive | Should -BeFalse
        }
    }
    Describe 'command trace (-CommandTrace)' {
        It 'is off by default: no trace data, and the switch does not stay on afterwards' {
            New-Linked 'ct-off' | Out-Null
            $r = gx status -PassThru -Quiet
            $r.Data.ContainsKey('trace') | Should -BeFalse
            $script:GxTrace | Should -BeFalse
        }
        It 'records every git command with sequence, kind, exit code, timing, directory and time' {
            New-Linked 'ct-basic' | Out-Null
            $r = gx status -CommandTrace -Quiet -PassThru
            $t = @($r.Data.trace)
            $t.Count | Should -BeGreaterThan 5
            ($t | ForEach-Object Seq) | Should -Be (1..$t.Count)
            $t[0].Command | Should -Match '^git '
            ($t | Where-Object Kind -notin 'read', 'write', 'live', 'dry') | Should -BeNullOrEmpty
            $t | ForEach-Object { $_.Ms | Should -BeGreaterOrEqual 0; $_.Dir | Should -Not -BeNullOrEmpty; { [datetime]$_.Time } | Should -Not -Throw }
            ($t | Where-Object { $_.Command -match 'status --porcelain=v2' }) | Should -Not -BeNullOrEmpty
        }
        It 'distinguishes reads from writes, and shows the exit code (a non-zero read is normal, not a failure)' {
            New-TestRepo 'ct-kinds' -Commit | Out-Null
            git remote add origin 'https://gitlab.com/sgkens/ct-kinds.git'
            $t = @((gx setup -CommandTrace -Quiet -PassThru).Data.trace)
            ($t | Where-Object { $_.Kind -eq 'write' -and $_.Command -match 'credential' }) | Should -Not -BeNullOrEmpty
            ($t | Where-Object { $_.Kind -eq 'read' -and $_.ExitCode -eq 1 -and $_.Command -match 'get-all' }) | Should -Not -BeNullOrEmpty
        }
        It 'under -DryRun the writes are listed as not executed, and nothing changes' {
            New-TestRepo 'ct-dry' | Out-Null
            Set-Content a.txt 1
            $t = @((gx commit wip -AddAll -DryRun -CommandTrace -Quiet -PassThru).Data.trace)
            $d = @($t | Where-Object Kind -eq 'dry')
            $d.Count | Should -BeGreaterOrEqual 2
            $d | ForEach-Object { $_.Executed | Should -BeFalse; $_.ExitCode | Should -BeNullOrEmpty }
            ($d.Command -join ' ') | Should -Match 'commit -m wip'
            git rev-parse --verify -q HEAD 2>$null | Should -BeNullOrEmpty
        }
        It 'captures the commands of a real write (commit, push)' {
            New-Linked 'ct-write' | Out-Null
            Set-Content a.txt 1
            $t = @((gx commit add a -AddAll -Push -CommandTrace -Quiet -PassThru).Data.trace)
            ($t | Where-Object { $_.Kind -eq 'write' -and $_.Command -match 'commit' }) | Should -Not -BeNullOrEmpty
            ($t | Where-Object { $_.Kind -eq 'write' -and $_.Command -match '^git push' -and $_.ExitCode -eq 0 }) | Should -Not -BeNullOrEmpty
        }
        It 'includes commands that stream straight to the terminal (log, diff) as live' {
            New-Linked 'ct-live' | Out-Null
            $r = gx log -Quiet -NoPager -CommandTrace -PassThru
            $t = @(($r | Where-Object { $_ -is [pscustomobject] -and $_.PSObject.Properties.Name -contains 'Data' }).Data.trace)
            ($t | Where-Object { $_.Kind -eq 'live' -and $_.Command -match '^git .*log' }) | Should -Not -BeNullOrEmpty
        }
        It 'prints the trace on screen with a summary, unless -Quiet' {
            New-Linked 'ct-screen' | Out-Null
            $o = (& { gx status -CommandTrace } 6>&1 | ForEach-Object { $_.MessageData.ToString() }) -join "`n"
            $o | Should -Match '\[trace\] #01 read\s+exit 0'
            $o | Should -Match '\[trace\] \d+ git command\(s\): \d+ read, \d+ write'
            $q = (& { gx status -CommandTrace -Quiet } 6>&1 | ForEach-Object { $_.MessageData.ToString() }) -join "`n"
            $q | Should -BeNullOrEmpty
        }
        It 'never shows a token: masked on screen, in the result and in the log file' {
            $log = Join-Path $script:Sandbox 'trace-secret.log'
            $env:GX_TRACE_LOG = $log
            try {
                New-TestRepo 'ct-secret' -Commit | Out-Null
                git remote add origin 'https://gitlab.com/sgkens/ct-secret.git'
                $screen = (& { gx setup -TokenStorage Url -CommandTrace } 6>&1 | ForEach-Object { $_.MessageData.ToString() }) -join "`n"
                (git config --local --get remote.origin.url) | Should -Match ([regex]::Escape($script:Token))   # the token really is in the URL now
                $r = gx status -CommandTrace -Quiet -PassThru
                $screen | Should -Not -Match ([regex]::Escape($script:Token))
                ($r.Data.trace | ConvertTo-Json -Depth 5) | Should -Not -Match ([regex]::Escape($script:Token))
                (Get-Content $log -Raw) | Should -Not -Match ([regex]::Escape($script:Token))
                $screen | Should -Match 'set-url origin https://sgkens:\*\*\*\*@'
            } finally { $env:GX_TRACE_LOG = $null }
        }
        It 'writes to the log file from $env:GX_TRACE_LOG or the config "traceLog", only when tracing' {
            $log = Join-Path $script:Sandbox 'trace-env.log'
            New-Linked 'ct-log' | Out-Null
            $env:GX_TRACE_LOG = $log
            try {
                gx status -Quiet
                Test-Path $log | Should -BeFalse
                gx status -CommandTrace -Quiet
                $lines = @(Get-Content $log)
                $lines.Count | Should -BeGreaterThan 3
                $lines[0] | Should -Match 'gx status\s+\[read\] exit=0 \d+ms\s+git '
            } finally { $env:GX_TRACE_LOG = $null }
            $log2 = Join-Path $script:Sandbox 'trace-cfg.log'
            Write-GxConfig @{ traceLog = $log2 }
            try {
                gx status -CommandTrace -Quiet
                (Get-Content $log2).Count | Should -BeGreaterThan 3
                (gx config -PassThru -Quiet).Rows | Where-Object Label -eq 'trace log' | ForEach-Object Value | Should -Match 'trace-cfg.log'
            } finally { Reset-GxConfig }
        }
        It 'reports a trace log write failure in result data' {
            New-Linked 'ct-log-fail' | Out-Null
            $env:GX_TRACE_LOG = Join-Path $script:Sandbox 'missing-parent/trace.log'
            try {
                $r = gx status -CommandTrace -Quiet -PassThru
                $r.Ok | Should -BeTrue
                $r.Data.traceLogError | Should -Not -BeNullOrEmpty
            } finally { $env:GX_TRACE_LOG = $null }
        }
        It 'a later run appends to the log rather than replacing it' {
            $log = Join-Path $script:Sandbox 'trace-append.log'
            $env:GX_TRACE_LOG = $log
            try {
                New-Linked 'ct-append' | Out-Null
                gx status -CommandTrace -Quiet; $n1 = @(Get-Content $log).Count
                gx branch -CommandTrace -Quiet; $n2 = @(Get-Content $log).Count
                $n2 | Should -BeGreaterThan $n1
                (Get-Content $log -Raw) | Should -Match 'gx branch'
            } finally { $env:GX_TRACE_LOG = $null }
        }
        It 'also notes gx actions that are not git, such as writing files, and does not record credential output' {
            New-TestRepo 'ct-file' -Commit | Out-Null
            $t = @((gx ignore node -CommandTrace -Quiet -PassThru).Data.trace)
            ($t | Where-Object { $_.Kind -eq 'file' -and $_.Command -match '^write .*\.gitignore' }) | Should -Not -BeNullOrEmpty
            ($t | Where-Object Kind -eq 'file').ExitCode | Should -BeNullOrEmpty
            gx setup -Name ct-file -Quiet
            $d = @((gx doctor -CommandTrace -Quiet -PassThru).Data.trace)
            ($d | Where-Object { $_.Command -match 'credential fill' -and $_.Command -match 'not recorded' }) | Should -Not -BeNullOrEmpty
            ($d | ConvertTo-Json -Depth 5) | Should -Not -Match ([regex]::Escape($script:Token))
        }
        It 'shows the folder when sweep runs git in other repositories' {
            $root = Join-Path $script:Sandbox 'ct-sweep'; New-Item -ItemType Directory "$root/one" -Force | Out-Null
            Set-Location "$root/one"; git init -q -b main; Set-Location $script:Sandbox
            $t = @((gx sweep $root -CommandTrace -Quiet -PassThru).Data.trace)
            ($t | Where-Object { $_.Dir -like '*ct-sweep*one' }) | Should -Not -BeNullOrEmpty
        }
        It 'is included in -Json output' {
            New-Linked 'ct-json' | Out-Null
            $j = gx status -CommandTrace -Json | ConvertFrom-Json
            @($j.Data.trace).Count | Should -BeGreaterThan 3
            $j.Data.trace[0].Command | Should -Match '^git '
        }
        It 'never stays on, even when the action throws or fails (tab completion shares the same git wrapper)' {
            New-TestRepo 'ct-reset' | Out-Null
            (gx commit -CommandTrace -Quiet -PassThru).Ok | Should -BeFalse
            $script:GxTrace | Should -BeFalse
            function _GxStatus { throw 'boom' }
            { gx status -CommandTrace -Quiet } | Should -Throw
            $script:GxTrace | Should -BeFalse
        }
        It 'a completer run after a traced action prints and records nothing' {
            New-Linked 'ct-comp' | Out-Null
            gx status -CommandTrace -Quiet
            $o = (& { _GxCompleteBranches 'm' } 6>&1 | ForEach-Object { "$_" }) -join ' '
            $o | Should -Not -Match 'trace'
        }
        It 'is documented (help lists it, and the common options include it)' {
            ($script:GxCommon | ForEach-Object { $_[0] }) | Should -Contain '-CommandTrace'
            $h = (& { _GxHelp } 6>&1 | ForEach-Object { $_.MessageData.ToString() }) -join "`n"
            $h | Should -Match '-CommandTrace'
            $h | Should -Match 'GX_TRACE_LOG'
            (Get-Command gx).Parameters.ContainsKey('CommandTrace') | Should -BeTrue
        }
    }
}
