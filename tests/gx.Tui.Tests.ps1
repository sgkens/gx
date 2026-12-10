#Requires -Version 7.3
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

Describe 'gx.Tui' {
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

    Describe 'help' {
        It 'shows the prerelease product title' {
            $all = (& { gx help } 6>&1 | Out-String)
            $all | Should -Match "Git Executor \(GX\) v$([regex]::Escape($script:GxVersion)) $([regex]::Escape($script:GxPrerelease))"
        }
        It 'has documentation for every mode the command accepts' {
            $modes = (Get-Command gx).Parameters['Mode'].Attributes.ValidValues | Where-Object { $_ -ne 'Help' }
            foreach ($m in $modes) { $script:GxDocs.ContainsKey($m.ToLower()) | Should -BeTrue -Because "mode '$m' needs an entry in the help table" }
            foreach ($k in $script:GxDocs.Keys) { $modes.ToLower() | Should -Contain $k }
        }
        It 'gx <Mode> -Help prints usage, options and examples' -ForEach @(
            @{ Mode = 'status' }, @{ Mode = 'setup' }, @{ Mode = 'init' }, @{ Mode = 'clone' }, @{ Mode = 'mirror' }, @{ Mode = 'commit' }
            @{ Mode = 'push' }, @{ Mode = 'pull' }, @{ Mode = 'sync' }, @{ Mode = 'branch' }, @{ Mode = 'switch' }, @{ Mode = 'rebase' }, @{ Mode = 'stage' }, @{ Mode = 'unstage' }, @{ Mode = 'undo' }
            @{ Mode = 'tag' }, @{ Mode = 'log' }, @{ Mode = 'diff' }, @{ Mode = 'open' }, @{ Mode = 'ignore' }, @{ Mode = 'config' }
            @{ Mode = 'check' }, @{ Mode = 'doctor' }, @{ Mode = 'sweep' }
        ) {
            $o = (& { gx $Mode -Help } 6>&1 | Out-String)
            $o | Should -Match "gx $Mode"
            $o | Should -Match 'usage'
            $o | Should -Match 'examples'
            $o | Should -Match "gx $Mode"
        }
        It 'gx help <mode> is the same as gx <mode> -Help, and gx help lists every mode' {
            $a = (& { gx help push } 6>&1 | Out-String)
            $b = (& { gx push -Help } 6>&1 | Out-String)
            $a | Should -Be $b
            $all = (& { gx help } 6>&1 | Out-String)
            foreach ($k in $script:GxDocs.Keys) { $all | Should -Match "(?m)^\s+$k\s" }
        }
        It 'reports an unknown help topic' {
            $r = gx help nonsense -PassThru -Quiet
            $r.Ok | Should -BeFalse
        }
        It 'is coloured with the palette when colour is on, and plain when off' {
        $txt = { param($sb) ((& $sb 6>&1) | ForEach-Object { $_.MessageData.ToString() }) -join "`n" }
            $script:GxColorOn = $true
            try {
                $o = & $txt { _GxHelp }
                $o | Should -Match "$([char]27)\[38;5;$($script:GxConfig.Palette.label)m"
                $o | Should -Match "$([char]27)\[38;5;$($script:GxConfig.Palette.mode)m"
                $o | Should -Match "$([char]27)\[38;5;$($script:GxConfig.Palette.mode)m☾$([char]27)\[0m"
                $o | Should -Match "$([char]27)\[3m-Rebase -Merge -Autostash$([char]27)\[23m"
                $m = & $txt { _GxModeHelp 'commit' }
                $m | Should -Match "$([char]27)\[38;5;$($script:GxConfig.Palette.ok)m"
            } finally { $script:GxColorOn = $false }
            $plain = & $txt { _GxHelp }
            $plain | Should -Not -Match "$([char]27)\["
        }
        It 'uses branded group headers and mode-specific parameter hints' {
            $script:GxColorOn = $false
            $plain = (& { _GxHelp } 6>&1 | Out-String)
            $plain | Should -Match '░░░▌ Everyday ░'
            $plain | Should -Match '░░░▌ Repo Setup ░'
            $plain | Should -Match '(?m)^\s+☾ -Rebase -Merge -Autostash ☽'
            $plain | Should -Match '(?m)^\s+☾ -Create -Base -Live -IT ☽'
            $plain | Should -Match '(?m)^\s+☾ -Patch ☽'
            $plain | Should -Not -Match '(?m)^\s+params\s+'
        }
        It 'joins help group headings to both edges with the <Style> border' -ForEach @(
            @{ Style = 'Rounded'; Left = '├'; Rule = '─'; Right = '┤' },
            @{ Style = 'Thin';    Left = '├'; Rule = '─'; Right = '┤' },
            @{ Style = 'Double';  Left = '╠'; Rule = '═'; Right = '╣' }
        ) {
            Mock _GxUseTuiPanel { $true }
            Write-GxConfig @{ tui = @{ width = 40; borderStyle = $Style } }
            try {
                $output = @(& { gx help } 6>&1 | ForEach-Object { $_.MessageData.ToString() })
                $dividers = @($output | Where-Object { $_.StartsWith($Left) })
                $dividers.Count | Should -Be ($script:GxGroups.Count + 1)
                $dividers[0] | Should -Match "^$Left$Rule{2}▌ Everyday ▌$Rule+$Right$"
                foreach ($line in $dividers) { $line.Length | Should -Be 40 }
            } finally { Reset-GxConfig }
        }
        It 'blends the help divider into the gradient and keeps the label palette' {
            Mock _GxUseTuiPanel { $true }
            Mock _GxUseColor { $true }
            Write-GxConfig @{ palette = @{ label = 75 }; tui = @{ width = 55; gradient = @{ colorMode = 'TrueColor' } } }
            try {
                $output = @(& { gx help } 6>&1 | ForEach-Object { $_.MessageData.ToString() })
                $divider = $output | Where-Object { $_ -match '▌ Everyday ▌' }
                $esc = [char]27
                $divider | Should -Match "^$esc\[38;2;0;150;255m├"
                $divider | Should -Match "$esc\[38;5;75m▌ Everyday ▌"
                $divider | Should -Match "$esc\[38;2;255;0;150m─*┤$esc\[0m$"
                (Get-ClapVisibleLength $divider) | Should -Be 55
            } finally { Reset-GxConfig }
        }
        It 'keeps the unframed help headings when borders are hidden' {
            Mock _GxUseTuiPanel { $true }
            Write-GxConfig @{ tui = @{ showBorder = $false } }
            try {
                $output = (& { gx help } 6>&1 | Out-String)
                $output | Should -Match '░░░▌ Everyday ░'
                $output | Should -Not -Match '[├┤╠╣]'
            } finally { Reset-GxConfig }
        }
        It 'uses stable plain output when redirected' {
            [Console]::IsOutputRedirected | Should -BeTrue
            (_GxTerminalWidth) | Should -Be 120
            $script:GxColorOn = _GxUseColor
            $plain = (& { _GxHelp } 6>&1 | Out-String)
            $plain | Should -Not -Match "$([char]27)\["
            $plain | Should -Match 'with moved-line colouring'
        }
        It 'renders a particular section when passed to gx help' {
            $sec = (& { gx help everyday } 6>&1 | Out-String)
            $sec | Should -Match 'Everyday'
            $sec | Should -Match '(?m)^\s+commit\s'
            $sec | Should -Not -Match 'Repo Setup'
            $all = (& { gx help everywhere } 6>&1 | Out-String)
            $all | Should -Match 'Everywhere'
            $all | Should -Match '-DryRun'
        }
        It 'draws the logo from the shared pixel grid (4 rows, half blocks)' {
            $script:GxColorOn = $false
            $b = @(_GxBanner)
            $b.Count | Should -Be 4
            ($b -join '') | Should -Match "[$([char]0x2588)$([char]0x2580)$([char]0x2584)]"
            $script:GxGlyph.g.Count | Should -Be 7
            $script:GxGlyph.x.Count | Should -Be 7
        }
        It 'tokenizes disconnected banner shapes for palette-based colouring' {
            $tokens = ConvertTo-AsciiTokens -Lines @('##  ##', '##  ##') -Connectivity 4
            $tokens.Width | Should -Be 6
            $tokens.Height | Should -Be 2
            $tokens.Tokens.Count | Should -Be 2
            @($tokens.Tokens | ForEach-Object CharCount) | Should -Be @(4, 4)
        }
        It 'works with Get-Help' {
            (Get-Help gx).Synopsis | Should -Match 'personal git QOL'
            (Get-Help gx -Examples).examples.example.Count | Should -BeGreaterThan 3
        }
    }
    Describe 'TUI panels' {
        AfterEach { Reset-GxConfig; $script:GxColorOn = $false }

        It 'wraps a wide character without splitting it and restores colour on continuation lines' {
            $esc = [char]27
            $rows = @(_GxWrapPanelLine -Text "${esc}[31mabc界de${esc}[0m" -Width 4)
            $rows | Should -Be @("${esc}[31mabc${esc}[0m ", "${esc}[31m界de${esc}[0m")
        }

        It 'renders a fixed-width rounded panel with an inset title and clipped content' {
            $script:GxConfig.Tui.Width = 40
            $script:GxConfig.Tui.MaxWidth = 40
            $lines = @(_GxPanelLines -Title 'gx log  ▸  main' -Content @('alpha', ('x' * 80)))
            $lines[0] | Should -Match '^╭─ gx log  ▸  main ─+╮$'
            $lines[-1] | Should -Match '^╰─+╯$'
            $lines.Count | Should -Be 4
            foreach ($line in $lines) { (Get-ClapVisibleLength $line) | Should -Be 40 }
            $lines[2] | Should -Match '…\s+│$'
        }
        It 'supports every border style and title alignment' {
            $script:GxConfig.Tui.Width = 30; $script:GxConfig.Tui.MaxWidth = 30
            $script:GxConfig.Tui.BorderStyle = 'Double'; $script:GxConfig.Tui.TitleAlign = 'Right'
            $double = @(_GxPanelLines -Title 'title' -Content @('body'))
            $double[0] | Should -Match '^╔═+ title ═╗$'
            $double[-1] | Should -Match '^╚═+╝$'
            $script:GxConfig.Tui.BorderStyle = 'Thin'; $script:GxConfig.Tui.TitleAlign = 'Center'
            (@(_GxPanelLines -Title 'title' -Content @('body')))[0] | Should -Match '^┌─+ title ─+┐$'
        }
        It 'uses tokenizer-driven truecolor and xterm gradient output without changing visible width' {
            $script:GxColorOn = $true
            $script:GxConfig.Tui.Gradient.ColorMode = 'TrueColor'
            $script:GxConfig.Tui.Gradient.Mode = 'PerToken'
            $trueColorLine = @(_GxGradientLines @('AA  BB'))[0]
            $trueColorLine | Should -Match "$([char]27)\[38;2;0;150;255m"
            $trueColorLine | Should -Match "$([char]27)\[38;2;255;0;150m"
            (Get-ClapVisibleLength $trueColorLine) | Should -Be 6
            $script:GxConfig.Tui.Gradient.ColorMode = 'Xterm256'
            (@(_GxGradientLines @('AA'))[0]) | Should -Match "$([char]27)\[38;5;"
        }
        It 'returns plain content when colour or gradients are disabled' {
            $script:GxColorOn = $false
            @(_GxGradientLines @('plain'))[0] | Should -Be 'plain'
            $script:GxColorOn = $true; $script:GxConfig.Tui.Gradient.Enabled = $false
            @(_GxGradientLines @('plain'))[0] | Should -Be 'plain'
        }
        It 'uses <Steps> horizontal colours and matches both side borders to the corners' -ForEach @(
            @{ Steps = 2 }, @{ Steps = 4 }, @{ Steps = 6 }
        ) {
            $script:GxColorOn = $true
            $script:GxConfig.Tui.Gradient.ColorMode = 'TrueColor'
            $script:GxConfig.Tui.Gradient.Steps = $Steps
            $script:GxConfig.Tui.Width = 40
            $esc = [char]27
            $lines = @(_GxPanelLines -Title 'gx' -Content @('alpha', 'beta') -Gradient)
            $colours = @([regex]::Matches($lines[-1], "$esc\[38;2;[\d;]+m").Value | Select-Object -Unique)
            $colours.Count | Should -Be $Steps
            foreach ($line in $lines) { (Get-ClapVisibleLength $line) | Should -Be 40 }
            foreach ($line in $lines[1..2]) {
                $line | Should -Match "^$esc\[38;2;0;150;255m│$esc\[0m.*$esc\[38;2;255;0;150m│$esc\[0m$"
            }
        }
        It 'shades both side borders vertically between the top and bottom colours' {
            $script:GxColorOn = $true
            $script:GxConfig.Tui.Gradient.ColorMode = 'TrueColor'
            $script:GxConfig.Tui.Gradient.Mode = 'Vertical'
            $esc = [char]27
            $lines = @(_GxPanelLines -Content @('alpha', 'beta') -Gradient)
            $lines[0] | Should -Match "^$esc\[38;2;0;150;255m╭"
            $lines[1] | Should -Match "^$esc\[38;2;85;100;220m│.*$esc\[38;2;85;100;220m│"
            $lines[2] | Should -Match "^$esc\[38;2;170;50;185m│.*$esc\[38;2;170;50;185m│"
            $lines[3] | Should -Match "^$esc\[38;2;255;0;150m╰"
        }
        It 'applies gradients to chrome without replacing content colours' {
            $script:GxColorOn = $true
            $script:GxConfig.Tui.Width = 40; $script:GxConfig.Tui.MaxWidth = 40
            $script:GxConfig.Tui.Gradient.ColorMode = 'TrueColor'
            $esc = [char]27
            $content = "${esc}[38;5;196msemantic${esc}[0m"
            $lines = @(_GxPanelLines -Title 'gx status' -Content @($content) -Gradient)
            $lines[0] | Should -Match "$esc\[38;2;"
            $lines[1] | Should -Match "$esc\[38;5;196msemantic"
            $lines[1] | Should -Match "│$esc\[0m $esc\[38;5;196msemantic$esc\[0m +$esc\[38;2;255;0;150m│"
        }
        It 'keeps the title and content colours when the frame is hidden' {
            $script:GxColorOn = $true
            $script:GxConfig.Tui.ShowBorder = $false
            $script:GxConfig.Tui.Gradient.ColorMode = 'TrueColor'
            $esc = [char]27
            $content = "${esc}[38;5;196msemantic${esc}[0m"
            $lines = @(_GxPanelLines -Title 'gx status' -Content @($content) -Gradient)
            $lines.Count | Should -Be 2
            $lines[0] | Should -Match "$esc\[38;5;\d+mgx status$esc\[0m"
            $lines[1] | Should -Be " $content"
            ($lines -join "`n") | Should -Not -Match "[╭╮╰╯│─]|$esc\[38;2;"
        }
        It 'wraps an ordinary interactive mode in one command-scoped panel' {
            Mock _GxUseTuiPanel { $true }
            New-TestRepo 'tui-status' -Commit | Out-Null
            $script:GxColorOn = $false
            $o = ((& { gx status } 6>&1) | ForEach-Object { $_.MessageData.ToString() }) -join "`n"
            $o | Should -Match '(?m)^╭─ gx status\s+▸\s+tui-status ─+╮$'
            $o | Should -Match '(?m)^│ .*repo.*tui-status.*│$'
            $o | Should -Match '(?m)^╰─+╯$'
        }
        It 'flushes and resumes the current panel around native interactive Git output' {
            $script:GxColorOn = $false
            _GxBeginPanel 'gx stage'
            _GxEmit 'before native'
            $output = @(& { _GxGitLive @('--version') } 6>&1)
            ($output | ForEach-Object { $_.ToString() }) -join "`n" | Should -Match 'gx stage'
            $script:GxPanelTitle | Should -Be 'gx stage'
            ($null -ne $script:GxPanelBuffer) | Should -BeTrue
            $script:GxPanelBuffer.Count | Should -Be 0
            $script:GxPanelBuffer = $null
        }
    }
    Describe 'live menu styling' {
        BeforeEach {
            $script:MenuColorWas = $script:GxColorOn
            Reset-GxConfig
            $script:GxColorOn = $true
        }
        AfterEach { $script:GxColorOn = $script:MenuColorWas; Reset-GxConfig }

        It 'styles hashes in pastel magenta, descriptions in grey italics, and controls in bold pastel cyan' {
            $items = @([pscustomobject]@{ Label = 'main [local]'; Description = 'abc1234  fix: parse input'; Hash = 'abc1234'; Value = 'main' })
            $state = @{ Index = 0; Offset = 0; Filter = ''; Mode = 'Card' }
            $frame = _GxMenuFrame $items 'switch' $state @{ Width = 100; Height = 24 }
            $frame | Should -Match ([regex]::Escape("$([char]27)[38;5;182mabc1234"))
            $frame | Should -Match ([regex]::Escape("$([char]27)[38;5;244;3m  fix: parse input"))
            $frame | Should -Match ([regex]::Escape("$([char]27)[38;5;117;1m Up/Down"))
            $frame | Should -Match ([regex]::Escape("$([char]27)[38;5;151;1m> main"))
            $items[0].Description | Should -Be 'abc1234  fix: parse input'
            $items[0].Value | Should -Be 'main'
        }

        It 'merges partial role styles and numeric colour shorthand without changing other defaults' {
            Write-GxConfig @{ palette = @{ menu = @{
                hash = 180; description = @{ italic = $false; bold = $true }; controls = @{ color = 153 }
            } } }
            $script:GxConfig.Palette.Menu.hash.Color | Should -Be 180
            $script:GxConfig.Palette.Menu.description.Color | Should -Be 244
            $script:GxConfig.Palette.Menu.description.Italic | Should -BeFalse
            $script:GxConfig.Palette.Menu.description.Bold | Should -BeTrue
            $script:GxConfig.Palette.Menu.controls.Color | Should -Be 153
            $script:GxConfig.Palette.Menu.controls.Bold | Should -BeTrue
            $script:GxConfig.Palette.hash | Should -Be 214
            $script:GxConfigState.Notes | Should -BeNullOrEmpty
            $r = gx config -PassThru -Quiet
            $r.Data.config.MenuPalette.hash.Color | Should -Be 180
        }

        It 'reports invalid palette.menu <Case> while retaining safe defaults' -ForEach @(
            @{ Case = 'section'; Value = 'wrong' }
            @{ Case = 'role'; Value = @{ surprise = 117 } }
            @{ Case = 'color'; Value = @{ hash = 256 } }
            @{ Case = 'boolean'; Value = @{ controls = @{ bold = 'yes' } } }
            @{ Case = 'property'; Value = @{ title = @{ blink = $true } } }
        ) {
            Write-GxConfig @{ user = 'preserved'; palette = @{ menu = $Value } }
            $script:GxConfigState.Loaded | Should -BeTrue
            $script:GxConfigState.Notes.Count | Should -BeGreaterThan 0
            $script:GxConfig.User | Should -Be 'preserved'
            $script:GxConfig.Palette.Menu.hash.Color | Should -Be 182
            $script:GxConfig.Palette.Menu.controls.Bold | Should -BeTrue
        }

        It 'keeps coloured frames within every terminal width and plain frames identical after stripping styles' {
            $items = @([pscustomobject]@{ Label = 'a long branch name ' * 10; Description = 'abc1234  fix: long subject ' * 10; Hash = 'abc1234'; Value = 1 })
            foreach ($width in 24, 60, 100) {
                foreach ($mode in 'Card', 'Inline', 'Minimal', 'Pager') {
                    $state = @{ Index = 0; Offset = 0; Filter = ''; Mode = $mode }
                    $size = @{ Width = $width; Height = 16 }
                    $script:GxColorOn = $true
                    $coloured = _GxMenuFrame $items 'switch' $state $size
                    foreach ($line in ($coloured -split "`r`n")) { (Get-ClapVisibleLength $line) | Should -BeLessThan $width }
                    $script:GxColorOn = $false
                    $plain = _GxMenuFrame $items 'switch' $state $size
                    $plain | Should -Not -Match '\x1b'
                    ($coloured -replace '\x1b\[[0-9;]*m', '') | Should -Be $plain
                }
            }
        }

        It 'honours NO_COLOR for bold and italics as well as colours' {
            $script:GxColorOn = _GxUseColor # test sandbox sets NO_COLOR=1
            (_GxMenuCell 'test' 10 'controls') | Should -Be 'test      '
            (_GxMenuCell 'test' 10 'description') | Should -Be 'test      '
        }

        It 'includes short hashes in branch choices and ref menu descriptions' {
            New-TestRepo 'menu-hashes' -Commit | Out-Null
            $hash = git rev-parse --short HEAD
            (@(_GxSwitchChoices 'origin')[0]).Hash | Should -Be $hash
            Mock _GxShowMenu { $Items[0].Hash | Should -Be $hash; $Items[0].Description | Should -Match ('^' + $hash); $Items[0].Value }
            (_GxLiveSelection Log) | Should -Be 'refs/heads/main'
        }
    }
    Describe 'shared live menus' {
        BeforeEach {
            Mock _GxCanPrompt { $true }
            Mock _GxMenuEnter {}
            Mock _GxMenuLeave {}
            Mock _GxMenuWrite {}
            Mock _GxMenuSize { @{ Width = 100; Height = 24 } }
            Mock _GxMenuKeyAvailable { $true }
            $script:GxMenuState = @{ Mode = 'Card'; Last = @{} }
            $script:MenuKeys = [System.Collections.Generic.Queue[object]]::new()
            Mock _GxReadPickerKey { $script:MenuKeys.Dequeue() }
            function Add-MenuKey([string]$Key, [char]$Character = [char]0) {
                $script:MenuKeys.Enqueue([pscustomobject]@{ Key = $Key; KeyChar = $Character; Modifiers = 0 })
            }
        }

        It 'bounds every display mode to a <Width>x<Height> terminal' -ForEach @(
            @{ Width = 24; Height = 10 }; @{ Width = 60; Height = 16 }; @{ Width = 120; Height = 30 }
        ) {
            $items = @(1..40 | ForEach-Object { [pscustomobject]@{ Label = "branch/$_-" + ('x' * 150); Description = 'Long details ' * 50; Value = $_ } })
            foreach ($mode in 'Card', 'Inline', 'Minimal', 'Pager') {
                $state = @{ Index = 39; Offset = 0; Filter = 'long'; Mode = $mode }
                $frame = _GxMenuFrame $items 'switch' $state @{ Width = $Width; Height = $Height }
                $lines = @($frame -split "`r`n")
                $lines.Count | Should -BeLessThan $Height
                foreach ($line in $lines) { (Get-ClapVisibleLength $line) | Should -BeLessThan $Width }
            }
        }

        It 'supports paging, display modes, literal filtering and remembered selection' {
            $items = @(1..40 | ForEach-Object { [pscustomobject]@{ Label = "branch[$_]"; Description = "work $_"; Value = $_ } })
            Add-MenuKey PageDown; Add-MenuKey End; Add-MenuKey Home; Add-MenuKey Tab
            Add-MenuKey B '['; Add-MenuKey D '2'; Add-MenuKey D ']'; Add-MenuKey Enter
            (_GxShowMenu $items 'test') | Should -Be 2
            $script:GxMenuState.Mode | Should -Be 'Inline'
            Add-MenuKey Enter
            (_GxShowMenu $items 'test') | Should -Be 2
            Should -Invoke _GxMenuLeave -Times 2 -Exactly
        }

        It 'scrolls long descriptions in Pager mode on narrow terminals and bounds the offset' {
            $items = @([pscustomobject]@{ Label = 'one'; Description = ('start ' * 40) + 'last-line'; Value = 1 })
            $state = @{ Index = 0; Offset = 0; Filter = ''; Mode = 'Pager' }
            $size = @{ Width = 40; Height = 16 }
            $first = _GxMenuFrame $items 'pager' $state $size
            $state.Offset = 999
            $last = _GxMenuFrame $items 'pager' $state $size
            $last | Should -Match 'last-line'
            $last | Should -Not -Be $first
            $state.Offset | Should -BeLessThan 999
        }

        It 'restores the terminal on cancellation and on rendering failure' {
            $items = @([pscustomobject]@{ Label = 'one'; Description = 'test'; Value = 1 })
            Add-MenuKey Escape
            (_GxShowMenu $items 'cancel') | Should -BeNullOrEmpty
            Mock _GxMenuWrite { throw 'render failed' }
            { _GxShowMenu $items 'error' } | Should -Throw '*render failed*'
            Should -Invoke _GxMenuLeave -Times 2 -Exactly
        }

        It 'redraws after resize without a keypress' {
            $script:SizePolls = 0
            Mock _GxMenuSize { $script:SizePolls++; @{ Width = $(if ($script:SizePolls -eq 1) { 100 } else { 60 }); Height = 24 } }
            Mock _GxMenuKeyAvailable { $script:SizePolls -gt 1 }
            Add-MenuKey Escape
            _GxShowMenu @([pscustomobject]@{ Label = 'one'; Description = 'test'; Value = 1 }) 'resize'
            Should -Invoke _GxMenuWrite -Times 2 -Exactly
        }

        It 'opens the branch listing as a selectable switch menu with <Flag>' -ForEach @(
            @{ Flag = 'Live' }; @{ Flag = 'IT' }
        ) {
            New-Linked ('live-branch-' + $Flag) | Out-Null
            git branch feat/selected
            Mock _GxSelectBranch { [pscustomobject]@{ Target = 'feat/selected'; Remote = 'origin' } }
            $options = @{ $Flag = $true }
            gx branch @options
            $LASTEXITCODE | Should -Be 0
            (git branch --show-current) | Should -Be 'feat/selected'
        }

        It 'retains remote tracking when a remote-only branch is selected' {
            New-Linked 'live-remote' | Out-Null
            git branch feat/remote
            git push -q origin feat/remote 2>&1 | Out-Null
            git branch -D feat/remote 2>&1 | Out-Null
            Mock _GxSelectBranch { 'feat/remote' }
            gx switch -IT
            $LASTEXITCODE | Should -Be 0
            (git rev-parse --abbrev-ref '@{u}') | Should -Be 'origin/feat/remote'
        }

        It 'keeps cancellation and DryRun from switching branches' {
            New-Linked 'live-dry' | Out-Null
            git branch feat/selected
            Mock _GxSelectBranch { 'feat/selected' }
            gx switch -Live -DryRun
            (git branch --show-current) | Should -Be 'main'
            Mock _GxSelectBranch { $null }
            gx switch -Live
            $LASTEXITCODE | Should -Be 0
            (git branch --show-current) | Should -Be 'main'
        }

        It 'routes reference, template and destination selections through existing handlers' {
            New-Linked 'live-actions' | Out-Null
            Mock _GxShowMenu { $Items[0].Value }
            Mock _GxLog {}
            Mock _GxDiff {}
            Mock _GxIgnoreMode {}
            Mock _GxOpen {}
            gx log -Live; gx diff -Live; gx ignore -Live; gx open -Live
            Should -Invoke _GxLog -Times 1 -ParameterFilter { $o.Branch -like 'refs/heads/*' }
            Should -Invoke _GxDiff -Times 1 -ParameterFilter { $o.Base -like 'refs/heads/*' }
            Should -Invoke _GxIgnoreMode -Times 1 -ParameterFilter { $o.Names.Count -eq 1 }
            Should -Invoke _GxOpen -Times 1 -ParameterFilter { $o.What -eq 'repo' }
        }

        It 'rejects noninteractive, unsupported and destructive combinations without opening a menu' {
            New-Linked 'live-invalid' | Out-Null
            Mock _GxShowMenu { throw 'menu must not open' }
            Mock _GxCanPrompt { $false }
            (gx branch -IT -Quiet -PassThru).Ok | Should -BeFalse
            $json = gx switch -Live -Json | ConvertFrom-Json
            $json.Ok | Should -BeFalse
            Mock _GxCanPrompt { $true }
            gx branch -Live -Delete unmerged
            $LASTEXITCODE | Should -Be 1
            gx push -Live
            $LASTEXITCODE | Should -Be 1
            Should -Invoke _GxShowMenu -Times 0 -Exactly
        }
    }
    Describe 'Get-TerminalPalette' {
        It 'Apply returns plain text when NO_COLOR is set' {
            $p = Get-TerminalPalette -ColorPalette @{ Fill = 196 }
            $result = & $p.Apply 'hello' '196'
            $result | Should -Be 'hello'  # NO_COLOR=1 is set in BeforeAll
        }

        It 'GetStaticColor returns a code for a known palette key' {
            $p = Get-TerminalPalette -ColorPalette @{ Error = 196; Fill = 46 }
            $c = & $p.GetStaticColor 'Fill'
            $c | Should -Match '46'
        }

        It 'GetStaticColor is case-insensitive' {
            $p = Get-TerminalPalette -ColorPalette @{ Fill = 46 }
            (& $p.GetStaticColor 'fill') | Should -Match '46'
            (& $p.GetStaticColor 'FILL') | Should -Match '46'
        }

        It 'GetStaticColor returns null for an unknown key' {
            $p = Get-TerminalPalette -ColorPalette @{ Fill = 46 }
            & $p.GetStaticColor 'NoSuchKey' | Should -BeNullOrEmpty
        }

        It 'GetFillColor returns a Gradient colour in Gradient mode' {
            $p = Get-TerminalPalette -ColorMode 'Gradient' -GradientStart @(0,0,0) -GradientEnd @(255,255,255) -ColorPalette @{}
            $c = & $p.GetFillColor 0 4
            $c | Should -Match '38;2;'
        }

        It 'GetFillColor returns a Conditional colour when threshold matches' {
            $p = Get-TerminalPalette -ColorMode 'Conditional' -CurrentValue 50 `
                -ColorThresholds @{ 50 = @(255,0,0); 100 = @(0,255,0) } -ColorPalette @{}
            $c = & $p.GetFillColor 0 1
            $c | Should -Match '38;2;'
        }

        It 'GetFillColor Solid returns the Fill palette colour' {
            $p = Get-TerminalPalette -ColorPalette @{ Fill = 196 }
            $c = & $p.GetFillColor 0 1
            $c | Should -Match '38;5;196'
        }

        It 'parseColor handles RGB arrays' {
            $p = Get-TerminalPalette -ColorPalette @{ Fill = @(10,20,30) }
            $c = & $p.GetFillColor 0 1
            $c | Should -Match '38;2;10;20;30'
        }
    }
    Describe 'New-Kvinc and New-kvstring' {
        It 'New-Kvinc returns plain format when NO_COLOR is set' {
            $r = New-Kvinc 'key' 'value'
            $r | Should -Be '{ key : value }'
        }

        It 'New-Kvinc with a type returns typed plain format' {
            $r = New-Kvinc 'host' 'example.com' -type 'inf'
            $r | Should -Match 'INF'
            $r | Should -Match 'host'
            $r | Should -Match 'example.com'
        }

        It 'New-Kvinc defaults to type none when omitted' {
            $r = New-Kvinc 'a' 'b'
            $r | Should -Be '{ a : b }'
        }

        It 'New-kvstring replaces a single {kv:key=value} token' {
            $r = New-kvstring 'User is {kv:user=Alice}'
            $r | Should -Match 'user'
            $r | Should -Match 'Alice'
            $r | Should -Not -Match '\{kv:'
        }

        It 'New-kvstring replaces multiple tokens left to right' {
            $r = New-kvstring 'A={kv:a=1} B={kv:b=2}'
            $r | Should -Match 'a'
            $r | Should -Match 'b'
        }

        It 'New-kvstring handles level-prefixed tokens' {
            $r = New-kvstring 'Status: {inf:kv:code=200}'
            $r | Should -Match 'code'
            $r | Should -Match '200'
        }
    }
    Describe 'Clap-TruncateAnsi and Pad-AnsiString' {
        It 'Clap-TruncateAnsi returns empty string for MaxVisible=0' {
            Clap-TruncateAnsi -Text 'hello' -MaxVisible 0 | Should -Be ''
        }

        It 'Clap-TruncateAnsi truncates plain text to MaxVisible chars' {
            $r = Clap-TruncateAnsi -Text 'hello world' -MaxVisible 5
            $r | Should -Be 'hello'
        }

        It 'Clap-TruncateAnsi preserves ANSI sequences verbatim (they do not count as visible)' {
            $esc = [char]27
            $colored = "${esc}[32mGREEN${esc}[0m"
            $r = Clap-TruncateAnsi -Text $colored -MaxVisible 5
            $r | Should -Match "$([regex]::Escape("${esc}[32m"))"
            # only 5 visible chars => "GREEN" is complete
            (& { $r -replace "\x1B\[[0-9;]*[a-zA-Z]", '' }).Length | Should -BeLessOrEqual 5
        }

        It 'Pad-AnsiString left-pads to the target width' {
            $r = Pad-AnsiString 'hi' -Width 6 -Align Left
            $r.Length | Should -Be 6
            $r | Should -Match '^hi '
        }

        It 'Pad-AnsiString right-pads to the target width' {
            $r = Pad-AnsiString 'hi' -Width 6 -Align Right
            $r.Length | Should -Be 6
            $r | Should -Match ' hi$'
        }

        It 'Pad-AnsiString truncates text longer than Width' {
            $r = Pad-AnsiString 'hello world' -Width 5 -Truncate
            (& { $r -replace "\x1B\[[0-9;]*[a-zA-Z]", '' }).Length | Should -BeLessOrEqual 5
        }

        It 'Set-ClapAnsiPattern overrides the pattern used for stripping' {
            $orig = $script:ClapAnsiPattern
            Set-ClapAnsiPattern -Pattern ([regex]'XXX')
            $script:ClapAnsiPattern.ToString() | Should -Be 'XXX'
            Set-ClapAnsiPattern -Pattern $orig  # restore
        }
    }
}
