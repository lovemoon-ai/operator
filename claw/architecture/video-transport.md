# Video Transport: TCP vs UDP

Scope: the Operator timed-video path that feeds the Blueprint `video_panel`
(and every other `LiveVideoView` consumer): `xr-bridge` video relay →
headset → MediaCodec → AHB. XRoboToolkit FPV compatibility is a separate
transport and is not covered here.

## Summary

- The TCP-only premise is out of date. UDP has been implemented end to end
  for a long time (`xr-bridge` UDP fan-out, `NLFR` fragments,
  `UdpVideoHandler`). It is selected by the descriptor feed's `transport`
  (`udp` / `auto`) plus a `udp_port`. The default is still `tcp`, and the
  Python SDK's `VideoFeedConfig` defaults to `transport="tcp"` with no
  `udp_port`, so Blueprint programs have been running on TCP.
- The existing UDP path was not usable. On a PICO 4 Ultra it lost about 20%
  of all video datagrams in the headset kernel (`RcvbufErrors`) because the
  socket was only read once per render tick. It also had no loss handling,
  no fallback, and no client expiry. This branch fixes those problems with
  small, isolated changes, and keeps UDP opt-in.
- **Recommendation: do not switch the default to UDP.** On the measured LAN,
  host send → decoded frame costs the same on both transports (p50 ≈ 23 ms,
  p95 ≈ 35–40 ms at 4 Mbps). UDP's real advantage is that it never delivers a
  stale backlog after a stall, where TCP showed 0.4–2.6 s tails. But
  without loss repair, UDP pays for that with a freeze of up to one GOP per
  loss, and that cost grows quickly with bitrate. Keep TCP as the default.
  Offer `transport: "auto"` as an opt-in for clean Wi-Fi at moderate
  bitrate. This branch also bounds the TCP stale backlog on the
  headset and in the relay. In the before/after measurement, the worst
  transport-caused frame age fell from 0.5–2 s to about 150 ms, with the
  median unchanged (see TCP Stale-Backlog Bound). Do not adopt RTP/SRTP,
  WebRTC, or QUIC now; reasons are under Alternatives.

## Latency Budget of the Current Path

Stages, in order. The "TCP-specific" column marks where the transport
choice matters.

| Stage | Where | Typical cost | TCP-specific |
| --- | --- | --- | --- |
| Capture + encode | robot / command source | encoder-dependent (x264 zerolatency ≈ 1 frame) | no |
| Annex-B parse, AU grouping | `video/source.rs`, `nal.rs` | < 1 ms | no |
| Broadcast hand-off | `broadcast::channel(128)` | ~0 unless lagged | no |
| Kernel send queue | `SO_SNDBUF` 256 KiB (Linux doubles it to 512 KiB) | 0 on a clean link; **up to ~1 s of 4 Mbps video** when Wi-Fi stalls | **yes** |
| Retransmission / head-of-line blocking | TCP | one lost segment delays all later bytes by ≥ 1 RTT (RTO ≥ 200 ms on a tail loss) | **yes** |
| Wi-Fi airtime + L2 retries | AP ↔ headset | 2–10 ms, jittery; PICO power save adds bursts | both |
| Receive poll | `_process` at render rate (72–90 Hz) | 0–14 ms, ~6 ms average | both |
| Drain/parse caps | TCP: 256 KiB and 2 ms per tick; UDP: datagram cap | an IDR can need several ticks on TCP | TCP cap, UDP cap |
| Reassembly | UDP only | was a per-byte GDScript copy (ms per IDR); now native `append_array` | UDP |
| Decoder queue + decode | `KotlinVideoDecoderPlugin` (`KEY_LOW_LATENCY`) | 5–15 ms on PICO 4 Ultra at 720p | no |
| AHB import → display | `LiveVideoView` | next render frame | no |

Protections that already exist on the TCP path bound the worst case but do
not remove it:

- `TCP_NODELAY` is set, so Nagle is not a factor.
- The relay drops packets older than 500 ms (`TCP_MAX_PACKET_AGE`) and
  aborts clients blocked for 1 s (`TCP_WRITE_TIMEOUT`). The headset then
  reconnects and restarts at a clean GOP.
- `send_ns` is stamped immediately before the write, so the `bridge_to_ahb`
  metric does include kernel send-queue wait and retransmission.

On a clean LAN, TCP and UDP should cost about the same: the transport is a
few milliseconds out of a 40–70 ms glass-to-glass budget. The difference
shows up in the **tail**. With TCP, one Wi-Fi hiccup queues every later
frame behind the lost segment, and the backlog then drains at link rate. The
operator sees motion that is hundreds of milliseconds old until the 500 ms
stale gate or the 1 s abort fires. With UDP, a loss costs the frames up to
the next keyframe (the picture freezes on the last good frame), and every
frame that does arrive is fresh.

## Alternatives

| Option | Latency | Loss recovery | Keyframes | NAT / LAN / USB | Complexity |
| --- | --- | --- | --- | --- | --- |
| TCP (current default) | good median, bad tail (HOL, send queue) | reliable, but late data is still delivered | only on join / stale reset | works everywhere, including `adb reverse` | done |
| **Custom UDP + `NLFR` (existing)** | best tail; no queueing | none; freeze until the next IDR (bounded by GOP) | relies on the source GOP; no IDR request | LAN only; client registers with Hello; no `adb reverse` | small: already exists, needed hardening |
| RTP/RTCP (RFC 6184) | same as UDP | NACK/PLI via RTCP feedback | PLI/FIR, only if the encoder can honour it | same as UDP | medium; standard tooling (GStreamer, ffmpeg) |
| WebRTC | same as UDP + jitter buffer (adds 10–50 ms unless tuned) | NACK, FEC, PLI, congestion control | PLI/FIR | ICE traverses NAT | large: signalling, DTLS, an Android native stack |
| QUIC datagrams / streams | streams: per-stream HOL only; datagrams ≈ UDP | streams: reliable; datagrams: none | app-defined | single UDP port, encrypted, NAT-friendly | large: new dependency on both sides, no Godot binding |
| SRT | ARQ within a latency window | bounded retransmit | app-defined | caller/listener | medium; ffmpeg has it, headset side does not |

Why not RTP/WebRTC/QUIC now:

- Their main benefit over plain UDP is loss **repair** (NACK/PLI/FEC). A
  NACK retransmit costs one RTT (~5–50 ms on Wi-Fi) and is only worth it if
  the frame is still in time. PLI needs an encoder that can emit an IDR on
  demand. Most Operator sources cannot: RTSP feeds are ffmpeg stream copy,
  and command sources are opaque processes. Without that, RTCP feedback
  would recover no faster than the source GOP, which is what the hardened
  UDP path already does.
- They add large dependencies on the headset (Godot has no RTP, WebRTC
  media, or QUIC stack that feeds MediaCodec) and change the wire protocol
  that `operator_xr`, `xr-bridge`, and third-party hosts already speak.
- The deployment is a single LAN (a robot or workstation next to the
  operator). NAT traversal is not needed; Live Feed covers cloud use.

Revisit RTP-style feedback when a source that owns its encoder (for example
a robot-side NVENC/V4L2 encoder) can honour a keyframe request. The natural
next step would then be a `KeyReq` datagram on the existing UDP socket, not
a new protocol.

## What This Branch Changes

UDP stays opt-in. TCP is unchanged and remains the default and the fallback.

Headset (`xr/scripts/network/udp_video_handler.gd`):

- Adds a receive thread that drains the socket every 0.5 ms into a
  mutex-protected queue; parsing and reassembly stay on the main thread.
  Before this, the socket was read once per render tick (11–14 ms). The
  kernel buffer, which GDScript cannot enlarge, overflowed on every
  keyframe burst: 19–20% of datagrams were dropped in the baseline
  measurement.
- Binds `PacketPeerUDP` with a 4 MiB ring. Godot's default is 64 KiB, and
  datagrams that do not fit are silently discarded.
- Reassembles fragments with native `append_array` instead of a per-byte
  GDScript loop on the render thread.
- Emits only complete access units, concatenated into one packet, so
  `LiveVideoView` can never splice NALs from different frames.
- Loss gating. Any loss (fragment timeout, reassembly overflow, a missing
  NAL, or a `frame_id` gap) holds back inter frames until the next IDR/IRAP.
  Parameter-set-only units still pass. The HUD drop counter includes held
  frames.
- Sends `Bye` on disconnect. `Hello` every 5 s doubles as a keepalive.

Host session (`xr/scripts/session/host_session.gd`):

- `transport: auto` uses TCP for loopback hosts (`adb reverse` carries TCP
  only).
- `transport: auto` falls back to TCP if no UDP datagram arrives within 3 s
  (firewall, AP client isolation). The fallback is sticky for the ctrl
  session. `transport: udp` stays strict.
- The feed codec reaches the UDP handler so keyframe detection is correct
  for HEVC.

Relay (`rust/crates/xr-bridge/src/video/fanout.rs`):

- Refreshes registrations on each `Hello`, expires clients after 15 s
  without one, and unregisters on `Bye`. Previously a closed headset kept
  receiving the full stream forever, spending Wi-Fi airtime that other
  headsets share.
- On broadcast lag, restarts every UDP client at the next keyframe instead
  of sending P-frames with missing references.

The wire format is unchanged. An old headset with a new bridge works: its
Hello keepalive predates this change and it never sends `Bye`, so it expires
15 s after it stops. A new headset with an old bridge works too; the bridge
ignores `Bye`.

## TCP Stale-Backlog Bound

TCP delivers everything that queued up during a stall, so the operator used
to watch seconds-old motion afterwards. The relay's stale gate saw only the
time a packet waited inside the relay, not bytes already in the kernel send
queue or in the headset's receive buffer. This branch bounds that backlog at
both ends.

- Headset: `addons/live_video/stale_frame_gate.gd`. The gate measures each
  access unit's age on arrival (host `send_ns` minus the ctrl-session
  clock offset). It drops anything older than 150 ms, then keeps dropping
  inter frames until a fresh keyframe, so the decoder never sees a broken
  reference chain. Parameter sets always pass.
- Scope: `HostSession` enables the gate only for descriptor video from the
  ctrl host, whose clock `RobotClockSync` tracks. It disables the gate for
  pinned "Connect video" endpoints and when XRoboToolkit takes the decoder.
- Safety: the gate ignores implausible ages (> 10 s). If every unit looks
  stale for 3 s, it assumes the offset is wrong and disables itself until
  the next reset, so a bad sync cannot blank the picture.
- Relay: `SO_SNDBUF` drops from 256 KiB to 64 KiB (about 128 KiB
  effective, still above the bandwidth-delay product of 20 Mbps × 50 ms),
  and `TCP_MAX_PACKET_AGE` drops from 500 ms to 200 ms.

Before/after on the same PICO, TCP, measured in the same device-lock
session. Setup: 60 s per run, two rounds per bitrate, same unworn headset
as above; its periodic XR IDLE stalls act as natural stall injection. A
*transport* window is one whose headset-local `rx` max stays ≤ 200 ms, so
any excess comes from data arriving late. A *device* window is a
headset-local stall, which this change cannot address.

| Metric (per 60 s run) | Before | After |
| --- | --- | --- |
| bridge p50 / p95 (median window) | 22.7–24.7 / 38.2–41.7 ms | 23.0–24.6 / 37.4–40.3 ms |
| p90 of per-window max | 1295–1488 ms | 147–152 ms |
| Worst transport-caused frame age | 525–2015 ms | 149–163 ms |
| Transport windows > 500 ms | 1–3 | 0 |
| Device windows > 500 ms (not addressed) | 3–7 | 2–4 |
| Frames shown, 4 Mbps | 1361–1373 | 1298–1328 (−4%) |
| Frames shown, 12 Mbps | 1253–1377 | 1111–1203 (−12%) |
| Stale units dropped | 0 | 168–384 |

Reading:

- The typical latency is unchanged.
- The stale-backlog tail disappears. After a stall, the frame on screen
  is at most about 150 ms old at arrival, where before it could be 0.5–2 s
  old.
- The cost is visible in the frame counts: frames that used to be shown
  late are now skipped, and the picture holds up to one GOP while it
  waits for a fresh keyframe. A shorter GOP shortens that hold.

## Next Steps (not implemented)

1. If UDP should become the default later, move the receiver into the
   Kotlin decoder plugin (a `DatagramSocket` with a multi-MiB
   `SO_RCVBUF`, reassembly off the render thread). Pair it with sources
   that can honour a keyframe request, or with periodic intra refresh, so
   that a loss costs one frame instead of one GOP. The same keyframe
   request would shorten the stale-gate hold on TCP.
2. Headset-side receive → frame (p50 ≈ 13 ms, p95 ≈ 27 ms) is now larger
   than the network share. Render-tick polling and the PICO YUV upload
   path are the obvious candidates.

## Using It

Python SDK / Blueprint programs:

```python
VideoFeedConfig(
    name="head",
    command=(...),          # or rtsp_url=...
    tcp_port=12345,
    udp_port=12345,         # same number is fine; different protocol
    transport="auto",       # UDP on Wi-Fi, TCP through adb reverse / fallback
)
```

`xr-bridge` YAML: add `udp_port:` and `transport: auto` to the feed.

Choose a short GOP (0.5–1 s) for UDP feeds: the GOP is the recovery time
after a loss.

## Measurements

Measured with `cicd/09_video_transport_latency.sh`.

Setup:

- Source: ffmpeg testsrc2 1280x720@30 → x264 ultrafast/zerolatency, GOP
  30 → an `xr-bridge --video-only` command feed.
- Headset: PICO 4 Ultra (`PA9410MGL7150814G`, YUV upload path) over office
  Wi-Fi (host RTT 7–55 ms by ping, with PICO power save). Direct connect,
  no `adb reverse`.
- Each run: one fresh app launch, 5 s warm-up, then 30 s of per-second
  `[LiveVideo] latency window` lines. `bridge` = relay send stamp →
  decoded frame uploaded on the headset (clock-sync corrected). `rx` =
  headset receive → frame.
- The headset was not worn. The script holds it awake (proximity override
  plus `KEYCODE_WAKEUP`), but the XR session still drops into IDLE for
  1–2 s at a time. Windows where the headset-local `rx` max exceeds
  200 ms are excluded as device stalls; the table reports the medians of
  the remaining per-window statistics.
- *Base* is main's relay and handler, with only the latency-window log
  added. *Fix* is this branch.

| Bitrate | Build | Transport | bridge p50 | bridge p95 | worst window p95 | frames/s shown | headset UDP `RcvbufErrors` |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 4 Mbps | base | TCP | 21.9 ms | 40.1 ms | 1745 ms | 26.8 | – |
| 4 Mbps | base | UDP | 28.3 ms | 119.7 ms | 1805 ms | 22.2 | 3906 / 20167 (19%) |
| 4 Mbps | fix | TCP | 23.1 ms | 33.0 ms | 2604 ms | 28.7 | – |
| 4 Mbps | fix | UDP | 23.2 ms | 36.8 ms | 40 ms | 31 while flowing; 10 of 30 s had frames | 94 / 24205 (0.4%) |
| 4 Mbps | fix | auto (→UDP) | 27.8 ms | 45.3 ms | 384 ms | 19.6 | 317 / 23564 (1.3%) |
| 12 Mbps | base | TCP | 26.7 ms | 44.9 ms | 485 ms | 25.1 | – |
| 12 Mbps | base | UDP | 34.5 ms | 41.8 ms | 1635 ms | 27.1 (corrupted references) | 9789 / 49297 (20%) |
| 12 Mbps | fix | TCP | 24.4 ms | 38.0 ms | 150 ms | 27.9 | – |
| 12 Mbps | fix | UDP | 25.8 ms | 39.8 ms | 2528 ms | 9.2 | 1819 / 51123 (3.6%) |

Reading:

- On a clean link, the transport choice does not move the median or the
  typical p95. Both sit around 23–27 ms from host send to decoded frame,
  of which about 13 ms is headset-local.
- The multi-second TCP windows are backlog. While the app is stalled, TCP
  keeps queueing, then delivers the old frames in order (`rx` is normal
  while `bridge` reaches seconds). UDP drops that data instead. The
  earlier m4 session, which was not held awake, showed the same TCP
  pattern at 12 Mbps: 500–570 ms tails on both builds.
- Baseline UDP is broken: a fifth of all datagrams were lost in the
  kernel, and P-frames were decoded on top of missing references. With
  the receive thread, loss falls to 0.4–3.6%. Each loss still freezes the
  picture until the next IDR, so shown frames per second collapse as
  bitrate rises. Most remaining losses coincide with the XR session
  stalls, when the whole app, receive thread included, is descheduled.
- `transport_drops` and the frozen seconds make that trade-off visible on
  the HUD.

Run it again with:

```bash
flock /tmp/operator-device.lock bash cicd/09_video_transport_latency.sh \
    --serial <serial> --transports "tcp udp" --duration 30
```

## Not Covered

- Quest: no device was available. The code paths are platform-neutral, but
  Quest Wi-Fi power save has not been measured.
- Loss repair (NACK / keyframe request) and pacing of keyframe bursts.
- Multicast fan-out to several headsets.
