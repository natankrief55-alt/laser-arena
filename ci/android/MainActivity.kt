package com.laserarena.laser_arena

import android.app.AlertDialog
import android.content.ClipData
import android.content.ClipboardManager
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import java.io.File

class MainActivity : FlutterActivity() {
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
