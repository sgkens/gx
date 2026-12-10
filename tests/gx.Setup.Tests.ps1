#Requires -Version 7.3
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

Describe 'gx.Setup' {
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

    Describe 'setup' {
        It 'configures an unborn branch for a plain Git push and subsequent pull' {
            [void](New-Remote 's-first-push')
            New-TestRepo 's-first-push' | Out-Null
            (gx setup -Quiet -PassThru).Ok | Should -BeTrue
            (git config branch.main.remote) | Should -Be 'origin'
            (git config branch.main.merge) | Should -Be 'refs/heads/main'
            (git config remote.origin.fetch) | Should -Be '+refs/heads/*:refs/remotes/origin/*'
            Add-Commit 'initial.txt' 'new' 'chore: first commit'
            git -c push.autoSetupRemote=false push -q
            $LASTEXITCODE | Should -Be 0
            git pull -q --ff-only
            $LASTEXITCODE | Should -Be 0
        }
        It 'configures a custom host with manager authentication and no token variable' {
            $url = 'https://git.example.org/sgkens/s-manager-custom.git'
            [void](New-Remote 's-manager-custom' $url)
            New-TestRepo 's-manager-custom' -Commit | Out-Null
            $r = gx setup -OriginType custom -Server git.example.org -TokenStorage Manager -Push -Quiet -PassThru
            $r.Ok | Should -BeTrue
            (git config remote.origin.url) | Should -Be $url
            (git rev-parse --abbrev-ref '@{u}') | Should -Be 'origin/main'
        }
        It 'retains usable config when the first push fails' {
            New-TestRepo 's-initial-refusal' -Commit | Out-Null
            Mock _GxDoPush { _GxRow 'fail' 'push' 'rejected by test remote'; $false }
            $result = gx setup -Push -Quiet -PassThru
            $result.Ok | Should -BeFalse
            (git config branch.main.remote) | Should -Be 'origin'
            (git config branch.main.merge) | Should -Be 'refs/heads/main'
        }
        It 'writes a clean url, a helper, and no token' {
            New-TestRepo 's-clean' -Commit | Out-Null
            $r = gx setup -Name s-clean -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (git config --local --get remote.origin.url) | Should -Be 'https://gitlab.com/sgkens/s-clean.git'
            LocalCfg | Should -Not -Match ([regex]::Escape($script:Token))
            LocalCfg | Should -Match 'credential\.https://gitlab\.com\.helper=.*GITLAB_API_KEY'
        }
        It 'selects the explicit provider server and requires Force before changing hosts' {
            New-TestRepo 'provider-switch' -Commit | Out-Null
            git remote add origin 'https://gitlab.com/team/provider-switch.git'
            $before = LocalCfg
            $r = gx setup -OriginType github -TokenStorage Manager -PassThru -Quiet
            $r.Ok | Should -BeFalse
            (Row $r 'resolved').Value | Should -Match 'github.com'
            LocalCfg | Should -Be $before
            (gx setup -OriginType github -TokenStorage Manager -Force -PassThru -Quiet).Ok | Should -BeTrue
            (git config --local --get remote.origin.url) | Should -Be 'https://github.com/team/provider-switch.git'
        }
        It 'infers the provider from an explicit Server before the existing host' {
            New-TestRepo 'provider-server' -Commit | Out-Null
            git remote add origin 'https://gitlab.com/team/provider-server.git'
            (gx setup -Server github.com -TokenStorage Manager -Force -PassThru -Quiet).Ok | Should -BeTrue
            (git config --local --get remote.origin.url) | Should -Be 'https://github.com/team/provider-server.git'
        }
        It 'preserves a self-hosted server when the explicitly selected provider matches' {
            Write-GxConfig @{ hosts = @{ 'git.corp.example' = 'gitlab' } }
            try {
                New-TestRepo 'provider-selfhosted' -Commit | Out-Null
                git remote add origin 'https://git.corp.example/team/tool.git'
                (gx setup -OriginType gitlab -TokenStorage Manager -PassThru -Quiet).Ok | Should -BeTrue
                (git config --local --get remote.origin.url) | Should -Be 'https://git.corp.example/team/tool.git'
            } finally { Reset-GxConfig }
        }
        It 'is idempotent' {
            New-TestRepo 's-idem' -Commit | Out-Null
            gx setup -Name s-idem -Quiet
            $before = LocalCfg
            $r = gx setup -PassThru -Quiet
            $r.Ok | Should -BeTrue
            LocalCfg | Should -Be $before
            (Row $r 'origin').Value | Should -Match 'unchanged'
        }
        It 'migrates a token embedded in the url and masks it in the output' {
            New-TestRepo 's-mig' -Commit | Out-Null
            git remote add origin "https://sgkens:$($script:Token)@gitlab.com/sgkens/s-mig.git"
            $r = gx setup -PassThru -Quiet
            $r.Ok | Should -BeTrue
            LocalCfg | Should -Not -Match ([regex]::Escape($script:Token))
            HasRow $r 'migrated' | Should -BeTrue
            ($r.Rows.Value -join ' ') | Should -Not -Match ([regex]::Escape($script:Token))
        }
        It 'strips a token from an existing push URL and preserves other endpoints' {
            New-TestRepo 's-push' -Commit | Out-Null
            git remote add origin 'https://gitlab.com/sgkens/s-push.git'
            git config --local --add remote.origin.pushurl "https://sgkens:$($script:Token)@gitlab.com/sgkens/s-push.git"
            git config --local --add remote.origin.pushurl 'ssh://git@mirror.example:2222/sgkens/s-push'
            (gx setup -Quiet -PassThru).Ok | Should -BeTrue
            $urls = @(git config --local --get-all remote.origin.pushurl)
            $urls | Should -HaveCount 2
            $urls[0] | Should -Be 'https://gitlab.com/sgkens/s-push.git'
            $urls[1] | Should -Be 'ssh://git@mirror.example:2222/sgkens/s-push'
        }
        It 'rejects a credential-bearing -PushUrl before changing configuration unless Url storage is explicit' {
            New-TestRepo 's-push-explicit' -Commit | Out-Null
            $before = LocalCfg

            $r = gx setup -Name s-push-explicit -PushUrl "https://sgkens:$($script:Token)@gitlab.com/sgkens/s-push-explicit.git" -PassThru -Quiet

            $r.Ok | Should -BeFalse
            HasRow $r 'push url' 'fail' | Should -BeTrue
            LocalCfg | Should -Be $before
        }
        It 'refuses to repoint a remote at a different repo without -Force' {
            New-TestRepo 's-guard' -Commit | Out-Null
            gx setup -Name s-guard -Quiet
            $r = gx setup -Name other -PassThru -Quiet
            $r.Ok | Should -BeFalse
            $LASTEXITCODE | Should -Be 1
            (git config --local --get remote.origin.url) | Should -Match 's-guard'
            (gx setup -Name other -Force -PassThru -Quiet).Ok | Should -BeTrue
            (git config --local --get remote.origin.url) | Should -Match 'other'
        }
        It 'migrates a GitLab checkout to GitHub with clean fetch, push, and upstream routing' {
            [void](New-Remote 's-migrate-gh' 'https://github.com/sgkens/s-migrate-provider.git')
            New-Linked 's-migrate-provider' | Out-Null
            git config protocol.https.allow never
            git remote add legacy 'https://gitlab.com/sgkens/s-migrate-provider.git'
            git config --add remote.origin.url 'https://gitlab.com/sgkens/old-fetch.git'
            git config --replace-all remote.origin.fetch '+refs/heads/main:refs/remotes/origin/main'
            git config --add remote.origin.pushurl 'https://gitlab.com/sgkens/s-migrate-provider.git'
            git config --add remote.origin.pushurl 'https://gitlab.com/sgkens/old-push.git'
            git config remote.origin.push refs/heads/main:refs/heads/old
            git config remote.origin.mirror true
            git config branch.main.pushRemote legacy
            git config remote.pushDefault legacy

            $before = LocalCfg
            (gx setup -OriginType github -Quiet -PassThru).Ok | Should -BeFalse
            (gx setup -OriginType github -Force -Push -DryRun -Quiet -PassThru).Ok | Should -BeTrue
            LocalCfg | Should -Be $before

            $local = (Get-Location).Path
            $github = Join-Path $script:Sandbox 'remotes/s-migrate-gh.git'
            $gitlab = Join-Path $script:Sandbox 'remotes/s-migrate-provider.git'
            $r = gx setup -OriginType github -Force -Push -Quiet -PassThru
            $r.Ok | Should -BeTrue -Because (($r.Rows | Where-Object Level -in 'fail', 'detail').Value -join ' ')
            (Row $r 'token').Value | Should -Match 'GITHUB_API_KEY'
            @(git config --local --get-all remote.origin.url) | Should -Be @('https://github.com/sgkens/s-migrate-provider.git')
            (git config --local --get-all remote.origin.fetch) | Should -Be '+refs/heads/*:refs/remotes/origin/*'
            foreach ($key in 'pushurl', 'push', 'mirror') { (git config --local --get-all "remote.origin.$key") | Should -BeNullOrEmpty }
            (git config branch.main.remote) | Should -Be 'origin'
            (git config branch.main.merge) | Should -Be 'refs/heads/main'
            (git config branch.main.pushRemote) | Should -Be 'origin'
            (git rev-parse --abbrev-ref '@{u}') | Should -Be 'origin/main'
            (git -C $github rev-parse main) | Should -Be (git rev-parse HEAD)
            (git -C $github for-each-ref --format='%(refname)') | Should -Be 'refs/heads/main'

            $peer = Join-Path $script:Sandbox 'migration-peer'
            git clone -q $github $peer
            Set-Location $peer
            Add-Commit 'from-github.txt' 'new' 'fix: GitHub update'
            git push -q
            Set-Location $local
            git update-ref -d refs/remotes/origin/main
            (gx pull -Quiet -PassThru).Ok | Should -BeTrue
            Test-Path from-github.txt | Should -BeTrue
            Add-Commit 'to-github.txt' 'new' 'fix: next push'
            git push -q
            (git -C $github rev-parse main) | Should -Be (git rev-parse HEAD)
            (git -C $gitlab rev-parse main) | Should -Not -Be (git rev-parse HEAD)
        }
        It 'infers an explicit server and retains a requested push URL across a migration' {
            New-Linked 's-migrate-server' | Out-Null
            $pushUrl = 'https://github.com/other/s-migrate-server.git'
            $r = gx setup -Server github.com -PushUrl $pushUrl -Force -Quiet -PassThru
            $r.Ok | Should -BeTrue
            (Row $r 'token').Value | Should -Match 'GITHUB_API_KEY'
            (git config --local --get remote.origin.url) | Should -Be 'https://github.com/sgkens/s-migrate-server.git'
            (git config --local --get remote.origin.pushurl) | Should -Be $pushUrl
            (git config branch.main.merge) | Should -Be 'refs/heads/main'
        }
        It 'installs the push provider helper when a separate HTTPS destination has its own token' {
            New-TestRepo 's-split-helpers' -Commit | Out-Null
            $r = gx setup -PushUrl 'https://github.com/sgkens/s-split-helpers.git' -Quiet -PassThru
            $r.Ok | Should -BeTrue
            _GxHelperVar 'gitlab.com' | Should -Be 'GITLAB_API_KEY'
            _GxHelperVar 'github.com' | Should -Be 'GITHUB_API_KEY'
        }
        It 'fails clearly when the token variable is unset (and only warns under -DryRun)' {
            New-TestRepo 's-notok' -Commit | Out-Null
            $env:GITLAB_API_KEY = $null
            $r = gx setup -Name s-notok -PassThru -Quiet
            $r.Ok | Should -BeFalse
            (Row $r 'token').Value | Should -Match 'not set'
            git remote | Should -BeNullOrEmpty
            $r = gx setup -Name s-notok -DryRun -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (Row $r 'token').Level | Should -Be 'warn'
        }
        It '-DryRun changes nothing' {
            New-TestRepo 's-dry' -Commit | Out-Null
            $r = gx setup -Name s-dry -DryRun -PassThru -Quiet
            $r.Ok | Should -BeTrue
            git remote | Should -BeNullOrEmpty
            LocalCfg | Should -Not -Match 'credential'
            HasRow $r 'git' 'dry' | Should -BeTrue
        }
        It '-TokenStorage Url stores the token (opt-in), warns, and still masks the output' {
            New-TestRepo 's-url' -Commit | Out-Null
            $r = gx setup -Name s-url -TokenStorage Url -PassThru -Quiet
            HasRow $r 'storage' 'warn' | Should -BeTrue
            (git config --local --get remote.origin.url) | Should -Match ([regex]::Escape($script:Token))
            ($r.Rows.Value -join ' ') | Should -Not -Match ([regex]::Escape($script:Token))
            gx setup -Quiet
            LocalCfg | Should -Not -Match ([regex]::Escape($script:Token))
        }
        It '-TokenStorage Manager removes the local helper' {
            New-TestRepo 's-mgr' -Commit | Out-Null
            gx setup -Name s-mgr -Quiet
            gx setup -TokenStorage Manager -Quiet
            LocalCfg | Should -Not -Match 'credential\.https://gitlab\.com\.helper'
        }
        It 'converts an ssh origin to https and infers github from the host' {
            New-TestRepo 's-ssh' -Commit | Out-Null
            git remote add origin 'git@github.com:someone/tool.git'
            $r = gx setup -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (git config --local --get remote.origin.url) | Should -Be 'https://github.com/someone/tool.git'
            LocalCfg | Should -Match 'GITHUB_API_KEY'
        }
        It 'recovers the token variable of a self-hosted host on a re-run (no -TokenVar needed)' {
            $env:MYHOST_TOKEN = 'tok-0123456789'
            try {
                New-TestRepo 's-self' -Commit | Out-Null
                (gx setup -OriginType gitea -Server git.example.org -Name svc -TokenVar MYHOST_TOKEN -PassThru -Quiet).Ok | Should -BeTrue
                $r = gx setup -PassThru -Quiet
                $r.Ok | Should -BeTrue
                (Row $r 'token').Value | Should -Match 'MYHOST_TOKEN'
            } finally { $env:MYHOST_TOKEN = $null }
        }
        It 'validates values that end up in a shell helper' {
            New-TestRepo 's-inj' -Commit | Out-Null
            (gx setup -Name s-inj -TokenVar 'X; rm -rf /' -PassThru -Quiet).Ok | Should -BeFalse
            (gx setup -Name s-inj -User 'a b' -PassThru -Quiet).Ok | Should -BeFalse
            (gx setup -Name 'bad name!' -PassThru -Quiet).Ok | Should -BeFalse
            (gx setup -Name s-inj -Server 'bad host' -PassThru -Quiet).Ok | Should -BeFalse
        }
        It '-Remote configures a second remote (e.g. upstream) without touching origin' {
            New-TestRepo 's-up' -Commit | Out-Null
            gx setup -Name s-up -Quiet
            $r = gx setup -Remote upstream -Namespace other -Name tool -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (git config --local --get remote.upstream.url) | Should -Be 'https://gitlab.com/other/tool.git'
            (git config --local --get remote.origin.url) | Should -Be 'https://gitlab.com/sgkens/s-up.git'
        }
        It 'fills user.name/email from the config identity, but never overwrites a local one' {
            Write-GxConfig @{ identity = @{ name = 'Config Person'; email = 'cfg@example.com' } }
            try {
                New-TestRepo 's-id' -Commit | Out-Null
                gx setup -Name s-id -Quiet
                (git config --local --get user.name) | Should -Be 'Config Person'
                (git config --local --get user.email) | Should -Be 'cfg@example.com'
                git config --local user.name 'Manual Person'
                $r = gx setup -PassThru -Quiet
                (git config --local --get user.name) | Should -Be 'Manual Person'
                (Row $r 'identity').Value | Should -Match 'already set'
            } finally { Reset-GxConfig }
        }
        It 'preserves an existing local identity <Key> while filling the missing field' -ForEach @(
            @{ Key = 'name'; Value = 'Manual Person' }; @{ Key = 'email'; Value = 'manual@example.com' }
        ) {
            try {
                Write-GxConfig @{ identity = @{ name = 'Config Person'; email = 'cfg@example.com' } }
                New-TestRepo ('identity-partial-' + $Key) -Commit | Out-Null
                git config --local "user.$Key" $Value
                (gx setup -PassThru -Quiet).Ok | Should -BeTrue
                (git config --local "user.$Key") | Should -Be $Value
                (git config --local --get user.name) | Should -Not -BeNullOrEmpty
                (git config --local --get user.email) | Should -Not -BeNullOrEmpty
            } finally { Reset-GxConfig }
        }
        It '-Push creates the project through the remote (push-to-create path)' {
            [void](New-Remote 's-pushed')
            New-TestRepo 's-pushed' -Commit | Out-Null
            $r = gx setup -Name s-pushed -Push -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (git -C (Join-Path $script:Sandbox 'remotes/s-pushed.git') for-each-ref --format='%(refname)') | Should -Contain 'refs/heads/main'
        }
    }
    Describe 'setup edge cases' {
        It 'setup outside a repository fails' {
            $d = Join-Path $script:Sandbox 'su-norepo'; New-Item -ItemType Directory $d -Force | Out-Null; Set-Location $d
            $env:GIT_CEILING_DIRECTORIES = $script:Sandbox
            try { (gx setup -PassThru -Quiet).Ok | Should -BeFalse } finally { $env:GIT_CEILING_DIRECTORIES = $null }
        }

        It '-Push with no commits yet warns and does not fail hard' {
            [void](New-Remote 'su-nocom')
            New-TestRepo 'su-nocom' | Out-Null  # no -Commit
            $r = gx setup -Name su-nocom -Push -PassThru -Quiet
            # Ok can be true (setup itself works) but push warns about no commits
            HasRow $r 'push' 'warn' | Should -BeTrue
        }

        It '-PushUrl is stored when -TokenStorage Url' {
            New-TestRepo 'su-purl' -Commit | Out-Null
            $r = gx setup -Name su-purl `
                -PushUrl "https://sgkens:$($script:Token)@gitlab.com/sgkens/su-purl.git" `
                -TokenStorage Url -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (git config --local --get remote.origin.pushurl) | Should -Match ([regex]::Escape($script:Token))
        }

        It 'shows mirror info when a mirror remote is configured' {
            New-Linked 'su-mir' | Out-Null
            gx setup -Quiet
            [void](New-Remote 'mi-su' -Url 'https://github.com/sgkens/su-mir.git')
            gx mirror 'https://github.com/sgkens/su-mir.git' -Quiet
            $r = gx setup -PassThru -Quiet
            AnyText $r 'mirror' | Should -BeTrue
        }
    }
    Describe 'init and scaffolds' {
        It 'creates a repo with a default .gitignore that covers secrets' {
            $d = Join-Path $script:Sandbox 'work/i-basic'; New-Item -ItemType Directory $d | Out-Null; Set-Location $d
            $r = gx init -Name i-basic -PassThru -Quiet
            $r.Ok | Should -BeTrue
            Test-Path .git | Should -BeTrue
            Get-Content .gitignore | Should -Contain '.env'
            Get-Content .gitignore | Should -Contain '# gx:secrets'
        }
        It '-DryRun creates nothing at all' {
            $d = Join-Path $script:Sandbox 'work/i-dry'; New-Item -ItemType Directory $d | Out-Null; Set-Location $d
            $r = gx init -Message 'chore: init' -Readme -License MIT -DryRun -PassThru -Quiet
            $r.Ok | Should -BeTrue
            Get-ChildItem -Force | Should -BeNullOrEmpty
        }
        It 'an ignored .env never reaches the first commit, so nothing risky is pushed' {
            [void](New-Remote 'i-env')
            $d = Join-Path $script:Sandbox 'work/i-env'; New-Item -ItemType Directory $d | Out-Null; Set-Location $d
            Set-Content .env 'KEY=value'; Set-Content app.txt 'x'
            $r = gx init -Name i-env -Message 'chore: init' -Push -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (git ls-files) | Should -Not -Contain '.env'
            (git ls-files) | Should -Contain 'app.txt'
            (git ls-files) | Should -Contain '.gitignore'
        }
        It 'with -NoIgnore the commit guard still refuses the .env' {
            $d = Join-Path $script:Sandbox 'work/i-noign'; New-Item -ItemType Directory $d | Out-Null; Set-Location $d
            Set-Content .env 'KEY=value'
            $r = gx init -Name i-noign -NoIgnore -Message 'chore: init' -PassThru -Quiet
            $r.Ok | Should -BeFalse
            $LASTEXITCODE | Should -Be 1
            HasRow $r 'guard' 'fail' | Should -BeTrue
            git rev-parse --verify -q HEAD 2>$null | Should -BeNullOrEmpty
        }
        It 'stops init after a failed commit without configuring or pushing the remote' {
            New-Linked 'init-stop' | Out-Null
            $target = Join-Path $script:Sandbox 'remotes/init-stop.git'
            $remoteHead = git -C $target rev-parse main
            Add-Commit 'pending.txt' 'pending' 'previous unpushed commit'
            Set-Content .env 'KEY=value'
            Mock _GxSetup { throw 'setup must not run after commit failure' }
            $r = gx init -Name init-stop -NoIgnore -Message 'guard-blocked' -Push -PassThru -Quiet
            $r.Ok | Should -BeFalse
            HasRow $r 'guard' 'fail' | Should -BeTrue
            Should -Invoke _GxSetup -Times 0 -Exactly
            (git -C $target rev-parse main) | Should -Be $remoteHead
        }
        It 'adds requested templates on top of the defaults' {
            $d = Join-Path $script:Sandbox 'work/i-tpl'; New-Item -ItemType Directory $d | Out-Null; Set-Location $d
            gx init -Name i-tpl -Gitignore node, powershell -Quiet
            $gi = Get-Content .gitignore
            $gi | Should -Contain 'node_modules/'
            $gi | Should -Contain 'TestResults/'
            $gi | Should -Contain '.env'
        }
        It 'creates README and LICENSE (MIT, with the year and holder) only when asked' {
            $d = Join-Path $script:Sandbox 'work/i-files'; New-Item -ItemType Directory $d | Out-Null; Set-Location $d
            gx init -Name i-files -Readme -License MIT -Quiet
            (Get-Content README.md -Raw) | Should -Match '^# i-files'
            $lic = Get-Content LICENSE -Raw
            $lic | Should -Match 'MIT License'
            $lic | Should -Match ([string](Get-Date).Year)
            $lic | Should -Match 'Test User'
        }
        It 'does not overwrite an existing README or LICENSE' {
            $d = Join-Path $script:Sandbox 'work/i-keep'; New-Item -ItemType Directory $d | Out-Null; Set-Location $d
            Set-Content README.md 'mine'; Set-Content LICENSE 'mine too'
            gx init -Name i-keep -Readme -License MIT -Quiet
            (Get-Content README.md -Raw).Trim() | Should -Be 'mine'
            (Get-Content LICENSE -Raw).Trim() | Should -Be 'mine too'
        }
        It 'fails on an unknown template or licence and does not commit' {
            $d = Join-Path $script:Sandbox 'work/i-bad'; New-Item -ItemType Directory $d | Out-Null; Set-Location $d
            (gx init -Name i-bad -Gitignore nosuch -Message x -PassThru -Quiet).Ok | Should -BeFalse
            git rev-parse --verify -q HEAD 2>$null | Should -BeNullOrEmpty
            (gx init -Name i-bad -License GPL -PassThru -Quiet).Ok | Should -BeFalse
        }
        It 'skips git init inside an existing repository' {
            New-TestRepo 'i-exists' -Commit | Out-Null
            $r = gx init -Name i-exists -PassThru -Quiet
            (Row $r 'git init').Value | Should -Match 'already'
        }
    }
    Describe 'ignore' {
        It 'lists built-in and configured templates' {
            $r = gx ignore -List -PassThru -Quiet
            $r.Data.templates | Should -Contain 'node'
            $r.Data.templates | Should -Contain 'secrets'
        }
        It 'adds templates once (idempotent) and is marked per block' {
            New-TestRepo 'ig-once' -Commit | Out-Null
            gx ignore node os -Quiet
            $first = Get-Content .gitignore -Raw
            gx ignore node os -Quiet
            (Get-Content .gitignore -Raw) | Should -Be $first
            ([regex]::Matches($first, '# gx:node')).Count | Should -Be 1
        }
        It 'only appends the lines that are missing' {
            New-TestRepo 'ig-merge' -Commit | Out-Null
            Set-Content .gitignore "node_modules/`ncustom-line"
            gx ignore node -Quiet
            $lines = Get-Content .gitignore
            ($lines | Where-Object { $_ -eq 'node_modules/' }).Count | Should -Be 1
            $lines | Should -Contain 'custom-line'
            $lines | Should -Contain 'dist/'
        }
        It 'rejects an unknown template' {
            New-TestRepo 'ig-bad' -Commit | Out-Null
            (gx ignore nosuch -PassThru -Quiet).Ok | Should -BeFalse
        }
        It 'warns about tracked files that now match the rules' {
            New-TestRepo 'ig-tracked' -Commit | Out-Null
            New-Item -ItemType Directory node_modules | Out-Null; Set-Content node_modules/x.js 'x'
            git add -f node_modules/x.js; git commit -qm 'oops'
            $r = gx ignore node -PassThru -Quiet
            HasRow $r 'tracked' 'warn' | Should -BeTrue
        }
        It 'accepts templates defined in the config' {
            Write-GxConfig @{ gitignore = @{ templates = @{ terraform = @('.terraform/', '*.tfstate') } } }
            try {
                New-TestRepo 'ig-cfg' -Commit | Out-Null
                (gx ignore terraform -PassThru -Quiet).Ok | Should -BeTrue
                Get-Content .gitignore | Should -Contain '*.tfstate'
            } finally { Reset-GxConfig }
        }
    }
    Describe 'clone and mirror' {
        It 'uses an edited token variable for clone and records it in the new repo helper' {
            $env:GX_TEST_CLONE_TOKEN = 'clone-placeholder'
            try {
                New-Linked 'clone-config-refresh' | Out-Null
                Set-Location $script:Sandbox
                Write-GxConfig @{ providers = @{ gitlab = @{ tokenVar = 'GX_TEST_UNSET_TOKEN' } } }
                @{ providers = @{ gitlab = @{ tokenVar = 'GX_TEST_CLONE_TOKEN' } } } |
                    ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $env:GX_CONFIG
                $target = Join-Path $script:Sandbox 'work/clone-config-target'
                (gx clone clone-config-refresh -Dir $target -NoCd -PassThru -Quiet).Ok | Should -BeTrue
                (git -C $target config --local --get-all credential.https://gitlab.com.helper) -join ' ' |
                    Should -Match 'gx-token-var=GX_TEST_CLONE_TOKEN'
            } finally {
                Reset-GxConfig
                $env:GX_TEST_CLONE_TOKEN = $null
            }
        }
        It 'clones a bare name into the configured namespace, sets up auth, stores no token' {
            New-Linked 'cl-src' | Out-Null
            Set-Location $script:Sandbox
            $r = gx clone cl-src -Dir (Join-Path $script:Sandbox 'work/cl-dst') -NoCd -PassThru -Quiet
            $r.Ok | Should -BeTrue
            $d = Join-Path $script:Sandbox 'work/cl-dst'
            (git -C $d config --local --get remote.origin.url) | Should -Be 'https://gitlab.com/sgkens/cl-src.git'
            (git -C $d config --local -l) -join "`n" | Should -Match 'GITLAB_API_KEY'
        }
        It 'cd into the clone unless -NoCd' {
            New-Linked 'cl-cd' | Out-Null
            Set-Location $script:Sandbox
            gx clone cl-cd -Dir (Join-Path $script:Sandbox 'work/cl-cd-dst') -Quiet
            (Get-Location).Path | Should -Be (Join-Path $script:Sandbox 'work/cl-cd-dst')
        }
        It 'does not store a token pasted inside a url' {
            New-Linked 'cl-tok' | Out-Null
            Set-Location $script:Sandbox
            $d = Join-Path $script:Sandbox 'work/cl-tok-dst'
            $r = gx clone "https://sgkens:$($script:Token)@gitlab.com/sgkens/cl-tok.git" -Dir $d -NoCd -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (git -C $d config --local -l) -join "`n" | Should -Not -Match ([regex]::Escape($script:Token))
        }
        It 'fails cleanly when the target folder already exists' {
            New-Linked 'cl-ex' | Out-Null
            Set-Location $script:Sandbox
            $d = Join-Path $script:Sandbox 'work/cl-ex-dst'; New-Item -ItemType Directory $d | Out-Null; Set-Content (Join-Path $d 'x') 'x'
            (gx clone cl-ex -Dir $d -NoCd -PassThru -Quiet).Ok | Should -BeFalse
        }
        It 'mirror adds a separate remote and -Push -All sends branches and tags without tracking refs' {
            [void](New-Remote 'mi-m' -Url 'https://github.com/sgkens/mi.git')
            New-Linked 'mi' | Out-Null
            git branch -q feat/m; git tag v9.9.9
            (gx mirror https://github.com/sgkens/mi.git -PassThru -Quiet).Ok | Should -BeTrue
            (git config --local --get remote.mirror.url) | Should -Be 'https://github.com/sgkens/mi.git'
            (gx mirror -Push -All -PassThru -Quiet).Ok | Should -BeTrue
            $m = Join-Path $script:Sandbox 'remotes/mi-m.git'
            (git -C $m for-each-ref --format='%(refname)') | Should -Contain 'refs/heads/feat/m'
            (git -C $m for-each-ref --format='%(refname)') | Should -Contain 'refs/tags/v9.9.9'
            (git -C $m for-each-ref --format='%(refname)' refs/remotes) | Should -BeNullOrEmpty
        }
        It 'refuses to push with the destructive mirror flag unless -Force' {
            [void](New-Remote 'mi2-m' -Url 'https://github.com/sgkens/mi2.git')
            New-Linked 'mi2' | Out-Null
            $r = gx mirror https://github.com/sgkens/mi2.git -MirrorRefs -Push -PassThru -Quiet
            $r.Ok | Should -BeFalse
        }
    }
    Describe 'mirror edge cases' {
        It 'mirror with no url and no existing mirror remote fails' {
            New-Linked 'mi-nourl' | Out-Null
            (gx mirror -PassThru -Quiet).Ok | Should -BeFalse
        }

        It 'mirror -MirrorRefs false clears the mirror flag' {
            [void](New-Remote 'mi-clr' -Url 'https://github.com/sgkens/mi-clr.git')
            New-Linked 'mi-clr' | Out-Null
            gx mirror 'https://github.com/sgkens/mi-clr.git' -Quiet
            git config --local remote.mirror.mirror true
            $r = gx mirror -MirrorRefs:$false -PassThru -Quiet
            $r.Ok | Should -BeTrue
            HasRow $r 'mirror flag' | Should -BeTrue
        }

        It 'mirror updates the url when called again with a different url' {
            [void](New-Remote 'mi-upd' -Url 'https://github.com/sgkens/mi-upd.git')
            New-Linked 'mi-upd' | Out-Null
            gx mirror 'https://github.com/sgkens/mi-upd.git' -Quiet
            [void](New-Remote 'mi-upd2' -Url 'https://github.com/sgkens/mi-upd2.git')
            $r = gx mirror 'https://github.com/sgkens/mi-upd2.git' -PassThru -Quiet
            $r.Ok | Should -BeTrue
            (git config --local --get remote.mirror.url) | Should -Match 'mi-upd2'
        }

        It 'mirror -Push -All sends branches and tags' {
            [void](New-Remote 'mi3-m' -Url 'https://github.com/sgkens/mi3.git')
            New-Linked 'mi3' | Out-Null
            git branch -q feat/mi3; git tag v0.1.0
            gx mirror 'https://github.com/sgkens/mi3.git' -Quiet
            (gx mirror -Push -All -PassThru -Quiet).Ok | Should -BeTrue
            $m = Join-Path $script:Sandbox 'remotes/mi3-m.git'
            (git -C $m for-each-ref --format='%(refname)') | Should -Contain 'refs/tags/v0.1.0'
        }
    }
}
