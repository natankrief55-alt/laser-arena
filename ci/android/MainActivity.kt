package com.laserarena.laser_arena

import android.app.AlertDialog
import android.content.ClipData
import android.content.ClipboardManager
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var eye: Eye? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        eye = Eye(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "laser_arena/focus").setMethodCallHandler { call, result ->
            when (call.method) {
                "granted" -> result.success(Focus.granted(this))
                "wanted" -> result.success(Focus.wanted(this))
                "set" -> { Focus.setWanted(this, call.arguments == true); result.success(null) }
                "ask" -> { Focus.ask(this); result.success(null) }
                "fps" -> {
                    // 0: whatever the screen can do
                    window.attributes = window.attributes.apply { preferredRefreshRate = (call.arguments as Int).toFloat() }
                    result.success(null)
                }
                "cameraFov" -> result.success(cameraFov())
                // camera pictures handed to the game are let go only after a collection here
                "tidy" -> { Thread { Runtime.getRuntime().gc() }.start(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    /** Horizontal field of view of the main back camera, degrees. */
    private fun cameraFov(): Double? = try {
        val m = getSystemService(CAMERA_SERVICE) as android.hardware.camera2.CameraManager
        val c = m.cameraIdList.map { m.getCameraCharacteristics(it) }
            .first { it.get(android.hardware.camera2.CameraCharacteristics.LENS_FACING) == android.hardware.camera2.CameraCharacteristics.LENS_FACING_BACK }
        val size = c.get(android.hardware.camera2.CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)!!
        val f = c.get(android.hardware.camera2.CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)!!.first()
        Math.toDegrees(2 * Math.atan(size.width / 2.0 / f))
    } catch (e: Exception) { null }

    override fun onDestroy() {
        eye?.stop()
        super.onDestroy()
    }

    override fun onStart() {
        super.onStart()
        Focus.stop(this) // in case the last session crashed
        Focus.start(this)
    }

    override fun onStop() {
        Focus.stop(this)
        super.onStop()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val f = File(filesDir, "crash.txt")
        if (f.exists()) {
            val text = f.readText()
            f.delete()
            AlertDialog.Builder(this)
                .setTitle("האפליקציה קרסה בפעם הקודמת")
                .setMessage(text.take(3000))
                .setPositiveButton("העתק") { _, _ ->
                    val cm = getSystemService(CLIPBOARD_SERVICE) as ClipboardManager
                    cm.setPrimaryClip(ClipData.newPlainText("crash", text))
                }
                .setNegativeButton("סגור", null)
                .show()
        }
    }
}
