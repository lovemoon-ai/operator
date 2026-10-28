# Short alignment audio through Blueprint

SDK version: `1.1.0-rc.1` (wheel `1.1.0rc1`). Pin the complete implementation
commit for this unreleased feature; release tags are not created by this change.
Use `operator_xr.BlueprintComponent.audio_cue` in Python, or `audio_cue` JSON with
Rust `XrSession` / `BlueprintPublisher` and C++ `operator_sdk::XrSession` /
`BlueprintPublisher`. The [generated reference](../blueprint/components/audio_cue.md)
is the property, binding and wire contract, with compiled Rust/C++ examples.

Require `stats.connected && stats.blueprint_supported` and
`"blueprint_audio_cue_v1" in stats.peer_capabilities` from the current real Hello.
Re-evaluate on **both** `generation` and `connection_generation` changes.
Neither `retain_supported` nor a spec hash proves headset support. The bridge
projects definitions and state per connection, withholding unsupported
`audio_cue` and only its exclusive keys. Shared keys (for example a pulse also
bound by `controller_haptic`), other UI, haptics and pause ghosts remain usable.
Different minor spec hashes do not disable `blueprint_v1`.

## Atomic state and playback

Minimal declaration:

```json
{"id":"align.sound","type":"audio_cue","bindings":{
  "pulse":"align.pulse","notes":"align.notes",
  "enabled":"align.enabled","volume":"align.volume"}}
```

The containing definition uses `schema: operator.blueprint.v1`, a nonempty
`blueprint_id`, positive `revision`, and `components: [declaration]`.
After every accepted definition, including an identical ID/revision resend,
send a **silent baseline** first:

```json
{"schema":"operator.blueprint_state.v1","blueprint_id":"audio.demo",
 "blueprint_revision":1,"sequence":1,"timestamp_ns":0,
 "values":{"align.pulse":0,"align.notes":[],"align.enabled":true,"align.volume":0.7}}
```

Then submit each complete batch in one state update (increase state sequence):

| Purpose | pulse | notes | enabled | volume |
|---|---:|---|---|---:|
| Single point progress | 1 | `["do"]` | true | 0.7 |
| Rapid progress 1 to 4 | 2 | `["do","re","mi","fa"]` | true | 0.7 |
| Exit matching / cancel | 3 | `[]` | true | 0.7 |
| Newly deviated | 4 | `["low"]` | true | 0.7 |
| Host disable | 5 | `["fa"]` | false | 0.7 |
| Host zero volume | 6 | `["mi"]` | true | 0 |

The two binding declarations `pulse` and `notes` are required. In a full
snapshot both must be present or both absent; absence of both does not trigger
or reset the baseline. Null is invalid. Notes must be an array of at most four
strings, each exactly `do/re/mi/fa/low`; repeats and any order are allowed.
An empty array with a changed token cancels the global channel. Pulse accepts
integral JSON numbers from `-(2**53-1)` through `2**53-1`, including `1.0`,
excluding bool, fraction, nonfinite and out-of-range values.
Enabled is a boolean (default true); volume is finite 0..1 (default 1).
Their optional bindings fall back to declaration properties when absent.
Hidden components also consume/drop; local visibility overrides are not used.

Validation is atomic across the whole snapshot: an invalid field or incomplete
batch rejects it before any token or current audio changes. By contrast, a
**valid** disabled, zero-volume, muted, suspended or locally invalid batch
consumes its token and drops playback. SDK `update` methods merge patches into a
snapshot, so send `pulse` **and** `notes` in the same update to replace a batch;
updating only a token can reuse the publisher's previous notes.

The first valid token is silent. Equal tokens never replay, even when only
parameters change. Jumps and decreases execute just the current observed batch.
The latest-wins transport can overwrite entire batches; there is no network
exactly-once guarantee and no replay of missing progress.

There is one global channel in the active Blueprint runtime: no overlap,
unbounded queue, or per-instance backlog. In Blueprint declaration order the
last eligible changed instance replaces all current/remaining notes. Empty
batches participate in that ordering. A disabled/hidden/zero-volume instance
stops its own active batch even if its token is unchanged or changes in the same
snapshot; it does not cancel another eligible instance's batch.

Audio is synthesized locally as one mono 24 kHz PCM buffer. Each note is 80 ms
with a 5 ms attack/release, followed by a 20 ms gap except after the last:
one note 80 ms, four notes **380 ms**, within the host's existing 0.5 s window.
Frequencies are do 523.25, re 587.33, mi 659.25, fa 698.46, low 261.63 Hz.
Peak amplitude is 0.25 before host volume, leaving headroom for existing UI and
recording sounds. No audio file, HTTP request or additional port is needed.

If synthesis/start is more than 40 ms after local state acceptance, discard the
whole batch. Playback spacing belongs to the mixer, not scene timers.
An observed mixer-progress lag over 40 ms discards the remainder; a 380 ms batch
also expires after 420 ms on the next process callback. Never accelerate delayed
notes or catch up. This deadline measures local scheduling, **not** host-clock
packet age, physical DAC latency, or guaranteed cancellation of samples already
mixed into a device output buffer. A main-thread stall delays its next observable
cancellation callback; the finite buffer still cannot grow beyond 380 ms.

## Local lifecycle and matching ownership

Display settings provide a persistent **Mute host audio cues** switch
(`静音主机提示音`). It stops current audio immediately and consumes later valid
triggers silently. The host cannot clear it. Unmuting, enabling, head tracking
recovery, or returning to the app never replays consumed triggers.

The APK requires a focused OpenXR session and a valid tracked head for sound,
independent of controller/gesture input. Background, pause, focus/session loss,
known head-tracking loss and recenter stop current audio. Every accepted
Blueprint, removal/recreation, clear, disconnect/reconnect, host/session or
connection-generation switch clears playback and rebuilds silent baselines.
Existing transport/session lifecycle callbacks clear runtime ownership;
generation changes must also cause the host to re-evaluate capabilities.

The robot owns two-hand/two-foot matching, fine/coarse tolerances, valid point
counts, the 0.5 s hold, and the resume decision. Choose notes by simultaneous
matched point count, **not** a fixed body-part pitch or forced adjustment order.
When several points align between sends, publish their whole short sequence
once. On exit, deviation or tracking invalidity publish an atomic cancel, low,
or disable update. Only received/locally observed invalidation can cancel: the
APK cannot infer an unreceived robot exit or packet loss. It never resumes or
controls a robot. Continue calling the existing independent left/right
`controller_haptic` from robot decisions; gestures without physical controllers
ignore haptics while retaining sound. No haptic tolerance/gate is changed here.

## Runnable hosts and acceptance

These examples start only the SDK host and require an otherwise idle headset
and wearer; they do not install/start an APK or control a robot. All establish
fresh baselines after reconnect and re-evaluate the real peer's capabilities,
including the independent haptic capability. Each demonstrates single/four
notes, cancel, low, host disable/zero volume, and simultaneous left/right haptics:

```sh
# From the repository root, with the pinned wheel installed:
python python/examples/audio_cue.py --once
# Omit --once to repeat only after a NEW connection generation.
cd rust
cargo run -p operator-xr --example audio_cue -- --once
```

C++: [audio_cue.cpp](../../cpp/liboperator/examples/audio_cue.cpp) builds with the
liboperator CMake tests as `operator-audio-cue` and with the installed SDK's
examples project. Run `operator-audio-cue --once` with an idle headset.
`--check` performs host contract checks offline, without starting a host.
The example's small field reader accepts only the SDK's own canonical
`stats_json()`; applications may use their chosen JSON parser instead.
Generated per-component C++ examples use the same Rust-backed canonical validator.

Host contract tests and strict PICO/Quest exports do **not** establish target
audio quality or lifecycle correctness. Device acceptance remains required for:
all five notes (especially the four steps) clearly distinguishable; rapid
multi-point ordering; observed exit/invalidity/tracking loss never replaying;
parallel left/right haptics; gestures without controllers; local mute persisting
across reconnect and host updates; focus/background and reconnection cancellation;
physical output latency and volume comfort. The existing target-only
`blueprint.runtime` harness also contains reducer/PCM tests; it is never run as
a desktop XR fixture. Until a free device and wearer are confirmed, report
device acceptance **NOT RUN / PARTIAL**.
