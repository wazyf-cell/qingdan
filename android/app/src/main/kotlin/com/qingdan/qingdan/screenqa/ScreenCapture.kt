package com.qingdan.qingdan.screenqa

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.Image
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.util.Log
import java.io.ByteArrayOutputStream
import kotlin.math.max
import kotlin.math.min

/**
 * 一次截屏会话：持有一个 MediaProjection、一个常驻虚拟显示器与一个 ImageReader。
 *
 * **为什么只建一次虚拟显示器**：Android 14 起一个 MediaProjection 只允许
 * `createVirtualDisplay` 一次，第二次直接 `SecurityException`。参考包
 * （`相关来源或素材/屏幕答题助手_5.0.apk` 的 `FloatingService#captureScreen`）
 * 每截一次都建一个再 release，在 14 上连点第二次就坏；这里改成建一次、
 * 按需从同一个 ImageReader 抓帧。
 */
class ScreenCapture(
    private val context: Context,
    private val onStopped: () -> Unit,
) {
    private val main = Handler(Looper.getMainLooper())
    private var projection: MediaProjection? = null
    private var display: VirtualDisplay? = null
    private var reader: ImageReader? = null

    /**
     * 主动 `release()` 时 `MediaProjection#stop` 也会回调 `onStop`。
     * 那个回调的意思是「授权被系统收走了，服务该退出」，主动收会话时不能算——
     * 否则重启会话时会把自己刚起的服务一起关掉。
     */
    @Volatile
    private var released = false

    val ready: Boolean
        get() = reader != null && display != null

    /** 用 Activity 拿到的授权结果开会话；失败返回 false，由调用方说原因。 */
    fun start(resultCode: Int, data: Intent): Boolean {
        released = false
        return try {
            val mpm = context.getSystemService(Context.MEDIA_PROJECTION_SERVICE)
                as MediaProjectionManager
            val mp = mpm.getMediaProjection(resultCode, data)
                ?: throw IllegalStateException("截屏授权已失效")
            mp.registerCallback(object : MediaProjection.Callback() {
                override fun onStop() {
                    // 用户在系统界面撤销了授权，或者投屏被别的应用抢走。
                    if (released) return
                    main.post { onStopped() }
                }
            }, main)
            val dm = context.resources.displayMetrics
            val r = ImageReader.newInstance(
                dm.widthPixels, dm.heightPixels, PixelFormat.RGBA_8888, 2,
            )
            projection = mp
            reader = r
            display = mp.createVirtualDisplay(
                "qingdan_screen_qa", dm.widthPixels, dm.heightPixels, dm.densityDpi,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                r.surface, null, main,
            )
            true
        } catch (e: Exception) {
            Log.e(TAG, "start projection failed", e)
            release()
            false
        }
    }

    /** 抓一帧并编码成 base64 JPEG；连抓几帧是为了跳过刚建好时的全黑帧。 */
    fun captureJpegBase64(): String? {
        val bmp = capture() ?: return null
        return try {
            toJpegBase64(bmp)
        } finally {
            bmp.recycle()
        }
    }

    private fun capture(): Bitmap? {
        val r = reader ?: return null
        for (attempt in 0 until 6) {
            try {
                Thread.sleep(80L)
            } catch (_: InterruptedException) {
            }
            val image: Image = try {
                r.acquireLatestImage()
            } catch (_: Exception) {
                null
            } ?: continue
            val bmp = try {
                imageToBitmap(image)
            } catch (_: Exception) {
                null
            } finally {
                image.close()
            }
            if (bmp == null) continue
            if (isMostlyBlack(bmp)) {
                bmp.recycle()
                continue
            }
            return bmp
        }
        return null
    }

    private fun imageToBitmap(image: Image): Bitmap? {
        val plane = image.planes.firstOrNull() ?: return null
        val pixelStride = plane.pixelStride
        val rowPadding = plane.rowStride - image.width * pixelStride
        val width = image.width + rowPadding / pixelStride
        val bmp = Bitmap.createBitmap(width, image.height, Bitmap.Config.ARGB_8888)
        bmp.copyPixelsFromBuffer(plane.buffer)
        if (width == image.width) return bmp
        val cropped = Bitmap.createBitmap(bmp, 0, 0, image.width, image.height)
        bmp.recycle()
        return cropped
    }

    private fun isMostlyBlack(bmp: Bitmap): Boolean {
        if (bmp.width < 2 || bmp.height < 2) return true
        var dark = 0
        var total = 0
        for (i in 1..5) {
            for (j in 1..5) {
                val px = bmp.width * i / 6
                val py = bmp.height * j / 6
                val c = try {
                    bmp.getPixel(px, py)
                } catch (_: Exception) {
                    continue
                }
                val sum = android.graphics.Color.red(c) +
                    android.graphics.Color.green(c) + android.graphics.Color.blue(c)
                if (sum < 60) dark++
                total++
            }
        }
        return total > 0 && dark * 100 / total > 80
    }

    /** 长边压到 1600 再 JPEG 85：整屏原图直接发，token 与失败面都太大。 */
    private fun toJpegBase64(bmp: Bitmap): String? {
        return try {
            val longSide = max(bmp.width, bmp.height)
            val scale = min(1f, 1600f / longSide)
            val scaled = if (scale < 1f) {
                Bitmap.createScaledBitmap(
                    bmp, (bmp.width * scale).toInt(), (bmp.height * scale).toInt(), true,
                )
            } else {
                bmp
            }
            val out = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.JPEG, 85, out)
            if (scaled !== bmp) scaled.recycle()
            Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
        } catch (_: Exception) {
            null
        }
    }

    fun release() {
        released = true
        try {
            display?.release()
        } catch (_: Exception) {
        }
        try {
            reader?.close()
        } catch (_: Exception) {
        }
        try {
            projection?.stop()
        } catch (_: Exception) {
        }
        display = null
        reader = null
        projection = null
    }

    private companion object {
        const val TAG = "ScreenCapture"
    }
}
