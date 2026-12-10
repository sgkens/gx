#Shared Pester test helpers and isolated sandbox lifecycle for gx.*.Tests.ps1

function Initialize-GxTestSandbox {
    param([Parameter(Mandatory)][string]$RootPath)

    $script:GxFile = Join-Path $RootPath 'gx.ps1'
    $script:GxLauncher = Join-Path $RootPath 'gx'
    $script:Pwsh = (Get-Process -Id $PID).Path

    $script:Sandbox = (New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ('gx-tests-' + [guid]::NewGuid().ToString('N').Substring(0, 8)))).FullName
    $script:Saved = @{
        Global  = $env:GIT_CONFIG_GLOBAL
        Gitlab  = $env:GITLAB_API_KEY
        Github  = $env:GITHUB_API_KEY
        Gitea   = $env:GITEA_API_KEY
        Cfg     = $env:GX_CONFIG
        NoColor = $env:NO_COLOR
        User    = $env:GX_USER
        Ns      = $env:GX_NAMESPACE
        Loc     = (Get-Location).Path
    }
    $script:Token = 'glpat-TESTTOKEN0123456789abcd'
    $env:GIT_CONFIG_GLOBAL = Join-Path $script:Sandbox 'gitconfig'
    New-Item -ItemType File -Path $env:GIT_CONFIG_GLOBAL | Out-Null
    git config --global user.name 'Test User'
    git config --global user.email 'test@example.com'
    git config --global init.defaultBranch main
    git config --global protocol.file.allow always
    $env:GITLAB_API_KEY = $script:Token
    $env:GITHUB_API_KEY = 'ghp_TESTTOKEN0123456789abcdefghijklmn'
    $env:GITEA_API_KEY  = $null
    $env:GX_USER = $null
    $env:GX_NAMESPACE = $null
    $env:GX_CONFIG = Join-Path $script:Sandbox 'absent.json'
    $env:NO_COLOR = '1'
}

function Initialize-GxTestProviderToken {
    # Keep tests independent of a customised provider variable in the main config.
    $script:GithubTokenVar = $script:GxConfig.Providers.github.TokenVar
    $script:Saved.GithubProviderToken = [Environment]::GetEnvironmentVariable($script:GithubTokenVar)
    [Environment]::SetEnvironmentVariable($script:GithubTokenVar, $env:GITHUB_API_KEY)
}

function Reset-GxTestSandbox {
    if ($script:GithubTokenVar) {
        [Environment]::SetEnvironmentVariable($script:GithubTokenVar, $script:Saved.GithubProviderToken)
    }
    if ($script:Saved.Loc) { Set-Location $script:Saved.Loc }
    $env:GIT_CONFIG_GLOBAL = $script:Saved.Global
    $env:GITLAB_API_KEY    = $script:Saved.Gitlab
    $env:GITHUB_API_KEY    = $script:Saved.Github
    $env:GITEA_API_KEY     = $script:Saved.Gitea
    $env:GX_CONFIG         = $script:Saved.Cfg
    $env:NO_COLOR          = $script:Saved.NoColor
    $env:GX_USER           = $script:Saved.User
    $env:GX_NAMESPACE      = $script:Saved.Ns
    if ($script:Sandbox) {
        Remove-Item -LiteralPath $script:Sandbox -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Enter-GxTestEach {
    Set-Location $script:Sandbox
    $env:GITLAB_API_KEY = $script:Token
    $script:GxDir = $null
}

function New-Remote {
    # a bare repo that answers to https://gitlab.com/sgkens/<Name>.git (or -Url)
    param([string]$Name, [string]$Url)
    $p = Join-Path $script:Sandbox "remotes/$Name.git"
    git init -q --bare $p
    git -C $p symbolic-ref HEAD refs/heads/main
    $u = if ($Url) { $Url } else { "https://gitlab.com/sgkens/$Name.git" }
    git config --global --add "url.$p.insteadOf" $u
    return $p
}

function New-TestRepo {
    param([string]$Name, [switch]$Commit)
    $d = Join-Path $script:Sandbox "work/$Name"
    if (Test-Path -LiteralPath $d) { throw "Test repository already exists: $Name" }
    New-Item -ItemType Directory -Path $d -Force | Out-Null
    Set-Location $d
    git init -q -b main
    if ($Commit) { Set-Content readme.md '# test'; git add -A; git commit -qm 'chore: seed' }
    return $d
}

function New-Linked {
    # repo with a first commit, origin = the gitlab url of a fresh bare remote, pushed and tracking
    param([string]$Name)
    [void](New-Remote $Name)
    $d = New-TestRepo $Name -Commit
    git remote add origin "https://gitlab.com/sgkens/$Name.git"
    git push -q -u origin main 2>&1 | Out-Null
    return $d
}

function Add-Commit {
    param([string]$File = 'f.txt', [string]$Text = 'x', [string]$Msg = 'change')
    Add-Content -LiteralPath $File -Value $Text
    git add -A; git commit -qm $Msg
}

function Row { param($R, [string]$Label) $R.Rows | Where-Object { $_.Label -eq $Label } | Select-Object -Last 1 }
function HasRow { param($R, [string]$Label, [string]$Level) [bool]($R.Rows | Where-Object { $_.Label -eq $Label -and (-not $Level -or $_.Level -eq $Level) }) }
function AnyText { param($R, [string]$Pattern) [bool]($R.Rows | Where-Object { $_.Value -match $Pattern -or $_.Label -match $Pattern }) }
function LocalCfg { (git config --local -l 2>$null) -join "`n" }
function Write-GxConfig { param($Object) $path = Join-Path $script:Sandbox 'gx.json'; $Object | ConvertTo-Json -Depth 8 | Set-Content $path; $env:GX_CONFIG = $path; _GxLoadConfig }
function Reset-GxConfig { $env:GX_CONFIG = Join-Path $script:Sandbox 'absent.json'; _GxLoadConfig }
