[CmdletBinding()]
param(
    [switch] $PrepareOnly
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$repository = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$loom = Join-Path $repository 'packages/Loom'
$reports = Join-Path $repository '.build/windows-loom'
$package = Join-Path $repository ('.build/loom-compiler-check/' + [guid]::NewGuid().ToString('N'))

$pinLine = git -C $repository ls-tree HEAD packages/Loom
if ($LASTEXITCODE -ne 0 -or $pinLine -notmatch '^160000 commit ([0-9a-f]{40})\s') { throw 'Could not read the Loom gitlink.' }
$pin = $Matches[1]
$revision = git -C $loom rev-parse HEAD
if ($LASTEXITCODE -ne 0 -or $revision -ne $pin) { throw 'Loom checkout does not match the committed gitlink.' }
$changes = git -C $loom status --porcelain
if ($LASTEXITCODE -ne 0 -or $changes) { throw 'Loom sources must be clean before testing the pinned compiler.' }
$report = Join-Path $reports 'LoomCompiler-tests.xml'
$log = Join-Path $reports 'LoomCompiler-tests.log'
if (-not $PrepareOnly -and ((Test-Path -LiteralPath $report) -or (Test-Path -LiteralPath $log))) { throw 'Refusing to use an existing compiler test report or log; move it before rerunning.' }

$testFiles = @(
    'Tests/LoomGameTests/TiledWireTests.swift'
    'Tests/LoomTests/CompletionCacheTests.swift'
    'Tests/LoomTests/LibraryBrowserEntryTests.swift'
    'Tests/LoomTests/LayoutOptimizationTests.swift'
    'Tests/LoomTests/CompilerPortabilityTests.swift'
)
$expected = [ordered]@{
    TiledWireTests = @('testNumericLayerPreservesGidBitsAndRejectsInvalidCells', 'testCompressedLayerRequiresExactStreamAndChecksum', 'testObjectPropertiesKeepBooleansDistinctFromNumbers')
    CompletionCacheTests = @('testCompletionSymbolCacheUsesExactSourcePositionsAndRefreshesAfterEdits')
    LibraryBrowserEntryTests = @('testModuleEntriesPreserveFirstFileImportAndSearchOrder', 'testModuleEntriesUseCurrentFilesAndSkipImportsInOtherTabs', 'testLibraryEntriesFollowTrustAndCurrentLibraryMetadata')
    LayoutOptimizationTests = @('testSeededMixedFramesMatchFreshLayout', 'testSingleShrinkableChildUsesTheRoundedAvailableWidth', 'testFitAlternativesKeepTheirFramesWhenHidden', 'testTextCallbacksKeepTheirOrderAcrossReentrantMeasurementAndPlacement', 'testTextPlacementCanReenterLayoutWithAncestorsTouched', 'testPlacementAppliesNegativeMarginsAndClampsSize', 'testTextPlacementKeepsInfiniteWidthAndAppliesMarginBeforePadding', 'testImageCallbacksAndPaddedScrollFrames')
    CompilerPortabilityTests = @('testBundledDocumentationMatchesPinnedMarkdownPages', 'testCompletionCacheRemainsSingleEntryAndReleasesLastSession', 'testOriginalChatRecipeCompilesRoundTripsAndLaysOutStateUpdates')
}
$expectedCases = @(
    foreach ($suite in $expected.Keys) {
        foreach ($name in $expected[$suite]) { "LoomCompilerPortabilityTests.$suite/$name" }
    }
)
if ($expectedCases.Count -ne 18 -or @($expectedCases | Sort-Object -Unique).Count -ne 18) { throw 'Compiler test identities must be complete and unique.' }

New-Item -ItemType Directory -Path $reports, (Join-Path $package 'Tests') -Force | Out-Null
$revision | Set-Content -LiteralPath (Join-Path $reports 'compiler-tests-loom-revision.txt') -Encoding utf8
$files = @(
    Get-Item -LiteralPath (Join-Path $loom 'Package.swift')
    foreach ($module in @('LoomCore', 'LoomAtomic', 'LoomGame', 'LoomWireBytes', 'LoomSIMD', 'LoomGeometry', 'LoomLayoutMath', 'LoomCompiler', 'LoomTiledImport', 'WindowsZlib')) {
        Get-ChildItem -LiteralPath (Join-Path $loom "Sources/$module") -File -Recurse
    }
    foreach ($relative in $testFiles) { Get-Item -LiteralPath (Join-Path $loom $relative) }
)
$hashes = @(
    foreach ($file in $files) {
        $relative = [IO.Path]::GetRelativePath($loom, $file.FullName).Replace('\', '/')
        $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
        if ($testFiles -contains $relative) {
            $destination = Join-Path $package ('Tests/' + $file.Name)
            Copy-Item -LiteralPath $file.FullName -Destination $destination
            if ((Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash -ne $hash) { throw "Test snapshot mismatch: $relative" }
        }
        [ordered]@{ path = $relative; sha256 = $hash }
    }
)
if ($hashes.Count -ne @($hashes.path | Sort-Object -Unique).Count) { throw 'Compiler test source/resource inventory contains duplicate paths.' }
$hashes | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath (Join-Path $reports 'compiler-tests-source-hashes.json') -Encoding utf8
$expectedCases | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $reports 'compiler-tests-cases.json') -Encoding utf8

@'
// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "LoomCompilerPortCheck",
    platforms: [.macOS(.v10_13)],
    dependencies: [.package(name: "Loom", path: "../../../packages/Loom")],
    targets: [
        .testTarget(name: "LoomCompilerPortabilityTests", dependencies: [.product(name: "LoomCompiler", package: "Loom"), .product(name: "LoomCore", package: "Loom"), .product(name: "LoomTiledImport", package: "Loom")], path: "Tests"),
    ]
)
'@ | Set-Content -LiteralPath (Join-Path $package 'Package.swift') -Encoding utf8NoBOM
Copy-Item -LiteralPath (Join-Path $package 'Package.swift') -Destination (Join-Path $reports 'compiler-tests-Package.swift')

if ($PrepareOnly) {
    Write-Output "Prepared 18 original-product compiler/Tiled/layout cases at $package; recorded $($files.Count) pinned source/resource/test files without invoking Swift."
    return
}

$testArguments = @('test', '--package-path', $package, '--configuration', 'release', '--parallel', '--num-workers', '1', '--disable-swift-testing', '--enable-testable-imports', '--xunit-output', $report)
if ($IsWindows) {
    $zlib = $env:LOOM_WINDOWS_ZLIB_ROOT
    if (-not $zlib) { throw 'LOOM_WINDOWS_ZLIB_ROOT must identify the prepared Windows zlib installation.' }
    foreach ($relative in @('include/zlib.h', 'include/zconf.h', 'lib/libzs.lib')) {
        if (-not (Test-Path -LiteralPath (Join-Path $zlib $relative) -PathType Leaf)) { throw "Missing Windows zlib input: $relative" }
    }
    $testArguments += @('--build-system', 'native', '-Xcc', "-I$(Join-Path $zlib 'include')", '-Xlinker', "/LIBPATH:$(Join-Path $zlib 'lib')")
}
swift --version 2>&1 | Tee-Object -FilePath (Join-Path $reports 'compiler-tests-swift-version.log')
if ($LASTEXITCODE -ne 0) { throw 'Swift version check failed.' }
$previousSourceRoot = $env:LOOM_PORTABILITY_SOURCE_ROOT
try {
    $env:LOOM_PORTABILITY_SOURCE_ROOT = $loom
    swift @testArguments 2>&1 | Tee-Object -FilePath $log
    $testExitCode = $LASTEXITCODE
} finally {
    $env:LOOM_PORTABILITY_SOURCE_ROOT = $previousSourceRoot
    $resolution = Join-Path $package 'Package.resolved'
    if (Test-Path -LiteralPath $resolution) { Copy-Item -LiteralPath $resolution -Destination (Join-Path $reports 'compiler-tests-Package.resolved') }
    $changes = @(git -C $loom status --porcelain 2>&1)
    $statusExitCode = $LASTEXITCODE
    @("Git status exit code: $statusExitCode") + $changes | Set-Content -LiteralPath (Join-Path $reports 'compiler-tests-git-status.log') -Encoding utf8
    $rootPlist = Join-Path $loom 'Info.plist'
    if (Test-Path -LiteralPath $rootPlist -PathType Leaf) { Copy-Item -LiteralPath $rootPlist -Destination (Join-Path $reports 'compiler-tests-root-Info.plist') }
    foreach ($entry in $hashes) {
        if ((Get-FileHash -LiteralPath (Join-Path $loom $entry.path) -Algorithm SHA256).Hash -ne $entry.sha256) { throw "Source changed during compiler tests: $($entry.path)" }
        if ($testFiles -contains $entry.path) {
            $snapshot = Join-Path $package ('Tests/' + [IO.Path]::GetFileName($entry.path))
            if ((Get-FileHash -LiteralPath $snapshot -Algorithm SHA256).Hash -ne $entry.sha256) { throw "Test snapshot changed during compiler tests: $($entry.path)" }
        }
    }
    if ($statusExitCode -ne 0 -or $changes.Count -gt 0) { throw 'Loom sources changed during compiler tests or Git status failed; see compiler-tests-git-status.log.' }
}
if ($testExitCode -ne 0) { throw "Original compiler product tests failed with exit code $testExitCode; see LoomCompiler-tests.log." }
if (-not (Test-Path -LiteralPath $report -PathType Leaf) -or (Get-Item -LiteralPath $report).Length -eq 0) { throw 'Swift produced no nonempty compiler xUnit report.' }
[xml] $results = Get-Content -LiteralPath $report -Raw
$cases = @($results.SelectNodes('//testcase'))
$failed = @($results.SelectNodes('//failure | //error | //skipped | //*[@failures > 0 or @errors > 0 or @skipped > 0]'))
$actualCases = @($cases | ForEach-Object { "$($_.classname)/$($_.name)" })
if ($cases.Count -ne 18 -or @($actualCases | Sort-Object -Unique).Count -ne 18 -or $failed.Count -gt 0 -or @(Compare-Object -ReferenceObject $expectedCases -DifferenceObject $actualCases -CaseSensitive).Count -gt 0) { throw 'The compiler xUnit report is incomplete, duplicated, unexpected, or contains failures, errors, or skipped tests.' }

$summary = @(
    '## Original LoomCompiler/Tiled/layout product tests'
    ''
    "Loom revision: $revision"
    "Release cases: $($cases.Count); failures, errors, or skips: $($failed.Count)."
    "Pinned source/resource/test files: $($files.Count)."
    'Only test sources are copied byte-for-byte. The original LoomCompiler, LoomCore, and LoomTiledImport products retain their full production dependency and resource graph.'
    'Tests cover exact zlib streams and checksums, Tiled Boolean/number properties, completion refresh and cache lifetimes, bundled Markdown bytes, original compiler/runtime/layout regressions, and the unchanged chat recipe with eager rows and a deterministic test measurer.'
    'This is not the full engine suite, a native text measurer or renderer, a Telegram screen/host integration, a sandbox, an application executable, or macOS 10.13 deployment proof.'
)
if ($env:GITHUB_STEP_SUMMARY) { $summary | Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Encoding utf8 }
$summary | Write-Output
