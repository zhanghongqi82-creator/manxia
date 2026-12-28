package app.localcomic.comic_reader

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapRegionDecoder
import android.graphics.ColorSpace
import android.graphics.Rect
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.nio.ByteBuffer

/** 长图一段一段解码。全部在后台队列里按顺序执行，不卡界面。 */
class LongImages(messenger: BinaryMessenger) {
    private val open = mutableMapOf<Int, BitmapRegionDecoder>()
    private var next = 1
    private val channel =
        MethodChannel(messenger, "comic/images", StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())

    init {
        channel.setMethodCallHandler { call, result ->
            runCatching { handle(call) }.fold(
                { result.success(it) },
                { result.error("images", it.toString(), null) },
            )
        }
    }

    private fun handle(call: MethodCall): Any? = synchronized(open) {
        when (call.method) {
            "open" -> {
                val bytes = call.arguments as ByteArray
                @Suppress("DEPRECATION")
                val decoder = BitmapRegionDecoder.newInstance(bytes, 0, bytes.size, false) ?: error("打不开图片")
                next.also { open[it] = decoder; next++ }
            }
            "read" -> read(call)
            "close" -> {
                open.remove(call.arguments as Int)?.recycle()
                null
            }
            else -> error("没有这个方法：${call.method}")
        }
    }

    private fun read(call: MethodCall): Map<String, Any> {
        val decoder = open[call.argument<Int>("id")!!] ?: error("图片已关闭")
        val top = call.argument<Int>("top")!!
        val maxWidth = call.argument<Int>("maxWidth")!!
        val options = BitmapFactory.Options().apply {
            inPreferredConfig = Bitmap.Config.ARGB_8888
            if (Build.VERSION.SDK_INT >= 26) inPreferredColorSpace = ColorSpace.get(ColorSpace.Named.SRGB)
            while (decoder.width / (inSampleSize.coerceAtLeast(1) * 2) >= maxWidth) {
                inSampleSize = inSampleSize.coerceAtLeast(1) * 2
            }
        }
        val rect = Rect(0, top, decoder.width, minOf(top + call.argument<Int>("height")!!, decoder.height))
        val bitmap = decoder.decodeRegion(rect, options) ?: error("解码失败")
        try {
            val pixels = ByteBuffer.allocate(bitmap.width * bitmap.height * 4)
            bitmap.copyPixelsToBuffer(pixels)
            return mapOf("pixels" to pixels.array(), "width" to bitmap.width, "height" to bitmap.height)
        } finally {
            bitmap.recycle()
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        synchronized(open) {
            open.values.forEach { it.recycle() }
            open.clear()
        }
    }
}
