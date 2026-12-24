package com.laserarena.laser_arena

import android.app.NotificationManager
import android.app.NotificationManager.Policy
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.provider.Settings

/**
 * Focus mode: while the game is on screen the phone is on Do Not Disturb, so
 * calls and messages don't ring or pop up over it. Everything goes back to how
 * it was when the game leaves the screen. Alarms still work.
 */
object Focus {
    private var wifi: WifiManager.WifiLock? = null

    private fun nm(c: Context) = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    private fun prefs(c: Context) = c.getSharedPreferences("focus", Context.MODE_PRIVATE)

    fun granted(c: Context) = nm(c).isNotificationPolicyAccessGranted
    fun wanted(c: Context) = prefs(c).getBoolean("wanted", false)
    fun setWanted(c: Context, on: Boolean) {
        prefs(c).edit().putBoolean("wanted", on).commit()
        if (on) start(c) else stop(c)
    }

    /** Opens the phone's own permission screen, on this app's row when possible. */
    fun ask(c: Context) {
        val detail = Intent("android.settings.NOTIFICATION_POLICY_ACCESS_DETAIL_SETTINGS", Uri.parse("package:" + c.packageName))
        try {
            c.startActivity(detail)
        } catch (_: Exception) {
            c.startActivity(Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS))
        }
    }

    fun start(c: Context) {
        if (!wanted(c)) return
        try {
            if (wifi == null && Build.VERSION.SDK_INT >= 29) {
                val w = c.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                wifi = w.createWifiLock(WifiManager.WIFI_MODE_FULL_LOW_LATENCY, "laser-arena").apply { setReferenceCounted(false) }
            }
            wifi?.acquire()
        } catch (_: Exception) {}
        if (!granted(c)) return
        try {
            val m = nm(c)
            // the owner already has Do Not Disturb on: leave it exactly as it is
            if (m.currentInterruptionFilter != NotificationManager.INTERRUPTION_FILTER_ALL) return
            val old = m.notificationPolicy
            prefs(c).edit().putBoolean("on", true)
                .putInt("cat", old.priorityCategories).putInt("calls", old.priorityCallSenders).putInt("msgs", old.priorityMessageSenders)
                .putInt("vis", if (Build.VERSION.SDK_INT >= 28) old.suppressedVisualEffects else 0)
                .putInt("conv", if (Build.VERSION.SDK_INT >= 30) old.priorityConversationSenders else 0)
                .commit()
            m.notificationPolicy = if (Build.VERSION.SDK_INT >= 28) {
                Policy(
                    Policy.PRIORITY_CATEGORY_ALARMS or Policy.PRIORITY_CATEGORY_MEDIA, 0, 0,
                    Policy.SUPPRESSED_EFFECT_FULL_SCREEN_INTENT or Policy.SUPPRESSED_EFFECT_PEEK or
                        Policy.SUPPRESSED_EFFECT_LIGHTS or Policy.SUPPRESSED_EFFECT_AMBIENT or Policy.SUPPRESSED_EFFECT_STATUS_BAR
                )
            } else Policy(0, 0, 0)
            m.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_PRIORITY)
        } catch (_: Exception) {}
    }

    /** Safe to call any time; also repairs a session that ended in a crash. */
    fun stop(c: Context) {
        try { if (wifi?.isHeld == true) wifi?.release() } catch (_: Exception) {}
        val p = prefs(c)
        if (!p.getBoolean("on", false)) return
        try {
            if (granted(c)) {
                val m = nm(c)
                m.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_ALL)
                val cat = p.getInt("cat", 0); val calls = p.getInt("calls", 0); val msgs = p.getInt("msgs", 0)
                m.notificationPolicy = when {
                    Build.VERSION.SDK_INT >= 30 -> Policy(cat, calls, msgs, p.getInt("vis", 0), p.getInt("conv", 0))
                    Build.VERSION.SDK_INT >= 28 -> Policy(cat, calls, msgs, p.getInt("vis", 0))
                    else -> Policy(cat, calls, msgs)
                }
            }
            p.edit().putBoolean("on", false).commit()
        } catch (_: Exception) {}
    }
}
