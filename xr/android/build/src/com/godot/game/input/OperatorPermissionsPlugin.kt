package com.godot.game.input

import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import java.util.ArrayDeque

/** Serializes runtime permission UI across tracking, capture and QR scanning.
 * All queue state and Android permission calls run on the activity's UI thread.
 */
class OperatorPermissionsPlugin(godot: Godot) : GodotPlugin(godot) {
    private val handler = Handler(Looper.getMainLooper())
    private val pending = ArrayDeque<String>()
    private val attempted = mutableSetOf<String>()
    private var active: String? = null
    private var xrReady = false
    private var resumed = false
    private var activeLostFocus = false

    override fun getPluginName() = "OperatorPermissionsPlugin"

    override fun getPluginSignals() = setOf(
        SignalInfo("permission_result", String::class.java, Boolean::class.javaObjectType)
    )

    @UsedByGodot
    fun request_xr_permissions() {
        handler.post {
            val current = activity ?: return@post
            // Replace the vendor addon's startup batch with the same manifest-
            // declared XR permissions, requested individually after VST starts.
            @Suppress("DEPRECATION")
            val declared = current.packageManager.getPackageInfo(
                current.packageName, PackageManager.GET_PERMISSIONS
            ).requestedPermissions?.toSet() ?: emptySet()
            XR_PERMISSIONS.filter { declared.contains(it) }.forEach { enqueue(it) }
            schedulePump()
        }
    }

    @UsedByGodot
    fun request_runtime_permissions(permissions: Array<String>) {
        handler.post {
            permissions.forEach { enqueue(it) }
            schedulePump()
        }
    }

    @UsedByGodot
    fun set_xr_ready() {
        handler.post {
            xrReady = true
            schedulePump()
        }
    }

    private fun enqueue(permission: String) {
        if (permission == active || pending.contains(permission) || attempted.contains(permission)) return
        pending.addLast(permission)
    }

    private fun granted(permission: String): Boolean {
        val current = activity ?: return false
        return ContextCompat.checkSelfPermission(current, permission) == PackageManager.PERMISSION_GRANTED
    }

    private val pumpTask = Runnable { pump() }

    private fun schedulePump() {
        // Polling readiness must neither bypass the gap between dialogs nor
        // keep postponing an already scheduled request.
        if (!handler.hasCallbacks(pumpTask)) handler.postDelayed(pumpTask, 350)
    }

    private fun pump() {
        val current = activity ?: return
        if (!xrReady || !resumed) return
        val requested = active
        if (requested != null) {
            // Recover vendor callbacks lost across activity pause/resume.
            if (!current.hasWindowFocus()) activeLostFocus = true
            if (granted(requested)) {
                finish(requested, true)
            } else if (activeLostFocus && current.hasWindowFocus()) {
                finish(requested, false)
            } else {
                schedulePump()
            }
            return
        }
        if (pending.isEmpty()) return
        if (!current.hasWindowFocus()) {
            schedulePump()
            return
        }
        val permission = pending.removeFirst()
        attempted.add(permission)
        if (granted(permission)) {
            report(permission, true)
            schedulePump()
            return
        }
        active = permission
        activeLostFocus = false
        Log.i(TAG, "Requesting $permission")
        try {
            ActivityCompat.requestPermissions(current, arrayOf(permission), REQUEST_CODE)
            schedulePump()
        } catch (error: RuntimeException) {
            Log.w(TAG, "Unable to request $permission", error)
            finish(permission, false)
        }
    }

    override fun onMainRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String?>?, grantResults: IntArray?
    ) {
        if (requestCode != REQUEST_CODE) return
        handler.post {
            val permission = active ?: return@post
            // A grant poll may finish before its callback is dispatched.
            // Never let an old callback finish the next queued request.
            if (permissions?.contains(permission) != true) return@post
            finish(permission, granted(permission))
        }
    }

    override fun onMainPause() {
        resumed = false
        if (active != null) activeLostFocus = true
        handler.removeCallbacks(pumpTask)
    }

    override fun onMainResume() {
        resumed = true
        handler.post { schedulePump() }
    }

    private fun finish(permission: String, allowed: Boolean) {
        active = null
        report(permission, allowed)
        schedulePump()
    }

    private fun report(permission: String, allowed: Boolean) {
        Log.i(TAG, "Completed $permission granted=$allowed")
        emitSignal("permission_result", permission, allowed)
    }

    override fun onMainDestroy() {
        handler.removeCallbacksAndMessages(null)
        pending.clear()
        super.onMainDestroy()
    }

    companion object {
        private const val TAG = "OperatorPermissions"
        private const val REQUEST_CODE = 8642
        // Godot OpenXR Vendors 4.3.1 Constants.kt, plus PICO hand tracking.
        private val XR_PERMISSIONS = listOf(
            "com.picovr.permission.HAND_TRACKING",
            "com.picovr.permission.EYE_TRACKING",
            "com.picovr.permission.FACE_TRACKING",
            "com.picovr.permission.SPATIAL_DATA",
            "com.oculus.permission.BODY_TRACKING",
            "com.oculus.permission.EYE_TRACKING",
            "com.oculus.permission.FACE_TRACKING",
            "com.oculus.permission.USE_SCENE",
            "android.permission.EYE_TRACKING_COARSE",
            "android.permission.EYE_TRACKING_FINE",
            "android.permission.FACE_TRACKING",
            "android.permission.HAND_TRACKING",
            "android.permission.SCENE_UNDERSTANDING_COARSE",
            "android.permission.SCENE_UNDERSTANDING_FINE"
        )
    }
}
