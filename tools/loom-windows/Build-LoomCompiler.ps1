[CmdletBinding()]
param(
    [switch] $PrepareOnly
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$repository = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$loom = Join-Path $repository 'packages/Loom'
$reports = Join-Path $repository '.build/windows-loom'

$pinLine = git -C $repository ls-tree HEAD packages/Loom
if ($LASTEXITCODE -ne 0 -or $pinLine -notmatch '^160000 commit ([0-9a-f]{40})\s') { throw 'Could not read the Loom gitlink.' }
$pin = $Matches[1]
$revision = git -C $loom rev-parse HEAD
if ($LASTEXITCODE -ne 0 -or $revision -ne $pin) { throw 'Loom checkout does not match the committed gitlink.' }
$changes = git -C $loom status --porcelain
if ($LASTEXITCODE -ne 0 -or $changes) { throw 'Loom sources must be clean before building the pinned compiler.' }

New-Item -ItemType Directory -Path $reports -Force | Out-Null
$revision | Set-Content -LiteralPath (Join-Path $reports 'compiler-loom-revision.txt') -Encoding utf8
$files = @(
    Get-Item -LiteralPath (Join-Path $loom 'Package.swift')
    foreach ($module in @('LoomCore', 'LoomAtomic', 'LoomGame', 'LoomWireBytes', 'LoomSIMD', 'LoomGeometry', 'LoomLayoutMath', 'LoomCompiler', 'LoomTiledImport', 'WindowsZlib')) {
        Get-ChildItem -LiteralPath (Join-Path $loom "Sources/$module") -File -Recurse
    }
)
$hashes = foreach ($file in $files) {
    [ordered]@{
        path = [IO.Path]::GetRelativePath($loom, $file.FullName).Replace('\', '/')
        sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    }
}
$hashes | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath (Join-Path $reports 'compiler-source-hashes.json') -Encoding utf8

if ($PrepareOnly) {
    Write-Output "Recorded $($files.Count) pinned compiler source/resource files without copying or compiling production sources."
    return
}

$log = Join-Path $reports 'LoomCompiler-build.log'
if (Test-Path -LiteralPath $log) { throw 'Refusing to use an existing compiler log; move it before rerunning.' }
swift --version 2>&1 | Tee-Object -FilePath (Join-Path $reports 'compiler-swift-version.log')
if ($LASTEXITCODE -ne 0) { throw 'Swift version check failed.' }
$buildArguments = @('build', '--package-path', $loom, '--target', 'LoomCompiler', '--configuration', 'release')
if ($IsWindows) {
    $zlib = $env:LOOM_WINDOWS_ZLIB_ROOT
    if (-not $zlib) { throw 'LOOM_WINDOWS_ZLIB_ROOT must identify the prepared Windows zlib installation.' }
    foreach ($relative in @('include/zlib.h', 'include/zconf.h', 'lib/libzs.lib')) {
        if (-not (Test-Path -LiteralPath (Join-Path $zlib $relative) -PathType Leaf)) { throw "Missing Windows zlib input: $relative" }
    }
    $buildArguments += @('--build-system', 'native', '-Xcc', "-I$(Join-Path $zlib 'include')", '-Xlinker', "/LIBPATH:$(Join-Path $zlib 'lib')")
}
swift @buildArguments 2>&1 | Tee-Object -FilePath $log
$buildExitCode = $LASTEXITCODE
$resolution = Join-Path $loom 'Package.resolved'
if (Test-Path -LiteralPath $resolution) {
    Copy-Item -LiteralPath $resolution -Destination (Join-Path $reports 'compiler-Package.resolved')
}
$changes = @(git -C $loom status --porcelain 2>&1)
$statusExitCode = $LASTEXITCODE
@("Git status exit code: $statusExitCode") + $changes | Set-Content -LiteralPath (Join-Path $reports 'compiler-git-status.log') -Encoding utf8
$rootPlist = Join-Path $loom 'Info.plist'
if (Test-Path -LiteralPath $rootPlist -PathType Leaf) {
    Copy-Item -LiteralPath $rootPlist -Destination (Join-Path $reports 'compiler-root-Info.plist')
}
foreach ($entry in $hashes) {
    if ((Get-FileHash -LiteralPath (Join-Path $loom $entry.path) -Algorithm SHA256).Hash -ne $entry.sha256) { throw "Source changed during compiler build: $($entry.path)" }
}
if ($statusExitCode -ne 0 -or $changes.Count -gt 0) { throw 'Loom sources changed during the compiler build or Git status failed; see compiler-git-status.log.' }
$summary = @(
    '## Original LoomCompiler Windows build'
    ''
    "Loom revision: $revision"
    "Build exit code: $buildExitCode"
    "Pinned source/resource files: $($files.Count)."
    'This builds the original LoomCompiler target and production dependency graph, including LoomTiledImport and compiler documentation resources.'
    'Production sources and package dependencies are not copied, trimmed, or replaced.'
    'A successful build alone does not compile a Telegram screen, execute LayoutEngine, render a window, implement a sandbox, or produce the Telegram client.'
)
if ($env:GITHUB_STEP_SUMMARY) { $summary | Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Encoding utf8 }
$summary | Write-Output
if ($buildExitCode -ne 0) { throw "Original LoomCompiler build failed with exit code $buildExitCode; see LoomCompiler-build.log." }
