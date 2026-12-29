param(
    [ValidateSet('debug', 'release')]
    [string] $Configuration = 'release'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$reports = Join-Path $root '.build/windows-port'
New-Item -ItemType Directory -Path $reports -Force | Out-Null

function Invoke-Swift {
    param([string[]] $Arguments, [string] $LogName)

    & swift @Arguments 2>&1 | Tee-Object -FilePath (Join-Path $reports $LogName)
    if ($LASTEXITCODE -ne 0) {
        throw "swift $($Arguments[0]) failed with exit code $LASTEXITCODE."
    }
}

Invoke-Swift -Arguments @('--version') -LogName 'swift-version.log'

if ($env:GITHUB_STEP_SUMMARY) {
    @(
        '## Portable Swift packages'
        ''
        'These are original Telegram packages, not a complete Windows Telegram application.'
        ''
        '| Package | Result |'
        '| --- | --- |'
    ) | Set-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Encoding utf8
}

$failed = $false
foreach ($package in @('ChatActivityGeometry', 'ChatHistoryPosition')) {
    $packagePath = Join-Path $root "packages/$package"
    $reportPath = Join-Path $reports "$package.xml"
    if (Test-Path -LiteralPath $reportPath) {
        Remove-Item -LiteralPath $reportPath
    }

    try {
        Invoke-Swift -Arguments @('build', '--package-path', $packagePath, '--configuration', $Configuration) -LogName "$package-build.log"
        Invoke-Swift -Arguments @('test', '--package-path', $packagePath, '--configuration', $Configuration, '--parallel', '--num-workers', '2', '--xunit-output', $reportPath) -LogName "$package-test.log"
        [xml] $report = Get-Content -LiteralPath $reportPath -Raw
        $count = @($report.SelectNodes('//testcase')).Count
        if ($count -eq 0) {
            throw "$package did not run any tests."
        }
        $result = "Passed ($count tests)"
    } catch {
        $failed = $true
        $result = 'Failed; see the build and test logs'
        Write-Output "${package}: $($_.Exception.Message)"
    }

    if ($env:GITHUB_STEP_SUMMARY) {
        "| $package | $result |" | Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Encoding utf8
    }
}

if ($failed) {
    throw 'Portable package verification failed.'
}
