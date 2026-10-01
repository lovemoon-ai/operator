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
| `dropped_before` | Cumulative discarded edges at dequeue, including overflow and connection flushes; compare within one generation. |

`context.left/right == None` preserves missing controllers. An absent input
object remains the protocol's default empty map/timestamp 0, with its presence
flag false. No earlier input is substituted. `input: null` remains invalid wire
JSON, as before. The v1 wire has no independent input-valid flag: do not infer
input validity from controller pose.valid or fabricate validity from a timestamp.
`ControllerInput.present` is Rust receive metadata and is never serialized to
XR wire JSON; the event's presence pair conveys it across the bindings.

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

Disconnect and accepted reconnect clear pending input edges and comparison
baselines, incrementing the existing `input_events_dropped` counter for discarded
edges. First observed true in a new connection is still a press; applications
requiring neutral must enforce it. Restart clears pending edges/drop counts,
increments generation and keeps the object-lifetime receive cursor monotonic.
Close wakes waiters and permits draining any surviving same-run queue. Blueprint
queue policy is unchanged. There is no unconditional network exactly-once guarantee.

## Host clock and age

`latest_snapshot` and `wait_snapshot` atomically sample the frame and these fields
under the same state lock: `time_domain_id`, `host_now_ns`, `age_ns`. The invariant
is `age_ns == host_now_ns - received_timestamp_ns`; all values are integer ns.
Receive timestamps retain their previous private per-start monotonic-origin
meaning, measured at host ingress. Headset timestamps and host wall clocks are
not operands. Start/handshake time before receive is excluded from frame age.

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
fields (and ControllerInput.present), and all Rust consumers must rebuild. Legacy
event JSON deserializes with context=None and count=0; no completeness is invented.
No C structs change layout; only JSON fields and new exported functions are added.
Existing C++ session methods remain available. Wire samples/APKs need no protocol
change for P0/P1, but device/body contract limitations remain separate.

Rust distribution is `operator-xr`, import `operator_xr`, without Python. Candidate
artifacts and clean locked consumer validation do not establish public git/registry
availability. Use the new candidate source archive/manifest for review; migrate
humanoid-deploy only after the exact pin is publicly accessible and verified.
