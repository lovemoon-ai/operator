// Cross-plugin contract for high-rate spatial capture data.
//
// Why this exists: encoded RGB packets (~30 fps stereo) and depth frames (raw
// GRAY16LE at ~5 fps, ~200 KB each) need to flow from the provider plugin to
// the muxer plugin without round-tripping through GDScript Variants on every
// frame. The contract is a tiny Kotlin/JVM jar that both AARs depend on, so a
// provider can invoke `SpatialDataSink.onRgbPacket(...)` on the muxer's
// implementation directly via a normal Kotlin method call.
//
// Lifecycle / threading:
//   * Configuration calls (onRgbCsd, onDepthMetadata) happen once per session
//     on the provider's setup thread. Implementations must be re-entrant w.r.t.
//     a single thread but need not be thread-safe across configure calls.
//   * onRgbPacket / onDepthFrame / onAudioPacket are called on the producer's
//     encoder or capture thread (MediaCodec output thread, AudioCapture drain
//     thread, or the OpenXR depth callback's deferred queue). Implementations
//     should enqueue and return quickly (the current muxer's IO thread already
//     does exactly this).
//   * ByteBuffers passed to onRgbPacket are typically direct MediaCodec output
//     buffers whose backing memory is valid only until the call returns; the
//     sink MUST copy out before suspending.
//
// Versioning: append-only. New methods get a `default` implementation so older
// muxers stay compatible with newer providers and vice versa. Bump
// CONTRACT_VERSION on every API surface change; sinks override
// `contractVersion` to declare which revision they implement, and the host can
// reject mismatches at bind time.
//
// What is intentionally NOT here: low-rate streams (head/controller/hand
// pose, controller input) flow through plain GDScript signals -- the per-frame
// payload is tiny and the GDScript convenience is worth the variant cost. This
// contract is reserved for the bytes-per-second hot paths.

package com.spatialmp4.contract

import java.nio.ByteBuffer

// Bumped to 3 alongside spatial audio recording: the contract gains an audio
// hot-path (onAudioCsd / onAudioPacket) plus matching SessionConfig flags so
// the provider can hand a MediaCodec-encoded AAC stream to the muxer without
// going through GDScript. The same SessionConfig also carries device identity
// fields added in Stage 2 metadata work.
// The interface methods are append-only with default implementations, but
// SessionConfig is still a Kotlin data class: provider and muxer AARs should
// be built against the same contract.jar.
//
// Bumped to 4 alongside body tracking in the mp4: SessionConfig gains
// `bodyJointsExpected` so the muxer can pre-allocate the `mett` body-joints
// track (handler `spatialmp4:body_joints:body`, HJNT-layout payload). The
// per-frame payload still flows through GDScript (low rate, ~30 Hz) -- only
// the session flag crosses this contract.
//
// Bumped to 5 alongside self-contained ego MP4 Phase 1: providers can embed
// one-shot operator static JSON (Camera2 characteristics + Android timebase)
// and per-RGB-frame index JSON into `mett` tracks.
//
// Bumped to 6 alongside selectable RGB video codecs: RgbStreamConfig gains a
// `codec` tag ("hevc" or "h264") so muxers can tag the MP4 video track with
// the actual MediaCodec output family.
//
// Compatibility matrix:
//   * v2 provider <-> v2 muxer: audio absent on both sides, unchanged.
//   * v3 provider <-> v3 muxer: audio packets flow over onAudioCsd /
//     onAudioPacket when SessionConfig.audioExpected is true.
//   * v4 provider <-> v4 muxer: a body-joints mett track is created when
//     SessionConfig.bodyJointsExpected is true.
//   * v5 provider <-> v5 muxer: operator_static and rgb_frame_index JSON
//     payloads are embedded in MP4 timed metadata tracks.
//   * v6 provider <-> v6 muxer: RGB packets may be HEVC or H.264; the codec
//     tag travels with the RGB CSD config.
//   * Mixed AARs with different embedded contract.jar revisions are unsupported;
//     rebuild the plugins together instead of relying on Kotlin data-class
//     constructor compatibility.
const val CONTRACT_VERSION: Int = 6

enum class RgbVideoCodec(val tag: String) {
    HEVC("hevc"),
    H264("h264");

    companion object {
        fun normalize(raw: String?): String {
            val normalized = raw.orEmpty().trim().lowercase()
            return when (normalized) {
                "h264", "h.264", "avc", "video/avc" -> H264.tag
                "hevc", "h265", "h.265", "video/hevc" -> HEVC.tag
                else -> HEVC.tag
            }
        }
    }
}

/**
 * Per-camera intrinsics + extrinsics + lens distortion, used both for RGB
 * cameras and the depth sensor. `extrinsics3x4` is a 12-element row-major
 * matrix (identity = 1,0,0,0, 0,1,0,0, 0,0,1,0). `distortion` carries up to 5
 * Brown coefficients; pad with zeros when the sensor reports fewer.
 *
 * Width/height refer to the sensor itself (e.g. 320x320 for Quest 3 env depth);
 * the muxer uses them when packing per-stream metadata boxes.
 */
data class Intrinsics(
    val fx: Double,
    val fy: Double,
    val cx: Double,
    val cy: Double,
    val extrinsics3x4: List<Double>,
    val distortion: List<Double>,
    val width: Int,
    val height: Int
) {
    init {
        require(extrinsics3x4.size == EXTRINSICS_LEN) {
            "extrinsics3x4 must have $EXTRINSICS_LEN entries, got ${extrinsics3x4.size}"
        }
        require(distortion.size <= DISTORTION_MAX_LEN) {
            "distortion may have at most $DISTORTION_MAX_LEN entries, got ${distortion.size}"
        }
    }

    companion object {
        const val EXTRINSICS_LEN: Int = 12
        const val DISTORTION_MAX_LEN: Int = 5
        val IDENTITY_EXTRINSICS: List<Double> = listOf(
            1.0, 0.0, 0.0, 0.0,
            0.0, 1.0, 0.0, 0.0,
            0.0, 0.0, 1.0, 0.0
        )
    }
}

/**
 * Whole-session description handed to [SpatialDataSink.startSession] once per
 * capture. Provider-side code (Camera2 + RGB encoder + storage helper) is
 * responsible for resolving the output paths, the per-camera intrinsics, and
 * the master clock anchors before invoking; the muxer treats this as an
 * opaque "start the writer with these parameters" message and never reads
 * back any of these fields afterwards.
 */
data class SessionConfig(
    val partialPath: String,
    val finalPath: String,
    val sessionStartUnixUs: Long,
    val sessionStartGodotTicksUs: Long,
    val rgbWidth: Int,
    val rgbHeight: Int,
    val rgbFps: Int,
    val rgbCameraCount: Int,
    val depthExpected: Boolean,
    val headPoseExpected: Boolean,
    val controllerPoseExpected: Boolean,
    val handJointsExpected: Boolean,
    val controllerInputExpected: Boolean,
    val rgbIcam: ByteArray,
    val rgbEcam: ByteArray,
    val rgbDstr: ByteArray,
    // Device identity, captured at session start so every produced mp4 carries
    // the headset model in its moov/udta metadata. `deviceType` is the
    // normalised short id ("pico" / "quest3" / "quest3s" / ...), while
    // the raw Build.MODEL / Build.MANUFACTURER strings are forwarded verbatim
    // for tooling that prefers them. Empty strings are tolerated; the muxer
    // simply skips writing the corresponding metadata key.
    val deviceType: String = "",
    val deviceModel: String = "",
    val deviceManufacturer: String = "",
    // ---- v3 spatial audio fields (see CONTRACT_VERSION above) -----------
    // audioExpected gates the muxer audio track: when false the writer
    // never allocates an AAC stream and any stray onAudioPacket is dropped.
    // audioChannelLayoutCode encodes the channel layout that the *encoder*
    // produces (see AudioChannelLayout for the enum/int mapping). The muxer
    // uses it to tag the audio track's stream metadata so a downstream
    // player can distinguish e.g. true FOA from generic 4-channel PCM.
    val audioExpected: Boolean = false,
    val audioChannelLayoutCode: Int = AudioChannelLayout.STEREO.code,
    // ---- v4 body tracking field (see CONTRACT_VERSION above) ------------
    // When true the muxer creates the `mett` body-joints track up front so
    // GDScript-side writeBodyJointsPayload calls have somewhere to land.
    // Defaults to false so Quest providers (no BD body tracking) stay
    // source-compatible without touching their SessionConfig call sites.
    val bodyJointsExpected: Boolean = false
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is SessionConfig) return false
        return partialPath == other.partialPath &&
            finalPath == other.finalPath &&
            sessionStartUnixUs == other.sessionStartUnixUs &&
            sessionStartGodotTicksUs == other.sessionStartGodotTicksUs &&
            rgbWidth == other.rgbWidth &&
            rgbHeight == other.rgbHeight &&
            rgbFps == other.rgbFps &&
            rgbCameraCount == other.rgbCameraCount &&
            depthExpected == other.depthExpected &&
            headPoseExpected == other.headPoseExpected &&
            controllerPoseExpected == other.controllerPoseExpected &&
            handJointsExpected == other.handJointsExpected &&
            controllerInputExpected == other.controllerInputExpected &&
            rgbIcam.contentEquals(other.rgbIcam) &&
            rgbEcam.contentEquals(other.rgbEcam) &&
            rgbDstr.contentEquals(other.rgbDstr) &&
            deviceType == other.deviceType &&
            deviceModel == other.deviceModel &&
            deviceManufacturer == other.deviceManufacturer &&
            audioExpected == other.audioExpected &&
            audioChannelLayoutCode == other.audioChannelLayoutCode &&
            bodyJointsExpected == other.bodyJointsExpected
    }

    override fun hashCode(): Int {
        var result = partialPath.hashCode()
        result = 31 * result + finalPath.hashCode()
        result = 31 * result + sessionStartUnixUs.hashCode()
        result = 31 * result + sessionStartGodotTicksUs.hashCode()
        result = 31 * result + rgbWidth
        result = 31 * result + rgbHeight
        result = 31 * result + rgbFps
        result = 31 * result + rgbCameraCount
        result = 31 * result + depthExpected.hashCode()
        result = 31 * result + headPoseExpected.hashCode()
        result = 31 * result + controllerPoseExpected.hashCode()
        result = 31 * result + handJointsExpected.hashCode()
        result = 31 * result + controllerInputExpected.hashCode()
        result = 31 * result + rgbIcam.contentHashCode()
        result = 31 * result + rgbEcam.contentHashCode()
        result = 31 * result + rgbDstr.contentHashCode()
        result = 31 * result + deviceType.hashCode()
        result = 31 * result + deviceModel.hashCode()
        result = 31 * result + deviceManufacturer.hashCode()
        result = 31 * result + audioExpected.hashCode()
        result = 31 * result + audioChannelLayoutCode
        result = 31 * result + bodyJointsExpected.hashCode()
        return result
    }
}

/**
 * Channel layout the audio encoder hands to the muxer. We carry it as an int
 * code on the wire (data classes with enums cross AAR boundaries cleanly, but
 * the JNI/MediaCodec layer wants a primitive) and convert at the edges.
 *
 *   MONO                       — single channel.
 *   STEREO                     — L/R, front-facing.
 *   AMBISONICS_FOA_ACN_SN3D    — first-order ambisonics, ACN channel order
 *                                (W, Y, Z, X), SN3D normalization. This is
 *                                the layout Google's spatial-audio MP4 atom
 *                                set (SA3D/SAND) describes; for now we only
 *                                tag it via stream metadata, with a TODO to
 *                                write the proper SA3D box once the patched
 *                                FFmpeg gains an emitter.
 *   RAW_4CH                    — 4 channels in capture-device order, NOT
 *                                ambisonic. Provider produced raw mic-array
 *                                inputs (no beamforming) and the post-process
 *                                pass will convert offline.
 */
enum class AudioChannelLayout(val code: Int, val channelCount: Int, val tag: String) {
    MONO(0, 1, "mono"),
    STEREO(1, 2, "stereo"),
    AMBISONICS_FOA_ACN_SN3D(2, 4, "foa_acn_sn3d"),
    RAW_4CH(3, 4, "raw_4ch");

    companion object {
        fun fromCode(code: Int): AudioChannelLayout =
            values().firstOrNull { it.code == code } ?: STEREO
    }
}

/**
 * One-shot audio stream description, emitted as soon as the AAC encoder
 * produces its codec-specific data (AudioSpecificConfig blob in `csd`).
 * `sampleRateHz` and `channelCount` are the values actually used by the
 * encoder after the device may have ignored the requested rate.
 */
data class AudioStreamConfig(
    val sampleRateHz: Int,
    val channelCount: Int,
    val channelLayout: AudioChannelLayout,
    val csd: ByteArray
) {
    // ByteArray equality is reference-based in data classes; override so unit
    // tests / golden comparisons behave intuitively (mirrors RgbStreamConfig).
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is AudioStreamConfig) return false
        return sampleRateHz == other.sampleRateHz &&
            channelCount == other.channelCount &&
            channelLayout == other.channelLayout &&
            csd.contentEquals(other.csd)
    }

    override fun hashCode(): Int {
        var result = sampleRateHz
        result = 31 * result + channelCount
        result = 31 * result + channelLayout.hashCode()
        result = 31 * result + csd.contentHashCode()
        return result
    }
}

/**
 * One-shot RGB stream description, emitted as soon as the encoder produces its
 * codec-specific data. `codec` is "hevc" or "h264"; `cameras` carries one
 * Intrinsics per camera, in stereo SBS order (left, right).
 */
data class RgbStreamConfig(
    val width: Int,
    val height: Int,
    val fps: Int,
    val cameras: List<Intrinsics>,
    val csd: ByteArray,
    val codec: String = RgbVideoCodec.HEVC.tag
) {
    val camCount: Int get() = cameras.size

    // ByteArray equality is reference-based in data classes; override to value
    // equality so unit tests / golden comparisons behave intuitively.
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is RgbStreamConfig) return false
        return width == other.width &&
            height == other.height &&
            fps == other.fps &&
            cameras == other.cameras &&
            codec == other.codec &&
            csd.contentEquals(other.csd)
    }

    override fun hashCode(): Int {
        var result = width
        result = 31 * result + height
        result = 31 * result + fps
        result = 31 * result + cameras.hashCode()
        result = 31 * result + codec.hashCode()
        result = 31 * result + csd.contentHashCode()
        return result
    }
}

/**
 * The data interface a muxer (or any other consumer) implements; providers
 * invoke these methods directly across the Kotlin boundary, no Variant hop.
 *
 * `ptsNs` is always in the Godot ticks ns domain
 * (see [com.spatialmp4.contract.PtsDomain]). Providers are responsible for
 * folding XR / sensor clocks into this single domain.
 */
interface SpatialDataSink {
    /** Implementations override to declare which contract revision they speak. */
    val contractVersion: Int
        get() = CONTRACT_VERSION

    // ---- session lifecycle ------------------------------------------------

    /**
     * Stand up the underlying muxer (e.g. open the mp4 output, allocate the
     * native writer handle) using the resolved capture parameters. Returns
     * true on success; on false the sink must have logged via onError().
     * Default no-op so older v1 sinks remain bind-compatible (with a warning).
     */
    fun startSession(config: SessionConfig): Boolean = false

    /**
     * Drain and finalise the session. Returns the absolute path of the
     * produced asset, or an empty string on failure. Default no-op for v1
     * compatibility -- v2+ sinks must implement this for finishSession to
     * be a no-fallback path.
     */
    fun finishSession(): String = ""

    // ---- one-shot configuration -------------------------------------------

    /** Called once when the RGB encoder emits its codec-specific data. */
    fun onRgbCsd(config: RgbStreamConfig)

    /** Called once when the depth stream's first frame establishes its geometry. */
    fun onDepthMetadata(width: Int, height: Int, intrinsics: Intrinsics)

    // ---- hot streams -------------------------------------------------------

    /**
     * One encoded RGB packet. `data` is typically a direct ByteBuffer aliased
     * to a MediaCodec output buffer whose memory becomes invalid the moment
     * this call returns -- copy out before deferring work.
     */
    fun onRgbPacket(
        data: ByteBuffer,
        ptsNs: Long,
        durationNs: Long,
        isKeyframe: Boolean
    )

    /**
     * One depth frame's worth of bytes in the layout the muxer wants to
     * encode (today: GRAY16LE millimetres). The byte array is owned by the
     * provider but the sink is free to retain a reference -- the provider
     * does not reuse the buffer.
     */
    fun onDepthFrame(
        payload: ByteArray,
        ptsNs: Long,
        durationNs: Long
    )

    // ---- v3 audio hot path -------------------------------------------------
    //
    // Default no-ops keep v2 sinks bind-compatible. A v3 provider can call
    // onAudioCsd / onAudioPacket unconditionally; if the muxer is older the
    // bytes are dropped on the floor. The provider is responsible for
    // honouring SessionConfig.audioExpected and not invoking these when the
    // host disabled audio capture.

    /**
     * Called once when the AAC encoder emits its codec-specific data
     * (AudioSpecificConfig). Default no-op for v2 compatibility.
     */
    fun onAudioCsd(config: AudioStreamConfig) {}

    /**
     * One encoded AAC packet. `data` is typically a direct ByteBuffer aliased
     * to a MediaCodec output buffer whose memory becomes invalid the moment
     * this call returns -- copy out before deferring work. ptsNs is in the
     * same `godot_ticks_ns` domain as RGB; providers must anchor MediaCodec's
     * `presentationTimeUs` to that domain before invoking. Default no-op for
     * v2 compatibility.
     */
    fun onAudioPacket(
        data: ByteBuffer,
        ptsNs: Long,
        durationNs: Long,
        isKeyframe: Boolean
    ) {}

    /**
     * Called by a provider after it requested audio in [SessionConfig] but
     * cannot deliver AAC CSD/packets after all. Muxers should clear any pending
     * audio gate so the rest of the session can continue writing.
     */
    fun onAudioUnavailable(reason: String) {}

    // ---- v5 self-contained ego metadata ----------------------------------
    //
    // Default no-ops keep older sinks bind-compatible. Providers always send
    // these records to MP4 `mett` tracks so a raw MP4 can stand alone.

    /**
     * One-shot session-static JSON. The muxer writes it to the
     * `spatialmp4:operator_static:session` track at MP4 PTS=0.
     */
    fun onOperatorStaticMetadata(payload: ByteArray) {}

    /**
     * One RGB frame-index JSON payload for `eye` ("left" or "right"). ptsNs
     * is the Godot-ticks timestamp used for the corresponding MP4 RGB frame.
     */
    fun onRgbFrameIndex(
        eye: String,
        payload: ByteArray,
        ptsNs: Long,
        durationNs: Long
    ) {}

    // ---- optional hooks ----------------------------------------------------

    /** Forwarded by the provider so the host can show a single error path. */
    fun onError(message: String) {}
}

/**
 * Process-local fallback registry for Godot Android plugins that implement
 * [SpatialDataSink]. Some Godot plugin calls cannot reliably marshal one
 * singleton plugin object into another as an `Any?`; registering here gives
 * data producers a typed way to find the active sink without a direct module
 * dependency on every sink implementation.
 */
object SpatialDataSinkRegistry {
    @Volatile
    private var activeSink: SpatialDataSink? = null

    // Every sink that ever registered, in registration order. Lets a sink
    // that tees the local recorder find it without a module dependency.
    private val registered = java.util.concurrent.CopyOnWriteArrayList<SpatialDataSink>()

    @JvmStatic
    fun register(sink: SpatialDataSink) {
        if (sink !is FanoutSpatialDataSink) {
            registered.addIfAbsent(sink)
        }
        activeSink = sink
    }

    @JvmStatic
    fun unregister(sink: SpatialDataSink) {
        if (activeSink === sink) {
            activeSink = null
        }
    }

    @JvmStatic
    fun getActiveSink(): SpatialDataSink? = activeSink

    /**
     * The most recently registered sink other than [exclude] -- the local
     * recorder when [exclude] is a network sink that wants to tee it.
     */
    @JvmStatic
    fun findOtherSink(exclude: SpatialDataSink): SpatialDataSink? =
        registered.lastOrNull { it !== exclude }
}

/**
 * Feeds one provider session to several sinks, e.g. the local SpatialMP4
 * recorder and a live push sink in the same capture. The first sink is
 * primary: its start/finish results are the session's. A secondary sink that
 * fails to start is skipped (it has already reported through onError), so a
 * network failure never costs the local recording. Hot-path buffers are
 * handed to each sink as an independent duplicate() view so one sink reading
 * the buffer cannot move another's position. Timestamps pass through
 * unchanged.
 */
class FanoutSpatialDataSink(sinks: List<SpatialDataSink>) : SpatialDataSink {
    private val sinks: List<SpatialDataSink> = sinks.toList()

    @Volatile
    private var active: List<SpatialDataSink> = emptyList()

    init {
        require(this.sinks.isNotEmpty()) { "FanoutSpatialDataSink needs at least one sink" }
    }

    override val contractVersion: Int
        get() = sinks.minOf { it.contractVersion }

    /**
     * The sinks the running session started, primary first; empty outside a
     * session. A provider whose encoder already feeds one of them through
     * another path (PICO's native RGB pipeline writes the SpatialMP4 muxer
     * natively) uses this to reach only the others.
     */
    fun activeSinks(): List<SpatialDataSink> = active

    override fun startSession(config: SessionConfig): Boolean {
        val started = mutableListOf<SpatialDataSink>()
        sinks.forEachIndexed { index, sink ->
            if (sink.startSession(config)) {
                started += sink
            } else if (index == 0) {
                started.forEach { it.finishSession() }
                active = emptyList()
                return false
            }
        }
        active = started
        return true
    }

    override fun finishSession(): String {
        val finishing = active
        active = emptyList()
        var primaryResult = ""
        finishing.forEachIndexed { index, sink ->
            val result = sink.finishSession()
            if (index == 0) {
                primaryResult = result
            }
        }
        return primaryResult
    }

    override fun onRgbCsd(config: RgbStreamConfig) {
        active.forEach { it.onRgbCsd(config) }
    }

    override fun onDepthMetadata(width: Int, height: Int, intrinsics: Intrinsics) {
        active.forEach { it.onDepthMetadata(width, height, intrinsics) }
    }

    override fun onRgbPacket(data: java.nio.ByteBuffer, ptsNs: Long, durationNs: Long, isKeyframe: Boolean) {
        active.forEach { it.onRgbPacket(data.duplicate(), ptsNs, durationNs, isKeyframe) }
    }

    override fun onDepthFrame(payload: ByteArray, ptsNs: Long, durationNs: Long) {
        active.forEach { it.onDepthFrame(payload, ptsNs, durationNs) }
    }

    override fun onAudioCsd(config: AudioStreamConfig) {
        active.forEach { it.onAudioCsd(config) }
    }

    override fun onAudioPacket(data: java.nio.ByteBuffer, ptsNs: Long, durationNs: Long, isKeyframe: Boolean) {
        active.forEach { it.onAudioPacket(data.duplicate(), ptsNs, durationNs, isKeyframe) }
    }

    override fun onAudioUnavailable(reason: String) {
        active.forEach { it.onAudioUnavailable(reason) }
    }

    override fun onOperatorStaticMetadata(payload: ByteArray) {
        active.forEach { it.onOperatorStaticMetadata(payload) }
    }

    override fun onRgbFrameIndex(eye: String, payload: ByteArray, ptsNs: Long, durationNs: Long) {
        active.forEach { it.onRgbFrameIndex(eye, payload, ptsNs, durationNs) }
    }

    override fun onError(message: String) {
        sinks.forEach { it.onError(message) }
    }
}

/**
 * Canonical name of the timebase that every `ptsNs` in this contract uses.
 * Documenting it here saves every downstream from having to rediscover the
 * mapping; see [SpatialDataSink] for usage.
 */
object PtsDomain {
    const val NAME: String = "godot_ticks_ns"
    const val UNITS_PER_SECOND: Long = 1_000_000_000L
}
