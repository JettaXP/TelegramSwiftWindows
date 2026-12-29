[CmdletBinding()]
param(
    [switch] $PrepareOnly
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$repository = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$loom = Join-Path $repository 'packages/Loom'
$reports = Join-Path $repository '.build/windows-loom'
$package = Join-Path $repository ('.build/loom-core-check/' + [guid]::NewGuid().ToString('N'))

$pinLine = git -C $repository ls-tree HEAD packages/Loom
if ($LASTEXITCODE -ne 0 -or $pinLine -notmatch '^160000 commit ([0-9a-f]{40})\s') { throw 'Could not read the Loom gitlink.' }
$pin = $Matches[1]
$revision = git -C $loom rev-parse HEAD
if ($LASTEXITCODE -ne 0 -or $revision -ne $pin) { throw 'Loom checkout does not match the committed gitlink.' }
$changes = git -C $loom status --porcelain
if ($LASTEXITCODE -ne 0 -or $changes) { throw 'Loom sources must be clean before testing the pinned runtime.' }

New-Item -ItemType Directory -Path $reports, (Join-Path $package 'Tests') -Force | Out-Null
$revision | Set-Content -LiteralPath (Join-Path $reports 'core-loom-revision.txt') -Encoding utf8
$files = @(
    Get-Item -LiteralPath (Join-Path $loom 'Package.swift')
    foreach ($module in @('LoomCore', 'LoomAtomic', 'LoomGame', 'LoomWireBytes', 'LoomSIMD', 'LoomGeometry', 'LoomLayoutMath')) {
        Get-ChildItem -LiteralPath (Join-Path $loom "Sources/$module") -File -Recurse
    }
    Get-ChildItem -LiteralPath (Join-Path $loom 'Tests/LoomCorePortabilityTests') -Filter '*.swift' -File
)
$hashes = foreach ($file in $files) {
    $relative = [IO.Path]::GetRelativePath($loom, $file.FullName).Replace('\', '/')
    $sourceHash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    if ($relative.StartsWith('Tests/LoomCorePortabilityTests/')) {
        $destination = Join-Path $package ('Tests/' + $file.Name)
        Copy-Item -LiteralPath $file.FullName -Destination $destination
        if ((Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash -ne $sourceHash) { throw "Test snapshot mismatch: $relative" }
    }
    [ordered]@{ path = $relative; sha256 = $sourceHash }
}
$hashes | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath (Join-Path $reports 'core-source-hashes.json') -Encoding utf8

@'
// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "LoomCorePortCheck",
    platforms: [.macOS(.v10_13)],
    dependencies: [.package(name: "Loom", path: "../../../packages/Loom")],
    targets: [
        .testTarget(name: "LoomCorePortabilityTests", dependencies: [.product(name: "LoomCore", package: "Loom")], path: "Tests"),
    ]
)
'@ | Set-Content -LiteralPath (Join-Path $package 'Package.swift') -Encoding utf8NoBOM

if ($PrepareOnly) {
    Write-Output "Prepared original LoomCore product tests at $package; recorded $($files.Count) pinned source files."
    return
}

swift --version 2>&1 | Tee-Object -FilePath (Join-Path $reports 'core-swift-version.log')
if ($LASTEXITCODE -ne 0) { throw 'Swift version check failed.' }
$report = Join-Path $reports 'LoomCore-tests.xml'
if (Test-Path -LiteralPath $report) { throw 'Refusing to use an existing test report; move it before rerunning.' }
swift test --package-path $package --configuration release --parallel --num-workers 1 --disable-swift-testing --xunit-output $report 2>&1 | Tee-Object -FilePath (Join-Path $reports 'LoomCore-tests.log')
$testExitCode = $LASTEXITCODE
$resolution = Join-Path $package 'Package.resolved'
if (Test-Path -LiteralPath $resolution) {
    Copy-Item -LiteralPath $resolution -Destination (Join-Path $reports 'core-Package.resolved')
}
foreach ($entry in $hashes) {
    if ((Get-FileHash -LiteralPath (Join-Path $loom $entry.path) -Algorithm SHA256).Hash -ne $entry.sha256) { throw "Source changed during runtime tests: $($entry.path)" }
}
if ($testExitCode -ne 0) { throw "Original LoomCore runtime tests failed with exit code $testExitCode; see LoomCore-tests.log." }
if (-not (Test-Path -LiteralPath $report)) { throw 'Swift produced no runtime xUnit report.' }
[xml] $results = Get-Content -LiteralPath $report -Raw
$cases = @($results.SelectNodes('//testcase'))
$failed = @($results.SelectNodes('//testcase[failure or error or skipped]'))
$runtimeCases = @($cases | Where-Object { $_.classname -match '(^|\.)RuntimePortabilityTests$' })
$formattingCases = @($cases | Where-Object { $_.classname -match '(^|\.)FormattingPortabilityTests$' })
if ($cases.Count -ne 15 -or $failed.Count -gt 0 -or $runtimeCases.Count -ne 8 -or $formattingCases.Count -ne 7) { throw 'The runtime xUnit report is empty, incomplete, or contains failures, errors, or skipped tests.' }

$summary = @(
    '## Original LoomCore runtime portability tests'
    ''
    "Loom revision: $revision"
    "Release runtime tests: $($cases.Count); failures, errors, or skips: $($failed.Count)."
    'The test package depends on the original pinned LoomCore product and its original dependency graph; production sources are not copied or replaced.'
    'The tests exercise handler/state/element updates, SHA-256 and UUID byte compatibility, input bounds, profiler timing, trace-clock origin, physics-field execution, and the platform trust gate.'
    'Seven formatting cases also exercise locale/time-zone propagation, explicit relative-date references, duration units, decimal file-size scaling and fractional precision, the full finite file-size range, invalid inputs, and concurrent calls.'
    'This does not test the compiler, layout integration, renderer, native controls, isolation implementation, full engine suites, Telegram application, or macOS 10.13 deployment.'
)
if ($env:GITHUB_STEP_SUMMARY) { $summary | Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Encoding utf8 }
$summary | Write-Output
