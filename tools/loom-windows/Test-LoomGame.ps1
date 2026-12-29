[CmdletBinding()]
param(
    [switch] $PrepareOnly
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$repository = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$loom = Join-Path $repository 'packages/Loom'
$reports = Join-Path $repository '.build/windows-loom'
$package = Join-Path $repository ('.build/loom-game-check/' + [guid]::NewGuid().ToString('N'))

$pinLine = git -C $repository ls-tree HEAD packages/Loom
if ($LASTEXITCODE -ne 0 -or $pinLine -notmatch '^160000 commit ([0-9a-f]{40})\s') { throw 'Could not read the Loom gitlink.' }
$pin = $Matches[1]
$revision = git -C $loom rev-parse HEAD
if ($LASTEXITCODE -ne 0 -or $revision -ne $pin) { throw 'Loom checkout does not match the committed gitlink.' }
$changes = git -C $loom status --porcelain
if ($LASTEXITCODE -ne 0 -or $changes) { throw 'Loom sources must be clean before snapshotting them for tests.' }

New-Item -ItemType Directory -Path $reports, $package -Force | Out-Null
$revision | Set-Content -LiteralPath (Join-Path $reports 'loom-revision.txt') -Encoding utf8

$files = @(
    Get-ChildItem -LiteralPath (Join-Path $loom 'Sources/LoomSIMD') -Filter '*.swift' -File
    Get-ChildItem -LiteralPath (Join-Path $loom 'Sources/LoomGeometry') -Filter '*.swift' -File
    Get-ChildItem -LiteralPath (Join-Path $loom 'Sources/LoomLayoutMath') -Filter '*.swift' -File
    Get-ChildItem -LiteralPath (Join-Path $loom 'Sources/LoomGame') -Filter '*.swift' -File
    Get-ChildItem -LiteralPath (Join-Path $loom 'Tests/LoomSIMDTests') -Filter '*.swift' -File
    Get-ChildItem -LiteralPath (Join-Path $loom 'Tests/LoomGeometryTests') -Filter '*.swift' -File
    Get-ChildItem -LiteralPath (Join-Path $loom 'Tests/LoomLayoutMathTests') -Filter '*.swift' -File
    Get-Item -LiteralPath (Join-Path $loom 'Tests/LoomGameTests/CoreTests.swift')
    Get-Item -LiteralPath (Join-Path $loom 'Tests/LoomGameTests/PathfindingTests.swift')
    Get-Item -LiteralPath (Join-Path $loom 'Tests/LoomGameTests/NavGridTests.swift')
)
$hashes = foreach ($file in $files) {
    $relative = [IO.Path]::GetRelativePath($loom, $file.FullName)
    $destination = Join-Path $package $relative
    New-Item -ItemType Directory -Path (Split-Path $destination -Parent) -Force | Out-Null
    Copy-Item -LiteralPath $file.FullName -Destination $destination
    $sourceHash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    $copyHash = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash
    if ($sourceHash -ne $copyHash) { throw "Source snapshot mismatch: $relative" }
    [ordered]@{ path = $relative.Replace('\', '/'); sha256 = $sourceHash }
}
$hashes | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath (Join-Path $reports 'game-source-hashes.json') -Encoding utf8

@'
// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "LoomGamePortCheck",
    platforms: [.macOS(.v10_13)],
    targets: [
        .target(name: "LoomSIMD"),
        .target(name: "LoomGeometry"),
        .target(name: "LoomLayoutMath"),
        .target(name: "LoomGame", dependencies: [.target(name: "LoomSIMD", condition: .when(platforms: [.windows]))]),
        .testTarget(name: "LoomSIMDTests", dependencies: ["LoomSIMD"]),
        .testTarget(name: "LoomGeometryTests", dependencies: ["LoomGeometry"]),
        .testTarget(name: "LoomLayoutMathTests", dependencies: ["LoomLayoutMath"]),
        .testTarget(name: "LoomGameTests", dependencies: ["LoomGame", .target(name: "LoomSIMD", condition: .when(platforms: [.windows]))]),
    ]
)
'@ | Set-Content -LiteralPath (Join-Path $package 'Package.swift') -Encoding utf8NoBOM

if ($PrepareOnly) {
    Write-Output "Prepared $($files.Count) unchanged Swift files at $package"
    return
}

swift --version 2>&1 | Tee-Object -FilePath (Join-Path $reports 'game-swift-version.log')
if ($LASTEXITCODE -ne 0) { throw 'Swift version check failed.' }
$report = Join-Path $reports 'LoomGame-tests.xml'
if (Test-Path -LiteralPath $report) { throw 'Refusing to use an existing test report; move it before rerunning.' }
swift test --package-path $package --configuration release --parallel --num-workers 1 --disable-swift-testing --xunit-output $report 2>&1 | Tee-Object -FilePath (Join-Path $reports 'LoomGame-tests.log')
$testExitCode = $LASTEXITCODE
if ($testExitCode -ne 0) { throw "LoomGame tests failed with exit code $testExitCode; see LoomGame-tests.log." }
if (-not (Test-Path -LiteralPath $report)) { throw 'Swift produced no xUnit report.' }
[xml] $results = Get-Content -LiteralPath $report -Raw
$cases = @($results.SelectNodes('//testcase'))
$failed = @($results.SelectNodes('//testcase[failure or error]'))
$skipped = @($results.SelectNodes('//testcase[skipped]'))
if ($cases.Count -eq 0 -or $failed.Count -gt 0 -or $skipped.Count -gt 0) { throw 'The xUnit report is empty or contains failures, errors, or skipped tests.' }
foreach ($suite in @('VectorMathTests', 'AffineTransformTests', 'RowOffsetMathTests', 'CoreTests', 'PathfindingTests', 'NavGridTests')) {
    $suiteCases = @($cases | Where-Object { $_.classname -match "(^|\.)$suite$" })
    if ($suiteCases.Count -eq 0) { throw "The report contains no test cases from $suite." }
}

$summary = @(
    '## Loom engine portability regression subset'
    ''
    "Loom revision: $revision"
    "Release tests: $($cases.Count); failures: $($failed.Count); skipped: $($skipped.Count)."
    'The temporary package uses byte-identical pinned LoomGame, LoomSIMD, LoomGeometry, and LoomLayoutMath sources plus CoreTests, PathfindingTests, NavGridTests, VectorMathTests, AffineTransformTests, and RowOffsetMathTests.'
    'Apple SIMD, affine-value, and Accelerate oracle checks run only where the corresponding Apple modules exist. Array-based Accelerate oracles require macOS 10.15.'
    'Layout math tests do not execute LayoutEngine refill/reflow, measured-zero correction, invalidation, or the runtime.'
    'Tiled-import, Compression, renderer, full engine suites, application integration, and macOS 10.13 deployment are not checked here.'
)
if ($env:GITHUB_STEP_SUMMARY) { $summary | Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Encoding utf8 }
$summary | Write-Output
