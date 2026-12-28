package app.localcomic.comic_reader

import android.app.Activity
import android.content.Intent
import android.icu.text.Collator
import android.icu.text.RuleBasedCollator
import android.icu.util.ULocale
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.system.ErrnoException
import android.system.OsConstants
import android.view.KeyEvent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.util.concurrent.Executors
import kotlin.math.sqrt

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private var saving: File? = null
    private val open = mutableMapOf<Int, ParcelFileDescriptor>()
    private val work = Executors.newSingleThreadExecutor()
    private lateinit var channel: MethodChannel
    private lateinit var screen: MethodChannel
    private var volumeKeys = false
    private var images: LongImages? = null

    @Volatile
    private var cancelled = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "comic/files")
        channel.setMethodCallHandler(::handle)
        screen = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "comic/screen")
        screen.setMethodCallHandler(::handleScreen)
        images = LongImages(flutterEngine.dartExecutor.binaryMessenger)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pick" -> ask(result, PICK, openDocument("*/*").putExtra(Intent.EXTRA_ALLOW_MULTIPLE, call.arguments != false))
            "pickImage" -> {
                // 系统的选图窗口，不需要相册权限；旧系统没有就用选文件的窗口
                val picker = if (Build.VERSION.SDK_INT >= 33) Intent(MediaStore.ACTION_PICK_IMAGES).setType("image/*") else null
                ask(result, PICK, picker, openDocument("image/*"))
            }
            "save" -> {
                saving = File(call.argument<String>("path")!!)
                ask(
                    result, SAVE,
                    Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("application/octet-stream").putExtra(Intent.EXTRA_TITLE, call.argument<String>("name")),
                )
            }
            "comicsDir" -> reply(result) { File(noBackupFilesDir, "comics").apply { mkdirs() }.path }
            "copy" -> {
                cancelled = false
                work.execute { reply(result) { copy(call.argument<Int>("fd")!!, File(call.argument<String>("target")!!)) } }
            }
            "cancelCopy" -> {
                cancelled = true
                result.success(null)
            }
            "release" -> work.execute { reply(result) { open.remove(call.argument<Int>("fd")!!)?.close(); null } }
            "titleOrder" -> reply(result) { titleOrder(call.arguments()!!) }
            "device" -> reply(result) { device() }
            else -> result.notImplemented()
        }
    }

    private fun handleScreen(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "brightness" -> reply(result) {
                val now = Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS) / 255.0
                sqrt(now.coerceIn(0.0, 1.0))
            }
            "setBrightness" -> reply(result) {
                // 只改 App 自己的窗口，离开后系统亮度不变。平方后，暗的一头才调得细
                val v = call.arguments as Double?
                window.attributes = window.attributes.apply {
                    screenBrightness = if (v == null) {
                        WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                    } else {
                        (v * v).toFloat().coerceIn(0.004f, 1f)
                    }
                }
                null
            }
            "setVolumeKeys" -> {
                volumeKeys = call.arguments as Boolean
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val step = when (event.keyCode) {
            KeyEvent.KEYCODE_VOLUME_DOWN -> 1
            KeyEvent.KEYCODE_VOLUME_UP -> -1
            else -> 0
        }
        if (!volumeKeys || step == 0) return super.dispatchKeyEvent(event)
        if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) screen.invokeMethod("volumeKey", step)
        return true
    }

    private fun titleOrder(titles: List<String>): List<Int> {
        val collator = Collator.getInstance(ULocale("zh@collation=pinyin"))
        (collator as? RuleBasedCollator)?.numericCollation = true
        return titles.indices.sortedWith { a, b -> collator.compare(titles[a], titles[b]) }
    }

    private fun reply(result: MethodChannel.Result, f: () -> Any?) {
        val r = runCatching(f)
        runOnUiThread { r.fold({ result.success(it) }, { result.error(if (it is NoSpace) "space" else "files", it.toString(), null) }) }
    }

    private fun openDocument(type: String) =
        Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType(type)

    /** 依次试 [intents]，用第一个打得开的。 */
    private fun ask(result: MethodChannel.Result, code: Int, vararg intents: Intent?) {
        if (pending != null) return result.error("files", "正在选择文件", null)
        pending = result
        var problem: Throwable? = null
        for (intent in intents.filterNotNull()) {
            problem = runCatching { startActivityForResult(intent, code) }.exceptionOrNull() ?: return
        }
        pending = null
        result.error("files", problem.toString(), null)
    }

    private fun save(from: File, to: Uri): Boolean {
        try {
            contentResolver.openFileDescriptor(to, "wt")!!.use { pfd ->
                FileOutputStream(pfd.fileDescriptor).use { out ->
                    from.inputStream().use { it.copyTo(out) }
                    // 网盘之类的不支持，写完就算
                    runCatching { out.fd.sync() }
                }
            }
        } catch (e: Throwable) {
            // 不留下写了一半的备份
            runCatching { DocumentsContract.deleteDocument(contentResolver, to) }
            throw e
        }
        return true
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK && requestCode != SAVE) return
        val result = pending ?: return
        pending = null
        if (requestCode == SAVE) {
            val to = data?.data
            if (resultCode != Activity.RESULT_OK || to == null) return result.success(false)
            return work.execute { reply(result) { save(saving!!, to) } }
        }
        if (resultCode != Activity.RESULT_OK || data == null) return result.success(null)
        val many = data.clipData
        val uris = if (many != null) List(many.itemCount) { many.getItemAt(it).uri } else listOfNotNull(data.data)
        work.execute { reply(result) { uris.map(::describe) } }
    }

    // 不能重新打开 /proc/self/fd，所以保留描述符，交给 Dart 用 pread 随机读取
    private fun describe(uri: Uri): Map<String, Any> {
        val name = runCatching {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            }
        }.getOrNull() ?: "未命名"
        // 读不了的只报名字，不影响同一批的其他文件
        val pfd = runCatching { contentResolver.openFileDescriptor(uri, "r") }.getOrNull() ?: return mapOf("name" to name)
        if (pfd.statSize < 0) {
            pfd.close()
            return mapOf("name" to name)
        }
        open[pfd.fd] = pfd
        return mapOf("fd" to pfd.fd, "size" to pfd.statSize, "name" to name)
    }

    // 漫画存在 no_backup 目录，系统的云备份会跳过它
    private fun copy(fd: Int, target: File): Any? {
        val pfd = open[fd] ?: error("文件已关闭")
        val size = pfd.statSize
        if (target.parentFile!!.usableSpace < size + SPARE_BYTES) throw NoSpace()
        try {
            val from = FileInputStream(pfd.fileDescriptor).channel
            FileOutputStream(target).use { out ->
                var at = 0L
                var told = 0L
                while (at < size) {
                    check(!cancelled) { "已取消" }
                    val n = from.transferTo(at, minOf(8L shl 20, size - at), out.channel)
                    check(n > 0) { "复制中断" }
                    at += n
                    val now = SystemClock.elapsedRealtime()
                    if (now - told >= 100) {
                        told = now
                        val done = at.toDouble() / size
                        runOnUiThread { channel.invokeMethod("progress", done) }
                    }
                }
                out.fd.sync()
            }
        } catch (e: Throwable) {
            target.delete()
            if ((e.cause as? ErrnoException)?.errno == OsConstants.ENOSPC) throw NoSpace()
            throw e
        }
        return null
    }

    private class NoSpace : Exception("空间不足")

    @Suppress("DEPRECATION")
    private fun device(): Map<String, Any> = mapOf(
        "model" to "${Build.MANUFACTURER} ${Build.MODEL}",
        "system" to "Android ${Build.VERSION.RELEASE}（API ${Build.VERSION.SDK_INT}）",
        "refreshRate" to windowManager.defaultDisplay.refreshRate.toDouble(),
        "maxRefreshRate" to windowManager.defaultDisplay.supportedModes.maxOf { it.refreshRate }.toDouble(),
        "freeBytes" to filesDir.usableSpace,
        "version" to (packageManager.getPackageInfo(packageName, 0).versionName ?: ""),
    )

    override fun onDestroy() {
        images?.dispose()
        work.execute {
            open.values.forEach { it.close() }
            open.clear()
        }
        work.shutdown()
        super.onDestroy()
    }

    private companion object {
        const val PICK = 1
        const val SAVE = 2
        const val SPARE_BYTES = 200L shl 20
    }
}
