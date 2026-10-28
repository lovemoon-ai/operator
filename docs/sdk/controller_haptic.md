# Controller feedback through Blueprint

Use `controller_haptic` for host-triggered physical feedback, independently of
pause-ghost rendering. The [generated reference](../blueprint/components/controller_haptic.md)
contains the canonical properties, bindings and compiled Python/Rust/C++ examples.
The SDK version is `1.1.0-rc.1`; use the implementation commit as a source pin
until this feature is released. Local schema support never establishes APK support.

In Rust, `XrSession::stats()?.peer_capabilities` contains the **current headset's
actual Hello**, and is empty offline. Require `stats.connected`,
`stats.blueprint_supported`, and `blueprint_controller_haptic_v1` before adding
feedback. Re-evaluate on each `generation` / `connection_generation` change.
See [`controller_haptic.rs`](../../rust/crates/operator/examples/controller_haptic.rs):

```sh
cd rust
cargo run -p operator-xr --example controller_haptic
```

The equivalent Python host is
[`controller_haptic.py`](../../python/examples/controller_haptic.py). Both send a
silent baseline first, then request left, right and both separately, and stop
when the connection generation changes. Run only with an idle headset and a
wearer who can confirm the actual tactile effect. These examples never install
or launch the APK or change robot safety/resume logic.

The bridge also gates outgoing haptics per connection on the real Hello:
it removes unsupported haptic declarations and their **exclusive** state keys
on initial delivery and subsequent Blueprint/state updates. Keys shared with
retained components remain. Peers with different spec hashes still receive
`blueprint_v1`; `blueprint_pause_ghost_v1` and the host's existing line fallback
remain independent. `retain_supported` describes local schema knowledge only.
C++ can read `peer_capabilities` from the session stats JSON; the generated
reference's C++ publisher example uses the same canonical schema.

`pulse` accepts integral JSON numbers in `[-9007199254740991, 9007199254740991]`;
`1.0` is integral, `true` is not. The range is exact across JSON/Godot doubles.
Nonfinite numbers, fractions, bad types and out-of-range fields reject the
snapshot atomically, retaining the previous baseline. Omitted pulse values do
not reset it. Each observed valid change submits once with the same state’s
latest parameters; skipped values are never replayed. Same-side submissions
replace the current OpenXR action output immediately, in Blueprint array order;
the last eligible changed component wins. No queue or periodic timer is created.
A hardware pulse already submitted may finish within its bounded duration.

Every accepted Blueprint (even an identical ID/revision resend) rebuilds the
instances. First state, recreation, clear, reconnect, and host/generation change
establish fresh silent baselines. Disabled/hidden/suspended/untracked/gesture
samples consume tokens; recovery cannot replay them. UI haptic behavior remains
unchanged. Software checks do not establish OpenXR replacement behavior or
wearer-perceived left/right independence; both require real-device acceptance.
