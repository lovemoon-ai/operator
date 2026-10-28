# Operator SDK review revision verification

Implementation/source pin: **b971ba224a44a7beb58b0e425254f8c0425186b7**.
Branch bc58ca, based on ubuntu main **f09c4ee710474ae098d21ffb2627c559a14eb2fe**;
parent b5bf17d007bf328e89562dff50d34a8ed8692e36 records the original candidate.
This source commit fixes review findings in ff3a477e762c313e4464e4f305ffee73c05e4d08.
A subsequent report/manifest-only commit is not an artifact source pin.
Package operator-xr / import operator_xr; one public Rust session core, Python
thin binding and C ABI/C++ JSON facade. VERSION 1.0.0 and wire schema are unchanged.

## R1–R10 dispositions

| Finding | Disposition | Concrete change and regression evidence |
|---|---|---|
| R1 | FIXED | Wire ControllerInput restored byte-for-byte to f09c4ee (SHA256 69b533555ccad1a769326d63f28357a37bd60674eca3a778c8e7995a34b45f48). SDK ingress uses a small IgnoredAny presence probe over the same raw JSON, outside wire structs; metadata-aware observer retains [left,right]. Event context_input_present remains; snapshot input_present is Option/None/null when legacy unknown, Some(pair)/tuple/array for received wire membership. Missing false, explicit input={} true. Typed Rust snapshot/event Serde roundtrips, three-language latest/wait snapshot and event JSON/models, input:null rejection and old ControllerInput literal all tested. Canonical wire values still have default input; retain the SDK presence envelope rather than infer raw membership from that default. |
| R2 | FIXED | Same-connection missing controller/input/key is unknown and preserves last known level. Same true recovery cannot replay press; observed false releases, then true presses. Retained baseline capped at 1024 entries/64KiB UTF-8 key bytes. Exhaustion rejects the incomplete current frame batch, keeps previous complete queued batches, suppresses inference until new connection/start; stats expose input_baseline_exhausted/input_baseline_overflows in Rust/Python/C++ JSON. Queue and baseline stress tests rotate keys over 10,000 frames for both count/byte limits; current-batch rejection is separately tested. Three-language missing/recovery/cap/reconnect/restart tests pass. |
| R3 | FIXED contract/test; flush retained | A polled press followed by received/unpolled release then disconnect loses that release visibly (drop+1). Connection change/disconnected state/drop/exhaustion makes consumer held state unknown and requires invalidation/re-arm policy; no synthetic reliable release or replay is created. Shared three-language test covers reconnect neutral then new press. |
| R4 | FIXED | Source b971ba2 committed first. Original numerical/test coverage gate run afterward with clean tracked source; runner guards HEAD/dirty source before and after. Coverage JSON and manifest record full source_commit and actual artifact directory. All thresholds remain 95%, with no new exclusions. |
| R5 | DEFERRED, non-blocking | P1 acceptance is snapshot age. Event/Blueprint domain expansion was suggested in independent review R5/R9 and the separate 862b94 draft. That owner has read-only aligned with snapshot acceptance and voluntarily ceased parallel API maintenance; the draft is retained, not merged. Extension still needs explicit three-language/reviewer acceptance beyond this scope. No second clock, alternate names or -5 errors are introduced. Event receive timestamps remain per-start origin-relative; use snapshot/domain-checked receipt APIs for age. |
| R6 | FIXED compatibility/documentation | Original ControllerInput two-field literal compiles in unit and clean consumer. Additive SDK fields are explicit source changes in an unreleased candidate. InputEvent/FrameSnapshot now derive Default, with ..Default::default() guidance; defaults make no valid context/domain/presence claim. No blanket non_exhaustive change. Python original 9/6 positional constructors remain valid. |
| R7 | FIXED comment only | xr_state_sink.gd describes native PICO/Godot zero-flag omission and sparse arrays; consumers use explicit joint IDs. No runtime/Blueprint behavior changed; static checks run, no headset export/runtime claim. |
| R8 | FIXED contract/test; batch API deferred | dropped_before retains its name and is cumulative drops sampled at dequeue, possibly including a later rejected oversized batch. Shared fixture holds sequence1 event, rejects 300-edge sequence2, then observes dropped_before=300 on sequence1. index/count + loss + coordinated pollers remain required; atomic poll_input_batch deferred. |
| R9 | FIXED by retaining sole API | Existing random128-bit string time_domain_id, Option host_clock, Invalid errors and C ABI names retained. No u64 clock/-5 error or conflicting implementation cherry-picked; other owner's worktree untouched. |
| R10 | FIXED | Post-wait dequeue rejects a changed generation before popping. Deterministic Rust test models a captured old-generation waiter and a complete new-run queue; old dequeue returns None, new queue remains complete/drop unchanged. Observational snapshot waits may return new-run snapshots with identity. |

Reviewer-provided R1/R2/R3 three-binding regressions are retained unchanged in
`tests/sdk/test_review_repros.py`: all 9 PASS. Reviewer originals remain untouched
in /tmp/rv-ff3a477. Broader new regressions are in tests/sdk/test_conformance.py
and Rust operator/tests/unit/event_state.rs.

Independent reviewer task 5e090f2b-275f-4954-a7b6-964ac6cd0067 rebuilt b971ba2
Rust/Python/C++ in an isolated archive and reported 9/9 reviewer repros and
141 focused cases PASS. The final report closes R1–R10 (R5 accepted deferral),
with no remaining P0/P1. R4 was independently verified against the original
revision bundle/manifest, exact source archive/inventory, coverage summary/raw
logs and aarch64 build/install logs. The reviewer did not rerun the full coverage
gate or aarch64 suite; those remain execution-owner results checked for provenance.
The original reports are /tmp/rv-b971/rv-b971-final.md and rv-r4-close.md;
unchanged copies are included in this supplement's independent-review/ directory.
This closes review findings, not issues, device QA or release gates. The new
G/D/N1/N2 documentation supplement awaits the reviewer's text/hash check.

## Documentation follow-ups G/D/N1/N2

| Finding | Disposition and boundary |
|---|---|
| G | FIXED documentation: Linux Instant/CLOCK_MONOTONIC excludes suspend; recomputed age may understate elapsed real time. Consumer owns resume gating/invalidation/re-subscription. Machine suspend validation NOT RUN. |
| D | FIXED documentation: snapshot age_ns/host_now_ns are sampled values; cached receipts must be re-aged with snapshot_age_ns or the equivalent token API. Names and implementation unchanged. |
| N1 | FIXED documentation: missing input can remain unknown while the comparison baseline stays held indefinitely, without an event or drop. Monitor latest per-hand input_present=false; if it persists beyond a consumer-defined limit, invalidate held/chord state and decide how to re-arm. New packets/low receipt age do not reset the unknown interval. Missing keys also remain unknown. No SDK threshold or synthetic release. Existing b971 missing/restoration tests establish silent unknown behavior; no new runtime test is claimed for this documentation change. |
| N2 | FIXED migration note: Python raw-wire/offline frame_from_dict/json now maps a side's {} to present ControllerState(default pose/input), rather than None, matching Rust. Absent/null controllers remain None. Presence/tracking consumers must use SDK metadata/pose.valid, or retain original input object membership when parsing raw JSON. No humanoid-deploy edit or downstream revalidation. |

## Validation against this exact source

| Check | Result |
|---|---|
| x86_64 cargo test --workspace --locked --offline | 319 passed, 0 failed, 2 existing external-environment tests ignored |
| SDK/C ABI unit/integration tests | 51 PASS on EACH architecture |
| Bridge unit tests | 103 PASS on EACH architecture |
| Common Rust/Python/C++ wire/models/Blueprint/capture/replay/collector/review tests | 256 PASS, 0 failed, 0 skipped on EACH architecture |
| Release CMake/CTest, assertions enabled | 5/5 PASS on EACH architecture |
| Relocated installed shared C/C++ independent consumer | compile/link/run PASS on EACH architecture |
| Native Rust SDK/C ABI/Python libraries + standalone Rust examples | Release builds PASS on EACH architecture; ELF dependencies resolved, no libpython dependency in Rust driver |
| Correct operator_xr 1.0.0 abi3 wheels | Fresh venv install/import/start/clock/close/restart PASS on EACH host; tags manylinux_2_34_x86_64 and manylinux_2_39_aarch64; no broader system installation claim |
| Clean archive Rust consumer outside developer checkout | Relative SDK archive + exact vendor, isolated Cargo home, generated lock then two --locked --offline runs PASS on EACH architecture; identical Cargo.lock (also unchanged from old candidate). Old ControllerInput literal compiled. |
| Full x86_64 Python functional host suite | 440 PASS, 32 optional-dependency skips, 2 device tests deselected; --no-cov, not whole-distribution coverage |
| Common SDK final-pin 95% gate | PASS on x86_64 only: 154 Rust, 256 SDK, two CTest sets 5/5, second ABI-wire 133/133, no skips |
| SDK/C ABI clippy --locked --offline --all-targets --no-deps -D warnings | PASS; broader strict clippy was not rerun, its previous inherited failures are not reclassified |
| VERSION, Blueprint generated docs --check, XR feature/test manifests, diff whitespace | PASS; Blueprint unchanged |

Gate source_commit is b971ba224a44a7beb58b0e425254f8c0425186b7;
artifact_directory is /home/duino/operator-sdk-artifacts/bc58ca/b971ba2/coverage.
Python facade lines/branches 99.52%/97.82%; Rust 97.55%/98.08%; C ABI
100%/100%; native lines 97.85% (no branches); C++ 100%/95.16%; each public
callable group 100%. Denominators/rules remain the original common SDK scope,
not all Python tools/bridge/protocol/repository. Raw per-object LLVM JSON/LCOV,
Clang/Python reports, logs and test XML are archived and hash checked.

An initial packaging command from repo root produced the wrong distribution
name pyoperator-native; that attempt FAILED installation and is excluded from
candidate artifacts/PASS. Corrected packaging runs from python/pyproject.toml;
only operator_xr wheels from the final directories are in the manifest. Failed
attempt diagnostics are kept separately. No source code changed during this
packaging correction; all validation above still pins b971ba2.

## Sampled clock values and Linux suspend boundary

FrameSnapshot.age_ns and host_now_ns describe the snapshot read/return instant;
the values in a cached snapshot never update automatically. Call
snapshot_age_ns(snapshot) again to re-age its cached receipt, or the equivalent
Rust frame_age_ns(snapshot.age_token()) / C/C++ receipt-token API. Returned
HostClock.host_now_ns is likewise sampled rather than a live clock reference.

These Linux builds use Rust Instant / CLOCK_MONOTONIC, which does not include
machine suspend time. On resume, a recomputed age can underestimate real elapsed
time; domain/generation checks are not suspend detection and do not reset on
resume. This age alone cannot certify robot freshness across suspend. Resume
gating, held-state invalidation and re-subscription/re-arm policy belong to the
consumer. See the platform sources linked in CONTRACT.md. No machine
suspend/resume validation was run; test sleeps are process/thread sleeps.
The wall-clock fixture only patches Python time.time in the test process;
Rust/driver OS clocks were not changed. Existing wall-clock test claims remain
limited to that construction and patch scope.

This documentation supplement changes no implementation or test code. Source
pin and all recorded builds/gate results remain b971ba2; refreshed documentation
and artifact metadata have separate hashes. Older bundles/manifests are retained.

## Artifact provenance and boundaries

New documentation-supplement delivery directory:
**ubuntu:/home/duino/operator-sdk-artifacts/bc58ca/b971ba2/delivery-docs-v3/**.
Original revision delivery remains untouched at the sibling delivery/ directory.
The previous delivery-docs-v2 supplement and its bundle also remain untouched.
The bundle and sidecar are stored next to the original candidate as
operator-sdk-candidate-b971ba2.tar.gz and .sha256. That original revision bundle
is retained. This documentation supplement uses the separate
operator-sdk-candidate-b971ba2-docs-v3.tar.gz and .sha256, with delivery-docs-v3
under the same source-pin directory. Its manifest pins the same full source,
protocol/spec hashes, source/vendor archives, exact source inventory, consumer
lock, two architectures' Rust examples/drivers/C++ installed packages/wheels,
coverage summary and verification evidence. Source inventories byte/target
match on Thor, x86_64 and clean consumers. Source archive intentionally contains
source-pin historical reports; this VERIFICATION/manifest is delivered separately
and committed afterward, never used as an artifact source pin.

Original ff3a477 archive is unchanged; SHA256 remains
192fc3907864435dbbd583846172901e8cca4bf9a39d67dc2d0d0dc479e6fad3.
The untracked python/.venv and previous artifacts remain. User main stays clean
at f09c4ee; no reset/rebase/merge/push/tag/publication, no changes to another
worktree or humanoid-deploy, no issue closure. Thor .237 builds/tests use the new
isolated /tmp/operator-bc58ca-review-arm-1 directory and read prior dependency
caches/test tooling only; old build/venv/consumer directories were not modified.

Public-source checks on 2026-10-01: origin main remains
f955dbd92ea771eb3ef067e0beb0d0607ed342a6, no v1 tag; GitHub b971ba2 commit query
HTTP422, crates.io operator-xr HTTP404, PyPI latest 0.2.0 and releases only old
0.x. Exact queries/responses are in public-sources.json. Candidate archive
consumer/installation proof is separate from PUBLIC source availability, which
is NOT AVAILABLE. No formal installable dependency promise is made.

Physical headset/robot .64, same-source QA APK, real wire traces, device axes/
firmware support and formal release remain **NOT RUN / NOT BUILT**. No fresh
ADB/robot route probe was made in this correction; the previously recorded
absence of devices/QA artifacts was not upgraded to a current PASS. R7 changes
only a comment. The device contract/QA preparation remains valid static evidence,
not hardware certification. Thor .237 is build/loopback evidence. Downstream
DDS/IPC failures remain unattributed; SMPL/business Blueprint/camera integration
is outside this SDK revision. All three issues remain DOING.


---

## Preserved original candidate evidence

The following sections describe older source pins and do not establish validation of b971ba2.

# Operator shared session candidate verification

## Original input/clock candidate ff3a477 — 2026-10-01

Implementation/source pin: **ff3a477e762c313e4464e4f305ffee73c05e4d08**, branch
`bc58ca`, based on ubuntu main **f09c4ee710474ae098d21ffb2627c559a14eb2fe**.
This new commit implements the P0/P1 additions; f09c4ee is only the baseline.
A later documentation-only commit records this report/manifest. Older pins and
archives in the following sections are not artifacts of this implementation.

[Contract/compatibility](sdk-session-input-clock.md),
[device contract and executable QA preparation](sdk-session-device-contract.md),
[candidate manifest](sdk-session-input-clock-manifest.json), and the refreshed
[coverage inventory](sdk-session-coverage.json) accompany this candidate.
Rust package `operator-xr` imports as `operator_xr`; Python and C/C++ use the
same Rust session core. No VERSION, Blueprint or producer-wire schema changes.

| Current validation | Result and scope |
|---|---|
| x86_64 Rust workspace, pinned source, --locked | 311 passed, 0 failed, 2 existing external-environment tests ignored |
| x86_64 SDK/C ABI tests and bridge unit tests, common gate | 43 + 103 passed, 0 failed/ignored; separate binaries |
| Development Thor .237 pinned SDK/C ABI + bridge tests, --locked --offline | 43 + 103 passed, 0 failed/ignored; 167 in an earlier combined log includes 21 repeated unit cases, not an additive total |
| x86_64 and aarch64 release SDK/C ABI/Python extension and Rust examples | PASS; native builds, standalone ELF dependencies resolved without libpython |
| Pinned three-language common wire/models/Blueprint/capture/replay suite | 212 passed, 0 failed, 0 skipped on EACH architecture |
| CMake Release + CTest, assertions enabled | 5/5 PASS on EACH architecture |
| Relocated installed C/C++ package, separate new consumer | compile/link/run PASS on EACH architecture, including new clock/age symbols |
| Built wheels, fresh venv install, import/start/clock/close/restart | PASS on EACH architecture; abi3 >=3.9, manylinux_2_34_x86_64 and manylinux_2_39_aarch64; only the two build hosts were installation-tested |
| Clean source-archive Rust consumer | PASS on EACH architecture: relative candidate SDK + exact vendor archive, isolated Cargo home, generated lockfile followed by two --locked --offline runs; identical consumer Cargo.lock on both architectures |
| Public Git/registry consumer at the candidate pin | NOT AVAILABLE; not substituted with a private Git server or developer absolute-path dependency |
| x86_64 full Python functional host suite | 439 passed, 32 optional-dependency skips, 2 device tests deselected; --no-cov, no all-distribution coverage claim |
| Common SDK coverage gate | PASS on x86_64: 146 Rust tests, 212 SDK cases, two CTest sets 5/5 and second ABI wire run 90/90; no skipped cases |
| SDK/C ABI clippy --no-deps --all-targets -D warnings | PASS |
| Broader strict clippy including Python/bridge | NOT GREEN: inherited bridge redundant_field_names/too_many_arguments and Python constructor too_many_arguments/media tuple type_complexity; these unchanged baseline definitions were not suppressed |
| Version, Blueprint generated reference --check, XR features/test manifests, whitespace | PASS; no Blueprint changes requiring regeneration |
| Same-baseline PICO/Quest APK, real headset trace, robot .64, release QA | NOT RUN / NOT BUILT; formal release gate remains unsatisfied |

P0 common fixtures deliver all neutral → grip+A/B press → release frames before
poll. Each chord is emitted once using its press-frame grip, despite latest=0.
Complete ABXY levels are present; the downstream test policy resolves ABXY first
and produces identical results after reversing edge enumeration. The SDK itself
assigns no business priority. Fixture checks include repeated frame IDs,
reconnect/restart generations and host receive cursors; missing controller versus
missing/empty input; independent timestamps/pose validity; immutable returned
maps; whole-batch overflow (300 four-edge frames => 944 lost, 256 retained edges);
and disconnect queue flushing. A 10,000-frame Rust stress test verifies the queue
bound, partial-consumption detection metadata, oversized-batch rejection and
Weak-reference release after eviction. This proves bounded retention, not a tight
resident-memory byte budget or unconditional exactly-once network delivery.

P1 fixtures wait 80 ms after start and 80 ms before the first wire frame, then
measure receipt age against independent `time.monotonic_ns()` send/observation
bounds. Cached age after a 40 ms sleep must grow by at least 30 ms and agree with
the outer monotonic interval within 30 ms (includes RPC/scheduler overhead; not a
nanosecond-precision synchronization claim). A delayed latest read must age by
at least 25 ms after a 30 ms sleep. Concurrent snapshots obey exact
`age_ns = host_now_ns - received_timestamp_ns`. Huge headset-clock offset followed
by reset, patched Python wall-clock API, disconnect, concurrent close/read,
post-close aging, foreign generation=1 instances, restart, no-frame and malformed/
future/invalid-domain receipts are checked. No OS wall clock was changed. Thor's
wall clock reports September 24 while ubuntu reports October 1; monotonic tests
still pass on each host. The tests do not compare those hosts' time domains.

The common facade coverage gate is refreshed, with unchanged denominators/rules:
Python lines/branches 99.51%/98.28%; Rust 97.47%/97.95%; C ABI 100%/100%; native
binding lines 97.85% (no branches); C++ 100%/95.16%; all public callable groups
100%. Raw per-object LLVM/Clang/Python data and test XML are retained. Coverage
was collected immediately before pinning with identical measured implementation
files; the final fixture ordering assertion and formatting changes were rerun
against the pinned source on both architectures. This is common SDK coverage,
not all Python tools/bridge/protocol/repository coverage or release/device QA.

### Artifacts and availability

Candidate files/logs live at **ubuntu:/home/duino/operator-sdk-artifacts/bc58ca/ff3a477/**.
The manifest pins source ff3a477, all spec/protocol source hashes, source/vendor
archives, exact source inventory, consumer lockfile, two architectures' Rust
binaries/C++ installed packages/wheels, and verification logs. Every archived
source file/symlink was byte/target compared on Thor and in the clean consumer
against the pinned inventory. Artifact hashes are rechecked before delivery.
Build/install scripts are included in the logs archive. `operator-session-*` is
a public Rust example; `operator-session-driver-*` is a host conformance driver,
not a humanoid-deploy robot application. Neither was deployed to robot .64.

The source archive consumer uses `tests/sdk/consumer` outside the developer
checkout, dependency `sdk/rust/crates/operator` relative to that directory, and
vendored-source directory `vendor`. No private Git service or developer absolute
source path appears in its manifest/lockfile. This is candidate packaging proof;
a clean install FROM THE PUBLIC SOURCE remains unavailable and was not claimed.

Direct public checks from ubuntu on 2026-10-01: origin/main still
f955dbd92ea771eb3ef067e0beb0d0607ed342a6, no v1* tag; GitHub releases contain only
0.x-era tags; PyPI latest 0.2.0 with no 1.x; crates.io operator-xr returns HTTP 404;
GitHub candidate-commit query returns HTTP 422. URLs/responses are archived in
public-sources.json and public-pin logs. The web connector could not retrieve the
API endpoints, so direct primary endpoint queries are the recorded evidence.
No push, tag, release APK, registry upload or formal install promise was made.

Before downstream migration, publish the exact pin only after QA passes, then
verify on BOTH architectures a fresh public consumer with:

```toml
operator-xr = { git = "https://github.com/lovemoon-ai/operator.git", rev = "ff3a477e762c313e4464e4f305ffee73c05e4d08" }
```

That example is a future verified-public-source step, not a currently usable
GitHub pin. Use candidate archives/hashes for review now. The original 35ee318,
5251080 and c304250 manifests remain historical and do not establish these APIs.

### Device and release boundaries

Ubuntu `adb devices` lists no headset and claw/qa-artifacts is absent. No device
runtime was run headlessly. No .64 command/deployment/actuation or fresh route
probe was performed. Development Thor .237 is host build/loopback evidence only.
User main remains f09c4ee and clean; no other checkout was switched, reset or
cleaned. The required worktree-only .venv symlink is untracked and is not part of
the commit/archive. Shared test venvs and the previous Thor vendor cache were
read, while new builds/venvs/consumers stayed in task-specific directories.

The PICO source audit exposes unresolved device acceptance requirements:
20/21 are WRIST and 22/23 HAND in the local BD enum (downstream calls 22/23
wrists); the sampler skips zero-flag joints; the body locate reference space
needs physical alignment checks against the container's godot_world label; wire
valid/tracked convenience booleans are flags!=0; per-bone and per-controller
independent hardware sample clocks/frozen-runtime detection are unsupported in
v1; no explicit wire recenter epoch exists. The device contract document gives
complete indices, timestamp provenance and real raw-trace/install/harness steps.
No physical/model/firmware/local-bone-axis support certification or APK hash is
invented. P0/P1 API/loopback candidates are deliverable; same-source device QA,
robot runtime/deployment compatibility and a formal immutable public dependency
remain open under the main issue. Downstream DDS/IPC regression failures remain
unattributed to this SDK.

---

Latest SDK test/coverage source: `c304250ec41aed7f3adddd0934f6654d71d2bc4d`;
see **Common SDK coverage acceptance** below. Formal release remains gated.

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


## Unified distribution naming validation (2026-10-01)

Naming migration source: `525108070c3a68e5c91e5b2d639f29b738528cdf`, on branch
`632022`. This supersedes the earlier source pin for consumers of the renamed
SDK. Documentation/verification commits can follow without changing this pin.
The distribution name is `operator-xr` for all three languages. Rust imports
`operator_xr`; C++ uses `OperatorXR::operator_xr` and `liboperator_xr`.

| Validation of the renamed source | Result |
|---|---|
| x86_64 Rust workspace tests, locked/offline | 293 passed, 2 existing external-dependency tests ignored |
| x86_64 release Rust examples, C ABI and Python extension | PASS |
| Independent Cargo Git checkout at the full source SHA | PASS: public package, transitive monorepo dependencies, locked rebuild, start/close |
| Rust legacy `operator` dependency alias for package `operator-xr` | PASS: locked build/run using `operator::XrSession` |
| Generated Blueprint reference tests | 10 passed, 102 subtests passed; generated Rust and C++ examples compile |
| Version, generated docs, XR features/test manifest checks | PASS |
| x86_64 CMake/CTest | 3/3 PASS |
| Relocated x86_64 installed CMake static package | PASS: independent new consumer; old/new package lookup in both orders |
| x86_64 installed shared library and old CMake cache argument | PASS: linked and ran against `liboperator_xr.so` |
| x86_64 fresh-venv wheel install | PASS: `operator-xr` metadata, import, start/close |
| x86_64 common wire suite + model tests | 87 passed, 18 subtests passed |
| Development Thor source compared against migration archive | PASS: every archived file and symlink matches the source commit |
| Development Thor aarch64 Rust SDK/C ABI tests | 26 passed |
| Development Thor aarch64 release libraries/examples | PASS |
| Development Thor CMake/CTest | 3/3 PASS; relocated static package consumer built and ran |
| Development Thor shared library and legacy CMake target | PASS: independent consumer linked and ran |
| Development Thor wheel rebuild/install | PASS: import and start/close |
| Development Thor common wire suite + model tests | 87 passed, 18 subtests passed |
| Physical headset / robot / APK / release QA | Not rerun; existing formal release gate remains unsatisfied |

New candidate artifacts and logs live on ubuntu at
`/home/duino/operator-sdk-artifacts/632022/5251080/`. The
[renamed artifact manifest](sdk-session-operator-xr-manifest.json) records this
source SHA, package names, protocol/spec hashes and all artifact hashes. The
wheels produced by maturin are tagged `manylinux_2_34_x86_64` and
`manylinux_2_39_aarch64`; installation was tested on these two build hosts,
not on every system allowed by those tags. The prior `35ee318` archives and
manifest remain unchanged and contain the old package names.

The Git-consumer test used an isolated local Git transport, not a path
dependency. This SHA has **not been pushed** to GitHub; neither registry
publication nor a formally installable upstream dependency is claimed.
Once the exact commit is published, use:

```toml
[dependencies]
operator-xr = { git = "https://github.com/lovemoon-ai/operator.git", rev = "525108070c3a68e5c91e5b2d639f29b738528cdf" }
```

C++ source/C ABI compatibility is retained through existing headers,
`operator_sdk`, `operator_*` symbols, `find_package(Operator)` and
`operator::operator`. Direct linker users migrate from `-loperator` to
`-loperator_xr`; already-linked shared-library binaries still require their
original library. Runtime defaults, protocols and VERSION are unchanged.


## Common SDK coverage acceptance (2026-10-01)

Source commit: **`c304250ec41aed7f3adddd0934f6654d71d2bc4d`**, branch `632022`.
The public package name remains `operator-xr`; version `1.0.0` is still a
candidate. Nothing was pushed, tagged or published. This section supersedes the
older SDK test counts above without relabeling those older binary artifacts.

The **common public SDK facade and binding** gate passes. This does not claim
95% coverage of the entire repository, every transitive bridge implementation,
or Python-only offline/IK/hosting/integration tools. The exact file scopes,
behavior matrix, collector method and reproduction command are maintained in
[`tests/sdk/README.md`](../../tests/sdk/README.md). Public entry coverage records
actual callable execution, not exhaustive input/concurrency combinations.

| Measured component, Linux x86_64 | Executable source lines | Branch outcomes | Public callable entries |
|---|---:|---:|---:|
| Python common facade | 1195/1201 (99.50%) | 395/400 (98.75%) | 93/93 (100%) |
| Rust public facade/shared session | 1017/1046 (97.23%) | 125/128 (97.66%) | 45/45 (100%) |
| C ABI | 461/461 (100%) | 52/52 (100%) | 33/33 (100%) |
| C++ public headers | 158/158 (100%) | 59/62 (95.16%) | 41/41 (100%) |
| Python native binding | 264/270 (97.78%) | N/A: no instrumented source branches | private binding, not an extra public API |
| Socket I/O adapter fix | 20/20 (100%) | N/A: no source branches | private implementation |

Rust numbers union source locations across independently exported unit-test,
example and FFI-library objects; raw per-object JSON/LCOV and LLVM's ordinary
aggregate are retained. This avoids LLVM losing test-build counters for exported
C names when a shared-library mapping uses a different function hash. C++ uses
Clang source coverage with project-header instrumentation enabled. No production
coverage exclusions or ignored branches were introduced to reach the threshold.

| Final verification | Result |
|---|---|
| x86_64 common SDK + models/builders/generated docs + collector tests | **205 passed, 0 failed, 0 skipped** |
| x86_64 Rust SDK/C ABI + bridge unit tests in coverage gate | **144 passed, 0 failed, 0 ignored** |
| x86_64 Clang C++ CTest | **5/5 passed** |
| x86_64 second C++ consumer linked to instrumented Rust C ABI | **5/5 CTest passed; 83/83 common-wire/collector cases passed** |
| x86_64 full Rust workspace regression | **309 passed, 2 existing external-environment tests ignored** |
| Full Python host regression | **439 passed, 32 optional-dependency skips, 2 device tests deselected** |
| Development Thor `.237` aarch64 Rust SDK/C ABI + bridge unit tests | **144 passed, 0 failed, 0 ignored** |
| Development Thor native aarch64 release libraries and standalone Rust examples | **build passed** |
| Development Thor C++ Release CTest, assertions enabled | **5/5 passed** |
| Development Thor three-language common SDK suite | **205 passed, 0 failed, 0 skipped** |
| Coverage gate negative checks | Rejects an unmet threshold and a skipped SDK case |
| Version / generated Blueprint reference / XR feature and test manifests / diff whitespace | **passed** |
| Headset / robot / APK / formal release gate | **not run or satisfied by these host tests** |

The common gate is 100% pass with no skips; broader-suite skips are explicitly
outside that result. Full Python distribution coverage remains **83.64% lines /
76.00% branches** including the reference server. Applying the existing server
exclusion gives **88.24% lines / 81.44% branches / 86.65% combined**. That broader
coverage has **not** reached 95% (or the existing combined 90% gate). The full host
run collected coverage with the reporting threshold disabled only to disclose
these measurements; `run_coverage.sh` independently enforces 95% for every common
SDK group and callable inventory. Do not describe this as an all-package PASS.

Tests found and fixed a Python result welcome/connection-promotion race, C ABI
scalar outputs left stale on error, failed startup publishing a running flag,
and C++ host termination by SIGPIPE during disconnected TCP vectored writes.
TCP framing now uses scalar socket writes without changing process signal
handlers/masks. An isolated subprocess with default SIGPIPE verifies real broken
socket writes return errors. The unused legacy Blueprint receive path was
removed because the shared session already installs the ingress observer.
Python 3.12 on Thor also exposed nondeterministic generated f-string highlighting;
the generator now emits the same reference as Python 3.10, with a cross-version
regression. C++ Release tests explicitly retain assertions.

Evidence is archived on ubuntu at
`/home/duino/operator-sdk-artifacts/632022/c304250-tests/`, with source/archive
hashes, exact source inventory, raw coverage, callable inventory, host and Thor
logs. The Thor SDK/source inputs were compared byte-for-byte (including symlink
targets) with the pinned source inventory. These are test evidence and candidate
source artifacts, **not release QA artifacts or newly published wheels/crates**.
Full issue status remains DOING until the previously documented device, APK,
formal QA and synchronized-publication requirements are satisfied.
