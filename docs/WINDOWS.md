# Windows Swift port

This fork ports the original Telegram for macOS sources to native Windows. It is not a replacement client written from scratch, a browser wrapper, or a virtual machine.

## Source and branches

- Upstream: <https://github.com/TelegramMessenger/telegram-macos>
- Initial upstream revision: `46a3378ec05122a2adddd6ba32e0419f6c770a26`
- Windows work: `port/windows`
- `master` remains the original upstream branch.

The original GPL-2.0 license and upstream notices remain in place. This is an unofficial port, not an official Telegram Windows release.

## Current build boundary

The `Windows Swift port` GitHub Actions workflow builds and tests these existing packages in Release:

- `ChatActivityGeometry`: typing dots, recording arcs, sticker-selection geometry, and upload animation geometry. The geometry and animation formulas are unchanged. CoreGraphics is imported only when the platform provides it; Windows uses Foundation's geometry types.
- `ChatHistoryPosition`: history positioning, change classification, motion planning, and the existing simulation and regression suites. Core Animation's control-point comparison stays enabled on macOS. The other curve tests run on both platforms.

Windows CI uses the `windows-2022` x64 runner, which already has MSVC and the Windows SDK, and installs the official Swift `6.4.4` toolchain on that runner. A separate `macos-15` job tests the same packages with the runner's Swift toolchain. This macOS job is not proof of deployment compatibility with macOS 10.13.

Both selected packages are self-contained. Their CI checkout intentionally omits unrelated packages, media, and submodules. It does not build Loom or the Telegram app. The existing Loom and Telegram-iOS gitlinks are unchanged; initialize their pinned sources before work that builds those components.

## Run and inspect CI

1. Open this fork's **Actions** tab and choose **Windows Swift port**.
2. Push a change to the selected packages, workflow, or `tools/windows` on `port/windows`, or choose **Run workflow**.
3. Check both platform jobs. A successful job means the listed packages compiled and their tests passed, not that the complete Telegram client was ported.
4. Download `swift-port-windows-x64` or `swift-port-macos` from the run's artifacts. They contain build logs and xUnit test reports, not an installable Telegram executable. Artifacts are retained for 14 days.

No personal token is required in the workflow or repository secrets. Checkout uses the read-only GitHub Actions token without persisting Git credentials. The local token used to create and push this fork must not be committed or copied into CI.

With an existing Swift toolchain and PowerShell 7, the same checks can be run from the repository root:

```powershell
./tools/windows/Test-PortablePackages.ps1
```

Reports are written under `.build/windows-port/`, which is ignored by Git. A failed build, failed test, or empty test report fails the check.

## Loom build probe

The separate `Windows Loom build probe` workflow initializes only `packages/Loom` at the committed gitlink and runs `swift build --target LoomCore --configuration release` on Windows. It uses the same Swift toolchain as the portable-package workflow. Its concurrency group is separate, so starting the probe does not cancel the pending macOS verification.

This is a baseline build of the original engine, not a claim that Loom already supports Windows. Compilation failures remain failures and identify platform dependencies to port. The `loom-core-windows-x64` artifact contains the exact source revision, Swift version, and compiler log. The probe does not run engine tests, build `LoomUI`, render screens, or produce a Telegram executable.

## Not yet ported

There is no Windows Telegram app executable yet. AppKit, Core Animation rendering, native text controls, XPC services and sandboxing, networking and storage dependencies, and application integration still need Windows implementations or adaptations. Original Swift logic and Loom screen documents remain the source of truth; screens must not be recreated in an unrelated UI framework.

The approved Liquid Glass work remains separate in the local `LiquidGlassLab` project. It is not included in this fork or presented as a working Swift integration.

The next milestone is a verified Windows build of the pinned Loom runtime and a native rendering/host boundary for the existing documents. Untrusted media and document parsing must remain isolated; the absence of XPC on Windows is not permission to parse untrusted content inside the app process.

## Reversibility

The port uses a separate branch and additive CI tooling. No submodule revisions or original application entry points are changed. The first geometry adaptation only gates a platform import, and macOS retains its original framework path. Reverting the Windows commits restores the original source and build layout without changing user data.
