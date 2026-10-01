# Input context and host receipt age

These are candidate additions to `operator-xr` 1.0.0 on `bc58ca`, based on
`f09c4ee710474ae098d21ffb2627c559a14eb2fe`. They use the existing Rust session
runtime; neither binding implements another network/session stack. Wire schema,
Blueprint, configuration defaults and VERSION are unchanged. See the current
candidate manifest/verification report for the immutable implementation SHA.

## InputEvent

Existing polling calls and the original nine event fields remain. New fields:

| Field | Three-language meaning |
|---|---|
| `context` | Left/right ControllerState of exactly this received wire container, including full ControllerInput values (grip/trigger/stick and all digital levels), separate input/pose timestamps, pose.valid and interaction_profile. None only for legacy deserialization/construction. |
| `context_input_present` | Left/right booleans distinguishing a missing controller or input object from an explicitly present input object (including `{}`). Independent of pose validity. |
| `event_index` / `event_count` | Zero-based edge index and total edges extracted from this wire frame; legacy defaults are 0/0 (no completeness claim). |
| `dropped_before` | Cumulative discarded edges sampled at dequeue, including overflow and connection flushes; compare within one generation. It may include losses from later received frames, not a strict event-time prefix. |

`context.left/right == None` preserves missing controllers. An absent input
object remains the protocol's default empty map/timestamp 0, with its presence
flag false. No earlier input is substituted. `input: null` remains invalid wire
JSON, as before. The v1 wire has no independent input-valid flag: do not infer
input validity from controller pose.valid or fabricate validity from a timestamp.
Presence belongs exclusively to SDK receipt metadata: event
`context_input_present` and snapshot `input_present`, both ordered left/right.
The ingress decoder records wire input-object membership before canonical wire
models supply defaults. ControllerInput remains its original two-field wire
type; no receiver flag or new field is written into wire JSON. An absent input
and an empty present input can have identical default ControllerInput values,
but their SDK presence pairs remain distinct through typed Rust Serde and
Python/C++ SDK JSON roundtrips. Treat default input values as unknown whenever
the corresponding pair is false. Serializing just a canonical XrStateFrame or
ControllerPair cannot recover raw membership; retain the SDK envelope too.
Python preserves an empty controller object as a present controller with default
input rather than treating it as a missing controller. Legacy SDK envelopes
without snapshot presence fields default to None/null (unknown), not false.
Legacy events use count=0 to indicate no context/presence claim. Programmatic
internal observer frame() has no raw membership and treats each supplied
controller input as present; wire ingress uses the metadata-aware hook.

The Rust context is an `Arc<ControllerPair>` cloned once per received frame and
shared by its edges. Mutation after receipt cannot affect an already returned
context; Rust copy-on-write may make a private copy. Python converts to frozen
ControllerPair/ControllerState/ControllerInput models with read-only value maps.
C/C++ returns owned JSON containing the same data. There is no historical lookup
and no fallback to latest. A shared wire container does not establish simultaneous
left/right hardware samples; both original sample timestamps are preserved.

Group by `(generation, connection_generation, receive_sequence)`, never frame_id
alone. Edges retain receive-frame order, left before right, lexical action order,
and index/count. For combination decisions collect exactly all indices
`0..event_count-1`, check matching context/identity and loss diagnostics, and
reject incomplete or legacy groups. ABXY priority, grip thresholds and robot
readiness remain consumer policy. The shared fixture demonstrates neutral →
grip+A/B press → full release before poll: each press's original grip determines
one operation. ABXY takes precedence only in the test consumer; reversing edge
enumeration leaves the decision for each complete group unchanged.

The queue retains at most 256 edges and at most 256 shared contexts. Whole
remaining groups are evicted to fit the next batch; batches larger than 256 are
rejected entirely and counted. If a consumer already took one edge before the
rest are evicted, index/count reveals its incomplete group; previously returned
edges cannot be revoked. Multiple pollers divide one queue and must coordinate
group assembly. Overflow advances the comparison baseline; lost edges are never
replayed. Receive payloads already have the bridge's 16 MiB limit. Memory is
bounded by queue capacity and the per-wire payload bound, plus the current frame
and comparison baseline; this is not a tight byte-budget promise. Applications
that deliberately keep returned contexts own their retained memory. A 10,000-frame
stress test checks the queue bound and Weak-reference release after eviction.

Missing controller, absent input, empty input and missing/non-finite button
values are unknown, not release/neutral. They preserve each last known boolean
level for this connection without copying that old value into the current frame
or event context. Restoring true after unknown does not emit another press;
restoring false emits the real observed release, and a later true emits press.
No events are inferred for transitions that occurred entirely during unknown.

Retained comparison state is limited to 1024 `(hand, action)` entries and 64 KiB
of their UTF-8 key bytes. Names disappearing across frames cannot grow this
state without bound. Exceeding either limit clears the comparison baseline and rejects the entire
incomplete current frame batch (counting its already inferred edges as dropped);
previously queued complete batches are retained. It suppresses all further inferred edges for this connection; it never evicts
a known level and then treats a held true as new. `input_baseline_exhausted`
reports suppression and `input_baseline_overflows` counts capacity losses in
this start. `input_events_dropped` includes previously inferred current
batch edges discarded at that point, not an invented count of unknowable later
transitions. Already returned edges cannot be revoked; consumers must also
check these diagnostics before acting. Latest/snapshot/context data remain
available and atomic. A new connection resets suppression; restart resets both
diagnostics. A rotating-name 10,000-frame stress test checks count/byte bounds.

Disconnect and accepted reconnect clear pending input edges and comparison
baselines, incrementing the existing `input_events_dropped` counter for discarded
edges. First observed true in a new connection is still a press; applications
requiring neutral must enforce it. Restart clears pending edges/drop counts,
increments generation and keeps the object-lifetime receive cursor monotonic.
A connection_generation change, disconnected status, increased drop counter,
or exhausted baseline means input state is unknown to a consumer. Consumers
must invalidate held/chord state and decide how to re-arm; they must not wait
forever for a flushed release or treat loss as a reliable synthetic release.
Unknown input can persist indefinitely within one connection while the retained
comparison baseline remains held; no edge or loss counter change need occur.
Consumers needing input liveness must also monitor the latest snapshot: if that
hand's `input_present=false` persists beyond a consumer-defined time limit,
invalidate held/chord state and decide how to re-arm. Track the unknown interval
separately: new packets, frame timestamps and low receipt age do not establish
known input and must not reset that interval. Legacy `input_present=None/null`
provides no presence evidence; even present input can have missing action keys,
which remain unknown. Check the needed keys rather than treating defaults as
observed neutral. SDK supplies neither a timeout threshold nor a synthetic release.

The shared fixture polls press, receives release without polling it, disconnects,
observes loss, and reconnects neutral without a release replay. SDK supplies
identity/loss rather than choosing a recording or robot business policy.
Close wakes waiters and permits draining any surviving same-run queue. Blueprint
queue policy is unchanged. There is no unconditional network exactly-once guarantee.

## Host clock and age

`latest_snapshot` and `wait_snapshot` atomically sample the frame and these fields
under the same state lock: `time_domain_id`, `host_now_ns`, `age_ns`. The invariant
is `age_ns == host_now_ns - received_timestamp_ns`; all values are integer ns.
Receive timestamps retain their previous private per-start monotonic-origin
meaning, measured at host ingress. Headset timestamps and host wall clocks are
not operands. Start/handshake time before receive is excluded from frame age.

`FrameSnapshot.age_ns` and `host_now_ns` are values sampled when that snapshot
is returned; caching the object does not update either field. Recompute a cached
receipt's age with Rust/Python `snapshot_age_ns(snapshot)` (or the equivalent
Rust `frame_age_ns(snapshot.age_token())` / C/C++ receipt-token API). A previously
returned HostClock.host_now_ns is also a sampled value, not a live clock handle.

For these Linux host builds Rust Instant uses CLOCK_MONOTONIC, which excludes
machine suspend time. After resume, even a newly computed receipt age can
underestimate elapsed real time by the suspended interval. Domain/generation
identity does not by itself detect suspend or automatically change on resume.
Do not use this age alone to certify robot freshness across suspend: the
consumer owns resume gating, invalidation and re-subscription/re-arm policy.
This is a platform limit, not a new safety threshold or SDK business policy.
Rust does not guarantee identical suspend behavior across platforms/versions;
see [Rust Instant](https://doc.rust-lang.org/std/time/struct.Instant.html) and
[Linux CLOCK_MONOTONIC](https://man7.org/linux/man-pages/man2/clock_gettime.2.html).
No host-suspend/resume test was run; thread sleep in the age fixture is not
machine suspend. Tests patched the test process's Python wall-clock API only;
no OS wall clock was changed.

A new random 128-bit `time_domain_id` is created on every start, including failed
starts that initialized state. A no-op start while running keeps it. Generation
alone is not a domain: two objects may both have generation 1. Randomness failure
returns a runtime error; domains are never inferred from addresses or clocks.
The identity is a collision-resistant domain label, not an authentication token.

| Operation | Rust | Python | C/C++ |
|---|---|---|---|
| Atomic latest snapshot | `latest_snapshot()` | `latest_snapshot()` | `operator_session_latest_snapshot_json` / `latest_snapshot()` |
| Current domain/now/status | `host_clock()` | `host_clock()` → HostClock | `operator_session_host_clock_json` / `host_clock()` |
| Re-age cached snapshot | `snapshot_age_ns(&snapshot)` | `snapshot_age_ns(snapshot)` | `operator_session_frame_age_ns_json` / `frame_age_ns(token_json)` |
| Minimal receipt token | `snapshot.age_token()` / `frame_age_ns(&token)` | facade sends four metadata fields to Rust | JSON fields below; full snapshot JSON is also accepted |

Tokens contain `time_domain_id`, `generation`, `receive_sequence`, and
`received_timestamp_ns`. No frame or history cache is needed. `host_clock` returns
None/EMPTY before start, and a clock even when no frame has arrived after start.
No frame means latest snapshot is None/EMPTY. Cached receipts continue aging
through disconnect, reconnect and close: that does not imply connected/fresh.
After restart, old tokens/snapshots are INVALID (`stale host time domain`), as are
foreign instances and legacy snapshots without a domain. A sequence of 0 or
beyond the current receive cursor is INVALID; future receive times are INVALID
without unsigned wrap. Hand-edited tokens are not authenticated against history;
callers must use the unmodified receipt metadata. Invalid JSON/ranges/types are
INVALID. Lock/runtime failures keep existing runtime errors.

Rust errors are SessionError::Invalid/Runtime; Python uses ValueError/RuntimeError;
C uses -1/-2 with zeroed age output and owned error bytes; C++ throws SessionError
with matching code. C handle free still requires exclusive ownership, while
close/reads may run concurrently. Returned context/snapshot/JSON owns its storage
and survives close/free. A moved C++ session keeps its Rust handle/domain.

## Compatibility and consumption

Python's original nine positional InputEvent arguments and six FrameSnapshot
arguments still work: added fields have defaults. Existing consumers reading the
old fields or ignoring JSON additions remain valid. Rust field access/polling
signatures stay valid; code using exhaustive struct literals must add the new
fields, and all Rust consumers must rebuild. ControllerInput's original
`{ sample_timestamp_ns, values }` struct literal is restored unchanged. SDK
InputEvent/FrameSnapshot derive Default so named construction can use
`..Default::default()`; defaults mean no complete context/presence/domain claim. Snapshot input_present
is Option in Rust and None in Python for legacy/unknown; received metadata is
Some([left,right]) / a tuple, with C/C++ JSON null for unknown.
Use a received snapshot's `age_token()` for clock receipts rather than inventing
a token. These additive SDK fields are explicit source changes in an unreleased
candidate; applying non_exhaustive everywhere would further break construction
without restoring that compatibility, so it is not added. Legacy
event JSON deserializes with context=None and count=0; no completeness is invented.
No C structs change layout; only JSON fields and new exported functions are added.
Existing C++ session methods remain available. Wire samples/APKs need no protocol
change for P0/P1, but device/body contract limitations remain separate.

Python raw-wire/offline parser migration (including humanoid-deploy consumers):
`frame_from_dict` / `frame_from_json` previously treated a side's empty controller
object `{}` as None. It now produces a present ControllerState with default pose
and input, matching Rust. An absent controller key or explicit null controller
still produces None. A controller being non-None therefore does not prove valid
tracking or an input sample: use pose.valid and the SDK snapshot's input_present
or event's context_input_present as appropriate. These plain frame parsers return
canonical wire models without SDK receipt metadata; when parsing raw/recorded
JSON directly, preserve the original per-side `input` object membership before
defaults, rather than inferring it from empty values or timestamp 0. Wire ingress
still rejects input:null. This migration note does not claim downstream code was
changed or its integration/device tests were rerun.

Rust distribution is `operator-xr`, import `operator_xr`, without Python. Candidate
artifacts and clean locked consumer validation do not establish public git/registry
availability. Use the new candidate source archive/manifest for review; migrate
humanoid-deploy only after the exact pin is publicly accessible and verified.


## Review dispositions

R1/R2 fix SDK presence and missing-level replay; R3 documents/test-checks
connection loss as unknown. R4 requires coverage only after an implementation
commit, with source_commit/artifact_directory in its JSON and manifest.
R5 event/Blueprint age/domain expansion is deferred: this acceptance is scoped
to snapshots, whose domain token is already supplied. Event timestamps retain
per-start host origin semantics and must never be subtracted from an arbitrary
wall/monotonic clock; use snapshot/HostClock domain-checked receipts for age.
This suggestion originated in independent review R5/R9 and the separate
862b94 clock draft. The other owner has since read-only aligned with snapshot
acceptance and voluntarily stopped maintaining the parallel API; its draft is
retained and not merged. Event/Blueprint domain/token coverage remains outside
this snapshot acceptance and would need an explicitly reviewed three-language
extension, so it is deferred rather than merging alternate names or -5 errors.
No second clock is introduced. R6 restores the wire literal and gives SDK Default guidance.
R7 corrects the sparse PICO joint comment only, with no runtime behavior change.
R8 keeps the old field name but explicitly tests loss in a later oversized batch
before an earlier event is dequeued; atomic poll_input_batch remains deferred.
Index/count, loss checks and coordinated multiple pollers remain required.
R9 retains random128-bit time_domain_id, Option host_clock and existing Invalid
errors/C ABI symbols; no alternate u64 clock or -5 ABI is merged.

R10 guards dequeue after a generation change: an old input poll waiter returns
None rather than consuming the new run's first edge. A deterministic Rust test
models the captured old generation and a complete new-run queue; the shared
post-wait dequeue keeps that queue intact. Snapshot waits remain observational
and may return a new-run snapshot, whose generation identifies it.

Independent review of b971ba2 closed R1–R10, including R4 artifact/coverage
provenance; R5 remains an accepted deferral. Documentation follow-ups D and G
make sampled age and Linux suspend limits explicit. N1 adds prolonged unknown
input to consumer invalidation conditions; N2 records Python empty-controller
parser migration. These follow-ups change no implementation or wire schema.
