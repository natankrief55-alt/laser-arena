package com.laserarena.laser_arena

import android.app.Activity
import android.graphics.PointF
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Size
import androidx.annotation.OptIn
import androidx.camera.core.CameraSelector
import androidx.camera.core.ExperimentalGetImage
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.pose.Pose
import com.google.mlkit.vision.pose.PoseDetection
import com.google.mlkit.vision.pose.PoseLandmark
import com.google.mlkit.vision.pose.defaults.PoseDetectorOptions
import com.google.mlkit.vision.segmentation.Segmentation
import com.google.mlkit.vision.segmentation.SegmentationMask
import com.google.mlkit.vision.segmentation.selfie.SelfieSegmenterOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Looks for the player in the camera picture, away from the thread that draws
 * the game. The picture itself never leaves the camera's own memory: only the
 * points of the body and the colour of the shirt are handed over. Passing whole
 * pictures through the game copied over a megabyte several times for each one,
 * and the game stood still whenever the phone had to clean up after them.
 */
class Eye(private val activity: Activity, messenger: BinaryMessenger) {
    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var worker: ExecutorService? = null
    private var analysis: ImageAnalysis? = null
    private var tools: Tools? = null
    /** Searches the whole picture, and looks closer around the crosshair. */
    private class Tools {
        private fun pose() = PoseDetection.getClient(PoseDetectorOptions.Builder().setDetectorMode(PoseDetectorOptions.STREAM_MODE).build())
        val whole = pose()
        val near = pose()
        val outline = Segmentation.getClient(SelfieSegmenterOptions.Builder().setDetectorMode(SelfieSegmenterOptions.STREAM_MODE).enableRawSizeMask().build())
        var bytes = ByteArray(0) // the closer look, used again each time
        fun close() { whole.close(); near.close(); outline.close() }
    }

    @Volatile private var round = 0 // a late answer of an earlier game is dropped
    @Volatile private var lastAt = 0L

    init {
        EventChannel(messenger, "laser_arena/eye/people").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(args: Any?, s: EventChannel.EventSink?) { sink = s }
            override fun onCancel(args: Any?) { sink = null }
        })
        MethodChannel(messenger, "laser_arena/eye").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> start((call.argument<Int>("gap") ?: 60).toLong(), result)
                "stop" -> { stop(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    private fun start(gap: Long, result: MethodChannel.Result) {
        stop()
        val mine = ++round
        val coming = ProcessCameraProvider.getInstance(activity)
        coming.addListener({
            try {
                if (mine != round) { result.success(false); return@addListener }
                val provider = coming.get()
                val use = ImageAnalysis.Builder()
                    .setResolutionSelector(
                        ResolutionSelector.Builder()
                            .setResolutionStrategy(ResolutionStrategy(Size(1280, 720), ResolutionStrategy.FALLBACK_RULE_CLOSEST_LOWER_THEN_HIGHER))
                            .build()
                    )
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .build()
                val camera = provider.bindToLifecycle(activity as LifecycleOwner, CameraSelector.DEFAULT_BACK_CAMERA, use)
                // the game is locked to landscape
                val turn = (camera.cameraInfo.sensorRotationDegrees - 90 + 360) % 360
                val kit = Tools()
                val thread = Executors.newSingleThreadExecutor()
                worker = thread
                tools = kit
                analysis = use
                use.setAnalyzer(thread) { look(it, turn, gap, kit, mine) }
                result.success(true)
            } catch (e: Exception) {
                stop()
                result.error("eye", e.toString(), null)
            }
        }, ContextCompat.getMainExecutor(activity))
    }

    fun stop() {
        round++
        val use = analysis
        analysis = null
        if (use != null) {
            use.clearAnalyzer()
            try { ProcessCameraProvider.getInstance(activity).get().unbind(use) } catch (_: Exception) {}
        }
        val d = tools
        tools = null
        val w = worker
        worker = null
        if (d != null) try { w?.execute { d.close() } } catch (_: Exception) { d.close() }
        w?.shutdown()
    }

    @OptIn(ExperimentalGetImage::class)
    private fun look(proxy: ImageProxy, turn: Int, gap: Long, kit: Tools, mine: Int) {
        // the next picture comes only after this one is closed
        proxy.use {
            val picture = proxy.image
            val now = SystemClock.elapsedRealtime()
            if (picture == null || mine != round || now - lastAt < gap) return
            lastAt = now
            try {
                val whole = kit.whole.process(InputImage.fromMediaImage(picture, turn))
                // around the crosshair, half as wide as the picture
                val cw = proxy.width / 2 / 2 * 2
                val ch = minOf(proxy.height, cw * 3 / 4) / 2 * 2
                val cx = (proxy.width - cw) / 4 * 2
                val cy = (proxy.height - ch) / 4 * 2
                cut(proxy, cx, cy, cw, ch, kit)
                val part = InputImage.fromByteArray(kit.bytes, cw, ch, turn, InputImage.IMAGE_FORMAT_NV21)
                val near = kit.near.process(part)
                val outline = kit.outline.process(part)
                // none of the three may still be reading when the picture is given back
                try { Tasks.await(Tasks.whenAllComplete(whole, near, outline)) } catch (_: Exception) {}
                if (mine != round) return
                val side = turn == 90 || turn == 270
                val w = if (side) proxy.height else proxy.width
                val h = if (side) proxy.width else proxy.height
                val nw = if (side) ch else cw
                val nh = if (side) cw else ch
                val nx = (w - nw) / 2
                val ny = (h - nh) / 2
                val people = ArrayList<DoubleArray>()
                val shirts = ArrayList<DoubleArray?>()
                val legs = ArrayList<DoubleArray?>()
                val shoes = ArrayList<DoubleArray?>()
                for ((found, x, y) in listOf(Triple(whole, 0, 0), Triple(near, nx, ny))) {
                    if (!found.isSuccessful || found.result.allPoseLandmarks.isEmpty()) continue
                    val p = points(found.result, x, y, if (found === near) nw else w, if (found === near) nh else h)
                    people += p
                    shirts += shirt(proxy, turn, w, h, p)
                    legs += thighs(proxy, turn, w, h, p)
                    shoes += feet(proxy, turn, w, h, p)
                }
                val news = mapOf(
                    "w" to w, "h" to h, "age" to age(proxy.imageInfo.timestamp), "people" to people, "shirts" to shirts, "legs" to legs, "shoes" to shoes,
                    "outline" to if (outline.isSuccessful) small(outline.result) else null, "at" to listOf(nx, ny, nw, nh),
                )
                main.post { if (mine == round) sink?.success(news) }
            } catch (_: Exception) {}
        }
    }

    /** Copies a part of the picture into one block, the way the searchers take it. */
    private fun cut(proxy: ImageProxy, cx: Int, cy: Int, cw: Int, ch: Int, kit: Tools) {
        val size = cw * ch * 3 / 2
        if (kit.bytes.size != size) kit.bytes = ByteArray(size)
        val out = kit.bytes
        val y = proxy.planes[0]
        val yb = y.buffer.duplicate()
        for (r in 0 until ch) {
            yb.position((cy + r) * y.rowStride + cx)
            yb.get(out, r * cw, cw)
        }
        val u = proxy.planes[1]; val v = proxy.planes[2]
        val ub = u.buffer.duplicate(); val vb = v.buffer.duplicate()
        var o = cw * ch
        // a row at a time: asking for each byte by itself is slow
        val ur = ByteArray(cw / 2 * u.pixelStride); val vr = ByteArray(cw / 2 * v.pixelStride)
        for (r in 0 until ch / 2) {
            ub.position((cy / 2 + r) * u.rowStride + cx / 2 * u.pixelStride); ub.get(ur, 0, minOf(ur.size, ub.remaining()))
            vb.position((cy / 2 + r) * v.rowStride + cx / 2 * v.pixelStride); vb.get(vr, 0, minOf(vr.size, vb.remaining()))
            for (c in 0 until cw / 2) {
                out[o++] = vr[c * v.pixelStride]
                out[o++] = ur[c * u.pixelStride]
            }
        }
    }

    /** x, y and certainty of the 33 points, in the whole picture. */
    private fun points(pose: Pose, x: Int, y: Int, w: Int, h: Int): DoubleArray {
        val out = DoubleArray(33 * 3)
        val edge = minOf(w, h) * .02f
        for (l in pose.allPoseLandmarks) {
            val p = l.position
            val inside = p.x > -edge && p.y > -edge && p.x < w + edge && p.y < h + edge
            out[l.landmarkType * 3] = p.x.toDouble() + x
            out[l.landmarkType * 3 + 1] = p.y.toDouble() + y
            out[l.landmarkType * 3 + 2] = if (inside) l.inFrameLikelihood.toDouble() else 0.0
        }
        return out
    }

    /** The outline in 128 x 96 points, 0 to 255. */
    private fun small(m: SegmentationMask): ByteArray {
        val f = m.buffer.also { it.rewind() }.asFloatBuffer()
        val out = ByteArray(128 * 96)
        for (y in 0 until 96) for (x in 0 until 128)
            out[y * 128 + x] = (f.get(y * m.height / 96 * m.width + x * m.width / 128) * 255).toInt().coerceIn(0, 255).toByte()
        return out
    }

    /** How long ago the picture was taken, in ms. Phones count from one of two clocks. */
    private fun age(ns: Long): Int {
        for (now in longArrayOf(SystemClock.elapsedRealtimeNanos(), System.nanoTime())) {
            val ms = (now - ns) / 1_000_000
            if (ms in 0..1000) return ms.toInt()
        }
        return 60
    }

    /** Average colour between the shoulders and the hips. */
    private fun shirt(proxy: ImageProxy, turn: Int, w: Int, h: Int, p: DoubleArray): DoubleArray? {
        fun at(t: Int) = if (p[t * 3 + 2] > .5) PointF(p[t * 3].toFloat(), p[t * 3 + 1].toFloat()) else null
        val a = at(PoseLandmark.LEFT_SHOULDER) ?: return null
        val b = at(PoseLandmark.RIGHT_SHOULDER) ?: return null
        val wide = Math.hypot((a.x - b.x).toDouble(), (a.y - b.y).toDouble()).toFloat()
        val c = at(PoseLandmark.RIGHT_HIP) ?: PointF(b.x, b.y + wide * 1.4f)
        val d = at(PoseLandmark.LEFT_HIP) ?: PointF(a.x, a.y + wide * 1.4f)
        val spots = ArrayList<PointF>(36)
        for (i in 0 until 6) for (j in 0 until 6) {
            // inside the four corners, away from the arms and the edges
            val s = .25f + .5f * i / 5; val t = .15f + .5f * j / 5
            spots += PointF((a.x * (1 - s) + b.x * s) * (1 - t) + (d.x * (1 - s) + c.x * s) * t, (a.y * (1 - s) + b.y * s) * (1 - t) + (d.y * (1 - s) + c.y * s) * t)
        }
        return colour(proxy, turn, w, h, spots)
    }

    /** Trousers, a skirt or shorts: the upper part of whichever thighs show. */
    private fun thighs(proxy: ImageProxy, turn: Int, w: Int, h: Int, p: DoubleArray): DoubleArray? {
        fun at(t: Int) = if (p[t * 3 + 2] > .5) PointF(p[t * 3].toFloat(), p[t * 3 + 1].toFloat()) else null
        val spots = ArrayList<PointF>(48)
        for ((hip, knee) in listOf(PoseLandmark.LEFT_HIP to PoseLandmark.LEFT_KNEE, PoseLandmark.RIGHT_HIP to PoseLandmark.RIGHT_KNEE)) {
            val a = at(hip) ?: continue
            val b = at(knee) ?: continue
            val dx = b.x - a.x; val dy = b.y - a.y
            for (j in 0 until 6) for (side in -1..1) {
                val t = .2f + .4f * j / 5
                spots += PointF(a.x + dx * t - dy * .05f * side, a.y + dy * t + dx * .05f * side)
            }
        }
        return colour(proxy, turn, w, h, spots)
    }

    /** Shoes: between heel and toe, a little above the sole. Too small far away. */
    private fun feet(proxy: ImageProxy, turn: Int, w: Int, h: Int, p: DoubleArray): DoubleArray? {
        fun at(t: Int) = if (p[t * 3 + 2] > .6) PointF(p[t * 3].toFloat(), p[t * 3 + 1].toFloat()) else null
        val spots = ArrayList<PointF>(10)
        for ((ankle, heel, toe) in listOf(Triple(PoseLandmark.LEFT_ANKLE, PoseLandmark.LEFT_HEEL, PoseLandmark.LEFT_FOOT_INDEX), Triple(PoseLandmark.RIGHT_ANKLE, PoseLandmark.RIGHT_HEEL, PoseLandmark.RIGHT_FOOT_INDEX))) {
            val a = at(ankle) ?: continue
            val b = at(heel) ?: continue
            val c = at(toe) ?: continue
            if (Math.hypot((b.x - c.x).toDouble(), (b.y - c.y).toDouble()) < 8) continue
            for (j in 0 until 5) {
                val t = .25f + .12f * j
                val x = b.x + (c.x - b.x) * t; val y = b.y + (c.y - b.y) * t
                spots += PointF(x + (a.x - x) * .2f, y + (a.y - y) * .2f)
            }
        }
        return colour(proxy, turn, w, h, spots)
    }

    private fun colour(proxy: ImageProxy, turn: Int, w: Int, h: Int, spots: List<PointF>): DoubleArray? {
        val yp = proxy.planes[0]; val up = proxy.planes[1]; val vp = proxy.planes[2]
        var r = 0.0; var g = 0.0; var bl = 0.0; var n = 0
        for (spot in spots) {
            val x = spot.x; val y = spot.y
            val (px, py) = when (turn) {
                90 -> y.toInt() to (w - 1 - x).toInt()
                180 -> (w - 1 - x).toInt() to (h - 1 - y).toInt()
                270 -> (h - 1 - y).toInt() to x.toInt()
                else -> x.toInt() to y.toInt()
            }
            if (px < 0 || py < 0 || px >= proxy.width || py >= proxy.height) continue
            val yy = (yp.buffer.get(py * yp.rowStride + px * yp.pixelStride).toInt() and 255).toDouble()
            val u = (up.buffer.get((py / 2) * up.rowStride + (px / 2) * up.pixelStride).toInt() and 255) - 128.0
            val v = (vp.buffer.get((py / 2) * vp.rowStride + (px / 2) * vp.pixelStride).toInt() and 255) - 128.0
            r += (yy + 1.402 * v).coerceIn(0.0, 255.0)
            g += (yy - .344 * u - .714 * v).coerceIn(0.0, 255.0)
            bl += (yy + 1.772 * u).coerceIn(0.0, 255.0)
            n++
        }
        return if (n == 0) null else doubleArrayOf(r / n, g / n, bl / n)
    }
}
