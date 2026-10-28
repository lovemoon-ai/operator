# PICO body contract and device acceptance preparation

This is static analysis of the unchanged XR source at the `bc58ca` candidate
(base `f09c4ee710474ae098d21ffb2627c559a14eb2fe`), not physical device evidence.
P0 input context and P1 receipt age are host API changes; they do not certify
same-baseline PICO/Quest tracking or robot operation.

## Source contract and limits

`pico_openxr_defs.h` requests FULL_BODY_JOINTS_BD through `XR_BD_body_tracking`.
The local enum behind wire `joint_set="pico_bd_24"` is:

| Index | Enum suffix | Index | Enum suffix |
|---|---|---|---|
| 0 | PELVIS | 12 | NECK |
| 1 | LEFT_HIP | 13 | LEFT_COLLAR |
| 2 | RIGHT_HIP | 14 | RIGHT_COLLAR |
| 3 | SPINE1 | 15 | HEAD |
| 4 | LEFT_KNEE | 16 | LEFT_SHOULDER |
| 5 | RIGHT_KNEE | 17 | RIGHT_SHOULDER |
| 6 | SPINE2 | 18 | LEFT_ELBOW |
| 7 | LEFT_ANKLE | 19 | RIGHT_ELBOW |
| 8 | RIGHT_ANKLE | 20 | LEFT_WRIST |
| 9 | SPINE3 | 21 | RIGHT_WRIST |
| 10 | LEFT_FOOT | 22 | LEFT_HAND |
| 11 | RIGHT_FOOT | 23 | RIGHT_HAND |

Full names are `XR_BODY_JOINT_<suffix>_BD`. The humanoid-deploy requirement calls
22/23 wrists; the source enum calls them HAND and has separate WRIST at 20/21.
That may be an intentional SONIC mapping, but it must be reconciled using actual
vendor/device evidence; the SDK must not silently relabel the enum. Do not use
array position: the native sampler skips `locationFlags==0`, so real arrays may
be shorter than 24 despite an existing sink comment describing a fixed set.
The sink does not reindex retained joints. Consumers must verify required unique
indices and reject missing joints.

Positions are metres, quaternion wire order is xyzw. Native body locate queries
`current_play_space()` at OpenXR predicted display time and copies position and
rotation without an axis/basis conversion. XrTrackingSource labels the container
`godot_world`, while controllers pass through TrackingProvider's world transforms.
This label alone does not prove body/controller alignment under a translated or
rotated XROrigin. Joint rotations are runtime joint poses in the locate reference
space, not parent-relative bone rotations. The source does not define a vendor
per-bone local-axis/rest-pose specification; that part of the contract is
unverified and must be established from vendor specification and real traces.
`godot_xr_body_tracker_v1` is a distinct 87-index set, not pico_bd_24.

OpenXR flags are orientation valid=1, position valid=2, orientation tracked=4,
position tracked=8. The current sink sets wire joint.tracked and pose.valid from
`flags!=0`, so these convenience booleans do not prove all four flags. Require the
relevant validity/tracked bits explicitly. Body.active means successful locate;
tracking service separately gates usable samples by status/span and confirmation.
`body_flags = status | (message << 8) | (all_tracked << 16)`; status 0 invalid,
1 valid, 2 limited. Missing/failed/gated body returns null; missing controllers or
invalid poses are preserved by the host SDK, without earlier-sample substitution.

Timestamp provenance is weaker than independent tracking freshness:

- At the historical `bc58ca` candidate, body was refreshed about 30 Hz and
  cached between refreshes. Current `xr_state` opts into a fresh native locate
  every render frame at the UI-selected display cadence (see xr-client.md);
  compatibility consumers retain their prior configured cache.
  `body.sample_timestamp_ns` is that locate's predicted display time mapped
  to godot_ticks_ns, or Godot sampling tick fallback. This change supplies
  render-cadence queries, not an independent physical sensor-update clock.
- Native `source_timestamp_ns` is requested OpenXR predicted display time, not a
  measured physical tracking-update timestamp. V1 strips it and rewrites each
  body joint pose timestamp to body.sample_timestamp_ns. Distinct per-bone source
  sample clocks are therefore unsupported in v1.
- Both controller inputs are read during one render tick and stamped with the
  same SensorFrame timestamp; the v1 producer does not expose an independent
  per-controller hardware input clock. P0 preserves separately provided wire
  timestamps, but cannot create clocks absent from the producer.
- A later refresh/locate can advance timestamps while the runtime returns an
  unchanged old pose/input. Timestamp advancement alone cannot establish physical
  sample advancement or detect all frozen-runtime cases. Do not market this
  candidate as satisfying independent freeze detection. Runtime status, flag
  validity, tracking-service generation/loss and required-joint presence are
  available invalidation signals; not all of these appear on v1 wire.

TrackingSessionService resets cached tracking when its readiness/generation
changes, and rejects unusable samples. Reconnect resets SDK connection generation
and input baselines. Wire v1 does not carry an explicit recenter/loss epoch; a
reference-space/recenter change within one connection is not identified by SDK
connection generation. Recenter alignment, frozen-but-valid samples and exact
loss/recovery observability remain physical acceptance blockers.

## Executable QA preparation (not run as device acceptance)

There is no ADB headset on ubuntu and no passing claw/qa-artifacts report. Release
SOP forbids release APK/tag/push/publication without that gate. Do not fabricate
QA artifacts from host fixtures. A same-source QA channel build is distinct from
formal release: after a device is available, use the existing `make build-pico-test`
and `make build-quest-test` targets and module harness; never headless runtime.
Record the exact source SHA, APK sha256, displayed version/commit, Godot 4.5.1,
Android/firmware/model and runtime extensions. The pinned PICO loader is
3.0.0-20250422 (sha256 in Makefile.addons); supported model/firmware cannot be
certified from that loader version. No candidate APK hash is presently available.

1. In an isolated worktree at the candidate SHA, build the QA preset, retain its
   export log and reject all parse/script errors. Install to an explicitly
   selected serial with `adb -s SERIAL install --no-incremental APK`. Keep
   APK/source hashes beside the report, never borrow an APK from another baseline.
2. Request streams head/controllers/body through public BridgeConfig. Connect a
   supported PICO, pair/wear Motion Trackers, open the Teleop system tracking
   settings, run PICO Body Calibration, and confirm tracking readiness. Record
   model/firmware, extension support and diagnostics. For Quest, verify its own
   joint_set rather than assuming PICO enum compatibility.
3. Capture raw host TCP traffic, for example `tcpdump -i any -s 0 -w trace.pcap
   'tcp port 63901'`, and `adb -s SERIAL logcat` in a parallel terminal. Also
   retain decoded XrStateFrame JSON plus receipt metadata for each public reader.
   Capture neutral, left/right grip+A/B, ABXY, moving wrists/neck, body pause,
   occlusion/recovery, controller loss, recenter, disconnect/reconnect. These
   must be actual device actions and actual wire bytes, never synthetic peers.
4. Replay the extracted wire containers to Rust/Python/C++ public readers and
   compare context/presence/levels, sample clocks, flags, joints and grouping.
   Replay checks reader parity; only the source trace supplies device evidence.
   Confirm body/controllers share the documented basis under XROrigin/recenter,
   and resolve the 20/21 vs 22/23 mapping/local joint axes before acceptance.
5. Run existing device suites, including `cicd/xr_module_harness.sh --platform
   pico --suite teleop.settings` and the Pico body status/device tests. Archive
   original trace/APK/log hashes and write measured status for every case. Only
   complete genuine PASS QA artifacts may unlock formal release.

Development Thor .237 builds/tests are host loopback acceptance only. Robot .64
is binary-deployment-only; no source/build/install-to-shared-environment or
actuation is performed by this task. Actual robot deployment/runtime acceptance,
PICO/Quest traces and a formal public immutable SDK dependency remain separate
gates. Downstream DDS/IPC failures have no established SDK attribution.
