# Shared session SDK

## Current input/clock candidate

Branch `bc58ca` starts at ubuntu main
`f09c4ee710474ae098d21ffb2627c559a14eb2fe`. Its input-context and host-age
contract is [sdk-session-input-clock.md](sdk-session-input-clock.md), with the
current device limitations in [sdk-session-device-contract.md](sdk-session-device-contract.md).
The older pins/artifacts below remain historical evidence and do not contain
these additions. See the verification report and candidate manifest for the new
immutable source pin; no public installation or device certification is implied.

## Original integration and release baseline (2026-10-01)

The integration baseline is ubuntu main
`005b4ce864bcecb35e93604c8222ae2b084d2b8e`. Branch `632022` starts there.
After `git fetch --all --prune`, origin/main is
`f955dbd92ea771eb3ef067e0beb0d0607ed342a6`; `rev-list --left-right --count
origin/main...HEAD` is `0 35`. The local 1.0.0 is a development snapshot,
not evidence of a release. Preserve the 35 commits; review/merge the candidate
on this baseline and publish the complete ancestry when QA permits upstream
synchronization. Do not reset to the older remote layout or reuse a published tag.

Searches of all fetched/local refs on ubuntu and macmini found no public Rust
`XrSession` or session C ABI. macmini main is
`450a5b9e388f226f5f137abd21c05755929c6076`. Conductor's other registered Operator
projects on apex and l20-yy are offline (`daemon not connected`); their
unpublished code cannot be ruled out. Online daemon inventory: ubuntu, macmini,
ruofo, h20. Message-history search corroborates the consumer's missing-SDK report.

Direct registry queries on this date:

- <https://pypi.org/pypi/operator-xr/json>: latest 0.2.0, no 1.x versions.
- <https://crates.io/api/v1/crates/operator>: 0.6.6 belongs to
  <https://github.com/mkantor/operator>, an unrelated web server. Never recommend
  `operator = "1"` from crates.io. Use an immutable Operator git revision once
  it is accessible upstream; the public SDK package is now named `operator-xr`.
- <https://api.github.com/repos/lovemoon-ai/operator/releases>: v0.1.3, v0.1.2,
  v0.1.1, quest-v0.1.0-20260608-145910; no 1.x release.
- `git ls-remote --tags origin 'refs/tags/v1*'`: empty.

At M0 there is **no formally installable Rust 1.x session SDK**. Earliest useful
consumer delivery is a compiled, loopback-tested immutable candidate commit.
Formal release additionally requires same-baseline Linux x86_64/aarch64 Rust,
Python wheels, installed C/C++ package, APKs, protocol/spec hashes and the
complete PASS QA artifact required by `claw/sop/release.md`. No QA artifacts or
ADB device were present at initial inspection. Development commits are not
release commits; no version bump, tag or release publication is implied.

## Implementation sequence

1. Extract the existing Python-native runtime into `operator-xr`; dependencies flow
   Python/C -> operator-xr -> xr-bridge -> teleop-protocol. xr-bridge does not depend
   on operator-xr, so this introduces no cycle. Keep existing Python defaults.
2. Expose synchronous Rust lifecycle, atomic frames, diagnostics, Blueprint,
   capture and media. Extract controller edges at wire ingress before watch
   replacement. Add bounded queues, explicit loss diagnostics and generations.
3. Thin Python bindings and C ABI/C++ RAII use that core. Installable CMake
   packaging and standalone Rust consumer validate actual consumption.
4. Run shared wire/loopback conformance plus existing suites; record host build,
   aarch64 and physical-device coverage separately. Keep the full issue doing
   until M2 and the formal QA/release gate are satisfied.

## Public surface and semantics

`operator_xr::{XrSession, BridgeConfig, VideoFeedConfig, XrStateFrame,
FrameSnapshot, SessionStats, InputEvent, BlueprintEventEnvelope, MediaFrame}`
is the Rust entry point. `operator_xr::xr_state` and `operator_xr::streams` expose
nested public models. Consumers need no Python, watch channel, bridge server,
or protocol framing. Python retains `operator_xr.XrSession`, `BridgeConfig`, `VideoFeedConfig` and existing capture helpers.
C++ includes `<operator/operator.hpp>` and uses `operator_sdk::XrSession`.
Its `XrFrame` owns the complete frame JSON; capture, Blueprint and diagnostic
JSON follow the same schemas, with no compulsory third-party C++ JSON library.

- `start()` synchronously reports readiness only after all network resources
  have been acquired. Bind failure rolls back before returning an error. Start
  on a running object and close on a stopped object are idempotent. Restart is
  supported; configuration is immutable, Blueprint definition/state survives.
  Start/close serialize. Close joins the worker/runtime, kills and reaps its
  video source children, stops discovery, releases sockets and wakes readers.
  No user callbacks run inside network tasks. Unexpected worker failure sets
  `last_error` and wakes readers.
  Startup retains the worker and shutdown sender locally until readiness;
  rollback signals and joins those same owned handles. Blueprint ingress events
  use the observer queue before latest-state replacement (the unused legacy
  event receiver is not another delivery path).
  TCP framing uses non-vectored socket writes so a disconnected peer returns an
  I/O error even when a C/C++ host retains the default SIGPIPE disposition. The
  SDK does not change the host's signal handlers or thread signal masks.
- Rust is a blocking API usable independently of any caller runtime; use the
  caller's blocking executor for long waits in async code. Python releases the
  GIL for start/close/waits/media, and exposes async frame waits via to_thread.
  Rust timeouts are `Option<Duration>`; Python uses seconds (`None` infinite);
  C/C++ uses milliseconds (`-1` infinite). Zero polls. Other negative, NaN,
  infinity, and unrepresentable timeouts are invalid. A timeout, no frame, or
  closed empty queue returns None/optional-empty/OPERATOR_EMPTY, not an error.
- `latest` retains the last complete received frame across disconnect/close
  for inspection; restart clears it. Check connection state before acting.
  Missing or invalid sub-samples are not filled from earlier frames. Position
  is metres; velocity metres/s, angular velocity rad/s, rotation `[x,y,z,w]`.
  `coordinate_space` is carried verbatim (`openxr_stage` default, headset may
  report `godot_world`); no coordinate conversion is implied. Device frame and
  sub-sample timestamps retain the headset monotonic clock, not host wall time.
- Legacy `wait_next(after_frame_id)` uses headset-ID **inequality**, preserving
  Python behavior including wrap/reset. ID 0 or an identical ID after reconnect
  is ambiguous. New consumers should use `wait_snapshot(after_sequence)`:
  host `receive_sequence` increases for each receipt across object restarts;
  `generation` increases on start, `connection_generation` on accepted Hello.
  Snapshot metadata belongs to its frame. A retained old-connection snapshot is
  marked disconnected even after another peer handshakes. Receive timestamp is
  nanoseconds since this run's host monotonic origin; never subtract it from a
  headset timestamp. A disconnected wait can continue through reconnect; close
  ends the wait. `stats` is a diagnostic snapshot, not a frame synchronization
  barrier. An input poll waiter from an older generation returns empty after
  restart and cannot consume a new-run edge. Observational snapshot waits may
  return a new-run snapshot; use its generation to distinguish runs.
- Ingress extracts controller `_click`, `_button`, `_touch` actions at threshold
  0.5 before publishing latest. First observed true emits press; missing input
  preserves its last known comparison level without inventing a release or
  replaying press. Count/byte baseline overflow is observable and suppresses
  inference until a new connection; see the input/clock contract. Events order by
  received frame, left before right, then lexical action name. Input queue is
  256 edges. Each edge carries immutable same-wire left/right `context`, input
  presence, batch index/count and cumulative drops at dequeue. Overflow evicts
  whole remaining frame groups; a frame with over 256 edges is wholly dropped.
  Disconnect/reconnect flushes pending input edges and counts them as drops;
  restart clears queues/counters. Consumers must assemble all indices before
  making chord decisions; concurrently polled/evicted partial groups are
  detectable. See the input/clock contract. It is independent of
  latest and Blueprint. Received frame IDs are not deduplicated; unchanged
  input values do not create edges. Network-lost samples cannot be recovered.
- Blueprint has a separate 256-entry queue, drop-oldest with
  `blueprint_events_dropped`. Non-increasing wire sequence numbers are rejected
  per connection and active Blueprint id/revision; duplicates/out-of-order
  counts appear in `blueprint_events_duplicates`. Replacing/clearing the
  Blueprint clears the queue and dedup baseline. Reconnect resets dedup but
  does not request replay; previously queued items remain consumable. Restart
  clears queues/counters. Use `poll_blueprint_event_envelope` for per-item run,
  connection and receive-time metadata. It consumes the same queue as the legacy
  Blueprint poll, not a copy. There is no unconditional exactly-once guarantee.
- Capture controls validate payloads and declared names before enqueue. Old
  peers report declared streams/tasks denied/unsupported; sending controls
  returns Unsupported. Unknown capture stream support is negotiated by the
  peer, never assumed from product version alone. Video source startup success
  means listeners are ready; a source executable/RTSP failure can still happen
  later. Source retries follow the existing bridge behavior.
- Media uses session-owned OLCP sockets and negotiated tokens. Rust/C++/Python
  `MediaFrame` owns bytes; no caller hand-builds sockets or framing. Upstream
  queue shedding and stats use the existing bridge media policy. Downstream
  send can block under backpressure and wakes on close/disconnect. Media clocks
  retain headset `godot_ticks_ns`. No peer means send error, never replay.

## Capability matrix (candidate, not a release certification)

| Capability | Rust | Python | C/C++ | Peer negotiation / failure |
|---|---|---|---|---|
| Lifecycle, atomic XR frames, host cursor, stats | supported | supported | supported (owned JSON) | Hello requires xr_state_v1; reject older peer with last_error |
| Controller edges + same-wire input context + complete-group detection | supported | supported | supported (owned JSON) | preserves both analog/digital maps, timestamps/presence; bounded loss |
| Atomic snapshot now/age + cached receipt aging | supported | supported | supported | private monotonic domain per start; foreign/restarted domain rejected; retained after close |
| Blueprint definition/state/events | supported | supported | supported | blueprint_v1; stats.blueprint_supported; spec hash diagnostic |
| Capture declaration/status/control | supported | supported | supported (JSON) | capture_streams_v1; unsupported status/error for old peers |
| Media up/down | supported | supported | supported | declared capture + peer capability + per-connection auth token |
| H264/HEVC video source, TCP/UDP/auto config | supported | supported | supported | existing feed descriptor; configured transport, no blanket codec/device claim |
| Python offline replay/IK/service plugins | not ported | existing | not ported | outside shared session scope |
| Linux x86_64 | host validation | host validation | host validation | see verification report for exact build and test results |
| Linux aarch64 / development Thor | native build + loopback validated | wheel + loopback validated | native link + loopback validated | see verification report; physical headset/robot acceptance remains open |
| Quest/Pico + robot Thor end-to-end | not certified | not certified | not certified | requires physical devices and same-baseline APK |
| Other platforms | unverified | existing platform support unchanged | unverified | not part of this candidate's validated platform matrix |

Blueprint publication before a peer connects is allowed and persists for future
capable peers, preserving existing Python consumers. A peer lacking Blueprint
support is visible via `blueprint_supported=false`; publication is host state,
not an acknowledgement that the headset rendered it.

## C ownership and errors

C handles allow concurrent reads, polls, sends and close; lifecycle operations
serialize. `operator_session_free` (C++ destructor/move assignment) requires
exclusive handle ownership and no in-flight calls. Free closes automatically.
Every output/error buffer must start empty and must be distinct. Release owned
bytes exactly once with `operator_bytes_free`; no trailing NUL is implied.
Media payload uses the same allocator/free. Returned buffers survive handle
close/free; inputs are borrowed for the duration of the call. Null handles and
invalid arguments return errors; arbitrary dangling pointers are caller bugs.
No callbacks/reentrancy contract is needed. Panics are caught at the ABI;
release builds use unwind so they cannot unwind into C. Allocation failure or
undefined caller memory is outside the recoverable-error contract.

C status: 0 OK, 1 EMPTY, -1 INVALID, -2 RUNTIME, -3 UNSUPPORTED, -4 QUEUE_FULL.
C++ throws SessionError with the same `code()` and copied message. Python keeps
ValueError for invalid input and RuntimeError for runtime/unsupported/full queue.
Rust returns SessionError variants. These are language-appropriate representations
of the same failure; existing Python exception classes have not changed.

## Distribution names and compatibility

All three SDK distributions use **operator-xr**. Python imports `operator_xr`;
Rust imports `operator_xr` from the Cargo package `operator-xr`. The C ABI build
package is `operator-xr-c`, producing `liboperator_xr.a` / `liboperator_xr.so`.
C++ uses `find_package(OperatorXR 1 CONFIG REQUIRED)` and links
`OperatorXR::operator_xr`. Source directories retain their existing paths.

The C++ namespace `operator_sdk`, `<operator/operator.hpp>` headers and
`operator_*` C ABI symbols stay compatible. `find_package(Operator)` and
`operator::operator` remain compatibility entry points to the same installed
library. `LIBOPERATOR_LIBRARY` / `LIBOPERATOR_BUILD_TESTS` remain accepted as
legacy build arguments; new builds use `OPERATOR_XR_LIBRARY` /
`OPERATOR_XR_BUILD_TESTS`. Direct `-loperator` users must relink with
`-loperator_xr`; previously linked shared-library binaries still need their
original `liboperator.so`. No wire schema/capability string, runtime default,
Python CLI command, or version number changes with this package rename.

Rust consumers that need to retain `operator::XrSession` can use a Cargo alias:

```toml
operator = { package = "operator-xr", git = "https://github.com/lovemoon-ai/operator.git", rev = "SOURCE_COMMIT" }
```

Use a commit containing the rename; the earlier `35ee318` archive still has the
old package names. On 2026-10-01, crates.io `operator-xr` and `operator_xr`
queries returned 404, as did exact `operator` / `operator-xr` recipe queries in
vcpkg and Conan Center. This is an availability observation, not a reservation
or publication. crates.io `operator` belongs to an unrelated project. A future
crates.io release must also package/version the internal dependency graph;
renaming the facade alone does not make path-only dependencies publishable.

## Build, install and pin

Use an immutable **source commit containing the naming migration**, not the
checkout's version string or the earlier pre-rename artifact pin. The migration pin is `525108070c3a68e5c91e5b2d639f29b738528cdf`; see the
[renamed artifact manifest](sdk-session-operator-xr-manifest.json). There is currently no published 1.x registry package.
After upstream synchronization makes that commit fetchable, the intended Cargo
entry is (replace the marker with the exact 40-character manifest commit):

```toml
[dependencies]
operator-xr = { git = "https://github.com/lovemoon-ai/operator.git", rev = "SOURCE_COMMIT" }
```

The monorepo internal path dependencies are resolved by Cargo's git checkout;
consumers should not list xr-bridge or teleop-protocol dependencies. Until the
commit is published, use the supplied Git bundle/source artifact to review/build
the candidate; the GitHub URL above is not yet an available install promise.
`rust/crates/operator/examples/session.rs` is the minimal real Rust consumer.
Run `cargo run --locked -p operator-xr --example session` in the source's rust/
for a five-second session smoke (requires no Python).

Build the C library with `cargo build --locked --release -p operator-xr-c`, then:

```sh
cmake -S cpp/liboperator -B build/operator \
  -DOPERATOR_XR_LIBRARY="$PWD/rust/target/release/liboperator_xr.a" \
  -DCMAKE_INSTALL_PREFIX="$PWD/operator-sdk"
cmake --build build/operator
cmake --install build/operator
```

The installed directory can be moved/copied as a unit. Consumers use
`find_package(OperatorXR 1 CONFIG REQUIRED)` and link `OperatorXR::operator_xr`, setting
CMAKE_PREFIX_PATH to the extracted SDK prefix. They need no Rust source tree.
`cpp/liboperator/examples/` is a standalone installed-package consumer.
Python candidate wheels install using `pip install <wheel-file>`; keep candidate
wheels separate from PyPI release artifacts. Existing minimal example:
`python/examples/read_xr.py` (see examples directory for available samples).

On development Thor, build the same source commit natively; copy only the
resulting executable (and any non-system shared dependencies shown by ldd) to
the robot. Never copy the source, Cargo toolchain or Python to the robot as a
runtime requirement. This SDK does not issue robot actuation commands itself.

`tests/sdk/test_conformance.py` runs the same host wire peers against Python,
Rust-public-API and C++-public-API drivers. It explicitly supplies synthetic
wire data and is not evidence of physical headset/decoder/robot coverage.
Release installation, upstream/tag publication and APK builds remain governed
by `claw/sop/release.md`; missing device results must not be upgraded to PASS.


The earlier delivered artifact source pin is
`35ee3189cf6f68f524e739177728d6ce2ff5aaae`; those archives predate the package
rename. See the [verification report](sdk-session-verification.md) for separately
scoped results. The [earlier artifact manifest](sdk-session-manifest.json) still
identifies those exact immutable files and must not be used as a renamed SDK pin.
