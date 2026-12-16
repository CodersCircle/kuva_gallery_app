package com.kuva_gallery_app.kuva_gallery_app

import android.app.Activity
import android.content.ContentUris
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.util.Size
import android.webkit.MimeTypeMap
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.concurrent.thread

/** "Open with Kuva Gallery" intents, and the system Bin (Android 11+). */
class MainActivity : FlutterFragmentActivity() {
    private var channel: MethodChannel? = null
    private var pending: MethodChannel.Result? = null

    private val confirm =
        registerForActivityResult(ActivityResultContracts.StartIntentSenderForResult()) {
            pending?.success(it.resultCode == Activity.RESULT_OK)
            pending = null
        }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kuva/native")
        channel!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "openedFile" -> {
                    val opened = intent
                    thread {
                        val file = copyOpened(opened)
                        runOnUiThread { result.success(file) }
                    }
                }
                "listBin" -> background(result) { listBin() }
                "binThumbnail" -> background(result) { thumbnail(call.arguments as String) }
                "restore", "deleteForever" -> {
                    val uris = (call.arguments as List<*>).map { Uri.parse(it as String) }
                    if (Build.VERSION.SDK_INT < 30 || pending != null) {
                        result.success(false)
                    } else {
                        val request = if (call.method == "restore") {
                            MediaStore.createTrashRequest(contentResolver, uris, false)
                        } else {
                            MediaStore.createDeleteRequest(contentResolver, uris)
                        }
                        pending = result
                        confirm.launch(IntentSenderRequest.Builder(request.intentSender).build())
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        thread {
            val file = copyOpened(intent)
            if (file != null) runOnUiThread { channel?.invokeMethod("opened", file) }
        }
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        thread {
            try {
                val value = work()
                runOnUiThread { result.success(value) }
            } catch (e: Exception) {
                runOnUiThread { result.error("bin", e.message, null) }
            }
        }
    }

    /** Copies the incoming image/video to cache, since we may only hold a URI grant. */
    private fun copyOpened(intent: Intent?): Map<String, String>? {
        if (intent == null) return null
        @Suppress("DEPRECATION")
        val uri = when (intent.action) {
            Intent.ACTION_VIEW, "com.android.camera.action.REVIEW" -> intent.data
            Intent.ACTION_SEND -> intent.getParcelableExtra(Intent.EXTRA_STREAM)
            else -> null
        } ?: return null
        return try {
            val mime = contentResolver.getType(uri) ?: intent.type ?: "image/jpeg"
            val ext = MimeTypeMap.getSingleton().getExtensionFromMimeType(mime) ?: "jpg"
            val dir = File(cacheDir, "opened").apply { deleteRecursively(); mkdirs() }
            val file = File(dir, "shared.$ext")
            contentResolver.openInputStream(uri)!!.use { input ->
                file.outputStream().use { input.copyTo(it) }
            }
            mapOf("path" to file.path, "mime" to mime)
        } catch (e: Exception) {
            null
        }
    }

    private fun listBin(): List<Map<String, Any>> {
        if (Build.VERSION.SDK_INT < 30) return emptyList()
        val items = mutableListOf<Map<String, Any>>()
        val sources = listOf(
            MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL) to false,
            MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL) to true,
        )
        val args = Bundle().apply {
            putInt(MediaStore.QUERY_ARG_MATCH_TRASHED, MediaStore.MATCH_ONLY)
        }
        for ((collection, isVideo) in sources) {
            contentResolver.query(collection, arrayOf(MediaStore.MediaColumns._ID), args, null)
                ?.use { cursor ->
                    while (cursor.moveToNext()) {
                        val uri = ContentUris.withAppendedId(collection, cursor.getLong(0))
                        items.add(mapOf("uri" to uri.toString(), "video" to isVideo))
                    }
                }
        }
        return items
    }

    private fun thumbnail(uri: String): ByteArray? {
        if (Build.VERSION.SDK_INT < 29) return null
        val bitmap = contentResolver.loadThumbnail(Uri.parse(uri), Size(300, 300), null)
        return ByteArrayOutputStream().also {
            bitmap.compress(Bitmap.CompressFormat.JPEG, 80, it)
        }.toByteArray()
    }
}
