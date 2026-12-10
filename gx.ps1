#Requires -Version 7.3

# ▄▀▀▀█ ▀▄ ▄▀
# █   █  ▄▀▄  ▄▄  personal git QOL
#  ▀▀▀█ ▀   ▀ ▀▀
#  ▀▀▀

<#
.SYNOPSIS
    gx - personal git QOL wrapper: remote setup over https + env-var token, pretty log, diff.

.DESCRIPTION
    Dot-source from $PROFILE:   . "$HOME\gx.ps1"
    Git workflows and optional hosted issue commands. Requires PowerShell 7.3+ (Windows, Linux, macOS).

    Modes (first positional arg or -Mode):
      Status   remotes, auth state per remote, mirror flags          (default)
      Setup    origin + push url + credential helper, in a repo
      Init     git init (+ optional first commit), then Setup; -Push creates the repo on GitLab
      Clone    clone repo | ns/repo | url with the env token, then Setup, then cd into it
      Mirror   add/refresh a 'mirror' remote (separate host or project), optional push
      Add      stage selected paths, all changes, or tracked changes without committing
      Commit   git commit -m wrapper: conventional prefix, staged summary, -Push
      Push / Pull / Sync   push (-Mr -Open -Force), ff-only pull, fetch --prune + fast-forward
      Branch / Switch / Rebase / Stage / Unstage / Undo   daily branch and index workflows
      Log      graph log, Compact or Full
      Diff     file / staged / branch-vs-main
      Tag / Open   list/create/bump tags; open MR, issues, CI, files in the browser
      Sweep / Ignore / Config   many repos at once (+ token migration); .gitignore templates; ~/.gx.json
      Check / Doctor   ls-remote auth check; environment + credential diagnosis
      Semver   next SemVer from Conventional Commits in Git history

    Token storage (-TokenStorage):
      Env      clean URL in .git/config + host-scoped credential helper that reads
               $GITLAB_API_KEY (etc.) at push/pull time.  DEFAULT.
      Url      https://user:TOKEN@host/... in .git/config (plaintext, opt-in, warns)
      Manager  clean URL, defer to your global credential manager

.EXAMPLE
    gx                          # status of the current repo
    gx setup -Push              # set origin for this folder, then push -u origin <branch>
    gx init -Message "chore: init" -Push   # git init + first commit + origin + push (creates the repo on GitLab)
    gx clone helm-core          # clone sgkens/helm-core with the env token and set it up
    gx commit "add parser" -Type feat -Scope cli -Add src/parser.ps1 -Push
    gx mirror https://github.com/sgkens/helm-core.git -Push -All   # all branches + tags, never deletes
    gx setup -Name helm-core -Namespace sgkens
    gx log -Detail Full -All
    gx diff src\app.ps1
    gx diff -Main               # what this branch changes vs the default branch
#>

using namespace System.Text.RegularExpressions
using namespace System.Collections.Generic

# Keep this script-level parameter block in sync with the public gx function.
# PowerShell reads it without executing the file, which gives ./gx.ps1 native
# parameter-name and ValidateSet completion as well as normal parameter binding.
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet('Status', 'Setup', 'Init', 'Clone', 'Mirror', 'Add', 'Commit', 'Push', 'Pull', 'Sync',
                 'Branch', 'Switch', 'Rebase', 'Stage', 'Unstage', 'Undo', 'Tag', 'Log', 'Diff', 'Open', 'Ignore', 'Config',
                 'Check', 'Doctor', 'Sweep', 'Semver', 'Gitconfig', 'Issue', 'Changelog', 'Mr', 'Help')]
    [string]$Mode,

    [Parameter(Position = 1, ValueFromRemainingArguments)]
    [string[]]$Target,

    [switch]$Help,

    [ValidateSet('gitlab', 'github', 'gitea', 'forgejo', 'custom')]
    [string]$OriginType = 'gitlab',
    [string]$Server,
    [string]$Name,
    [string]$Namespace,
    [string]$User,
    [string]$TokenVar,
    [ValidateSet('Env', 'Url', 'Manager')]
    [string]$TokenStorage = 'Env',
    [string]$PushUrl,
    [string]$Branch,
    [switch]$Push,
    [switch]$DryRun,
    [switch]$Force,

    [switch]$PassThru,
    [switch]$Json,
    [switch]$Quiet,
    [switch]$CommandTrace,
    [Alias('IT')]
    [switch]$Live,

    [ValidateSet('Compact', 'Full')]
    [string]$Detail = 'Compact',
    [switch]$All,
    [int]$Count = -1,
    [string]$Author,
    [switch]$Me,
    [string]$Since,
    [string]$Until,
    [string]$Grep,
    [switch]$Merges,
    [switch]$NoMerges,
    [string]$File,
    [switch]$Stat,

    [string]$Base,
    [string]$To,
    [switch]$Main,
    [switch]$Staged,
    [switch]$NameOnly,
    [switch]$Word,
    [switch]$NoPager,

    [string]$Message,
    [string]$Body,
    [string]$Type,
    [string]$Scope,
    [string[]]$Add,
    [switch]$AddAll,
    [switch]$Tracked,
    [switch]$Amend,
    [switch]$NoVerify,
    [switch]$Signoff,
    [switch]$NoGuard,

    [string]$Remote,
    [switch]$Tags,
    [switch]$TagsOnly,
    [switch]$Mr,
    [switch]$CiSkip,
    [switch]$Open,
    [switch]$Rebase,
    [switch]$Merge,
    [switch]$Autostash,
    [switch]$Continue,
    [switch]$Abort,
    [switch]$Skip,
    [switch]$Interactive,
    [switch]$UpdateRefs,
    [switch]$Patch,
    [switch]$Intent,
    [ValidateSet('major', 'minor', 'patch')]
    [string]$Bump,
    [string]$Annotation,
    [switch]$Lightweight,
    [switch]$SyncManifest,

    [switch]$Create,
    [switch]$Reload,
    [switch]$Clean,
    [string]$Delete,
    [switch]$Print,
    [switch]$Raw,
    [switch]$List,
    [string]$Key,
    [AllowEmptyString()][string]$Value,
    [switch]$IncludeSensitive,
    [string]$Title,
    [Alias('Labels')][string[]]$Label,
    [Alias('Assignee')][string[]]$Assigned,
    [string]$Priority,

    [switch]$Fix,
    [int]$Depth = -1,

    [string[]]$Gitignore,
    [switch]$NoIgnore,
    [switch]$Readme,
    [string]$License,

    [string]$Dir,
    [switch]$NoCd,

    [string]$MirrorUrl,
    [switch]$MirrorRefs,

    [Alias('Prefex')]
    [string]$TagSuffix,
    [string[]]$MinorTypes,
    [string[]]$PatchTypes
)

#region Configuration defaults
function _GxDefaultConfig {
@{
    User     = 'sgkens'          # override per shell with $env:GX_USER
    # Namespace: $env:GX_NAMESPACE, else User
    Namespace = $null            # else $env:GX_NAMESPACE, else User
    OriginType = 'gitlab'        # default for new remotes; existing hosts are inferred unless -OriginType is explicit
    Branch   = 'main'
    Hosts    = @{}               # self-hosted host -> gitlab | github | gitea | forgejo
    Identity = $null             # @{ Name; Email } applied to repos that have none (config file: "identity")
    Identities = @{}             # per host
    Roots    = @()               # default folders for gx sweep
    TraceLog = $null             # file that -CommandTrace appends to (also $env:GX_TRACE_LOG)
    Editor   = $null             # editor executable/command for gx issue open (defaults to zed if in PATH)
    Gitignore = @{ Default = @('secrets', 'os', 'editor'); Templates = @{} }
    TokenHelperShell = 'PowerShell' # PowerShell (pwsh) | Sh; both read process environment variables
    LogCount = 25                # default -Count for Log (0 = unlimited)
    Semver = @{ TagSuffix = $null } # null = automatic tag family; empty string = stable tags only
    Palette  = @{
        label = 39; ok = 114; warn = 214; err = 203; dim = 244; hash = 214; mode = 141
        subject = 252; body = 250; author = 117; date = 109
        staged = 114; deleted = 203; modified = 216; created = 81; untracked = 151
        kvBracket = 13; kvKey = 12; kvValue = 8; kvType = 6; kvInfo = 7; kvWarn = 3; kvError = 1
        Menu = @{
            title = @{ Color = 183; Bold = $true; Italic = $false }
            controls = @{ Color = 117; Bold = $true; Italic = $false }
            label = @{ Color = 252; Bold = $false; Italic = $false }
            selected = @{ Color = 151; Bold = $true; Italic = $false }
            description = @{ Color = 244; Bold = $false; Italic = $true }
            hash = @{ Color = 182; Bold = $false; Italic = $false }
            border = @{ Color = 60; Bold = $false; Italic = $false }
        }
    }
    Tui = @{
        Enabled      = $true
        ShowBorder   = $true
        BorderStyle  = 'Rounded' # Rounded | Thin | Double
        Padding      = 1
        Width        = 0         # 0 = terminal width
        MaxWidth     = 120       # 0 = no cap
        TitleAlign   = 'Left'    # Left | Center | Right
        BorderRole   = 'dim'     # palette slot, or none
        TitleRole    = 'mode'
        ContentRole  = 'none'
        Gradient = @{
            Enabled   = $true
            Mode      = 'Horizontal' # Horizontal | Vertical | PerToken
            Steps     = 4            # 2–6 colours, including the endpoints
            Start     = @(0, 150, 255)
            End       = @(255, 0, 150)
            ColorMode = 'Auto'       # Auto | TrueColor | Xterm256
        }
    }
    Spinner = @{
        Enabled    = $true
        Type       = 'line'          # line | bounce | bar | dots | pulse | custom key in Types
        IntervalMs = 100             # 25..2000
        Types      = @{
            line   = @('|', '/', '-', '\')
            bounce = @('[=  ]', '[ = ]', '[  =]', '[ = ]')
            bar    = @('[    ]', '[=   ]', '[==  ]', '[=== ]', '[====]', '[ ===]', '[  ==]', '[   =]')
            dots   = @('.  ', '.. ', '...', ' ..', '  .', '   ')
            pulse  = @('(o)', '(O)', '(*)', '(O)')
        }
    }
    CommitTypes = @('feat', 'fix', 'docs', 'style', 'refactor', 'perf', 'test', 'build', 'ci', 'chore', 'revert', 'wip', 'deps', 'release')
    # gx doctor -Fix sets these globally, only where UNSET (add -Force to override)
    Recommended = [ordered]@{ 'init.defaultBranch' = 'main'; 'push.autoSetupRemote' = 'true'; 'fetch.prune' = 'true'; 'pull.ff' = 'only' }
    # gx commit refuses to commit these unless -NoGuard
    Guard = @{
        Enabled   = $true
        MaxFileMB = 5
        AllowPaths = @()          # wildcard paths the guard skips, e.g. 'tests/fixtures/*'
        NamePatterns = @(
            @{ Re = '(^|/)\.env($|\.(?!(example|sample|template|dist)$)[^/]*$)'; Why = '.env file (secrets)' }
            @{ Re = '\.(pem|key|p12|pfx|jks|kdbx|ppk)$';                           Why = 'key / certificate file' }
            @{ Re = '(^|/)id_(rsa|dsa|ecdsa|ed25519)$';                            Why = 'SSH private key' }
            @{ Re = '(^|/)(\.netrc|\.npmrc|\.pypirc|\.git-credentials)$';          Why = 'credentials file' }
            @{ Re = '(^|/)(credentials|secrets?)\.(json|ya?ml|toml|ini)$';         Why = 'credentials / secrets file' }
        )
        ContentPatterns = @(
            @{ Name = 'GitLab token';      Re = 'glpat-[A-Za-z0-9_\-]{20,}' }
            @{ Name = 'GitHub token';      Re = '\b(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{20,}' }
            @{ Name = 'AWS access key id'; Re = '\bAKIA[0-9A-Z]{16}\b' }
            @{ Name = 'private key block'; Re = '-----BEGIN ([A-Z]+ )?PRIVATE KEY-----' }
            @{ Name = 'Slack token';       Re = '\bxox[baprs]-[A-Za-z0-9-]{10,}' }
        )
    }
    Providers = @{
        gitlab  = @{ Server = 'gitlab.com'; TokenVar = 'GITLAB_API_KEY'; TokenVarConfigured = $false }
        github  = @{ Server = 'github.com'; TokenVar = 'GITHUB_API_KEY'; TokenVarConfigured = $false }
        gitea   = @{ Server = $null; TokenVar = 'GITEA_API_KEY'; TokenVarConfigured = $false }
        forgejo = @{ Server = $null; TokenVar = 'FORGEJO_API_KEY'; TokenVarConfigured = $false }
        custom  = @{ Server = $null; TokenVar = $null; TokenVarConfigured = $false }
    }
}
}
$script:GxConfig = _GxDefaultConfig

# warn if an alias called gx would win over this function
$__gxAlias = Get-Command gx -CommandType Alias -ErrorAction SilentlyContinue
if ($__gxAlias) { Write-Warning "gx: alias 'gx' -> '$($__gxAlias.Definition)' takes precedence over this function." }
Remove-Variable __gxAlias -ErrorAction SilentlyContinue
#endregion

#region Semantic version calculation
function _GxSemverGit {
    param([string[]]$GitArgs)
    if ($script:GxInvocationActive) {
        $result = _GxGit $GitArgs
        $global:LASTEXITCODE = $result.Code
        return $result.Lines
    }
    $output = & git @GitArgs
    $global:LASTEXITCODE = $LASTEXITCODE
    return $output
}

function Get-SemVer {
    <#
    .SYNOPSIS
    Calculates the next SemVer version from Git history using Conventional Commits.

    .DESCRIPTION
    Finds the nearest reachable stable SemVer tag and scans only commits made
    after that tag.

    The highest Conventional Commit change determines the next version:

        BREAKING CHANGE / !  -> MAJOR
        feat                  -> MINOR
        fix / perf            -> PATCH
        everything else       -> no bump

    The selected bump is applied ONCE, regardless of how many commits of that
    type exist.

    Examples:

        Existing tag: 1.2.3

        fix: a
        fix: b
            -> 1.2.4

        feat: a
        feat: b
        fix: c
            -> 1.3.0

        feat: a
        fix: b
        refactor!: c
            -> 2.0.0

    Stable SemVer tags are considered release tags:

        1.2.3
        v1.2.3

    If the repository has no stable tags, exact X.Y.Z-release and vX.Y.Z-release
    tags are selected automatically. Other suffixes require -TagSuffix.

    Tags such as these are ignored:

        1.2
        1.2.3-beta
        v1.2.3-rc.1
        release-1.2.3
        01.2.3

    If no release tag exists, the baseline is 0.0.0.

    Therefore:

        first feat:            -> 0.1.0
        first fix:             -> 0.0.1
        first breaking change: -> 1.0.0
        docs/chore only:       -> 0.0.0

    In an existing repository, historical versions are NOT recalculated.
    The nearest existing SemVer tag is treated as authoritative and only
    commits after that tag affect the calculated version.

    Shallow repositories are permitted when a valid release tag is reachable.
    If no release tag can be found in a shallow checkout, the function stops
    rather than silently calculating a potentially incorrect version.

    .PARAMETER TagSuffix
    Literal release-tag suffix, for example -release for v1.2.3-release.
    Omit to prefer stable tags, falling back to -release when no stable tags
    exist in the repository. An explicit empty string selects stable tags only.
    Prefex is a compatibility alias. gx semver also uses config semver.tagSuffix
    when this parameter is omitted; the standalone calculator does not read config.

    .PARAMETER Base
    Explicit release tag to use as the baseline, including when it is not an
    ancestor of HEAD. Only commits in that tag..HEAD range are scanned.

    .PARAMETER MinorTypes
    Conventional Commit types that trigger a MINOR release.

    Defaults to:

        feat

    .PARAMETER PatchTypes
    Conventional Commit types that trigger a PATCH release.

    Defaults to:

        fix
        perf

    Note that Conventional Commits itself explicitly maps fix to PATCH and
    feat to MINOR. `perf` is included here as a project policy and can be
    removed:

        -PatchTypes @('fix')

    .EXAMPLE
    Get-ConventionalCommitVersion

    .EXAMPLE
    (Get-ConventionalCommitVersion).Version

    .EXAMPLE
    Get-ConventionalCommitVersion |
        Select-Object Version, LastTag, CommitsScanned, BumpType

    .EXAMPLE
    Get-ConventionalCommitVersion -PatchTypes @('fix')

    .OUTPUTS
    PSCustomObject

    Properties:

        Version
        LastTag
        CommitsScanned
        BumpType

    .NOTES
    Expected Conventional Commit examples:

        feat(parser): add new parser

        fix: correct null handling

        feat!: replace public API

        feat(api): replace public API

        BREAKING CHANGE: old API has been removed

    Other commit types such as:

        build
        chore
        ci
        docs
        refactor
        style
        test

    do not trigger a release unless they contain a breaking-change marker.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter()]
        [ValidateNotNull()]
        [string[]]$MinorTypes = @(
            'feat'
        ),

        [Parameter()]
        [ValidateNotNull()]
        [string[]]$PatchTypes = @(
            'fix',
            'perf'
        ),

        [Alias('Prefex')]
        [string]$TagSuffix = '',
        [string]$Base
    )

    process {
        try {
            # ---------------------------------------------------------------------
            # Git availability
            # ---------------------------------------------------------------------

            $gitCommand = Get-Command git -ErrorAction SilentlyContinue

            if (-not $gitCommand) {
                throw 'Git is not installed or is not available on PATH.'
            }


            # ---------------------------------------------------------------------
            # Validate repository
            # ---------------------------------------------------------------------

            _GxSemverGit @('rev-parse', '--is-inside-work-tree') 2>$null | Out-Null

            if ($LASTEXITCODE -ne 0) {
                throw 'The current directory is not inside a Git repository.'
            }


            # ---------------------------------------------------------------------
            # Normalise bump-type configuration
            # ---------------------------------------------------------------------

            $minorTypeSet = [HashSet[string]]::new(
                [StringComparer]::OrdinalIgnoreCase
            )

            $patchTypeSet = [HashSet[string]]::new(
                [StringComparer]::OrdinalIgnoreCase
            )

            foreach ($item in $MinorTypes) {
                if ([string]::IsNullOrWhiteSpace($item)) {
                    throw 'MinorTypes cannot contain an empty value.'
                }

                [void]$minorTypeSet.Add($item.Trim())
            }

            foreach ($item in $PatchTypes) {
                if ([string]::IsNullOrWhiteSpace($item)) {
                    throw 'PatchTypes cannot contain an empty value.'
                }

                $type = $item.Trim()

                if ($minorTypeSet.Contains($type)) {
                    throw "Commit type '$type' cannot exist in both MinorTypes and PatchTypes."
                }

                [void]$patchTypeSet.Add($type)
            }


            # ---------------------------------------------------------------------
            # Handle a repository with no commits
            # ---------------------------------------------------------------------

            _GxSemverGit @('rev-parse', '--verify', 'HEAD') 2>$null | Out-Null

            if ($LASTEXITCODE -ne 0) {
                return [PSCustomObject]@{
                    Version        = '0.0.0'
                    LastTag        = $null
                    CommitsScanned = 0
                    BumpType       = 'none'
                }
            }


            # ---------------------------------------------------------------------
            # SemVer tag definition
            #
            # Accepted:
            #
            #   1.2.3
            #   v1.2.3
            #
            # Intentionally excludes prerelease/build metadata.
            # ---------------------------------------------------------------------

            $semVerTagPattern =
                '^(?:v)?' +
                '(?<major>0|[1-9]\d*)\.' +
                '(?<minor>0|[1-9]\d*)\.' +
                '(?<patch>0|[1-9]\d*)' + [Regex]::Escape($TagSuffix) + '$'

            if (-not $PSBoundParameters.ContainsKey('TagSuffix')) {
                $repositoryTags = @(_GxSemverGit @('tag', '--list'))
                if ($LASTEXITCODE -ne 0) { throw "git tag failed with exit code $LASTEXITCODE." }
                $stableTags = @($repositoryTags | Where-Object { [Regex]::IsMatch($_, $semVerTagPattern, [RegexOptions]::CultureInvariant) })
                if (-not $stableTags.Count) {
                    $releasePattern = $semVerTagPattern.Substring(0, $semVerTagPattern.Length - 1) + '-release$'
                    if (@($repositoryTags | Where-Object { [Regex]::IsMatch($_, $releasePattern, [RegexOptions]::CultureInvariant) }).Count) {
                        $semVerTagPattern = $releasePattern
                    }
                }
            }


            # ---------------------------------------------------------------------
            # Find nearest reachable VALID SemVer tag.
            #
            # git describe is preferable to simply sorting tag names because we
            # want the release tag nearest to HEAD in Git history.
            #
            # Git's --match uses glob patterns rather than regular expressions,
            # so candidates are validated afterward against the strict SemVer
            # regular expression.
            #
            # If a candidate looks vaguely version-like but is invalid, exclude
            # it and ask Git for the next nearest candidate.
            # ---------------------------------------------------------------------

            $describeArgs = @(
                'describe',
                '--tags',
                '--abbrev=0',
                '--match', '[0-9]*.[0-9]*.[0-9]*',
                '--match', 'v[0-9]*.[0-9]*.[0-9]*'
            )

            $lastTag = $null
            $tagMatch = $null

            if ($Base) {
                $tagMatch = [Regex]::Match($Base, $semVerTagPattern, [RegexOptions]::CultureInvariant)
                if (-not $tagMatch.Success) { throw "Base '$Base' must be a release tag matching the selected TagSuffix." }
                _GxSemverGit @('rev-parse', '--verify', "refs/tags/$Base^{commit}") 2>$null | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "Base release tag '$Base' does not exist or does not reference a commit." }
                $lastTag = $Base
            }

            while (-not $lastTag) {
                $candidate = _GxSemverGit $describeArgs 2>$null

                if ($LASTEXITCODE -ne 0 -or -not $candidate) {
                    break
                }

                # git describe should return one value, but explicitly collapse
                # native output to a scalar for predictable behaviour.
                $candidate = ([string]$candidate).Trim()

                $candidateMatch = [Regex]::Match(
                    $candidate,
                    $semVerTagPattern,
                    [RegexOptions]::CultureInvariant
                )

                if ($candidateMatch.Success) {
                    $lastTag = $candidate
                    $tagMatch = $candidateMatch

                    break
                }

                # Candidate matched Git's glob but is not a valid stable SemVer
                # tag. Ignore it and continue looking backward.
                $describeArgs += @(
                    '--exclude',
                    $candidate
                )
            }


            # ---------------------------------------------------------------------
            # Determine starting version
            # ---------------------------------------------------------------------

            if ($lastTag) {
                [uint64]$major = $tagMatch.Groups['major'].Value
                [uint64]$minor = $tagMatch.Groups['minor'].Value
                [uint64]$patch = $tagMatch.Groups['patch'].Value

                $range = "refs/tags/$lastTag..HEAD"
            }
            else {
                $repositoryTags = @(_GxSemverGit @('tag', '--list'))
                if ($LASTEXITCODE -ne 0) { throw "git tag failed with exit code $LASTEXITCODE." }
                $matchingTags = @($repositoryTags | Where-Object { [Regex]::IsMatch($_, $semVerTagPattern, [RegexOptions]::CultureInvariant) })
                if ($matchingTags.Count) {
                    $tagNames = ($matchingTags | Sort-Object) -join ', '
                    throw "Matching release tags exist ($tagNames), but none is reachable from HEAD. Select an explicit baseline with -Base <tag>, or switch to the tagged history."
                }
                [uint64]$major = 0
                [uint64]$minor = 0
                [uint64]$patch = 0

                $range = $null


                # -------------------------------------------------------------
                # Protect CI from incomplete shallow history.
                #
                # "No tag" in a shallow checkout does NOT prove that the repo
                # has never had a release.
                # -------------------------------------------------------------

                $isShallow = _GxSemverGit @('rev-parse', '--is-shallow-repository') 2>$null

                if (
                    $LASTEXITCODE -eq 0 -and
                    ([string]$isShallow).Trim() -eq 'true'
                ) {
                    throw 'No matching release tag is reachable in this shallow checkout. Fetch complete history and tags before calculating a version.'
                }
            }


            # ---------------------------------------------------------------------
            # Retrieve commit hashes.
            #
            # Do NOT parse `git log -z` directly through PowerShell. Native
            # command output is represented as PowerShell strings/records and
            # relying on NUL-delimited native output is unnecessarily fragile.
            #
            # Instead, obtain one commit SHA per line and retrieve each complete
            # commit message separately.
            # ---------------------------------------------------------------------

            $logArgs = @(
                'log',
                '--no-color',
                '--format=%H'
            )

            if ($range) {
                $logArgs += $range
            }

            $commitHashes = @(
                _GxSemverGit $logArgs
            )

            if ($LASTEXITCODE -ne 0) {
                throw "git log failed with exit code $LASTEXITCODE."
            }

            $commitHashes = @(
                $commitHashes |
                    Where-Object {
                        -not [string]::IsNullOrWhiteSpace($_)
                    }
            )


            # ---------------------------------------------------------------------
            # Conventional Commit patterns
            #
            # Subject:
            #
            #   type: description
            #   type(scope): description
            #   type!: description
            #   type(scope)!: description
            #
            # Require ": " rather than allowing malformed "feat:thing".
            # ---------------------------------------------------------------------

            $subjectPattern =
                '^(?<type>[A-Za-z][A-Za-z0-9-]*)' +
                '(?:\((?<scope>[^()\r\n]+)\))?' +
                '(?<breaking>!)?: (?<description>\S.*)$'

            # Conventional Commits recognises both:
            #
            #   BREAKING CHANGE:
            #   BREAKING-CHANGE:
            #
            # Case-insensitive matching is intentionally tolerant here. Missing
            # a real breaking release is more dangerous than accepting a
            # differently-cased marker.
            $breakingPattern =
                '(?m)^BREAKING(?: |-)?CHANGE:\s+\S'


            # ---------------------------------------------------------------------
            # Determine highest required bump.
            #
            # IMPORTANT:
            #
            # We do NOT increment versions inside this loop.
            #
            # Multiple fixes still mean one PATCH release.
            # Multiple features still mean one MINOR release.
            # Any breaking change overrides every lower bump.
            # ---------------------------------------------------------------------

            [int]$bumpRank = 0

            # 0 = none
            # 1 = patch
            # 2 = minor
            # 3 = major

            foreach ($hash in $commitHashes) {
                $messageLines = @(
                    _GxSemverGit @('show', '--no-patch', '--no-color', '--format=%B', $hash)
                )

                if ($LASTEXITCODE -ne 0) {
                    throw "Unable to read commit '$hash'."
                }

                $message = $messageLines -join "`n"

                if ([string]::IsNullOrWhiteSpace($message)) {
                    continue
                }

                $lines = $message -split '\r?\n', 2

                $subject = $lines[0]

                $body = if ($lines.Count -gt 1) {
                    $lines[1]
                }
                else {
                    ''
                }

                $subjectMatch = [Regex]::Match(
                    $subject,
                    $subjectPattern,
                    [RegexOptions]::CultureInvariant
                )

                $bangBreaking =
                    $subjectMatch.Success -and
                    $subjectMatch.Groups['breaking'].Success

                $footerBreaking = [Regex]::IsMatch(
                    $body,
                    $breakingPattern,
                    [RegexOptions]::IgnoreCase -bor
                    [RegexOptions]::CultureInvariant
                )


                # -------------------------------------------------------------
                # MAJOR
                # -------------------------------------------------------------

                if ($bangBreaking -or $footerBreaking) {
                    $bumpRank = 3

                    # Nothing outranks a breaking change.
                    break
                }


                # A malformed/non-Conventional subject does not participate in
                # normal feat/fix classification.
                if (-not $subjectMatch.Success) {
                    continue
                }

                $type = $subjectMatch.Groups['type'].Value


                # -------------------------------------------------------------
                # MINOR
                # -------------------------------------------------------------

                if ($minorTypeSet.Contains($type)) {
                    if ($bumpRank -lt 2) {
                        $bumpRank = 2
                    }

                    continue
                }


                # -------------------------------------------------------------
                # PATCH
                # -------------------------------------------------------------

                if ($patchTypeSet.Contains($type)) {
                    if ($bumpRank -lt 1) {
                        $bumpRank = 1
                    }
                }
            }


            # ---------------------------------------------------------------------
            # Apply the selected bump EXACTLY ONCE.
            # ---------------------------------------------------------------------

            $bumpApplied = switch ($bumpRank) {
                3 {
                    $major++
                    $minor = 0
                    $patch = 0

                    'major'
                }

                2 {
                    $minor++
                    $patch = 0

                    'minor'
                }

                1 {
                    $patch++

                    'patch'
                }

                default {
                    'none'
                }
            }


            # ---------------------------------------------------------------------
            # Output
            # ---------------------------------------------------------------------

            return [PSCustomObject]@{
                Version        = "$major.$minor.$patch"
                LastTag        = $lastTag
                CommitsScanned = $commitHashes.Count
                BumpType       = $bumpApplied
            }
        }
        catch {
            $PSCmdlet.ThrowTerminatingError($_)
        }
    }

}
#endregion

#region Terminal palette, formatting and ANSI layout
function ConvertTo-AsciiTokens {

    <#
    .SYNOPSIS
        Tokenizes ASCII art into contiguous glyph regions and renders it with
        ANSI truecolor gradients.

    .DESCRIPTION
        Pipeline:
          1. ConvertTo-AsciiTokens  - pads lines, builds a char grid, and runs a
             4-connected BFS flood fill over non-whitespace cells to find
             "tokens" (contiguous shapes/regions). O(width * height), so it's
             effectively instant even for large art.
          2. Write-GradientAscii    - walks the token object and paints each
             cell using 24-bit ANSI color codes, interpolated across whichever
             axis you choose (Horizontal / Vertical / PerToken).


      • Visual Quality & Dimension: Your concept operates in a 2D Grid space (X,Y), allowing true vertical and
      horizontal gradients across multi-line shapes. The current  New-AsciiGradient  is 1D (linear) and processes
      text line-by-line.
      • Performance: The current  New-AsciiGradient  loops through the 256-color palette (Euclidean distance
      matching) for every single character (O(N × 240)), causing noticeable rendering latency.  New-AsciiHeaderArt
      writes 24-bit TrueColor directly to the stream (O(Width × Height)), which compiles instantly.
      • Topological Shading: The 4/8-connectivity BFS flood fill is highly unique—it identifies disconnected text
      elements (tokens) so you can color each shape individually ( PerToken  mode).

      However, the current module implementation remains superior for maximum compatibility because it uses 8-bit
      xterm-256 color sequences ( \e[38;5;COLORm ), which are supported on older legacy shells, whereas TrueColor (
      \e[38;2;R;G;Bm ) requires modern terminal hosts.

    .EXAMPLE
        $art = @(
            "(\ "
            "\'\ "
            " \'\     __________  "
            " / '|   ()_________)"
            " \ '/    \ ~~~~~~~~ \"
            "   \       \ ~~~~~~   \"
            "   ==).      \__________\"
            "  (__)       ()__________)"
        )
        $tokens = ConvertTo-AsciiTokens -Lines $art
        Write-GradientAscii -TokenObject $tokens -Mode PerToken -StartColor 0,180,255 -EndColor 255,60,180
    #>

    [CmdletBinding()]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [string[]]$Lines,

        # 4-connectivity treats diagonal-only touching chars as separate
        # tokens; 8-connectivity merges them. Use 8 for "loose" line art
        # like slashes/backslashes that only touch at corners.
        [ValidateSet(4, 8)]
        [int]$Connectivity = 8
    )

    $width  = ($Lines | Measure-Object -Property Length -Maximum).Maximum
    if (-not $width) { $width = 0 }
    # Keep a one-line input as string[]; otherwise [0] below returns its first char.
    $padded = @($Lines | ForEach-Object { $_.PadRight($width) })
    $height = $padded.Count

    $grid = New-Object 'char[][]' $height
    for ($y = 0; $y -lt $height; $y++) { $grid[$y] = $padded[$y].ToCharArray() }

    $visited = New-Object 'bool[,]' $height, $width
    $tokenId = 0
    $tokens  = [System.Collections.Generic.List[object]]::new()

    $dirs4 = @(@(0,1), @(0,-1), @(1,0), @(-1,0))
    $dirs8 = $dirs4 + @(@(1,1), @(1,-1), @(-1,1), @(-1,-1))
    $dirs  = if ($Connectivity -eq 8) { $dirs8 } else { $dirs4 }

    for ($y = 0; $y -lt $height; $y++) {
        for ($x = 0; $x -lt $width; $x++) {
            if ($visited[$y, $x]) { continue }
            $ch = $grid[$y][$x]
            if ($ch -eq ' ' -or $ch -eq "`t") { $visited[$y, $x] = $true; continue }

            # BFS flood fill - each cell is visited exactly once total
            $queue = [System.Collections.Generic.Queue[object]]::new()
            $queue.Enqueue(@($y, $x))
            $visited[$y, $x] = $true
            $cells   = [System.Collections.Generic.List[object]]::new()
            $charSet = [System.Collections.Generic.HashSet[char]]::new()
            $minX = $maxX = $x
            $minY = $maxY = $y

            while ($queue.Count -gt 0) {
                $cy, $cx = $queue.Dequeue()
                $cells.Add(@($cy, $cx))
                [void]$charSet.Add($grid[$cy][$cx])
                if ($cx -lt $minX) { $minX = $cx }
                if ($cx -gt $maxX) { $maxX = $cx }
                if ($cy -lt $minY) { $minY = $cy }
                if ($cy -gt $maxY) { $maxY = $cy }

                foreach ($d in $dirs) {
                    $ny = $cy + $d[0]; $nx = $cx + $d[1]
                    if ($ny -ge 0 -and $ny -lt $height -and $nx -ge 0 -and $nx -lt $width -and -not $visited[$ny, $nx]) {
                        $g = $grid[$ny][$nx]
                        if ($g -ne ' ' -and $g -ne "`t") {
                            $visited[$ny, $nx] = $true
                            $queue.Enqueue(@($ny, $nx))
                        }
                    }
                }
            }

            $tokens.Add([pscustomobject]@{
                Id          = $tokenId++
                Cells       = $cells
                BoundingBox = [pscustomobject]@{ X = $minX; Y = $minY; W = ($maxX - $minX + 1); H = ($maxY - $minY + 1) }
                CharCount   = $cells.Count
                CharSet     = -join $charSet
            })
        }
    }

    [pscustomobject]@{
        Width  = $width
        Height = $height
        Lines  = $padded
        Tokens = $tokens
    }
}

function Get-GradientColor {
    param([double]$T, [int[]]$Start, [int[]]$End)
    $r = [int]($Start[0] + ($End[0] - $Start[0]) * $T)
    $g = [int]($Start[1] + ($End[1] - $Start[1]) * $T)
    $b = [int]($Start[2] + ($End[2] - $Start[2]) * $T)
    "$r;$g;$b"
}

function Write-GradientAscii {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $TokenObject,
        [int[]]$StartColor = @(0, 150, 255),
        [int[]]$EndColor   = @(255, 0, 150),
        [ValidateSet('Horizontal', 'Vertical', 'PerToken')]
        [string]$Mode = 'Horizontal'
    )

    $esc = [char]27
    $colorMap = New-Object 'string[,]' $TokenObject.Height, $TokenObject.Width

    switch ($Mode) {
        'Horizontal' {
            foreach ($token in $TokenObject.Tokens) {
                foreach ($cell in $token.Cells) {
                    $y, $x = $cell
                    $t = if ($TokenObject.Width -gt 1) { $x / ($TokenObject.Width - 1) } else { 0 }
                    $colorMap[$y, $x] = Get-GradientColor -T $t -Start $StartColor -End $EndColor
                }
            }
        }
        'Vertical' {
            foreach ($token in $TokenObject.Tokens) {
                foreach ($cell in $token.Cells) {
                    $y, $x = $cell
                    $t = if ($TokenObject.Height -gt 1) { $y / ($TokenObject.Height - 1) } else { 0 }
                    $colorMap[$y, $x] = Get-GradientColor -T $t -Start $StartColor -End $EndColor
                }
            }
        }
        'PerToken' {
            $maxId = [Math]::Max(1, ($TokenObject.Tokens.Count - 1))
            foreach ($token in $TokenObject.Tokens) {
                $tColor = Get-GradientColor -T ($token.Id / $maxId) -Start $StartColor -End $EndColor
                foreach ($cell in $token.Cells) {
                    $y, $x = $cell
                    $colorMap[$y, $x] = $tColor
                }
            }
        }
    }

    for ($y = 0; $y -lt $TokenObject.Height; $y++) {
        $sb = [System.Text.StringBuilder]::new()
        for ($x = 0; $x -lt $TokenObject.Width; $x++) {
            $c = $TokenObject.Lines[$y][$x]
            if ($colorMap[$y, $x]) {
                [void]$sb.Append("$esc[38;2;$($colorMap[$y,$x])m$c$esc[0m")
            } else {
                [void]$sb.Append($c)
            }
        }
        Write-Host $sb.ToString()
    }
}
function Get-TerminalPalette {
    <#
     _____                   _
    |_   _|___ _ _ _ __ __ _| |
      | | / -_) '_| '_ Y _` | |
      |_| \___|_| | .__|__,_|_|
                  |_|
    ___________________________________________________.
    Scope: ascii color Interpolation and SGR Generation
    Repo Path: phellams-utils/helpers/color/terpal.ps1
    ----------.
    DESCRPTION
    ----------.
    Returns A Curred Generated Hastable function with predefined ascii color set to applys Propties, and
    functions to appy or parse ascii pallete and RGB True Color
    - Returned HashTable has two objects
    - parseColor < function - Parses RGB Array @()|string array into SGR string
    - paletteObj < [pscustomobject]
        - Functions:
        - Apply(): applies the color to the text takes, string and Ascii SGR
        - GetFillColor(): < 2 modes Conditional and Gradient
        - GetStaticColor(): Returns Static color SGR
    #>
    # NOTE: Extact this into phellams utils color
    # EXAMPLES:
    # - $terpal = Get-TerminalPalette -ColorPalette @{fill=@(255,10,100)} -ColorMode solid
    # - $terpal.apply.invoke('this value', $terpal.GetFillColor.invoke(10,255))
    # ------------------------------------------------------------------------------
    [cmdletbinding()]
    [alias('terpal')]
    param (
        [hashtable]$ColorPalette,
        [string]$ColorMode,
        [hashtable]$ColorThresholds,
        [int[]]$GradientStart,
        [int[]]$GradientEnd,
        [int]$CurrentValue,
        [int]$MaxValue = 100
    )

    $esc = [char]27
    $reset = "$esc[0m"

    $parseColor = {
        param($Value)
        if ($null -eq $Value) { return $null }
        if ($Value -is [array] -and $Value.Count -ge 3) {
            return "38;2;$([int]$Value[0]);$([int]$Value[1]);$([int]$Value[2])"
        }
        if ($Value -is [int] -or "$Value" -match '^\d+$') {
            return "38;5;$Value"
        }
        return [string]$Value
    }

    $paletteObj = [PSCustomObject]@{
        Apply  = {
            param([string]$Text, [string]$Code)
            $useColor = if ($env:NO_COLOR) { $false } elseif ($null -ne $script:GxColorOn) { $script:GxColorOn } else { -not [Console]::IsOutputRedirected }
            if (-not $useColor -or [string]::IsNullOrWhiteSpace($Code) -or [string]::IsNullOrEmpty($Text)) { return $Text }
            $sgr = if ($Code -match '^\d+$') { "38;5;$Code" } else { $Code }
            return "$esc[$sgr`m$Text$reset"
        }.GetNewClosure()

        GetFillColor = {
            param([int]$Index, [int]$TotalFill)

            if ($ColorMode -eq 'Conditional') {
                $matchingThreshold = $null
                $minKey = [int]::MaxValue
                foreach ($k in $ColorThresholds.Keys) {
                    if ($k -ge $CurrentValue -and $k -lt $minKey) {
                        $minKey = $k
                        $matchingThreshold = $k
                    }
                }
                if ($null -ne $matchingThreshold) {
                    return (& $parseColor $ColorThresholds[$matchingThreshold])
                }
                return $null
            }

            if ($ColorMode -eq 'Gradient') {
                $ratio = 0
                if ($TotalFill -gt 1) { $ratio = $Index / ($TotalFill - 1) }
                $r = [math]::Round($GradientStart[0] + ($GradientEnd[0] - $GradientStart[0]) * $ratio)
                $g = [math]::Round($GradientStart[1] + ($GradientEnd[1] - $GradientStart[1]) * $ratio)
                $b = [math]::Round($GradientStart[2] + ($GradientEnd[2] - $GradientStart[2]) * $ratio)
                return "38;2;$r;$g;$b"
            }

            # Default Solid
            foreach ($k in $ColorPalette.Keys) {
                if ($k -ieq 'Fill') {
                    return (& $parseColor $ColorPalette[$k])
                }
            }
            return $null
        }.GetNewClosure()

        GetStaticColor = {
            param([string]$Key)
            foreach ($k in $ColorPalette.Keys) {
                if ($k -ieq $Key) {
                    return (& $parseColor $ColorPalette[$k])
                }
            }
            return $null
        }.GetNewClosure()
    }

    return $paletteObj
}

function New-kvstring {
    <#
        Helper Function: kvstring|kvstr
        type: Advanced function
        ------------------
        Description: Converts a string with key-value pairs to a key-value string

        * Supports key-value pairs with or without a level prefix
        * Supports nested key-value pairs
        * Supports multiple key-value pairs per string

        Example Usage:
        $message = "This is a {kv:key=value} and {kv:key2=value2}"
        New-kvstring -String $message
    #>
    [CmdletBinding()]
    [Alias('kvstr', 'kvstring', 'ctstrig')]
    param(
        [parameter(Mandatory, Position = 0, ValueFromPipeline)]
        [string]$String
    )
    process {
        # safety check
        if ($null -eq (Get-Command "New-Kvinc" -ErrorAction SilentlyContinue)) {
            Write-Host "ckvstring: Missing dependency: kvinc"
            return
        }

        $pattern = '\{((?<Level>prop|property|meta|metadata|confval|inf|err|wrn|api|git|value|type|key):)?kv:(?<Key>[^=]+)=(?<Value>.*?)\}'
        $finalString = $String

        # Get all matches first
        $allMatches = [regex]::Matches($finalString, $pattern)

        # Process matches from right to left to avoid index shifting issues
        for ($i = $allMatches.Count - 1; $i -ge 0; $i--) {
            $match = $allMatches[$i]
            $Level = $match.Groups['Level'].Value.Trim()
            $key = $match.Groups['Key'].Value
            $value = $match.Groups['Value'].Value.Trim()

            if([string]::IsNullOrEmpty($Level)) {
                $replacement = New-Kvinc -KeyName $key -KeyValue $value
            }else{
                $replacement = New-Kvinc -KeyName $key -KeyValue $value -Type $Level
            }

            $finalString = $finalString.Remove($match.Index, $match.Length).Insert($match.Index, $replacement)
        }

        return $finalString
    }
}

<#
.SYNOPSIS
    Creates a string with a key-value pair in a specific format.
.DESCRIPTION
    Creates a string with a key-value pair in a specific format.
.PARAMETER keyName
    The name of the key.
.PARAMETER KeyValue
    The value of the key.
.PARAMETER type
    The type of the key-value pair.
.EXAMPLE
    New-kvstring -message "This is a test message with a {kv:username=JohnDoe}"
    New-KvString -message "This is a test message with a {kv:username=JohnDoe} and a {prop:kv:userid=12345}"
    New-KvString -message "This is a test message with a {kv:username=JohnDoe} and a {prop:kv:userid=12345} and a {meta:kv:session=abcde"
#>
function New-Kvinc {
    [CmdletBinding()]
    [alias('kvinc')]
    param(
        [parameter(Mandatory, Position = 0)]
        [string]$keyName,

        [parameter(Mandatory, Position = 1)]
        [string]$KeyValue,

        [parameter(Mandatory = $false, Position = 2)]
        [ValidateSet(
            'inf',
            'err',
            'wrn',
            'prop',
            'property',
            'api',
            'git',
            'value',
            'type',
            'key',
            'meta',
            'metadata',
            'confval',
            'none'
        )]
        [string]$type
    )

    if (!$type) {
        $type = 'none'
    }

    $useColor = if ($env:NO_COLOR) { $false } elseif ($null -ne $script:GxColorOn) { $script:GxColorOn } else { -not [Console]::IsOutputRedirected }
    if (-not $useColor) {
        if ($type -eq 'none') {
            return "{ $keyName : $KeyValue }"
        }
        return "{ $($type.ToUpper()) ≡ $keyName : $KeyValue }"
    }

    $esc = [char]27
    $reset = "$esc[0m"
    $p = $script:GxConfig.Palette
    $brk = "${esc}[1;38;5;$($p.kvBracket)m"
    $brkStart = "${brk}{$reset"
    $brkEnd   = "${brk}}$reset"
    $colKey   = "${esc}[1;38;5;$($p.kvKey)m$keyName$reset"
    $colColon = "${brk}:$reset"
    $colVal   = "${esc}[1;38;5;$($p.kvValue)m$KeyValue$reset"

    if ($type -eq 'none') {
        return "$brkStart $colKey $colColon $colVal $brkEnd"
    }

    $tagColor = switch ($type) {
        'inf'   { $p.kvInfo }
        'wrn'   { $p.kvWarn }
        'err'   { $p.kvError }
        default { $p.kvType }
    }
    $colType = "${esc}[1;38;5;${tagColor}m$($type.ToUpper())$reset ≡"

    return "$brkStart $colType $colKey $colColon $colVal $brkEnd"
}

# Example usage:

# $message = "This is a test message with a {kv:username=JohnDoe} and a {prop:kv:userid=12345} and a {meta:kv:session=abcde"
# $result = New-kvstring -message $message

<#
.SYNOPSIS
    Clap - ANSI-aware string concatenation and padding utility.

.DESCRIPTION
    Clap exists for one job: gluing together ANSI/SGR-encoded strings without
    the visible width getting thrown off by invisible escape sequences. Plain
    PadLeft/PadRight count escape codes as characters, which breaks table
    columns, headers, and TUI frames the moment color is involved. Clap
    strips escape sequences only for measurement, pads/truncates against the
    *visible* length, and builds the final line in a single StringBuilder
    pass so redraws are atomic (no partial-width flicker / "tearing").

    Two ways to call it:
      - Strings mode: positional array of strings + parallel Width/Align/PadChar arrays
      - Cells mode:   array of hashtables, one per column, for table-row building

.EXPORTS
    Clap                    Main entry point (alias: New-ClapString)
    Pad-AnsiString           Single-string ANSI-aware pad/truncate
    Get-ClapVisibleLength    Visible (non-escape) character count
    Set-ClapAnsiPattern      Override the escape-sequence regex if needed

.EXAMPLE
    # Plain padding, two columns, ANSI-colored
    $name   = "$($psa.Green)Garvey$($psa.Reset)"
    $status = "$($psa.Red)OFFLINE$($psa.Reset)"
    Clap -Strings $name,$status -Width 20,10 -Align Left,Right

.EXAMPLE
    # Table row via Cells mode (clearer when columns vary in spec)
    Clap -Cells @(
        @{ Text = "$($psa.Cyan)Name$($psa.Reset)";   Width = 20; Align = 'Left'  },
        @{ Text = "$($psa.Yellow)Role$($psa.Reset)"; Width = 12; Align = 'Left'  },
        @{ Text = "$($psa.Green)OK$($psa.Reset)";    Width = 6;  Align = 'Right' }
    ) -Separator ' | '

.EXAMPLE
    # Truncate overflowing cell content with an ellipsis, ANSI codes preserved
    Clap -Cells @(
        @{ Text = "$($psa.Red)A very long status message here$($psa.Reset)"; Width = 15; Truncate = $true }
    )

.EXAMPLE
    # Build a header line, then write it in one shot (atomic / tear-free)
    $line = Clap -Strings "$($psa.Bg.Blue)$($psa.White) RAVENUI $($psa.Reset)" -Width 80 -Align Center -PadChar '═'
    Write-Host $line
#>

# Matches standard CSI SGR sequences: ESC [ ... letter (covers color/style codes)
$script:ClapAnsiPattern = [regex]'\x1B\[[0-9;]*[a-zA-Z]'

function Set-ClapAnsiPattern {
    <#
    .SYNOPSIS
        Override the regex Clap uses to detect/strip escape sequences.
        Useful if you're emitting OSC sequences or non-standard codes.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)]
        [regex]$Pattern
    )
    $script:ClapAnsiPattern = $Pattern
}

function Get-ClapVisibleLength {
    <#
    .SYNOPSIS
        Returns the visible character count of a string, ignoring ANSI escape sequences.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory, ValueFromPipeline, Position = 0)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Text
    )
    process {
        if ([string]::IsNullOrEmpty($Text)) { return 0 }
        ($script:ClapAnsiPattern.Replace($Text, '')).Length
    }
}

function Clap-TruncateAnsi {
    # Internal helper: walk the string char-by-char, copying escape sequences
    # verbatim (they don't count toward MaxVisible) and stopping once the
    # visible-character budget is spent.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$Text,
        [Parameter(Mandatory)]
        [int]$MaxVisible
    )

    if ($MaxVisible -le 0) { return '' }

    $sb = [System.Text.StringBuilder]::new()
    $visibleCount = 0
    $i = 0
    $len = $Text.Length

    while ($i -lt $len -and $visibleCount -lt $MaxVisible) {
        if ($Text[$i] -eq [char]0x1B) {
            $m = $script:ClapAnsiPattern.Match($Text, $i)
            if ($m.Success -and $m.Index -eq $i) {
                [void]$sb.Append($m.Value)
                $i += $m.Length
                continue
            }
        }
        [void]$sb.Append($Text[$i])
        $visibleCount++
        $i++
    }

    $sb.ToString()
}

function Pad-AnsiString {
    <#
    .SYNOPSIS
        Pads or truncates a single (possibly ANSI-encoded) string to a target
        visible width, without the escape sequences throwing off the math.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory, Position = 0)]
        [AllowEmptyString()]
        [string]$Text,

        [Parameter(Mandatory, Position = 1)]
        [int]$Width,

        [ValidateSet('Left', 'Right', 'Center')]
        [string]$Align = 'Left',

        [char]$PadChar = ' ',

        [switch]$Truncate,

        [string]$TruncateSuffix = '…'
    )

    $visibleLen = Get-ClapVisibleLength -Text $Text

    if ($visibleLen -gt $Width) {
        if ($Truncate) {
            $suffixLen = Get-ClapVisibleLength -Text $TruncateSuffix
            $budget = $Width - $suffixLen
            $Text = (Clap-TruncateAnsi -Text $Text -MaxVisible $budget) + $TruncateSuffix
            $visibleLen = Get-ClapVisibleLength -Text $Text
        }
        else {
            # Overflow with no truncation requested: return as-is, uncut.
            return $Text
        }
    }

    $deficit = $Width - $visibleLen
    if ($deficit -le 0) { return $Text }

    switch ($Align) {
        'Left'   { return $Text + ([string]::new($PadChar, $deficit)) }
        'Right'  { return ([string]::new($PadChar, $deficit)) + $Text }
        'Center' {
            $leftLen  = [Math]::Floor($deficit / 2)
            $rightLen = $deficit - $leftLen
            return ([string]::new($PadChar, $leftLen)) + $Text + ([string]::new($PadChar, $rightLen))
        }
    }
}

function Clap {
    <#
    .SYNOPSIS
        Concatenate ANSI/formatted strings with correct visible-width padding,
        in a single pass, for tear-free TUI lines, table rows, and headers.

    .PARAMETER Strings
        Plain mode: array of text segments to join.

    .PARAMETER Width
        Parallel array of target widths per segment (Strings mode). If shorter
        than Strings, the last value repeats. Omit to skip padding entirely.

    .PARAMETER Align
        Parallel array of 'Left' | 'Right' | 'Center' per segment.

    .PARAMETER PadChar
        Parallel array of pad characters per segment. Defaults to space.

    .PARAMETER Cells
        Table mode: array of hashtables, each with optional keys
        Text / Width / Align / PadChar / Truncate. Width defaults to the
        segment's own visible length (no padding) if omitted.

    .PARAMETER Separator
        String inserted between segments/cells. Defaults to empty.

    .PARAMETER Truncate
        Global default for truncation when a segment overflows its width.
        Per-cell 'Truncate' key (Cells mode) overrides this.

    .PARAMETER TruncateSuffix
        Suffix appended when truncating. Defaults to '…'.

    .PARAMETER Raw
        Bypass ANSI-aware padding entirely; just concatenate as-is. Useful
        when segments are already pre-padded and you just need fast joining.
    #>
    [CmdletBinding(DefaultParameterSetName = 'Strings')]
    [OutputType([string])]
    [Alias('New-ClapString')]
    param(
        [Parameter(ParameterSetName = 'Strings', Mandatory, Position = 0, ValueFromPipeline)]
        [string[]]$Strings,

        [Parameter(ParameterSetName = 'Strings')]
        [int[]]$Width,

        [Parameter(ParameterSetName = 'Strings')]
        [string[]]$Align,

        [Parameter(ParameterSetName = 'Strings')]
        [char[]]$PadChar,

        [Parameter(ParameterSetName = 'Cells', Mandatory, Position = 0)]
        [hashtable[]]$Cells,

        [string]$Separator = '',

        [switch]$Truncate,

        [string]$TruncateSuffix = '…',

        [switch]$Raw
    )

    begin {
        $collected = [System.Collections.Generic.List[string]]::new()
    }

    process {
        if ($PSCmdlet.ParameterSetName -eq 'Strings' -and $Strings) {
            foreach ($s in $Strings) { $collected.Add($s) }
        }
    }

    end {
        $sb = [System.Text.StringBuilder]::new()

        if ($PSCmdlet.ParameterSetName -eq 'Cells') {
            for ($idx = 0; $idx -lt $Cells.Count; $idx++) {
                $cell = $Cells[$idx]
                $text = [string]$cell.Text
                $w    = if ($cell.ContainsKey('Width'))   { [int]$cell.Width }    else { Get-ClapVisibleLength $text }
                $al   = if ($cell.ContainsKey('Align'))    { [string]$cell.Align } else { 'Left' }
                $pc   = if ($cell.ContainsKey('PadChar'))  { [char]$cell.PadChar } else { ' ' }
                $tr   = if ($cell.ContainsKey('Truncate')) { [bool]$cell.Truncate } else { $Truncate.IsPresent }

                $ts   = if ($cell.ContainsKey('TruncateSuffix')) { [string]$cell.TruncateSuffix } else { $TruncateSuffix }

                $piece = if ($Raw) {
                    $text
                }
                else {
                    Pad-AnsiString -Text $text -Width $w -Align $al -PadChar $pc -Truncate:$tr -TruncateSuffix $ts
                }

                [void]$sb.Append($piece)
                if ($idx -lt $Cells.Count - 1) { [void]$sb.Append($Separator) }
            }
        }
        else {
            for ($idx = 0; $idx -lt $collected.Count; $idx++) {
                $text = $collected[$idx]

                if ($Raw -or -not $Width -or $Width.Count -eq 0) {
                    [void]$sb.Append($text)
                }
                else {
                    $w  = $Width[[Math]::Min($idx, $Width.Count - 1)]
                    $al = if ($Align   -and $Align.Count   -gt 0) { $Align[[Math]::Min($idx, $Align.Count - 1)] }   else { 'Left' }
                    $pc = if ($PadChar -and $PadChar.Count -gt 0) { $PadChar[[Math]::Min($idx, $PadChar.Count - 1)] } else { ' ' }

                    [void]$sb.Append((Pad-AnsiString -Text $text -Width $w -Align $al -PadChar $pc -Truncate:$Truncate -TruncateSuffix $TruncateSuffix))
                }

                if ($idx -lt $collected.Count - 1) { [void]$sb.Append($Separator) }
            }
        }

        $sb.ToString()
    }
}

# Uncomment if dropping this into a module file instead of dot-sourcing directly:
# Export-ModuleMember -Function Clap, 'Pad-AnsiString', 'Get-ClapVisibleLength', 'Set-ClapAnsiPattern' -Alias 'New-ClapString'
#endregion

#region Embedded ShellDock worker
# BEGIN EMBEDDED SHELLDOCK (source: New-ShellDock.psm1)
function New-ShellDock {
    <#
    .SYNOPSIS
        Runs a script in an isolated runspace with optional terminal progress.
    .DESCRIPTION
        Waits for asynchronous execution, returns its output objects, forwards its
        diagnostic streams, and disposes the pipeline and runspace on every exit.
        The worker inherits the process environment, but not caller variables,
        functions or imported modules. Pass data explicitly and import modules
        inside the script. Progress uses ASCII and is disabled when redirected.
    .PARAMETER ScriptBlock
        Code to execute in the worker runspace.
    .PARAMETER Name
        Progress label. Accepts strings from the pipeline; each starts a new worker.
    .PARAMETER Arguments
        One argument object, preserving the original ShellDock calling convention.
        Arrays and hashtables are passed as a single argument.
    .PARAMETER ArgumentList
        Positional arguments for the script's param block.
    .PARAMETER WorkingDirectory
        Worker location. Defaults to the caller's current filesystem directory.
    .PARAMETER NoProgress
        Suppresses terminal progress. Output and errors are still returned.
    .PARAMETER Stream
        Emits output and diagnostics while the worker runs. Buffered by default.
    .PARAMETER SpinnerFrames
        Nonempty ASCII frames (1-8 printable characters each).
    .PARAMETER RefreshIntervalMilliseconds
        Stream polling and spinner refresh interval; defaults to 100 ms.
    .PARAMETER Color
        Auto (gradient on VT terminals), Plain, or Gradient. NO_COLOR and
        redirection always disable colour. Only progress is coloured.
    .PARAMETER Palette
        Gradient endpoints: @{ Start = '#50b4ff'; End = '#be64ff' }.
    .PARAMETER TimeoutSeconds
        Stops execution after this many seconds. Zero (default) waits indefinitely.
    .PARAMETER ProgressDelayMilliseconds
        Wait before displaying progress, avoiding flicker for short operations.
    .PARAMETER LogName
        Log name used only when -Ql is requested. Defaults to ShellDock.
    .PARAMETER Ql
        Opts into Write-Quicklog start/completion messages; requires that command.
    .EXAMPLE
        New-ShellDock -Name build -ScriptBlock { param($path) Get-Item $path } -Arguments $PWD.Path
    .EXAMPLE
        New-ShellDock -ScriptBlock { param($a, $b) $a + $b } -ArgumentList 2, 3 -NoProgress
    .NOTES
        PowerShell 7.3+. Execution is isolated, not a security sandbox. Script output
        is buffered unless -Stream is supplied; this is not a background job or an interactive
        terminal. Native commands must return their exit code explicitly if needed.
    #>
    [CmdletBinding(DefaultParameterSetName = 'Object')]
    [Alias('shelldock', 'sdock')]
    param(
        [Parameter(Mandatory)] [scriptblock]$ScriptBlock,
        [Parameter(ValueFromPipeline, ValueFromPipelineByPropertyName)] [string]$Name = 'ShellDock',
        [Parameter(ParameterSetName = 'Object')] [AllowNull()] [object]$Arguments,
        [Parameter(ParameterSetName = 'List')] [AllowEmptyCollection()] [object[]]$ArgumentList,
        [string]$WorkingDirectory = $PWD.Path,
        [switch]$NoProgress,
        [switch]$Stream,
        [ValidateNotNullOrEmpty()] [string[]]$SpinnerFrames = @('|', '/', '-', '\'),
        [ValidateRange(25, 2000)] [int]$RefreshIntervalMilliseconds = 100,
        [ValidateSet('Auto', 'Plain', 'Gradient')] [string]$Color = 'Auto',
        [hashtable]$Palette = @{ Start = '#50b4ff'; End = '#be64ff' },
        [ValidateRange(0, 2147483)] [int]$TimeoutSeconds = 0,
        [ValidateRange(0, 60000)] [int]$ProgressDelayMilliseconds = 250,
        [ValidateNotNullOrEmpty()] [string]$LogName = 'ShellDock',
        [switch]$Ql
    )
    begin {
        foreach ($spinnerFrame in $SpinnerFrames) {
            if ($spinnerFrame -notmatch '^[ -~]{1,8}$') { throw 'SpinnerFrames must contain 1-8 printable ASCII characters per frame.' }
        }
        $endpoints = @{}
        foreach ($key in 'Start', 'End') {
            if ($Palette[$key] -notmatch '^#[0-9a-fA-F]{6}$') { throw "Palette.$key must be a #RRGGBB colour." }
            $endpoints[$key] = @(1, 3, 5 | ForEach-Object { [Convert]::ToInt32($Palette[$key].Substring($_, 2), 16) })
        }
        if ($Ql -and -not (Get-Command Write-Quicklog -ErrorAction SilentlyContinue)) {
            throw 'ShellDock -Ql requires Write-Quicklog. Omit -Ql for standalone use.'
        }
    }
    process {
        $worker = $null
        $pipeline = $null
        $pending = $null
        $waitHandle = $null
        $output = [System.Management.Automation.PSDataCollection[psobject]]::new()
        $ui = @{ Drawn = $false; Width = 0 }
        $owner = $PSCmdlet
        # Helpers stay inside the copyable function and run on the caller thread.
        function Clear-ShellDockProgress {
            if ($ui.Drawn) {
                $width = [Math]::Min($ui.Width, [Math]::Max(0, [Console]::WindowWidth - 1))
                [Console]::Write("`r" + (' ' * $width) + "`r")
                $ui.Drawn = $false
            }
        }
        function Write-ShellDockRecords {
            # ReadAll atomically drains each collection: no growing index tables,
            # no repeated records, and no callbacks running on a worker thread.
            if ($output.Count -or $pipeline.Streams.Warning.Count -or $pipeline.Streams.Verbose.Count -or
                $pipeline.Streams.Debug.Count -or $pipeline.Streams.Information.Count -or $pipeline.Streams.Error.Count) {
                Clear-ShellDockProgress
            }
            foreach ($item in $output.ReadAll()) { $owner.WriteObject($item) }
            foreach ($record in $pipeline.Streams.Warning.ReadAll()) { $owner.WriteWarning($record.Message) }
            foreach ($record in $pipeline.Streams.Verbose.ReadAll()) { $owner.WriteVerbose($record.Message) }
            foreach ($record in $pipeline.Streams.Debug.ReadAll()) { $owner.WriteDebug($record.Message) }
            foreach ($record in $pipeline.Streams.Information.ReadAll()) { $owner.WriteInformation($record) }
            foreach ($record in $pipeline.Streams.Error.ReadAll()) { $owner.WriteError($record) }
        }
        $clock = [System.Diagnostics.Stopwatch]::StartNew()
        # Keep progress free of control codes and independent of UI modules/colours.
        $label = [regex]::Replace($Name, '\x1b\[[0-?]*[ -/]*[@-~]|[\x00-\x1f\x7f]', '')
        $label = [regex]::Replace($label, '[^\x20-\x7e]', '?')
        $frame = 0
        $animate = -not $NoProgress -and -not [Console]::IsOutputRedirected -and
                   -not [Console]::IsInputRedirected -and $env:TERM -ne 'dumb'
        $useColor = $animate -and $Color -ne 'Plain' -and $null -eq $env:NO_COLOR -and $Host.UI.SupportsVirtualTerminal
        try {
            $worker = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace()
            $worker.Name = 'ShellDock-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
            $worker.Open()
            [void]$worker.SessionStateProxy.Path.SetLocation($WorkingDirectory)
            # Collect diagnostics in the worker; apply caller stream preferences
            # when replaying them (SilentlyContinue must still populate *Variable).
            foreach ($preference in 'VerbosePreference', 'DebugPreference', 'WarningPreference', 'InformationPreference') {
                $worker.SessionStateProxy.SetVariable($preference, 'Continue')
            }
            $pipeline = [powershell]::Create()
            $pipeline.Runspace = $worker
            [void]$pipeline.AddScript($ScriptBlock.ToString())
            if ($PSCmdlet.ParameterSetName -eq 'List') {
                foreach ($argument in $ArgumentList) { [void]$pipeline.AddArgument($argument) }
            } elseif ($PSBoundParameters.ContainsKey('Arguments')) {
                [void]$pipeline.AddArgument($Arguments)
            }
            if ($Ql) { [void](Write-Quicklog -Name $LogName -Message "Starting $label" -Type Action) }
            $pending = $pipeline.BeginInvoke[psobject, psobject]($null, $output)
            $waitHandle = $pending.AsyncWaitHandle
            while ($true) {
                $completed = $waitHandle.WaitOne($RefreshIntervalMilliseconds)
                if ($Stream) { Write-ShellDockRecords }
                if ($completed) { break }
                if ($TimeoutSeconds -and $clock.Elapsed.TotalSeconds -ge $TimeoutSeconds) {
                    throw [System.TimeoutException]::new("ShellDock '$label' exceeded $TimeoutSeconds seconds.")
                }
                if ($animate -and $clock.ElapsedMilliseconds -ge $ProgressDelayMilliseconds) {
                    # Reserve the final column to avoid wrapping, including on resize.
                    $width = [Math]::Max(0, [Console]::WindowWidth - 1)
                    $text = ' [{0}] {1}  {2:0.0}s' -f $SpinnerFrames[$frame++ % $SpinnerFrames.Count], $label, $clock.Elapsed.TotalSeconds
                    if ($text.Length -gt $width) { $text = $text.Substring(0, $width) }
                    $ui.Width = [Math]::Min($width, [Math]::Max($ui.Width, $text.Length))
                    # Measure/truncate before ANSI encoding; padding stays uncoloured.
                    $rendered = $text
                    if ($useColor) {
                        $builder = [Text.StringBuilder]::new()
                        for ($i = 0; $i -lt $text.Length; $i++) {
                            $fraction = $i / [Math]::Max(1, $text.Length - 1)
                            $rgb = for ($channel = 0; $channel -lt 3; $channel++) {
                                [int][Math]::Round($endpoints.Start[$channel] + ($endpoints.End[$channel] - $endpoints.Start[$channel]) * $fraction)
                            }
                            [void]$builder.Append(('{0}[38;2;{1};{2};{3}m{4}' -f [char]27, $rgb[0], $rgb[1], $rgb[2], $text[$i]))
                        }
                        [void]$builder.Append(([string][char]27 + '[0m'))
                        $rendered = $builder.ToString()
                    }
                    [Console]::Write("`r" + $rendered + (' ' * ($ui.Width - $text.Length)))
                    $ui.Drawn = $true
                }
            }
            # EndInvoke observes terminating failures; preserve all streams first.
            $failure = $null
            try { [void]$pipeline.EndInvoke($pending) } catch { $failure = $_ }
            Clear-ShellDockProgress
            Write-ShellDockRecords
            if ($failure) { $PSCmdlet.ThrowTerminatingError($failure) }
            if ($Ql) { [void](Write-Quicklog -Name $LogName -Message "Completed $label" -Type Complete) }
        } finally {
            try { Clear-ShellDockProgress }
            finally {
                try {
                    if ($pipeline -and $pending -and -not $pending.IsCompleted) { $pipeline.Stop() }
                } finally {
                    try { if ($pipeline) { $pipeline.Dispose() } }
                    finally {
                        try { if ($waitHandle) { $waitHandle.Dispose() } }
                        finally {
                            try { if ($worker) { $worker.Dispose() } }
                            finally { $output.Dispose() }
                        }
                    }
                }
            }
        }
    }
}
# END EMBEDDED SHELLDOCK
#endregion

#region Console output and redaction
function _GxUseColor {
    if ($env:NO_COLOR) { return $false }
    return -not [Console]::IsOutputRedirected
}

function _GxC {
    param([int]$Code, [string]$Text)
    if (-not $script:GxColorOn) { return $Text }
    return ('{0}[38;5;{1}m{2}{0}[0m' -f [char]27, $Code, $Text)
}

function _GxItalic {
    param([string]$Text)
    if (-not $script:GxColorOn -or [string]::IsNullOrEmpty($Text)) { return $Text }
    return ('{0}[3m{1}{0}[23m' -f [char]27, $Text)
}

function _GxTuiGlyphs {
    param([string]$Style = 'Rounded')
    switch ($Style) {
        'Double' { return @{ TopLeft = '╔'; TopRight = '╗'; BottomLeft = '╚'; BottomRight = '╝'; Horizontal = '═'; Vertical = '║'; LeftJoin = '╠'; RightJoin = '╣' } }
        'Thin'   { return @{ TopLeft = '┌'; TopRight = '┐'; BottomLeft = '└'; BottomRight = '┘'; Horizontal = '─'; Vertical = '│'; LeftJoin = '├'; RightJoin = '┤' } }
        default  { return @{ TopLeft = '╭'; TopRight = '╮'; BottomLeft = '╰'; BottomRight = '╯'; Horizontal = '─'; Vertical = '│'; LeftJoin = '├'; RightJoin = '┤' } }
    }
}

function _GxTuiRole {
    param([string]$Role, [string]$Text)
    if (-not $script:GxColorOn -or -not $Role -or $Role -eq 'none') { return $Text }
    $colour = $script:GxConfig.Palette[$Role]
    if ($null -ne $colour) { return _GxC ([int]$colour) $Text }
    return $Text
}

function _GxRgbToXterm {
    param([int]$R, [int]$G, [int]$B)
    $ri = [Math]::Round($R / 255.0 * 5); $gi = [Math]::Round($G / 255.0 * 5); $bi = [Math]::Round($B / 255.0 * 5)
    return [int](16 + (36 * $ri) + (6 * $gi) + $bi)
}

function _GxGradientLines {
    param([string[]]$Lines)
    $raw = @($Lines)
    $g = $script:GxConfig.Tui.Gradient
    if (-not $script:GxColorOn -or -not $g.Enabled -or -not $raw.Count) {
        return $raw
    }

    $tokens = ConvertTo-AsciiTokens -Lines $raw -Connectivity 8
    $map = New-Object 'string[,]' $tokens.Height, $tokens.Width
    $trueColor = $g.ColorMode -eq 'TrueColor' -or ($g.ColorMode -eq 'Auto' -and ($env:COLORTERM -match 'truecolor|24bit' -or $env:TERM -match 'direct'))
    $lastStep = $g.Steps - 1
    $codes = for ($step = 0; $step -le $lastStep; $step++) {
        $rgb = Get-GradientColor -T ($step / $lastStep) -Start $g.Start -End $g.End
        if ($trueColor) { "38;2;$rgb" }
        else {
            $red, $green, $blue = $rgb -split ';'
            '38;5;' + (_GxRgbToXterm $red $green $blue)
        }
    }
    foreach ($token in $tokens.Tokens) {
        foreach ($cell in $token.Cells) {
            $y, $x = $cell
            switch ($g.Mode) {
                'Vertical' { $t = if ($tokens.Height -gt 1) { $y / ($tokens.Height - 1) } else { 0 } }
                'PerToken' { $t = if ($tokens.Tokens.Count -gt 1) { $token.Id / ($tokens.Tokens.Count - 1) } else { 0 } }
                default    { $t = if ($tokens.Width -gt 1) { $x / ($tokens.Width - 1) } else { 0 } }
            }
            $step = [int][Math]::Round($t * $lastStep, [MidpointRounding]::AwayFromZero)
            $map[$y, $x] = $codes[$step]
        }
    }

    $esc = [char]27
    $out = [System.Collections.Generic.List[string]]::new()
    for ($y = 0; $y -lt $tokens.Height; $y++) {
        $sb = [System.Text.StringBuilder]::new()
        $active = ''
        for ($x = 0; $x -lt $tokens.Width; $x++) {
            $code = $map[$y, $x]
            if ($code -ne $active) {
                if ($active) { [void]$sb.Append("$esc[0m") }
                if ($code) { [void]$sb.Append("$esc[${code}m") }
                $active = $code
            }
            [void]$sb.Append($tokens.Lines[$y][$x])
        }
        if ($active) { [void]$sb.Append("$esc[0m") }
        $out.Add($sb.ToString().TrimEnd())
    }
    return $out.ToArray()
}

function _GxWrapPanelLine {
    param([string]$Text, [int]$Width)
    $esc = [char]27
    $row = [System.Text.StringBuilder]::new()
    $style = ''
    $cells = 0
    $sgr = [regex]'\G\x1B\[[0-9;]*m'
    for ($offset = 0; $offset -lt $Text.Length;) {
        $sequence = $sgr.Match($Text, $offset)
        if ($sequence.Success) {
            $value = $sequence.Value
            $offset += $value.Length
            if ($value -in @("$esc[0m", "$esc[m")) { $style = '' }
            else { $style += $value }
            [void]$row.Append($value)
            continue
        }
        $value = [System.Globalization.StringInfo]::GetNextTextElement($Text, $offset)
        $offset += $value.Length
        if ($value -eq "`t") {
            $size = [Math]::Min($Width, 8 - ($cells % 8))
            $value = ' ' * $size
        } else {
            $size = if ($value.Length -eq 1 -and $value[0] -lt 128) { 1 }
                    else { $Host.UI.RawUI.LengthInBufferCells($value) }
        }
        if ($cells + $size -gt $Width -and $cells) {
            $row.ToString() + $(if ($style) { "$esc[0m" }) + (' ' * ($Width - $cells))
            [void]$row.Clear().Append($style)
            $cells = 0
        }
        [void]$row.Append($value)
        $cells += $size
    }
    $row.ToString() + $(if ($style) { "$esc[0m" }) + (' ' * [Math]::Max(0, $Width - $cells))
}

function _GxPanelLines {
    param([object[]]$Content, [string]$Title, [switch]$Gradient, [switch]$Wrap)
    $tui = $script:GxConfig.Tui
    $glyph = _GxTuiGlyphs $tui.BorderStyle
    $terminalWidth = _GxTerminalWidth -Minimum 20
    $width = if ($tui.Width -gt 0) { [int]$tui.Width } else { $terminalWidth }
    $width = [Math]::Min($width, $terminalWidth)
    if ($tui.MaxWidth -gt 0) { $width = [Math]::Min($width, [int]$tui.MaxWidth) }
    $width = [Math]::Max(20, $width)
    $padding = [Math]::Max(0, [Math]::Min([int]$tui.Padding, 8))
    $innerWidth = if ($tui.ShowBorder) { $width - 2 } else { $width }
    $contentWidth = [Math]::Max(1, $innerWidth - (2 * $padding))
    $inset = ' ' * $padding

    $rendered = [System.Collections.Generic.List[string]]::new()
    $dividers = @{}
    foreach ($item in @($Content)) {
        if ($item -is [hashtable] -and $item.Divider) {
            # Reserve two rule cells on the left, one on the right, and the label caps.
            $label = '▌ ' + (_GxClipText $item.Divider ($innerWidth - 7) '…') + ' ▌'
            $dividers[$rendered.Count] = @{
                Label = $label
                Gap = ' ' * $label.Length
                Left = $glyph.LeftJoin + ($glyph.Horizontal * 2)
                Right = ($glyph.Horizontal * ($innerWidth - 2 - $label.Length)) + $glyph.RightJoin
            }
            $rendered.Add('')
            continue
        }
        foreach ($line in @("$item" -split '\r?\n', 0, 'RegexMatch')) {
            $masked = _GxMask $line
            if ($Wrap) {
                foreach ($wrapped in _GxWrapPanelLine -Text $masked -Width $contentWidth) {
                    $rendered.Add((_GxTuiRole $tui.ContentRole $wrapped))
                }
                continue
            }
            $clipped = if ((Get-ClapVisibleLength $masked) -gt $contentWidth) {
                (Clap-TruncateAnsi $masked ([Math]::Max(0, $contentWidth - 1))) + '…' + $(if ($script:GxColorOn) { "$([char]27)[0m" } else { '' })
            } else { $masked }
            $rendered.Add((_GxTuiRole $tui.ContentRole $clipped))
        }
    }
    if (-not $tui.ShowBorder) {
        if ($Title) {
            $heading = _GxTuiRole $tui.TitleRole (_GxClipText (_GxMask $Title) $contentWidth '…')
            $inset + (Pad-AnsiString -Text $heading -Width $contentWidth -Align $tui.TitleAlign).TrimEnd()
        }
        foreach ($line in $rendered) { $inset + $line }
        return
    }

    if (-not $rendered.Count) { $rendered.Add('') }
    $titleText = if ($Title) { ' ' + (_GxClipText (_GxMask $Title) ([Math]::Max(1, $innerWidth - 2)) '…') + ' ' } else { '' }
    $titleLength = $titleText.Length
    $titleAt = switch ($tui.TitleAlign) {
        'Center' { [Math]::Max(0, [Math]::Floor(($innerWidth - $titleLength) / 2)) }
        'Right'  { [Math]::Max(0, $innerWidth - $titleLength - 1) }
        default  { [Math]::Min(1, [Math]::Max(0, $innerWidth - $titleLength)) }
    }
    $leftRule = $glyph.Horizontal * $titleAt
    $rightRule = $glyph.Horizontal * [Math]::Max(0, $innerWidth - $titleAt - $titleLength)
    $topPlain = $glyph.TopLeft + $leftRule + $titleText + $rightRule + $glyph.TopRight
    $bottomPlain = $glyph.BottomLeft + ($glyph.Horizontal * $innerWidth) + $glyph.BottomRight
    $useGradient = $Gradient -and $script:GxColorOn -and $tui.Gradient.Enabled
    if ($useGradient) {
        # Shade the full frame before inserting the independently styled content.
        $gap = ' ' * $innerWidth
        $sidePlain = $glyph.Vertical + $gap + $glyph.Vertical
        $frame = @($topPlain) + (@($sidePlain) * $rendered.Count) + @($bottomPlain)
        foreach ($i in $dividers.Keys) {
            $divider = $dividers[$i]
            $frame[$i + 1] = $divider.Left + $divider.Gap + $divider.Right
        }
        $chrome = @(_GxGradientLines $frame)
        $top = $chrome[0]; $bottom = $chrome[-1]
    } else {
        $top = (_GxTuiRole $tui.BorderRole ($glyph.TopLeft + $leftRule)) + (_GxTuiRole $tui.TitleRole $titleText) + (_GxTuiRole $tui.BorderRole ($rightRule + $glyph.TopRight))
        $bottom = _GxTuiRole $tui.BorderRole $bottomPlain
        $side = _GxTuiRole $tui.BorderRole $glyph.Vertical
    }

    $out = [System.Collections.Generic.List[string]]::new()
    $out.Add($top)
    for ($i = 0; $i -lt $rendered.Count; $i++) {
        $divider = $dividers[$i]
        if ($divider) {
            $label = _GxTuiRole 'label' $divider.Label
            if ($useGradient) { $out.Add($chrome[$i + 1].Replace($divider.Gap, $label)) }
            else {
                $out.Add((_GxTuiRole $tui.BorderRole $divider.Left) + $label + (_GxTuiRole $tui.BorderRole $divider.Right))
            }
            continue
        }
        $line = if ($Wrap) { $rendered[$i] } else {
            Pad-AnsiString -Text $rendered[$i] -Width $contentWidth -Align Left -Truncate
        }
        $body = $inset + $line + $inset
        if ($useGradient) { $out.Add($chrome[$i + 1].Replace($gap, $body)) }
        else { $out.Add($side + $body + $side) }
    }
    $out.Add($bottom)
    return $out.ToArray()
}

function _GxWritePanel {
    param([object[]]$Content, [string]$Title, [switch]$Gradient, [switch]$Wrap, [switch]$PageLog)
    $lines = @(_GxPanelLines -Content $Content -Title $Title -Gradient:$Gradient -Wrap:$Wrap)
    if ($PageLog) {
        $PSNativeCommandUseErrorActionPreference = $false
        $pager = & git config --get pager.log
        $pagerArgs = @()
        $enabled = 'true'
        if ($LASTEXITCODE -eq 0) {
            $enabled = & git config --type=bool --get pager.log 2>$null
            if ($LASTEXITCODE -ne 0) { $pagerArgs += @('-c', "core.pager=$pager") }
        }
        if ($enabled -ne 'false') {
            # Git starts its usual pager and the alias forwards the rendered frame to it.
            $OutputEncoding = [System.Text.UTF8Encoding]::new($false)
            $lines | & git @pagerArgs --paginate -c 'alias.gx-page=!cat' gx-page
            return
        }
    }
    foreach ($line in $lines) { Write-Host $line }
}

function _GxUseTuiPanel {
    return [bool]($script:GxConfig.Tui.Enabled -and -not $script:GxQuiet -and -not $script:GxPassThru -and -not [Console]::IsOutputRedirected)
}

function _GxBeginPanel {
    param([string]$Title)
    $script:GxPanelTitle = $Title
    $script:GxPanelBuffer = [System.Collections.Generic.List[object]]::new()
}

function _GxEmit {
    param([AllowEmptyString()][string]$Text = '')
    if ($script:GxQuiet) { return }
    if ($null -ne $script:GxPanelBuffer) { [void]$script:GxPanelBuffer.Add($Text); return }
    Write-Host $Text
}

function _GxFlushPanel {
    param([switch]$IncludeEmpty, [switch]$Wrap, [switch]$PageLog)
    if ($null -eq $script:GxPanelBuffer) { return }
    $content = $script:GxPanelBuffer.ToArray()
    $title = $script:GxPanelTitle
    $script:GxPanelBuffer = $null
    if ($IncludeEmpty -or $content.Count) {
        _GxWritePanel -Title $title -Content $content -Gradient -Wrap:$Wrap -PageLog:$PageLog
    }
}

function _GxTerminalWidth {
    param([int]$Fallback = 120, [int]$Minimum = 60)
    if ([Console]::IsOutputRedirected) { return [Math]::Min(240, [Math]::Max($Minimum, $Fallback)) }
    try {
        $width = [Console]::WindowWidth
        if ($width -gt 0) { return [Math]::Min(240, [Math]::Max($Minimum, $width)) }
    } catch {}
    return [Math]::Min(240, [Math]::Max($Minimum, $Fallback))
}

function _GxClipText {
    param([string]$Text, [int]$Width, [string]$Suffix = '~')
    if ($Width -le 0) { return '' }
    if ($null -eq $Text -or $Text.Length -le $Width) { return $Text }
    if ($Suffix.Length -ge $Width) { return $Suffix.Substring(0, $Width) }
    return $Text.Substring(0, $Width - $Suffix.Length) + $Suffix
}

function _GxStyleMissingValue {
    param([string]$Text)
    if (-not $script:GxColorOn -or [string]::IsNullOrEmpty($Text)) { return $Text }
    $warn = $script:GxConfig.Palette.warn
    return [regex]::Replace($Text, '(?i)(?<!\w)(not set|unset)(?!\w)', {
        param($Match)
        _GxC $warn $Match.Value
    })
}

function _GxMask {
    param([string]$Text)
    if (-not $Text) { return $Text }
    $t = [regex]::Replace($Text, '(?<=://[^/@:\s]+:)[^@/\s]+(?=@)', '****')
    foreach ($s in $script:GxSecrets) {
        if ($s -and $s.Length -ge 6) { $t = $t.Replace($s, '****') }
    }
    return $t
}

function _GxRow {
    param([string]$Level, [string]$Label, [string]$Value = '', [string]$DisplayValue)
    if ($Level -eq 'fail') { $script:GxOk = $false }
    $mv = _GxMask $Value
    if ($null -ne $script:GxRows) { [void]$script:GxRows.Add([pscustomobject]@{ Level = $Level; Label = $Label.Trim(); Value = $mv }) }
    if ($script:GxQuiet) { return }
    $p = $script:GxConfig.Palette
    switch ($Level) {
        'ok'    { $tag = ' ok ';  $col = $p.ok }
        'warn'  { $tag = 'warn';  $col = $p.warn }
        'fail'  { $tag = 'fail';  $col = $p.err }
        'run'   { $tag = ' .. ';  $col = $p.label }
        'dry'   { $tag = 'dry ';  $col = $p.mode }
        default { $tag = 'info';  $col = $p.dim }
    }
    $shownValue = if ($PSBoundParameters.ContainsKey('DisplayValue')) { _GxMask $DisplayValue } else { $mv }
    $shownValue = _GxStyleMissingValue $shownValue
    _GxEmit (Clap -Strings (' [' + (_GxC $col $tag) + ']'), (_GxC $p.label $Label), $shownValue -Width 7, 16, 0 -Separator ' ')
}

function _GxCommitDisplay {
    param([string]$Text)
    $p = $script:GxConfig.Palette
    if ($Text -notmatch '^(?<hash>[0-9a-f]{7,40}) (?<subject>.+)$') { return (_GxC $p.dim $Text) }
    return ((_GxC $p.hash $Matches.hash) + ' ' + (_GxC $p.subject $Matches.subject))
}

function _GxLine {
    param([string]$Text, [switch]$Commit)
    if ($null -ne $script:GxRows) { [void]$script:GxRows.Add([pscustomobject]@{ Level = 'detail'; Label = ''; Value = (_GxMask $Text) }) }
    if ($script:GxQuiet) { return }
    $masked = _GxMask $Text
    $p = $script:GxConfig.Palette
    if ($Commit) { _GxEmit ('        ' + (_GxCommitDisplay $masked)) }
    else { _GxEmit ('        ' + (_GxC $p.dim $masked)) }
}

function _GxOut {
    # raw (already coloured) line, masked, respecting -Quiet
    param([string]$Text)
    if ($script:GxQuiet) { return }
    _GxEmit (_GxMask $Text)
}

function _GxHeader {
    param([string]$Mode, [string]$Extra = '')
    if ($script:GxQuiet) { return }
    $p = $script:GxConfig.Palette
    if ($null -ne $script:GxPanelBuffer) {
        $script:GxPanelTitle = "gx $($Mode.ToLower())" + $(if ($Extra) { '  ▸  ' + (_GxMask $Extra) } else { '' })
        return
    }
    _GxEmit ''
    _GxEmit (' ' + (_GxC $p.label 'gx') + '  ' + (_GxC $p.mode $Mode.ToLower()) + '  ' +
        (_GxC $p.dim ([string][char]0x25B8)) + ' ' + (_GxMask $Extra))
}
#endregion

#region Command tracing and Git execution
$script:GxTrace     = $false
$script:GxTraceLog  = $null
$script:GxTraceMode = ''
$script:GxDebug = $false
$script:GxDebugCommands = $null
$script:GxInvocationActive = $false

function _GxFormatCommand {
    param([string[]]$ArgList, [string]$Program = 'git')
    return (_GxMask ($Program + ' ' + (($ArgList | ForEach-Object {
        if ($_ -eq '' -or $_ -match '[\s"''`$;&|<>()]') { "'" + ($_ -replace "'", "''") + "'" } else { $_ }
    }) -join ' ')))
}

function _GxDebugCommand {
    # Separate from normal log rows: emit before execution and retain masked data.
    param([string[]]$ArgList, [string]$Program = 'git', [switch]$Planned)
    if (-not $script:GxDebug) { return }
    $command = _GxFormatCommand $ArgList $Program
    $record = [pscustomobject]@{ Seq = $script:GxDebugCommands.Count + 1; Command = $command
        Planned = [bool]$Planned; Dir = $(if ($script:GxDir) { $script:GxDir } else { (Get-Location).Path }) }
    $script:GxDebugCommands.Add($record)
    if (-not $script:GxQuiet) {
        $prefix = if ($Planned) { '[debug:dry]' } else { '[debug]' }
        Write-Host ('  ' + (_GxC $script:GxConfig.Palette.dim $prefix) + ' ' + $command)
    }
}

function _GxTraceLogPath {
    $pth = if ($env:GX_TRACE_LOG) { $env:GX_TRACE_LOG } else { $script:GxConfig.TraceLog }
    if (-not $pth) { return $null }
    return $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($pth)
}

function _GxTrace {
    # Kind: read | write | live | dry (git)  |  file | open (things gx does that are not git)
    param([string[]]$ArgList, [string]$Kind, [int]$Code = 0, [long]$Ms = 0, $Lines = @(), [string]$Text)
    if (-not $script:GxTrace -or $null -eq $script:GxTraceLog) { return }
    $gitKind = $Kind -in 'read', 'write', 'live', 'dry'
    $dir = if ($script:GxDir) { $script:GxDir } else { (Get-Location).Path }
    $cmd = if ($Text) { $Text } else {
        _GxFormatCommand $ArgList
    }
    $cmd = _GxMask $cmd
    $err = @()
    if ($gitKind -and $Kind -ne 'dry' -and $Code -ne 0) { $err = @(@($Lines) | Where-Object { "$_".Trim() } | Select-Object -First 3 | ForEach-Object { _GxMask "$_" }) }
    $rec = [pscustomobject]@{
        Seq = $script:GxTraceLog.Count + 1; Time = (Get-Date).ToString('o'); Action = $script:GxTraceMode; Kind = $Kind; Dir = $dir
        Command = $cmd; ExitCode = $(if ($gitKind -and $Kind -ne 'dry') { $Code } else { $null }); Ms = $Ms; Executed = ($Kind -ne 'dry')
        OutputLines = @($Lines).Count; Error = $err
    }
    [void]$script:GxTraceLog.Add($rec)

    $lf = _GxTraceLogPath
    if ($lf) {
        try {
            $line = '{0}  gx {1}  [{2}]{3}  {4}   ({5})' -f $rec.Time, $rec.Action.ToLower(), $Kind, $(if ($null -ne $rec.ExitCode) { " exit=$($rec.ExitCode) $($Ms)ms" } else { '' }), $cmd, $dir
            [System.IO.File]::AppendAllText($lf, $line + [Environment]::NewLine)
        } catch {
            $message = _GxMask $_.Exception.Message
            $script:GxData['traceLogError'] = $message
            if (-not $script:GxQuiet -and -not $script:GxTraceLogWarned) {
                $script:GxTraceLogWarned = $true
                _GxRow 'warn' 'trace log' "could not append to $lf : $message"
            }
        }
    }
    if ($script:GxQuiet) { return }
    $p = $script:GxConfig.Palette
    # a non-zero exit is often normal for a read (git config --get exits 1 for an unset key): warn colour there, red only for writes/live
    $col = if ($Kind -eq 'dry') { $p.mode } elseif ($gitKind -and $Code -ne 0) { $(if ($Kind -eq 'read') { $p.warn } else { $p.err }) } elseif ($Kind -eq 'write') { $p.label } else { $p.dim }
    $meta = if ($Kind -eq 'dry') { 'not run' } elseif ($gitKind) { ('exit {0}  {1,5} ms' -f $Code, $Ms) } else { '' }
    $dirPart = if ($script:GxDir) { ' ' + (_GxC $p.dim "(in $dir)") } else { '' }
    $line = Clap -Strings ('  [' + (_GxC $p.dim 'trace') + ']'), (_GxC $p.dim ('#' + $rec.Seq.ToString('00'))), (_GxC $col $Kind), (_GxC $col $meta), ($cmd + $dirPart) -Width 9, 3, 5, 16, 0 -Separator ' '
    _GxEmit $line.TrimEnd()
    foreach ($e in $err) { _GxEmit ('                 ' + (_GxC $col '! ') + $e) }
}

function _GxTraceSummary {
    if (-not $script:GxTrace -or $null -eq $script:GxTraceLog) { return }
    $all = @($script:GxTraceLog)
    $git = @($all | Where-Object { $_.Kind -in 'read', 'write', 'live', 'dry' })
    $script:GxData['trace'] = $all
    if ($script:GxQuiet) { return }
    $p = $script:GxConfig.Palette
    $ms = ($git | Measure-Object -Property Ms -Sum).Sum
    $nz = @($git | Where-Object { $_.Executed -and $_.ExitCode -ne 0 })
    $nzW = @($nz | Where-Object { $_.Kind -ne 'read' }).Count
    $rd = @($git | Where-Object Kind -eq 'read').Count; $wr = @($git | Where-Object Kind -eq 'write').Count
    $lv = @($git | Where-Object Kind -eq 'live').Count; $dr = @($git | Where-Object Kind -eq 'dry').Count
    _GxEmit ('  [' + (_GxC $p.dim 'trace') + '] ' + "$($git.Count) git command(s): $rd read, $wr write, $lv live, $dr dry-run (not executed); " +
                $(if ($nz.Count) { _GxC $(if ($nzW) { $p.err } else { $p.warn }) "$($nz.Count) exited non-zero" } else { '0 exited non-zero' }) + ", $ms ms in git")
    if ($nz.Count -and -not $nzW) { _GxEmit ('          ' + (_GxC $p.dim '(reads often exit 1 by design: git config --get on an unset key, rev-parse --verify on a missing ref)')) }
}

function _GxGitOutputLine {
    param($Record)
    $text = if ($Record -is [System.Management.Automation.ErrorRecord]) { $Record.Exception.Message } else { "$Record" }
    if ($text.Contains("`r")) { $text = ($text -split "`r" | Where-Object { $_ } | Select-Object -Last 1) }
    if ($null -eq $text) { return '' }
    $text -replace '\x1b\[[0-9;?]*[ -/]*[@-~]', ''
}

function _GxSpinnerOpts {
    $sp = $script:GxConfig.Spinner
    $frames = if ($sp -and $sp.Types -and $sp.Types.ContainsKey($sp.Type)) { @($sp.Types[$sp.Type]) } else { @('|', '/', '-', '\') }
    $interval = if ($sp -and $sp.IntervalMs -ge 25 -and $sp.IntervalMs -le 2000) { [int]$sp.IntervalMs } else { 100 }
    $noProg = $script:GxQuiet -or ($sp -and -not $sp.Enabled)
    return @{ Frames = $frames; IntervalMs = $interval; NoProgress = $noProg }
}

function _GxGit {
    # Captured git call. -Mutating calls are printed instead of run under -DryRun.
    param([string[]]$ArgList, [switch]$Mutating, [string]$Activity, [string[]]$InputLines, [switch]$PreserveSgr)
    $ErrorActionPreference = 'Continue'
    $PSNativeCommandUseErrorActionPreference = $false     # we read exit codes ourselves
    $pre = if ($script:GxDir) { @('-C', $script:GxDir) } else { @() }
    _GxDebugCommand (@($pre) + $ArgList) -Planned:($Mutating -and $script:GxDry)
    if ($Mutating -and $script:GxDry) {
        $shown = ($ArgList | ForEach-Object { if ($_ -eq '' -or $_ -match '\s') { "'$_'" } else { $_ } }) -join ' '
        _GxRow 'dry' 'git' $shown
        _GxTrace $ArgList 'dry'
        return [pscustomobject]@{ Ok = $true; Code = 0; Lines = @(); Text = '' }
    }
    $sw    = [System.Diagnostics.Stopwatch]::StartNew()
    $activityName = _GxFirst $Activity $ArgList[0]
    if ($activityName -in 'add', 'commit', 'clone', 'fetch', 'pull', 'push') {
        # Only native Git runs in the worker. Keep gx state, masking, tracing and
        # result handling in this runspace; pass argv as data, never as code.
        $request = @{ Prefix = @($pre); Args = $ArgList }
        $captured = [System.Collections.Generic.List[string]]::new()
        $status = @{ Code = 1 }
        $spOpts = _GxSpinnerOpts
        New-ShellDock -Stream -Name ("git $activityName") -NoProgress:$spOpts.NoProgress -SpinnerFrames $spOpts.Frames -RefreshIntervalMilliseconds $spOpts.IntervalMs -Arguments $request -ScriptBlock {
            param($request)
            $ErrorActionPreference = 'Continue'
            $PSNativeCommandUseErrorActionPreference = $false
            $prefix = $request.Prefix
            $gitArgs = $request.Args
            & git @prefix @gitArgs 2>&1 | ForEach-Object {
                [pscustomobject]@{ Kind = 'output'; Value = $_ }
            }
            [pscustomobject]@{ Kind = 'exit'; Value = $LASTEXITCODE }
        } | ForEach-Object {
            if ($_.Kind -eq 'exit') { $status.Code = $_.Value }
            else {
                $line = _GxGitOutputLine $_.Value
                $captured.Add($line)
                # Mask and record on the caller thread before anything is printed.
                if ($line.Trim()) { _GxLine $line }
            }
        }
        $raw = $captured.ToArray()
        $code = $status.Code
    } elseif ($InputLines.Count) {
        $OutputEncoding = [System.Text.UTF8Encoding]::new($false)
        $raw = $InputLines | & git @pre @ArgList 2>&1
        $code = $LASTEXITCODE
    } else {
        $raw = & git @pre @ArgList 2>&1
        $code = $LASTEXITCODE
    }
    $sw.Stop()
    $lines = @($raw | ForEach-Object {
        if ($PreserveSgr) {
            $t = if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.Exception.Message } else { "$_" }
            if ($t.Contains("`r")) { $t = ($t -split "`r" | Where-Object { $_ } | Select-Object -Last 1) }
            if ($null -eq $t) { '' } else { $t -replace '\x1b\[[0-9;?]*[ -/]*(?!m)[@-~]', '' }
        } else {
            _GxGitOutputLine $_
        }
    })
    if ($script:GxTrace) { _GxTrace $ArgList $(if ($Mutating) { 'write' } else { 'read' }) $code $sw.ElapsedMilliseconds $lines }
    return [pscustomobject]@{ Ok = ($code -eq 0); Code = $code; Lines = $lines; Text = ($lines -join "`n") }
}

function _GxGitLive {
    # Not captured: git writes to the terminal itself (colour + pager).
    param([string[]]$ArgList)
    $resumePanel = $null -ne $script:GxPanelBuffer
    $panelTitle = $script:GxPanelTitle
    if ($resumePanel) { _GxFlushPanel -IncludeEmpty }
    $pre = if ($script:GxDir) { @('-C', $script:GxDir) } else { @() }
    _GxDebugCommand (@($pre) + $ArgList)
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $code = 1
    try {
        & git @pre @ArgList
        $code = $LASTEXITCODE
    } finally {
        $sw.Stop()
        if ($resumePanel) { _GxBeginPanel $panelTitle }
    }
    if ($script:GxTrace) { _GxTrace $ArgList 'live' $code $sw.ElapsedMilliseconds }
    if ($code -ne 0) { $script:GxOk = $false }
}

function _GxGitLines {
    # Read helpers and completions should never treat Git errors as data.
    param([string[]]$ArgList)
    $result = _GxGit $ArgList
    if ($result.Ok) { $result.Lines | Where-Object { $_ -and $_.Trim() } }
}

function _GxFirst {
    foreach ($v in $args) { if ($v -is [string] -and $v.Trim()) { return $v } }
    return $null
}

function _GxInRepo {
    $r = _GxGit @('rev-parse', '--show-toplevel')
    if ($r.Ok -and $r.Lines.Count) { return $r.Lines[0] }
    return $null
}

function _GxCurrentBranch {
    $r = _GxGit @('symbolic-ref', '--short', '-q', 'HEAD')
    if ($r.Ok -and $r.Lines.Count) { return $r.Lines[0] }
    return $null
}

function _GxRemoteUrl {
    # Raw configured url. 'git remote get-url' expands url.<base>.insteadOf, which would hide what is really stored.
    param([string]$Remote)
    $r = _GxGit @('config', '--get-all', "remote.$Remote.url")
    if ($r.Ok -and $r.Lines.Count) { return $r.Lines[0] }
    return $null
}

function _GxRefExists {
    param([string]$Ref)
    return (_GxGit @('rev-parse', '--verify', '-q', '--end-of-options', $Ref)).Ok
}

function _GxDefaultBranch {
    $r = _GxGit @('symbolic-ref', '--short', '-q', 'refs/remotes/origin/HEAD')
    if ($r.Ok -and $r.Lines.Count) { return ($r.Lines[0] -replace '^origin/', '') }
    foreach ($b in 'main', 'master') { if (_GxRefExists "refs/heads/$b") { return $b } }
    foreach ($b in 'main', 'master') { if (_GxRefExists "refs/remotes/origin/$b") { return $b } }
    return $script:GxConfig.Branch
}
#endregion

#region Remote URL parsing
function _GxParseUrl {
    param([string]$Url)
    if (-not $Url) { return $null }
    $u = $Url.Trim()
    $m = [regex]::Match($u, '^(?<scheme>https?|ssh)://(?:(?<cred>[^@/]+)@)?(?<host>[^/:@]+)(?::(?<port>\d+))?/(?<path>.+?)(?:\.git)?/?$')
    $scheme = $null
    if ($m.Success) {
        $scheme = $m.Groups['scheme'].Value.ToLower()
    } else {
        # scp-like: git@host:ns/repo.git  (host must contain a dot so C:\path is not matched)
        $m = [regex]::Match($u, '^(?:(?<cred>[^@/:]+)@)?(?<host>[^/:@\\]+\.[^/:@\\]+):(?!//)(?<path>.+?)(?:\.git)?/?$')
        if (-not $m.Success) { return $null }
        $scheme = 'ssh'
    }
    $hostName = $m.Groups['host'].Value
    $port     = $m.Groups['port'].Value
    $path     = $m.Groups['path'].Value.Trim('/')
    $segs     = $path -split '/'
    $repo     = $segs[$segs.Count - 1]
    $ns       = ''
    if ($segs.Count -gt 1) { $ns = ($segs[0..($segs.Count - 2)]) -join '/' }

    $cred = $m.Groups['cred'].Value
    $usr = ''; $hasTok = $false; $tok = ''
    if ($cred -like '*:*') { $usr = $cred.Substring(0, $cred.IndexOf(':')); $hasTok = $true; $tok = [uri]::UnescapeDataString($cred.Substring($cred.IndexOf(':') + 1)) }
    else { $usr = $cred }

    $server = $hostName
    if ($port -and $scheme -ne 'ssh') { $server = "${hostName}:$port" }

    return [pscustomobject]@{
        Scheme = $scheme; Server = $server; Namespace = $ns; Repo = $repo
        Path = $path; User = $usr; HasToken = $hasTok; Token = $tok
        Clean = "https://$server/$path.git"
    }
}
#endregion

#region Provider and credential setup helpers
function _GxCheckParts {
    # Values end up in a URL and in a shell helper: validate strictly. Returns @(label, message) or $null.
    param([string]$Server, [string]$TokenVar, [string]$User, [string]$Ns, [string]$Name, [switch]$NoToken)
    if (-not $Server)   { return @('server', 'unknown server - pass -Server host') }
    if (-not $TokenVar -and -not $NoToken) { return @('token var', 'pass -TokenVar for a custom provider') }
    if ($Server   -notmatch '^[A-Za-z0-9.-]+(:\d+)?$')                          { return @('server', "invalid: $Server") }
    if ($TokenVar -and $TokenVar -notmatch '^[A-Za-z_][A-Za-z0-9_]*$')           { return @('token var', "invalid: $TokenVar") }
    if ($User     -notmatch '^[A-Za-z0-9._-]+$')                                { return @('user', "invalid: $User") }
    if ($Ns       -notmatch '^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$')             { return @('namespace', "invalid: $Ns") }
    if ($Name     -notmatch '^[A-Za-z0-9._-]+$')                                { return @('repo name', "invalid: $Name  (pass -Name)") }
    return $null
}

function _GxInferType {
    param([string]$Server, [string]$Default)
    if (-not $Server) { return $Default }
    foreach ($k in 'github', 'gitlab', 'gitea', 'forgejo') {
        $sv = $script:GxConfig.Providers[$k].Server
        if ($sv -and $sv -eq $Server) { return $k }
    }
    if ($script:GxConfig.Hosts.ContainsKey($Server)) { return $script:GxConfig.Hosts[$Server] }
    return $Default
}

function _GxTokenGate {
    # Confirms the token env var exists for Env/Url storage. Under -DryRun it only warns.
    param([string]$TokenVar, [string]$Storage)
    if ($Storage -eq 'Manager') { return [pscustomobject]@{ Ok = $true; Tok = $null } }
    $tok  = [Environment]::GetEnvironmentVariable($TokenVar)
    $need = $Storage -in 'Env', 'Url'
    if ($need -and -not $tok) {
        if ($script:GxDry) {
            _GxRow 'warn' 'token' ('$env:' + $TokenVar + ' is not set (continuing: dry run)')
            return [pscustomobject]@{ Ok = $true; Tok = $null }
        }
        _GxRow 'fail' 'token' ('$env:' + $TokenVar + ' is not set in this session - assign $env:' + $TokenVar + ' in PowerShell, or use -TokenStorage Manager')
        return [pscustomobject]@{ Ok = $false; Tok = $null }
    }
    if ($need) {
        $script:GxSecrets += $tok
        $script:GxSecrets += [uri]::EscapeDataString($tok)
        _GxRow 'ok' 'token' ('$env:' + $TokenVar + ' is set')
    }
    return [pscustomobject]@{ Ok = $true; Tok = $tok }
}

function _GxReplacePushUrls {
    param([string]$Remote, [string[]]$Urls)
    $key = "remote.$Remote.pushurl"
    $unset = _GxGit @('config', '--local', '--unset-all', $key) -Mutating
    if (-not $unset.Ok -and $unset.Code -ne 5) { _GxRow 'fail' 'push url' $unset.Text; return $false }
    foreach ($url in $Urls) {
        $added = _GxGit @('config', '--local', '--add', $key, $url) -Mutating
        if (-not $added.Ok) { _GxRow 'fail' 'push url' $added.Text; return $false }
    }
    return $true
}

function _GxMigratePushUrls {
    param([string]$Remote, [string[]]$Urls)
    $cleaned = @($Urls | ForEach-Object { $_ -replace '^(https?://)[^/@]+:[^/@]*@', '$1' })
    for ($i = 0; $i -lt $Urls.Count; $i++) {
        if ($Urls[$i] -cne $cleaned[$i]) {
            if (-not (_GxReplacePushUrls $Remote $cleaned)) { return $false }
            _GxRow 'ok' 'push url' 'credentials stripped from existing push url(s)'
            return $true
        }
    }
    if ($Urls.Count) { _GxRow 'info' 'push url' ($Urls -join ', ') }
    return $true
}

function _GxSetHelper {
    # Host-scoped, local credential helper. Env: install; Url/Manager: remove ours. Returns $true on success.
    param([string]$Server, [string]$User, [string]$TokenVar, [string]$Storage)
    $key = "credential.https://$Server.helper"
    $existing = _GxGit @('config', '--local', '--get-all', $key)
    if ($Storage -eq 'Env') {
        $command = _GxHelperCmd $User $TokenVar
        if ($existing.Lines.Count -ne 2 -or $existing.Lines[0] -ne '' -or $existing.Lines[1] -cne $command) {
            if ($existing.Ok) {
                $removed = _GxGit @('config', '--local', '--unset-all', $key) -Mutating
                if (-not $removed.Ok -and $removed.Code -ne 5) { _GxRow 'fail' 'helper' $removed.Text; return $false }
            }
            $g1 = _GxGit @('config', '--local', '--add', $key, '') -Mutating     # empty entry resets inherited helpers (e.g. GCM)
            $g2 = _GxGit @('config', '--local', '--add', $key, $command) -Mutating
            if (-not ($g1.Ok -and $g2.Ok)) { _GxRow 'fail' 'helper' ($g1.Text + $g2.Text); return $false }
        }
        _GxRow 'ok' 'helper' ('env: $env:' + $TokenVar + '  (user ' + $User + ', host ' + $Server + ')')
    } else {
        if ($existing.Ok) {
            $removed = _GxGit @('config', '--local', '--unset-all', $key) -Mutating
            if (-not $removed.Ok -and $removed.Code -ne 5) { _GxRow 'fail' 'helper' $removed.Text; return $false }
        }
        if ($Storage -eq 'Manager') { _GxRow 'ok' 'helper' 'local helper removed - global credential manager applies' }
    }
    return $true
}
#endregion

#region Setup
function _GxSetup {
    param([hashtable]$o)
    $root = _GxInRepo
    if (-not $root) {
        _GxHeader 'setup'
        _GxRow 'fail' 'repo' 'not inside a git repository  (gx init / gx clone)'
        return
    }

    $remote = _GxFirst $o.Remote 'origin'
    if ($remote -notmatch '^[A-Za-z0-9._-]+$') { _GxHeader 'setup'; _GxRow 'fail' 'remote' "invalid remote name: $remote"; return }

    # ---- existing remote -------------------------------------------------
    $configuredUrls = (_GxGit @('config', '--get-all', "remote.$remote.url")).Lines
    $exRaw = $configuredUrls[0]
    $ex    = _GxParseUrl $exRaw

    # ---- resolve provider / identity -------------------------------------
    $type = $o.Type
    $existingType = if ($ex) { _GxInferType $ex.Server 'custom' } else { $null }
    $sourceServer = _GxFirst $o.Server $(if ($ex) { $ex.Server })
    if (-not $o.TypeBound -and $sourceServer) { $type = _GxInferType $sourceServer $type }
    $prov = $script:GxConfig.Providers[$type]
    # An explicit provider change selects that provider's server, rather than
    # accidentally installing its credentials on the existing provider's host.
    $keepExisting = $ex -and (-not $o.TypeBound -or $existingType -eq $type)
    $server = _GxFirst $o.Server $(if ($keepExisting) { $ex.Server } else { $prov.Server })
    $tokenVar = if ($o.TokenVar) { $o.TokenVar }
                elseif ($prov.TokenVarConfigured) { $prov.TokenVar }
                else { _GxFirst (_GxHelperVar $server) $prov.TokenVar }
    $user     = _GxFirst $o.User $env:GX_USER $script:GxConfig.User
    $ns       = _GxFirst $o.Namespace $(if ($ex) { $ex.Namespace }) $env:GX_NAMESPACE $script:GxConfig.Namespace $user
    $folder   = (Split-Path -Leaf $root).ToLower() -replace '\s+', '-'
    $name     = _GxFirst $o.Name $(if ($ex) { $ex.Repo }) $folder

    _GxHeader 'setup' $type
    $bad = _GxCheckParts $server $tokenVar $user $ns $name -NoToken:($o.TokenStorage -eq 'Manager')
    if ($bad) { _GxRow 'fail' $bad[0] $bad[1]; return }

    # Validate explicit push credentials before changing the remote or helper. Env/Manager
    # storage promises credential-free HTTP URLs; Url is the deliberate opt-in exception.
    if ($o.PushUrl -and $o.TokenStorage -ne 'Url' -and $o.PushUrl -match '(?i)^https?://[^/@\s]+@') {
        _GxRow 'fail' 'push url' 'contains HTTP credentials; use a clean URL or explicitly select -TokenStorage Url'
        return
    }

    $newClean = "https://$server/$ns/$name.git"
    _GxRow 'ok' 'resolved' "$ns/$name @ $server"

    # ---- guard: don't silently repoint origin -----------------------------
    $repoint = $exRaw -and ((-not $ex) -or ($ex.Server -ne $server) -or ($ex.Path -ne "$ns/$name"))
    $resetRoutes = $repoint -or ($o.Force -and ($o.TypeBound -or $o.Server))
    $replaceUrls = $repoint -or ($resetRoutes -and $configuredUrls.Count -gt 1)
    if ($repoint -and -not $o.Force) {
        _GxRow 'fail' $remote ("exists and differs: " + $exRaw + "  ->  " + $newClean)
        _GxLine 'host or repo changed - re-run with -Force if that is intended'
        return
    }

    $currentBranch = _GxCurrentBranch
    $branch = _GxFirst $o.Branch $currentBranch $(if ($o.Push) { $script:GxConfig.Branch })
    if ($o.Branch -and -not (_GxGit @('check-ref-format', "refs/heads/$branch")).Ok) {
        _GxRow 'fail' 'branch' "invalid: $branch"
        return
    }

    # ---- token ------------------------------------------------------------
    $tg = _GxTokenGate $tokenVar $o.TokenStorage
    if (-not $tg.Ok) { return }
    $tok = $tg.Tok

    # ---- origin -----------------------------------------------------------
    $url = $newClean
    if ($o.TokenStorage -eq 'Url') {
        $t = if ($tok) { [uri]::EscapeDataString($tok) } else { 'TOKEN' }
        $url = "https://$([uri]::EscapeDataString($user)):$t@$server/$ns/$name.git"
        _GxRow 'warn' 'storage' 'Url: token is written in plaintext to .git/config'
    }

    if ($exRaw -eq $url -and -not $replaceUrls) {
        _GxRow 'ok' $remote "$url  (unchanged)"
    } else {
        $g = if ($replaceUrls) { _GxGit @('config', '--local', '--replace-all', "remote.$remote.url", $url) -Mutating }
             elseif ($exRaw) { _GxGit @('remote', 'set-url', $remote, $url) -Mutating }
             else        { _GxGit @('remote', 'add', $remote, $url) -Mutating }
        if (-not $g.Ok) { _GxRow 'fail' $remote $g.Text; return }
        if ($exRaw) { _GxRow 'ok' $remote "$exRaw  ->  $url" } else { _GxRow 'ok' $remote "$url  (added)" }
        if ($ex -and $ex.HasToken -and $o.TokenStorage -ne 'Url') { _GxRow 'ok' 'migrated' 'embedded credentials stripped from origin URL' }
    }

    if ($exRaw -and ($resetRoutes -or -not (_GxGit @('config', '--get-all', "remote.$remote.fetch")).Ok)) {
        $g = _GxGit @('config', '--local', '--replace-all', "remote.$remote.fetch", "+refs/heads/*:refs/remotes/$remote/*") -Mutating
        if (-not $g.Ok) { _GxRow 'fail' 'fetch refspec' $g.Text; return }
    }
    if ($resetRoutes) {
        # Destination-specific overrides from the previous repository must not redirect a push.
        foreach ($key in 'push', 'mirror') {
            $g = _GxGit @('config', '--local', '--unset-all', "remote.$remote.$key") -Mutating
            if (-not $g.Ok -and $g.Code -ne 5) { _GxRow 'fail' "remote $key" $g.Text; return }
        }
    }

    # ---- credential helper (host-scoped, local) ---------------------------
    if (-not (_GxSetHelper $server $user $tokenVar $o.TokenStorage)) { return }
    _GxApplyIdentity $server
    if (-not $script:GxOk) { return }

    # ---- push url ---------------------------------------------------------
    $cur = _GxGit @('config', '--local', '--get-all', "remote.$remote.pushurl")
    if ($o.PushUrl) {
        if (-not (_GxReplacePushUrls $remote @($o.PushUrl))) { return }
        $pushTarget = _GxParseUrl $o.PushUrl
        if ($o.TokenStorage -eq 'Env' -and $pushTarget.Scheme -eq 'https' -and $pushTarget.Server -ne $server) {
            $pushProvider = _GxInferType $pushTarget.Server 'custom'
            $pushToken = $script:GxConfig.Providers[$pushProvider].TokenVar
            $pushHelper = _GxGit @('config', '--get-all', "credential.https://$($pushTarget.Server).helper")
            if (-not $pushHelper.Ok -and $pushToken -and [Environment]::GetEnvironmentVariable($pushToken)) {
                if (-not (_GxSetHelper $pushTarget.Server $user $pushToken 'Env')) { return }
            }
        }
        _GxRow 'ok' 'push url' $o.PushUrl
    } elseif ($resetRoutes) {
        $g = _GxGit @('config', '--local', '--unset-all', "remote.$remote.pushurl") -Mutating
        if (-not $g.Ok -and $g.Code -ne 5) { _GxRow 'fail' 'push url' $g.Text; return }
        _GxRow 'ok' 'push url' '(same as fetch)'
    } elseif (-not $cur.Ok) {
        _GxRow 'info' 'push url' '(same as fetch)'
    } elseif ($o.TokenStorage -eq 'Url') {
        _GxRow 'info' 'push url' ($cur.Lines -join ', ')
    } elseif (-not (_GxMigratePushUrls $remote $cur.Lines)) {
        return
    }
    if (-not $script:GxDry -and ($resetRoutes -or $o.PushUrl)) {
        $effectiveUrls = (_GxGit @('config', '--get-all', "remote.$remote.url")).Lines
        $effectivePushUrls = (_GxGit @('config', '--get-all', "remote.$remote.pushurl")).Lines
        if (($resetRoutes -and ($effectiveUrls.Count -ne 1 -or $effectiveUrls[0] -cne $url)) -or
            ($o.PushUrl -and ($effectivePushUrls.Count -ne 1 -or $effectivePushUrls[0] -cne $o.PushUrl)) -or
            (-not $o.PushUrl -and $effectivePushUrls.Count)) {
            _GxRow 'fail' 'remote' "another Git config scope still supplies a fetch or push URL for $remote"
            return
        }
    }

    # ---- mirror (configured by 'gx mirror') ---------------------------------
    $mUrl = _GxRemoteUrl 'mirror'
    if ($mUrl) { _GxRow 'info' 'mirror' $mUrl } else { _GxRow 'info' 'mirror' 'not configured  (gx mirror <url>)' }

    # ---- push -----------------------------------------------------------------
    $pushed = $false
    if ($o.Push) {
        if (-not (_GxRefExists 'HEAD')) {
            _GxRow 'warn' 'push' 'no commits yet - nothing to push (gx commit first)'
        } else {
            $ref = "refs/heads/$branch"
            $ctx = if ($script:GxDry) { @{ Type = $type; TokenVar = $tokenVar; Ns = $ns } }
                   else { _GxRemoteCtx $remote -Push }
            $pushed = _GxDoPush @('-u', '--', $remote, "${ref}:$ref") $ctx
        }
    }
    if ($branch -and ($branch -eq $currentBranch -or (_GxRefExists "refs/heads/$branch"))) {
        $tracking = (_GxGit @('config', '--get', "branch.$branch.remote")).Text.Trim()
        if ($pushed -or -not $tracking -or $o.Branch -or ($resetRoutes -and ($tracking -eq $remote -or $remote -eq 'origin'))) {
            $merge = (_GxGit @('config', '--get', "branch.$branch.merge")).Text.Trim()
            if (-not $pushed -and ($tracking -ne $remote -or -not $merge)) {
                foreach ($pair in @(@('remote', $remote), @('merge', "refs/heads/$branch"))) {
                    $g = _GxGit @('config', '--local', '--replace-all', "branch.$branch.$($pair[0])", $pair[1]) -Mutating
                    if (-not $g.Ok) { _GxRow 'fail' 'upstream' $g.Text; return }
                }
                _GxRow 'ok' 'upstream' "$remote/$branch"
            }
            $pushRemote = _GxFirst (_GxGit @('config', '--get', "branch.$branch.pushRemote")).Text (_GxGit @('config', '--get', 'remote.pushDefault')).Text
            if ($pushRemote -and $pushRemote -ne $remote) {
                $g = _GxGit @('config', '--local', '--replace-all', "branch.$branch.pushRemote", $remote) -Mutating
                if (-not $g.Ok) { _GxRow 'fail' 'push remote' $g.Text; return }
            }
        }
    }
}
#endregion

#region Init
function _GxInit {
    param([hashtable]$o)
    _GxHeader 'init' (Split-Path -Leaf (Get-Location).Path)
    $root = _GxInRepo
    if ($root) {
        _GxRow 'info' 'git init' "already a repository ($root) - skipped"
    } else {
        $br = _GxFirst $o.Branch $script:GxConfig.Branch
        if ($br -notmatch '^[A-Za-z0-9._/-]+$') { _GxRow 'fail' 'branch' "invalid: $br"; return }
        $g = _GxGit @('init', '-q', '-b', $br) -Mutating
        if (-not $g.Ok) {                                   # git < 2.28 has no -b
            [void](_GxGit @('init', '-q') -Mutating)
            $g = _GxGit @('symbolic-ref', 'HEAD', "refs/heads/$br") -Mutating
        }
        if (-not $g.Ok) { _GxRow 'fail' 'git init' $g.Text; return }
        if (-not $script:GxDry) { _GxRow 'ok' 'git init' "branch $br" }
        $root = (Get-Location).Path
    }

    # ---- scaffolds (before the first commit, so the ignore rules apply to it) -----
    if (-not $o.NoIgnore) {
        $explicit = @($o.Gitignore | Where-Object { $_ })
        $names = @()
        if ($explicit.Count) { $names = @($script:GxConfig.Gitignore.Default) + $explicit }
        elseif (-not (Test-Path -LiteralPath (Join-Path $root '.gitignore'))) { $names = @($script:GxConfig.Gitignore.Default) }
        if ($names.Count) { _GxScaffoldIgnore $root @($names | Select-Object -Unique) }
    }
    _GxScaffoldFiles $root (_GxFirst $o.Name (Split-Path -Leaf $root)) ([bool]$o.Readme) $o.License
    if (-not $script:GxOk) { return }
    if ($script:GxDry -and -not (_GxInRepo)) {
        _GxRow 'info' 'dry run' 'stops here: the next steps need the repository to exist'
        return
    }
    if ($o.Message) {
        _GxCommit @{ Message = $o.Message; Body = $o.Body; CommitType = $o.CommitType; Scope = $o.Scope
                     AddAll = $true; Amend = $false; Push = $false; Force = $false; NoGuard = $o.NoGuard }
        if (-not $script:GxOk) { return }
    }
    _GxSetup $o
}
#endregion

#region Clone
function _GxClone {
    param([hashtable]$o)
    _GxHeader 'clone' $o.What
    if (-not $o.What) { _GxRow 'fail' 'target' 'usage: gx clone <repo | ns/repo | url> [-Dir path]'; return }

    $srvIn = $null; $ns = $null; $name = $null
    $p = _GxParseUrl $o.What
    if ($p) { $srvIn = $p.Server; $ns = $p.Namespace; $name = $p.Repo }
    elseif ($o.What -match '^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)+$') {
        $segs = $o.What -split '/'
        $name = $segs[$segs.Count - 1]
        $ns   = ($segs[0..($segs.Count - 2)]) -join '/'
    }
    elseif ($o.What -match '^[A-Za-z0-9._-]+$') { $name = $o.What }
    else { _GxRow 'fail' 'target' "cannot understand: $($o.What)"; return }
    $name = $name -replace '\.git$', ''

    $type = $o.Type
    $server0 = _GxFirst $o.Server $srvIn
    if (-not $o.TypeBound -and $server0) { $type = _GxInferType $server0 $type }
    $prov     = $script:GxConfig.Providers[$type]
    $server   = _GxFirst $server0 $prov.Server
    $tokenVar = _GxFirst $o.TokenVar $prov.TokenVar
    $user     = _GxFirst $o.User $env:GX_USER $script:GxConfig.User
    $ns       = _GxFirst $ns $o.Namespace $env:GX_NAMESPACE $script:GxConfig.Namespace $user
    $bad = _GxCheckParts $server $tokenVar $user $ns $name -NoToken:($o.TokenStorage -eq 'Manager')
    if ($bad) { _GxRow 'fail' $bad[0] $bad[1]; return }
    _GxRow 'ok' 'resolved' "$ns/$name @ $server"

    $dir = _GxFirst $o.Dir $name
    if (Test-Path -LiteralPath $dir) { _GxRow 'fail' 'target dir' "already exists: $dir"; return }

    $tg = _GxTokenGate $tokenVar $o.TokenStorage
    if (-not $tg.Ok) { return }
    $cloneUrl = "https://$server/$ns/$name.git"
    $ca = @()
    if ($o.TokenStorage -eq 'Env') {
        # the local helper does not exist yet: pass it for this one command
        $hk = "credential.https://$server.helper"
        $ca += @('-c', "$hk=", '-c', ("$hk=" + (_GxHelperCmd $user $tokenVar)))
    } elseif ($o.TokenStorage -eq 'Url') {
        $t = if ($tg.Tok) { [uri]::EscapeDataString($tg.Tok) } else { 'TOKEN' }
        $cloneUrl = "https://$([uri]::EscapeDataString($user)):$t@$server/$ns/$name.git"
        _GxRow 'warn' 'storage' 'Url: token is written in plaintext to .git/config'
    }
    $ca += @('clone', $cloneUrl, $dir)
    $r = _GxGit $ca -Mutating -Activity clone
    if (-not $r.Ok) {
        $why = _GxExplainGit $r.Text $type $tokenVar $ns 'clone'
        _GxRow 'fail' 'clone' $(if ($why) { $why } else { "git exited $($r.Code)" })
        return
    }
    if ($script:GxDry) { _GxRow 'info' 'dry run' 'stops here: setup needs the clone to exist'; return }
    _GxRow 'ok' 'clone' $dir

    $prev = (Get-Location).Path
    Set-Location -LiteralPath $dir
    try {
        $o2 = $o.Clone()
        $o2.Name = $name; $o2.Namespace = $ns; $o2.Server = $server; $o2.Type = $type; $o2.TypeBound = $true
        $o2.TokenVar = $tokenVar
        $o2.Push = $false; $o2.Force = $false
        _GxSetup $o2
        if (-not $o.NoCd) { _GxRow 'info' 'cwd' (Get-Location).Path }
    } finally {
        if ($o.NoCd) { Set-Location -LiteralPath $prev }
    }
}
#endregion

#region Mirror
function _GxMirror {
    param([hashtable]$o)
    _GxHeader 'mirror' 'remote: mirror'
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }

    $existing = _GxRemoteUrl 'mirror'
    $src = _GxFirst $o.MirrorUrl $existing
    if (-not $src) { _GxRow 'fail' 'mirror url' 'usage: gx mirror <https-url> [-Push [-All]] [-MirrorRefs]'; return }
    $p = _GxParseUrl $src
    if (-not $p) { _GxRow 'fail' 'mirror url' "cannot parse: $src"; return }

    $type = $o.Type
    if (-not $o.TypeBound) { $type = _GxInferType $p.Server 'custom' }
    $prov     = $script:GxConfig.Providers[$type]
    $tokenVar = _GxFirst $o.TokenVar (_GxHelperVar $p.Server) $prov.TokenVar
    $user     = _GxFirst $o.User $env:GX_USER $script:GxConfig.User
    $bad = _GxCheckParts $p.Server $tokenVar $user $(_GxFirst $p.Namespace 'x') $p.Repo -NoToken:($o.TokenStorage -eq 'Manager')
    if ($bad) { _GxRow 'fail' $bad[0] ($bad[1] + '  (unknown host: pass -OriginType or -TokenVar)'); return }
    _GxRow 'ok' 'resolved' "$($p.Path) @ $($p.Server)  ($type)"

    $tg = _GxTokenGate $tokenVar $o.TokenStorage
    if (-not $tg.Ok) { return }

    $url = $p.Clean
    if ($o.TokenStorage -eq 'Url') {
        $t = if ($tg.Tok) { [uri]::EscapeDataString($tg.Tok) } else { 'TOKEN' }
        $url = "https://$([uri]::EscapeDataString($user)):$t@$($p.Server)/$($p.Path).git"
        _GxRow 'warn' 'storage' 'Url: token is written in plaintext to .git/config'
    }
    if ($existing -eq $url) { _GxRow 'ok' 'mirror' "$url  (unchanged)" }
    else {
        $g = if ($existing) { _GxGit @('remote', 'set-url', 'mirror', $url) -Mutating } else { _GxGit @('remote', 'add', 'mirror', $url) -Mutating }
        if (-not $g.Ok) { _GxRow 'fail' 'mirror' $g.Text; return }
        _GxRow 'ok' 'mirror' $(if ($existing) { "$existing  ->  $url" } else { "$url  (added)" })
    }

    # credential helper: reuse origin's when the host is the same
    $or = _GxParseUrl (_GxRemoteUrl 'origin')
    $hasHelper = (_GxGit @('config', '--local', '--get-all', "credential.https://$($p.Server).helper")).Ok
    if ($o.TokenStorage -eq 'Env' -and $or -and $or.Server -eq $p.Server -and $hasHelper) {
        _GxRow 'info' 'helper' "same host as origin ($($p.Server)): sharing its credential helper"
        _GxLine 'if the mirror needs a different token on this host, use a different host alias or -TokenStorage Url'
    } elseif (-not (_GxSetHelper $p.Server $user $tokenVar $o.TokenStorage)) { return }

    # optional: remote.mirror.mirror
    if ($o.MirrorRefsBound) {
        if ($o.MirrorRefs) {
            $g = _GxGit @('config', '--local', 'remote.mirror.mirror', 'true') -Mutating
            if (-not $g.Ok) { _GxRow 'fail' 'mirror flag' $g.Text; return }
            _GxRow 'warn' 'mirror flag' 'remote.mirror.mirror=true: "git push mirror" acts like --mirror'
            _GxLine 'it deletes remote-only refs AND pushes refs/remotes/* (tracking refs) from a normal clone;'
            _GxLine 'for a non-destructive full copy prefer: gx mirror -Push -All   (all branches + tags, never deletes)'
        } else {
            [void](_GxGit @('config', '--local', '--unset', 'remote.mirror.mirror') -Mutating)
            _GxRow 'ok' 'mirror flag' 'cleared'
        }
    }

    # push
    if ($o.Push) {
        $flag = (_GxGit @('config', '--local', '--get', 'remote.mirror.mirror')).Text -eq 'true'
        $ctx = @{ Type = $type; TokenVar = $tokenVar; Ns = $p.Namespace }
        if ($flag) {
            if (-not $o.Force) {
                _GxRow 'fail' 'push' 'remote.mirror.mirror=true would delete refs on the mirror that do not exist locally: add -Force to proceed'
                return
            }
            _GxRow 'warn' 'push' 'mirror mode: the mirror will be made identical to this repo'
            [void](_GxDoPush @('mirror') $ctx)
        } elseif ($o.All) {
            if (-not (_GxRefExists 'HEAD')) { _GxRow 'warn' 'push' 'no commits yet - nothing to push'; return }
            # --all and --tags cannot be combined in one push; neither deletes anything on the mirror
            if (_GxDoPush @('mirror', '--all') $ctx) { [void](_GxDoPush @('mirror', '--tags') $ctx) }
        } else {
            $br = _GxCurrentBranch
            if (-not $br) { _GxRow 'fail' 'push' 'detached HEAD'; return }
            if (-not (_GxRefExists 'HEAD')) { _GxRow 'warn' 'push' 'no commits yet - nothing to push'; return }
            [void](_GxDoPush @('mirror', $br) $ctx)
        }
    }
}
#endregion

#region Remote diagnostics, repository state and shared push
function _GxHelperVar {
    # Token env var named by this repo's local helper for a host (so re-running setup on a
    # self-hosted host does not need -TokenVar again).
    param([string]$Server)
    if (-not $Server) { return $null }
    $h = _GxGit @('config', '--local', '--get-all', "credential.https://$Server.helper")
    if ($h.Ok) {
        $m = [regex]::Match($h.Text, '(?:gx-token-var=|password=\$)(?<v>[A-Za-z_][A-Za-z0-9_]*)')
        if ($m.Success) { return $m.Groups['v'].Value }
    }
    return $null
}

function _GxHelperCmd {
    # Git launches ! helpers through sh on every platform. Only the action gate runs
    # there by default; pwsh reads the inherited environment without loading profiles.
    param([string]$User, [string]$TokenVar)
    if ($script:GxConfig.TokenHelperShell -eq 'Sh') {
        return '!f() { test "$1" = get || return 0; test "${' + $TokenVar + ':+x}" || { printf "%s\n" "gx: environment variable ' + $TokenVar +
               ' is not set (export it before starting pwsh)" >&2; return 0; }; printf "%s\n" "username=' + $User + '" "password=$' + $TokenVar + '"; : gx-token-var=' + $TokenVar + '; }; f'
    }
    # Encode code only, never the token. This avoids shell expansion of PowerShell
    # syntax and preserves punctuation/whitespace in credentials on Windows and Unix.
    $code = '$token = [Environment]::GetEnvironmentVariable("' + $TokenVar + '"); ' +
            'if ([string]::IsNullOrEmpty($token)) { [Console]::Error.WriteLine(''gx: $env:' + $TokenVar +
            ' is not set; set it in the calling PowerShell session''); exit 0 }; ' +
            '[Console]::WriteLine("username=' + $User + '"); [Console]::WriteLine("password=" + $token)'
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code))
    return '!f() { test "$1" = get || return 0; pwsh -NoLogo -NoProfile -NonInteractive -EncodedCommand ' + $encoded + '; : gx-token-var=' + $TokenVar + '; }; f'
}

function _GxAuthInfo {
    param($P)
    if (-not $P) { return @('warn', 'unparseable url') }
    if ($P.Scheme -eq 'ssh') { return @('info', 'ssh (gx setup converts to https)') }
    if ($P.HasToken) { return @('warn', 'PLAINTEXT token in URL  (gx setup migrates it to Env)') }
    $v = _GxHelperVar $P.Server
    if ($v) {
        $provider = $script:GxConfig.Providers[(_GxInferType $P.Server 'custom')]
        if ($provider.TokenVarConfigured -and $provider.TokenVar -cne $v) {
            return @('warn', ('local helper uses $env:' + $v + '; run gx setup to use $env:' + $provider.TokenVar))
        }
        if ([Environment]::GetEnvironmentVariable($v)) { return @('ok', ('env ($env:' + $v + ') set')) }
        return @('warn', ('env ($env:' + $v + ') NOT SET in this session'))
    }
    return @('info', 'no local helper (global/system helper or prompt)')
}

function _GxRemoteCtx {
    # Provider / token var / namespace for an existing remote, used to explain failures.
    param([string]$Remote = 'origin', [switch]$Push)
    $url = _GxRemoteUrl $Remote
    if ($Push) { $url = _GxFirst (_GxGit @('config', '--get-all', "remote.$Remote.pushurl")).Lines[0] $url }
    $p    = _GxParseUrl $url
    $type = 'custom'
    if ($p) { $type = _GxInferType $p.Server 'custom' }
    $tv = $null
    if ($p) { $tv = _GxHelperVar $p.Server }
    if (-not $tv) { $tv = $script:GxConfig.Providers[$type].TokenVar }
    return @{ Type = $type; TokenVar = $tv; Ns = $(if ($p) { $p.Namespace } else { '' }) }
}

function _GxExplainGit {
    # Turn common git/http failures into one readable line. $Op: push | clone | fetch | check
    param([string]$Text, [string]$Type, [string]$TokenVar, [string]$Ns, [string]$Op = 'push')
    $tv = '$env:' + $TokenVar
    if ($Text -match '(?i)authentication failed|invalid credentials|could not read (username|password)|http basic: access denied|error: 401') {
        return "authentication failed - check $tv is set in this shell, unexpired, and has the right scope"
    }
    if ($Text -match '(?i)repository not found|could not be found|not found') {
        if ($Op -in 'clone', 'fetch') { return 'repository not found - check the name/namespace, and that the token can see it' }
        if ($Op -eq 'check') {
            switch ($Type) {
                'gitlab' { return "not found (or the token cannot see it) - on GitLab a first 'gx push' can create it (push-to-create)" }
                'github' { return 'not found (or the token cannot see it) - GitHub needs the repo created in the web UI first' }
                default  { return 'not found (or the token cannot see it)' }
            }
        }
        switch ($Type) {
            'github' { return 'repository not found - GitHub has no push-to-create; create the repo in the web UI first' }
            'gitlab' { return "project not found - push-to-create needs permission to create projects in '$Ns' (token may need the api scope; namespace must exist)" }
            default  { return 'repository not found - this server may not allow push-to-create; create it in the web UI first' }
        }
    }
    if ($Text -match '(?i)403|forbidden|access denied|not allowed to push|protected branch|permission') {
        return "permission denied - check token scope and access to '$Ns'"
    }
    if ($Text -match '(?i)non-fast-forward|fetch first|\[rejected\]') {
        return 'rejected (remote has commits you do not) - gx pull first; after an amend/undo use -Force (force-with-lease)'
    }
    if ($Text -match '(?i)could not resolve host|failed to connect|timed out|connection refused') {
        return 'cannot reach the server - check -Server, network, VPN'
    }
    return $null
}

function _GxFindPushLink {
    # GitLab / GitHub print a "create a merge/pull request" URL in the push output.
    param([string[]]$Lines)
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        if ($Lines[$i] -match '(?i)(merge|pull) request') {
            $end = [Math]::Min($i + 2, $Lines.Count - 1)
            for ($j = $i; $j -le $end; $j++) {
                if ($Lines[$j] -match '(https?://\S+)') { return $Matches[1] }
            }
        }
    }
    return $null
}

function _GxOpenUrl {
    param([string]$Url)
    if ($Url -notmatch '^https?://') { return $false }
    $program = if ($IsWindows) { 'Start-Process' } elseif ($IsMacOS) { 'open' } else { 'xdg-open' }
    _GxDebugCommand @($Url) -Program $program
    if ($script:GxTrace) { _GxTrace -Kind 'open' -Text "launch browser: $Url" }
    try {
        if ($IsWindows) { Start-Process $Url | Out-Null; return $true }
        if ($IsMacOS)   { & open $Url | Out-Null; return ($LASTEXITCODE -eq 0) }
        & xdg-open $Url 2>$null | Out-Null
        return ($LASTEXITCODE -eq 0)
    } catch { return $false }
}

function _GxAheadBehind {
    $r = _GxGit @('rev-list', '--left-right', '--count', '@{u}...HEAD')
    if (-not $r.Ok -or -not $r.Lines.Count) { return $null }
    $p = $r.Lines[0] -split '\s+'
    return [pscustomobject]@{ Behind = [int]$p[0]; Ahead = [int]$p[1] }
}

function _GxRepoState {
    $g = _GxGit @('rev-parse', '--absolute-git-dir')
    if (-not $g.Ok -or -not $g.Lines.Count) { return $null }
    $d = $g.Lines[0]
    foreach ($pair in @(@('MERGE_HEAD', 'merge in progress'), @('rebase-merge', 'rebase in progress'), @('rebase-apply', 'rebase in progress'),
                        @('CHERRY_PICK_HEAD', 'cherry-pick in progress'), @('REVERT_HEAD', 'revert in progress'), @('BISECT_LOG', 'bisect in progress'))) {
        if (Test-Path -LiteralPath (Join-Path $d $pair[0])) { return $pair[1] }
    }
    return $null
}

function _GxDoPush {
    # $PushArgs are everything after 'git push'. Returns $true on success. Sets $script:GxLastLink.
    param([string[]]$PushArgs, [hashtable]$Ctx)
    $script:GxLastLink = $null
    _GxRow 'run' 'push' $(if ($PushArgs.Count) { $PushArgs -join ' ' } else { '(to upstream)' })
    $pr = _GxGit (@('push') + $PushArgs) -Mutating
    if ($pr.Ok) {
        if ($pr.Text -match '(?i)remote:.*created') { _GxRow 'ok' 'push' 'done - project created on remote (push-to-create)' }
        elseif ($pr.Text -match '(?i)everything up.to.date') { _GxRow 'ok' 'push' 'nothing to push - remote is up to date' }
        else { _GxRow 'ok' 'push' 'done' }
        $link = _GxFindPushLink $pr.Lines
        if ($link) { $script:GxLastLink = $link; _GxRow 'info' 'link' $link }
        return $true
    }
    $why = _GxExplainGit $pr.Text $Ctx.Type $Ctx.TokenVar $Ctx.Ns 'push'
    if ($why) { _GxRow 'fail' 'push' $why } else { _GxRow 'fail' 'push' "git exited $($pr.Code)" }
    return $false
}
#endregion

#region Commit guard and commit
function _GxDecodeGitPath {
    # With core.quotePath=false, Git still C-quotes control characters and backslashes.
    param([string]$Path)
    if (-not $Path.StartsWith('"')) { return $Path }
    $escapes = @{ a = "$([char]7)"; b = "`b"; t = "`t"; n = "`n"; v = "`v"; f = "`f"; r = "`r"; '"' = '"'; '\' = '\' }
    return [regex]::Replace($Path.Substring(1, $Path.Length - 2), '\\([0-7]{3}|[abtnvfr"\\])', {
        param($match)
        $value = $match.Groups[1].Value
        if ($value.Length -eq 3) { return [string][char][Convert]::ToInt32($value, 8) }
        return $escapes[$value]
    })
}

function _GxGuardAllowsPath {
    param([string]$Path, [string[]]$Patterns)
    foreach ($pattern in $Patterns) {
        if ($Path -like $pattern) { return $true }
    }
    return $false
}

function _GxGuardDiff {
    param([string[]]$Spec, [string[]]$Format)
    $arguments = @('-c', 'core.quotePath=false', 'diff', '--no-relative', '--no-renames',
        '--no-color', '--no-ext-diff', '--no-textconv') + $Format + $Spec + '--'
    $result = _GxGit $arguments
    if (-not $result.Ok) { throw "Git could not read the proposed changes (exit $($result.Code))." }
    return $result.Lines
}

function _GxGuardFileRecords {
    param([string[]]$Spec)
    foreach ($line in (_GxGuardDiff $Spec @('--raw', '--no-abbrev', '--diff-filter=ACMT'))) {
        if ($line -cnotmatch '^:[0-7]{6} (?<mode>[0-7]{6}) [a-f0-9]+ (?<blob>[a-f0-9]+) [ACMT]\t(?<path>.+)$') {
            throw 'Git returned an unreadable changed-file record.'
        }
        [pscustomobject]@{ Path = (_GxDecodeGitPath $Matches.path); Mode = $Matches.mode; Blob = $Matches.blob }
    }
}

function _GxGuardBlobSizes {
    param([string[]]$Blobs)
    $sizes = @{}
    if ($Blobs.Count) {
        $result = _GxGit @('cat-file', '--batch-check=%(objectname) %(objectsize)') -InputLines $Blobs
        if (-not $result.Ok) { throw 'Git could not size the changed objects.' }
        foreach ($line in $result.Lines) {
            if ($line -cnotmatch '^(?<blob>[a-f0-9]+) (?<size>[0-9]+)$') { throw 'A changed Git object could not be sized.' }
            $sizes[$Matches.blob] = [long]$Matches.size
        }
    }
    return $sizes
}

function _GxGuardCheckFiles {
    param([string[]]$Spec, [string]$Root, [System.Collections.Generic.List[string]]$Findings)
    $guard = $script:GxConfig.Guard
    $files = @(_GxGuardFileRecords $Spec | Where-Object { -not (_GxGuardAllowsPath $_.Path $guard.AllowPaths) })
    $blobs = @($files | Where-Object { $_.Mode -ne '160000' -and $_.Blob -notmatch '^0+$' } |
        Select-Object -ExpandProperty Blob -Unique)
    $sizes = _GxGuardBlobSizes $blobs
    foreach ($file in $files) {
        $path = $file.Path
        foreach ($rule in $guard.NamePatterns) {
            if ($path -match $rule.Re) { $Findings.Add("$path : $($rule.Why)"); break }
        }
        if ($file.Mode -eq '160000') { continue } # Gitlinks reference another repository's commit.
        if ($file.Blob -match '^0+$') {
            # A tracked worktree change has no object ID until Git adds it to the index.
            $worktreeFile = [System.IO.FileInfo]::new([System.IO.Path]::Combine($Root, $path))
            if (-not $worktreeFile.Exists) { throw 'A changed worktree file could not be read.' }
            $length = $worktreeFile.Length
        } else {
            if (-not $sizes.ContainsKey($file.Blob)) { throw 'Git did not report the size of a changed object.' }
            $length = $sizes[$file.Blob]
        }
        if ($length -gt ($guard.MaxFileMB * 1MB)) {
            $Findings.Add(('{0} : {1:N1} MB (limit {2} MB)' -f $path, ($length / 1MB), $guard.MaxFileMB))
        }
    }
}

function _GxGuardCheckContent {
    param([string[]]$Spec, [System.Collections.Generic.List[string]]$Findings)
    $guard = $script:GxConfig.Guard
    $path = ''
    $inHunk = $false
    $scanFile = $false
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($line in (_GxGuardDiff $Spec @('-U0', '--src-prefix=a/', '--dst-prefix=b/'))) {
        if ($line.StartsWith('diff --git ')) {
            $inHunk = $false
            $scanFile = $false
            continue
        }
        if (-not $inHunk -and $line.StartsWith('+++ ')) {
            $path = (_GxDecodeGitPath $line.Substring(4).TrimEnd("`t")) -creplace '^b/', ''
            $scanFile = $path -ne '/dev/null' -and -not (_GxGuardAllowsPath $path $guard.AllowPaths)
            continue
        }
        if ($line.StartsWith('@@ ')) { $inHunk = $true; continue }
        if (-not ($inHunk -and $scanFile -and $line.StartsWith('+'))) { continue }
        $added = $line.Substring(1)
        foreach ($rule in $guard.ContentPatterns) {
            if ($added -match $rule.Re -and $seen.Add("$path|$($rule.Name)")) {
                $Findings.Add("$path : $($rule.Name) in added lines")
            }
        }
        foreach ($secret in $script:GxSecrets) {
            if ($secret -and $secret.Length -ge 8 -and $added.Contains($secret) -and $seen.Add("$path|own")) {
                $Findings.Add("$path : contains the value of one of your token env vars")
            }
        }
    }
}

function _GxScanChanges {
    param([string[]]$Spec)
    $root = _GxInRepo
    if (-not $root) { throw 'Git could not locate the worktree.' }
    $findings = [System.Collections.Generic.List[string]]::new()
    _GxGuardCheckFiles $Spec $root $findings
    _GxGuardCheckContent $Spec $findings
    return $findings
}

function _GxCommitGuard {
    param([string[]]$Spec, [switch]$Skip, [switch]$StagingPreview)
    if ($Skip -or -not $script:GxConfig.Guard.Enabled) {
        if ($Skip) { _GxRow 'warn' 'guard' 'skipped (-NoGuard)' }
        return $true
    }
    if ($StagingPreview) {
        _GxRow 'info' 'guard' 'skipped in dry run (nothing is staged yet)'
        return $true
    }

    $helpers = _GxGit @('config', '--local', '--get-regexp', '^credential\..*\.helper$')
    foreach ($match in [regex]::Matches($helpers.Text, '(?:gx-token-var=|password=\$)([A-Za-z_][A-Za-z0-9_]*)')) {
        $value = [Environment]::GetEnvironmentVariable($match.Groups[1].Value)
        if ($value) { $script:GxSecrets += $value }
    }
    try {
        $findings = @(_GxScanChanges $Spec | ForEach-Object { _GxMask $_ })
    } catch {
        _GxRow 'fail' 'guard' "could not verify the proposed commit: $($_.Exception.Message)"
        return $false
    }
    if ($findings.Count) {
        $script:GxData['guard'] = $findings
        _GxRow 'fail' 'guard' "$($findings.Count) risky item(s) in this commit - nothing committed"
        foreach ($finding in ($findings | Select-Object -First 20)) { _GxLine $finding }
        _GxLine 'unstage/remove them (or add to .gitignore), or override once with -NoGuard'
        return $false
    }
    _GxRow 'ok' 'guard' 'no secrets or oversized files in the changes'
    return $true
}

function _GxCommitLivePrompt {
    param([hashtable]$o)
    $types = @($script:GxConfig.CommitTypes)
    $type = $o.CommitType
    if (-not $type) {
        $chosen = Read-Host "Commit type ($($types -join '/')) [feat]"
        $type = if ($chosen.Trim()) { $chosen.Trim() } else { 'feat' }
    }
    $scope = $o.Scope
    if (-not $scope) {
        $s = Read-Host 'Scope (optional)'
        if ($s.Trim()) { $scope = $s.Trim() }
    }
    if (-not $type.EndsWith('!')) {
        $brk = Read-Host 'Breaking change? (y/N)'
        if ($brk -match '^(y|yes)$') { $type = "${type}!" }
    }
    $msg = $o.Message
    if (-not $msg) {
        $msg = (Read-Host 'Commit subject').Trim()
    }
    $body = $o.Body
    if (-not $body) {
        $b = Read-Host 'Body (optional)'
        if ($b.Trim()) { $body = $b.Trim() }
    }
    return @{ CommitType = $type; Scope = $scope; Message = $msg; Body = $body }
}

function _GxCommit {
    param([hashtable]$o)
    _GxHeader 'commit' (_GxCurrentBranch)
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }

    if ($o.Live) {
        $prompted = _GxCommitLivePrompt $o
        $o.CommitType = $prompted.CommitType
        $o.Scope = $prompted.Scope
        $o.Message = $prompted.Message
        $o.Body = $prompted.Body
    }

    # ---- message ------------------------------------------------------------
    $msg = $o.Message
    if (-not $msg -and -not $o.Amend) { _GxRow 'fail' 'message' 'required: gx commit "message"  (or -Message)'; return }
    if ($o.Body -and -not $msg)       { _GxRow 'fail' 'body' '-Body needs a message'; return }
    if ($o.Scope -and -not $o.CommitType) { _GxRow 'fail' 'scope' '-Scope needs -Type'; return }
    if ($o.CommitType -and $msg) {
        if ($o.CommitType -notmatch '^[a-z]+!?$') { _GxRow 'fail' 'type' "invalid: $($o.CommitType)  (e.g. feat, fix, chore, feat!)"; return }
        $t = $o.CommitType -replace '!$', ''
        if ($script:GxConfig.CommitTypes -notcontains $t) {
            _GxRow 'fail' 'type' "unknown type '$t'  (known: $($script:GxConfig.CommitTypes -join ', '))"
            _GxLine 'add it to CommitTypes in the config block, or write the prefix yourself in the message'
            return
        }
        if ($o.Scope -and $o.Scope -notmatch '^[A-Za-z0-9._/-]+$') { _GxRow 'fail' 'scope' "invalid: $($o.Scope)"; return }
        $bang = if ($o.CommitType.EndsWith('!')) { '!' } else { '' }
        $prefix = $t + $(if ($o.Scope) { "($($o.Scope))" } else { '' }) + $bang
        $msg = "${prefix}: $msg"
    }

    # ---- amend guard: was HEAD already pushed? -------------------------------
    $up = _GxGit @('rev-parse', '--abbrev-ref', '--symbolic-full-name', '@{u}')
    $pushed = $false
    if ($o.Amend -and $up.Ok -and (_GxRefExists 'HEAD')) { $pushed = (_GxGit @('merge-base', '--is-ancestor', 'HEAD', '@{u}')).Ok }
    if ($pushed -and $o.Push -and -not $o.Force) {
        _GxRow 'fail' 'amend' 'HEAD is already on the upstream: amend + push needs a force push'
        _GxLine 'add -Force to push with --force-with-lease, or make a new commit instead'
        return
    }
    if ($pushed) { _GxRow 'warn' 'amend' 'rewriting a commit that is already on the upstream' }

    # ---- stage ----------------------------------------------------------------
    $addPaths = if ($o.ContainsKey('Add')) { @($o['Add'] | Where-Object { $_ -and $_.Trim() }) } else { @() }
    $tracked = $o.Tracked -and -not ($o.AddAll -or $addPaths.Count)
    $spec = if ($tracked -and (_GxRefExists 'HEAD')) { @('HEAD') } else { @('--cached') }
    if ($o.AddAll -or $addPaths.Count) {
        if (-not (_GxStagePaths -Paths $addPaths -All:$o.AddAll)) { return }
    }
    $dryStage = $script:GxDry -and ($o.AddAll -or $addPaths.Count)
    if (-not ($o.Amend -or $dryStage)) {
        $q = _GxGit (@('diff', '--quiet') + $spec)
        if ($q.Code -eq 0) {
            _GxRow 'warn' 'staged' $(if ($tracked) { 'no tracked changes - no commit made' } else { 'nothing staged - no commit made' })
            $script:GxOk = $false
            $st = _GxGit @('status', '--porcelain')
            $items = @($st.Lines | Where-Object { $_.Trim() })
            if ($items.Count) {
                $p = $script:GxConfig.Palette
                foreach ($l in ($items | Select-Object -First 12)) {
                    $c = if ($l.StartsWith('??')) { $p.untracked } else { $p.modified }
                    _GxOut ('        ' + (_GxC $c $l))
                }
                if ($items.Count -gt 12) { _GxLine ("... and $($items.Count - 12) more") }
                _GxLine 'stage with gx add <paths> or -Add <paths>, or re-run with -AddAll (all) / -Tracked (tracked files only)'
            } else { _GxLine 'working tree is clean' }
            return
        }
    }

    # ---- staged summary ----------------------------------------------------------
    if (-not $dryStage) {
        $ns = _GxGit (@('diff', '--name-status') + $spec)
        $p = $script:GxConfig.Palette
        foreach ($l in $ns.Lines) {
            if (-not $l.Trim()) { continue }
            $parts = $l -split "`t"
            $col = switch -Regex ($parts[0]) { '^A' { $p.untracked } '^D' { $p.err } '^M' { $p.modified } '^[RC]' { $p.label } default { $p.dim } }
            _GxOut ('        ' + (_GxC $col ($parts[0].PadRight(5) + ' ' + (($parts[1..($parts.Count - 1)]) -join ' -> '))))
        }
        $sh = _GxGit (@('diff', '--shortstat') + $spec)
        if ($sh.Ok -and $sh.Text.Trim()) { _GxLine $sh.Text.Trim() }
    }

    if (-not (_GxCommitGuard $spec -Skip:$o.NoGuard -StagingPreview:$dryStage)) { return }

    # ---- commit -------------------------------------------------------------------
    $ca = @('commit')
    if ($tracked)      { $ca += '-a' }
    if ($o.Amend)      { $ca += '--amend' }
    if ($o.NoVerify)   { $ca += '--no-verify' }
    if ($o.Signoff)    { $ca += '-s' }
    if ($msg) {
        $ca += @('-m', $msg)
        if ($o.Body) { $ca += @('-m', $o.Body) }
    } elseif ($o.Amend) { $ca += '--no-edit' }
    $r = _GxGit $ca -Mutating
    if (-not $r.Ok) {
        _GxRow 'fail' 'commit' "git exited $($r.Code)"
        if ($r.Text -match '(?i)tell me who you are|user\.(name|email)') { _GxLine 'set git config user.name / user.email' }
        return
    }
    if (-not $script:GxDry) {
        $lg = _GxGit @('log', '-1', '--pretty=format:%h %s')
        _GxRow 'ok' 'commit' $(if ($o.Amend) { "amended: $($lg.Text)" } else { $lg.Text })
    }

    # ---- push ------------------------------------------------------------------------
    if ($o.Push) {
        $br = _GxCurrentBranch
        if (-not $br) { _GxRow 'fail' 'push' 'detached HEAD - nothing to push to'; return }
        if (-not (_GxRemoteUrl 'origin')) { _GxRow 'fail' 'push' 'no origin remote  (gx setup)'; return }
        $pa = if ($up.Ok) { @() } else { @('-u', 'origin', $br) }
        if ($pushed -and $o.Force) { $pa = @('--force-with-lease') + $pa }
        [void](_GxDoPush $pa (_GxRemoteCtx 'origin'))
    }
}
#endregion

#region Status
function _GxWorkStatus {
    $r = _GxGit @('status', '--porcelain=v2', '--branch')
    $w = @{ Head = $null; Upstream = $null; Ahead = 0; Behind = 0; Staged = 0; Modified = 0; Untracked = 0; Unmerged = 0 }
    $entries = [System.Collections.Generic.List[object]]::new()
    foreach ($l in $r.Lines) {
        if     ($l.StartsWith('# branch.head '))     { $w.Head = $l.Substring(14) }
        elseif ($l.StartsWith('# branch.upstream ')) { $w.Upstream = $l.Substring(18) }
        elseif ($l -match '^# branch\.ab \+(\d+) -(\d+)') { $w.Ahead = [int]$Matches[1]; $w.Behind = [int]$Matches[2] }
        elseif ($l.StartsWith('1 ')) {
            $xy = $l.Substring(2, 2); $path = ($l -split ' ', 9)[8]
            $entries.Add(@{ XY = $xy; Path = $path; Kind = 'change' })
        }
        elseif ($l.StartsWith('2 ')) {
            $xy = $l.Substring(2, 2); $path = (($l -split ' ', 10)[9] -split "`t")[0]
            $entries.Add(@{ XY = $xy; Path = $path; Kind = 'change' })
        }
        elseif ($l.StartsWith('u ')) {
            $path = ($l -split ' ', 11)[10]
            $entries.Add(@{ XY = 'UU'; Path = $path; Kind = 'unmerged' }); $w.Unmerged++
        }
        elseif ($l.StartsWith('? ')) { $entries.Add(@{ XY = '??'; Path = $l.Substring(2); Kind = 'untracked' }); $w.Untracked++ }
    }
    foreach ($e in $entries) {
        if ($e.Kind -ne 'change') { continue }
        if ($e.XY[0] -ne '.') { $w.Staged++ }
        if ($e.XY[1] -ne '.') { $w.Modified++ }
    }
    $w.Entries = $entries
    return $w
}

function _GxStatusChanges {
    param($Entries, [int]$Limit)
    if ($script:GxQuiet) { return }
    $visible = @($Entries | Sort-Object -Stable {
        if ($_.Kind -eq 'unmerged') { 0 }
        elseif ($_.Kind -eq 'untracked') { 3 }
        elseif ($_.XY[0] -ne '.') { 1 }
        else { 2 }
    } | Select-Object -First $Limit)
    $groups = [ordered]@{
        Conflicts = @($visible | Where-Object Kind -eq 'unmerged')
        Staged    = @($visible | Where-Object { $_.Kind -eq 'change' -and $_.XY[0] -ne '.' })
        Unstaged  = @($visible | Where-Object { $_.Kind -eq 'change' -and $_.XY[1] -ne '.' })
        Untracked = @($visible | Where-Object Kind -eq 'untracked')
    }
    $p = $script:GxConfig.Palette
    foreach ($group in $groups.Keys) {
        if (-not $groups[$group].Count) { continue }
        $headingRole = switch ($group) {
            'Conflicts' { 'err' }
            'Staged'    { 'staged' }
            'Untracked' { 'untracked' }
            default     { 'label' }
        }
        _GxOut ''
        _GxOut ('        ' + (_GxC $p[$headingRole] $group))
        foreach ($entry in $groups[$group]) {
            $code = switch ($group) {
                'Conflicts' { $entry.XY }
                'Staged'    { $entry.XY[0] }
                'Untracked' { $entry.XY }
                default     { $entry.XY[1] }
            }
            $role = $headingRole
            if ($group -eq 'Unstaged') {
                $role = switch ($code) {
                    'D'     { 'deleted' }
                    'A'     { 'created' }
                    default { 'modified' }
                }
            }
            _GxOut ('          ' + (_GxC $p[$role] ('{0,-2}  {1}' -f $code, $entry.Path)))
        }
    }
}

function _GxRemotes {
    $rl = _GxGit @('remote')
    if (-not $rl.Ok -or -not $rl.Lines.Count) { _GxRow 'warn' 'remotes' 'none configured  (gx setup)'; return }
    $list = @()
    foreach ($r in $rl.Lines) {
        if (-not $r.Trim()) { continue }
        $url = _GxRemoteUrl $r
        $p = _GxParseUrl $url
        _GxRow 'ok' $r $url
        $a = _GxAuthInfo $p
        _GxRow $a[0] '  auth' $a[1]
        $pu = _GxGit @('config', '--local', '--get-all', "remote.$r.pushurl")
        if ($pu.Ok) {
            foreach ($x in $pu.Lines) {
                $lvl = if ((_GxParseUrl $x).HasToken) { 'warn' } else { 'info' }
                _GxRow $lvl '  push url' $x
            }
        }
        $mi = _GxGit @('config', '--local', '--get', "remote.$r.mirror")
        if ($mi.Ok -and $mi.Text -eq 'true') { _GxRow 'warn' '  mirror flag' 'remote.mirror=true: pushes behave like --mirror (deletes remote-only refs)' }
        $list += @{ Name = $r; Url = (_GxMask $url); Auth = $a[1] }
    }
    $script:GxData['remotes'] = $list
}

function _GxStatus {
    param([hashtable]$o)
    _GxHeader 'status' (Split-Path -Leaf (Get-Location).Path)
    $root = _GxInRepo
    if (-not $root) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }
    _GxRow 'ok' 'repo' $root

    $p = $script:GxConfig.Palette
    $w = _GxWorkStatus
    $head = if ($w.Head -and $w.Head -ne '(detached)') { $w.Head } else { $null }
    if (-not $head) {
        _GxRow 'warn' 'branch' 'detached HEAD' -DisplayValue (_GxC $script:GxConfig.Palette.err 'detached HEAD')
    }
    elseif ($w.Upstream) {
        $ab = @()
        if ($w.Ahead)  { $ab += "ahead $($w.Ahead)" }
        if ($w.Behind) { $ab += "behind $($w.Behind)" }
        $abTxt = if ($ab.Count) { '  [' + ($ab -join ', ') + ']' } else { '  [in sync]' }
        $stateColor = if ($w.Ahead -and $w.Behind) { $script:GxConfig.Palette.err } elseif ($ab.Count) { $script:GxConfig.Palette.warn } else { $script:GxConfig.Palette.ok }
        $upstreamDisplay = _GxItalic (_GxC $script:GxConfig.Palette.dim $w.Upstream)
        $stateDisplay = _GxC $stateColor $abTxt.TrimStart()
        $branchDisplay = "$head $(_GxC $script:GxConfig.Palette.dim '->') $upstreamDisplay  $stateDisplay"
        _GxRow $(if ($w.Behind) { 'warn' } else { 'info' }) 'branch' "$head -> $($w.Upstream)$abTxt" -DisplayValue $branchDisplay
    } else {
        $rawBranch = "$head  (no upstream - gx push sets it)"
        $branchDisplay = "$head  $(_GxC $script:GxConfig.Palette.warn '(no upstream)') $(_GxC $script:GxConfig.Palette.dim '- gx push sets it')"
        _GxRow 'info' 'branch' $rawBranch -DisplayValue $branchDisplay
    }

    $state = _GxRepoState
    if ($state) { _GxRow 'warn' 'state' $state }

    $parts = @(); $colouredParts = @()
    if ($w.Unmerged)  { $parts += "$($w.Unmerged) conflicted"; $colouredParts += _GxC $p.err $parts[-1] }
    if ($w.Staged)    { $parts += "$($w.Staged) staged"; $colouredParts += _GxC $p.modified $parts[-1] }
    if ($w.Modified)  { $parts += "$($w.Modified) modified"; $colouredParts += _GxC $p.modified $parts[-1] }
    if ($w.Untracked) { $parts += "$($w.Untracked) untracked"; $colouredParts += _GxC $p.untracked $parts[-1] }
    if ($parts.Count) {
        _GxRow $(if ($w.Unmerged) { 'fail' } else { 'warn' }) 'changes' ($parts -join ', ') -DisplayValue ($colouredParts -join ', ')
        $limit = if ($o.Detail -eq 'Full') { 10000 } else { 10 }
        _GxStatusChanges -Entries $w.Entries -Limit $limit
        if ($w.Entries.Count -gt $limit) { _GxLine "... and $($w.Entries.Count - $limit) more  (-Detail Full)" }
    } else { _GxRow 'ok' 'changes' 'working tree clean' }

    $st = _GxGit @('stash', 'list')
    $stashN = @($st.Lines | Where-Object { $_.Trim() }).Count
    if ($stashN) { _GxRow 'info' 'stash' "$stashN entr$(if ($stashN -eq 1) { 'y' } else { 'ies' })" }

    $lastTxt = $null
    if (_GxRefExists 'HEAD') {
        $lg = _GxGit @('log', '-1', '--pretty=format:%h%x1f%s%x1f(%ar)')
        $lastParts = $lg.Text -split ([char]0x1f), 3
        $lastTxt = $lastParts -join ' '
        $lastDisplay = if ($lastParts.Count -eq 3) {
            (_GxC $script:GxConfig.Palette.hash $lastParts[0]) + ' ' + (_GxC $script:GxConfig.Palette.subject $lastParts[1]) + ' ' + (_GxC $script:GxConfig.Palette.date $lastParts[2])
        } else { $lastTxt }
        _GxRow 'info' 'last commit' $lastTxt -DisplayValue $lastDisplay
    }
    _GxRemotes

    $script:GxData['status'] = @{
        Branch = $head; Upstream = $w.Upstream; Ahead = $w.Ahead; Behind = $w.Behind
        Staged = $w.Staged; Modified = $w.Modified; Untracked = $w.Untracked; Unmerged = $w.Unmerged
        State = $state; Stash = $stashN; Clean = (-not $parts.Count); LastCommit = $lastTxt
    }
}
#endregion

#region Push
function _GxPushCore {
    param([hashtable]$o)
    $remote = _GxFirst $o.Remote 'origin'
    if (-not (_GxRemoteUrl $remote)) { _GxRow 'fail' 'push' "no '$remote' remote  (gx setup)"; return $false }
    if ($o.TagsOnly) {
        if ($o.Mr -or $o.Open) { _GxRow 'fail' 'push' '-TagsOnly cannot be combined with branch merge-request options -Mr or -Open'; return $false }
        $ctx = _GxRemoteCtx $remote
        if ($o.CiSkip -and $ctx.Type -ne 'gitlab') { _GxRow 'fail' 'push' '-CiSkip uses GitLab push options; this remote is not GitLab'; return $false }
        $tags = _GxGit @('for-each-ref', '--format=%(refname)', 'refs/tags/')
        if (-not $tags.Ok) { _GxRow 'fail' 'push' $tags.Text; return $false }
        $tagCount = @($tags.Lines | Where-Object { $_.Trim() }).Count
        if (-not $tagCount) { _GxRow 'info' 'tags' 'no local tags to push'; return $true }
        _GxRow 'info' 'tags' "$tagCount local tag(s) -> $remote; remote-only tags are preserved"
        $pa = @()
        if ($o.Force) {
            $pa += '--force'
            _GxRow 'warn' 'force' 'replacing remote tags with local tag objects; branch refs are excluded'
        }
        if ($o.CiSkip) { $pa += @('-o', 'ci.skip') }
        # An explicit tag refspec excludes branches even when remote.push is configured.
        $pa += @($remote, 'refs/tags/*:refs/tags/*')
        return (_GxDoPush $pa $ctx)
    }
    $br = _GxCurrentBranch
    if (-not $br) { _GxRow 'fail' 'push' 'detached HEAD - nothing to push'; return $false }
    $tracking = (_GxGit @('config', '--get', "branch.$br.remote")).Text.Trim()
    $remote = if ($o.RemoteBound) { _GxFirst $o.Remote 'origin' } else {
        _GxFirst (_GxGit @('config', '--get', "branch.$br.pushRemote")).Text (_GxGit @('config', '--get', 'remote.pushDefault')).Text $tracking 'origin'
    }
    $fetchUrl = _GxRemoteUrl $remote
    if (-not $fetchUrl) { _GxRow 'fail' 'push' "no '$remote' remote  (gx setup)"; return $false }
    if (-not (_GxRefExists 'HEAD')) { _GxRow 'warn' 'push' 'no commits yet - nothing to push (gx commit first)'; $script:GxOk = $false; return $false }

    $ctx = _GxRemoteCtx $remote -Push
    $up  = _GxGit @('rev-parse', '--abbrev-ref', '--symbolic-full-name', '@{u}')
    $pushUrls = (_GxGit @('config', '--get-all', "remote.$remote.pushurl")).Lines

    $previewRef = if ($o.RemoteBound) {
        if (_GxRefExists "refs/remotes/$remote/$br") { "refs/remotes/$remote/$br" }
    } elseif ($up.Ok) { '@{u}' }
    if ($previewRef) {
        $destination = if ($o.RemoteBound) { "$remote/$br" } else { $up.Lines[0] }
        $pend = _GxGit @('log', '--pretty=format:%h %s', "$previewRef..HEAD")
        $lines = @($pend.Lines | Where-Object { $_.Trim() })
        if (-not $lines.Count -and -not $o.Tags -and -not $o.Force) {
            # Tracking refs can be stale, and push URLs/config can target another
            # destination. Only the actual push can confirm the remote's state.
            _GxRow 'info' 'push' "nothing to push relative to $destination; checking remote"
        }
        if ($lines.Count) {
            _GxRow 'info' 'to push' "$($lines.Count) commit$(if ($lines.Count -ne 1) { 's' }) -> $destination"
            foreach ($l in ($lines | Select-Object -First 5)) { _GxLine $l -Commit }
            if ($lines.Count -gt 5) { _GxLine "... and $($lines.Count - 5) more" }
        }
    }

    $pa = @()
    if ($o.Force) {
        $pa += '--force-with-lease'
        _GxRow 'warn' 'force' 'using --force-with-lease: refuses if the remote moved since your last fetch'
        $def = _GxDefaultBranch
        if ($br -eq $def) { _GxRow 'warn' 'force' "you are force-pushing the default branch ($def)" }
    }
    if ($o.Tags) { $pa += '--tags' }
    if ($o.Mr) {
        if ($ctx.Type -ne 'gitlab') { _GxRow 'fail' 'push' '-Mr uses GitLab push options; this remote is not GitLab (use the link printed after the push)'; return $false }
        $pa += @('-o', 'merge_request.create')
    }
    if ($o.CiSkip) {
        if ($ctx.Type -ne 'gitlab') { _GxRow 'fail' 'push' '-CiSkip uses GitLab push options; this remote is not GitLab'; return $false }
        $pa += @('-o', 'ci.skip')
    }
    if ($o.RemoteBound) { $pa += @($(if (-not $up.Ok) { '-u' }), $remote, $br) | Where-Object { $_ } }
    elseif (-not $up.Ok) { $pa += @('-u', $remote, $br) }

    $ok = _GxDoPush $pa $ctx
    if ($ok -and $o.Open -and $script:GxLastLink) {
        if (_GxOpenUrl $script:GxLastLink) { _GxRow 'ok' 'open' 'opened in your browser' } else { _GxRow 'warn' 'open' 'could not launch a browser; open the link above' }
    } elseif ($ok -and $o.Open) {
        _GxRow 'info' 'open' 'no merge/pull-request link in the push output (already pushed, or default branch)'
    }
    return $ok
}

function _GxPush {
    param([hashtable]$o)
    _GxHeader 'push' (_GxCurrentBranch)
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }
    [void](_GxPushCore $o)
}
#endregion

#region Pull and sync
function _GxAbRow {
    $ab = _GxAheadBehind
    if (-not $ab) { _GxRow 'info' 'upstream' 'none configured'; return $null }
    $t = if (-not $ab.Ahead -and -not $ab.Behind) { 'in sync' } else { "ahead $($ab.Ahead), behind $($ab.Behind)" }
    _GxRow $(if ($ab.Behind) { 'warn' } else { 'info' }) 'position' $t
    return $ab
}

function _GxPullCore {
    param([hashtable]$o)
    $a = @('pull')
    if ($o.Rebase)     { $a += '--rebase' }
    elseif ($o.Merge)  { $a += '--no-rebase' }
    else               { $a += '--ff-only' }
    if ($o.Autostash)  { $a += '--autostash' }
    $r = _GxGit $a -Mutating
    $autostashConflict = $r.Text -match '(?i)autostash resulted in conflicts'
    if (-not $autostashConflict -and $o.Autostash -and -not (_GxRepoState) -and (@(_GxRebaseConflicts).Count -gt 0)) {
        $autostashConflict = $true
    }
    if ($autostashConflict) {
        if ($r.Ok) {
            _GxRow 'ok' 'pull' $(if ($r.Text -match 'Already up to date') { 'already up to date' } else { 'updated' })
        }
        # git may exit 0 or 1 here, and the working tree now has conflict markers
        _GxRow 'warn' 'autostash' 'your local changes conflicted with the update - resolve the markers; the stash entry is kept (git stash drop when done)'
        $script:GxOk = $false
        return $false
    }
    if ($r.Ok) {
        _GxRow 'ok' 'pull' $(if ($r.Text -match 'Already up to date') { 'already up to date' } else { 'updated' })
        return $true
    }
    if     ($r.Text -match '(?i)not possible to fast-forward|diverging branches|cannot fast-forward') {
        _GxRow 'fail' 'pull' 'diverged: both sides have new commits - re-run with -Rebase (linear) or -Merge (merge commit)'
    }
    elseif ($r.Text -match '(?i)would be overwritten|commit your changes or stash|unstaged changes') {
        _GxRow 'fail' 'pull' 'local changes would be overwritten - commit or stash them, or use -Autostash'
    }
    elseif ($r.Text -match '(?i)conflict') {
        _GxRow 'fail' 'pull' 'conflicts - resolve, git add, then git rebase --continue (or git commit for a merge)'
    }
    else {
        $branch = _GxCurrentBranch
        $remote = _GxFirst (_GxGit @('config', '--get', "branch.$branch.remote")).Text 'origin'
        $ctx = _GxRemoteCtx $remote
        $why = _GxExplainGit $r.Text $ctx.Type $ctx.TokenVar $ctx.Ns 'fetch'
        _GxRow 'fail' 'pull' $(if ($why) { $why } else { "git exited $($r.Code)" })
    }
    return $false
}

function _GxUpdateReady {
    param([hashtable]$o)
    if ($o.Rebase -and $o.Merge) {
        _GxRow 'fail' 'update' '-Rebase and -Merge are mutually exclusive'
        return $false
    }
    $state = _GxRepoState
    if ($state) {
        _GxRow 'fail' 'update' "$state - finish or abort it before pulling or syncing"
        if ($state -eq 'rebase in progress') { _GxLine 'resolve and stage conflicts, then gx rebase -Continue; or gx rebase -Abort' }
        return $false
    }
    return $true
}

function _GxPull {
    param([hashtable]$o)
    _GxHeader 'pull' (_GxCurrentBranch)
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }
    if (-not (_GxUpdateReady $o)) { return }
    $up = _GxGit @('rev-parse', '--abbrev-ref', '--symbolic-full-name', '@{u}')
    $upstream = if ($up.Ok) { $up.Lines[0] } else {
        $branch = _GxCurrentBranch
        $remote = (_GxGit @('config', '--get', "branch.$branch.remote")).Text.Trim()
        $merge = (_GxGit @('config', '--get', "branch.$branch.merge")).Text.Trim()
        if (-not ($remote -and $merge)) { _GxRow 'fail' 'pull' 'no upstream for this branch (gx push sets it)'; return }
        "$remote/$($merge -replace '^refs/heads/', '')"
    }
    _GxRow 'info' 'upstream' $upstream
    if (_GxPullCore $o) { [void](_GxAbRow) }
}

function _GxSync {
    param([hashtable]$o)
    _GxHeader 'sync' (_GxCurrentBranch)
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }
    if (-not (_GxUpdateReady $o)) { return }
    $branch = _GxCurrentBranch
    $remote = _GxFirst $o.Remote (_GxGit @('config', '--get', "branch.$branch.remote")).Text 'origin'
    if (-not (_GxRemoteUrl $remote)) { _GxRow 'fail' 'sync' "no '$remote' remote  (gx setup)"; return }

    $fa = @('fetch', '--prune')
    if ($o.All) { $fa += '--all' } else { $fa += $remote }
    $f = _GxGit $fa -Mutating
    if (-not $f.Ok) {
        $ctx = _GxRemoteCtx $remote
        $why = _GxExplainGit $f.Text $ctx.Type $ctx.TokenVar $ctx.Ns 'fetch'
        _GxRow 'fail' 'fetch' $(if ($why) { $why } else { "git exited $($f.Code)" })
        return
    }
    $pruned = @($f.Lines | Where-Object { $_ -match '\[deleted\]' }).Count
    $fetched = $(if ($o.All) { 'all remotes' } else { $remote }) + $(if ($pruned) { "  ($pruned stale ref(s) pruned)" } else { '' })
    _GxRow 'ok' 'fetch' $fetched

    $ab = _GxAbRow
    if ($ab -and $ab.Behind -gt 0) {
        if ($ab.Ahead -eq 0 -or $o.Rebase -or $o.Merge) {
            if (-not (_GxPullCore $o)) { return }
            $ab = _GxAbRow
        } else {
            _GxRow 'warn' 'diverged' "ahead $($ab.Ahead) / behind $($ab.Behind): re-run with -Rebase (linear) or -Merge"
            $script:GxOk = $false
        }
    }
    if ($script:GxOk -and $o.Push -and $ab -and $ab.Ahead -gt 0) { [void](_GxPushCore $o) }

    $gone = _GxGit @('for-each-ref', '--format=%(refname:short)|%(upstream:track)', 'refs/heads')
    $goneN = @($gone.Lines | Where-Object { $_ -match '\|\[gone\]' }).Count
    if ($goneN) { _GxRow 'info' 'gone' "$goneN local branch(es) whose upstream was deleted  (gx branch -Clean)" }
}
#endregion

#region Branch discovery and prompt eligibility
function _GxCanPrompt {
    if ($script:GxNonInteractive -or $env:CI -or [Console]::IsInputRedirected -or [Console]::IsOutputRedirected) { return $false }
    return [Environment]::UserInteractive
}

function _GxSwitchChoices {
    param([string]$Remote = 'origin')
    $choices = [System.Collections.Generic.List[object]]::new()
    $localNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $format = '%(refname:short)|%(HEAD)|%(upstream:short)|%(committerdate:relative)|%(objectname:short)|%(subject)'

    $locals = _GxGit @('for-each-ref', '--sort=-committerdate', "--format=$format", 'refs/heads')
    foreach ($line in $locals.Lines) {
        if (-not $line.Trim()) { continue }
        $fields = $line -split '\|', 6
        [void]$localNames.Add($fields[0])
        $choices.Add([pscustomobject]@{
            Target = $fields[0]; Scope = 'local'; Current = ($fields[1].Trim() -eq '*')
            Upstream = $fields[2]; When = $fields[3]; Hash = $fields[4]; Subject = $fields[5]; Remote = $Remote
        })
    }

    if (_GxRemoteUrl $Remote) {
        $remotes = _GxGit @('for-each-ref', '--sort=-committerdate', "--format=$format", "refs/remotes/$Remote")
        foreach ($line in $remotes.Lines) {
            if (-not $line.Trim()) { continue }
            $fields = $line -split '\|', 6
            if ($fields[0] -match '/HEAD$') { continue }
            $target = $fields[0] -replace ('^' + [regex]::Escape($Remote) + '/'), ''
            if ($localNames.Contains($target)) { continue }
            $choices.Add([pscustomobject]@{
                Target = $target; Scope = 'remote'; Current = $false
                Upstream = $fields[0]; When = $fields[3]; Hash = $fields[4]; Subject = $fields[5]; Remote = $Remote
            })
        }
    }

    return @($choices | Sort-Object @{ Expression = { if ($_.Current) { 0 } elseif ($_.Scope -eq 'local') { 1 } else { 2 } } }, Target)
}
#endregion

#region Interactive menu rendering and input
# Embedded adaptation of the supplied Rivet smenu.ps1: resize-aware frames,
# remembered display mode, description cards and paging. Uses GX's palette and
# ANSI width helpers; no external smenu module or command evaluation is needed.
$script:GxMenuState = @{ Mode = 'Card'; Last = @{} }

function _GxMenuSize {
    $width = try { [Console]::WindowWidth } catch { 80 }
    $height = try { [Console]::WindowHeight } catch { 24 }
    return @{ Width = [Math]::Max(1, $width); Height = [Math]::Max(1, $height) }
}

function _GxMenuLayout {
    param([int]$Width, [int]$Height, [int]$Count)
    $frameWidth = [Math]::Max(4, [Math]::Min(132, $Width - 1))
    return @{ Width = $frameWidth; Inner = $frameWidth - 2
        Rows = [Math]::Max(1, [Math]::Min(12, [Math]::Min([Math]::Max(3, $Count), $Height - 8))) }
}

function _GxMenuText {
    param([string]$Text)
    return (_GxMask ($Text -replace '\x1b\[[0-?]*[ -/]*[@-~]', '' -replace '[\x00-\x1f\x7f]', ' '))
}

function _GxMenuStyle {
    param([string]$Text, [string]$Role)
    if (-not $script:GxColorOn -or -not $Text) { return $Text }
    $style = $script:GxConfig.Palette.Menu[$Role]
    $codes = "38;5;$($style.Color)"
    if ($style.Bold) { $codes += ';1' }
    if ($style.Italic) { $codes += ';3' }
    return "$([char]27)[$($codes)m$Text$([char]27)[0m"
}

function _GxMenuCell {
    # Measure and clip plain content first; styles never participate in layout.
    param([string]$Text, [int]$Width, [string]$Role = 'description', [string]$Hash)
    $plain = _GxMenuText $Text
    $cell = Pad-AnsiString $plain $Width -Truncate -TruncateSuffix '~'
    if ($Hash -and $plain.StartsWith($Hash, [StringComparison]::Ordinal)) {
        $length = [Math]::Min($Hash.Length, $cell.Length)
        return (_GxMenuStyle $cell.Substring(0, $length) 'hash') + (_GxMenuStyle $cell.Substring($length) $Role)
    }
    return (_GxMenuStyle $cell $Role)
}

function _GxMenuFrame {
    param([object[]]$Items, [string]$Title, [hashtable]$State, [hashtable]$Size)
    $layout = _GxMenuLayout $Size.Width $Size.Height $Items.Count
    $inner = $layout.Inner
    $lines = [System.Collections.Generic.List[string]]::new()
    $rule = '+' + ('-' * $inner) + '+'
    $border = _GxMenuStyle '|' 'border'
    $lines.Add((_GxMenuStyle $rule 'border'))
    $position = if ($Items.Count) { "$($State.Index + 1)/$($Items.Count)" } else { '0/0' }
    $titleLine = " gx $Title [$($State.Mode)] $position  /$($State.Filter)"
    $lines.Add($border + (_GxMenuCell $titleLine $inner 'title') + $border)
    $hint = ' Up/Down Enter select Esc cancel / filter Tab mode PgUp/PgDn page'
    $lines.Add($border + (_GxMenuCell $hint $inner 'controls') + $border)
    $lines.Add((_GxMenuStyle $rule 'border'))
    $start = [Math]::Max(0, [Math]::Min($State.Index - $layout.Rows + 1, [Math]::Max(0, $Items.Count - $layout.Rows)))
    $selected = if ($Items.Count) { $Items[$State.Index] } else { $null }
    $description = if ($selected) { _GxMenuText $selected.Description } else { 'No matching choices. Backspace edits the filter; Esc cancels.' }
    $wide = $inner -ge 64 -and $State.Mode -ne 'Minimal'
    $leftWidth = if ($wide) { [int][Math]::Floor(($inner - 3) * 0.48) } else { $inner }
    $rightWidth = $inner - $leftWidth - 3
    $detailLines = [System.Collections.Generic.List[string]]::new()
    if ($wide -or $State.Mode -eq 'Pager') {
        $wrapWidth = if ($wide) { $rightWidth } else { $inner }
        $remaining = $description
        while ($remaining.Length -gt $wrapWidth) {
            $cut = $remaining.LastIndexOf(' ', $wrapWidth)
            if ($cut -lt 1) { $cut = $wrapWidth }
            $detailLines.Add($remaining.Substring(0, $cut))
            $remaining = $remaining.Substring($cut).TrimStart()
        }
        $detailLines.Add($remaining)
        $State.Offset = [Math]::Min($State.Offset, [Math]::Max(0, $detailLines.Count - $layout.Rows))
    }
    for ($row = 0; $row -lt $layout.Rows; $row++) {
        $index = $start + $row
        $item = if ($index -lt $Items.Count) { $Items[$index] } else { $null }
        $label = if ($item) { $(if ($index -eq $State.Index) { '> ' } else { '  ' }) + (_GxMenuText $item.Label) }
                 elseif ($row -eq 0 -and -not $Items.Count) { '  (no matches)' } else { '' }
        $role = if ($item -and $index -eq $State.Index) { 'selected' } else { 'label' }
        $left = _GxMenuCell $label $leftWidth $role
        if ($wide) {
            $detailIndex = $row + $(if ($State.Mode -eq 'Pager') { $State.Offset } else { 0 })
            $detail = if ($State.Mode -eq 'Inline') { if ($item) { _GxMenuText $item.Description } else { '' } }
                      elseif ($detailIndex -lt $detailLines.Count) { $detailLines[$detailIndex] } else { '' }
            $detailItem = if ($State.Mode -eq 'Inline') { $item } else { $selected }
            $detailHash = if ($detailItem -and $detailItem.PSObject.Properties['Hash']) { $detailItem.Hash } else { '' }
            $left += (_GxMenuStyle ' | ' 'border') + (_GxMenuCell $detail $rightWidth -Hash $detailHash)
        } elseif ($State.Mode -eq 'Pager') {
            $detailIndex = $row + $State.Offset
            $detail = if ($detailIndex -lt $detailLines.Count) { $detailLines[$detailIndex] } else { '' }
            $detailHash = if ($selected -and $selected.PSObject.Properties['Hash']) { $selected.Hash } else { '' }
            $left = _GxMenuCell $detail $inner -Hash $detailHash
        }
        $lines.Add($border + $left + $border)
    }
    $lines.Add((_GxMenuStyle $rule 'border'))
    $detailHash = if ($selected -and $selected.PSObject.Properties['Hash']) { $selected.Hash } else { '' }
    $lines.Add($border + (_GxMenuCell $description $inner -Hash $detailHash) + $border)
    $lines.Add((_GxMenuStyle $rule 'border'))
    return ($lines -join "`r`n")
}

function _GxMenuWrite {
    param([string]$Frame)
    [Console]::Write("$([char]27)[H$([char]27)[2J" + $Frame)
}

function _GxMenuKeyAvailable { return [Console]::KeyAvailable }
function _GxReadPickerKey { return [Console]::ReadKey($true) }
function _GxMenuEnter {
    $script:GxMenuCursorVisible = try { [Console]::CursorVisible } catch { $true }
    [Console]::Write("$([char]27)[?1049h$([char]27)[?25l")
}
function _GxMenuLeave {
    $cursor = if ($script:GxMenuCursorVisible) { 'h' } else { 'l' }
    [Console]::Write("$([char]27)[0m$([char]27)[?25$cursor$([char]27)[?1049l")
}

function _GxShowMenu {
    param([object[]]$Items, [string]$Title, [string]$Filter = '')
    if (-not (_GxCanPrompt)) { throw 'Selection requires an interactive terminal.' }
    if (-not $Items.Count) { return $null }
    $state = @{ Index = 0; Offset = 0; Filter = $Filter; Mode = $script:GxMenuState.Mode }
    $remembered = $script:GxMenuState.Last[$Title]
    if (-not $Filter -and $remembered) {
        for ($i = 0; $i -lt $Items.Count; $i++) { if ($Items[$i].Label -eq $remembered) { $state.Index = $i; break } }
    }
    $lastSize = ''; $redraw = $true
    $modes = @('Card', 'Inline', 'Minimal', 'Pager')
    try {
        _GxMenuEnter
        while ($true) {
            $literal = [System.Management.Automation.WildcardPattern]::Escape($state.Filter)
            $visible = if ($state.Filter) { @($Items | Where-Object { $_.Label -like "*$literal*" -or $_.Description -like "*$literal*" }) } else { @($Items) }
            $state.Index = [Math]::Max(0, [Math]::Min($state.Index, $visible.Count - 1))
            $size = _GxMenuSize
            $sizeKey = "$($size.Width)x$($size.Height)"
            if ($redraw -or $sizeKey -ne $lastSize) {
                if ($size.Width -lt 24 -or $size.Height -lt 10) {
                    _GxMenuWrite (_GxClipText 'Resize terminal to at least 24 columns and 10 rows. Esc cancels.' ([Math]::Max(1, $size.Width - 1)))
                } else { _GxMenuWrite (_GxMenuFrame $visible $Title $state $size) }
                $lastSize = $sizeKey; $redraw = $false
            }
            if (-not (_GxMenuKeyAvailable)) { [System.Threading.Thread]::Sleep(20); continue }
            $key = _GxReadPickerKey
            $page = (_GxMenuLayout $size.Width $size.Height $visible.Count).Rows
            switch ([string]$key.Key) {
                'UpArrow' { if ($visible.Count) { $state.Index = ($state.Index - 1 + $visible.Count) % $visible.Count }; $state.Offset = 0 }
                'DownArrow' { if ($visible.Count) { $state.Index = ($state.Index + 1) % $visible.Count }; $state.Offset = 0 }
                'PageUp' { if ($state.Mode -eq 'Pager') { $state.Offset = [Math]::Max(0, $state.Offset - $page) } else { $state.Index = [Math]::Max(0, $state.Index - $page) } }
                'PageDown' {
                    if ($state.Mode -eq 'Pager') {
                        $state.Offset += $page
                    } else { $state.Index = [Math]::Min([Math]::Max(0, $visible.Count - 1), $state.Index + $page) }
                }
                'Home' { $state.Index = 0; $state.Offset = 0 }
                'End' { $state.Index = [Math]::Max(0, $visible.Count - 1); $state.Offset = 0 }
                'Tab' {
                    $step = if ($key.Modifiers -band [ConsoleModifiers]::Shift) { -1 } else { 1 }
                    $state.Mode = $modes[([Array]::IndexOf($modes, $state.Mode) + $step + $modes.Count) % $modes.Count]
                    $state.Offset = 0
                }
                'Enter' {
                    if ($visible.Count -and $size.Width -ge 24 -and $size.Height -ge 10) {
                        $script:GxMenuState.Last[$Title] = $visible[$state.Index].Label
                        return $visible[$state.Index].Value
                    }
                }
                'Escape' { return $null }
                'Backspace' { if ($state.Filter.Length) { $state.Filter = $state.Filter.Substring(0, $state.Filter.Length - 1) }; $state.Index = 0; $state.Offset = 0 }
                default {
                    if ($key.KeyChar -eq '/' -and -not $state.Filter) { continue }
                    if (-not [char]::IsControl($key.KeyChar)) { $state.Filter += $key.KeyChar; $state.Index = 0; $state.Offset = 0 }
                }
            }
            $redraw = $true
        }
    } finally {
        $script:GxMenuState.Mode = $state.Mode
        _GxMenuLeave
    }
}

function _GxSelectBranch {
    param([object[]]$Choices, [string]$Filter = '', [string]$Title = 'switch', [switch]$PassChoice)
    $items = @($Choices | ForEach-Object {
        [pscustomobject]@{ Label = "$(if ($_.Current) { '* ' })$(if ($_.Scope -eq 'remote') { $_.Upstream } else { $_.Target }) [$($_.Scope)]"
            Description = "$($_.Hash)  $($_.Subject)  $($_.When)  upstream: $($_.Upstream)".TrimStart(); Hash = $_.Hash; Value = $_ }
    })
    $selected = _GxShowMenu $items $Title $Filter
    if ($selected) { if ($PassChoice) { return $selected } else { return $selected.Target } }
}

function _GxLiveSelection {
    param([string]$Mode, [string]$Filter)
    $items = [System.Collections.Generic.List[object]]::new()
    switch ($Mode) {
        { $_ -in 'Log', 'Diff' } {
            $refs = _GxGit @('for-each-ref', '--sort=-committerdate', '--format=%(refname)|%(refname:short)|%(objectname:short)|%(subject)', 'refs/heads/', 'refs/remotes/', 'refs/tags/')
            foreach ($line in $refs.Lines) {
                $fields = $line -split '\|', 4
                if ($fields.Count -lt 4 -or $fields[0] -match '/HEAD$') { continue }
                $items.Add([pscustomobject]@{ Label = $fields[1]; Description = "$($fields[2])  $($fields[3])  $($fields[0])"; Hash = $fields[2]; Value = $fields[0] })
            }
        }
        'Ignore' {
            $templates = _GxIgnoreTemplates
            foreach ($key in ($templates.Keys | Sort-Object)) {
                $items.Add([pscustomobject]@{ Label = $key; Description = ($templates[$key] -join ', '); Value = $key })
            }
        }
        'Open' {
            $descriptions = [ordered]@{ repo = 'Repository home'; mr = 'Merge or pull requests'; new = 'Create a merge or pull request'
                issues = 'Repository issues'; ci = 'CI jobs and workflows'; branch = 'Current branch'; commit = 'Current commit'
                tags = 'Repository tags'; releases = 'Published releases' }
            foreach ($key in $descriptions.Keys) { $items.Add([pscustomobject]@{ Label = $key; Description = $descriptions[$key]; Value = $key }) }
        }
    }
    if (-not $items.Count) { return $null }
    return (_GxShowMenu -Items $items.ToArray() -Title $Mode.ToLower() -Filter $Filter)
}
#endregion

#region Branch listing, cleanup and switching
function _GxBranch {
    param([hashtable]$o)
    _GxHeader 'branch' (_GxCurrentBranch)
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }
    $p = $script:GxConfig.Palette
    $def = _GxDefaultBranch
    $cur = _GxCurrentBranch
    $protected = @($def, $cur, 'main', 'master', 'develop') | Where-Object { $_ }

    if ($o.Delete) {
        if ($protected -contains $o.Delete) { _GxRow 'fail' 'delete' "refusing to delete '$($o.Delete)' (current or default branch)"; return }
        $flag = if ($o.Force) { '-D' } else { '-d' }
        $r = _GxGit @('branch', $flag, '--', $o.Delete) -Mutating
        if ($r.Ok) { _GxRow $(if ($script:GxDry) { 'info' } else { 'ok' }) $(if ($script:GxDry) { 'would delete' } else { 'deleted' }) $o.Delete }
        else {
            _GxRow 'fail' 'delete' (($r.Lines | Where-Object { $_.Trim() } | Select-Object -First 1))
            if ($r.Text -match 'not fully merged') { _GxLine 'not merged into HEAD - re-run with -Force to delete anyway (unmerged work is lost)' }
        }
        return
    }

    if ($o.Clean) {
        $base = if (_GxRefExists "refs/heads/$def") { $def } else { "origin/$def" }
        $merged = @((_GxGit @('branch', '--merged', $base, '--format=%(refname:short)')).Lines | ForEach-Object { $_.Trim() } |
                    Where-Object { $_ -and ($protected -notcontains $_) })
        $goneAll = @((_GxGit @('for-each-ref', '--format=%(refname:short)|%(upstream:track)', 'refs/heads')).Lines |
                    Where-Object { $_ -match '\|\[gone\]' } | ForEach-Object { ($_ -split '\|')[0] } | Where-Object { $protected -notcontains $_ })
        $unmergedGone = @($goneAll | Where-Object { $merged -notcontains $_ })
        if (-not $merged.Count -and -not $unmergedGone.Count) { _GxRow 'ok' 'clean' "nothing to clean (merged into $base, or upstream gone)"; return }
        foreach ($b in $merged) {
            $r = _GxGit @('branch', '-d', $b) -Mutating
            if ($r.Ok) { _GxRow $(if ($script:GxDry) { 'info' } else { 'ok' }) $(if ($script:GxDry) { 'would delete' } else { 'deleted' }) "$b  (merged into $base)" }
            else { _GxRow 'warn' 'kept' "$b : $($r.Text.Trim())" }
        }
        foreach ($b in $unmergedGone) {
            if ($o.Force) {
                $r = _GxGit @('branch', '-D', $b) -Mutating
                if ($r.Ok) { _GxRow 'warn' $(if ($script:GxDry) { 'would delete' } else { 'deleted' }) "$b  (upstream gone, NOT merged - forced)" }
            } else { _GxRow 'warn' 'kept' "$b  (upstream gone but NOT merged: -Force to delete)" }
        }
        return
    }

    $refs = @('refs/heads'); if ($o.All) { $refs += 'refs/remotes' }
    $fmt = '%(HEAD)|%(refname:short)|%(upstream:short)|%(upstream:track)|%(committerdate:relative)|%(subject)'
    $r = _GxGit (@('for-each-ref', '--sort=-committerdate', "--format=$fmt") + $refs)
    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($l in $r.Lines) {
        if (-not $l.Trim()) { continue }
        $f = $l -split '\|', 6
        if ($f[1] -match '/HEAD$') { continue }
        $isCur = $f[0].Trim() -eq '*'
        $track = $f[3].Trim()
        $rows.Add([pscustomobject]@{ Name = $f[1]; Current = $isCur; Upstream = $f[2]; Track = $track; When = $f[4]; Subject = $f[5] })
    }

    $terminalWidth = _GxTerminalWidth
    $wide = $terminalWidth -ge 96
    if ($wide) {
        $maxName = ($rows | ForEach-Object { $_.Name.Length + 2 } | Measure-Object -Maximum).Maximum
        $maxUpstream = ($rows | ForEach-Object { if ($_.Upstream) { $_.Upstream.Length + 3 } else { 0 } } | Measure-Object -Maximum).Maximum
        $nameWidth = [Math]::Min(22, [Math]::Max(12, [int]$maxName))
        $upstreamWidth = [Math]::Min(24, [Math]::Max(10, [int]$maxUpstream))
        $trackWidth = 12
        $whenWidth = 12
        $subjectWidth = [Math]::Max(8, $terminalWidth - 10 - $nameWidth - $upstreamWidth - $trackWidth - $whenWidth)
    } else {
        $refWidth = [Math]::Max(18, [Math]::Min(30, [int][Math]::Floor($terminalWidth * 0.38)))
        $trackWidth = 10
        $whenWidth = 12
        $subjectWidth = [Math]::Max(6, $terminalWidth - 8 - $refWidth - $trackWidth - $whenWidth)
    }

    foreach ($row in $rows) {
        $trackColor = if ($row.Track -eq '[gone]') { $p.err } elseif ($row.Track) { $p.warn } else { $p.dim }
        $nameRaw = $(if ($row.Current) { '* ' } else { '  ' }) + $row.Name
        if ($wide) {
            $nameText = _GxClipText $nameRaw $nameWidth
            $upstreamText = _GxClipText $(if ($row.Upstream) { '-> ' + $row.Upstream } else { '' }) $upstreamWidth
            $line = Clap -Cells @(
                @{ Text = $(if ($row.Current) { _GxC $p.ok $nameText } else { $nameText }); Width = $nameWidth },
                @{ Text = (_GxC $p.dim $upstreamText); Width = $upstreamWidth },
                @{ Text = (_GxC $trackColor (_GxClipText $row.Track $trackWidth)); Width = $trackWidth },
                @{ Text = (_GxC $p.dim (_GxClipText $row.When $whenWidth)); Width = $whenWidth },
                @{ Text = (_GxClipText $row.Subject $subjectWidth); Width = $subjectWidth }
            ) -Separator '  '
        } else {
            $refRaw = $nameRaw + $(if ($row.Upstream) { ' -> ' + $row.Upstream } else { '' })
            $refText = _GxClipText $refRaw $refWidth
            $line = Clap -Cells @(
                @{ Text = $(if ($row.Current) { _GxC $p.ok $refText } else { $refText }); Width = $refWidth },
                @{ Text = (_GxC $trackColor (_GxClipText $row.Track $trackWidth)); Width = $trackWidth },
                @{ Text = (_GxC $p.dim (_GxClipText $row.When $whenWidth)); Width = $whenWidth },
                @{ Text = (_GxClipText $row.Subject $subjectWidth); Width = $subjectWidth }
            ) -Separator '  '
        }
        _GxOut ('  ' + $line.TrimEnd())
    }
    $script:GxData['branches'] = $rows.ToArray()
    if ($o.Live) {
        $remote = _GxFirst $o.Remote 'origin'
        $choices = @(_GxSwitchChoices $remote | Where-Object { $o.All -or $_.Scope -eq 'local' })
        if ($o.All -and -not $o.Remote) {
            foreach ($other in (_GxGit @('remote')).Lines) {
                if ($other -ne $remote) { $choices += @(_GxSwitchChoices $other | Where-Object Scope -eq 'remote') }
            }
        }
        $selected = _GxSelectBranch -Choices $choices -Filter $o.Filter -Title 'branch' -PassChoice
        if ($selected) { _GxSwitch @{ Name = $selected.Target; Remote = $selected.Remote } }
        else { $script:GxData['selection'] = @{ Cancelled = $true }; _GxRow 'info' 'branch' 'cancelled' }
    }
}

function _GxSwitch {
    param([hashtable]$o)
    _GxHeader 'switch' (_GxCurrentBranch)
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }
    $t = $o.Name
    if (-not $t -or $o.Live) {
        if (-not (_GxCanPrompt)) { _GxRow 'fail' 'branch' 'a branch is required outside an interactive terminal: gx switch <branch>'; return }
        $choices = @(_GxSwitchChoices (_GxFirst $o.Remote 'origin'))
        if (-not $choices.Count) { _GxRow 'fail' 'branch' 'no local or remote branches found'; return }
        $resumePanel = $null -ne $script:GxPanelBuffer
        $panelTitle = $script:GxPanelTitle
        if ($resumePanel) { _GxFlushPanel }
        try { $t = _GxSelectBranch -Choices $choices -Filter $(if ($o.Live) { $t } else { '' }) }
        finally { if ($resumePanel) { _GxBeginPanel $panelTitle } }
        if (-not $t) {
            $script:GxData['switch'] = @{ Cancelled = $true }
            _GxRow 'info' 'switch' 'cancelled'
            return
        }
    }
    if ($t -notmatch '^[A-Za-z0-9._/@+-]+$') { _GxRow 'fail' 'branch' "invalid name: $t"; return }
    if ((_GxCurrentBranch) -eq $t) { _GxRow 'info' 'switch' "already on $t"; return }
    $remote = _GxFirst $o.Remote 'origin'

    $local  = _GxRefExists "refs/heads/$t"
    $remoteHas = _GxRefExists "refs/remotes/$remote/$t"
    if ($local) {
        $r = _GxGit @('switch', '--', $t) -Mutating
        $how = 'existing'
    } elseif ($remoteHas) {
        $r = _GxGit @('switch', '--track', '-c', $t, '--', "$remote/$t") -Mutating
        $how = "tracking $remote/$t"
    } elseif ($o.Create) {
        $a = @('switch', '-c', $t); if ($o.Base) { $a += @('--', $o.Base) }
        $r = _GxGit $a -Mutating
        $how = "new branch$(if ($o.Base) { " from $($o.Base)" })"
    } else {
        _GxRow 'fail' 'branch' "'$t' not found locally or on $remote  (-Create to make it; gx sync to refresh remote branches)"
        return
    }
    if ($r.Ok) {
        $script:GxData['switch'] = @{ Branch = $t; Kind = $how; Cancelled = $false }
        _GxRow 'ok' 'switch' "$t  ($how)"
    }
    else {
        if ($r.Text -match '(?i)would be overwritten|commit your changes or stash') {
            _GxRow 'fail' 'switch' 'local changes would be overwritten - commit or stash first'
        } else { _GxRow 'fail' 'switch' ($r.Text.Trim()) }
    }
}
#endregion

#region Rebase and conflict recovery
function _GxRebaseConflicts {
    $r = _GxGit @('diff', '--name-only', '--diff-filter=U')
    if (-not $r.Ok) { return @() }
    return @($r.Lines | Where-Object { $_.Trim() } | Select-Object -Unique)
}

function _GxRebase {
    param([hashtable]$o)
    $branch = _GxCurrentBranch
    _GxHeader 'rebase' $(if ($branch) { $branch } else { '(detached)' })
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }

    $actions = @('Continue', 'Abort', 'Skip' | Where-Object { $o[$_] })
    if ($actions.Count -gt 1) {
        _GxRow 'fail' 'rebase' '-Continue, -Abort and -Skip are mutually exclusive'
        return
    }

    $state = _GxRepoState
    $action = if ($actions.Count) { $actions[0].ToLowerInvariant() } else { 'start' }
    $data = [ordered]@{ Action = $action; Base = $null; Branch = $branch; State = $state; Conflicts = @() }
    $script:GxData['rebase'] = $data

    if ($action -ne 'start') {
        if ($state -ne 'rebase in progress') {
            _GxRow 'fail' 'rebase' "nothing to $action - no rebase is in progress"
            return
        }
        if ($o.Base -or $o.Interactive -or $o.Autostash -or $o.UpdateRefs) {
            _GxRow 'fail' 'rebase' "-$($actions[0]) cannot be combined with a base, -Interactive, -Autostash or -UpdateRefs"
            return
        }
        if ($action -eq 'continue' -and -not $script:GxDry -and -not (_GxCanPrompt) -and -not $env:GIT_EDITOR) {
            _GxRow 'fail' 'rebase' '-Continue may open an editor; use an interactive terminal or explicitly set GIT_EDITOR for scripted use'
            return
        }

        $args = @('rebase', "--$action")
        _GxRow 'run' 'rebase' $action
        if ($action -eq 'continue' -and (_GxCanPrompt) -and -not $script:GxDry) {
            _GxGitLive $args
            $result = [pscustomobject]@{ Ok = ($LASTEXITCODE -eq 0); Code = $LASTEXITCODE; Text = '' }
        } else {
            $result = _GxGit $args -Mutating
        }
    } else {
        if ($state) {
            _GxRow 'fail' 'rebase' "$state - finish or abort it before starting another rebase"
            return
        }
        if (-not $branch) { _GxRow 'fail' 'rebase' 'detached HEAD - switch to a branch before rebasing'; return }
        if ($o.Interactive -and -not $script:GxDry -and -not (_GxCanPrompt)) {
            _GxRow 'fail' 'rebase' '-Interactive requires a real interactive terminal'
            return
        }

        $base = $o.Base
        if (-not $base) { $base = _GxDefaultBranch }
        if (-not $base -or -not (_GxRefExists "$base^{commit}")) {
            _GxRow 'fail' 'base' "unknown commit: $base"
            return
        }
        $data.Base = $base

        $work = _GxWorkStatus
        if (-not $o.Autostash -and ($work.Staged -or $work.Modified -or $work.Unmerged)) {
            _GxRow 'fail' 'rebase' 'tracked changes are present - commit/stash them, or use -Autostash'
            return
        }

        $args = @('rebase')
        if ($o.Interactive) { $args += '--interactive' }
        if ($o.Autostash)   { $args += '--autostash' }
        if ($o.UpdateRefs)  { $args += '--update-refs' }
        $args += @('--', $base)
        _GxRow 'run' 'rebase' "$branch onto $base"
        if ($o.Interactive -and -not $script:GxDry) {
            _GxGitLive $args
            $result = [pscustomobject]@{ Ok = ($LASTEXITCODE -eq 0); Code = $LASTEXITCODE; Text = '' }
        } else {
            $result = _GxGit $args -Mutating
        }
    }

    $afterState = _GxRepoState
    $conflicts = @(_GxRebaseConflicts)
    $data.State = $afterState
    $data.Conflicts = $conflicts
    if (-not $afterState -and $conflicts.Count -and $o.Autostash) {
        _GxRow 'fail' 'autostash' 'the rebase completed, but restoring local changes caused conflicts'
        foreach ($file in $conflicts) { _GxLine $file }
        _GxLine 'resolve the files and git add them; Git keeps the autostash entry when it cannot apply it cleanly'
        return
    }
    if ($result.Ok) {
        if ($script:GxDry) { _GxRow 'dry' 'rebase' "$action validated; repository unchanged" }
        elseif ($afterState -eq 'rebase in progress') {
            _GxRow 'warn' 'rebase' "$action completed, but the rebase is still in progress"
        } else {
            $head = (_GxGit @('log', '-1', '--format=%h %s')).Text.Trim()
            _GxRow 'ok' 'rebase' $(if ($action -eq 'abort') { 'aborted; original branch state restored' } else { "complete$(if ($head) { ": $head" })" })
        }
        return
    }

    if ($afterState -eq 'rebase in progress') {
        _GxRow 'fail' 'rebase' $(if ($conflicts.Count) { "$($conflicts.Count) conflicted file(s)" } else { "$action stopped; rebase remains in progress" })
        foreach ($file in $conflicts) { _GxLine $file }
        _GxLine 'resolve conflicts and git add the files, then: gx rebase -Continue'
        _GxLine 'or skip this commit: gx rebase -Skip'
        _GxLine 'or restore the original branch: gx rebase -Abort'
    } else {
        $message = if ($result.Text.Trim()) { ($result.Text.Trim() -split "`n" | Select-Object -Last 1) } else { "git rebase exited $($result.Code)" }
        _GxRow 'fail' 'rebase' $message
    }
}
#endregion

#region Index operations: add, stage and unstage
function _GxLiteralPathspec {
    param([string[]]$Paths)
    foreach ($path in $Paths) {
        # -- ends option parsing; Git still expands glob and magic pathspec syntax.
        if ($path.StartsWith(':') -or $path.IndexOfAny([char[]]'*?[\') -ge 0) { ":(literal)$path" }
        else { $path }
    }
}

function _GxStagePaths {
    # Shared by standalone staging and the commit shortcuts. Paths stay argv data.
    param([string[]]$Paths = @(), [switch]$All, [switch]$Tracked)
    $arguments = if ($All) { @('add', '-A') }
                 elseif ($Paths.Count) { @('add', '--') + @(_GxLiteralPathspec $Paths) }
                 elseif ($Tracked) { @('add', '-u') }
                 else { _GxRow 'fail' 'add' 'no staging selection supplied'; return $false }
    $result = _GxGit $arguments -Mutating
    if (-not $result.Ok) { _GxRow 'fail' 'add' $result.Text; return $false }
    if (-not $script:GxDry) { _GxRow 'ok' 'staged' ('git ' + ($arguments -join ' ')) }
    return $true
}

function _GxAdd {
    param([hashtable]$o)
    _GxHeader 'add' (_GxCurrentBranch)
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }
    $paths = @($o.Paths | Where-Object { $_ -and $_.Trim() })
    if (($o.All -and $o.Tracked) -or ($paths.Count -and ($o.All -or $o.Tracked))) {
        _GxRow 'fail' 'add' 'choose paths, -All/-AddAll, or -Tracked; these selections cannot be combined'
        return
    }
    if (-not ($paths.Count -or $o.All -or $o.Tracked)) {
        _GxRow 'fail' 'add' 'choose files: gx add <paths>, gx add -Add <paths>, or gx add -All'
        return
    }
    if (_GxStagePaths -Paths $paths -All:$o.All -Tracked:$o.Tracked) {
        $script:GxData['add'] = @{ Paths = @($paths | ForEach-Object { _GxMask $_ }); All = $o.All; Tracked = $o.Tracked }
    }
}

function _GxStagingSummary {
    param([string]$Action, [string[]]$IntentPaths = @())
    $index = _GxGit @('diff', '--cached', '--name-status')
    $staged = @($index.Lines | Where-Object { $_.Trim() })
    $work = _GxWorkStatus
    $remaining = $work.Modified + $work.Untracked + $work.Unmerged
    $script:GxData['staging'] = [ordered]@{
        Action = $Action; Staged = $staged; StagedCount = $staged.Count
        RemainingCount = $remaining; IntentPaths = @($IntentPaths)
    }
    _GxRow $(if ($staged.Count) { 'ok' } else { 'info' }) 'staged' "$($staged.Count) file(s) in the index"
    foreach ($line in ($staged | Select-Object -First 12)) { _GxLine $line }
    if ($staged.Count -gt 12) { _GxLine "... and $($staged.Count - 12) more" }
    if ($IntentPaths.Count) { _GxRow 'info' 'intent' "$($IntentPaths.Count) path(s) added for diff review; content is not staged" }
    if ($remaining) { _GxRow 'info' 'remaining' "$remaining worktree file(s) remain; review with gx diff" }
    elseif ($staged.Count) { _GxRow 'info' 'next' 'review with gx diff -Staged, then gx commit <message>' }
}

function _GxStage {
    param([hashtable]$o)
    $action = _GxFirst $o.Action 'stage'
    _GxHeader $action (_GxCurrentBranch)
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }
    if ($action -eq 'add' -and $o.Paths.Count -and ($o.All -or $o.Tracked)) {
        _GxRow 'fail' $action 'choose paths, -All/-AddAll, or -Tracked'
        return
    }
    $selectors = @('All', 'Tracked', 'Intent' | Where-Object { $o[$_] })
    if ($selectors.Count -gt 1) { _GxRow 'fail' $action '-All, -Tracked and -Intent are mutually exclusive'; return }
    if ($o.Patch -and $selectors.Count) { _GxRow 'fail' $action '-Patch cannot be combined with -All, -Tracked or -Intent'; return }
    if (-not $o.Paths.Count -and -not $o.All -and -not $o.Tracked -and -not $o.Patch) {
        _GxRow 'fail' $action 'provide paths, or use -All, -Tracked or -Patch'
        return
    }
    if ($o.Patch -and -not $script:GxDry -and -not (_GxCanPrompt)) {
        _GxRow 'fail' $action '-Patch requires a real interactive terminal'
        return
    }

    $args = @('add')
    if ($o.Patch)        { $args += '--patch' }
    elseif ($o.All)      { $args += '--all' }
    elseif ($o.Tracked)  { $args += '--update' }
    elseif ($o.Intent)   { $args += '--intent-to-add' }
    if ($o.Paths.Count) { $args += '--'; $args += @(_GxLiteralPathspec $o.Paths) }

    if ($o.Patch -and -not $script:GxDry) {
        _GxGitLive $args
        if ($LASTEXITCODE -ne 0) { _GxRow 'fail' $action "git add --patch exited $LASTEXITCODE"; return }
    } else {
        $result = _GxGit $args -Mutating
        if (-not $result.Ok) { _GxRow 'fail' $action $result.Text.Trim(); return }
    }
    if ($action -eq 'add') {
        $script:GxData['add'] = @{ Paths = @($o.Paths | ForEach-Object { _GxMask $_ }); All = $o.All; Tracked = $o.Tracked }
    }
    if ($script:GxDry) { _GxRow 'dry' $action 'repository unchanged'; return }
    _GxStagingSummary $action $(if ($o.Intent) { $o.Paths } else { @() })
}

function _GxUnstage {
    param([hashtable]$o)
    _GxHeader 'unstage' (_GxCurrentBranch)
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }
    $hasHead = _GxRefExists 'HEAD'
    if ($o.Patch -and -not $hasHead) {
        _GxRow 'fail' 'unstage' '-Patch is unavailable before the first commit; use gx unstage [paths]'
        return
    }
    if ($o.Patch -and -not $script:GxDry -and -not (_GxCanPrompt)) {
        _GxRow 'fail' 'unstage' '-Patch requires a real interactive terminal'
        return
    }

    if ($hasHead) {
        $args = @('restore', '--staged')
        if ($o.Patch) { $args += '--patch' }
        if ($o.Paths.Count) { $args += '--'; $args += @(_GxLiteralPathspec $o.Paths) }
        elseif (-not $o.Patch) { $args += @('--', ':/') }
    } else {
        $args = @('rm', '--cached', '-r', '--force', '--ignore-unmatch', '--')
        if ($o.Paths.Count) { $args += @(_GxLiteralPathspec $o.Paths) } else { $args += ':/' }
    }

    if ($o.Patch -and -not $script:GxDry) {
        _GxGitLive $args
        if ($LASTEXITCODE -ne 0) { _GxRow 'fail' 'unstage' "git restore --patch exited $LASTEXITCODE"; return }
    } else {
        $result = _GxGit $args -Mutating
        if (-not $result.Ok) { _GxRow 'fail' 'unstage' $result.Text.Trim(); return }
    }
    if ($script:GxDry) { _GxRow 'dry' 'unstage' 'repository unchanged'; return }
    _GxStagingSummary 'unstage'
}
#endregion

#region Undo
function _GxUndo {
    param([hashtable]$o)
    _GxHeader 'undo' (_GxCurrentBranch)
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }
    if (-not (_GxRefExists 'HEAD')) { _GxRow 'fail' 'undo' 'no commits'; return }
    $n = if ($o.Count -gt 0) { $o.Count } else { 1 }

    $state = _GxRepoState
    if ($state) { _GxRow 'fail' 'undo' "$state - finish or abort it before undoing commits"; return }

    $lg = _GxGit @('log', '--first-parent', "-n$n", '--pretty=format:%h %s')
    if (-not $lg.Ok -or -not $lg.Lines.Count) { _GxRow 'fail' 'undo' 'could not read the commit history'; return }
    $undone = $lg.Lines
    $n = $undone.Count
    $target = "HEAD~$n"
    $hasTarget = _GxRefExists $target
    if (-not $hasTarget) {
        $oldestCommit = _GxGit @('cat-file', '-p', "HEAD~$($n - 1)")
        if (-not $oldestCommit.Ok) { _GxRow 'fail' 'undo' 'could not verify the oldest selected commit'; return }
        # A shallow boundary looks like a root to rev-list, but its commit object
        # still records its parents. Only a real root permits removing the ref.
        if ($oldestCommit.Lines.Count -gt 1 -and $oldestCommit.Lines[1] -cmatch '^parent ') {
            _GxRow 'fail' 'undo' 'the parent commit is unavailable; deepen the repository history before undoing these commits'
            return
        }
        if (-not (_GxCurrentBranch)) { _GxRow 'fail' 'undo' 'cannot undo the first commit from detached HEAD'; return }
    }
    _GxRow 'info' 'undoing' "$n commit$(if ($n -ne 1) { 's' })  (changes stay staged)"
    foreach ($l in $undone) { _GxLine $l }

    $up = _GxGit @('rev-parse', '--abbrev-ref', '--symbolic-full-name', '@{u}')
    if ($up.Ok) {
        $oldest = if ($n -gt 1) { "HEAD~$($n - 1)" } else { 'HEAD' }
        if ((_GxGit @('merge-base', '--is-ancestor', $oldest, '@{u}')).Ok) {
            if (-not $o.Force) {
                _GxRow 'fail' 'undo' 'that commit is already on the upstream - undoing it means a force push later'
                _GxLine 'use -Force to proceed, or make a revert commit instead (git revert)'
                return
            }
            _GxRow 'warn' 'undo' 'rewriting history that is already on the upstream'
        }
    }
    $r = if ($hasTarget) { _GxGit @('reset', '--soft', $target) -Mutating }
         else                        { _GxGit @('update-ref', '-d', 'HEAD') -Mutating }
    if (-not $r.Ok) { _GxRow 'fail' 'undo' ($r.Text.Trim()); return }
    if (-not $script:GxDry) {
        $sh = _GxGit @('diff', '--cached', '--shortstat')
        _GxRow 'ok' 'undo' $(if ($sh.Text.Trim()) { "done - staged: $($sh.Text.Trim())" } else { 'done' })
    }
}
#endregion

#region Remote connectivity check
function _GxCheck {
    param([hashtable]$o)
    _GxHeader 'check' $(if ($o.Remote) { $o.Remote } else { 'all remotes' })
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }
    $names = if ($o.Remote) { @($o.Remote) } else { @((_GxGit @('remote')).Lines | Where-Object { $_.Trim() }) }
    if (-not $names.Count) { _GxRow 'warn' 'remotes' 'none configured  (gx setup)'; return }

    $results = @()
    foreach ($r in $names) {
        $url = _GxRemoteUrl $r
        if (-not $url) { _GxRow 'fail' $r 'no such remote'; continue }
        $p = _GxParseUrl $url
        if ($p -and $p.Scheme -ne 'ssh' -and -not $p.HasToken) {
            $v = _GxHelperVar $p.Server
            if ($v -and -not [Environment]::GetEnvironmentVariable($v)) {
                _GxRow 'warn' $r ('$env:' + $v + ' is not set in this shell - the helper will supply no credentials')
            }
        }
        # never let a check hang on a prompt or pop a credential UI
        $save = @{ P = $env:GIT_TERMINAL_PROMPT; G = $env:GCM_INTERACTIVE }
        $env:GIT_TERMINAL_PROMPT = '0'; $env:GCM_INTERACTIVE = 'never'
        try {
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $res = _GxGit @('ls-remote', '--heads', '--tags', $r)
            $sw.Stop()
        } finally {
            $env:GIT_TERMINAL_PROMPT = $save.P; $env:GCM_INTERACTIVE = $save.G
        }
        $ms = [int]$sw.ElapsedMilliseconds
        if ($res.Ok) {
            $n = @($res.Lines | Where-Object { $_ -match '\S' }).Count
            if ($n) { _GxRow 'ok' $r "reachable and authorized - $n ref(s), $ms ms" }
            else    { _GxRow 'ok' $r "reachable and authorized, but the repository is empty ($ms ms)" }
            $results += @{ Remote = $r; Ok = $true; Refs = $n; Ms = $ms }
        } else {
            $ctx = _GxRemoteCtx $r
            $why = _GxExplainGit $res.Text $ctx.Type $ctx.TokenVar $ctx.Ns 'check'
            _GxRow 'fail' $r $(if ($why) { $why } else { "git exited $($res.Code): $(($res.Lines | Select-Object -First 1))" })
            $results += @{ Remote = $r; Ok = $false; Ms = $ms }
        }
    }
    $script:GxData['check'] = $results
}
#endregion

#region Doctor
function _GxDoctor {
    param([hashtable]$o)
    _GxHeader 'doctor'
    $v = $PSVersionTable.PSVersion
    _GxRow 'ok' 'powershell' "$v"

    $gv = (_GxGit @('--version')).Lines | Select-Object -First 1
    $gver = $null
    if ($gv -match '(\d+\.\d+(\.\d+)?)') { $gver = [version]$Matches[1] }
    if (-not $gver) { _GxRow 'warn' 'git' "$gv" }
    elseif ($gver -lt [version]'2.28') { _GxRow 'warn' 'git' "$gv - 'git init -b' needs 2.28+" }
    elseif ($gver -lt [version]'2.37') { _GxRow 'info' 'git' "$gv - push.autoSetupRemote needs 2.37+" }
    else { _GxRow 'ok' 'git' $gv }

    if ($script:GxConfigState.Loaded) { _GxRow 'ok' 'gx config' $script:GxConfigPath }
    elseif ($script:GxConfigState.Error) { _GxRow 'fail' 'gx config' $script:GxConfigState.Error }
    else { _GxRow 'info' 'gx config' "none ($($script:GxConfigPath)) - gx config -Create writes an example" }

    foreach ($k in 'user.name', 'user.email') {
        $r = _GxGit @('config', '--get', $k)
        if ($r.Ok -and $r.Text.Trim()) { _GxRow 'ok' $k $r.Text.Trim() } else { _GxRow 'warn' $k 'not set - commits will fail (git config --global ...)' }
    }

    # recommended global defaults (only sets what is UNSET; -Force also overrides)
    foreach ($k in $script:GxConfig.Recommended.Keys) {
        $want = $script:GxConfig.Recommended[$k]
        $cur = _GxGit @('config', '--global', '--get', $k)
        $have = if ($cur.Ok) { $cur.Text.Trim() } else { $null }
        if ($have -eq $want) { _GxRow 'ok' $k $want; continue }
        $desc = if ($have) { "is '$have' (recommended '$want')" } else { "unset (recommended '$want')" }
        if ($o.Fix -and (-not $have -or $o.Force)) {
            $g = _GxGit @('config', '--global', $k, $want) -Mutating
            if ($g.Ok) { _GxRow 'ok' $k "set to '$want'" } else { _GxRow 'fail' $k $g.Text }
        } else { _GxRow 'info' $k "$desc$(if (-not $o.Fix) { '  (-Fix to apply)' })" }
    }

    # credential helpers that apply before gx's per-host helper
    $ch = _GxGit @('config', '--show-scope', '--get-all', 'credential.helper')
    $helpers = @($ch.Lines | Where-Object { $_.Trim() })
    if ($helpers.Count) {
        foreach ($h in $helpers) { _GxRow 'info' 'cred helper' (($h -split '\s+', 2) -join ': ') }
        if ($helpers -match 'manager') { _GxRow 'info' 'gcm' 'Git Credential Manager is configured; gx setup resets it per host in each repo (verify below / gx check)' }
    } else { _GxRow 'info' 'cred helper' 'no global/system helper' }

    $io = _GxGit @('config', '--get-regexp', '^url\..*\.insteadof$')
    foreach ($l in @($io.Lines | Where-Object { $_.Trim() })) { _GxRow 'info' 'insteadOf' "$l  (gx reads raw remote urls, so this is fine)" }

    # token env vars (lengths only, never values)
    $vars = @($script:GxConfig.Providers.Values | ForEach-Object { $_.TokenVar } | Where-Object { $_ } | Select-Object -Unique)
    foreach ($tv in $vars) {
        $val = [Environment]::GetEnvironmentVariable($tv)
        if ($val) { _GxRow 'ok' ('$env:' + $tv) "set ($($val.Length) chars)" } else { _GxRow 'info' ('$env:' + $tv) 'not set' }
    }

    # this repo
    if (-not (_GxInRepo)) { _GxRow 'info' 'repo' 'not inside a git repository (run in a repo for remote checks)'; return }
    $names = @((_GxGit @('remote')).Lines | Where-Object { $_.Trim() })
    foreach ($r in $names) {
        $url = _GxRemoteUrl $r
        $p = _GxParseUrl $url
        $a = _GxAuthInfo $p
        _GxRow $a[0] "remote $r" $a[1]
        if ($p -and $p.Scheme -ne 'ssh' -and -not $p.HasToken) {
            $tv = _GxHelperVar $p.Server
            if ($tv) {
                $hcfg = (_GxGit @('config', '--local', '--get-all', "credential.https://$($p.Server).helper")).Text
                if ($hcfg -notmatch 'gx-token-var=|:\+x') { _GxRow 'warn' "  helper $r" 'older helper format (sends an empty password when the var is unset) - re-run gx setup to refresh' }
                if ([Environment]::GetEnvironmentVariable($tv)) {
                    $save = @{ P = $env:GIT_TERMINAL_PROMPT; G = $env:GCM_INTERACTIVE }
                    $env:GIT_TERMINAL_PROMPT = '0'; $env:GCM_INTERACTIVE = 'never'
                    $swc = [System.Diagnostics.Stopwatch]::StartNew()
                    _GxDebugCommand @('credential', 'fill')
                    try { $out = @("protocol=https`nhost=$($p.Server)`n`n" | & git credential fill 2>&1 | ForEach-Object { "$_" }) }
                    finally { $env:GIT_TERMINAL_PROMPT = $save.P; $env:GCM_INTERACTIVE = $save.G }
                    if ($script:GxTrace) { _GxTrace -Kind 'read' -Code $LASTEXITCODE -Ms $swc.ElapsedMilliseconds -Text "git credential fill  (host=$($p.Server); output not recorded: it contains the token)" }
                    $pw = @($out | Where-Object { $_ -like 'password=*' })
                    $us = @($out | Where-Object { $_ -like 'username=*' })
                    if ($pw.Count -and $pw[0].Length -gt 9) {
                        _GxRow 'ok' "  creds $r" "helper returns credentials for $($p.Server) (user $($us[0] -replace 'username=', ''), $($pw[0].Length - 9) char password)"
                    } else { _GxRow 'fail' "  creds $r" "git credential fill returned no password for $($p.Server) - another helper may be winning; run: GIT_TRACE=1 git ls-remote $r" }
                }
            }
        }
    }
    if (-not $names.Count) { _GxRow 'info' 'remotes' 'none configured  (gx setup)' }
}
#endregion

#region Tab completion
function _GxCR { param([string]$Text, [string]$Tip) [System.Management.Automation.CompletionResult]::new($(if ($Text -match '\s') { "'$Text'" } else { $Text }), $Text, 'ParameterValue', $(if ($Tip) { $Tip } else { $Text })) }

function _GxCompleteType { param([string]$Word) foreach ($t in $script:GxConfig.CommitTypes) { if ($t -like "$Word*") { _GxCR $t "commit type: $t" } } }




function _GxCompleteTemplates { param([string]$Word) (@((_GxIgnoreTemplates).Keys) | Sort-Object) | Where-Object { $_ -like "$Word*" } | ForEach-Object { _GxCR $_ "gitignore template: $_" } }



function _GxCompleteRefs {
    param([string]$Word)
    _GxGitLines @('for-each-ref', '--format=%(refname:short)', 'refs/heads', 'refs/remotes', 'refs/tags') |
        Where-Object { $_ -notmatch '/HEAD$' -and $_ -like "$Word*" } | Select-Object -Unique -First 50 | ForEach-Object { _GxCR $_ }
}

function _GxCompleteBranches {
    param([string]$Word, [switch]$IncludeRemote)
    $names = @(_GxGitLines @('for-each-ref', '--format=%(refname:short)', 'refs/heads'))
    if ($IncludeRemote) { $names += @(_GxGitLines @('for-each-ref', '--format=%(refname:short)', 'refs/remotes') | Where-Object { $_ -notmatch '/HEAD$' } | ForEach-Object { $_ -replace '^[^/]+/', '' }) }
    $names | Where-Object { $_ -like "$Word*" } | Select-Object -Unique -First 50 | ForEach-Object { _GxCR $_ }
}

function _GxCompleteTags { param([string]$Word) _GxGitLines @('tag', '--list', '--sort=-creatordate') | Where-Object { $_ -like "$Word*" } | Select-Object -First 50 | ForEach-Object { _GxCR $_ } }

function _GxCompleteRemotes { param([string]$Word) _GxGitLines @('remote') | Where-Object { $_ -like "$Word*" } | ForEach-Object { _GxCR $_ } }

function _GxCompleteFiles {
    param([string]$Word, [string]$Mode)
    $names = if ($Mode -eq 'Log') { @(_GxGitLines @('ls-files')) }
             else { @(_GxGitLines @('ls-files', '--modified', '--others', '--exclude-standard')) + @(_GxGitLines @('diff', '--cached', '--name-only', '--relative')) }
    $names | Where-Object { $_ -like "$Word*" } | Select-Object -Unique -First 50 | ForEach-Object { _GxCR $_ }
}

# ---- value completers for the free-text parameters ----
function _GxRepoRemoteInfo { foreach ($n in (_GxGitLines @('remote'))) { $u = _GxRemoteUrl $n; if ($u) { $pp = _GxParseUrl $u; if ($pp) { $pp } } } }

function _GxCompleteNamespace {
    param([string]$Word)
    $c = $script:GxConfig
    $c1 = @($env:GX_NAMESPACE, $c.Namespace, $c.User) + @(_GxRepoRemoteInfo | ForEach-Object { $_.Namespace })
    $c1 | Where-Object { $_ -and $_ -like "$Word*" } | Select-Object -Unique | ForEach-Object { _GxCR $_ "namespace / group" }
}

function _GxCompleteServer {
    param([string]$Word)
    $c = $script:GxConfig
    $c1 = @($c.Providers.Values | ForEach-Object { $_.Server }) + @($c.Hosts.Keys) + @(_GxRepoRemoteInfo | ForEach-Object { $_.Server })
    $c1 | Where-Object { $_ -and $_ -like "$Word*" } | Select-Object -Unique | ForEach-Object { _GxCR $_ "git server" }
}

function _GxCompleteUser {
    param([string]$Word)
    (@($env:GX_USER, $script:GxConfig.User) + @(_GxRepoRemoteInfo | ForEach-Object { $_.User })) | Where-Object { $_ -and $_ -like "$Word*" } | Select-Object -Unique | ForEach-Object { _GxCR $_ "user" }
}

function _GxCompleteTokenVar {
    # names only, never values
    param([string]$Word)
    $known = @($script:GxConfig.Providers.Values | ForEach-Object { $_.TokenVar })
    $envNames = @([Environment]::GetEnvironmentVariables().Keys | Where-Object { $_ -match '(?i)(TOKEN|API_?KEY|_PAT$|_KEY$)' })
    ($known + $envNames) | Where-Object { $_ -and $_ -like "$Word*" } | Select-Object -Unique | Sort-Object |
        ForEach-Object { _GxCR $_ $(if ([Environment]::GetEnvironmentVariable($_)) { 'environment variable (set in this session)' } else { 'environment variable (NOT set in this session)' }) }
}

function _GxCompleteScope {
    # scopes already used in this repo's history: feat(api): ... -> api
    param([string]$Word)
    $sc = @{}
    foreach ($l in (_GxGitLines @('log', '-n', '300', '--format=%s'))) { if ($l -match '^[a-z]+(?:\(([^)]+)\))?!?:' -and $Matches[1]) { $sc[$Matches[1]] = 1 + [int]$sc[$Matches[1]] } }
    $sc.Keys | Where-Object { $_ -like "$Word*" } | Sort-Object { -$sc[$_] }, { $_ } | Select-Object -First 30 | ForEach-Object { _GxCR $_ "scope used $($sc[$_]) time(s) recently" }
}

function _GxCompleteAuthor {
    param([string]$Word)
    $n = @{}; foreach ($a in (_GxGitLines @('log', '-n', '500', '--format=%aN'))) { $n[$a] = 1 + [int]$n[$a] }
    $n.Keys | Where-Object { $_ -like "$Word*" } | Sort-Object { -$n[$_] }, { $_ } | Select-Object -First 30 | ForEach-Object { _GxCR $_ "$($n[$_]) recent commit(s)" }
}

function _GxCompleteDate {
    param([string]$Word)
    '1.day', '2.days', '1.week', '2.weeks', '1.month', '3.months', '1.year', 'yesterday', 'midnight', (Get-Date).ToString('yyyy-MM-dd') |
        Where-Object { $_ -like "$Word*" } | ForEach-Object { _GxCR $_ 'git date: relative (2.weeks) or absolute (2026-01-31)' }
}

$script:GxCompletionCommands = @('gx', 'gx.ps1')
Register-ArgumentCompleter -CommandName $script:GxCompletionCommands -ParameterName To        -ScriptBlock { param($c, $p, $w) _GxCompleteRefs $w }
Register-ArgumentCompleter -CommandName $script:GxCompletionCommands -ParameterName Branch    -ScriptBlock { param($c, $p, $w) _GxCompleteBranches $w -IncludeRemote }
Register-ArgumentCompleter -CommandName $script:GxCompletionCommands -ParameterName Namespace -ScriptBlock { param($c, $p, $w) _GxCompleteNamespace $w }
Register-ArgumentCompleter -CommandName $script:GxCompletionCommands -ParameterName Server    -ScriptBlock { param($c, $p, $w) _GxCompleteServer $w }
Register-ArgumentCompleter -CommandName $script:GxCompletionCommands -ParameterName User      -ScriptBlock { param($c, $p, $w) _GxCompleteUser $w }
Register-ArgumentCompleter -CommandName $script:GxCompletionCommands -ParameterName TokenVar  -ScriptBlock { param($c, $p, $w) _GxCompleteTokenVar $w }
Register-ArgumentCompleter -CommandName $script:GxCompletionCommands -ParameterName Scope     -ScriptBlock {
    param($c, $p, $w, $ast, $fake)
    if ($fake['Mode'] -eq 'gitconfig' -or ($ast.CommandElements.Count -gt 1 -and $ast.CommandElements[1].Value -eq 'gitconfig')) {
        'Local', 'Global' | Where-Object { $_ -like "$w*" } | ForEach-Object { _GxCR $_ }
    } else { _GxCompleteScope $w }
}
Register-ArgumentCompleter -CommandName $script:GxCompletionCommands -ParameterName Author    -ScriptBlock { param($c, $p, $w) _GxCompleteAuthor $w }
Register-ArgumentCompleter -CommandName $script:GxCompletionCommands -ParameterName Since     -ScriptBlock { param($c, $p, $w) _GxCompleteDate $w }
Register-ArgumentCompleter -CommandName $script:GxCompletionCommands -ParameterName Until     -ScriptBlock { param($c, $p, $w) _GxCompleteDate $w }
Register-ArgumentCompleter -CommandName $script:GxCompletionCommands -ParameterName License   -ScriptBlock { param($c, $p, $w) 'MIT' | Where-Object { $_ -like "$w*" } | ForEach-Object { _GxCR $_ 'the only built-in license' } }
Register-ArgumentCompleter -CommandName $script:GxCompletionCommands -ParameterName Type   -ScriptBlock { param($c, $p, $w) _GxCompleteType $w }
Register-ArgumentCompleter -CommandName $script:GxCompletionCommands -ParameterName Base   -ScriptBlock { param($c, $p, $w) _GxCompleteRefs $w }
Register-ArgumentCompleter -CommandName $script:GxCompletionCommands -ParameterName Delete -ScriptBlock {
    param($c, $p, $w, $ast, $fake)
    $mode = $fake['Mode']
    if (-not $mode) { $els = $ast.CommandElements; if ($els.Count -gt 1 -and $els[1] -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $mode = $els[1].Value } }
    if ("$mode" -ieq 'tag') { _GxCompleteTags $w } else { _GxCompleteBranches $w }
}
Register-ArgumentCompleter -CommandName $script:GxCompletionCommands -ParameterName Gitignore -ScriptBlock { param($c, $p, $w) _GxCompleteTemplates $w }
Register-ArgumentCompleter -CommandName $script:GxCompletionCommands -ParameterName Remote -ScriptBlock { param($c, $p, $w) _GxCompleteRemotes $w }
Register-ArgumentCompleter -CommandName $script:GxCompletionCommands -ParameterName File   -ScriptBlock { param($c, $p, $w) _GxCompleteFiles $w 'Diff' }
Register-ArgumentCompleter -CommandName $script:GxCompletionCommands -ParameterName Add    -ScriptBlock { param($c, $p, $w) _GxCompleteFiles $w 'Diff' }
Register-ArgumentCompleter -CommandName $script:GxCompletionCommands -ParameterName Target -ScriptBlock {
    param($c, $p, $w, $ast, $fake)
    $mode = $fake['Mode']
    if (-not $mode) {
        $els = $ast.CommandElements
        if ($els.Count -gt 1 -and $els[1] -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $mode = $els[1].Value }
    }
    switch -Regex ($mode) {
        '^(?i:diff|add)$' { _GxCompleteFiles $w 'Diff' }
        '^(?i:log)$'    { _GxCompleteFiles $w 'Log' }
        '^(?i:switch)$' { _GxCompleteBranches $w -IncludeRemote }
        '^(?i:rebase)$' { _GxCompleteRefs $w }
        '^(?i:add|stage)$' { _GxCompleteFiles $w 'Diff' }
        '^(?i:unstage)$' { _GxGitLines @('diff', '--cached', '--name-only', '--relative') | Where-Object { $_ -like "$w*" } | Select-Object -Unique -First 50 | ForEach-Object { _GxCR $_ } }
        '^(?i:ignore)$' { _GxCompleteTemplates $w }
        '^(?i:tag)$'    { _GxCompleteTags $w }
        '^(?i:help)$'   { $script:GxDocs.Keys | Sort-Object | Where-Object { $_ -like "$w*" } | ForEach-Object { _GxCR $_ } }
        '^(?i:open)$'   { 'repo', 'mr', 'new', 'issues', 'ci', 'branch', 'commit', 'tags', 'releases' | Where-Object { $_ -like "$w*" } | ForEach-Object { _GxCR $_ } }
        '^(?i:gitconfig)$' { 'list', 'get', 'set', 'add', 'unset', 'export' | Where-Object { $_ -like "$w*" } | ForEach-Object { _GxCR $_ } }
        '^(?i:issue)$' { 'list', 'pull', 'open', 'create', 'push' | Where-Object { $_ -like "$w*" } | ForEach-Object { _GxCR $_ } }
        '^(?i:mr)$'    { 'list', 'create', 'update' | Where-Object { $_ -like "$w*" } | ForEach-Object { _GxCR $_ } }
    }
}

# The extensionless launcher is native. Use the PowerShell script's own parameter
# metadata so completion works even when the bare name resolves to the launcher.
$script:GxCompletionScriptPath = $PSCommandPath
$script:GxCompletingNative = $false
Register-ArgumentCompleter -Native -CommandName gx -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    if ($script:GxCompletingNative -or -not $script:GxCompletionScriptPath) { return }

    $commandText = $commandAst.Extent.Text
    $commandElement = $commandAst.CommandElements[0].Extent
    $commandLength = $commandElement.EndOffset - $commandElement.StartOffset
    $relativeStart = $commandElement.StartOffset - $commandAst.Extent.StartOffset
    $relativeCursor = $cursorPosition - $commandAst.Extent.StartOffset
    if ($relativeCursor -lt ($relativeStart + $commandLength)) { return }
    $trailingSpaceCount = [Math]::Max(0, $relativeCursor - $commandText.Length)
    if ($trailingSpaceCount) { $commandText += ' ' * $trailingSpaceCount }

    $scriptCommand = "'" + $script:GxCompletionScriptPath.Replace("'", "''") + "'"
    if ($commandAst.InvocationOperator -eq 'Unknown') { $scriptCommand = '& ' + $scriptCommand }
    $scriptText = $commandText.Remove($relativeStart, $commandLength).Insert($relativeStart, $scriptCommand)
    $scriptCursor = $relativeCursor + $scriptCommand.Length - $commandLength
    $script:GxCompletingNative = $true
    try {
        [System.Management.Automation.CommandCompletion]::CompleteInput($scriptText, $scriptCursor, $null).CompletionMatches
    } finally {
        $script:GxCompletingNative = $false
    }
}
#endregion

#region Log
function _GxLog {
    param([hashtable]$o)
    $curBr = _GxCurrentBranch
    $scope = $(if ($o.All) { 'all refs' } elseif ($o.Branch) { $o.Branch } elseif ($curBr) { $curBr } else { '(detached)' })
    _GxHeader 'log' $scope
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }

    $p = $script:GxConfig.Palette
    $hash = $p.hash; $dim = $p.dim
    $subject = $p.subject; $body = $p.body; $date = $p.date; $author = $p.author
    $heading = "%C($hash)%h%C(reset)%C(auto)%d%C(reset) %C($subject)%s%C(reset)"
    if ($o.Detail -eq 'Full') {
        $fmt = $heading +
               "%n%C($body)    author    %C($author)%aN%C($body) <%aE>  %C($date)%ai%C($body) (%ar)%C(reset)" +
               "%n%C($body)    committer %C($author)%cN%C($body) <%cE>  %C($date)%ci%C($body)  sig:%G?%C(reset)" +
               "%n%C($body)%w(0,4,4)%b%w(0,0,0)%C(reset)"
    } else {
        $fmt = $heading + " %C($date)%ar%C(reset) %C($author)%aN%C(reset)"
    }

    $colorMode = if ($script:GxColorOn) { 'always' } else { 'never' }
    $a = @()
    if ($o.NoPager) { $a += '--no-pager' }
    $a += @('log', "--color=$colorMode", "--pretty=tformat:$fmt")

    $count = if ($o.Count -ge 0) { $o.Count } else { $script:GxConfig.LogCount }
    if ($count -gt 0)  { $a += "-n$count" }
    if ($o.All)        { $a += '--all' }
    if ($o.Author)     { $a += "--author=$($o.Author)" }
    if ($o.Since)      { $a += "--since=$($o.Since)" }
    if ($o.Until)      { $a += "--until=$($o.Until)" }
    if ($o.Grep)       { $a += @("--grep=$($o.Grep)", '--regexp-ignore-case') }
    if ($o.Merges)     { $a += '--merges' } elseif ($o.NoMerges) { $a += '--no-merges' }
    if ($o.Me) {
        $em = (_GxGit @('config', '--get', 'user.email')).Text.Trim()
        if ($em) { $a += "--author=$em" } else { _GxRow 'warn' 'me' 'no user.email configured - showing every author' }
    }
    if ($o.Branch -and -not $o.All) {
        if (-not (_GxRefExists $o.Branch)) { _GxRow 'fail' 'branch' "unknown ref: $($o.Branch)"; return }
        $a += $o.Branch
    }
    if ($o.Stat)       { $a += '--stat' }
    $paths = @($o.Paths | Where-Object { $_ })
    if ($paths.Count -eq 1)    { $a += @('--follow', '--', $paths[0]) }     # --follow: single file, graph omitted
    elseif ($paths.Count -gt 1) { $a += '--graph'; $a += '--'; $a += $paths }
    else                        { $a += '--graph' }
    if ($null -ne $script:GxPanelBuffer -and $script:GxConfig.Tui.ShowBorder) {
        $script:GxLogInPanel = $true
        $result = _GxGit $a -PreserveSgr
        if (-not $result.Ok) { $script:GxOk = $false }
        foreach ($line in $result.Lines) { _GxEmit $line }
        if (-not $result.Lines.Count -and $result.Ok) { _GxEmit '(no commits matched)' }
    } else { _GxGitLive $a }
}
#endregion

#region Diff
function _GxDiff {
    param([hashtable]$o)
    _GxHeader 'diff' (_GxCurrentBranch)
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }

    $colorMode = if ($script:GxColorOn) { 'always' } else { 'never' }
    $a = @()
    if ($o.NoPager) { $a += '--no-pager' }
    $a += @('diff', "--color=$colorMode")
    if (-not $o.Stat -and -not $o.NameOnly -and -not $o.Word) { $a += '--color-moved' }
    if ($o.Word)     { $a += '--word-diff=color' }
    if ($o.Stat)     { $a += '--stat' }
    if ($o.NameOnly) { $a += '--name-only' }

    $desc = ''
    if ($o.Staged) {
        $a += '--cached'
        $desc = 'index vs HEAD (staged)'
    } elseif ($o.To) {
        if (-not $o.Base) { _GxRow 'fail' 'diff' '-To needs -Base: gx diff -Base <ref> -To <ref>'; return }
        foreach ($rf in $o.Base, $o.To) { if (-not (_GxRefExists $rf)) { _GxRow 'fail' 'ref' "unknown ref: $rf"; return } }
        $a += "$($o.Base)..$($o.To)"
        $desc = "$($o.Base)..$($o.To) (tip to tip)"
    } elseif ($o.Base -or $o.Main) {
        $base = if ($o.Base) { $o.Base } else { _GxDefaultBranch }
        $cur  = _GxCurrentBranch
        $note = ''
        if ($cur -and $cur -eq $base) {
            $remote = "origin/$base"
            if (_GxRefExists $remote) { $base = $remote; $note = "  (on $cur itself: comparing unpushed work against $remote)" }
            else { _GxRow 'warn' 'base' "on $cur and no origin/$cur to compare against"; return }
        }
        if (-not (_GxRefExists $base)) { _GxRow 'fail' 'base' "unknown ref: $base"; return }
        $a += "$base...HEAD"
        $desc = "$base...HEAD (merge-base; committed changes only)$note"
    } else {
        $wt = $true
        if (_GxRefExists 'HEAD') { $a += 'HEAD'; $desc = 'working tree vs HEAD (staged + unstaged)' }
        else { $desc = 'working tree vs index (no commits yet)' }
    }
    $paths = @($o.Paths | Where-Object { $_ })
    if ($paths.Count) { $a += '--'; $a += $paths; $desc += "  file: $($paths -join ', ')" }
    _GxRow 'info' 'comparing' $desc
    _GxGitLive $a
    if ($wt) {
        # git diff never shows brand-new untracked files: list them so they are not forgotten
        $ua = @('ls-files', '--others', '--exclude-standard')
        if ($paths.Count) { $ua += '--'; $ua += $paths }
        $u = @((_GxGit $ua).Lines | Where-Object { $_.Trim() })
        if ($u.Count) {
            _GxRow 'warn' 'untracked' "$($u.Count) new file(s) not in this diff  (git add -N <file> to include; gx status lists them)"
            foreach ($f in ($u | Select-Object -First 10)) { _GxLine $f }
            if ($u.Count -gt 10) { _GxLine "... and $($u.Count - 10) more" }
        }
    }
}
#endregion

#region Display metadata
$script:GxDisplayName = 'Git Executor (GX)'
$script:GxManifest = try {
    $manifestPath = if ($PSScriptRoot) { [System.IO.Path]::Combine($PSScriptRoot, 'gx.psd1') } else {
        $dir = if ($MyInvocation.MyCommand.Path) { Split-Path -Parent $MyInvocation.MyCommand.Path } else { $null }
        if ($dir) { [System.IO.Path]::Combine($dir, 'gx.psd1') } else { 'gx.psd1' }
    }
    if ($manifestPath -and [System.IO.File]::Exists($manifestPath)) { Import-PowerShellDataFile -Path $manifestPath } else { $null }
} catch { $null }
$script:GxVersion = if ($script:GxManifest -and $script:GxManifest.ModuleVersion) { $script:GxManifest.ModuleVersion.ToString() } else { '0.0.0' }
$script:GxPrerelease = if ($script:GxManifest -and $script:GxManifest.PrivateData.PSData.Prerelease) { "$($script:GxManifest.PrivateData.PSData.Prerelease)" } else { '' }
$script:GxDisplayVersion = 'v' + $script:GxVersion + $(if ($script:GxPrerelease) { ' ' + $script:GxPrerelease } else { '' })
#endregion

#region Configuration loading and example
function _GxConfigPath {
    if ($env:GX_CONFIG) { return $env:GX_CONFIG }
    return (Join-Path $HOME '.gx.json')
}

function _GxConfigStamp {
    $path = _GxConfigPath
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        return "$path|$([System.IO.File]::GetLastWriteTimeUtc($path).Ticks)"
    }
    return "$path|missing"
}

function _GxLoadConfig {
    $script:GxConfig = _GxDefaultConfig
    $c = $script:GxConfig
    $path = _GxConfigPath
    $script:GxConfigPath  = $path
    $script:GxConfigStamp = _GxConfigStamp
    $script:GxConfigState = @{ Loaded = $false; Error = $null; Unknown = @(); Notes = @() }
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return }
    $st = $script:GxConfigState
    try { $j = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop }
    catch { $st.Error = $_.Exception.Message; Write-Warning "gx: ignoring $path - $($st.Error)"; return }
    if ($j -isnot [hashtable]) { $st.Error = 'top level must be a JSON object'; Write-Warning "gx: ignoring $path - $($st.Error)"; return }

    try {
        $known = 'user', 'namespace', 'branch', 'logCount', 'commitTypes', 'commitTypesAdd', 'palette', 'pallete', 'providers', 'hosts',
                 'identity', 'identities', 'guard', 'recommended', 'roots', 'gitignore', 'traceLog', 'tokenHelperShell', 'originType', 'semver', 'tui', 'spinner', 'editor'
        $st.Unknown = @($j.Keys | Where-Object { $known -notcontains $_ })

        if ($j.ContainsKey('originType')) {
            if ($j.originType -in 'gitlab', 'github', 'gitea', 'custom') { $c.OriginType = [string]$j.originType }
            else { $st.Notes += 'originType must be gitlab, github, gitea or custom; using the default' }
        }
        if ($j.tui -is [hashtable]) {
            $t = $j.tui; $ct = $c.Tui
            $tuiKnown = 'enabled', 'showBorder', 'borderStyle', 'padding', 'width', 'maxWidth', 'titleAlign', 'borderRole', 'titleRole', 'contentRole', 'gradient'
            foreach ($k in $t.Keys) { if ($tuiKnown -notcontains $k) { $st.Notes += "tui.$k is not a known setting" } }
            if ($null -ne $t.enabled) {
                if ($t.enabled -is [bool]) { $ct.Enabled = $t.enabled } else { $st.Notes += 'tui.enabled must be true or false' }
            }
            if ($t.ContainsKey('showBorder')) {
                if ($t.showBorder -is [bool]) { $ct.ShowBorder = $t.showBorder } else { $st.Notes += 'tui.showBorder must be true or false' }
            }
            foreach ($entry in @(@('borderStyle', 'BorderStyle', @('Rounded', 'Thin', 'Double')), @('titleAlign', 'TitleAlign', @('Left', 'Center', 'Right')))) {
                $jsonKey, $configKey, $allowed = $entry
                if ($t.ContainsKey($jsonKey)) {
                    $match = @($allowed | Where-Object { $_ -ieq "$($t[$jsonKey])" } | Select-Object -First 1)
                    if ($match.Count) { $ct[$configKey] = $match[0] } else { $st.Notes += "tui.$jsonKey must be one of: $($allowed -join ', ')" }
                }
            }
            foreach ($entry in @(@('padding', 'Padding', 0, 8), @('width', 'Width', 0, 500), @('maxWidth', 'MaxWidth', 0, 500))) {
                $jsonKey, $configKey, $min, $max = $entry
                if ($t.ContainsKey($jsonKey)) {
                    $number = 0
                    if ([int]::TryParse("$($t[$jsonKey])", [ref]$number) -and $number -ge $min -and $number -le $max) { $ct[$configKey] = $number }
                    else { $st.Notes += "tui.$jsonKey must be an integer from $min to $max" }
                }
            }
            foreach ($entry in @(@('borderRole', 'BorderRole'), @('titleRole', 'TitleRole'), @('contentRole', 'ContentRole'))) {
                $jsonKey, $configKey = $entry
                if ($t.ContainsKey($jsonKey)) {
                    $role = "$($t[$jsonKey])"
                    if ($role -eq 'none' -or $c.Palette.ContainsKey($role)) { $ct[$configKey] = $role }
                    else { $st.Notes += "tui.$jsonKey must be none or a palette slot: $($c.Palette.Keys -join ', ')" }
                }
            }
            if ($t.gradient -is [hashtable]) {
                $g = $t.gradient; $cg = $ct.Gradient
                $gradientKnown = 'enabled', 'mode', 'steps', 'start', 'end', 'colorMode'
                foreach ($k in $g.Keys) { if ($gradientKnown -notcontains $k) { $st.Notes += "tui.gradient.$k is not a known setting" } }
                if ($null -ne $g.enabled) {
                    if ($g.enabled -is [bool]) { $cg.Enabled = $g.enabled } else { $st.Notes += 'tui.gradient.enabled must be true or false' }
                }
                if ($g.ContainsKey('steps')) {
                    $steps = 0
                    if ([int]::TryParse("$($g.steps)", [ref]$steps) -and $steps -ge 2 -and $steps -le 6) { $cg.Steps = $steps }
                    else { $st.Notes += 'tui.gradient.steps must be an integer from 2 to 6' }
                }
                foreach ($entry in @(@('mode', 'Mode', @('Horizontal', 'Vertical', 'PerToken')), @('colorMode', 'ColorMode', @('Auto', 'TrueColor', 'Xterm256')))) {
                    $jsonKey, $configKey, $allowed = $entry
                    if ($g.ContainsKey($jsonKey)) {
                        $match = @($allowed | Where-Object { $_ -ieq "$($g[$jsonKey])" } | Select-Object -First 1)
                        if ($match.Count) { $cg[$configKey] = $match[0] } else { $st.Notes += "tui.gradient.$jsonKey must be one of: $($allowed -join ', ')" }
                    }
                }
                foreach ($name in 'start', 'end') {
                    if ($g.ContainsKey($name)) {
                        $rgb = @($g[$name])
                        $valid = $rgb.Count -eq 3
                        $values = [System.Collections.Generic.List[int]]::new()
                        foreach ($part in $rgb) {
                            $n = 0
                            if (-not [int]::TryParse("$part", [ref]$n) -or $n -lt 0 -or $n -gt 255) { $valid = $false; break }
                            $values.Add($n)
                        }
                        if ($valid) { $cg[(Get-Culture).TextInfo.ToTitleCase($name)] = $values.ToArray() }
                        else { $st.Notes += "tui.gradient.$name must contain three integers from 0 to 255" }
                    }
                }
            } elseif ($t.ContainsKey('gradient')) { $st.Notes += 'tui.gradient must be an object' }
        } elseif ($j.ContainsKey('tui')) { $st.Notes += 'tui must be an object' }
        if ($j.spinner -is [hashtable]) {
            $sp = $j.spinner; $csp = $c.Spinner
            $spKnown = 'enabled', 'type', 'intervalMs', 'types'
            foreach ($k in $sp.Keys) { if ($spKnown -notcontains $k) { $st.Notes += "spinner.$k is not a known setting" } }
            if ($null -ne $sp.enabled) {
                if ($sp.enabled -is [bool]) { $csp.Enabled = $sp.enabled } else { $st.Notes += 'spinner.enabled must be true or false' }
            }
            if ($sp.ContainsKey('intervalMs')) {
                $ms = 0
                if ([int]::TryParse("$($sp.intervalMs)", [ref]$ms) -and $ms -ge 25 -and $ms -le 2000) { $csp.IntervalMs = $ms }
                else { $st.Notes += 'spinner.intervalMs must be an integer from 25 to 2000' }
            }
            if ($sp.types -is [hashtable]) {
                foreach ($tk in $sp.types.Keys) {
                    $frames = @($sp.types[$tk] | ForEach-Object { "$_" })
                    if (-not $frames.Count -or @($frames | Where-Object { $_ -notmatch '^[ -~]{1,8}$' }).Count) {
                        $st.Notes += "spinner.types.$tk must be a non-empty array of 1-8 printable ASCII characters per frame"
                    } else {
                        $csp.Types[$tk] = $frames
                    }
                }
            } elseif ($sp.ContainsKey('types')) { $st.Notes += 'spinner.types must be an object' }
            if ($sp.ContainsKey('type')) {
                $typeName = "$($sp.type)"
                if ($csp.Types.ContainsKey($typeName)) { $csp.Type = $typeName }
                else { $st.Notes += "spinner.type must be one of: $(($csp.Types.Keys | Sort-Object) -join ', ')" }
            }
        } elseif ($j.ContainsKey('spinner')) { $st.Notes += 'spinner must be an object' }
        if ($j.user)      { $c.User = "$($j.user)" }
        if ($j.namespace) { $c.Namespace = "$($j.namespace)" }
        if ($j.branch)    { $c.Branch = "$($j.branch)" }
        if ($null -ne $j.logCount) { $c.LogCount = [int]$j.logCount }
        if ($j.ContainsKey('tokenHelperShell')) {
            if ($j.tokenHelperShell -in 'PowerShell', 'Sh') { $c.TokenHelperShell = [string]$j.tokenHelperShell }
            else { $st.Notes += 'tokenHelperShell must be PowerShell or Sh; using PowerShell' }
        }
        if ($j.ContainsKey('semver')) {
            if ($j.semver -is [hashtable]) {
                foreach ($key in $j.semver.Keys) {
                    if ($key -ne 'tagSuffix') { $st.Notes += "semver.$key is not a known setting" }
                }
                if ($j.semver.ContainsKey('tagSuffix')) {
                    $suffix = $j.semver.tagSuffix
                    if ($null -eq $suffix -or $suffix -is [string]) { $c.Semver.TagSuffix = $suffix }
                    else { $st.Notes += 'semver.tagSuffix must be a string or null; using automatic tag detection' }
                }
            } else { $st.Notes += 'semver must be an object; using automatic tag detection' }
        }
        if ($j.commitTypes)    { $c.CommitTypes = @($j.commitTypes | ForEach-Object { "$_" }) }
        if ($j.commitTypesAdd) { $c.CommitTypes = @(@($c.CommitTypes) + @($j.commitTypesAdd | ForEach-Object { "$_" }) | Select-Object -Unique) }
        $palette = if ($j.Keys -contains 'palette') { $j.palette } else { $j.pallete }
        if ($palette -is [hashtable]) {
            foreach ($k in $palette.Keys) {
                if ($k -eq 'menu') {
                    if ($palette[$k] -isnot [hashtable]) { $st.Notes += 'palette.menu must be an object'; continue }
                    foreach ($role in $palette.menu.Keys) {
                        if (-not $c.Palette.Menu.ContainsKey($role)) { $st.Notes += "palette.menu.$role is not a known style role"; continue }
                        $value = $palette.menu[$role]
                        $properties = if ($value -is [hashtable]) { $value } else { @{ color = $value } }
                        foreach ($property in $properties.Keys) {
                            $setting = $properties[$property]
                            switch ($property) {
                                'color' {
                                    if (($setting -is [int] -or $setting -is [long]) -and $setting -ge 0 -and $setting -le 255) {
                                        $c.Palette.Menu[$role].Color = [int]$setting
                                    } else { $st.Notes += "palette.menu.$role.color must be an integer from 0 to 255" }
                                }
                                { $_ -in 'bold', 'italic' } {
                                    if ($setting -is [bool]) { $c.Palette.Menu[$role][$property] = $setting }
                                    else { $st.Notes += "palette.menu.$role.$property must be a boolean" }
                                }
                                default { $st.Notes += "palette.menu.$role.$property is not a known style property" }
                            }
                        }
                    }
                } elseif ($c.Palette.ContainsKey($k)) {
                    if ($null -eq $palette[$k]) { continue }
                    $colour = 0
                    if ([int]::TryParse("$($palette[$k])", [ref]$colour)) {
                        if ($colour -ge 0 -and $colour -le 255) { $c.Palette[$k] = $colour }
                        else { $st.Notes += "palette.$k must be an integer from 0 to 255" }
                    } else { throw "palette.$k must be an integer" }
                }
                else { $st.Notes += "palette.$k is not a known colour slot" }
            }
        }
        if ($j.providers -is [hashtable]) {
            foreach ($k in $j.providers.Keys) {
                $pv = $j.providers[$k]
                if (-not $c.Providers.ContainsKey($k) -or $pv -isnot [hashtable]) { $st.Notes += "providers.$k ignored (built-ins: $($c.Providers.Keys -join ', '))"; continue }
                if ($pv.server)   { $c.Providers[$k].Server = "$($pv.server)" }
                if ($pv.tokenVar) {
                    $c.Providers[$k].TokenVar = "$($pv.tokenVar)"
                    $c.Providers[$k].TokenVarConfigured = $true
                }
            }
        }
        if ($j.hosts -is [hashtable]) {
            foreach ($k in $j.hosts.Keys) {
                if ($c.Providers.ContainsKey("$($j.hosts[$k])")) { $c.Hosts[$k] = "$($j.hosts[$k])" } else { $st.Notes += "hosts.$k -> '$($j.hosts[$k])' is not one of: $($c.Providers.Keys -join ', ')" }
            }
        }
        $mkId = { param($x) if ($x -is [hashtable] -and $x.name -and $x.email -and "$($x.name)$($x.email)" -notmatch '[\r\n]') { @{ Name = "$($x.name)"; Email = "$($x.email)" } } else { $null } }
        if ($j.identity) { $id = & $mkId $j.identity; if ($id) { $c.Identity = $id } else { $st.Notes += 'identity needs name and email' } }
        if ($j.identities -is [hashtable]) {
            foreach ($k in $j.identities.Keys) { $id = & $mkId $j.identities[$k]; if ($id) { $c.Identities[$k] = $id } else { $st.Notes += "identities.$k needs name and email" } }
        }
        if ($j.guard -is [hashtable]) {
            $g = $j.guard; $cg = $c.Guard
            if ($null -ne $g.enabled)   { $cg.Enabled = [bool]$g.enabled }
            if ($null -ne $g.maxFileMB) { $cg.MaxFileMB = [double]$g.maxFileMB }
            if ($g.allowPaths)          { $cg.AllowPaths = @($g.allowPaths | ForEach-Object { "$_" }) }
            foreach ($e in @($g.extraNamePatterns)) {
                if ($e -is [hashtable] -and $e.re) { try { [void][regex]::new($e.re); $cg.NamePatterns += @{ Re = "$($e.re)"; Why = $(if ($e.why) { "$($e.why)" } else { 'custom pattern' }) } } catch { $st.Notes += "guard.extraNamePatterns: bad regex '$($e.re)'" } }
            }
            foreach ($e in @($g.extraContentPatterns)) {
                if ($e -is [hashtable] -and $e.re) { try { [void][regex]::new($e.re); $cg.ContentPatterns += @{ Re = "$($e.re)"; Name = $(if ($e.name) { "$($e.name)" } else { 'custom pattern' }) } } catch { $st.Notes += "guard.extraContentPatterns: bad regex '$($e.re)'" } }
            }
        }
        if ($j.recommended -is [hashtable]) { foreach ($k in $j.recommended.Keys) { $c.Recommended[$k] = "$($j.recommended[$k])" } }
        if ($j.roots) { $c.Roots = @($j.roots | ForEach-Object { "$_" }) }
        if ($j.traceLog) { $c.TraceLog = "$($j.traceLog)" }
        if ($j.ContainsKey('editor')) {
            if ($null -eq $j.editor -or ($j.editor -is [string] -and $j.editor.Trim())) {
                $c.Editor = if ($null -eq $j.editor) { $null } else { $j.editor.Trim() }
            } else { $st.Notes += 'editor must be a non-empty string or null' }
        }
        if ($j.gitignore -is [hashtable]) {
            if ($j.gitignore.default) { $c.Gitignore.Default = @($j.gitignore.default | ForEach-Object { "$_" }) }
            if ($j.gitignore.templates -is [hashtable]) {
                foreach ($k in $j.gitignore.templates.Keys) { $c.Gitignore.Templates[$k] = @($j.gitignore.templates[$k] | ForEach-Object { "$_" }) }
            }
        }
        $st.Loaded = $true
    } catch {
        $script:GxConfig = _GxDefaultConfig
        $st.Error = $_.Exception.Message
        Write-Warning "gx: ignoring $path - $($st.Error)"
    }
}

$script:GxConfigExample = @'
{
  "user": "sgkens",
  "namespace": "sgkens",
  "branch": "main",
  "originType": "gitlab",
  "logCount": 25,
  "tokenHelperShell": "PowerShell",
  "semver": { "tagSuffix": null },

  "identity": { "name": "Your Name", "email": "you@example.com" },
  "identities": {
    "github.com": { "name": "Your Name", "email": "you@users.noreply.github.com" }
  },

  "hosts": { "git.example.org": "gitlab" },
  "providers": {
    "gitlab": { "tokenVar": "GITLAB_API_KEY" },
    "gitea":  { "server": "codeberg.org", "tokenVar": "CODEBERG_TOKEN" },
    "forgejo": { "tokenVar": "FORGEJO_API_KEY" }
  },

  "commitTypesAdd": ["hotfix"],

  "guard": {
    "enabled": true,
    "maxFileMB": 5,
    "allowPaths": ["tests/fixtures/*"],
    "extraContentPatterns": [ { "name": "internal API key", "re": "corp_[A-Za-z0-9]{32}" } ]
  },

  "roots": ["~/src"],

  "traceLog": "~/.gx-trace.log",

  "tui": {
    "enabled": true,
    "showBorder": true,
    "borderStyle": "Rounded",
    "padding": 1,
    "width": 0,
    "maxWidth": 120,
    "titleAlign": "Left",
    "borderRole": "dim",
    "titleRole": "mode",
    "contentRole": "none",
    "gradient": {
      "enabled": true,
      "mode": "Horizontal",
      "steps": 4,
      "start": [0, 150, 255],
      "end": [255, 0, 150],
      "colorMode": "Auto"
    }
  },

  "gitignore": {
    "default": ["secrets", "os", "editor"],
    "templates": { "terraform": [".terraform/", "*.tfstate", "*.tfstate.*"] }
  },

  "palette": {
    "label": 39,
    "ok": 114,
    "warn": 214,
    "err": 203,
    "dim": 244,
    "hash": 214,
    "mode": 141,
    "subject": 252,
    "body": 250,
    "staged": 114,
    "deleted": 203,
    "modified": 216,
    "created": 81,
    "untracked": 151,
    "author": 117,
    "date": 109,
    "kvBracket": 13, "kvKey": 12, "kvValue": 8, "kvType": 6, "kvInfo": 7, "kvWarn": 3, "kvError": 1,
    "menu": {
      "title": {
        "color": 183,
        "bold": true
      },
      "controls": {
        "color": 117,
        "bold": true
      },
      "label": {
        "color": 252
      },
      "selected": {
        "color": 151,
        "bold": true
      },
      "description": {
        "color": 244,
        "italic": true
      },
      "hash": {
        "color": 182
      },
      "border": {
        "color": 60
      }
    }
  }
}
'@
#endregion

#region Repository author identity
function _GxIdentityFor {
    param([string]$Server)
    $c = $script:GxConfig
    if ($Server -and $c.Identities.ContainsKey($Server)) { return $c.Identities[$Server] }
    return $c.Identity
}

function _GxApplyIdentity {
    # Only ever fills a repo that has no local identity; never overwrites one.
    param([string]$Server)
    $id = _GxIdentityFor $Server
    if (-not $id) { return }
    $n = _GxGit @('config', '--local', '--get', 'user.name')
    $e = _GxGit @('config', '--local', '--get', 'user.email')
    if ($n.Ok -and $e.Ok) { _GxRow 'info' 'identity' "$($n.Text.Trim()) <$($e.Text.Trim())>  (already set in this repo)"; return }
    $a = if ($n.Ok) { $n } else { _GxGit @('config', '--local', 'user.name', $id.Name) -Mutating }
    $b = if ($e.Ok) { $e } else { _GxGit @('config', '--local', 'user.email', $id.Email) -Mutating }
    $name = if ($n.Ok) { $n.Text.Trim() } else { $id.Name }
    $email = if ($e.Ok) { $e.Text.Trim() } else { $id.Email }
    if ($a.Ok -and $b.Ok) { _GxRow 'ok' 'identity' "$name <$email>  (this repo only)" }
    else { _GxRow 'fail' 'identity' "$($a.Text) $($b.Text)" }
}
#endregion

#region Scaffolding and ignore templates
$script:GxIgnoreBuiltin = @{
    secrets    = @('.env', '.env.*', '!.env.example', '!.env.sample', '!.env.template', '*.pem', '*.key', '*.p12', '*.pfx', '*.kdbx',
                   'id_rsa', 'id_dsa', 'id_ecdsa', 'id_ed25519', '.netrc', '.git-credentials', 'credentials.json', 'secrets.json', '*.secret')
    os         = @('.DS_Store', 'Thumbs.db', 'desktop.ini', '*~')
    editor     = @('.vscode/', '.idea/', '*.swp', '*.swo')
    powershell = @('TestResults/', 'testResults.xml', 'coverage*.xml', '*.nupkg', 'Output/', 'out/', '*.log')
    node       = @('node_modules/', 'dist/', 'build/', '.cache/', '.parcel-cache/', 'coverage/', '.next/', '.nuxt/', 'npm-debug.log*', 'yarn-error.log*')
    python     = @('__pycache__/', '*.py[cod]', '.venv/', 'venv/', '.pytest_cache/', '.mypy_cache/', '*.egg-info/', 'dist/', 'build/')
    dotnet     = @('bin/', 'obj/', '.vs/', '*.user', '*.suo', 'packages/')
    hugo       = @('public/', 'resources/_gen/', '.hugo_build.lock')
    jekyll     = @('_site/', '.jekyll-cache/', '.sass-cache/', 'vendor/')
    eleventy   = @('_site/', 'node_modules/')
    php        = @('vendor/', 'composer.phar', '.phpunit.result.cache')
    rust       = @('target/')
    go         = @('*.exe', '*.test', 'vendor/', 'bin/')
}

function _GxIgnoreTemplates {
    $all = @{}
    foreach ($k in $script:GxIgnoreBuiltin.Keys) { $all[$k] = $script:GxIgnoreBuiltin[$k] }
    foreach ($k in $script:GxConfig.Gitignore.Templates.Keys) { $all[$k] = $script:GxConfig.Gitignore.Templates[$k] }
    return $all
}

function _GxWriteText {
    param([string]$Path, [string]$Text)
    if ($script:GxTrace) { _GxTrace -Kind 'file' -Text "write $Path ($($Text.Length) chars)" }
    [System.IO.File]::WriteAllText($Path, $Text, [System.Text.UTF8Encoding]::new($false))
}

function _GxScaffoldIgnore {
    # Appends the templates that are not already in .gitignore (marked "# gx:<name>"). Idempotent.
    param([string]$Root, [string[]]$Names)
    $all = _GxIgnoreTemplates
    $unknown = @($Names | Where-Object { -not $all.ContainsKey($_) })
    if ($unknown.Count) { _GxRow 'fail' 'gitignore' "unknown template(s): $($unknown -join ', ')  (known: $((@($all.Keys) | Sort-Object) -join ', '))"; return }
    $path = Join-Path $Root '.gitignore'
    $existing = if (Test-Path -LiteralPath $path) { [System.IO.File]::ReadAllText($path) } else { '' }
    $have = @($existing -split "`r?`n")
    $add = [System.Text.StringBuilder]::new()
    $done = @(); $skipped = @()
    foreach ($n in ($Names | Select-Object -Unique)) {
        if ($have -contains "# gx:$n") { $skipped += $n; continue }
        $lines = @($all[$n] | Where-Object { $have -notcontains $_ })
        [void]$add.Append("# gx:$n`n")
        foreach ($l in $lines) { [void]$add.Append("$l`n") }
        [void]$add.Append("`n")
        $done += $n
    }
    if (-not $done.Count) { _GxRow 'info' 'gitignore' "already has: $($skipped -join ', ')"; return }
    if ($script:GxDry) { _GxRow 'dry' 'gitignore' "would add: $($done -join ', ')"; return }
    $sep = if ($existing -and -not $existing.EndsWith("`n")) { "`n" } else { '' }
    _GxWriteText $path ($existing + $sep + $add.ToString())
    _GxRow 'ok' 'gitignore' "$(if ($existing) { 'updated' } else { 'created' }): $($done -join ', ')"
}

$script:GxMit = @'
MIT License

Copyright (c) {year} {holder}

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
'@

function _GxScaffoldFiles {
    param([string]$Root, [string]$RepoName, [bool]$Readme, [string]$License)
    if ($Readme) {
        $p = Join-Path $Root 'README.md'
        if (Test-Path -LiteralPath $p) { _GxRow 'info' 'readme' 'README.md already exists' }
        elseif ($script:GxDry) { _GxRow 'dry' 'readme' 'would create README.md' }
        else { _GxWriteText $p "# $RepoName`n`n"; _GxRow 'ok' 'readme' 'created README.md' }
    }
    if ($License) {
        if ($License -ne 'MIT') { _GxRow 'fail' 'license' "only 'MIT' is built in (got '$License')"; return }
        $p = Join-Path $Root 'LICENSE'
        if (Test-Path -LiteralPath $p) { _GxRow 'info' 'license' 'LICENSE already exists' }
        elseif ($script:GxDry) { _GxRow 'dry' 'license' 'would create LICENSE (MIT)' }
        else {
            $holder = $null
            if ($script:GxConfig.Identity) { $holder = $script:GxConfig.Identity.Name }
            if (-not $holder) { $u = _GxGit @('config', '--get', 'user.name'); if ($u.Ok -and $u.Text.Trim()) { $holder = $u.Text.Trim() } }
            if (-not $holder) { $holder = _GxFirst $env:GX_USER $script:GxConfig.User }
            _GxWriteText $p ($script:GxMit.Replace('{year}', [string](Get-Date).Year).Replace('{holder}', $holder).Replace("`r`n", "`n") + "`n")
            _GxRow 'ok' 'license' "created LICENSE (MIT, $holder)"
        }
    }
}

function _GxIgnoreMode {
    param([hashtable]$o)
    _GxHeader 'ignore' (Split-Path -Leaf (Get-Location).Path)
    $all = _GxIgnoreTemplates
    if ($o.List -or -not $o.Names.Count) {
        foreach ($k in (@($all.Keys) | Sort-Object)) { _GxRow 'info' $k (($all[$k] | Select-Object -First 5) -join '  ') }
        $def = @($script:GxConfig.Gitignore.Default)
        _GxRow 'info' 'init default' ($def -join ', ')
        $script:GxData['templates'] = @($all.Keys | Sort-Object)
        return
    }
    $root = _GxInRepo
    if (-not $root) { $root = (Get-Location).Path }
    _GxScaffoldIgnore $root $o.Names
    # already-tracked files are not affected by .gitignore: say so
    $tracked = _GxGit @('ls-files', '-ci', '--exclude-standard')
    $t = if ($tracked.Ok) { @($tracked.Lines | Where-Object { $_.Trim() }) } else { @() }
    if ($t.Count) {
        _GxRow 'warn' 'tracked' "$($t.Count) tracked file(s) match the ignore rules and stay tracked (git rm --cached <file> to stop)"
        foreach ($f in ($t | Select-Object -First 8)) { _GxLine $f }
    }
}
#endregion

#region Tag
function _GxParseSemver {
    param([string]$Tag)
    if ($Tag -match '^(?<p>v?)(?<a>\d+)\.(?<b>\d+)\.(?<c>\d+)(?<rest>[-+].*)?$') {
        return [pscustomobject]@{ Prefix = $Matches.p; Major = [int]$Matches.a; Minor = [int]$Matches.b; Patch = [int]$Matches.c; Pre = [bool]$Matches.rest; Tag = $Tag }
    }
    return $null
}

function _GxLatestSemverTag {
    $r = _GxGit @('tag', '--list')
    $v = @($r.Lines | ForEach-Object { _GxParseSemver $_ } | Where-Object { $_ -and -not $_.Pre })
    if (-not $v.Count) { return $null }
    return ($v | Sort-Object Major, Minor, Patch | Select-Object -Last 1)
}

function _GxSyncManifestVersion {
    param([string]$TagName, [string]$Root)
    if ($TagName -notmatch '^v?(\d+\.\d+\.\d+)') { return @() }
    $ver = $Matches[1]
    $updated = @()
    $pkg = Join-Path $Root 'package.json'
    if (Test-Path -LiteralPath $pkg -PathType Leaf) {
        $raw = [System.IO.File]::ReadAllText($pkg)
        if ($raw -match '("version"\s*:\s*")[^"]*(")') {
            $next = [regex]::Replace($raw, '("version"\s*:\s*")[^"]*(")', "`${1}$ver`${2}", 1)
            if ($next -cne $raw) {
                if (-not $script:GxDry) { _GxWriteText $pkg $next }
                $updated += 'package.json'
            }
        }
    }
    foreach ($psd in @(Get-ChildItem -LiteralPath $Root -Filter '*.psd1' -File -ErrorAction SilentlyContinue)) {
        $raw = [System.IO.File]::ReadAllText($psd.FullName)
        if ($raw -match "(?m)^(\s*ModuleVersion\s*=\s*')[^']*(')") {
            $next = [regex]::Replace($raw, "(?m)^(\s*ModuleVersion\s*=\s*')[^']*(')", "`${1}$ver`${2}", 1)
            if ($next -cne $raw) {
                if (-not $script:GxDry) { _GxWriteText $psd.FullName $next }
                $updated += $psd.Name
            }
        }
    }
    return $updated
}

function _GxTag {
    param([hashtable]$o)
    _GxHeader 'tag' (_GxCurrentBranch)
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }
    $remote = _GxFirst $o.Remote 'origin'

    # ---- delete -------------------------------------------------------------
    if ($o.Delete) {
        if (-not (_GxRefExists "refs/tags/$($o.Delete)")) { _GxRow 'fail' 'tag' "no such tag: $($o.Delete)"; return }
        if ($o.Push -and -not $o.Force) {
            _GxRow 'fail' 'delete' 'deleting a tag on the remote rewrites what others may have pulled: add -Force'
            return
        }
        if ($o.Push -and -not (_GxRemoteUrl $remote)) { _GxRow 'fail' 'remote' "no '$remote' remote"; return }
        $d = _GxGit @('tag', '-d', '--', $o.Delete) -Mutating
        if (-not $d.Ok) { _GxRow 'fail' 'tag' $d.Text; return }
        _GxRow 'ok' 'deleted' "$($o.Delete)  (local)"
        if ($o.Push) {
            [void](_GxDoPush @($remote, ":refs/tags/$($o.Delete)") (_GxRemoteCtx $remote))
        } else { _GxLine "remote copy untouched (add -Push -Force to delete it there too)" }
        return
    }

    # ---- list -------------------------------------------------------------------
    if (-not $o.Name -and -not $o.Bump) {
        $fmt = '%(refname:short)|%(creatordate:short)|%(objecttype)|%(subject)'
        $r = _GxGit @('for-each-ref', '--sort=-creatordate', "--format=$fmt", 'refs/tags')
        $limit = if ($o.Count -eq 0) { 100000 } elseif ($o.Count -gt 0) { $o.Count } else { 15 }
        $p = $script:GxConfig.Palette
        $rows = @()
        foreach ($l in ($r.Lines | Where-Object { $_.Trim() } | Select-Object -First $limit)) {
            $f = $l -split '\|', 4
            $kind = if ($f[2] -eq 'tag') { 'annotated' } else { 'lightweight' }
            _GxOut ('  ' + (_GxC $p.ok $f[0].PadRight(16)) + ' ' + (_GxC $p.dim ($f[1] + '  ' + $kind.PadRight(11))) + ' ' + $f[3])
            $rows += @{ Name = $f[0]; Date = $f[1]; Kind = $kind; Subject = $f[3] }
        }
        $script:GxData['tags'] = $rows
        if (-not $rows.Count) { _GxRow 'info' 'tags' 'none yet  (gx tag v0.1.0, or gx tag -Bump minor)' }
        $near = _GxGit @('describe', '--tags', '--abbrev=0')
        if ($near.Ok -and $near.Lines.Count) {
            $n = _GxGit @('rev-list', '--count', "$($near.Lines[0])..HEAD")
            $cnt = if ($n.Ok) { [int]$n.Lines[0] } else { 0 }
            _GxRow $(if ($cnt) { 'warn' } else { 'ok' }) 'unreleased' "$cnt commit(s) since $($near.Lines[0])"
            if ($cnt) {
                $lg = _GxGit @('log', '--pretty=format:%h %s', '-n5', "$($near.Lines[0])..HEAD")
                foreach ($x in ($lg.Lines | Where-Object { $_.Trim() })) { _GxLine $x }
                if ($cnt -gt 5) { _GxLine "... and $($cnt - 5) more" }
            }
            $script:GxData['unreleased'] = @{ Since = $near.Lines[0]; Commits = $cnt }
        }
        return
    }

    # ---- create -----------------------------------------------------------------------
    $name = $o.Name
    if ($name -and $o.Bump) { _GxRow 'fail' 'tag' 'give a tag name or -Bump, not both'; return }
    if ($o.Bump) {
        $lt = _GxLatestSemverTag
        if ($lt) {
            $ma = $lt.Major; $mi = $lt.Minor; $pa = $lt.Patch
            switch ($o.Bump) {
                'major' { $ma++; $mi = 0; $pa = 0 }
                'minor' { $mi++; $pa = 0 }
                'patch' { $pa++ }
            }
            $name = "$($lt.Prefix)$ma.$mi.$pa"
            _GxRow 'info' 'bump' "$($lt.Tag) -> $name  ($($o.Bump))"
        } else {
            $name = switch ($o.Bump) { 'major' { 'v1.0.0' } 'minor' { 'v0.1.0' } default { 'v0.0.1' } }
            _GxRow 'info' 'bump' "no semver tags yet -> $name"
        }
    }
    if (-not (_GxGit @('check-ref-format', "refs/tags/$name")).Ok -or $name -notmatch '^[A-Za-z0-9._/+-]+$') { _GxRow 'fail' 'tag' "invalid tag name: $name"; return }
    $ref = _GxFirst $o.Base 'HEAD'
    if (-not (_GxRefExists $ref)) { _GxRow 'fail' 'tag' "unknown ref: $ref$(if ($ref -eq 'HEAD') { '  (no commits yet)' })"; return }
    $exists = _GxRefExists "refs/tags/$name"
    if ($exists -and -not $o.Force) { _GxRow 'fail' 'tag' "$name already exists (-Force moves it; it will need a forced push if already published)"; return }

    $dirty = @((_GxGit @('status', '--porcelain')).Lines | Where-Object { $_.Trim() }).Count
    if ($dirty -and $ref -eq 'HEAD') { _GxRow 'info' 'note' "$dirty uncommitted change(s): the tag points at the last commit, not the working tree" }
    if ($o.Push) {
        $ab = _GxAheadBehind
        if ($ab -and $ab.Ahead -gt 0 -and $ref -eq 'HEAD') { _GxRow 'info' 'note' "$($ab.Ahead) unpushed commit(s): pushing the tag sends the commits it needs, but not the branch (gx push)" }
    }

    if ($o.SyncManifest) {
        $root = _GxInRepo
        $synced = @(_GxSyncManifestVersion $name $root)
        if ($synced.Count) { _GxRow $(if ($script:GxDry) { 'dry' } else { 'ok' }) 'manifest' "$name -> $($synced -join ', ')" }
        else { _GxRow 'info' 'manifest' 'no package.json or *.psd1 ModuleVersion updated' }
    }

    $ta = @('tag')
    if ($exists) { $ta += '-f' }
    if ($o.Lightweight) {
        $ta += @('--', $name)
    } else {
        $defaultAnnotation = if ($name -match '^v?(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)-release(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$') {
            'release'
        } else { 'snapshot' }
        $ta += @('-a', '-m', (_GxFirst $o.Annotation $o.Message $defaultAnnotation), '--', $name)
    }
    if ($o.Base) { $ta += $o.Base }
    $t = _GxGit $ta -Mutating
    if (-not $t.Ok) { _GxRow 'fail' 'tag' ($t.Lines | Select-Object -First 1); return }
    if (-not $script:GxDry) {
        $sha = (_GxGit @('rev-parse', '--short', "refs/tags/$name^{commit}")).Lines | Select-Object -First 1
        _GxRow 'ok' 'tag' "$name -> $sha  ($(if ($o.Lightweight) { 'lightweight' } else { 'annotated' }))"
    }
    if ($o.Push) {
        $pa = if ($exists -and $o.Force) { @('--force', $remote, $name) } else { @($remote, $name) }
        [void](_GxDoPush $pa (_GxRemoteCtx $remote))
    }
}
#endregion

#region Browser destinations
function _GxUrlPath {
    param([string]$Ref)
    return ((($Ref -split '/') | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/')
}

function _GxWebUrl {
    param($W, [string]$What, [string]$Branch, [string]$Sha, [string]$Default, [string]$File)
    $b = $W.Base
    $type = if ($W.Type -eq 'forgejo') { 'gitea' } else { $W.Type }
    $br = _GxUrlPath $Branch
    switch ($What) {
        'repo' { return $b }
        'mr' {
            switch ($type) { 'gitlab' { return "$b/-/merge_requests" } { $_ -in 'github', 'gitea' } { return "$b/pulls" } }
        }
        'new' {
            switch ($type) {
                'gitlab' { return "$b/-/merge_requests/new?merge_request%5Bsource_branch%5D=$([uri]::EscapeDataString($Branch))" }
                'github' { return "$b/compare/${br}?expand=1" }
                'gitea'  { return "$b/compare/$(_GxUrlPath $Default)...$br" }
            }
        }
        'issues' {
            switch ($type) { 'gitlab' { return "$b/-/issues" } { $_ -in 'github', 'gitea' } { return "$b/issues" } }
        }
        'ci' {
            switch ($type) { 'gitlab' { return "$b/-/pipelines" } { $_ -in 'github', 'gitea' } { return "$b/actions" } }
        }
        'branch' {
            switch ($type) { 'gitlab' { return "$b/-/tree/$br" } 'github' { return "$b/tree/$br" } 'gitea' { return "$b/src/branch/$br" } }
        }
        'commit' {
            switch ($type) { 'gitlab' { return "$b/-/commit/$Sha" } { $_ -in 'github', 'gitea' } { return "$b/commit/$Sha" } }
        }
        'tags' {
            switch ($type) { 'gitlab' { return "$b/-/tags" } { $_ -in 'github', 'gitea' } { return "$b/tags" } }
        }
        'releases' {
            switch ($type) { 'gitlab' { return "$b/-/releases" } { $_ -in 'github', 'gitea' } { return "$b/releases" } }
        }
        'file' {
            $fp = _GxUrlPath $File
            switch ($type) { 'gitlab' { return "$b/-/blob/$br/$fp" } 'github' { return "$b/blob/$br/$fp" } 'gitea' { return "$b/src/branch/$br/$fp" } }
        }
    }
    return $null
}

function _GxOpen {
    param([hashtable]$o)
    _GxHeader 'open' (_GxCurrentBranch)
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }
    $remote = _GxFirst $o.Remote 'origin'
    $w = _GxWebInfo $remote
    if (-not $w) { _GxRow 'fail' 'remote' "no usable '$remote' remote  (gx setup)"; return }
    if ($o.TypeBound) { $w.Type = $o.Type }

    $arg = _GxFirst $o.What 'repo'
    $k = $arg.ToLower()
    $what = switch -Regex ($k) {
        '^(repo|home)$'                                         { 'repo' }
        '^(mr|mrs|pr|prs|pulls|merge-requests)$'                { 'mr' }
        '^(new|new-mr|new-pr|newmr|newpr|compare)$'             { 'new' }
        '^(issues?)$'                                           { 'issues' }
        '^(ci|pipelines?|actions)$'                             { 'ci' }
        '^branch$'                                              { 'branch' }
        '^commit$'                                              { 'commit' }
        '^tags$'                                                { 'tags' }
        '^releases?$'                                           { 'releases' }
        default                                                 { $null }
    }
    $file = $null
    if (-not $what) {
        $tr = _GxGit @('ls-files', '--full-name', '--', $arg)
        if ($tr.Ok -and $tr.Lines.Count -and $tr.Lines[0].Trim()) { $what = 'file'; $file = $tr.Lines[0] }
        else { _GxRow 'fail' 'open' "unknown target '$arg'  (repo, mr, new, issues, ci, branch, commit, tags, releases, or a tracked file)"; return }
    }
    $br = _GxCurrentBranch
    if (-not $br) { $br = _GxDefaultBranch }
    $sha = ((_GxGit @('rev-parse', 'HEAD')).Lines | Select-Object -First 1)
    $url = _GxWebUrl $w $what $br $sha (_GxDefaultBranch) $file
    if (-not $url) {
        _GxRow 'fail' 'open' "'$what' is not known for host $($w.Server) (type: $($w.Type)) - map the host under ""hosts"" in the config, or pass -OriginType"
        return
    }
    _GxRow 'ok' 'url' $url
    $script:GxData['url'] = $url
    if ($o.Print) { return }
    if (_GxOpenUrl $url) { _GxRow 'ok' 'open' 'opened in your browser' } else { _GxRow 'warn' 'open' 'could not launch a browser - open the url above' }
}

function _GxWebInfo {
    param([string]$Remote)
    $p = _GxParseUrl (_GxRemoteUrl $Remote)
    if (-not $p) { return $null }
    return [pscustomobject]@{ Type = (_GxInferType $p.Server 'custom'); Server = $p.Server; Path = $p.Path; Base = "https://$($p.Server)/$($p.Path)" }
}
#endregion

#region Repository sweep and credential migration
function _GxFindRepos {
    param([string[]]$Roots, [int]$Depth)
    $skip = @('node_modules', 'vendor', 'bin', 'obj', 'target', 'dist', 'build', '__pycache__', 'venv')
    $found = [System.Collections.Generic.List[string]]::new()
    $queue = [System.Collections.Generic.Queue[object]]::new()
    foreach ($r in $Roots) {
        $rp = (Resolve-Path -LiteralPath $r -ErrorAction SilentlyContinue).Path
        if ($rp) { $queue.Enqueue(@($rp, 0)) }
    }
    while ($queue.Count) {
        $item = $queue.Dequeue(); $dir = $item[0]; $d = $item[1]
        if (Test-Path -LiteralPath (Join-Path $dir '.git')) { if (-not $found.Contains($dir)) { $found.Add($dir) }; continue }
        if ($d -ge $Depth) { continue }
        foreach ($ch in (Get-ChildItem -LiteralPath $dir -Directory -Force -ErrorAction SilentlyContinue)) {
            if ($ch.Name.StartsWith('.') -or $skip -contains $ch.Name) { continue }
            $queue.Enqueue(@($ch.FullName, ($d + 1)))
        }
    }
    return @($found | Sort-Object)
}

function _GxSweepRepo {
    param([string]$Path)
    $script:GxDir = $Path
    try {
        $w = _GxWorkStatus
        $state = _GxRepoState
        $urls = _GxGit @('config', '--local', '--get-regexp', '^remote\..*\.url$')
        $remotes = @()
        foreach ($l in @($urls.Lines | Where-Object { $_ -match '^remote\.' })) {
            if ($l -notmatch '^remote\.(?<n>.+)\.url\s+(?<u>.+)$') { continue }
            $name = $Matches.n; $raw = $Matches.u
            $p = _GxParseUrl $raw
            $auth = 'unknown'
            if ($p) {
                if ($p.HasToken) { $auth = 'PLAINTEXT' }
                elseif ($p.Scheme -eq 'ssh') { $auth = 'ssh' }
                else {
                    $v = _GxHelperVar $p.Server
                    if ($v) { $auth = if ([Environment]::GetEnvironmentVariable($v)) { 'env' } else { 'env (unset)' } } else { $auth = 'no helper' }
                }
            }
            $remotes += @{ Name = $name; Url = (_GxMask $raw); Auth = $auth }
        }
        $worst = '-'
        if ($remotes.Count) {
            foreach ($cand in 'PLAINTEXT', 'env (unset)', 'no helper', 'unknown', 'env', 'ssh') { if (@($remotes | Where-Object { $_.Auth -eq $cand }).Count) { $worst = $cand; break } }
        }
        return [pscustomobject]@{
            Path = $Path; Branch = $(if ($w.Head -and $w.Head -ne '(detached)') { $w.Head } else { '(detached)' }); Upstream = $w.Upstream
            Ahead = $w.Ahead; Behind = $w.Behind; Staged = $w.Staged; Modified = $w.Modified; Untracked = $w.Untracked; Unmerged = $w.Unmerged
            State = $state; Remotes = $remotes; Auth = $worst
        }
    } finally { $script:GxDir = $null }
}

function _GxMigrateRemote {
    # strips a token out of one remote's URL and installs the env-reading helper. Returns 'migrated' | 'skipped' | 'failed'
    param([string]$Path, [string]$Remote, [hashtable]$o)
    $script:GxDir = $Path
    try {
        $p = _GxParseUrl (_GxRemoteUrl $Remote)
        if (-not $p -or -not $p.HasToken) { return 'skipped' }
        $label = "$(Split-Path -Leaf $Path)/$Remote"
        $type = _GxInferType $p.Server 'gitlab'
        $tokenVar = _GxFirst $o.TokenVar $script:GxConfig.Providers[$type].TokenVar
        $user = _GxFirst $p.User $env:GX_USER $script:GxConfig.User
        if (-not $tokenVar) { _GxRow 'warn' $label 'unknown token variable for this host: pass -TokenVar'; return 'skipped' }
        $bad = _GxCheckParts $p.Server $tokenVar $user 'x' 'x'
        if ($bad) { _GxRow 'warn' $label "$($bad[0]): $($bad[1])"; return 'skipped' }
        $envVal = [Environment]::GetEnvironmentVariable($tokenVar)
        if (-not $envVal) {
            _GxRow 'warn' $label ('$env:' + $tokenVar + ' is not set - left as is so it keeps working (set it, then re-run)')
            return 'skipped'
        }
        if ($p.Token -and $p.Token -ne $envVal -and -not $o.Force) {
            _GxRow 'warn' $label ('embedded token differs from $env:' + $tokenVar + ' - after migration this repo would use $env:' + $tokenVar + '; -Force to proceed')
            return 'skipped'
        }
        $g = _GxGit @('remote', 'set-url', $Remote, $p.Clean) -Mutating
        if (-not $g.Ok) { _GxRow 'fail' $label $g.Text; return 'failed' }
        $q = $script:GxQuiet; $script:GxQuiet = $true
        try { $hOk = _GxSetHelper $p.Server $user $tokenVar 'Env' } finally { $script:GxQuiet = $q }
        if (-not $hOk) { _GxRow 'fail' $label 'could not install the credential helper'; return 'failed' }
        $pu = _GxGit @('config', '--local', '--get-all', "remote.$Remote.pushurl")
        if ($pu.Ok -and -not (_GxMigratePushUrls $Remote $pu.Lines)) { return 'failed' }
        _GxRow $(if ($script:GxDry) { 'info' } else { 'ok' }) $(if ($script:GxDry) { 'would migrate' } else { 'migrated' }) ($label + ':  token removed from the URL, helper reads $env:' + $tokenVar)
        return 'migrated'
    } finally { $script:GxDir = $null }
}

function _GxSweep {
    param([hashtable]$o)
    $roots = @($o.Roots | Where-Object { $_ })
    if (-not $roots.Count) { $roots = @($script:GxConfig.Roots) }
    if (-not $roots.Count) { $roots = @('.') }
    $depth = if ($o.Depth -ge 0) { $o.Depth } else { 2 }
    _GxHeader 'sweep' ($roots -join ', ')
    $repos = @(_GxFindRepos $roots $depth)
    if (-not $repos.Count) { _GxRow 'warn' 'sweep' "no git repositories found (depth $depth) - pass a folder, or set ""roots"" in the config"; return }

    $p = $script:GxConfig.Palette
    $base = "$((Resolve-Path -LiteralPath $roots[0] -ErrorAction SilentlyContinue).Path)"
    $items = foreach ($r in $repos) {
        $it = _GxSweepRepo $r
        $rel = if ($roots.Count -eq 1 -and $base -and $r.StartsWith($base) -and $r.Length -gt $base.Length) { $r.Substring($base.Length).TrimStart('/', '\') } else { Split-Path -Leaf $r }
        $it | Add-Member -NotePropertyName Name -NotePropertyValue $(if ($rel) { $rel } else { Split-Path -Leaf $r }) -PassThru
    }
    $items = @($items)
    $wn = [Math]::Min(34, [Math]::Max(4, ($items | ForEach-Object { $_.Name.Length } | Measure-Object -Maximum).Maximum))
    $wb = [Math]::Min(22, [Math]::Max(6, ($items | ForEach-Object { $_.Branch.Length } | Measure-Object -Maximum).Maximum))
    _GxOut ('  ' + (Clap -Cells @(
        @{ Text = (_GxC $p.dim 'repo');    Width = $wn },
        @{ Text = (_GxC $p.dim 'branch');  Width = $wb },
        @{ Text = (_GxC $p.dim 'sync');    Width = 8 },
        @{ Text = (_GxC $p.dim 'changes'); Width = 22 },
        @{ Text = (_GxC $p.dim 'auth') }
    ) -Separator '  '))
    $tot = @{ dirty = 0; ahead = 0; behind = 0; plain = 0; noup = 0; state = 0 }
    foreach ($it in $items) {
        $sync = if (-not $it.Upstream) { '-' } elseif (-not $it.Ahead -and -not $it.Behind) { '=' } else { (@($(if ($it.Ahead) { "+$($it.Ahead)" }), $(if ($it.Behind) { "-$($it.Behind)" })) | Where-Object { $_ }) -join ' ' }
        $ch = @(); if ($it.Unmerged) { $ch += "$($it.Unmerged) conflict" }; if ($it.Staged) { $ch += "$($it.Staged) staged" }; if ($it.Modified) { $ch += "$($it.Modified) mod" }; if ($it.Untracked) { $ch += "$($it.Untracked) new" }
        $chT = if ($ch.Count) { $ch -join ', ' } else { 'clean' }
        $dirty = [bool]$ch.Count
        if ($dirty) { $tot.dirty++ }; if ($it.Ahead) { $tot.ahead++ }; if ($it.Behind) { $tot.behind++ }
        if ($it.Auth -eq 'PLAINTEXT') { $tot.plain++ }; if (-not $it.Upstream) { $tot.noup++ }; if ($it.State) { $tot.state++ }
        $cSync = if ($sync -eq '=') { $p.ok } elseif ($sync -eq '-') { $p.dim } else { $p.warn }
        $cCh   = if ($it.Unmerged) { $p.err } elseif ($dirty) { $p.warn } else { $p.ok }
        $cAuth = switch ($it.Auth) { 'PLAINTEXT' { $p.err } 'env' { $p.ok } 'env (unset)' { $p.warn } default { $p.dim } }
        $stateTag = if ($it.State) { "   [$($it.State)]" } else { '' }
        _GxOut ('  ' + (Clap -Cells @(
            @{ Text = $it.Name;                  Width = $wn; Truncate = $true; TruncateSuffix = '~' },
            @{ Text = (_GxC $p.dim $it.Branch);  Width = $wb; Truncate = $true; TruncateSuffix = '~' },
            @{ Text = (_GxC $cSync $sync);       Width = 8 },
            @{ Text = (_GxC $cCh $chT);          Width = 22 },
            @{ Text = (_GxC $cAuth ($it.Auth + $stateTag)) }
        ) -Separator '  '))
        if ($o.Detail -eq 'Full') { foreach ($r in $it.Remotes) { _GxLine "$($r.Name): $($r.Url)  [$($r.Auth)]" } }
    }
    $script:GxData['sweep'] = @($items | ForEach-Object { @{ Name = $_.Name; Path = $_.Path; Branch = $_.Branch; Upstream = $_.Upstream; Ahead = $_.Ahead; Behind = $_.Behind
                                                           Staged = $_.Staged; Modified = $_.Modified; Untracked = $_.Untracked; Unmerged = $_.Unmerged; State = $_.State; Auth = $_.Auth
                                                           Remotes = $_.Remotes } })
    _GxRow 'info' 'summary' "$($items.Count) repos: $($tot.dirty) with changes, $($tot.ahead) ahead, $($tot.behind) behind, $($tot.noup) without upstream"
    if ($tot.plain) { _GxRow 'warn' 'plaintext' "$($tot.plain) repo(s) keep a token in .git/config  (gx sweep -Fix migrates them)" }
    else            { _GxRow 'ok' 'plaintext' 'no plaintext tokens in any remote url' }

    if ($o.Fix) {
        $mig = 0; $skip = 0; $fail = 0
        foreach ($it in ($items | Where-Object { $_.Auth -eq 'PLAINTEXT' })) {
            foreach ($rm in ($it.Remotes | Where-Object { $_.Auth -eq 'PLAINTEXT' })) {
                switch (_GxMigrateRemote $it.Path $rm.Name $o) { 'migrated' { $mig++ } 'failed' { $fail++ } default { $skip++ } }
            }
        }
        _GxRow $(if ($fail) { 'fail' } else { 'info' }) 'fix' "$mig migrated, $skip skipped, $fail failed"
        if ($mig -and -not $script:GxDry) {
            _GxRow 'warn' 'rotate' 'those tokens sat in plaintext .git/config files: rotate any that were ever synced, backed up or shared'
        }
    }
}
#endregion

#region Config command
function _GxConfigTreeRow {
    param(
        [string]$Label,
        [string]$Value = '',
        [string]$DisplayValue,
        [switch]$Last,
        [string]$Prefix = '  ',
        [string]$RecordLabel
    )
    $mv = _GxMask $Value
    $recLabel = if ($RecordLabel) { $RecordLabel } else { $Label }
    if ($null -ne $script:GxRows) { [void]$script:GxRows.Add([pscustomobject]@{ Level = 'info'; Label = $recLabel.Trim(); Value = $mv }) }
    if ($script:GxQuiet) { return }
    $p = $script:GxConfig.Palette
    $branch = if ($Last) { '╰─' } else { '├─' }
    $shownValue = if ($PSBoundParameters.ContainsKey('DisplayValue')) { _GxMask $DisplayValue } else { $mv }
    $shownValue = _GxStyleMissingValue $shownValue
    $gutter = (_GxC $p.dim ($Prefix + $branch))
    if ($Label -and $shownValue) {
        _GxEmit (Clap -Strings $gutter, (_GxC $p.label $Label), $shownValue -Width 0, 14, 0 -Separator ' ')
    } elseif ($Label) {
        _GxEmit ($gutter + ' ' + (_GxC $p.label $Label))
    } else {
        _GxEmit "$gutter $shownValue"
    }
}

function _GxConfigTreeProps {
    param(
        [string]$ParentLabel,
        [string[]]$Items,
        [switch]$LastParent
    )
    if (-not $Items -or -not $Items.Count) { return }
    $p = $script:GxConfig.Palette
    $trunk = if ($LastParent) { '   ' } else { '│  ' }
    for ($i = 0; $i -lt $Items.Count; $i++) {
        $isLast = ($i -eq ($Items.Count - 1))
        $branch = if ($isLast) { '╰─' } else { '├─' }
        $item = _GxMask $Items[$i]
        if ($null -ne $script:GxRows) { [void]$script:GxRows.Add([pscustomobject]@{ Level = 'info'; Label = $ParentLabel; Value = $item }) }
        if (-not $script:GxQuiet) {
            _GxEmit ('  ' + (_GxC $p.dim ($trunk + $branch)) + ' ' + (_GxStyleMissingValue $item))
        }
    }
}

function _GxConfigMode {
    param([hashtable]$o)
    _GxHeader 'config' $script:GxConfigPath
    $st = $script:GxConfigState
    $c = $script:GxConfig
    if ($o.Create) {
        if ((Test-Path -LiteralPath $script:GxConfigPath) -and -not $o.Force) { _GxRow 'fail' 'config' "already exists: $($script:GxConfigPath)  (-Force to overwrite)"; return }
        if ($script:GxDry) { _GxRow 'dry' 'config' "would write $($script:GxConfigPath)"; return }
        _GxWriteText $script:GxConfigPath ($script:GxConfigExample.Replace("`r`n", "`n") + "`n")
        _GxRow 'ok' 'config' "wrote an example to $($script:GxConfigPath) - edit it, then run gx config to check it"
        if (-not $script:GxNonInteractive) {
            try { _GxOpenInEditor $script:GxConfigPath }
            catch { _GxRow 'warn' 'editor' $_.Exception.Message }
        }
        return
    }
    if ($o.Open) {
        if (-not (Test-Path -LiteralPath $script:GxConfigPath)) {
            _GxRow 'fail' 'config' "no config file at $($script:GxConfigPath)  (run gx config -Create first)"
            return
        }
        if ($script:GxDry) {
            $ed = _GxFirst (_GxResolveEditor) '(no editor)'
            _GxRow 'dry' 'config' "would open $($script:GxConfigPath) in $ed"
            return
        }
        try {
            _GxOpenInEditor $script:GxConfigPath
            _GxRow 'ok' 'config' "opened $($script:GxConfigPath)"
        } catch {
            _GxRow 'fail' 'editor' $_.Exception.Message
        }
        return
    }
    if ($st.Loaded) { _GxRow 'ok' 'file' "loaded: $($script:GxConfigPath)" }
    elseif ($st.Error) { _GxRow 'fail' 'file' "$($script:GxConfigPath): $($st.Error)" }
    else { _GxRow 'info' 'file' "none at $($script:GxConfigPath)  (gx config -Create writes an example)" }
    if ($st.Unknown.Count) { _GxRow 'warn' 'unknown keys' ($st.Unknown -join ', ') }
    foreach ($n in $st.Notes) { _GxRow 'warn' 'note' $n }

    _GxEmit ''
    _GxEmitHelpGroup 'identity & defaults'
    $ns = _GxFirst $env:GX_NAMESPACE $c.Namespace $c.User
    _GxConfigTreeRow 'origin type' ($c.OriginType + ' (default for new remotes; existing inferred)')
    _GxConfigTreeRow 'user' $c.User
    _GxConfigTreeProps 'user' @(
        (New-kvstring "{confval:kv:namespace=$ns}"),
        (New-kvstring "{confval:kv:branch=$($c.Branch)}"),
        (New-kvstring "{confval:kv:logCount=$($c.LogCount)}")
    )
    $zedCmd = Get-Command 'zed' -ErrorAction SilentlyContinue
    $edShown = _GxFirst $env:GX_EDITOR $c.Editor $env:VISUAL $env:EDITOR $(if ($zedCmd) { 'zed (in PATH)' }) (_GxGit @('config', '--get', 'core.editor')).Text.Trim() '(none set)'
    _GxConfigTreeRow 'editor' $edShown
    if ($c.Identity) { _GxConfigTreeRow 'identity' "$($c.Identity.Name) <$($c.Identity.Email)>" }
    foreach ($k in ($c.Identities.Keys | Sort-Object)) { _GxConfigTreeRow "identity $k" "$($c.Identities[$k].Name) <$($c.Identities[$k].Email)>" }
    if ($c.Roots.Count) { _GxConfigTreeRow 'roots' ($c.Roots -join ', ') }
    _GxConfigTreeRow 'trace log' $(if (_GxTraceLogPath) { "$(_GxTraceLogPath)  (used by -CommandTrace)" } else { 'none  (set "traceLog" or $env:GX_TRACE_LOG to keep a file of every -CommandTrace run)' }) -Last

    _GxEmit ''
    _GxEmitHelpGroup 'providers & hosts'
    $providerKeys = @($c.Providers.Keys | Sort-Object)
    $hasHosts = [bool]$c.Hosts.Count
    foreach ($k in $providerKeys) {
        $srv = if ($c.Providers[$k].Server) { $c.Providers[$k].Server } else { '(pass -Server)' }
        $tvar = if ($c.Providers[$k].TokenVar) { '$env:' + $c.Providers[$k].TokenVar } else { '(pass -TokenVar)' }
        _GxConfigTreeRow "provider $k" ''
        _GxConfigTreeProps "provider $k" @(
            (New-kvstring "{api:kv:server=$srv}"),
            (New-kvstring "{prop:kv:tokenVar=$tvar}")
        )
    }
    if ($hasHosts) { _GxConfigTreeRow 'hosts' ((@($c.Hosts.Keys) | Sort-Object | ForEach-Object { "$_ -> $($c.Hosts[$_])" }) -join ', ') }
    _GxConfigTreeRow 'token helper' $c.TokenHelperShell -Last

    _GxEmit ''
    _GxEmitHelpGroup 'commits, semver & guard'
    _GxConfigTreeRow 'semver suffix' $(if ($null -eq $c.Semver.TagSuffix) { '(automatic)' } elseif ($c.Semver.TagSuffix -eq '') { '(stable tags only)' } else { $c.Semver.TagSuffix })
    $gd = if ($c.Guard.Enabled) { 'on' } else { 'OFF' }
    _GxConfigTreeRow 'guard' $gd
    _GxConfigTreeProps 'guard' @(
        (New-kvstring "{confval:kv:maxFile=$($c.Guard.MaxFileMB)MB}"),
        (New-kvstring "{prop:kv:patterns=$($c.Guard.NamePatterns.Count) name, $($c.Guard.ContentPatterns.Count) content}"),
        (New-kvstring "{prop:kv:allowed=$(@($c.Guard.AllowPaths).Count)}")
    )
    _GxConfigTreeRow 'commit types' ($c.CommitTypes -join ', ')
    _GxConfigTreeRow 'init ignore' ($c.Gitignore.Default -join ', ') -Last

    _GxEmit ''
    _GxEmitHelpGroup 'tui, gradient & spinner'
    $t = $c.Tui; $g = $t.Gradient
    $border = if ($t.ShowBorder) { $t.BorderStyle } else { 'off' }
    _GxConfigTreeRow 'tui' $(if ($t.Enabled) { 'on' } else { 'off' })
    _GxConfigTreeProps 'tui' @(
        (New-kvstring "{confval:kv:border=$border}"),
        (New-kvstring "{confval:kv:width=$($t.Width)/$($t.MaxWidth)}"),
        (New-kvstring "{prop:kv:padding=$($t.Padding)}")
    )
    _GxConfigTreeRow 'gradient' $(if ($g.Enabled) { 'on' } else { 'off' })
    _GxConfigTreeProps 'gradient' @(
        (New-kvstring "{confval:kv:mode=$($g.Mode)}"),
        (New-kvstring "{prop:kv:steps=$($g.Steps)}"),
        (New-kvstring "{prop:kv:color=$($g.ColorMode)}"),
        (New-kvstring "{prop:kv:start=$($g.Start -join ',')}"),
        (New-kvstring "{prop:kv:end=$($g.End -join ',')}")
    )
    $sp = $c.Spinner
    _GxConfigTreeRow 'spinner' $(if ($sp.Enabled) { 'on' } else { 'off' }) -Last
    _GxConfigTreeProps 'spinner' @(
        (New-kvstring "{confval:kv:type=$($sp.Type)}"),
        (New-kvstring "{prop:kv:interval=$($sp.IntervalMs)ms}")
    ) -LastParent

    $script:GxData['config'] = @{ Path = $script:GxConfigPath; Loaded = $st.Loaded; Error = $st.Error; Unknown = $st.Unknown; User = $c.User; Branch = $c.Branch; Hosts = $c.Hosts; Roots = $c.Roots; TokenHelperShell = $c.TokenHelperShell; OriginType = $c.OriginType; Semver = $c.Semver; MenuPalette = $c.Palette.Menu; Tui = $c.Tui; Spinner = $c.Spinner; Editor = $c.Editor }
}
#endregion

#region Git config administration
function _GxWriteOutputFile {
    param([string]$Path, [string]$Text, [bool]$Force)
    $path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    if ($Force) { _GxWriteText $path $Text; return }
    $stream = [System.IO.File]::Open($path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write)
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
        $stream.Write($bytes, 0, $bytes.Length)
    } finally { $stream.Dispose() }
}

function _GxReadGitConfig {
    param([string]$ScopeFlag)
    $start = [System.Diagnostics.ProcessStartInfo]::new((Get-Command git -CommandType Application | Select-Object -First 1).Source)
    $start.WorkingDirectory = (Get-Location).ProviderPath
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    foreach ($part in 'config', $ScopeFlag, '--no-includes', '--null', '--list') { $start.ArgumentList.Add($part) }
    $process = [System.Diagnostics.Process]::Start($start)
    try {
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        $process.WaitForExit()
        $raw = $stdout.GetAwaiter().GetResult()
        [void]$stderr.GetAwaiter().GetResult()
        if ($process.ExitCode -ne 0) { throw "git config exited $($process.ExitCode) reading $ScopeFlag" }
    } finally { $process.Dispose() }
    foreach ($record in $raw.Split([char]0)) {
        if (-not $record) { continue }
        $pair = $record.Split("`n", 2)
        [pscustomobject]@{ Key = $pair[0]; Value = if ($pair.Count -gt 1) { $pair[1] } else { $null } }
    }
}

function _GxGitConfigMode {
    param([hashtable]$o)
    $action = (_GxFirst $o.Action 'list').ToLowerInvariant()
    $scope = (_GxFirst $o.Scope 'local').ToLowerInvariant()
    $key = _GxFirst $o.Key $o.PositionalKey
    _GxHeader 'gitconfig' $scope
    if ($scope -notin 'local', 'global') { _GxRow 'fail' 'scope' 'use -Scope Local or -Scope Global'; return }
    if ($action -notin 'list', 'get', 'set', 'add', 'unset', 'export') {
        _GxRow 'fail' 'gitconfig' 'use list, get, set, add, unset, or export'
        return
    }
    if ($action -in 'get', 'set', 'add', 'unset' -and $key -notmatch '^[A-Za-z][A-Za-z0-9-]*\.[^\r\n\x00]*[A-Za-z0-9-]$') {
        _GxRow 'fail' 'key' 'supply a Git config key such as user.name'
        return
    }
    if ($action -in 'set', 'add' -and -not $o.ValueBound) {
        _GxRow 'fail' 'value' 'supply -Value (use an empty string to store an empty value)'
        return
    }
    $scopeFlag = "--$scope"
    if ($action -in 'set', 'add', 'unset') {
        if ($script:GxDry) { _GxRow 'dry' $action $key; return }
        $operation = @{ set = '--replace-all'; add = '--add'; unset = '--unset-all' }[$action]
        $gitArgs = @('config', $scopeFlag, $operation, '--', $key)
        if ($action -ne 'unset') { $gitArgs += [string]$o.Value }
        $PSNativeCommandUseErrorActionPreference = $false
        & git @gitArgs 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) { _GxRow 'ok' $action $key }
        elseif ($action -eq 'unset' -and $LASTEXITCODE -eq 5) { _GxRow 'info' 'unset' "$key was already absent" }
        else { _GxRow 'fail' $action "git config exited $LASTEXITCODE for $key" }
        return
    }
    try {
        $entries = @(_GxReadGitConfig $scopeFlag)
        if ($action -eq 'get') {
            $parts = $key.Split('.')
            $parts[0] = $parts[0].ToLowerInvariant()
            $parts[-1] = $parts[-1].ToLowerInvariant()
            $entries = @($entries | Where-Object Key -ceq ($parts -join '.'))
            if (-not $entries.Count) { _GxRow 'fail' 'key' "$key is unset in $scope"; return }
        }
        $display = [System.Collections.Generic.List[object]]::new()
        $lines = [System.Collections.Generic.List[string]]::new()
        $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($entry in $entries) {
            $maskedKey = _GxMask $entry.Key
            $maskedValue = _GxMask $entry.Value
            $secret = $entry.Key -match '(?i)(^credential\..*helper$|(?:^|[.\-_])(?:extraheader|(?:access|oauth|private)?token|api[-_]?key|password|secret)$)' -or
                      $maskedKey -cne $entry.Key -or ($null -ne $entry.Value -and $maskedValue -cne $entry.Value)
            if ($action -eq 'export') {
                if ($secret -and -not $o.IncludeSensitive) { continue }
                $operation = if ($seen.Add($entry.Key)) { '--replace-all' } else { '--add' }
                $quotedKey = "'" + $entry.Key.Replace("'", "''") + "'"
                $quotedValue = "'" + ([string]($entry.Value ?? 'true')).Replace("'", "''") + "'"
                $lines.Add("git config $scopeFlag $operation -- $quotedKey $quotedValue")
                $lines.Add('if ($LASTEXITCODE -ne 0) { throw "git config failed (exit $LASTEXITCODE)" }')
            } else {
                $shown = if ($secret -and -not $o.IncludeSensitive) { '[redacted]' } else { $entry.Value }
                $shownKey = if ($o.IncludeSensitive) { $entry.Key } else { $maskedKey }
                $display.Add([pscustomobject]@{ Key = $shownKey; Value = $shown })
                _GxRow 'info' $shownKey $shown
            }
        }
        if ($action -ne 'export') {
            $script:GxData['gitconfig'] = @{ Scope = $scope; Entries = $display.ToArray() }
            return
        }
        $text = "# GX Git config ($scope)`n" + ($lines -join "`n") + "`n"
        $script:GxData['gitconfig'] = @{ Scope = $scope; Script = $text; File = $o.File }
        if ($o.File -and -not $script:GxDry) {
            _GxWriteOutputFile $o.File $text $o.Force
            _GxRow 'ok' 'export' $o.File
        } elseif ($o.File) { _GxRow 'dry' 'export' $o.File }
        elseif (-not ($script:GxPassThru -or $o.Json)) { $text }
    } catch { _GxRow 'fail' 'gitconfig' $_.Exception.Message }
}
#endregion

#region Hosted issues
function _GxIssueApi {
    param([string]$Uri, [hashtable]$Headers, [string]$Method = 'Get', [hashtable]$Payload)
    $request = @{
        Uri = $Uri; Method = $Method; Headers = $Headers
        ErrorAction = 'Stop'; TimeoutSec = 25; MaximumRedirection = 0
    }
    if ($Payload) {
        $request.ContentType = 'application/json; charset=utf-8'
        $request.Body = ConvertTo-Json -InputObject $Payload -Depth 6 -Compress
    }
    $spOpts = _GxSpinnerOpts
    try {
        return (New-ShellDock -Name "api $($Method.ToLowerInvariant())" -NoProgress:$spOpts.NoProgress -SpinnerFrames $spOpts.Frames -RefreshIntervalMilliseconds $spOpts.IntervalMs -Arguments $request -ScriptBlock {
            param($req)
            Invoke-RestMethod @req
        })
    } catch {
        $status = $_.Exception.Response.StatusCode
        if ($status) { throw "issue API returned HTTP $([int]$status) for $Method $Uri" }
        throw "issue API request failed for $Method $Uri"
    }
}

function _GxResolveEditor {
    $configured = _GxFirst $env:GX_EDITOR $script:GxConfig.Editor $env:VISUAL $env:EDITOR
    if (-not $configured -and (Get-Command 'zed' -ErrorAction SilentlyContinue)) { $configured = 'zed' }
    if (-not $configured) { $configured = (_GxGit @('config', '--get', 'core.editor')).Text.Trim() }
    if (-not $configured) {
        foreach ($candidate in 'code', 'nano', 'vi', 'notepad') {
            if (Get-Command $candidate -ErrorAction SilentlyContinue) { $configured = $candidate; break }
        }
    }
    return $configured
}

function _GxOpenInEditor {
    param([string]$Path)
    $configured = _GxResolveEditor
    if (-not $configured) { throw 'no editor configured; set "editor" in GX config, $env:GX_EDITOR, $env:EDITOR, or git core.editor' }
    $parts = @([System.Management.Automation.PSParser]::Tokenize($configured, [ref]$null) | ForEach-Object { $_.Content } | Where-Object { $_ })
    if (-not $parts.Count) { throw 'no editor configured; set "editor" in GX config, $env:GX_EDITOR, $env:EDITOR, or git core.editor' }
    $exe = $parts[0]
    $extra = if ($parts.Count -gt 1) { @($parts[1..($parts.Count - 1)]) } else { @() }
    & $exe @extra $Path
    if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) { throw "editor '$exe' exited $LASTEXITCODE" }
}

function _GxNormalizeIssue {
    param($Raw, [string]$Provider, $Repo)
    $result = [ordered]@{
        number     = if ($Provider -eq 'gitlab') { $Raw.iid } else { $Raw.number }
        title      = $Raw.title
        state      = $Raw.state
        provider   = $Provider
        repository = "$($Repo.Server)/$($Repo.Path)"
        url        = _GxFirst $Raw.web_url $Raw.html_url
        labels     = @($Raw.labels | ForEach-Object { if ($_ -is [string]) { $_ } else { $_.name } } | Where-Object { $_ })
        assigned   = @($Raw.assignees | ForEach-Object { _GxFirst $_.login $_.username } | Where-Object { $_ })
    }
    $priorityLabel = $result.labels | Where-Object { $_ -like 'priority:*' } | Select-Object -First 1
    if ($priorityLabel) { $result['priority'] = $priorityLabel.Substring('priority:'.Length) }
    return $result
}

function _GxParseIssueDraft {
    param([string]$FilePath)
    $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($FilePath)
    $raw = [System.IO.File]::ReadAllText($resolved)
    $meta = @{}
    $body = $raw
    if ($raw -match '(?s)\A---\r?\n(?<metadata>.*?)\r?\n---(?:\r?\n|\z)(?<body>.*)\z') {
        $body = $Matches['body']
        $meta = ConvertFrom-Json -InputObject $Matches['metadata'] -AsHashtable -ErrorAction Stop
        if ($meta -isnot [hashtable]) { throw 'issue front matter must contain a JSON object' }
    }
    return @{ Path = $resolved; Meta = $meta; Body = $body }
}

function _GxIssueMode {
    param([hashtable]$o)
    $action = (_GxFirst $o.Action 'list').ToLowerInvariant()
    $remote = _GxFirst $o.Remote 'origin'
    _GxHeader 'issue' $remote
    if ($action -notin 'create', 'pull', 'list', 'open', 'push') {
        _GxRow 'fail' 'issue' 'use issue list, issue pull <number>, issue open <number>, issue create, or issue push'
        return
    }
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }
    $repo = _GxParseUrl (_GxRemoteUrl $remote)
    if (-not $repo -or -not $repo.Namespace -or $repo.Server -notmatch '^[A-Za-z0-9.-]+(:\d+)?$') {
        _GxRow 'fail' 'remote' "no hosted repository found for $remote"
        return
    }
    $inferred = _GxInferType $repo.Server 'custom'
    $provider = if ($o.TypeBound) { $o.Type } else { $inferred }
    if ($provider -notin 'github', 'gitlab', 'gitea', 'forgejo') {
        _GxRow 'fail' 'provider' "map $($repo.Server) under hosts in GX config or pass -OriginType for this remote"
        return
    }
    $number = 0L
    $destination = $null
    try {
        if ($action -in 'pull', 'open') {
            if (-not [long]::TryParse($o.Number, [ref]$number) -or $number -le 0) { throw 'supply a positive issue number' }
            $destination = _GxFirst $o.File "gx-issue-$number.md"
            if ($action -eq 'pull' -and (Test-Path -LiteralPath $destination) -and -not $o.Force) {
                throw "file already exists: $destination (use -Force to replace it)"
            }
            if ($action -eq 'open' -and -not $script:GxDry -and -not (_GxCanPrompt)) {
                throw 'interactive terminal required to open an issue in an editor'
            }
        }

        $draft = @{}
        $draftBody = ''
        if ($action -eq 'push') {
            $pushFile = _GxFirst $o.File $(if ($o.Number) { "gx-issue-$($o.Number).md" })
            if (-not $pushFile) { throw 'supply -File <path> or an issue number to push' }
            $parsed = _GxParseIssueDraft $pushFile
            $draft = $parsed.Meta
            $draftBody = $parsed.Body
            $destination = $parsed.Path
            $rawNum = _GxFirst $o.Number $(if ($draft.number) { [string]$draft.number })
            if (-not [long]::TryParse($rawNum, [ref]$number) -or $number -le 0) {
                throw 'supply a positive issue number or include "number" in the front matter'
            }
        } elseif ($action -eq 'create' -and $o.File) {
            $parsed = _GxParseIssueDraft $o.File
            $draft = $parsed.Meta
            $draftBody = $parsed.Body
        }
        $title = _GxFirst $o.Title $draft.title
        $body = if ($o.BodyBound) { $o.Body } else { $draftBody }
        $labels = if ($o.LabelBound) { @($o.Label) } else { @($draft.labels) }
        $assigned = if ($o.AssignedBound) { @($o.Assigned) } else { @($draft.assigned) }
        $priority = _GxFirst $o.Priority $draft.priority
        if ($action -in 'create', 'push') {
            if ($action -eq 'create' -and -not $title) { throw 'supply -Title or a title in the Markdown front matter' }
            if ($priority -and $priority -notmatch '^[A-Za-z0-9][A-Za-z0-9-]*$') { throw 'priority must be a single name such as medium' }
            if ($priority) {
                $labels = @($labels | Where-Object { $_ -notlike 'priority:*' }) + "priority:$($priority.ToLowerInvariant())"
            }
            $labels = @($labels | Where-Object { $_ } | Select-Object -Unique)
            $assigned = @($assigned | Where-Object { $_ } | Select-Object -Unique)
            if ($provider -eq 'gitlab' -and @($labels | Where-Object { $_ -match ',' }).Count) {
                throw 'GitLab issue label names cannot contain a comma'
            }
        }
        if ($script:GxDry) {
            $script:GxData['issue'] = @{ Action = $action; Provider = $provider; Repository = $repo.Path; Number = $number; Title = $title; Labels = $labels; Assigned = $assigned; File = $destination }
            _GxRow 'dry' $action "$($repo.Server)/$($repo.Path)"
            return
        }

        if ($action -eq 'open' -and (Test-Path -LiteralPath $destination) -and -not $o.Force) {
            _GxOpenInEditor $destination
            $script:GxData['issue'] = @{ Action = 'open'; Number = $number; File = $destination }
            _GxRow 'ok' "issue #$number" "opened $destination"
            return
        }

        $sharedApi = $inferred -in 'gitea', 'forgejo' -and $provider -in 'gitea', 'forgejo'
        $tokenProvider = if ($sharedApi) { $inferred } else { $provider }
        $tokenVar = _GxFirst $o.TokenVar (_GxHelperVar $repo.Server) $script:GxConfig.Providers[$tokenProvider].TokenVar
        if ($inferred -ne $provider -and -not $sharedApi -and -not $o.TokenVar) {
            throw "map $($repo.Server) to $provider in GX config or choose -TokenVar for that host"
        }
        $token = [Environment]::GetEnvironmentVariable($tokenVar)
        if (-not $token) { throw ('set $' + $tokenVar + " to an issue API token for $($repo.Server)") }
        $script:GxSecrets += $token
        $server = "https://$($repo.Server)"
        $encodedRepo = ($repo.Path.Split('/') | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/'
        if ($provider -ne 'gitlab' -and $repo.Namespace.Contains('/')) { throw "$provider repositories require a single owner in the remote URL" }
        $headers = @{ Accept = 'application/json' }
        switch ($provider) {
            'gitlab' {
                # Devt's GitLab sync uses an encoded project path and resolves usernames to numeric IDs.
                $headers['PRIVATE-TOKEN'] = $token
                $api = "$server/api/v4"
                $issueUri = "$api/projects/$([uri]::EscapeDataString($repo.Path))/issues"
            }
            'github' {
                $headers.Accept = 'application/vnd.github+json'
                $headers.Authorization = "Bearer $token"
                $api = if ($repo.Server -eq 'github.com') { 'https://api.github.com' } else { "$server/api/v3" }
                $issueUri = "$api/repos/$encodedRepo/issues"
            }
            default {
                $headers.Authorization = "token $token"
                $api = "$server/api/v1"
                $issueUri = "$api/repos/$encodedRepo/issues"
            }
        }
        if ($action -eq 'list') {
            $limit = if ($o.Count -gt 0) { $o.Count } else { 25 }
            $query = switch ($provider) {
                'gitlab' { "state=opened&per_page=$limit" + $(if ($o.LabelBound -and $labels.Count) { '&labels=' + [uri]::EscapeDataString(($labels -join ',')) } else { '' }) }
                'github' { "state=open&per_page=$limit" + $(if ($o.LabelBound -and $labels.Count) { '&labels=' + [uri]::EscapeDataString(($labels -join ',')) } else { '' }) }
                default  { "state=open&limit=$limit" + $(if ($o.LabelBound -and $labels.Count) { '&labels=' + [uri]::EscapeDataString(($labels -join ',')) } else { '' }) }
            }
            $rawIssues = @(_GxIssueApi "${issueUri}?${query}" $headers | Where-Object { $_ -and -not $_.pull_request })
            $items = @($rawIssues | ForEach-Object { _GxNormalizeIssue $_ $provider $repo } | Where-Object { $_.number })
            $script:GxData['issue'] = @{ Action = 'list'; Provider = $provider; Repository = "$($repo.Server)/$($repo.Path)"; Issues = $items }
            if (-not $items.Count) { _GxRow 'info' 'issues' 'no open issues'; return }
            $p = $script:GxConfig.Palette
            $tw = _GxTerminalWidth
            foreach ($item in $items) {
                $tagText = if ($item.labels.Count) { ' [' + ($item.labels -join ', ') + ']' } else { '' }
                $idStr = '#' + $item.number
                $titleMax = [Math]::Max(16, $tw - 14 - $tagText.Length)
                $titleStr = _GxClipText $item.title $titleMax
                _GxEmit ('   ' + (_GxC $p.hash $idStr.PadRight(6)) + ' ' + $titleStr + (_GxC $p.dim $tagText))
            }
            _GxRow 'ok' 'issues' "$($items.Count) open issue(s)"
            return
        }
        if ($action -in 'create', 'push') {
            $payload = @{}
            if ($title) { $payload.title = $title }
            if ($provider -eq 'gitlab') {
                $payload.description = $body
                if ($labels.Count -or $action -eq 'push') { $payload.labels = $labels -join ',' }
                if ($assigned.Count) {
                    $payload.assignee_ids = @(foreach ($name in $assigned) {
                        $user = _GxIssueApi "$api/users?username=$([uri]::EscapeDataString($name))" $headers |
                            Where-Object username -ieq $name | Select-Object -First 1
                        if (-not $user.id) { throw "GitLab user '$name' was not found" }
                        [long]$user.id
                    })
                }
            } else {
                $payload.body = $body
                if ($assigned.Count) { $payload.assignees = $assigned }
                if ($labels.Count -and $provider -eq 'github') {
                    foreach ($labelName in $labels) {
                        [void](_GxIssueApi "$api/repos/$encodedRepo/labels/$([uri]::EscapeDataString($labelName))" $headers)
                    }
                    $payload.labels = $labels
                } elseif ($labels.Count) {
                    $found = @{}
                    for ($page = 1; $found.Count -lt $labels.Count; $page++) {
                        $batch = @(_GxIssueApi "$api/repos/$encodedRepo/labels?page=$page&limit=50" $headers)
                        if (-not $batch.Count) { break }
                        foreach ($item in $batch) {
                            if ($item.name -in $labels) { $found[$item.name] = [long]$item.id }
                        }
                    }
                    $missing = @($labels | Where-Object { -not $found.ContainsKey($_) })
                    if ($missing.Count) { throw "issue labels not found: $($missing -join ', ')" }
                    $payload.labels = @($labels | ForEach-Object { $found[$_] })
                } elseif ($action -eq 'push') {
                    $payload.labels = @()
                }
            }
            if ($action -eq 'create') {
                $issue = _GxIssueApi $issueUri $headers -Method Post -Payload $payload
            } else {
                $method = if ($provider -eq 'gitlab') { 'Put' } else { 'Patch' }
                $issue = _GxIssueApi "$issueUri/$number" $headers -Method $method -Payload $payload
            }
        } else {
            $issue = _GxIssueApi "$issueUri/$number" $headers
        }
        if ($issue.pull_request) { throw "number $number refers to a pull request" }
        $result = _GxNormalizeIssue $issue $provider $repo
        if (-not $result.number) { throw 'the provider returned no issue number' }
        $issueBody = if ($provider -eq 'gitlab') { $issue.description } else { $issue.body }
        $sentPayload = if ($action -in 'create', 'push') { $payload } else { $null }
        $script:GxData['issue'] = @{ Action = $action; Issue = $result; Body = $issueBody; File = $destination; Sent = $sentPayload }
        if ($action -in 'pull', 'open') {
            $markdown = "---`n" + (ConvertTo-Json -InputObject $result -Depth 5 -EscapeHandling EscapeHtml) + "`n---`n" + $issueBody
            _GxWriteOutputFile $destination $markdown ($o.Force -or $action -eq 'open')
            _GxRow 'ok' 'file' $destination
            if ($action -eq 'open') {
                _GxOpenInEditor $destination
            }
        } else {
            _GxRow 'info' 'sent' (ConvertTo-Json -InputObject $payload -Depth 5 -Compress)
            $ignored = @($labels | Where-Object { $_ -notin $result.labels })
            $unassigned = @($assigned | Where-Object { $_ -notin $result.assigned })
            if ($ignored.Count) { _GxRow 'warn' 'labels' "provider omitted: $($ignored -join ', ')" }
            if ($unassigned.Count) { _GxRow 'warn' 'assigned' "provider omitted: $($unassigned -join ', ')" }
        }
        _GxRow 'ok' "issue #$($result.number)" (_GxFirst $result.url $result.title)
    } catch { _GxRow 'fail' 'issue' $_.Exception.Message }
}

#endregion

#region Changelog and Merge Requests (Rivet ports)
function _GxChangelog {
    param([hashtable]$o)
    _GxHeader 'changelog' (_GxCurrentBranch)
    $root = _GxInRepo
    if (-not $root) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }

    $toRef = _GxFirst $o.To 'HEAD'
    $fromRef = $o.Base
    if (-not $fromRef) {
        $near = _GxGit @('describe', '--tags', '--abbrev=0', $toRef)
        if ($near.Ok -and $near.Lines.Count) { $fromRef = $near.Lines[0].Trim() }
    }
    $range = if ($fromRef) { "$fromRef..$toRef" } else { $toRef }
    $lg = _GxGit @('log', '--format=%h|%s', $range)
    if (-not $lg.Ok) { _GxRow 'fail' 'changelog' $lg.Text; return }

    $sections = [ordered]@{
        'Breaking Changes' = [System.Collections.Generic.List[string]]::new()
        'Features'         = [System.Collections.Generic.List[string]]::new()
        'Fixes'            = [System.Collections.Generic.List[string]]::new()
        'Performance'      = [System.Collections.Generic.List[string]]::new()
        'Refactors'        = [System.Collections.Generic.List[string]]::new()
        'Documentation'    = [System.Collections.Generic.List[string]]::new()
        'Other'            = [System.Collections.Generic.List[string]]::new()
    }
    $entries = @()
    foreach ($line in @($lg.Lines | Where-Object { $_.Trim() })) {
        $parts = $line -split '\|', 2
        if ($parts.Count -lt 2) { continue }
        $hash = $parts[0]; $subj = $parts[1]
        $entry = "- $subj ($hash)"
        if ($subj -match '^(?<type>[a-z]+)(?:\((?<scope>[^)]+)\))?(?<bang>!)?:\s*(?<desc>.+)$') {
            $t = $Matches['type']; $bang = $Matches['bang']
            if ($bang) { $sections['Breaking Changes'].Add($entry) }
            switch ($t) {
                'feat'     { $sections['Features'].Add($entry) }
                'fix'      { $sections['Fixes'].Add($entry) }
                'perf'     { $sections['Performance'].Add($entry) }
                'refactor' { $sections['Refactors'].Add($entry) }
                'docs'     { $sections['Documentation'].Add($entry) }
                default    { $sections['Other'].Add($entry) }
            }
        } else {
            $sections['Other'].Add($entry)
        }
        $entries += [pscustomobject]@{ Hash = $hash; Subject = $subj }
    }

    $heading = if ($o.Name) { $o.Name } elseif ($toRef -eq 'HEAD') { 'Unreleased' } else { $toRef }
    $dateStr = (Get-Date).ToString('yyyy-MM-dd')
    $md = [System.Collections.Generic.List[string]]::new()
    $md.Add("## $heading ($dateStr)")
    $md.Add('')
    foreach ($sec in $sections.Keys) {
        if (-not $sections[$sec].Count) { continue }
        $md.Add("### $sec")
        foreach ($item in $sections[$sec]) { $md.Add($item) }
        $md.Add('')
    }
    $markdown = ($md -join "`n").TrimEnd() + "`n"
    $script:GxData['changelog'] = @{ Range = $range; Heading = $heading; Count = $entries.Count; Markdown = $markdown; File = $o.File }

    if (-not $entries.Count) { _GxRow 'info' 'changelog' "no commits in $range"; return }
    _GxRow 'ok' 'changelog' "$($entries.Count) commit(s) in $range"
    foreach ($line in ($md | Where-Object { $_ })) { _GxLine $line }

    if ($o.File) {
        $dest = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($o.File)
        if ($script:GxDry) { _GxRow 'dry' 'write' $dest; return }
        if (Test-Path -LiteralPath $dest -PathType Leaf) {
            $existing = [System.IO.File]::ReadAllText($dest)
            if ($existing -match '(?m)^## ') {
                $idx = $existing.IndexOf("`n## ")
                if ($idx -ge 0) {
                    $updated = $existing.Substring(0, $idx + 1) + $markdown + "`n" + $existing.Substring($idx + 1)
                } else {
                    $updated = $markdown + "`n" + $existing
                }
            } else {
                $updated = $existing.TrimEnd() + "`n`n" + $markdown
            }
            _GxWriteText $dest $updated
        } else {
            _GxWriteText $dest ("# Changelog`n`n" + $markdown)
        }
        _GxRow 'ok' 'file' $dest
    }
}

function _GxMrMode {
    param([hashtable]$o)
    $action = (_GxFirst $o.Action 'list').ToLowerInvariant()
    $remote = _GxFirst $o.Remote 'origin'
    _GxHeader 'mr' $remote
    if ($action -notin 'list', 'create', 'update') {
        _GxRow 'fail' 'mr' 'use mr list, mr create, or mr update <number>'
        return
    }
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }
    $repo = _GxParseUrl (_GxRemoteUrl $remote)
    if (-not $repo -or -not $repo.Namespace -or $repo.Server -notmatch '^[A-Za-z0-9.-]+(:\d+)?$') {
        _GxRow 'fail' 'remote' "no hosted repository found for $remote"
        return
    }
    $inferred = _GxInferType $repo.Server 'custom'
    $provider = if ($o.TypeBound) { $o.Type } else { $inferred }
    if ($provider -notin 'github', 'gitlab', 'gitea', 'forgejo') {
        _GxRow 'fail' 'provider' "map $($repo.Server) under hosts in GX config or pass -OriginType for this remote"
        return
    }

    try {
        $sourceBranch = _GxCurrentBranch
        $targetBranch = _GxFirst $o.Base (_GxDefaultBranch) 'main'
        $number = 0L
        if ($action -eq 'update') {
            if (-not [long]::TryParse($o.Number, [ref]$number) -or $number -le 0) { throw 'supply a positive merge/pull request number' }
        }
        if ($action -eq 'create' -and -not $sourceBranch) { throw 'detached HEAD - switch to a branch before creating an MR/PR' }
        $title = _GxFirst $o.Title $(if ($action -eq 'create') { (_GxGit @('log', '-1', '--format=%s')).Text.Trim() })
        if ($action -eq 'create' -and -not $title) { throw 'supply -Title or make a commit first' }
        $body = if ($o.BodyBound) { $o.Body } else { '' }

        if ($script:GxDry) {
            $script:GxData['mr'] = @{ Action = $action; Provider = $provider; Repository = $repo.Path; Source = $sourceBranch; Target = $targetBranch; Number = $number; Title = $title }
            _GxRow 'dry' $action "$($repo.Server)/$($repo.Path)"
            return
        }

        $sharedApi = $inferred -in 'gitea', 'forgejo' -and $provider -in 'gitea', 'forgejo'
        $tokenProvider = if ($sharedApi) { $inferred } else { $provider }
        $tokenVar = _GxFirst $o.TokenVar (_GxHelperVar $repo.Server) $script:GxConfig.Providers[$tokenProvider].TokenVar
        if ($inferred -ne $provider -and -not $sharedApi -and -not $o.TokenVar) {
            throw "map $($repo.Server) to $provider in GX config or choose -TokenVar for that host"
        }
        $token = [Environment]::GetEnvironmentVariable($tokenVar)
        if (-not $token) { throw ('set $' + $tokenVar + " to an API token for $($repo.Server)") }
        $script:GxSecrets += $token
        $server = "https://$($repo.Server)"
        $encodedRepo = ($repo.Path.Split('/') | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/'
        $headers = @{ Accept = 'application/json' }
        switch ($provider) {
            'gitlab' {
                $headers['PRIVATE-TOKEN'] = $token
                $api = "$server/api/v4"
                $mrUri = "$api/projects/$([uri]::EscapeDataString($repo.Path))/merge_requests"
            }
            'github' {
                $headers.Accept = 'application/vnd.github+json'
                $headers.Authorization = "Bearer $token"
                $api = if ($repo.Server -eq 'github.com') { 'https://api.github.com' } else { "$server/api/v3" }
                $mrUri = "$api/repos/$encodedRepo/pulls"
            }
            default {
                $headers.Authorization = "token $token"
                $api = "$server/api/v1"
                $mrUri = "$api/repos/$encodedRepo/pulls"
            }
        }

        if ($action -eq 'list') {
            $limit = if ($o.Count -gt 0) { $o.Count } else { 25 }
            $query = if ($provider -eq 'gitlab') { "state=opened&per_page=$limit" } elseif ($provider -eq 'github') { "state=open&per_page=$limit" } else { "state=open&limit=$limit" }
            $raw = @(_GxIssueApi "${mrUri}?${query}" $headers | Where-Object { $_ })
            $items = @($raw | ForEach-Object {
                [ordered]@{
                    number = if ($provider -eq 'gitlab') { $_.iid } else { $_.number }
                    title  = $_.title
                    state  = $_.state
                    source = if ($provider -eq 'gitlab') { $_.source_branch } else { $_.head.ref }
                    target = if ($provider -eq 'gitlab') { $_.target_branch } else { $_.base.ref }
                    url    = _GxFirst $_.web_url $_.html_url
                }
            })
            $script:GxData['mr'] = @{ Action = 'list'; Provider = $provider; Repository = "$($repo.Server)/$($repo.Path)"; Items = $items }
            if (-not $items.Count) { _GxRow 'info' 'mr' 'no open merge/pull requests'; return }
            $p = $script:GxConfig.Palette
            foreach ($item in $items) {
                _GxEmit ('   ' + (_GxC $p.hash ('!' + $item.number).PadRight(6)) + ' ' + $item.title + ' ' + (_GxC $p.dim "($($item.source) -> $($item.target))"))
            }
            _GxRow 'ok' 'mr' "$($items.Count) open request(s)"
            return
        }

        $payload = @{}
        if ($title) { $payload.title = $title }
        if ($provider -eq 'gitlab') {
            if ($o.BodyBound) { $payload.description = $body }
            if ($action -eq 'create') { $payload.source_branch = $sourceBranch; $payload.target_branch = $targetBranch }
        } else {
            if ($o.BodyBound) { $payload.body = $body }
            if ($action -eq 'create') { $payload.head = $sourceBranch; $payload.base = $targetBranch }
        }
        $mr = if ($action -eq 'create') {
            _GxIssueApi $mrUri $headers -Method Post -Payload $payload
        } else {
            $method = if ($provider -eq 'gitlab') { 'Put' } else { 'Patch' }
            _GxIssueApi "$mrUri/$number" $headers -Method $method -Payload $payload
        }
        $num = if ($provider -eq 'gitlab') { $mr.iid } else { $mr.number }
        $url = _GxFirst $mr.web_url $mr.html_url
        $script:GxData['mr'] = @{ Action = $action; Number = $num; Title = $mr.title; Url = $url; Provider = $provider; Sent = $payload }
        _GxRow 'info' 'sent' (ConvertTo-Json -InputObject $payload -Depth 5 -Compress)
        _GxRow 'ok' "mr #$num" (_GxFirst $url $mr.title)
    } catch { _GxRow 'fail' 'mr' $_.Exception.Message }
}
#endregion

#region Banner and help reference data
$script:GxGlyph = @{
    g = @('.####', '#...#', '#...#', '#...#', '.####', '....#', '.###.')
    x = @('#...#', '.#.#.', '..#..', '.#.#.', '#...#', '.....', '.....')
}

function _GxBanner {
    # 4 rows of half-block pixels, 14 columns wide: g, x, and a terminal cursor block
    $p = $script:GxConfig.Palette
    $rows = @()
    for ($r = 0; $r -lt 7; $r++) {
        $cur = if ($r -eq 3 -or $r -eq 4) { '##' } else { '..' }
        $rows += ($script:GxGlyph.g[$r] + '.' + $script:GxGlyph.x[$r] + '.' + $cur)
    }
    $rows += ('.' * 14)
    $plain = [System.Collections.Generic.List[string]]::new()
    for ($i = 0; $i -lt 8; $i += 2) {
        $sb = [System.Text.StringBuilder]::new()
        for ($cx = 0; $cx -lt 14; $cx++) {
            $top = $rows[$i][$cx] -eq '#'; $bot = $rows[$i + 1][$cx] -eq '#'
            if (-not $top -and -not $bot) { [void]$sb.Append(' '); continue }
            $ch = if ($top -and $bot) { [char]0x2588 } elseif ($top) { [char]0x2580 } else { [char]0x2584 }
            [void]$sb.Append($ch)
        }
        $plain.Add($sb.ToString())
    }

    # Token boundaries identify the disconnected G, X, and cursor shapes. Assign
    # palette roles after geometry is complete so ANSI never affects width math.
    $tokenObject = ConvertTo-AsciiTokens -Lines $plain.ToArray() -Connectivity 8
    $tokenColors = @($p.label, $p.mode, $p.ok)
    $colorMap = [int[,]]::new($tokenObject.Height, $tokenObject.Width)
    $orderedTokens = @($tokenObject.Tokens | Sort-Object { $_.BoundingBox.X }, { $_.BoundingBox.Y })
    for ($tokenIndex = 0; $tokenIndex -lt $orderedTokens.Count; $tokenIndex++) {
        $color = $tokenColors[[Math]::Min($tokenIndex, $tokenColors.Count - 1)]
        foreach ($cell in $orderedTokens[$tokenIndex].Cells) { $colorMap[$cell[0], $cell[1]] = $color }
    }

    $out = [System.Collections.Generic.List[string]]::new()
    for ($y = 0; $y -lt $tokenObject.Height; $y++) {
        $sb = [System.Text.StringBuilder]::new()
        for ($x = 0; $x -lt $tokenObject.Width; $x++) {
            $char = [string]$tokenObject.Lines[$y][$x]
            if ($colorMap[$y, $x]) { [void]$sb.Append((_GxC $colorMap[$y, $x] $char)) }
            else { [void]$sb.Append($char) }
        }
        $out.Add($sb.ToString())
    }
    return $out.ToArray()
}

$script:GxCommon = @(
    @('-DryRun', 'print the git commands that would change something instead of running them'),
    @('-Force', 'override a safety stop (the specific meaning is listed per mode)'),
    @('-Quiet', 'no output (the exit code and -PassThru still work)'),
    @('-CommandTrace', 'show every git command the action runs, with exit code and timing (also in -PassThru Data.trace)'),
    @('-Debug', 'print masked commands before execution; retain them in Data.debug (PowerShell common parameter)'),
    @('-Live / -IT', 'selection menus for switch, branch, log, diff, ignore, open, and guided commit; interactive terminal only'),
    @('-PassThru', 'also return a result object: Mode, Ok, ExitCode, Rows, Data'),
    @('-Raw', 'emit raw structured mode data directly to the pipeline (implies -Quiet)'),
    @('-Json', 'print JSON, formatted through jq when available (implies -Quiet; not for log/diff)'),
    @('-Help', 'this screen, or gx <mode> -Help for one mode')
)

$script:GxDocs = @{
    status = @{ Group = 'everyday'; Order = 1
        Summary  = 'branch, ahead/behind, changes, stash, in-progress state, remotes and auth'
        Usage    = @('gx [status] [-Detail Full]')
        Options  = @(,@('-Detail Full', 'list every changed file (default shows the first 10)'))
        Examples = @('gx', 'gx status -Detail Full', 'gx status -Json | ConvertFrom-Json')
        Notes    = @('Flags a remote that still carries a plaintext token, and an env var that is not set in this shell.') }
    add = @{ Group = 'everyday'; Order = 2
        Summary  = 'stage files without making a commit'
        Usage    = @('gx add <paths>', 'gx add -Add path[,path...]', 'gx add -All | -AddAll | -Tracked')
        Options  = @(@('-Add paths', 'array of selected files, directories or Git pathspecs'),
                     @('-All / -AddAll', 'stage additions, modifications and deletions across the repository'),
                     @('-Tracked', 'stage tracked modifications and deletions, leaving new files alone'))
        Examples = @('gx add src/parser.ps1 tests/parser.Tests.ps1', 'gx add -Add @("one.txt", "two words.txt")', 'gx add -All', 'gx commit "feat: update parser"')
        Notes    = @('No message or commit type is required. Existing staged changes are preserved. The secrets guard still runs when committing.') }
    commit = @{ Group = 'everyday'; Order = 3
        Summary  = 'git commit -m with a conventional prefix, a staged summary and a secrets guard'
        Usage    = @('gx commit <message words> [options]', 'gx commit "message with # ; | & $" [options]')
        Options  = @(
            @('-Type feat -Scope cli', 'builds "feat(cli): message" (type must be in the known list; feat! marks a breaking change)'),
            @('-Body "text"', 'second paragraph of the message'),
            @('-Add path[,path...]', 'git add -- <paths> first (only the selected files or pathspecs)'),
            @('-AddAll', 'git add -A first (includes untracked files)'),
            @('-Tracked', 'commit tracked changes only, like git commit -a'),
            @('-Amend', 'amend HEAD (no message = keep it); refuses -Push if HEAD is already on the upstream'),
            @('-Push', 'push afterwards (-u origin <branch> when there is no upstream)'),
            @('-Force', 'with -Amend -Push: push with --force-with-lease'),
            @('-NoVerify / -Signoff', '--no-verify / -s'),
            @('-Live / -IT', 'interactively prompt for Conventional Commit type, scope, breaking flag, subject, and body'),
            @('-NoGuard', 'skip the secrets and size guard for this commit'))
        Examples = @('gx commit fix the parser bug -Add src/parser.ps1', 'gx commit add cache -Type feat -Scope api -Body "TTL is 5m" -Add src/cache.ps1,tests/cache.Tests.ps1 -Push', 'gx commit -Amend -Message "better wording"')
        Notes    = @('The guard blocks .env files, keys, credentials files, files over 5 MB and token patterns, plus the literal value of your own token variables. It never prints what it matched.',
                     'Quotes are mostly not needed (e.g. gx commit fix the parser bug); only quote a message that contains # ; | & > < $ or a word starting with -.') }
    push = @{ Group = 'everyday'; Order = 4
        Summary  = 'push with a commit preview; sets the upstream on a new branch'
        Usage    = @('gx push [-Remote r] [-Tags] [-Mr] [-CiSkip] [-Open] [-Force]', 'gx push -TagsOnly [-Force] [-Remote r] [-DryRun]')
        Options  = @(
            @('-Mr', 'GitLab: ask for a merge request via push options (-o merge_request.create)'),
            @('-CiSkip', 'GitLab: -o ci.skip'),
            @('-Open', 'open the merge/pull-request link that the server prints after the push'),
            @('-Tags', 'also push tags'),
            @('-TagsOnly', 'push all local tags without pushing branches; preserves remote-only tags'),
            @('-Force', 'branch pushes use --force-with-lease; with -TagsOnly, overwrite remote tags using --force'),
            @('-Remote r', 'push somewhere other than origin'))
        Examples = @('gx push', 'gx push -Mr -Open', 'gx push -Force', 'gx push -TagsOnly -Force -DryRun', 'gx push -TagsOnly -Force')
        Notes    = @('Failures are translated: auth, not found (with the push-to-create story per provider), permission, rejected, network.') }
    pull = @{ Group = 'everyday'; Order = 5
        Summary  = 'fast-forward only by default; says what to do when the branches diverged'
        Usage    = @('gx pull [-Rebase | -Merge] [-Autostash]')
        Options  = @(@('-Rebase', 'git pull --rebase (linear history)'), @('-Merge', 'git pull --no-rebase (merge commit)'), @('-Autostash', 'stash local changes around the pull; warns if re-applying them conflicts'))
        Examples = @('gx pull', 'gx pull -Rebase -Autostash') ; Notes = @() }
    sync = @{ Group = 'everyday'; Order = 6
        Summary  = 'fetch --prune, fast-forward if that is safe, report where you stand'
        Usage    = @('gx sync [-All] [-Rebase | -Merge] [-Autostash] [-Push]')
        Options  = @(@('-All', 'fetch every remote'), @('-Push', 'push when you are ahead afterwards'), @('-Rebase / -Merge', 'how to integrate when both sides moved (otherwise sync stops and tells you)'))
        Examples = @('gx sync', 'gx sync -Rebase -Push')
        Notes    = @('Reports local branches whose upstream was deleted (gx branch -Clean removes them). Exit code is 1 when diverged.') }
    branch = @{ Group = 'everyday'; Order = 7
        Summary  = 'list branches with tracking state; clean up merged or gone ones'
        Usage    = @('gx branch [-All]', 'gx branch -Clean', 'gx branch -Delete <name> [-Force]')
        Options  = @(@('-All', 'include remote branches'), @('-Clean', 'delete local branches merged into the default branch, or whose upstream is gone'), @('-Delete name', 'git branch -d (safe); -Force = -D'), @('-Force', 'with -Clean: also delete gone-but-unmerged branches'))
        Examples = @('gx branch', 'gx branch -Clean -DryRun', 'gx branch -Delete wip/x -Force')
        Notes    = @('Never deletes the current or default branch.') }
    switch = @{ Group = 'everyday'; Order = 7
        Summary  = 'pick or switch branches, tracking a remote branch or creating a new one'
        Usage    = @('gx switch', 'gx switch <branch> [-Create [-Base <ref>]]')
        Options  = @(@('-Create', 'make the branch if it does not exist'), @('-Base ref', 'start point for -Create'))
        Examples = @('gx switch', 'gx switch main', 'gx switch feat/cache -Create', 'gx switch hotfix -Create -Base v1.2.0')
        Notes    = @('With no branch, an interactive terminal opens the built-in selector. Scripts, CI, redirected output, -Quiet, -PassThru and -Json must provide a branch.') }
    rebase = @{ Group = 'everyday'; Order = 8
        Summary  = 'replay the current branch safely onto a base, with guided conflict recovery'
        Usage    = @('gx rebase [base] [-Autostash] [-Interactive] [-UpdateRefs]', 'gx rebase -Continue | -Abort | -Skip')
        Options  = @(@('-Autostash', 'stash tracked changes around the rebase and restore them afterwards'), @('-Interactive', 'open Git''s native interactive rebase todo editor (terminal only)'), @('-UpdateRefs', 'move other local refs that point into the rewritten commits'), @('-Continue / -Skip / -Abort', 'continue after resolving, omit the current commit, or restore the original branch'))
        Examples = @('gx rebase', 'gx rebase origin/main -Autostash', 'gx rebase -Interactive main', 'gx rebase -Continue')
        Notes    = @('Without a base, gx uses the repository default branch. Conflicts list their files and the exact recovery commands.', 'For scripted -Continue, explicitly set GIT_EDITOR to a non-interactive editor command.') }
    stage = @{ Group = 'everyday'; Order = 9
        Summary  = 'stage selected changes, tracked changes, everything, or intent-to-add paths'
        Usage    = @('gx stage <paths...>', 'gx stage -All | -Tracked | -Patch', 'gx stage <paths...> -Intent')
        Options  = @(@('-All', 'stage all tracked and untracked changes'), @('-Tracked', 'stage modifications and deletions of tracked files'), @('-Patch', 'interactively select hunks in Git''s native terminal UI'), @('-Intent', 'mark untracked paths for review without staging their content'))
        Examples = @('gx stage src/app.ps1', 'gx stage -All', 'gx stage new-file.ps1 -Intent', 'gx stage src/app.ps1 -Patch')
        Notes    = @('Explicit paths are literal, including names with brackets or a leading dash.') }
    unstage = @{ Group = 'everyday'; Order = 10
        Summary  = 'remove paths or selected hunks from the index while preserving worktree content'
        Usage    = @('gx unstage [paths...] [-Patch]')
        Options  = @(,@('-Patch', 'interactively select staged hunks to remove from the index'))
        Examples = @('gx unstage', 'gx unstage src/app.ps1', 'gx unstage src/app.ps1 -Patch')
        Notes    = @('With no paths, unstages the entire index. Before the first commit, gx uses an index-only removal that keeps every worktree file.') }
    undo = @{ Group = 'everyday'; Order = 11
        Summary  = 'soft-undo the last commit(s): changes stay staged'
        Usage    = @('gx undo [-Count n] [-Force]')
        Options  = @(@('-Count n', 'how many commits'), @('-Force', 'allow it when the commit is already on the upstream (you will need a force push later)'))
        Examples = @('gx undo', 'gx undo -Count 2') ; Notes = @('Follows first-parent history and stops if a shallow boundary hides the required parent.') }
    tag = @{ Group = 'everyday'; Order = 10
        Summary  = 'list tags and unreleased commits, create annotated tags, bump semver'
        Usage    = @('gx tag', 'gx tag <name> [-Annotation text] [-Push]', 'gx tag -Bump patch|minor|major [-Push]', 'gx tag -Delete <name> [-Push -Force]')
        Options  = @(
            @('-Bump kind', 'next version from the highest v1.2.3-style tag (keeps a v prefix)'),
            @('-Annotation / -Message text', 'custom annotation (default snapshot, or release for a SemVer -release tag)'),
            @('-Lightweight', 'lightweight tag instead of annotated'),
            @('-Base ref', 'tag a commit other than HEAD'),
            @('-Push', 'push the tag'),
            @('-SyncManifest', 'sync package.json and *.psd1 ModuleVersion to the tagged semver'),
            @('-Force', 'move an existing tag; with -Delete -Push, delete it on the remote too'),
            @('-Count n', 'how many tags to list (0 = all)'))
        Examples = @('gx tag', 'gx tag -Bump minor -Push', 'gx tag v2.0.0-release', 'gx tag v2.0.0 -Annotation "The big one"')
        Notes    = @('The list ends with how many commits are unreleased since the last tag, which is your changelog starting point.') }
    log = @{ Group = 'everyday'; Order = 11
        Summary  = 'graph log in the same palette; Compact or Full metadata'
        Usage    = @('gx log [paths] [options]')
        Options  = @(
            @('-Detail Full', 'adds author + email + dates, committer, signature status and indented message body'),
            @('-All', 'every branch and tag'), @('-Branch ref', 'log another ref'), @('-Count n', 'default 25; 0 = unlimited'),
            @('-Author x / -Me', 'filter by author / by your git email'), @('-Grep text', 'message contains text (case-insensitive)'),
            @('-Since / -Until', 'date filters (2.weeks, 2026-01-01)'), @('-Merges / -NoMerges', 'only / without merge commits'),
            @('-Stat', 'per-commit file stats'), @('-NoPager', 'print straight to the terminal'))
        Examples = @('gx log', 'gx log -Detail Full -All -Count 10', 'gx log src/app.ps1', 'gx log -Me -Since 1.week -Grep fix')
        Notes    = @('One path uses --follow (renames) and drops the graph.') }
    diff = @{ Group = 'everyday'; Order = 12
        Summary  = 'working tree, staged, branch-vs-main or ref-vs-ref, with moved-line colouring'
        Usage    = @('gx diff [paths] [options]')
        Options  = @(
            @('-Staged', 'index vs HEAD'), @('-Main', 'this branch vs the default branch (merge-base, committed changes only)'),
            @('-Base ref', 'like -Main but against any ref'), @('-Base a -To b', 'a..b between two refs (tags, branches, commits)'),
            @('-Stat / -NameOnly', 'summaries'), @('-Word', 'word-level diff'), @('-NoPager', 'print straight to the terminal'))
        Examples = @('gx diff', 'gx diff src/app.ps1 -Staged', 'gx diff -Main -Stat', 'gx diff -Base v1.0.0 -To v1.1.0 -NameOnly')
        Notes    = @('The working-tree diff also lists new untracked files, which git diff never shows.') }
    open = @{ Group = 'everyday'; Order = 13
        Summary  = 'open the repo, merge requests, issues, pipelines, a branch, a file... in the browser'
        Usage    = @('gx open [repo|mr|new|issues|ci|branch|commit|tags|releases|<file>] [-Print]')
        Options  = @(@('-Print', 'print the url only'), @('-Remote r', 'use another remote'), @('-OriginType t', 'override the detected host type'))
        Examples = @('gx open', 'gx open new', 'gx open ci -Print', 'gx open src/app.ps1')
        Notes    = @('URLs are built directly from the remote URL for GitLab, GitHub and Gitea/Forgejo (while gx issue and gx mr use provider APIs). Map self-hosted hosts under "hosts" in the config.') }
    setup = @{ Group = 'repo'; Order = 1
        Summary  = 'origin (or another remote), push url and the env-reading credential helper'
        Usage    = @('gx setup [-Name repo] [-Namespace ns] [-Push] [options]')
        Options  = @(
            @('-OriginType t', 'gitlab | github | gitea | forgejo | custom (default from config originType; inferred from an existing remote)'),
            @('-Server host[:port]', 'self-hosted server'), @('-Name / -Namespace / -User', 'override what is resolved from the remote or folder'),
            @('-Remote name', 'configure a remote other than origin (e.g. upstream)'), @('-TokenVar VAR', 'override the token environment variable for this setup'),
            @('-TokenStorage', 'Env (default: clean url + helper) | Url (plaintext, opt-in) | Manager (your credential manager)'),
            @('-PushUrl url', 'separate push url'), @('-Push', 'push -u afterwards'), @('-Force', 'allow repointing a remote to a different host or repo'))
        Examples = @('gx setup', 'gx setup -Push', 'gx setup -Remote upstream -Namespace other -Name tool', 'gx setup -TokenStorage Url')
        Notes    = @('Repointing replaces the selected remote''s old fetch and push overrides. Pass -PushUrl to keep a separate push destination.',
                     '-Push publishes the selected branch and sets upstream tracking. Setup -Force does not force the Git push.',
                     'Migrates embedded tokens. Fills user.name/email from the config identity when the repo has none.') }
    init = @{ Group = 'repo'; Order = 2
        Summary  = 'git init, scaffolds, optional first commit, then setup'
        Usage    = @('gx init [-Message "first commit"] [-Push] [-Gitignore node,os] [-Readme] [-License MIT]')
        Options  = @(
            @('-Message text', 'stage everything and commit (the secrets guard applies)'), @('-Push', 'push -u; on GitLab the push creates the project'),
            @('-Gitignore names', 'templates to include (default: secrets, os, editor)'), @('-NoIgnore', 'do not create a .gitignore'),
            @('-Readme / -License MIT', 'create README.md / LICENSE if missing'), @('-Branch b', 'initial branch (default main)'))
        Examples = @('gx init -Message "chore: init" -Push', 'gx init -Gitignore powershell -Readme -License MIT -Message "chore: init"')
        Notes    = @('-DryRun creates nothing.') }
    clone = @{ Group = 'repo'; Order = 3
        Summary  = 'clone with the env token, then run setup and cd into it'
        Usage    = @('gx clone <repo | ns/repo | url> [-Dir path] [-NoCd]')
        Options  = @(@('-Dir path', 'target folder'), @('-NoCd', 'stay in the current folder'), @('-Server / -OriginType / -TokenVar', 'as for setup'))
        Examples = @('gx clone helm-core', 'gx clone group/sub/tool -Dir tool', 'gx clone https://gitlab.com/ns/repo.git')
        Notes    = @('A bare name uses your namespace. A token embedded in a URL you paste is not stored.') }
    mirror = @{ Group = 'repo'; Order = 4
        Summary  = 'add or refresh a separate "mirror" remote and optionally push to it'
        Usage    = @('gx mirror <https-url> [-Push [-All]] [-MirrorRefs]')
        Options  = @(@('-Push', 'push the current branch to the mirror'), @('-Push -All', 'all branches and all tags, never deletes anything'), @('-MirrorRefs', 'set remote.mirror.mirror (deletes remote-only refs and pushes tracking refs; needs -Force to push)'))
        Examples = @('gx mirror https://github.com/me/repo.git', 'gx mirror -Push -All')
        Notes    = @('The provider is inferred from the host. Same host as origin shares origin''s credential helper.') }
    ignore = @{ Group = 'repo'; Order = 5
        Summary  = '.gitignore templates, added idempotently'
        Usage    = @('gx ignore <templates...>', 'gx ignore -List')
        Options  = @(,@('-List', 'show templates (built in + from the config)'))
        Examples = @('gx ignore node os', 'gx ignore -List')
        Notes    = @('Each block is marked "# gx:<name>" so re-running adds nothing twice. Warns about tracked files that now match.') }
    config = @{ Group = 'repo'; Order = 6
        Summary  = 'show the effective configuration, open it, or write an example config file'
        Usage    = @('gx config [-Reload]', 'gx config [reload|open|create]', 'gx config -Open', 'gx config -Create [-Force]')
        Options  = @(@('-Create / create', 'write ~/.gx.json (or $env:GX_CONFIG) with an example and open it in the editor'),
                     @('-Open / open', 'open the config file in the configured default editor'),
                     @('-Reload / reload', 'reload the file and show the effective settings'))
        Examples = @('gx config', 'gx config -Create', 'gx config open', 'gx config -Reload', 'gx config reload')
        Notes    = @('The file overlays the defaults at the top of gx.ps1. Unknown keys and bad patterns are reported here.',
                     'The tui object configures every interactive GX panel; gradients affect border chrome, not command content.') }
    gitconfig = @{ Group = 'repo'; Order = 7
        Summary = 'read, change, or export scoped Git settings'
        Usage = @('gx gitconfig [list|get|set|add|unset|export] [key] [-Scope Local|Global]')
        Options = @(@('-Scope scope', 'Local by default, or Global'),
                    @('-Key key / -Value value', 'select a key and supply a value for set or add'),
                    @('-File path', 'save export as a PowerShell script'),
                    @('-IncludeSensitive', 'show or export sensitive settings explicitly'),
                    @('-Force / -DryRun', 'replace an existing export or preview a change'))
        Examples = @('gx gitconfig list -Scope Global', 'gx gitconfig set pull.ff -Value only', 'gx gitconfig export -Scope Global -File git-settings.ps1')
        Notes = @('Set replaces existing values, add appends, and unset removes all values for the key.') }
    issue = @{ Group = 'everyday'; Order = 15
        Summary = 'list, open, create, pull, or push hosted issues'
        Usage = @('gx issue list [-Label names] [-Count n]',
                  'gx issue open <number> [-File path] [-Force]',
                  'gx issue create -Title title [-Body markdown] [-Label names] [-Assigned users] [-Priority name]',
                  'gx issue create -File draft.md', 'gx issue pull <number> [-File gx-issue-<number>.md]',
                  'gx issue push [<number>] [-File path]')
        Options = @(@('-Remote name / -OriginType provider', 'choose the repository and issue provider'),
                    @('-TokenVar VAR', 'override the provider API token environment variable'),
                    @('-Title / -Body / -Label / -Assigned', 'issue fields, filters, or overrides for a Markdown draft'),
                    @('-Priority name', 'attach a label such as priority:medium'),
                    @('-Count n', 'maximum issues to list (default 25)'),
                    @('-File path / -Force / -DryRun', 'read, write, or open a local Markdown issue file'))
        Examples = @('gx issue list', 'gx issue open 42', "gx issue create -Title 'Feature request' -Label feature -Assigned sgkens -Priority medium", 'gx issue pull 42', 'gx issue push -File gx-issue-42.md')
        Notes = @('Supports GitHub, GitLab, Gitea, and Forgejo. Downloaded Markdown contains reusable JSON front matter.') }
    changelog = @{ Group = 'repo'; Order = 8
        Summary  = 'generate or prepend Conventional Commit release notes'
        Usage    = @('gx changelog [-Base ref] [-To ref] [-File CHANGELOG.md] [-DryRun]')
        Options  = @(@('-Base / -To', 'commit or tag range (default: latest tag..HEAD)'),
                     @('-Name heading', 'section heading (default: Unreleased or -To)'),
                     @('-File path', 'write or prepend the section to a changelog file'))
        Examples = @('gx changelog', 'gx changelog -File CHANGELOG.md', 'gx changelog -Base v0.1.0 -To v0.2.0')
        Notes    = @('Groups breaking changes, feat, fix, perf, refactor, docs, and other commits.') }
    mr = @{ Group = 'everyday'; Order = 16
        Summary  = 'list, create, or update hosted merge/pull requests'
        Usage    = @('gx mr list [-Count n]', 'gx mr create [-Title text] [-Body text] [-Base branch]', 'gx mr update <number> [-Title text] [-Body text]')
        Options  = @(@('-Remote name / -OriginType provider', 'choose the repository and provider'),
                     @('-Base branch', 'target branch (default: repository default branch)'),
                     @('-Title / -Body / -TokenVar / -DryRun', 'request fields, token override, or preview'))
        Examples = @('gx mr list', 'gx mr create -Title "feat: add list" -Base main', 'gx mr update 7 -Title "fix: CI"')
        Notes    = @('Supports GitLab, GitHub, Gitea, and Forgejo using the same provider tokens as gx issue.') }
    check = @{ Group = 'diagnose'; Order = 1
        Summary  = 'does the token work, and does the repo exist? (via git ls-remote)'
        Usage    = @('gx check [-Remote r]')
        Options  = @(,@('-Remote r', 'check one remote (default: all)'))
        Examples = @('gx check', 'gx check -Remote mirror')
        Notes    = @('Never prompts. On GitLab, "not found" may just mean the first push has not created the project yet.') }
    doctor = @{ Group = 'diagnose'; Order = 2
        Summary  = 'versions, identity, credential helpers, token variables and a real credential test'
        Usage    = @('gx doctor [-Fix [-Force]]')
        Options  = @(@('-Fix', 'apply recommended global git defaults (only where unset)'), @('-Force', 'with -Fix: also overwrite existing values'))
        Examples = @('gx doctor', 'gx doctor -Fix')
        Notes    = @('Prints token lengths, never values.') }
    sweep = @{ Group = 'diagnose'; Order = 3
        Summary  = 'one table for many repos; finds and migrates plaintext tokens'
        Usage    = @('gx sweep [folders...] [-Depth n] [-Fix]')
        Options  = @(@('-Depth n', 'how deep to look (default 2)'), @('-Detail Full', 'list every remote per repo'), @('-Fix', 'migrate remotes that hold a token to the env helper'), @('-TokenVar VAR', 'for hosts gx cannot infer'), @('-Force', 'migrate even when the embedded token differs from the env var'))
        Examples = @('gx sweep ~/src', 'gx sweep ~/src -Fix -DryRun', 'gx sweep -Depth 3')
        Notes    = @('-Fix never touches a repo whose env var is unset (it would stop working). Roots default to "roots" in the config.') }
    semver = @{ Group = 'diagnose'; Order = 4
        Summary  = 'next SemVer calculated from Conventional Commits in Git history'
        Usage    = @('gx semver [-TagSuffix suffix] [-Base tag]', 'gx semver [-MinorTypes feat] [-PatchTypes fix,perf]')
        Options  = @(
            @('-TagSuffix suffix', 'literal tag suffix; overrides config semver.tagSuffix (alias: -Prefex)'),
            @('-Base tag', 'explicit matching release tag, including outside the current branch history'),
            @('-MinorTypes types', 'commit types that bump MINOR (default: feat)'),
            @('-PatchTypes types',  'commit types that bump PATCH (default: fix, perf)'))
        Examples = @('gx semver', 'gx semver -TagSuffix "-release"', 'gx semver -TagSuffix "-release" -Base v0.43.7-release', 'gx semver -MinorTypes feat,docs -PatchTypes fix', 'gx semver -Json | ConvertFrom-Json')
        Notes    = @('Scans from the nearest reachable stable SemVer tag (vX.Y.Z or X.Y.Z) to HEAD.',
                     'When no stable tags exist, X.Y.Z-release and vX.Y.Z-release tags are detected automatically.',
                     'Set semver.tagSuffix in config to select a tag family by default; null keeps automatic detection, empty string selects stable tags only.',
                     'A suffix selects that release-tag family; without -Base, the tag must be reachable from HEAD.',
                     'One bump is applied per release regardless of how many commits of that type exist.',
                     'Result is stored in -PassThru Data.semver for scripting.') }
}

$script:GxLiveModes = @{
    switch = 'select a local or remote branch; positional text starts the filter'
    branch = 'list branches, then select one to switch; -All includes remote branches'
    log = 'select a branch or tag to inspect with the existing log options'
    diff = 'select a branch or tag as the comparison base'
    ignore = 'select one gitignore template to add'
    open = 'select the repository page to open; supports -Print'
}
foreach ($liveMode in $script:GxLiveModes.Keys) {
    $script:GxDocs[$liveMode].Options += ,@('-Live / -IT', $script:GxLiveModes[$liveMode])
    $script:GxDocs[$liveMode].Examples += "gx $liveMode -Live"
    $script:GxDocs[$liveMode].Notes += 'Menus require a terminal and reject CI, -Quiet, -Json and -PassThru; Escape cancels. Tab cycles the display mode; type to filter.'
}

$script:GxGroups = @(
    @('everyday', 'everyday'),
    @('repo', 'repo setup'),
    @('diagnose', 'diagnose')
)
#endregion

#region Semantic version command
function _GxSemver {
    param([hashtable]$o)
    _GxHeader 'semver' (_GxCurrentBranch)
    if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; return }

    try {
        $splat = @{}
        if ($o.TagSuffixSpecified) { $splat['TagSuffix'] = $o.TagSuffix }
        elseif ($null -ne $script:GxConfig.Semver.TagSuffix) { $splat['TagSuffix'] = $script:GxConfig.Semver.TagSuffix }
        if ($o.Base) { $splat['Base'] = $o.Base }
        if ($o.MinorTypes -and $o.MinorTypes.Count) { $splat['MinorTypes'] = $o.MinorTypes }
        if ($o.PatchTypes  -and $o.PatchTypes.Count) { $splat['PatchTypes']  = $o.PatchTypes  }

        $result = Get-SemVer @splat

        $lastTag = if ($result.LastTag) { $result.LastTag } else { '(none)' }
        _GxRow 'ok'   'version'  $result.Version
        _GxRow 'info' 'last tag' $lastTag
        _GxRow 'info' 'bump'     $result.BumpType
        _GxRow 'info' 'commits'  "$($result.CommitsScanned) scanned since $lastTag"

        $script:GxData['semver'] = @{
            Version        = $result.Version
            LastTag        = $result.LastTag
            BumpType       = $result.BumpType
            CommitsScanned = $result.CommitsScanned
        }
    } catch {
        _GxRow 'fail' 'semver' $_.Exception.Message
    }
}
#endregion

#region Help rendering
function _GxEmitHelpGroup {
    param([string]$Text)
    $title = (Get-Culture).TextInfo.ToTitleCase($Text)
    if ($null -ne $script:GxPanelBuffer -and $script:GxConfig.Tui.ShowBorder) {
        $script:GxPanelBuffer.Add(@{ Divider = $title })
    } else {
        $p = $script:GxConfig.Palette
        _GxEmit (' ' + (_GxC $p.dim '░░░▌ ') + (_GxC $p.label $title) + (_GxC $p.dim ' ░'))
    }
}

function _GxModeOptionHint {
    param($Document, [int]$Width)
    $names = [System.Collections.Generic.List[string]]::new()
    foreach ($option in @($Document.Options)) {
        foreach ($match in [regex]::Matches([string]$option[0], '-[A-Za-z][A-Za-z0-9]*')) {
            if (-not $names.Contains($match.Value)) { $names.Add($match.Value) }
        }
    }
    if (-not $names.Count) { return '' }
    return (_GxClipText ($names -join ' ') ([Math]::Max(1, $Width - 4)))
}

function _GxHelp {
    $p = $script:GxConfig.Palette
    if ($null -ne $script:GxPanelBuffer) { $script:GxPanelTitle = "$script:GxDisplayName $script:GxDisplayVersion" }
    $lab = { param($t) _GxC $p.label $t }
    $dim = { param($t) _GxC $p.dim $t }
    _GxEmit ''
    $b = @(_GxBanner)
    $side = @(
        ('  ' + (& $lab $script:GxDisplayName) + ' ' + (& $dim $script:GxDisplayVersion)),
        ('  ' + 'personal git QOL'),
        ('  ' + (& $dim 'Git workflows and issues | PowerShell 7.3+')),
        ('  ' + (& $dim ('config: ' + $script:GxConfigPath + $(if ($script:GxConfigState.Loaded) { '' } else { '  (none)' }))))
    )
    for ($i = 0; $i -lt 4; $i++) { _GxEmit ('  ' + $b[$i] + $side[$i]) }
    _GxEmit ''
    _GxEmit (' ' + (& $lab 'usage') + '   gx [mode] [words...] [options]     ' + (& $dim 'gx <mode> -Help  |  gx help <mode>'))
    _GxEmit ('         ' + (& $dim 'quote a message that contains  # ; | & > < $  or a word starting with -   (PowerShell would eat it)'))
    $terminalWidth = _GxTerminalWidth
    foreach ($g in $script:GxGroups) {
        _GxEmit ''
        _GxEmitHelpGroup $g[1]
        $modes = @($script:GxDocs.Keys | Where-Object { $script:GxDocs[$_].Group -eq $g[0] } | Sort-Object { $script:GxDocs[$_].Order })
        foreach ($m in $modes) {
            $summary = _GxClipText $script:GxDocs[$m].Summary ([Math]::Max(12, $terminalWidth - 13))
            _GxEmit (Clap -Strings '  ', (_GxC $p.mode $m), $summary -Width 0, 8, 0 -Separator ' ')
            $hint = _GxModeOptionHint $script:GxDocs[$m] ([Math]::Max(12, $terminalWidth - 13))
            if ($hint) {
                $hintDisplay = (_GxC $p.mode '☾') + ' ' + (_GxC $p.dim (_GxItalic $hint)) + ' ' + (_GxC $p.mode '☽')
                _GxEmit ('             ' + $hintDisplay)
            }
        }
    }
    _GxEmit ''
    _GxEmitHelpGroup 'everywhere'
    foreach ($o in $script:GxCommon) { _GxEmit (Clap -Strings '  ', (_GxC $p.mode $o[0]), $o[1] -Width 0, 10, 0 -Separator ' ') }
    _GxEmit ''
    _GxEmit (' ' + (& $lab 'env') + '   GITLAB_API_KEY  GITHUB_API_KEY  GITEA_API_KEY  FORGEJO_API_KEY')
    _GxEmit '       GX_USER  GX_NAMESPACE  GX_CONFIG  GX_TRACE_LOG  NO_COLOR'
    _GxEmit (' ' + (& $lab 'exit') + '  0 = ok, 1 = anything failed or was refused (also in $LASTEXITCODE)')
    if ($script:GxStandaloneHint) { _GxEmit (' ' + (& $dim ('tip: `. ' + $script:GxStandalonePath + '` defines the gx command for this session; add that line to $PROFILE to keep it.'))) }
    _GxEmit ''
}

function _GxModeHelp {
    param([string]$Name)
    $p = $script:GxConfig.Palette
    $key = "$Name".ToLower()
    $sectionGroup = switch ($key) {
        'everyday'   { @('everyday', 'everyday') }
        'repo'       { @('repo', 'repo setup') }
        'reposetup'  { @('repo', 'repo setup') }
        'diagnose'   { @('diagnose', 'diagnose') }
        'everywhere' { @('everywhere', 'everywhere') }
        default      { $null }
    }
    if ($sectionGroup) {
        if ($null -ne $script:GxPanelBuffer) { $script:GxPanelTitle = "gx help  ▸  $($sectionGroup[1])" }
        _GxEmit ''
        _GxEmitHelpGroup $sectionGroup[1]
        if ($sectionGroup[0] -eq 'everywhere') {
            foreach ($o in $script:GxCommon) { _GxEmit (Clap -Strings '  ', (_GxC $p.mode $o[0]), $o[1] -Width 0, 10, 0 -Separator ' ') }
        } else {
            $terminalWidth = _GxTerminalWidth
            $modes = @($script:GxDocs.Keys | Where-Object { $script:GxDocs[$_].Group -eq $sectionGroup[0] } | Sort-Object { $script:GxDocs[$_].Order })
            foreach ($m in $modes) {
                $summary = _GxClipText $script:GxDocs[$m].Summary ([Math]::Max(12, $terminalWidth - 13))
                _GxEmit (Clap -Strings '  ', (_GxC $p.mode $m), $summary -Width 0, 8, 0 -Separator ' ')
                $hint = _GxModeOptionHint $script:GxDocs[$m] ([Math]::Max(12, $terminalWidth - 13))
                if ($hint) {
                    $hintDisplay = (_GxC $p.mode '☾') + ' ' + (_GxC $p.dim (_GxItalic $hint)) + ' ' + (_GxC $p.mode '☽')
                    _GxEmit ('             ' + $hintDisplay)
                }
            }
        }
        _GxEmit ''
        return
    }
    if (-not $script:GxDocs.ContainsKey($key)) {
        _GxRow 'fail' 'help' "no such mode or section: $Name  (modes: $((@($script:GxDocs.Keys) | Sort-Object) -join ', '); sections: everyday, repo, diagnose, everywhere)"
        return
    }
    $d = $script:GxDocs[$key]
    if ($null -ne $script:GxPanelBuffer) { $script:GxPanelTitle = "gx help  ▸  $key" }
    _GxEmit ''
    _GxEmit (' ' + (_GxC $p.label 'gx') + ' ' + (_GxC $p.mode $key) + '  ' + (_GxC $p.dim ('- ' + $d.Summary)))
    _GxEmit ''
    _GxEmit (' ' + (_GxC $p.label 'usage'))
    foreach ($u in $d.Usage) { _GxEmit ('   ' + $u) }
    if ($d.Options.Count) {
        _GxEmit ''
        _GxEmit (' ' + (_GxC $p.label 'options'))
        $w = [Math]::Min(34, ($d.Options | ForEach-Object { $_[0].Length } | Measure-Object -Maximum).Maximum)
        foreach ($o in $d.Options) { _GxEmit ('   ' + (Pad-AnsiString (_GxC $p.mode $o[0]) $w) + '  ' + $o[1]) }
    }
    _GxEmit ''
    _GxEmit (' ' + (_GxC $p.label 'examples'))
    foreach ($e in $d.Examples) { _GxEmit ('   ' + (_GxC $p.dim '$') + ' ' + (_GxC $p.ok $e)) }
    if ($d.Notes.Count) {
        _GxEmit ''
        _GxEmit (' ' + (_GxC $p.label 'notes'))
        foreach ($n in $d.Notes) { _GxEmit ('   ' + (_GxC $p.dim $n)) }
    }
    _GxEmit ''
    _GxEmit ('   ' + (_GxC $p.dim 'everywhere: -DryRun -Quiet -PassThru -Json -CommandTrace -Debug -Force   (gx -Help lists them)'))
    _GxEmit ''
}
#endregion

#region JSON output
function _GxFindJq {
    $command = Get-Command jq -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }
    return $null
}

function _GxInvokeJq {
    param([string]$Path, [string]$Json)
    $process = $null
    try {
        $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
        $startInfo.FileName = $Path
        [void]$startInfo.ArgumentList.Add('--monochrome-output')
        [void]$startInfo.ArgumentList.Add('.')
        $startInfo.UseShellExecute = $false
        $startInfo.CreateNoWindow = $true
        $startInfo.RedirectStandardInput = $true
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.StandardInputEncoding = [System.Text.UTF8Encoding]::new($false)
        $startInfo.StandardOutputEncoding = [System.Text.UTF8Encoding]::new($false)

        $process = [System.Diagnostics.Process]::new()
        $process.StartInfo = $startInfo
        if (-not $process.Start()) { return [pscustomobject]@{ Ok = $false; Text = $null } }

        $outputTask = $process.StandardOutput.ReadToEndAsync()
        $errorTask = $process.StandardError.ReadToEndAsync()
        $process.StandardInput.Write($Json)
        $process.StandardInput.Close()
        $process.WaitForExit()
        $output = $outputTask.GetAwaiter().GetResult()
        [void]$errorTask.GetAwaiter().GetResult()
        if ($process.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($output)) {
            return [pscustomobject]@{ Ok = $true; Text = $output.TrimEnd("`r", "`n") }
        }
    } catch {
        # jq is optional. Launch and parse failures fall back to PowerShell JSON.
    } finally {
        if ($null -ne $process) { $process.Dispose() }
    }
    return [pscustomobject]@{ Ok = $false; Text = $null }
}

function _GxFormatJson {
    param([string]$Json, [string]$JqPath)
    if ([string]::IsNullOrWhiteSpace($JqPath)) { return $Json }
    $formatted = _GxInvokeJq -Path $JqPath -Json $Json
    if ($formatted.Ok) { return $formatted.Text }
    return $Json
}
#endregion

#region Public gx command
function gx {
    <#
    .SYNOPSIS
        gx - personal git QOL: https remotes with env-var tokens, commit/push/pull/sync, branches, tags, sweep, diagnose.

    .DESCRIPTION
        Git workflows use Git. Issue commands use the selected provider's API. Default Env storage keeps tokens out of .git/config: a host-scoped credential helper
        reads them from an environment variable at push/pull time. Every mode prints a colourised status list, sets $LASTEXITCODE, and
        can return a result object (-PassThru) or JSON (-Json).

        gx help            coloured overview (with the logo)
        gx <mode> -Help    one mode in detail
        gx help <mode>     same

    .PARAMETER Mode
        status setup init clone mirror commit push pull sync branch switch rebase stage unstage undo tag log diff open
        ignore config check doctor sweep semver help. Defaults to status. Case-insensitive; tab-completes.

    .PARAMETER Target
        The words after the mode: the commit message, paths for log/diff/stage/unstage, a repo for clone, a branch for switch,
        a rebase base, a tag name, folders for sweep, template names for ignore.

    .EXAMPLE
        gx
        Branch, ahead/behind, changes, stash and remotes for the current repository.

    .EXAMPLE
        gx commit fix the parser bug -AddAll -Push
        Stage everything, commit "fix the parser bug" (guarded against secrets), push.

    .EXAMPLE
        gx init -Message "chore: init" -Push
        New repository with a .gitignore, first commit, origin set up with the env-token helper, pushed
        (on GitLab the push creates the project).

    .EXAMPLE
        gx sweep ~/src -Fix
        One table for every repo under ~/src; migrate plaintext tokens in remote URLs to the env helper.

    .EXAMPLE
        gx tag -Bump minor -Push
        Next minor version tag, annotated, pushed.

    .LINK
        README.md
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [ValidateSet('Status', 'Setup', 'Init', 'Clone', 'Mirror', 'Add', 'Commit', 'Push', 'Pull', 'Sync',
                     'Branch', 'Switch', 'Rebase', 'Stage', 'Unstage', 'Undo', 'Tag', 'Log', 'Diff', 'Open', 'Ignore', 'Config',
                     'Check', 'Doctor', 'Sweep', 'Semver', 'Gitconfig', 'Issue', 'Changelog', 'Mr', 'Help')]
        [string]$Mode,

        # Remaining words: Add = paths | Commit = the message (no quotes needed) | Log/Diff = paths | Clone = repo | Mirror = url
        # | Switch = branch | Tag = name | Sweep = folders | Ignore = templates | Open = target | Help = a mode
        [Parameter(Position = 1, ValueFromRemainingArguments)]
        [string[]]$Target,

        [switch]$Help,

        # setup / init / clone
        [ValidateSet('gitlab', 'github', 'gitea', 'forgejo', 'custom')]
        [string]$OriginType = $script:GxConfig.OriginType,
        [string]$Server,
        [string]$Name,
        [string]$Namespace,
        [string]$User,
        [string]$TokenVar,
        [ValidateSet('Env', 'Url', 'Manager')]
        [string]$TokenStorage = 'Env',
        [string]$PushUrl,
        [string]$Branch,
        [switch]$Push,
        [switch]$DryRun,
        [switch]$Force,

        # output / scripting
        [switch]$PassThru,
        [switch]$Json,
        [switch]$Quiet,
        [switch]$CommandTrace,
        [Alias('IT')]
        [switch]$Live,

        # log / status / sweep
        [ValidateSet('Compact', 'Full')]
        [string]$Detail = 'Compact',
        [switch]$All,
        [int]$Count = -1,
        [string]$Author,
        [switch]$Me,
        [string]$Since,
        [string]$Until,
        [string]$Grep,
        [switch]$Merges,
        [switch]$NoMerges,
        [string]$File,
        [switch]$Stat,

        # diff
        [string]$Base,
        [string]$To,
        [switch]$Main,
        [switch]$Staged,
        [switch]$NameOnly,
        [switch]$Word,
        [switch]$NoPager,

        # commit (also: init -Message; add uses -Add/-AddAll/-Tracked)
        [string]$Message,
        [string]$Body,
        [string]$Type,
        [string]$Scope,
        [string[]]$Add,
        [switch]$AddAll,
        [switch]$Tracked,
        [switch]$Amend,
        [switch]$NoVerify,
        [switch]$Signoff,
        [switch]$NoGuard,

        # push / pull / sync / tag
        [string]$Remote,
        [switch]$Tags,
        [switch]$TagsOnly,
        [switch]$Mr,
        [switch]$CiSkip,
        [switch]$Open,
        [switch]$Rebase,
        [switch]$Merge,
        [switch]$Autostash,
        [switch]$Continue,
        [switch]$Abort,
        [switch]$Skip,
        [switch]$Interactive,
        [switch]$UpdateRefs,
        [switch]$Patch,
        [switch]$Intent,
        [ValidateSet('major', 'minor', 'patch')]
        [string]$Bump,
        [string]$Annotation,
        [switch]$Lightweight,
        [switch]$SyncManifest,

        # branch / switch / open / config / ignore
        [switch]$Create,
        [switch]$Reload,
        [switch]$Clean,
        [string]$Delete,
        [switch]$Print,
        [switch]$Raw,
        [switch]$List,
        [string]$Key,
        [AllowEmptyString()][string]$Value,
        [switch]$IncludeSensitive,
        [string]$Title,
        [Alias('Labels')][string[]]$Label,
        [Alias('Assignee')][string[]]$Assigned,
        [string]$Priority,

        # doctor / sweep
        [switch]$Fix,
        [int]$Depth = -1,

        # init scaffolds
        [string[]]$Gitignore,
        [switch]$NoIgnore,
        [switch]$Readme,
        [string]$License,

        # clone
        [string]$Dir,
        [switch]$NoCd,

        # mirror
        [string]$MirrorUrl,
        [switch]$MirrorRefs,

        # semver
        [Alias('Prefex')]
        [string]$TagSuffix,
        [string[]]$MinorTypes,
        [string[]]$PatchTypes
    )

    if ($Mode -notin 'Config', 'Log', 'Diff' -and $script:GxConfigStamp -ne (_GxConfigStamp)) { _GxLoadConfig }
    if (-not $PSBoundParameters.ContainsKey('OriginType')) { $OriginType = $script:GxConfig.OriginType }

    $script:GxDry      = [bool]$DryRun
    $script:GxQuiet    = [bool]($Quiet -or $Json -or $Raw)
    $script:GxPassThru = [bool]$PassThru
    $script:GxNonInteractive = [bool]($Quiet -or $Json -or $PassThru -or $Raw)
    $script:GxColorOn  = _GxUseColor
    $script:GxOk       = $true
    $script:GxRows     = [System.Collections.Generic.List[object]]::new()
    $script:GxData     = @{}
    $script:GxLastLink = $null
    $script:GxDir      = $null
    $script:GxSecrets  = @()
    $script:GxPanelBuffer = $null
    $script:GxPanelTitle = ''
    $script:GxLogInPanel = $false
    $script:GxTrace     = [bool]$CommandTrace
    $script:GxDebug = [bool]$PSBoundParameters['Debug']
    $script:GxDebugCommands = [System.Collections.Generic.List[object]]::new()
    $script:GxInvocationActive = $true
    $script:GxTraceLog  = $null
    $script:GxTraceLogWarned = $false
    if ($CommandTrace) { $script:GxTraceLog = [System.Collections.Generic.List[object]]::new() }   # not `= if (...) { List }`: the pipeline would unroll an empty list to $null
    $script:GxTraceMode = $(if ($Mode) { $Mode } else { 'Status' })
    $script:GxJqPath = $(if ($Json) { _GxFindJq } else { $null })
    $words = @($Target | Where-Object { $_ })
    $first = if ($words.Count) { $words[0] } else { $null }
    if ($Mode -eq 'Config' -and ($Reload -or $first -eq 'reload') -and -not $Help -and -not $Create -and $first -ne 'create') { _GxLoadConfig }
    $names = @($script:GxConfig.Providers.Values | ForEach-Object { $_.TokenVar }) + @($TokenVar)
    foreach ($n in $names) {
        if ($n) { $v = [Environment]::GetEnvironmentVariable($n); if ($v) { $script:GxSecrets += $v } }
    }

    $paths = @(); if ($File) { $paths += $File }; $paths += $words
    $panelMode = if ($Help -or $Mode -eq 'Help') { 'help' } elseif ($Mode) { $Mode.ToLower() } else { 'status' }
    if (_GxUseTuiPanel) { _GxBeginPanel "gx $panelMode" }

    $setupOpts = @{
        Type = $OriginType; TypeBound = $PSBoundParameters.ContainsKey('OriginType')
        Server = $Server; Name = $Name; Namespace = $Namespace; User = $User; TokenVar = $TokenVar
        TokenStorage = $TokenStorage; PushUrl = $PushUrl; Branch = $Branch; Remote = $Remote
        Push = [bool]$Push; Force = [bool]$Force
    }
    $syncOpts = @{
        Remote = $Remote; RemoteBound = $PSBoundParameters.ContainsKey('Remote')
        Force = [bool]$Force; Tags = [bool]$Tags; TagsOnly = [bool]$TagsOnly; Mr = [bool]$Mr; CiSkip = [bool]$CiSkip; Open = [bool]$Open
        Rebase = [bool]$Rebase; Merge = [bool]$Merge; Autostash = [bool]$Autostash; All = [bool]$All; Push = [bool]$Push
    }

    try {
        if ($Help -or $Mode -eq 'Help') {
            if ($Mode -eq 'Help') { if ($first) { _GxModeHelp $first } else { _GxHelp } }
            elseif ($Mode)        { _GxModeHelp $Mode }
            else                  { _GxHelp }
        }
        elseif (-not (Get-Command git -ErrorAction SilentlyContinue)) { _GxRow 'fail' 'git' 'git not found on PATH' }
        elseif ($TagsOnly -and $Mode -ne 'Push') { _GxRow 'fail' 'tags' '-TagsOnly is supported by gx push' }
        elseif ($TagsOnly -and $words.Count) { _GxRow 'fail' 'tags' '-TagsOnly pushes all local tags; unexpected arguments (gx push -Help)' }
        elseif ($Live -and $Mode -notin 'Switch', 'Branch', 'Log', 'Diff', 'Ignore', 'Open', 'Commit') { _GxRow 'fail' 'live' '-Live supports switch, branch, log, diff, ignore, open, and commit' }
        elseif ($Live -and -not (_GxCanPrompt)) { _GxRow 'fail' 'live' '-Live requires an interactive terminal without CI, -Quiet, -Json or -PassThru' }
        elseif ($Live -and (($Mode -eq 'Branch' -and ($Delete -or $Clean)) -or
            ($Mode -eq 'Switch' -and ($Create -or $Base)) -or ($Mode -eq 'Log' -and ($All -or $Branch)) -or
            ($Mode -eq 'Diff' -and ($Base -or $To -or $Main -or $Staged)) -or ($Mode -eq 'Ignore' -and $List))) {
            _GxRow 'fail' 'live' '-Live cannot be combined with explicit selection or branch deletion/creation options; use gx <mode> -Help'
        }
        elseif ($Json -and $Mode -in 'Log', 'Diff') { _GxRow 'fail' 'json' "-Json is not supported for $Mode (it streams git output directly)" }
        else {
            if (-not $Mode) { $Mode = 'Status' }
            $runAction = $true
            if ($Live -and $Mode -notin 'Branch', 'Switch', 'Commit') {
                if (-not (_GxInRepo)) { _GxRow 'fail' 'repo' 'not inside a git repository'; $runAction = $false }
                else {
                    $selection = _GxLiveSelection -Mode $Mode -Filter $(if ($Mode -in 'Ignore', 'Open') { $first } else { '' })
                    if (-not $selection) {
                        $script:GxData['selection'] = @{ Cancelled = $true }
                        _GxRow 'info' $Mode.ToLower() 'cancelled (or no choices available)'
                        $runAction = $false
                    } else {
                        switch ($Mode) {
                            'Log' { $Branch = $selection }
                            'Diff' { $Base = $selection }
                            'Ignore' { $words = @($selection) }
                            'Open' { $first = $selection }
                        }
                    }
                }
            }
            if ($runAction) {
            switch ($Mode) {
                'Status' { _GxStatus @{ Detail = $Detail } }
                'Setup'  { _GxSetup $setupOpts }
                'Init' {
                    $setupOpts.Message = $Message; $setupOpts.Body = $Body; $setupOpts.CommitType = $Type; $setupOpts.Scope = $Scope
                    $setupOpts.NoGuard = [bool]$NoGuard
                    $setupOpts.Gitignore = $Gitignore; $setupOpts.NoIgnore = [bool]$NoIgnore; $setupOpts.Readme = [bool]$Readme; $setupOpts.License = $License
                    _GxInit $setupOpts
                }
                'Clone' {
                    $setupOpts.What = $first; $setupOpts.Dir = $Dir; $setupOpts.NoCd = [bool]$NoCd
                    _GxClone $setupOpts
                }
                'Mirror' {
                    $setupOpts.MirrorUrl = _GxFirst $MirrorUrl $first
                    $setupOpts.All = [bool]$All
                    $setupOpts.MirrorRefs = [bool]$MirrorRefs
                    $setupOpts.MirrorRefsBound = $PSBoundParameters.ContainsKey('MirrorRefs')
                    _GxMirror $setupOpts
                }
                'Commit' {
                    _GxCommit @{ Message = (_GxFirst $Message ($words -join ' ')); Body = $Body; CommitType = $Type; Scope = $Scope
                                 Add = @($Add); AddAll = [bool]$AddAll; Tracked = [bool]$Tracked; Amend = [bool]$Amend; Push = [bool]$Push; Force = [bool]$Force
                                 NoVerify = [bool]$NoVerify; Signoff = [bool]$Signoff; NoGuard = [bool]$NoGuard; Live = [bool]$Live }
                }
                'Push'   { _GxPush $syncOpts }
                'Pull'   { _GxPull $syncOpts }
                'Sync'   { _GxSync $syncOpts }
                'Branch' { _GxBranch @{ Delete = $Delete; Clean = [bool]$Clean; Force = [bool]$Force; All = [bool]$All; Live = [bool]$Live; Remote = $Remote; Filter = $first } }
                'Switch' { _GxSwitch @{ Name = $first; Create = [bool]$Create; Base = $Base; Remote = $Remote; Live = [bool]$Live } }
                'Rebase' { _GxRebase @{ Base = (_GxFirst $Base $first); Continue = [bool]$Continue; Abort = [bool]$Abort; Skip = [bool]$Skip
                                         Autostash = [bool]$Autostash; Interactive = [bool]$Interactive; UpdateRefs = [bool]$UpdateRefs } }
                'Add' {
                    _GxStage @{ Action = 'add'; Paths = @($words) + @($Add | Where-Object { $_ })
                                All = [bool]($All -or $AddAll); Tracked = [bool]$Tracked; Patch = [bool]$Patch; Intent = [bool]$Intent }
                }
                'Stage'  { _GxStage @{ Paths = @($words); All = [bool]$All; Tracked = [bool]$Tracked; Patch = [bool]$Patch; Intent = [bool]$Intent } }
                'Unstage' { _GxUnstage @{ Paths = @($words); Patch = [bool]$Patch } }
                'Undo'   { _GxUndo @{ Count = $Count; Force = [bool]$Force } }
                'Tag' {
                    _GxTag @{ Name = $first; Bump = $Bump; Message = $Message; Annotation = $Annotation; Lightweight = [bool]$Lightweight; Base = $Base; Push = [bool]$Push
                              Force = [bool]$Force; Delete = $Delete; Remote = $Remote; Count = $Count; SyncManifest = [bool]$SyncManifest }
                }
                'Open' {
                    _GxOpen @{ What = $first; Print = [bool]$Print; Remote = $Remote; Type = $OriginType; TypeBound = $PSBoundParameters.ContainsKey('OriginType') }
                }
                'Ignore' { _GxIgnoreMode @{ Names = @($words); List = [bool]$List } }
                'Config' {
                    if ($PSBoundParameters.ContainsKey('TokenVar')) {
                        _GxRow 'fail' 'config' 'Edit providers.<provider>.tokenVar in the config file. -TokenVar applies to repository commands.'
                    } else {
                        _GxConfigMode @{ Create = [bool]($Create -or $first -eq 'create'); Open = [bool]($Open -or $first -eq 'open'); Force = [bool]$Force }
                    }
                }
                'Gitconfig' {
                    _GxGitConfigMode @{
                        Action = $first; PositionalKey = $words[1]; Scope = $Scope; Key = $Key; Value = $Value
                        ValueBound = $PSBoundParameters.ContainsKey('Value'); File = $File
                        IncludeSensitive = [bool]$IncludeSensitive; Force = [bool]$Force
                    }
                }
                'Issue' {
                    _GxIssueMode @{
                        Action = $first; Number = $words[1]; Remote = $Remote; Type = $OriginType
                        TypeBound = $PSBoundParameters.ContainsKey('OriginType'); TokenVar = $TokenVar
                        Title = $Title; Body = $Body; BodyBound = $PSBoundParameters.ContainsKey('Body')
                        Label = $Label; LabelBound = $PSBoundParameters.ContainsKey('Label')
                        Assigned = $Assigned; AssignedBound = $PSBoundParameters.ContainsKey('Assigned')
                        Priority = $Priority; File = $File; Force = [bool]$Force; Count = $Count
                    }
                }
                'Changelog' {
                    _GxChangelog @{ Base = $Base; To = $To; Name = $Name; File = $File }
                }
                'Mr' {
                    _GxMrMode @{
                        Action = $first; Number = $words[1]; Remote = $Remote; Type = $OriginType
                        TypeBound = $PSBoundParameters.ContainsKey('OriginType'); TokenVar = $TokenVar
                        Title = $Title; Body = $Body; BodyBound = $PSBoundParameters.ContainsKey('Body')
                        Base = $Base; Count = $Count
                    }
                }
                'Check'  { _GxCheck @{ Remote = $Remote } }
                'Doctor' { _GxDoctor @{ Fix = [bool]$Fix; Force = [bool]$Force } }
                'Sweep' {
                    _GxSweep @{ Roots = $words; Depth = $Depth; Fix = [bool]$Fix; Detail = $Detail; TokenVar = $TokenVar; Force = [bool]$Force }
                }
                'Log' {
                    _GxLog @{ Detail = $Detail; All = [bool]$All; Count = $Count; Author = $Author; Me = [bool]$Me; Since = $Since; Until = $Until
                              Grep = $Grep; Merges = [bool]$Merges; NoMerges = [bool]$NoMerges; Branch = $Branch
                              Stat = [bool]$Stat; Paths = $paths; NoPager = [bool]$NoPager }
                }
                'Diff' {
                    _GxDiff @{ Paths = $paths; Base = $Base; To = $To; Main = [bool]$Main; Staged = [bool]$Staged; Word = [bool]$Word
                               Stat = [bool]$Stat; NameOnly = [bool]$NameOnly; NoPager = [bool]$NoPager }
                }
                'Semver' {
                    if ($words.Count) { _GxRow 'fail' 'semver' 'unexpected arguments; use -TagSuffix, -Base, -MinorTypes or -PatchTypes (gx semver -Help)' }
                    else { _GxSemver @{ TagSuffix = $TagSuffix; TagSuffixSpecified = $PSBoundParameters.ContainsKey('TagSuffix'); Base = $Base; MinorTypes = $MinorTypes; PatchTypes = $PatchTypes } }
                }
            }
            }
        }
        _GxTraceSummary
        if ($script:GxDebug) { $script:GxData['debug'] = $script:GxDebugCommands.ToArray() }
    } finally {
        _GxFlushPanel -Wrap:($script:GxLogInPanel -or $Mode -eq 'Config') -PageLog:($script:GxLogInPanel -and -not $NoPager)
        $script:GxPanelBuffer = $null
        $script:GxQuiet = $false
        $script:GxDry = $false
        $script:GxPassThru = $false
        $script:GxNonInteractive = $false
        $script:GxTrace = $false           # never leave tracing on: tab completion runs git through the same wrapper
        $script:GxDebug = $false
        $script:GxInvocationActive = $false
    }

    $global:LASTEXITCODE = $(if ($script:GxOk) { 0 } else { 1 })
    if ($Json -or $PassThru) {
        $result = [pscustomobject]@{
            Mode = (Get-Culture).TextInfo.ToTitleCase("$Mode".ToLower()); Ok = $script:GxOk; ExitCode = $global:LASTEXITCODE
            Rows = $script:GxRows.ToArray(); Data = $script:GxData
        }
        if ($Json) {
            $jsonText = $result | ConvertTo-Json -Depth 6
            _GxFormatJson -Json $jsonText -JqPath $script:GxJqPath
        } else { $result }
    } elseif ($Raw) {
        $modeKey = "$Mode".ToLowerInvariant()
        if ($script:GxData.ContainsKey($modeKey)) { [pscustomobject]$script:GxData[$modeKey] }
        else { [pscustomobject]$script:GxData }
    }
}
#endregion

#region Script initialization and invocation
# load ~/.gx.json (or $env:GX_CONFIG) over the defaults
_GxLoadConfig

# ---------------------------------------------------------------------
#  Two ways to use this file
#    . ./gx.ps1 ; gx status     dot-source: defines the `gx` command in your session (put it in $PROFILE)
#    ./gx.ps1 status            run it: executes one gx command and exits (nothing is left defined)
#  InvocationName is '.' only when dot-sourced.
# ---------------------------------------------------------------------
if ($MyInvocation.InvocationName -ne '.') {
    if ($PSBoundParameters.Count -eq 0) {
        $script:GxStandaloneHint = $true
        $script:GxStandalonePath = $MyInvocation.MyCommand.Path
        gx help
        exit 0
    }
    gx @PSBoundParameters
    exit $(if ($null -ne $LASTEXITCODE) { $LASTEXITCODE } else { 0 })
}
#endregion
