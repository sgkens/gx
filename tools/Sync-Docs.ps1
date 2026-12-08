#Requires -Version 7.3
param(
    [switch]$VerifyReadme
)

$ErrorActionPreference = 'Stop'
$root = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($PSScriptRoot, '..'))
$gxPath = [System.IO.Path]::Combine($root, 'gx.ps1')
$readmePath = [System.IO.Path]::Combine($root, 'README.md')
$docsRoot = [System.IO.Path]::Combine($root, 'docs', 'commands')

. $gxPath

$readmeText = [System.IO.File]::ReadAllText($readmePath)
$missingReadme = @()

foreach ($mode in ($script:GxDocs.Keys | Sort-Object)) {
    $doc = $script:GxDocs[$mode]
    $group = $doc.Group
    $dir = [System.IO.Path]::Combine($docsRoot, $group)
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }

    $sectionPattern = "(?ms)^#### ``gx " + [regex]::Escape($mode) + "``\r?\n(?<body>.*?)(?=^#{2,4} |\z)"
    $readmeSection = $null
    if ($readmeText -match $sectionPattern) {
        $readmeSection = $Matches['body'].Trim()
    } else {
        $missingReadme += $mode
    }

    $order = [int][Math]::Round([double]$doc.Order * 10)
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('---')
    $lines.Add("title: gx $mode")
    $lines.Add("description: `"$($doc.Summary.Replace('"', '\"'))`"")
    $lines.Add("order: $order")
    $lines.Add('---')
    $lines.Add('')
    $lines.Add("# ``gx $mode``")
    $lines.Add('')
    $lines.Add($doc.Summary + '.')
    $lines.Add('')
    $lines.Add('## Usage')
    $lines.Add('')
    $lines.Add('```powershell')
    foreach ($u in @($doc.Usage)) { $lines.Add($u) }
    $lines.Add('```')

    if ($doc.Options -and $doc.Options.Count) {
        $lines.Add('')
        $lines.Add('## Options')
        $lines.Add('')
        $lines.Add('| Option | Description |')
        $lines.Add('| --- | --- |')
        foreach ($opt in $doc.Options) {
            $k = "$($opt[0])".Replace('|', '\|')
            $v = "$($opt[1])".Replace('|', '\|').Replace('<', '&lt;').Replace('>', '&gt;')
            $lines.Add("| ``$k`` | $v |")
        }
    }

    if ($doc.Examples -and $doc.Examples.Count) {
        $lines.Add('')
        $lines.Add('## Examples')
        $lines.Add('')
        $lines.Add('```powershell')
        foreach ($ex in $doc.Examples) { $lines.Add($ex) }
        $lines.Add('```')
    }

    if ($readmeSection) {
        $extraExamples = [System.Collections.Generic.List[string]]::new()
        foreach ($m in [regex]::Matches($readmeSection, '(?ms)```(?:powershell|bash)?\r?\n(.*?)\r?\n```')) {
            foreach ($exLine in ($m.Groups[1].Value -split '\r?\n')) {
                $trimmed = $exLine.Trim()
                if ($trimmed -and ($doc.Examples -notcontains $trimmed) -and ($doc.Usage -notcontains $trimmed)) {
                    $extraExamples.Add($exLine)
                }
            }
        }
        if ($extraExamples.Count) {
            $lines.Add('')
            $lines.Add('## Additional Examples')
            $lines.Add('')
            $lines.Add('```powershell')
            foreach ($ex in $extraExamples) { $lines.Add($ex) }
            $lines.Add('```')
        }
    }

    if ($doc.Notes -and $doc.Notes.Count) {
        $lines.Add('')
        $lines.Add('## Notes')
        $lines.Add('')
        foreach ($n in $doc.Notes) {
            $safeNote = "$n".Replace('<', '&lt;').Replace('>', '&gt;')
            $lines.Add("- $safeNote")
        }
    }

    $lines.Add('')
    $lines.Add('::: tip Terminal help')
    $lines.Add("Run ``gx help $mode`` or ``gx $mode -Help`` in your terminal for this reference, or ``gx help $group`` for all commands in this section.")
    $lines.Add(':::')

    $outPath = [System.IO.Path]::Combine($dir, "$mode.md")
    [System.IO.File]::WriteAllText($outPath, ($lines -join "`n") + "`n", [System.Text.UTF8Encoding]::new($false))
}

if ($VerifyReadme -and $missingReadme.Count) {
    throw "README.md SOT is missing sections for: $($missingReadme -join ', ')"
}

Write-Host "Synced $($script:GxDocs.Count) command doc(s) to $docsRoot"
