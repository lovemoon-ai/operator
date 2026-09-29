package com.spatialmp4.picocapture

import android.util.Log
import com.spatialmp4.contract.FanoutSpatialDataSink
import com.spatialmp4.contract.Intrinsics
import com.spatialmp4.contract.RgbStreamConfig
import com.spatialmp4.contract.RgbVideoCodec
import com.spatialmp4.contract.SpatialDataSink
import com.spatialmp4.muxer.SpatialMp4MuxerPlugin
import java.nio.ByteBuffer

/**
 * JVM side of libpico_rgb_bridge: the second output of the native PICO RGB
 * pipeline (libpico_openxr, XR_PICO_camera_image -> NDK MediaCodec).
 *
 * The native pipeline hands the local SpatialMP4 recorder its packets
 * natively (spatialmp4_write_rgb_native). Every other sink of the session --
 * the live push sink, alone or teed next to the recorder -- only exists in the
 * JVM, so the pipeline also calls this bridge's C ABI and the packets arrive
 * here on the native camera thread, to be handed to those sinks through the
 * normal SpatialDataSink contract (the same calls Quest's StereoHevcEncoder
 * makes).
 */
object NativeRgbBridge {
    private const val TAG = "PicoNativeRgbBridge"

    private class Target(
        val sinks: List<SpatialDataSink>,
        val cameras: List<Intrinsics>
    )

    @Volatile private var target: Target? = null

    private val loaded: Boolean = try {
        System.loadLibrary("pico_rgb_bridge")
        true
    } catch (error: Throwable) {
        Log.e(TAG, "libpico_rgb_bridge unavailable; native PICO RGB reaches the local recorder only", error)
        false
    }

    /**
     * The sinks of a started session that the native pipeline does not feed
     * directly: everything except the SpatialMP4 muxer, whose writer already
     * receives the packets natively (feeding it here would write them twice).
     */
    fun jvmRgbSinks(sessionSink: SpatialDataSink): List<SpatialDataSink> {
        val sinks = if (sessionSink is FanoutSpatialDataSink) sessionSink.activeSinks() else listOf(sessionSink)
        return sinks.filterNot { it is SpatialMp4MuxerPlugin }
    }

    /**
     * Routes the next native RGB stream to [sinks]. Returns whether the bridge
     * is active, i.e. the native pipeline has a JVM output. An empty list
     * deactivates it (record-only sessions).
     */
    fun activate(sinks: List<SpatialDataSink>, cameras: List<Intrinsics>): Boolean {
        if (!loaded) {
            target = null
            return false
        }
        target = if (sinks.isEmpty()) null else Target(sinks.toList(), cameras.toList())
        val active = target != null
        nativeSetActive(active)
        Log.i(TAG, "native RGB JVM output ${if (active) "active for ${sinks.map { it.javaClass.simpleName }}" else "inactive"}")
        return active
    }

    fun deactivate() {
        if (loaded) {
            nativeSetActive(false)
        }
        target = null
    }

    @JvmStatic
    @Suppress("unused") // Called from libpico_rgb_bridge.
    fun onNativeRgbCsd(codec: String, csd: ByteArray, width: Int, height: Int, fps: Int): Boolean {
        val current = target ?: return false
        val config = RgbStreamConfig(
            width = width,
            height = height,
            fps = fps,
            cameras = current.cameras,
            csd = csd,
            codec = RgbVideoCodec.normalize(codec)
        )
        current.sinks.forEach { it.onRgbCsd(config) }
        return true
    }

    @JvmStatic
    @Suppress("unused") // Called from libpico_rgb_bridge.
    fun onNativeRgbPacket(data: ByteBuffer, ptsNs: Long, durationNs: Long, isKeyframe: Boolean): Boolean {
        val current = target ?: return false
        current.sinks.forEach { it.onRgbPacket(data.duplicate(), ptsNs, durationNs, isKeyframe) }
        return true
    }

    @JvmStatic
    private external fun nativeSetActive(active: Boolean)
}
