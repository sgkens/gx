#Requires -Version 7.3
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

[CmdletBinding()]
param(
    [switch]$NoCoverage,
    [int]$ThrottleLimit = [Math]::Max(2, [Environment]::ProcessorCount)
)

$ErrorActionPreference = 'Stop'

$root = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($PSScriptRoot, '..'))
$testsDir = [System.IO.Path]::Combine($root, 'tests')
$gxPath = [System.IO.Path]::Combine($root, 'gx.ps1')
$junitOut = [System.IO.Path]::Combine($root, 'TestResults.xml')
$coverageOut = [System.IO.Path]::Combine($root, 'coverage.xml')
$pwshBin = (Get-Process -Id $PID).Path
$pesterVersion = (Get-Module Pester).Version.ToString()

$testFiles = @(Get-ChildItem -Path $testsDir -Filter '*.Tests.ps1' | Sort-Object Name | ForEach-Object FullName)
if (-not $testFiles.Count) { throw "No *.Tests.ps1 files found in $testsDir" }

$tmpDir = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'gx-ci-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null

$sw = [System.Diagnostics.Stopwatch]::StartNew()
try {
    $results = $testFiles | ForEach-Object -ThrottleLimit $ThrottleLimit -Parallel {
        $file = $_
        $name = [System.IO.Path]::GetFileNameWithoutExtension($file)
        $junitPath = [System.IO.Path]::Combine($using:tmpDir, "$name.junit.xml")
        $covPath = [System.IO.Path]::Combine($using:tmpDir, "$name.coverage.xml")
        $withCov = -not $using:NoCoverage

        $workerScript = @'
param($File, $GxPath, $JunitPath, $CovPath, $WithCov, $PesterVersion)
$ErrorActionPreference = 'Stop'
if ($PesterVersion) { Import-Module Pester -RequiredVersion $PesterVersion -ErrorAction SilentlyContinue }
else { Import-Module Pester -MinimumVersion 5.5.0 }

$cfg = [PesterConfiguration]::Default
$cfg.Run.Path = $File
$cfg.Run.PassThru = $true
$cfg.Output.Verbosity = 'Normal'
$cfg.TestResult.Enabled = $true
$cfg.TestResult.OutputFormat = 'JUnitXml'
$cfg.TestResult.OutputPath = $JunitPath
if ($WithCov) {
    $cfg.CodeCoverage.Enabled = $true
    $cfg.CodeCoverage.Path = $GxPath
    $cfg.CodeCoverage.OutputFormat = 'JaCoCo'
    $cfg.CodeCoverage.OutputPath = $CovPath
}
$r = Invoke-Pester -Configuration $cfg
Write-Output ("__GX_CI_SUMMARY__:{0}:{1}:{2}:{3}" -f $r.PassedCount, $r.FailedCount, $r.SkippedCount, [Math]::Round($r.Duration.TotalSeconds, 2))
'@
        $workerFile = [System.IO.Path]::Combine($using:tmpDir, "$name.worker.ps1")
        Set-Content -LiteralPath $workerFile -Value $workerScript -Encoding utf8

        $argList = @('-NoProfile', '-NonInteractive', '-File', $workerFile, $file, $using:gxPath, $junitPath, $covPath)
        if ($withCov) { $argList += '$true' } else { $argList += '$false' }
        $argList += $using:pesterVersion

        $output = & $using:pwshBin -NoProfile -NonInteractive -File $workerFile -File $file -GxPath $using:gxPath -JunitPath $junitPath -CovPath $covPath -WithCov:$withCov -PesterVersion $using:pesterVersion 2>&1
        $exitCode = $LASTEXITCODE
        $summaryLine = @($output | Where-Object { "$_" -like '__GX_CI_SUMMARY__:*' }) | Select-Object -Last 1
        $passed = 0; $failed = 0; $skipped = 0; $secs = 0.0
        if ($summaryLine) {
            $parts = "$summaryLine".Split(':')
            $passed = [int]$parts[1]; $failed = [int]$parts[2]; $skipped = [int]$parts[3]; $secs = [double]$parts[4]
        } elseif ($exitCode -ne 0) {
            $failed = 1
        }
        [pscustomobject]@{
            Name      = $name
            Passed    = $passed
            Failed    = $failed
            Skipped   = $skipped
            Seconds   = $secs
            ExitCode  = $exitCode
            JunitPath = $junitPath
            CovPath   = $covPath
            Output    = @($output | Where-Object { "$_" -notlike '__GX_CI_SUMMARY__:*' })
        }
    }

    $totalPassed = 0; $totalFailed = 0; $totalSkipped = 0
    foreach ($r in ($results | Sort-Object Name)) {
        $totalPassed += $r.Passed
        $totalFailed += $r.Failed
        $totalSkipped += $r.Skipped
        $tag = if ($r.Failed -gt 0 -or $r.ExitCode -ne 0) { 'FAIL' } else { 'PASS' }
        Write-Host ("[{0}] {1,-22} {2} passed, {3} failed ({4}s)" -f $tag, $r.Name, $r.Passed, $r.Failed, $r.Seconds)
        if ($r.Failed -gt 0 -or $r.ExitCode -ne 0) {
            $r.Output | ForEach-Object { Write-Host "  $_" }
        }
    }

    # Merge JUnitXml reports into TestResults.xml
    $junitDoc = [xml]'<?xml version="1.0" encoding="utf-8" standalone="no"?><testsuites xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:noNamespaceSchemaLocation="junit_schema_4.xsd" name="Pester" tests="0" errors="0" failures="0" disabled="0" time="0" />'
    $jTests = 0; $jErrors = 0; $jFailures = 0; $jDisabled = 0; $jTime = 0.0; $suiteId = 0
    foreach ($r in ($results | Sort-Object Name)) {
        if (-not (Test-Path -LiteralPath $r.JunitPath)) { continue }
        $doc = [xml](Get-Content -LiteralPath $r.JunitPath -Raw)
        $rootNode = $doc.testsuites
        $jTests += [int]$rootNode.tests
        $jErrors += [int]$rootNode.errors
        $jFailures += [int]$rootNode.failures
        $jDisabled += [int]$rootNode.disabled
        $jTime += [double]$rootNode.time
        foreach ($suite in $rootNode.testsuite) {
            $imported = $junitDoc.ImportNode($suite, $true)
            $imported.SetAttribute('id', "$suiteId")
            [void]$junitDoc.testsuites.AppendChild($imported)
            $suiteId++
        }
    }
    $junitDoc.testsuites.SetAttribute('tests', "$jTests")
    $junitDoc.testsuites.SetAttribute('errors', "$jErrors")
    $junitDoc.testsuites.SetAttribute('failures', "$jFailures")
    $junitDoc.testsuites.SetAttribute('disabled', "$jDisabled")
    $junitDoc.testsuites.SetAttribute('time', ([Math]::Round($jTime, 3)).ToString([System.Globalization.CultureInfo]::InvariantCulture))
    $junitDoc.Save($junitOut)

    # Merge JaCoCo coverage reports into coverage.xml
    $coveragePct = 100.0
    if (-not $NoCoverage) {
        $covDocs = @($results | Sort-Object Name | Where-Object { Test-Path -LiteralPath $_.CovPath } | ForEach-Object {
            [xml](Get-Content -LiteralPath $_.CovPath -Raw)
        })
        if (-not $covDocs.Count) { throw 'No JaCoCo coverage files were produced.' }

        $baseDoc = $covDocs[0]
        $lineBest = @{}
        $methodBest = @{}

        foreach ($doc in $covDocs) {
            foreach ($line in $doc.report.package.sourcefile.line) {
                $nr = [int]$line.nr
                $mi = [int]$line.mi
                $ci = [int]$line.ci
                if (-not $lineBest.ContainsKey($nr)) {
                    $lineBest[$nr] = @{ Total = ($mi + $ci); Ci = $ci }
                } elseif ($ci -gt $lineBest[$nr].Ci) {
                    $lineBest[$nr].Ci = $ci
                }
            }
            foreach ($method in $doc.report.package.class.method) {
                $mKey = "$($method.name):$($method.line)"
                $instr = $method.counter | Where-Object { $_.type -eq 'INSTRUCTION' }
                $mLine = $method.counter | Where-Object { $_.type -eq 'LINE' }
                $mCovI = [int]$instr.covered; $mTotI = [int]$instr.missed + $mCovI
                $mCovL = [int]$mLine.covered; $mTotL = [int]$mLine.missed + $mCovL
                if (-not $methodBest.ContainsKey($mKey)) {
                    $methodBest[$mKey] = @{ TotI = $mTotI; CovI = $mCovI; TotL = $mTotL; CovL = $mCovL }
                } else {
                    if ($mCovI -gt $methodBest[$mKey].CovI) { $methodBest[$mKey].CovI = $mCovI }
                    if ($mCovL -gt $methodBest[$mKey].CovL) { $methodBest[$mKey].CovL = $mCovL }
                }
            }
        }

        $totalMi = 0; $totalCi = 0; $linesMissed = 0; $linesCovered = 0
        foreach ($line in $baseDoc.report.package.sourcefile.line) {
            $nr = [int]$line.nr
            $entry = $lineBest[$nr]
            $ci = $entry.Ci
            $mi = [Math]::Max(0, $entry.Total - $ci)
            $line.SetAttribute('mi', "$mi")
            $line.SetAttribute('ci', "$ci")
            $totalMi += $mi
            $totalCi += $ci
            if ($ci -gt 0) { $linesCovered++ } else { $linesMissed++ }
        }

        $methodsMissed = 0; $methodsCovered = 0
        foreach ($method in $baseDoc.report.package.class.method) {
            $mKey = "$($method.name):$($method.line)"
            $entry = $methodBest[$mKey]
            $instr = $method.counter | Where-Object { $_.type -eq 'INSTRUCTION' }
            $mLine = $method.counter | Where-Object { $_.type -eq 'LINE' }
            $mMeth = $method.counter | Where-Object { $_.type -eq 'METHOD' }
            $instr.SetAttribute('missed', "$([Math]::Max(0, $entry.TotI - $entry.CovI))")
            $instr.SetAttribute('covered', "$($entry.CovI)")
            $mLine.SetAttribute('missed', "$([Math]::Max(0, $entry.TotL - $entry.CovL))")
            $mLine.SetAttribute('covered', "$($entry.CovL)")
            if ($entry.CovI -gt 0) {
                $mMeth.SetAttribute('missed', '0'); $mMeth.SetAttribute('covered', '1'); $methodsCovered++
            } else {
                $mMeth.SetAttribute('missed', '1'); $mMeth.SetAttribute('covered', '0'); $methodsMissed++
            }
        }

        foreach ($container in @($baseDoc.report.package.sourcefile, $baseDoc.report.package, $baseDoc.report)) {
            foreach ($c in $container.counter) {
                switch ($c.type) {
                    'INSTRUCTION' { $c.SetAttribute('missed', "$totalMi"); $c.SetAttribute('covered', "$totalCi") }
                    'LINE'        { $c.SetAttribute('missed', "$linesMissed"); $c.SetAttribute('covered', "$linesCovered") }
                    'METHOD'      { $c.SetAttribute('missed', "$methodsMissed"); $c.SetAttribute('covered', "$methodsCovered") }
                }
            }
        }

        $baseDoc.Save($coverageOut)
        $coveragePct = if (($totalMi + $totalCi) -gt 0) { ($totalCi / ($totalMi + $totalCi)) * 100 } else { 0 }
        Write-Host ("Coverage: {0}% ({1}/{2} instructions) in {3}s" -f [Math]::Round($coveragePct, 2), $totalCi, ($totalMi + $totalCi), [Math]::Round($sw.Elapsed.TotalSeconds, 1))
    } else {
        Write-Host ("Completed {0} tests in {1}s (coverage skipped)" -f ($totalPassed + $totalFailed), [Math]::Round($sw.Elapsed.TotalSeconds, 1))
    }

    if ($totalFailed -gt 0) { throw "$totalFailed Pester test(s) failed." }
    if (-not $NoCoverage -and $coveragePct -lt 85) {
        throw "Coverage $([Math]::Round($coveragePct, 2))% is below the 85% floor."
    }
} finally {
    Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
}
