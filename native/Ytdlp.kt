package com.onesave.onesave

import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class Ytdlp(private val context: Context, private val channel: MethodChannel) {
    private val pool = Executors.newCachedThreadPool()
    private val main = Handler(Looper.getMainLooper())
    private var ready = false

    @Synchronized
    private fun init() {
        if (ready) return
        YoutubeDL.getInstance().init(context)
        FFmpeg.getInstance().init(context)
        // Les sites changent souvent : mise à jour du moteur, sans bloquer si elle échoue
        try { YoutubeDL.getInstance().updateYoutubeDL(context, YoutubeDL.UpdateChannel.STABLE) } catch (_: Exception) {}
        ready = true
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "cancel") {
            YoutubeDL.getInstance().destroyProcessById("job")
            return result.success(null)
        }
        if (call.method == "open" || call.method == "share" || call.method == "delete") {
            try {
                val uri = Uri.parse(call.argument<String>("uri"))
                if (call.method == "delete") context.contentResolver.delete(uri, null, null) else launch(uri, call.method == "share")
                result.success(null)
            } catch (e: Exception) { result.error(call.method, e.message, null) }
            return
        }
        pool.execute {
            try {
                val value: Any? = if (call.method == "publish") publish(File(call.argument<String>("path")!!)) else {
                    init()
                    val url = call.argument<String>("url")!!
                    if (call.method == "info") info(url) else download(url, call.argument<Int>("height")!!)
                }
                main.post { result.success(value) }
            } catch (e: YoutubeDL.CanceledException) {
                main.post { result.success(null) }
            } catch (e: Exception) {
                main.post { result.error("ytdlp", e.message, null) }
            }
        }
    }

    private fun launch(uri: Uri, share: Boolean) {
        val type = context.contentResolver.getType(uri) ?: "*/*"
        val intent = if (share) Intent(Intent.ACTION_SEND).setType(type).putExtra(Intent.EXTRA_STREAM, uri)
            else Intent(Intent.ACTION_VIEW).setDataAndType(uri, type)
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        val target = if (share) Intent.createChooser(intent, "OneSave").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION) else intent
        context.startActivity(target.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    private fun info(url: String): Map<String, Any> {
        val v = YoutubeDL.getInstance().getInfo(YoutubeDLRequest(url).apply { addOption("--no-playlist") })
        val heights = v.formats?.map { it.height }?.filter { it > 0 }?.distinct()?.sortedDescending()?.take(5)
        return mapOf("title" to (v.title ?: url), "heights" to (heights ?: emptyList<Int>()))
    }

    // height : -1 = MP3, 0 = meilleure qualité
    private fun download(url: String, height: Int): Map<String, String> {
        val dir = File(context.cacheDir, "ytdl").apply { deleteRecursively(); mkdirs() }
        val request = YoutubeDLRequest(url).apply {
            addOption("--no-playlist")
            addOption("-o", "${dir.absolutePath}/%(title).60B [%(id)s].%(ext)s")
            if (height < 0) {
                addOption("-x")
                addOption("--audio-format", "mp3")
            } else {
                val h = if (height > 0) "[height<=$height]" else ""
                addOption("-f", "bv*$h[ext=mp4]+ba[ext=m4a]/b$h[ext=mp4]/bv*$h+ba/b$h")
                addOption("--merge-output-format", "mp4")
            }
        }
        YoutubeDL.getInstance().execute(request, "job") { p, _, _ ->
            main.post { channel.invokeMethod("progress", p.toDouble()) }
        }
        val file = dir.listFiles()?.maxByOrNull { it.length() } ?: error("Aucun fichier")
        val name = file.name
        return mapOf("name" to name, "uri" to publish(file))
    }

    // Copie le fichier dans Téléchargements/OneSave et renvoie son adresse content://
    private fun publish(file: File): String {
        val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(file.extension.lowercase()) ?: "application/octet-stream"
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            @Suppress("DEPRECATION")
            val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "OneSave")
            val copy = file.copyTo(File(dir, file.name), true)
            val done = CountDownLatch(1)
            var found: Uri? = null
            MediaScannerConnection.scanFile(context, arrayOf(copy.path), arrayOf(mime)) { _, uri -> found = uri; done.countDown() }
            done.await(15, TimeUnit.SECONDS)
            file.delete()
            return found?.toString() ?: error("Fichier enregistré, mais non indexé")
        }
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, file.name)
            put(MediaStore.Downloads.MIME_TYPE, mime)
            put(MediaStore.Downloads.RELATIVE_PATH, "Download/OneSave")
        }
        val uri = context.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)!!
        context.contentResolver.openOutputStream(uri)!!.use { out -> file.inputStream().use { it.copyTo(out) } }
        file.delete()
        return uri.toString()
    }
}
