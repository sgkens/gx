#Requires -Version 7.3
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

Describe 'gx.Core' {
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

    Describe 'URL parsing' {
        It 'parses <Name>' -ForEach @(
            @{ Name = 'https url';            Url = 'https://gitlab.com/sgkens/helm-core.git';        Server = 'gitlab.com';     Ns = 'sgkens';       Repo = 'helm-core'; Token = $false }
            @{ Name = 'without .git';         Url = 'https://gitlab.com/sgkens/helm-core';            Server = 'gitlab.com';     Ns = 'sgkens';       Repo = 'helm-core'; Token = $false }
            @{ Name = 'trailing slash';       Url = 'https://gitlab.com/sgkens/helm-core.git/';       Server = 'gitlab.com';     Ns = 'sgkens';       Repo = 'helm-core'; Token = $false }
            @{ Name = 'nested subgroups';     Url = 'https://gitlab.com/grp/sub/deep/tool.git';       Server = 'gitlab.com';     Ns = 'grp/sub/deep'; Repo = 'tool';      Token = $false }
            @{ Name = 'a port';               Url = 'https://git.example.org:8443/a/b.git';           Server = 'git.example.org:8443'; Ns = 'a';      Repo = 'b';         Token = $false }
            @{ Name = 'user only';            Url = 'https://sgkens@gitlab.com/sgkens/x.git';         Server = 'gitlab.com';     Ns = 'sgkens';       Repo = 'x';         Token = $false }
            @{ Name = 'an embedded token';    Url = 'https://sgkens:glpat-abc123@gitlab.com/sgkens/x.git'; Server = 'gitlab.com'; Ns = 'sgkens';       Repo = 'x';         Token = $true }
            @{ Name = 'scp-style ssh';        Url = 'git@github.com:someone/tool.git';                Server = 'github.com';     Ns = 'someone';      Repo = 'tool';      Token = $false }
            @{ Name = 'ssh:// with a port';   Url = 'ssh://git@host.example:2222/ns/repo.git';        Server = 'host.example';   Ns = 'ns';           Repo = 'repo';      Token = $false }
        ) {
            $p = _GxParseUrl $Url
            $p.Server   | Should -Be $Server
            $p.Namespace | Should -Be $Ns
            $p.Repo     | Should -Be $Repo
            $p.HasToken | Should -Be $Token
        }
        It 'returns the https equivalent as Clean for an ssh url' {
            (_GxParseUrl 'git@github.com:someone/tool.git').Clean | Should -Be 'https://github.com/someone/tool.git'
        }
        It 'url-decodes the embedded token' {
            (_GxParseUrl 'https://u:a%2Fb%40c@gitlab.com/n/r.git').Token | Should -Be 'a/b@c'
        }
        It 'does not mistake a local path for a remote' {
            _GxParseUrl 'C:\repos\thing' | Should -BeNullOrEmpty
            _GxParseUrl '/tmp/some/bare.git' | Should -BeNullOrEmpty
            _GxParseUrl '' | Should -BeNullOrEmpty
        }
    }
    Describe 'Masking' {
        It 'masks a token embedded in a url' {
            $script:GxSecrets = @()
            _GxMask 'origin https://sgkens:glpat-abcdef@gitlab.com/x.git ok' | Should -Be 'origin https://sgkens:****@gitlab.com/x.git ok'
        }
        It 'masks the literal value of a known secret anywhere in a string' {
            $script:GxSecrets = @('super-secret-value')
            _GxMask 'the value is super-secret-value, really' | Should -Be 'the value is ****, really'
            $script:GxSecrets = @()
        }
        It 'leaves short strings alone (avoids masking common words)' {
            $script:GxSecrets = @('abc')
            _GxMask 'abc def' | Should -Be 'abc def'
            $script:GxSecrets = @()
        }
    }
    Describe 'Failure translation' {
        It '<Op>/<Type>: <Case>' -ForEach @(
            @{ Op = 'push';  Type = 'gitlab'; Case = 'auth';        Text = "remote: HTTP Basic: Access denied`nfatal: Authentication failed for 'https://x'"; Want = 'authentication failed' }
            @{ Op = 'push';  Type = 'github'; Case = 'not found';   Text = "remote: Repository not found.`nfatal: repository 'https://github.com/x/y.git/' not found"; Want = 'no push-to-create' }
            @{ Op = 'push';  Type = 'gitlab'; Case = 'not found';   Text = "remote: The project you were looking for could not be found or you don't have permission"; Want = 'push-to-create needs permission' }
            @{ Op = 'clone'; Type = 'gitlab'; Case = 'not found';   Text = "fatal: repository 'https://gitlab.com/x/y.git/' not found"; Want = 'check the name/namespace' }
            @{ Op = 'check'; Type = 'gitlab'; Case = 'not found';   Text = "fatal: repository 'https://gitlab.com/x/y.git/' not found"; Want = 'first .gx push. can create it' }
            @{ Op = 'check'; Type = 'github'; Case = 'not found';   Text = "fatal: repository 'https://github.com/x/y.git/' not found"; Want = 'web UI' }
            @{ Op = 'push';  Type = 'gitlab'; Case = 'permission';  Text = 'remote: GitLab: You are not allowed to push code to protected branches on this project.'; Want = 'permission denied' }
            @{ Op = 'push';  Type = 'gitlab'; Case = 'rejected';    Text = "! [rejected]        main -> main (non-fast-forward)"; Want = 'rejected' }
            @{ Op = 'push';  Type = 'gitlab'; Case = 'network';     Text = "fatal: unable to access 'https://gitlab.com/': Could not resolve host: gitlab.com"; Want = 'cannot reach the server' }
        ) {
            _GxExplainGit $Text $Type 'GITLAB_API_KEY' 'sgkens' $Op | Should -Match $Want
        }
        It 'returns nothing for an unrecognised message so the raw output is shown' {
            _GxExplainGit 'something unexpected' 'gitlab' 'X' 'ns' 'push' | Should -BeNullOrEmpty
        }
        It 'finds the merge/pull request link in GitLab and GitHub push output' {
            _GxFindPushLink @('remote: ', 'remote: To create a merge request for feat, visit:', 'remote:   https://gitlab.com/n/r/-/merge_requests/new?x=1') | Should -Be 'https://gitlab.com/n/r/-/merge_requests/new?x=1'
            _GxFindPushLink @("remote: Create a pull request for 'feat' on GitHub by visiting:", 'remote:      https://github.com/n/r/pull/new/feat') | Should -Be 'https://github.com/n/r/pull/new/feat'
            _GxFindPushLink @('Everything up-to-date') | Should -BeNullOrEmpty
        }
    }
    Describe 'Config file' {
        AfterEach { Reset-GxConfig }

        It 'starts from defaults when there is no file' {
            Reset-GxConfig
            $script:GxConfigState.Loaded | Should -BeFalse
            $script:GxConfig.Branch | Should -Be 'main'
        }
        It 'overlays values from the file' {
            Write-GxConfig @{ user = 'someone'; branch = 'trunk'; logCount = 7; commitTypesAdd = @('hotfix') }
            $script:GxConfig.User | Should -Be 'someone'
            $script:GxConfig.Branch | Should -Be 'trunk'
            $script:GxConfig.LogCount | Should -Be 7
            $script:GxConfig.CommitTypes | Should -Contain 'hotfix'
            $script:GxConfig.CommitTypes | Should -Contain 'feat'
        }
        It 'uses originType from the config for new remotes and accepts explicit overrides' {
            Write-GxConfig @{ originType = 'github' }
            $script:GxConfig.OriginType | Should -Be 'github'
            New-TestRepo 'config-provider' -Commit | Out-Null
            (gx setup -TokenStorage Manager -PassThru -Quiet).Ok | Should -BeTrue
            (git config --local --get remote.origin.url) | Should -Be 'https://github.com/sgkens/config-provider.git'
            New-TestRepo 'config-provider-override' -Commit | Out-Null
            (gx setup -OriginType gitlab -TokenStorage Manager -PassThru -Quiet).Ok | Should -BeTrue
            (git config --local --get remote.origin.url) | Should -Be 'https://gitlab.com/sgkens/config-provider-override.git'
        }
        It 'keeps the existing host when originType is only a default' {
            Write-GxConfig @{ originType = 'github' }
            New-TestRepo 'config-existing' -Commit | Out-Null
            git remote add origin 'https://gitlab.com/sgkens/config-existing.git'
            (gx setup -TokenStorage Manager -PassThru -Quiet).Ok | Should -BeTrue
            (git config --local --get remote.origin.url) | Should -Be 'https://gitlab.com/sgkens/config-existing.git'
        }
        It 'reports invalid originType values and retains the default' {
            Write-GxConfig @{ originType = 'invalid' }
            $script:GxConfig.OriginType | Should -Be (_GxDefaultConfig).OriginType
            $script:GxConfigState.Notes -join ' ' | Should -Match 'originType must be'
        }
        It 'reloads edited configuration in the existing session' {
            Write-GxConfig @{ originType = 'gitlab'; logCount = 7 }
            @{ originType = 'github'; logCount = 3 } | ConvertTo-Json | Set-Content -LiteralPath $env:GX_CONFIG
            $script:GxConfig.OriginType | Should -Be 'gitlab'
            $r = gx config -Reload -PassThru -Quiet
            $r.Ok | Should -BeTrue
            $r.Data.config.OriginType | Should -Be 'github'
            $script:GxConfig.LogCount | Should -Be 3
            $r.Data.config.Loaded | Should -BeTrue
        }
        It 'uses an edited provider token variable over the old repo helper on the next setup' {
            $env:GX_TEST_OLD_TOKEN = 'old-placeholder'
            $env:GX_TEST_NEW_TOKEN = 'new-placeholder'
            try {
                Write-GxConfig @{ originType = 'github'; providers = @{ github = @{ tokenVar = 'GX_TEST_OLD_TOKEN' } } }
                New-TestRepo 'token-config-refresh' -Commit | Out-Null
                (gx setup -PassThru -Quiet).Ok | Should -BeTrue
                (_GxHelperVar 'github.com') | Should -Be 'GX_TEST_OLD_TOKEN'

                @{ originType = 'github'; providers = @{ github = @{ tokenVar = 'GX_TEST_NEW_TOKEN' } } } |
                    ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $env:GX_CONFIG
                (gx setup -DryRun -PassThru -Quiet).Ok | Should -BeTrue
                (_GxHelperVar 'github.com') | Should -Be 'GX_TEST_OLD_TOKEN'
                (gx setup -PassThru -Quiet).Ok | Should -BeTrue
                (_GxHelperVar 'github.com') | Should -Be 'GX_TEST_NEW_TOKEN'

                $before = Get-Content -LiteralPath $env:GX_CONFIG -Raw
                (gx setup -TokenVar GX_TEST_OLD_TOKEN -PassThru -Quiet).Ok | Should -BeTrue
                (_GxHelperVar 'github.com') | Should -Be 'GX_TEST_OLD_TOKEN'
                (gx config -TokenVar GX_TEST_OLD_TOKEN -PassThru -Quiet).Ok | Should -BeFalse
                (Get-Content -LiteralPath $env:GX_CONFIG -Raw) | Should -BeExactly $before
            } finally {
                $env:GX_TEST_OLD_TOKEN = $null
                $env:GX_TEST_NEW_TOKEN = $null
            }
        }
        It 'accepts a sh helper preference and rejects invalid settings' {
            Write-GxConfig @{ tokenHelperShell = 'Sh' }
            $script:GxConfig.TokenHelperShell | Should -Be 'Sh'
            $script:GxConfigState.Unknown | Should -BeNullOrEmpty
            Write-GxConfig @{ tokenHelperShell = 'bash' }
            $script:GxConfig.TokenHelperShell | Should -Be 'PowerShell'
            $script:GxConfigState.Notes -join ' ' | Should -Match 'tokenHelperShell'
        }
        It 'merges partial TUI settings over safe defaults' {
            Write-GxConfig @{ tui = @{ borderStyle = 'Double'; padding = 2; titleAlign = 'Center'; gradient = @{ mode = 'PerToken'; start = @(10, 20, 30) } } }
            $script:GxConfig.Tui.BorderStyle | Should -Be 'Double'
            $script:GxConfig.Tui.ShowBorder | Should -BeTrue
            $script:GxConfig.Tui.Padding | Should -Be 2
            $script:GxConfig.Tui.TitleAlign | Should -Be 'Center'
            $script:GxConfig.Tui.Gradient.Mode | Should -Be 'PerToken'
            $script:GxConfig.Tui.Gradient.Steps | Should -Be 4
            $script:GxConfig.Tui.Gradient.Start | Should -Be @(10, 20, 30)
            $script:GxConfig.Tui.Gradient.End | Should -Be @(255, 0, 150)
        }
        It 'disables borders through the JSON config' {
            Write-GxConfig @{ tui = @{ showBorder = $false } }
            $config = gx config -Quiet -PassThru
            $config.Data.config.Tui.Enabled | Should -BeTrue
            $config.Data.config.Tui.ShowBorder | Should -BeFalse
        }
        It 'accepts <Steps> gradient steps from JSON' -ForEach @(@{ Steps = 2 }, @{ Steps = 6 }) {
            Write-GxConfig @{ tui = @{ gradient = @{ steps = $Steps } } }
            (gx config -Quiet -PassThru).Data.config.Tui.Gradient.Steps | Should -Be $Steps
        }
        It 'keeps the default when gradient.steps is <Steps>' -ForEach @(
            @{ Steps = 1 }, @{ Steps = 7 }, @{ Steps = 3.5 }, @{ Steps = $null }
        ) {
            Write-GxConfig @{ tui = @{ gradient = @{ steps = $Steps } } }
            $script:GxConfig.Tui.Gradient.Steps | Should -Be 4
            $script:GxConfigState.Notes | Should -Contain 'tui.gradient.steps must be an integer from 2 to 6'
        }
        It 'retains TUI defaults and reports invalid or unknown nested settings' {
            Write-GxConfig @{ tui = @{ borderStyle = 'Glow'; showBorder = 'false'; padding = 99; borderRole = 'missing'; extra = 1; gradient = @{ colorMode = 'Ansi16'; start = @(999, 0); extra = 1 } } }
            $script:GxConfig.Tui.BorderStyle | Should -Be 'Rounded'
            $script:GxConfig.Tui.ShowBorder | Should -BeTrue
            $script:GxConfig.Tui.Padding | Should -Be 1
            $script:GxConfig.Tui.BorderRole | Should -Be 'dim'
            $script:GxConfig.Tui.Gradient.ColorMode | Should -Be 'Auto'
            $script:GxConfig.Tui.Gradient.Start | Should -Be @(0, 150, 255)
            $notes = $script:GxConfigState.Notes -join ' '
            $notes | Should -Match 'tui\.borderStyle'
            $notes | Should -Match 'tui\.showBorder'
            $notes | Should -Match 'tui\.gradient\.start'
            $notes | Should -Match 'tui\.extra'
        }
        It 'maps self-hosted hosts to a provider type' {
            Write-GxConfig @{ hosts = @{ 'git.corp.example' = 'gitlab'; 'code.example' = 'gitea' } }
            _GxInferType 'git.corp.example' 'custom' | Should -Be 'gitlab'
            _GxInferType 'code.example' 'custom' | Should -Be 'gitea'
            _GxInferType 'github.com' 'custom' | Should -Be 'github'
            _GxInferType 'unknown.example' 'custom' | Should -Be 'custom'
        }
        It 'ignores an invalid host mapping and says so' {
            Write-GxConfig @{ hosts = @{ 'x.example' = 'bitbucket' } }
            $script:GxConfigState.Notes -join ' ' | Should -Match 'bitbucket'
            _GxInferType 'x.example' 'custom' | Should -Be 'custom'
        }
        It 'reads identities and guard settings' {
            Write-GxConfig @{ identity = @{ name = 'A B'; email = 'a@b.c' }; identities = @{ 'github.com' = @{ name = 'Gh'; email = 'g@h.i' } }
                              guard = @{ maxFileMB = 1; allowPaths = @('tests/fixtures/*'); extraContentPatterns = @(@{ name = 'corp'; re = 'corp_[a-z]{8}' }) } }
            (_GxIdentityFor 'gitlab.com').Name | Should -Be 'A B'
            (_GxIdentityFor 'github.com').Email | Should -Be 'g@h.i'
            $script:GxConfig.Guard.MaxFileMB | Should -Be 1
            $script:GxConfig.Guard.AllowPaths | Should -Contain 'tests/fixtures/*'
            ($script:GxConfig.Guard.ContentPatterns | Where-Object Name -eq 'corp') | Should -Not -BeNullOrEmpty
        }
        It 'rejects a bad regex without breaking the rest' {
            Write-GxConfig @{ user = 'ok'; guard = @{ extraContentPatterns = @(@{ name = 'bad'; re = '([unclosed' }) } }
            $script:GxConfig.User | Should -Be 'ok'
            $script:GxConfigState.Notes -join ' ' | Should -Match 'bad regex'
        }
        It 'reports unknown keys' {
            Write-GxConfig @{ user = 'x'; usre = 'typo' }
            $script:GxConfigState.Unknown | Should -Contain 'usre'
        }
        It 'reloads edited palette settings and understands the pallete spelling' {
            Write-GxConfig @{ palette = @{ label = 20 } }
            '{"pallete":{"label":42,"subject":75,"body":245,"author":81,"date":109,"modified":214,"untracked":244}}' |
                Set-Content -LiteralPath $env:GX_CONFIG
            gx config -Quiet | Out-Null
            $script:GxConfig.Palette.label | Should -Be 20
            $state = gx config reload -Quiet -PassThru
            $state.Data.config.Loaded | Should -BeTrue
            $state.Data.config.Unknown | Should -BeNullOrEmpty
            $script:GxConfigState.Notes | Should -BeNullOrEmpty
            $script:GxConfig.Palette.label | Should -Be 42
            $script:GxConfig.Palette.subject | Should -Be 75
            $script:GxConfig.Palette.untracked | Should -Be 244
            '{"pallete":{"label":42},"palette":{"label":84}}' | Set-Content -LiteralPath $env:GX_CONFIG
            gx config reload -Quiet | Out-Null
            $script:GxConfig.Palette.label | Should -Be 84
        }
        It 'accepts xterm palette endpoints and keeps defaults for invalid codes' {
            Write-GxConfig @{ palette = @{ staged = 0; created = 255; modified = -1; deleted = 256 } }
            $script:GxConfig.Palette.staged | Should -Be 0
            $script:GxConfig.Palette.created | Should -Be 255
            $script:GxConfig.Palette.modified | Should -Be (_GxDefaultConfig).Palette.modified
            $script:GxConfig.Palette.deleted | Should -Be 203
            $script:GxConfigState.Notes | Should -Contain 'palette.modified must be an integer from 0 to 255'
            $script:GxConfigState.Notes | Should -Contain 'palette.deleted must be an integer from 0 to 255'
        }
        It 'applies the configured bracket, key, value, and type colours to config output' {
            Write-GxConfig @{ palette = @{ kvBracket = 22; kvKey = 28; kvValue = 33; kvType = 50 } }
            Mock _GxUseColor { $true }
            Mock _GxUseTuiPanel { $false }
            $noColor = $env:NO_COLOR
            try {
                $env:NO_COLOR = $null
                $output = ((& { gx config } 6>&1) | ForEach-Object { $_.MessageData.ToString() }) -join "`n"
                $esc = [char]27
                $output | Should -Match "$esc\[1;38;5;22m\{"
                $output | Should -Match "$esc\[1;38;5;28mbranch"
                $output | Should -Match "$esc\[1;38;5;33mmain"
                $output | Should -Match "$esc\[1;38;5;50mCONFVAL"
            } finally { $env:NO_COLOR = $noColor }
        }
        It 'survives invalid JSON (warns, keeps defaults)' {
            $path = Join-Path $script:Sandbox 'broken.json'; Set-Content $path '{ not json'
            $env:GX_CONFIG = $path
            _GxLoadConfig -WarningAction SilentlyContinue 3>$null
            $script:GxConfigState.Error | Should -Not -BeNullOrEmpty
            $script:GxConfig.Branch | Should -Be 'main'
        }
        It 'falls back to defaults for invalid <Setting> values without throwing' -ForEach @(
            @{ Setting = 'logCount'; Config = @{ user = 'override'; logCount = 'invalid' } }
            @{ Setting = 'palette'; Config = @{ user = 'override'; palette = @{ ok = 'invalid' } } }
            @{ Setting = 'maxFileMB'; Config = @{ user = 'override'; guard = @{ maxFileMB = 'invalid' } } }
        ) {
            { Write-GxConfig $Config 3>$null } | Should -Not -Throw
            $script:GxConfigState.Loaded | Should -BeFalse
            $script:GxConfigState.Error | Should -Not -BeNullOrEmpty
            $script:GxConfig.User | Should -Be (_GxDefaultConfig).User
            $script:GxConfig.LogCount | Should -Be 25
            $script:GxConfig.Palette.ok | Should -Be 114
            $script:GxConfig.Guard.MaxFileMB | Should -Be 5
        }
        It '"gx config" reports state, and -Create writes an example (refusing to overwrite)' {
            $path = Join-Path $script:Sandbox 'created.json'; $env:GX_CONFIG = $path; _GxLoadConfig
            $r = gx config -PassThru -Quiet
            $r.Ok | Should -BeTrue
            $r.Data.config.Loaded | Should -BeFalse
            (gx config -Create -PassThru -Quiet).Ok | Should -BeTrue
            Test-Path $path | Should -BeTrue
            { Get-Content $path -Raw | ConvertFrom-Json -AsHashtable } | Should -Not -Throw
            (gx config -Create -PassThru -Quiet).Ok | Should -BeFalse
            (gx config -Create -Force -PassThru -Quiet).Ok | Should -BeTrue
        }
        It 'renders config properties in a tree without truncating them' {
            Mock _GxUseTuiPanel { $true }
            $output = ((& { gx config } 6>&1) | ForEach-Object { $_.MessageData.ToString() }) -join "`n"
            $output | Should -Match '├─ user'
            $output | Should -Match '╰─ \{ CONFVAL ≡ logCount'
            $output | Should -Match '╰─ \{ PROP ≡ interval'
            $output | Should -Not -Match '…'
        }
        It 'opens the config file with -Open / open, and after interactive -Create' {
            $path = Join-Path $script:Sandbox 'open-test.json'; $env:GX_CONFIG = $path; _GxLoadConfig
            Mock _GxOpenInEditor {}
            (gx config -Open -PassThru -Quiet).Ok | Should -BeFalse
            Should -Invoke _GxOpenInEditor -Times 0 -Exactly

            $script:GxNonInteractive = $false
            Mock _GxUseTuiPanel { $false }
            (& { gx config create } 6>&1) | Out-Null
            Test-Path $path | Should -BeTrue
            Should -Invoke _GxOpenInEditor -Times 1 -Exactly -ParameterFilter { $Path -eq $path }

            (gx config -Open -DryRun -PassThru -Quiet).Ok | Should -BeTrue
            Should -Invoke _GxOpenInEditor -Times 1 -Exactly

            (gx config open -PassThru -Quiet).Ok | Should -BeTrue
            Should -Invoke _GxOpenInEditor -Times 2 -Exactly -ParameterFilter { $Path -eq $path }
        }
        It 'the shipped example file is valid and fully understood' {
            $ex = Join-Path (Split-Path $PSScriptRoot -Parent) 'gx.example.json'
            if (-not (Test-Path $ex)) { Set-ItResult -Skipped -Because 'gx.example.json not found'; return }
            $env:GX_CONFIG = $ex; _GxLoadConfig
            $script:GxConfigState.Loaded | Should -BeTrue
            $script:GxConfigState.Unknown | Should -BeNullOrEmpty
            $script:GxConfigState.Notes | Should -BeNullOrEmpty
        }
    }
    Describe 'Credential helper' {
        AfterEach { Reset-GxConfig }

        It 'defaults to pwsh without embedding the token' {
            $h = _GxHelperCmd 'sgkens' 'MY_TOKEN'
            $h | Should -Match 'pwsh -NoLogo -NoProfile -NonInteractive -EncodedCommand'
            $h | Should -Match 'gx-token-var=MY_TOKEN'
            $h | Should -Not -Match ([regex]::Escape($script:Token))
        }

        It 'preserves credentials and reads rotations with <Shell> helpers' -ForEach @(
            @{ Shell = 'PowerShell' }; @{ Shell = 'Sh' }
        ) {
            Write-GxConfig @{ tokenHelperShell = $Shell }
            New-TestRepo ('helper-' + $Shell) -Commit | Out-Null
            $savedToken = $env:GITLAB_API_KEY
            $savedPrompt = $env:GIT_TERMINAL_PROMPT
            try {
                $env:GITLAB_API_KEY = 'fake space * ? [abc] $value ; "quoted" \ slash'
                (gx setup -Name helper -PassThru -Quiet).Ok | Should -BeTrue
                _GxHelperVar 'gitlab.com' | Should -Be 'GITLAB_API_KEY'
                $env:GIT_TERMINAL_PROMPT = '0'
                foreach ($value in @($env:GITLAB_API_KEY, 'fake-rotated-token')) {
                    $env:GITLAB_API_KEY = $value
                    $out = @("protocol=https`nhost=gitlab.com`n`n" | git credential fill)
                    $LASTEXITCODE | Should -Be 0
                    $out | Should -Contain ('password=' + $value)
                }
                LocalCfg | Should -Not -Match 'fake-rotated-token'
                $env:GITLAB_API_KEY = $null
                $out = @("protocol=https`nhost=gitlab.com`n`n" | git credential fill 2>$null)
                $out -join '|' | Should -Not -Match 'password='
            } finally {
                $env:GITLAB_API_KEY = $savedToken
                $env:GIT_TERMINAL_PROMPT = $savedPrompt
            }
        }

        It 'recognises and refreshes a legacy sh helper' {
            New-TestRepo 'helper-legacy' -Commit | Out-Null
            git remote add origin 'https://gitlab.com/sgkens/helper-legacy.git'
            git config --local credential.https://gitlab.com.helper '!f() { echo username=sgkens; echo password=$GITLAB_API_KEY; }; f'
            _GxHelperVar 'gitlab.com' | Should -Be 'GITLAB_API_KEY'
            (gx setup -PassThru -Quiet).Ok | Should -BeTrue
            (git config --local --get-all credential.https://gitlab.com.helper) -join ' ' | Should -Match 'pwsh'
        }

        It 'requires an environment variable rather than an ordinary PowerShell variable' {
            New-TestRepo 'helper-env-only' -Commit | Out-Null
            $savedToken = $env:GITLAB_API_KEY
            $env:GITLAB_API_KEY = $null
            $GITLAB_API_KEY = 'ordinary-variable-only'
            try {
                $r = gx setup -PassThru -Quiet
                $r.Ok | Should -BeFalse
                (Row $r 'token').Value | Should -Match '\$env:GITLAB_API_KEY'
                git config --local --get remote.origin.url | Should -BeNullOrEmpty
            } finally { $env:GITLAB_API_KEY = $savedToken }
        }

        It 'keeps custom helper tokens covered by the commit guard' {
            New-TestRepo 'helper-custom-guard' -Commit | Out-Null
            $savedToken = $env:GX_TEST_CUSTOM_TOKEN
            $env:GX_TEST_CUSTOM_TOKEN = 'custom-secret-without-provider-prefix'
            try {
                (gx setup -TokenVar GX_TEST_CUSTOM_TOKEN -PassThru -Quiet).Ok | Should -BeTrue
                Set-Content leaked.txt $env:GX_TEST_CUSTOM_TOKEN
                $r = gx commit -Message 'test custom guard' -AddAll -PassThru -Quiet
                $r.Ok | Should -BeFalse
                HasRow $r 'guard' 'fail' | Should -BeTrue
                $r.Rows.Value -join ' ' | Should -Not -Match $env:GX_TEST_CUSTOM_TOKEN
            } finally { $env:GX_TEST_CUSTOM_TOKEN = $savedToken }
        }

        It 'returns the token to git when the variable is set, and nothing when it is not' {
            $d = New-TestRepo 'helper1' -Commit
            gx setup -Name helper1 -Quiet
            $in = "protocol=https`nhost=gitlab.com`n`n"
            $env:GIT_TERMINAL_PROMPT = '0'
            try {
                $ok = $in | git credential fill 2>$null
                ($ok -join '|') | Should -Match "password=$([regex]::Escape($script:Token))"
                ($ok -join '|') | Should -Match 'username=sgkens'
                $env:GITLAB_API_KEY = $null
                $none = $in | git credential fill 2>$null
                ($none -join '|') | Should -Not -Match 'password='
            } finally { $env:GIT_TERMINAL_PROMPT = $null }
        }
    }
    Describe 'Git config administration' {
        It 'reads and changes only the requested scope and supports a dry run' {
            New-TestRepo 'gitconfig-scoped' -Commit | Out-Null
            (gx gitconfig set gxTest.setting -Value 'global' -Scope Global -Quiet -PassThru).Ok | Should -BeTrue
            (gx gitconfig set gxTest.setting -Value 'local' -Quiet -PassThru).Ok | Should -BeTrue
            (gx gitconfig set gxTest.setting -Value 'preview' -Scope Global -DryRun -PassThru -Quiet).Ok | Should -BeTrue
            (gx gitconfig get gxTest.setting -Scope Local -Quiet -PassThru).Data.gitconfig.Entries.Value | Should -Be 'local'
            (gx gitconfig get gxTest.setting -Scope Global -Quiet -PassThru).Data.gitconfig.Entries.Value | Should -Be 'global'
            (gx gitconfig unset gxTest.setting -Quiet -PassThru).Ok | Should -BeTrue
            (gx gitconfig get gxTest.setting -Quiet -PassThru).Ok | Should -BeFalse
            (gx gitconfig get gxTest.setting -Scope Global -Quiet -PassThru).Data.gitconfig.Entries.Value | Should -Be 'global'
        }
        It 'exports repeated, quoted and multiline values as replayable PowerShell' {
            New-TestRepo 'gitconfig-source' -Commit | Out-Null
            $value = "quote 'and`nline two'"
            (gx gitconfig set gxTest.repeat -Value 'first' -Quiet -PassThru).Ok | Should -BeTrue
            (gx gitconfig add gxTest.repeat -Value $value -Quiet -PassThru).Ok | Should -BeTrue
            (gx gitconfig set gxTest.empty -Value '' -Quiet -PassThru).Ok | Should -BeTrue
            $file = Join-Path $script:Sandbox 'gitconfig-export.ps1'
            (gx gitconfig export -File $file -Quiet -PassThru).Ok | Should -BeTrue
            (gx gitconfig export -File $file -Quiet -PassThru).Ok | Should -BeFalse
            New-TestRepo 'gitconfig-target' -Commit | Out-Null
            & $file
            $entries = (gx gitconfig get gxTest.repeat -Quiet -PassThru).Data.gitconfig.Entries
            @($entries.Value) | Should -Be @('first', $value)
            (gx gitconfig get gxTest.empty -Quiet -PassThru).Data.gitconfig.Entries[0].Value | Should -Be ''
        }
        It 'redacts credentials in reads and omits them from an export by default' {
            New-TestRepo 'gitconfig-secret' -Commit | Out-Null
            git config --local http.extraheader 'Authorization: Bearer synthetic-secret'
            $result = gx gitconfig list -Quiet -PassThru
            ($result.Data.gitconfig.Entries | Where-Object Key -eq 'http.extraheader').Value | Should -Be '[redacted]'
            (gx gitconfig export -Quiet) | Should -Not -Match 'extraheader|synthetic-secret'
            (gx gitconfig export -Quiet -IncludeSensitive) | Should -Match 'synthetic-secret'
        }
    }
    Describe 'update failure safety' {
        It 'does not push when autostash restoration conflicts after a successful rebase' {
            $work = New-Linked 'sync-autostash-conflict'
            $target = Join-Path $script:Sandbox 'remotes/sync-autostash-conflict.git'
            $other = Join-Path $script:Sandbox 'work/sync-autostash-other'
            git clone -q $target $other
            Set-Content (Join-Path $other 'readme.md') 'remote change'
            git -C $other add -A; git -C $other commit -qm 'remote change'
            git -C $other push -q 2>&1 | Out-Null
            $remoteHead = git -C $target rev-parse main
            Set-Location $work
            Add-Commit 'local.txt' 'new file' 'independent local commit'
            Set-Content readme.md 'uncommitted local change'
            Mock _GxDoPush { throw 'push must not run with autostash conflicts' }
            $r = gx sync -Rebase -Autostash -Push -PassThru -Quiet
            $r.Ok | Should -BeFalse
            AnyText $r 'autostash' | Should -BeTrue
            @(git diff --name-only --diff-filter=U) | Should -Contain 'readme.md'
            Should -Invoke _GxDoPush -Times 0 -Exactly
            (git -C $target rev-parse main) | Should -Be $remoteHead
        }

        It 'never pushes after a conflicting <Strategy> integration' -ForEach @(
            @{ Strategy = 'Rebase' }; @{ Strategy = 'Merge' }; @{ Strategy = 'Neither' }
        ) {
            $name = 'sync-conflict-' + $Strategy
            $work = New-Linked $name
            $target = Join-Path $script:Sandbox "remotes/$name.git"
            $other = Join-Path $script:Sandbox "work/$name-other"
            git clone -q $target $other
            Set-Content (Join-Path $other 'readme.md') 'remote change'
            git -C $other add -A
            git -C $other commit -qm 'remote change'
            git -C $other push -q 2>&1 | Out-Null
            $remoteHead = git -C $target rev-parse main
            Set-Location $work
            Set-Content readme.md 'local change'
            git add -A; git commit -qm 'local change'
            $options = @{}
            if ($Strategy -ne 'Neither') { $options[$Strategy] = $true }
            Mock _GxDoPush { throw 'push must not run after integration failure' }
            $r = gx sync @options -Push -PassThru -Quiet
            $r.Ok | Should -BeFalse
            Should -Invoke _GxDoPush -Times 0 -Exactly
            (git -C $target rev-parse main) | Should -Be $remoteHead
        }

        It 'blocks ordinary <Mode> during an active rebase before fetching' -ForEach @(
            @{ Mode = 'sync' }; @{ Mode = 'pull' }
        ) {
            New-Linked ('active-' + $Mode) | Out-Null
            $gitDir = (git rev-parse --absolute-git-dir)
            New-Item -ItemType Directory (Join-Path $gitDir 'rebase-merge') | Out-Null
            $r = gx $Mode -PassThru -Quiet -CommandTrace
            $r.Ok | Should -BeFalse
            AnyText $r 'rebase.*progress' | Should -BeTrue
            @($r.Data.trace | Where-Object { $_.Command -match '^git (fetch|pull|push)(?: |$)' }).Count | Should -Be 0
        }

        It 'rejects conflicting update strategies for <Mode>' -ForEach @(
            @{ Mode = 'sync' }; @{ Mode = 'pull' }
        ) {
            New-Linked ('strategy-' + $Mode) | Out-Null
            $r = gx $Mode -Rebase -Merge -PassThru -Quiet -CommandTrace
            $r.Ok | Should -BeFalse
            @($r.Data.trace | Where-Object { $_.Command -match '^git (fetch|pull|push)(?: |$)' }).Count | Should -Be 0
        }
    }
}
