# Operator shared session candidate verification

Status: **candidate validated on Linux x86_64 and development Thor aarch64;
full issue remains DOING, formal release NOT APPROVED**.

This report and `sdk-session-manifest.json` describe the **pre-rename**
`35ee318` artifacts. Later `operator-xr` naming validation is recorded separately
below; earlier aarch64 results must not be attributed to a renamed binary.

## Provenance

- Integration baseline: `005b4ce864bcecb35e93604c8222ae2b084d2b8e` (ubuntu main).
- Implementation: `1d432a723feeb15af728a9795902a88360a48101`.
- Candidate source pin: `35ee3189cf6f68f524e739177728d6ce2ff5aaae` (preserves
  legacy positional BridgeStats construction; Rust/C++ trees unchanged).
- Worktree: ubuntu `/home/duino/ws/operator/.conductor/worktrees/632022`;
  branch `632022`. Main remains at the integration baseline. No push/tag,
  version bump, registry upload, or modification to other worktrees.
- Version string remains development snapshot `1.0.0`; it is not proof of a
  released version. Artifact manifest explicitly sets `publishable: false`.
- Protocol/spec and all candidate artifact SHA-256 values are in `manifest.json`.
  `source-files.json` records every source file (symlinks hash their link text).
  The development Thor source tree was compared byte-for-byte against it and
  reported `SOURCE_MATCH_PASS` for the candidate pin.

## Delivered public SDK

One `operator::XrSession` core owns startup, runtime, state, events, streams and
media. Python is a thin binding; C/C++ uses the same core. Rust consumers use
`operator::{XrSession, BridgeConfig, VideoFeedConfig, XrStateFrame,
FrameSnapshot, SessionStats, InputEvent, BlueprintEventEnvelope, MediaFrame}`.
No Python runtime or consumer-managed bridge/watch/socket plumbing is needed.

All three expose lifecycle, atomic frames, diagnostics, Blueprint, independent
controller edges, capture status/control, video configuration and media up/down.
Frame cursors, connection/run generations, bounded queue loss diagnostics and
C ownership rules are documented in `claw/architecture/sdk-session.md`.
C++ returns owned complete JSON frames and diagnostic/schema documents; media
payloads and configuration fields have typed wrappers. Unknown/older peer
capabilities are observable; no unconditional exactly-once event claim is made.

The extraction also fixed a handshake/connected-state race, stopped the mDNS
OS thread on close/rollback, and explicitly killed/reaped owned video source
processes. Release panic strategy is unwind so C ABI panics can become errors.

## Results

| Level / command | Actual result |
|---|---|
| `scripts/version.py check` | PASS, 1.0.0 consistent |
| `scripts/generate_blueprint_docs.py --check` | PASS; generated event-delivery reference updated |
| `cicd/validate_xr_features.py` | PASS, 12 features / 3 quick-entry modes / 2 build profiles / 7 presets |
| `cicd/validate_xr_test_manifests.py` | PASS, 12 manifests / 84 cases |
| `cicd/03_godot_mujoco_static.sh` | NOT PASS: required candidate Quest APK is absent |
| `git diff --check` | PASS |
| x86_64 `cargo test --workspace --locked` | 293 passed, 2 ignored |
| x86_64 `cargo build --release --locked`, public examples | PASS |
| Full Python host suite, excluding device markers | 382 passed, 32 skipped, 2 deselected, 266 subtests passed; then positional-compatibility regression included in final common run below |
| Final x86_64 common wire suite + model tests | 87 passed, 18 subtests passed |
| x86_64 CMake/CTest | 3/3 PASS, including generated Blueprint examples and concurrent-close RAII test |
| Independent Cargo git consumer pinned to candidate SHA | PASS: clone over isolated git transport, build, run start/close, rebuild with `--locked`; internal monorepo dependencies resolved |
| x86_64 installed/relocated CMake package | PASS: independent `find_package(Operator 1 CONFIG REQUIRED)` consumer linked and ran |
| x86_64 wheel fresh-venv install | PASS: import, start/close, positional compatibility |
| Development Thor `.237` native Rust release examples and C ABI | PASS, aarch64, rustc 1.98.1 |
| Development Thor `cargo test -p operator -p operator-c --locked` | 26 passed, 0 ignored |
| Development Thor CMake/CTest | 3/3 PASS; separately installed-package consumer linked and ran |
| Development Thor final common wire suite + model tests | 87 passed, 18 subtests passed |
| Development Thor aarch64 wheel fresh-venv install | PASS: import, start/close, positional compatibility |
| Headset / robot end-to-end | NOT RUN; no connected ADB device on ubuntu or macmini, robot `.64` SSH returned No route to host |
| Same-baseline APK / formal QA gate | NOT RUN / NOT SATISFIED; no complete PASS QA artifact |

The common suite uses the **same host-side wire peers** for Python, the Rust
public SDK driver and the C++ public SDK driver. It covers field/validity/unit
preservation, invalid inputs/timeouts, startup conflicts and rollback, repeated
start/close, wakeups, reconnect/replacement, host cursors, busy-control-loop
short presses, overflow, Blueprint deduplication, capture negotiation and old
peer unsupported behavior. Actual loopback media tests check binary payloads
and timestamps in both directions; actual loopback video tests check relayed
NAL bytes and source-process cleanup. These synthetic wire peers do **not**
stand in for a headset, decoder, camera, or robot device test.

Ignored Rust tests require an external LeRobot/placo/plugin environment and
external RTSP server. Python skips require the external retargeting solver or
OpenCV; physical-device tests were explicitly excluded, not marked PASS.

## Build environment and reproducibility

Ubuntu used rustc 1.97.1; development Thor used rustc 1.98.1. Thor's existing
Cargo configuration is offline and pointed at a different dependency snapshot
(serde 1.0.229 instead of locked 1.0.228). The task used an isolated Cargo home
and an exact `cargo vendor --locked` archive, preserving Cargo.lock and the
machine's global settings. Python build/test wheels were transferred from
ubuntu because Thor could not reach the registry. No source/toolchain was
copied to the robot.

Thor's wall clock lagged archive timestamps; task-local source mtimes were
normalized without altering contents, and CMake/CTest was rerun cleanly.
This is not device clock synchronization validation.

Both Python wheels are native `linux_x86_64` / `linux_aarch64`, abi3-py39
candidate builds. They are not manylinux portability-certified releases.
The aarch64 standalone Rust binary dynamically needs only system libgcc_s,
libm, libc and the ELF loader (`ldd` recorded in logs); no Python or Operator
shared library is required. The robot itself remains unreachable, so its
loader/OS compatibility has not been verified by execution there.

## Artifacts and installation

The delivery archive contains:

- source tarball pinned to the candidate, exact Cargo vendor archive;
- Linux x86_64 and aarch64 standalone Rust session examples;
- Linux x86_64 and aarch64 C/C++ headers, static library, installed CMake package;
- Linux x86_64 and aarch64 Python wheels;
- source-file hashes, protocol/spec/artifact manifest and verification logs.

Extract the appropriate C++ tarball into an SDK prefix, then use that prefix in
CMAKE_PREFIX_PATH. The consumer in `cpp/liboperator/examples/` demonstrates
`find_package(Operator 1 CONFIG REQUIRED)` and `operator::operator` without
access to the Rust tree. Install the matching wheel with `pip install <wheel>`.
`operator-session-linux-aarch64` is a five-second session smoke executable,
not a robot controller. It opens the default SDK ports and exits cleanly;
reserve those ports before running it alongside another host service.

The intended formal Rust dependency once the commit is published is:

```toml
operator = { git = "https://github.com/lovemoon-ai/operator.git", rev = "35ee3189cf6f68f524e739177728d6ce2ff5aaae" }
```

**That upstream commit is not published yet.** The isolated git-consumer test
proves Cargo consumption, not GitHub availability. The source archive allows
candidate review/build now; no developer-machine absolute path is proposed as
a formal dependency. Commit the consumer Cargo.lock for reproducible resolution.

## Remaining release gate

M0 and the candidate software/host-platform work are delivered. This does not
complete the issue's M2 formal acceptance. A real QA run must supply the required
headset/robot coverage and complete same-version PASS report before the release
SOP permits release commits/tags, release APK builds, pushes or publication.
Do not create a fake QA artifact from this host-only report. Obtain physical
headset and robot access, perform the real QA process, then synchronize the
candidate ancestry upstream and publish a single immutable baseline manifest
including APKs and official artifact locations. Offline apex/l20-yy source
inventories also remain unverified; no universal absence claim was made.
