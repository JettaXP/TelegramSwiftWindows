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

Both selected packages are self-contained. Their CI checkout intentionally omits unrelated packages, media, and submodules. It does not build Loom or the Telegram app. The separate engine workflow below initializes Loom; Telegram-iOS remains at its original pin.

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

The separate `Windows Loom build probe` workflow initializes only `packages/Loom` at the committed gitlink and runs `swift build --target LoomCore --configuration release` on Windows. It uses the same Swift toolchain as the portable-package workflow. Its concurrency group and path filters are separate, so engine pushes do not cancel portable-package checks.

The baseline at upstream Loom revision `2bd5d6bfd3d170f2041bcc1e3e046d9d4307e6ed` failed in `LoomGame` with `no such module 'simd'`. The engine port lives in <https://github.com/JettaXP/LoomWindows>, branch `port/windows`. The submodule URL points to that fork, and its gitlink pins the engine changes. The official Loom repository is not modified.

`LoomSIMD` supplies only the Float-vector operations needed by `LoomGame` and `LoomCore` physics fields, using Swift's standard SIMD types. Windows imports that module; macOS keeps Apple's `simd` path and the original camera, navigation, platformer, and field algorithms. The cross product has axis, orientation, orthogonality, and zero-input tests plus an Apple oracle. This is not a complete replacement for the Apple SIMD library.

On Windows, `LoomCore` uses Foundation's `CGFloat`, `CGPoint`, `CGSize`, and `CGRect`. The small Windows-only `LoomGeometry` dependency supplies the affine value needed by `VectorContent.transform`: six coefficients, their initializer, the zero initializer, and identity. macOS still imports CoreGraphics. No vector decoding, geometry, layout, or runtime algorithm is changed by this adaptation. `LoomGeometry` is not an implementation of CoreGraphics drawing, paths, images, transform operations, or a renderer.

Run [52519070035](https://github.com/JettaXP/TelegramSwiftWindows/actions/runs/52519070035), at Telegram revision `fca43b685b0c5781921efcf8da32e417448fe1e9` and Loom revision `56e3b3044a012276a3241229b136b3650f5e9ca7`, produced 59 passing Windows XCTest cases, a nonempty report, and 17 matching source hashes. Its independent `LoomCore` build then failed at `Layout.swift` with `no such module 'Accelerate'`; the Windows job was not successful. The macOS job had not run when this result was checked.

`LoomLayoutMath` ports only the row-offset arithmetic used by `LayoutEngine` on Windows: the existing `0.25` threshold, estimate/spacing formula, exclusive prefix sum, subsequent list-base addition, and scalar offset shifts. The original measured-negative-zero correction and reflow control flow remain in `LayoutEngine`; macOS keeps the original Accelerate code. This is not a general Accelerate replacement or a performance claim.

Run [52521065176](https://github.com/JettaXP/TelegramSwiftWindows/actions/runs/52521065176), at Telegram revision `90c6b7da2db8b40638d5b223e2d08eddb6b3a3fd` and Loom revision `d26c3acf9226016e7c5008577a686d909e90e00b`, confirmed 66 passing Windows XCTest cases, a nonempty 8513-byte report, Swift `6.4.4`, and 19 matching source hashes allowing Git line-ending conversion. The independent original `LoomCore` build then failed at `PhysicsProperties.swift:2` with `no such module 'simd'`. Its Windows job failed; macOS was still queued when checked.

Run [52522305925](https://github.com/JettaXP/TelegramSwiftWindows/actions/runs/52522305925), at Telegram revision `edc314bd2d54520c9ea4380c70ec836fbc7d3050` and Loom revision `068e66d438e67d714c172ea3ceb795cea410b94f`, confirmed 67 Windows XCTest cases: vector math 7, affine values 4, row-offset math 7, core game 12, pathfinding 25, and navigation grid 12. Its 8614-byte xUnit report has no failures, errors, or skips. Both version logs identify Swift `6.4.4` targeting `x86_64-unknown-windows-msvc`; all 19 source hashes match the pinned Git blobs allowing CRLF conversion. The independent core build passed the previous missing-`simd` import and failed at `StandardLibrary.swift:2` with `no such module 'CommonCrypto'`. The Windows job failed; no runtime or renderer pass follows from these results.

The core adaptation uses the standard `Crypto` product from Swift Crypto revision `df01f95c89b1e93435419ed15ffd51c9d98293db` for SHA-256 on Windows only. The original CommonCrypto implementation, hexadecimal encoding, UUID version/variant bits, and input bounds remain unchanged on macOS. The dependency is absent from the Apple manifest branch; no new hashing algorithm or unsafe bridge is introduced.

Run [52524400174](https://github.com/JettaXP/TelegramSwiftWindows/actions/runs/52524400174), at Telegram revision `a1e0acee8c613f19105da0f7f6b50cdc349a7f7b` and Loom revision `8b28b28036ef0b5d670e83865a0d2c2da12c6003`, again confirmed all 67 Windows math/game cases, Swift `6.4.4` x64, and 19 matching pinned Git-blob hashes. Its xUnit report is 8613 bytes with no failures, errors, or skips. The compiler resolved Swift Crypto at the expected pin and compiled its `Crypto` target on x64. The original core then failed because Windows Foundation does not provide `DateComponentsFormatter`, `RelativeDateTimeFormatter`, or `MeasurementFormatter`. The eight runtime tests did not run; no successful core build is claimed. The macOS job was still queued when checked. The report SHA-256 is `919927aafe59aae09ebd6200c76aad198abda8f3272d8b4a359215ab0b33c60b`; the compiler-log SHA-256 is `8a5703f414b693b2f8475ecbde650afad2a1c31222aa379e304693c3c8f0f195`.

Run [52537931263](https://github.com/JettaXP/TelegramSwiftWindows/actions/runs/52537931263), at Telegram revision `b46298e1ad8bfc2a3d7e4f1677fd0d61e54f9b2f` and Loom revision `f05c5dceb76fc3b47a459060fbe883d785ab71f8`, produced the first successful independent Windows Release build of the original `LoomCore` target and a successful original-product runtime test step. All 19 game and 76 core source/test hashes match the pinned Git blobs allowing line-ending conversion. Three version logs identify Swift `6.4.4` and `x86_64-unknown-windows-msvc`. The 8614-byte game report contains 67 cases; the 2505-byte core report contains exactly eight runtime and seven formatting cases. Both reports have no failures, errors, or skips. Independent-build and test-package resolution files agree: Swift Crypto is at `df01f95c89b1e93435419ed15ffd51c9d98293db`; Swift ASN.1 is `1.8.1` at `298eca20ac3bff311aea140d21ee221f1cc04460`. The Windows job succeeded, but the macOS job was cancelled without running, so the overall workflow is not a cross-platform pass. The game-report SHA-256 is `d17734b8897ae45a7e4e6876f1b99ccf594d51a4977f7e422cdc8d0d706b2055`; the core-report SHA-256 is `005cbe5e2fbcc4af92bfe64d771e13f95d8c82f9a2457e0c70a911448098d2bd`; the independent core-build log SHA-256 is `8f9e26376fc34ac3f68a7a5a4b797fdc81b4245302512d9d6421fc0ea486a220`.

Run [52541737347](https://github.com/JettaXP/TelegramSwiftWindows/actions/runs/52541737347), at Telegram revision `e89c1b64f41ff421545f6bbc81c3fb2995ece408` and the same Loom revision `f05c5dceb76fc3b47a459060fbe883d785ab71f8`, again built the original `LoomCore` target successfully on Swift `6.4.4` Windows x64. Its 8616-byte game report contains all 67 cases without failures, errors, or skips; the 19 game and 76 core hashes match the pinned sources. Build dependency resolution retains the same Crypto and ASN.1 pins as the successful run above. The runtime test package was still compiling dependencies when the Windows job reached its limit. GitHub's check-run annotation states `The job has exceeded the maximum execution time of 25m0s`. The runtime step was cancelled without a completed build, test cases, runtime resolution artifact, or `LoomCore-tests.xml`. The later compiler step was skipped, so neither its log nor its 159-file inventory exists in that artifact. The macOS job was also cancelled without running. No new runtime or compiler pass is claimed. The game-report SHA-256 is `c677e60dd6cf2e294429730ce8814c0386b05648b319454995c0bce79d27eb98`; the independent core-build log SHA-256 is `a9bbb3a99dff69b787684f01969840ae6eda985ae5e7912158406362013136be`.

Windows profiler and runtime budget clocks use Dispatch uptime nanoseconds; the Apple path still calls `clock_gettime_nsec_np(CLOCK_UPTIME_RAW)`. The trace origin uses the same Windows uptime in seconds and keeps `CACurrentMediaTime()` on macOS. Windows now fails the existing untrusted-content platform gate closed until a real sandbox is implemented. This gate is not itself a sandbox or authorization to parse untrusted input in the app process. The successful Windows build and eight runtime cases above confirm the tested adapters, not the missing sandbox or complete engine correctness.

The formatter adaptation uses Windows Foundation's ICU-backed `Date.AnchoredRelativeFormatStyle` with the explicit reference date and Gregorian time zone, and `Duration.UnitsFormatStyle` with at most two abbreviated day/hour/minute/second units. File sizes keep the original decimal thresholds, petabyte ceiling, finite `Double` range, and at most one fractional digit. Windows uses locale-aware numeric formatting with Foundation's standard storage-unit symbols (`B`, `kB`, `MB`, `GB`, `TB`, `PB`), not localized measurement-unit words. Duration wording and rounding follow the Windows format style; cross-platform text and rounding identity is not established. The original Apple formatter bodies, caches, and older-system fallbacks remain unchanged. Newer formatting APIs exist only in the Windows compilation branch; the macOS 10.13 target is not raised. The seven formatting cases passed on Windows in the verified run above; the Apple regression job has not passed.

Before the Windows core build, `tools/loom-windows/Test-LoomGame.ps1` runs a Release regression subset. The normal Loom test graph pulls in Apple UI targets, so this harness creates a fresh temporary Swift package from byte-identical pinned sources. It includes all `LoomGame` sources, the portable SIMD, geometry, and layout-math targets, and the original `CoreTests`, `PathfindingTests`, and `NavGridTests`, plus `VectorMathTests`, `AffineTransformTests`, and `RowOffsetMathTests`. It records SHA-256 source hashes, requires a nonempty xUnit report with no failures or skips, and verifies that all six suites ran. It does not edit the copied code or replace the independent build of the original `LoomCore` target. The affine-value tests do not execute `VectorContent`. Layout-math tests cover arithmetic, not `LayoutEngine` refill/reflow integration, measured-zero correction, invalidation, or the runtime. Tiled-import/Compression tests and the full `LoomTests`/`LoomUITests` suites are outside this subset.

The harness uses SwiftPM's XCTest parallel runner with one worker. In SwiftPM `6.4.4`, that runner generates the XCTest xUnit report; the sequential runner can finish the tests without writing it. One worker keeps test execution serial. Swift Testing is disabled because this subset contains only XCTest cases; its empty report is not evidence that these tests ran. Missing or empty XCTest reports still fail the check.

`tools/loom-windows/Test-LoomCore.ps1` adds a separate runtime check after a successful independent Windows core build. Its temporary test package depends on the original pinned `LoomCore` library product and its production dependency graph; it does not copy, trim, or replace runtime sources. Only test sources are copied byte-for-byte. It records production/test source hashes and any resolved external dependency pins, and requires exactly eight non-skipped `RuntimePortabilityTests` plus seven `FormattingPortabilityTests` in a nonempty `LoomCore-tests.xml`. The runtime tests cover original handler/state/element updates, exact SHA-256 and UUID results, invalid and oversized inputs, profiler timing, trace-clock origin, physics-field execution, and the platform trust gate. The formatting tests cover five locales, time-zone propagation, past/future references, duration boundaries, original file-size thresholds and fractional precision, values beyond `Int64.max`, invalid/nonfinite inputs, and concurrent calls. Apple formatting results are checked against the original platform APIs; Windows results are checked against its declared format styles and storage symbols, not claimed text-identical to Apple. Before the independent Windows build, a prepare-only run records the pinned production/test inventory even if compilation fails; that build also saves `build-Package.resolved` when present. The macOS job also runs this product check. All fifteen cases passed in the verified Windows run above. This check does not run the compiler, `LayoutEngine`, renderer, native controls, full engine suites, Telegram integration, or the missing sandbox implementation.

After a successful independent core build, `tools/loom-windows/Build-LoomCompiler.ps1` attempts the original `LoomCompiler` target in Release with its full production dependency graph, including `LoomTiledImport` and compiler documentation resources. It checks the clean gitlink, records 159 source/resource hashes before compilation, verifies that sources remain unchanged, and saves the compiler log and actual dependency resolution even after a compiler failure. No production sources or dependencies are removed or substituted. Its `-PrepareOnly` option records the same inventory without requiring a local Swift installation. The compiler step now runs before the runtime product check, so a long test-package dependency build cannot consume its entire budget before the compiler starts. Both steps retain their independent successful-core-build condition; a compiler failure does not make the runtime check optional or successful. The Windows job limit is 40 minutes; the macOS job remains independent and retains its 25-minute limit. The source, dependency, and xUnit gates are unchanged. This revised order and compiler build are pending remote execution; no screen-compilation, compiler-test, or layout-integration pass is claimed.

A separate `macos-15` job runs the same subset with the runner's Swift toolchain. On macOS, math tests also compare the portable functions with Apple's SIMD implementation, and affine-value tests compare coefficients, signed zeros, zero initialization, and identity with CoreGraphics. Row-offset tests compare arithmetic with Accelerate's array APIs, gated to macOS 10.15 or newer; the production Apple path still uses the original older APIs. A queued or cancelled job is not a successful regression check. This job does not establish macOS 10.13 deployment support or renderer compatibility.

Compilation failures remain failures and identify the next platform dependency to port. The core build still runs if the game tests fail, provided source checkout and toolchain setup succeeded. The `loom-core-windows-x64` and `loom-game-macos` artifacts contain the source revision, source hashes, Swift version, and available logs/xUnit reports. Neither artifact is a Telegram executable. This workflow does not build `LoomUI`, render screens, or exercise a native window.

With an existing Swift toolchain and PowerShell 7, run the subset with:

```powershell
./tools/loom-windows/Test-LoomGame.ps1
./tools/loom-windows/Test-LoomCore.ps1
```

The harness requires a clean Loom checkout matching the committed gitlink. SwiftPM's generated root `Package.resolved` is ignored by Git and saved separately in CI artifacts; it is not treated as a production-source edit. Reports go to `.build/windows-loom/`; an existing xUnit file must be moved before a new run to prevent stale results.

## Not yet ported

There is no Windows Telegram app executable yet. AppKit, Core Animation rendering, native text controls, XPC services and sandboxing, networking and storage dependencies, and application integration still need Windows implementations or adaptations. Original Swift logic and Loom screen documents remain the source of truth; screens must not be recreated in an unrelated UI framework.

The approved Liquid Glass work remains separate in the local `LiquidGlassLab` project. It is not included in this fork or presented as a working Swift integration.

The next milestone is a verified Windows build of the original compiler, followed by original `.loom` screen compilation and `LayoutEngine` integration before a native rendering/host boundary for the existing documents. The limited runtime build and fifteen cases above are not a working client. Untrusted media and document parsing must remain isolated; the absence of XPC on Windows is not permission to parse untrusted content inside the app process.

## Reversibility

The port uses separate branches and additive CI tooling. Loom's fork URL and gitlink are changed intentionally; other submodule pins and original application entry points are unchanged. Engine changes are committed inside the submodule, not copied over the engine or substituted with a new implementation. macOS retains its original framework paths. Reverting the Windows commits restores the original source and submodule layout without changing user data.
