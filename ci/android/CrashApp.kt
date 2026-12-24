package com.laserarena.laser_arena

import android.app.Application
import java.io.File

/** Saves any crash to a file so the next launch can show it on screen. */
class CrashApp : Application() {
    override fun onCreate() {
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { t, e ->
            try {
                File(filesDir, "crash.txt").writeText(android.util.Log.getStackTraceString(e))
            } catch (_: Throwable) {}
            Focus.stop(this)
            previous?.uncaughtException(t, e)
        }
        super.onCreate()
    }
}
