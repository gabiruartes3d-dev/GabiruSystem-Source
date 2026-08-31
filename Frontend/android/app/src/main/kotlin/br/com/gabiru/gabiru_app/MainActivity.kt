package br.com.gabiru.gabiru_app

import android.content.Intent
import android.app.DownloadManager
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    private val updateChannel = "br.com.gabiru/app_update"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updateChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startBackgroundDownload" -> {
                        val url = call.argument<String>("url")
                        val fileName = call.argument<String>("fileName")
                        if (url.isNullOrBlank() || !url.startsWith("https://")) {
                            result.error("INVALID_URL", "O APK deve usar HTTPS.", null)
                            return@setMethodCallHandler
                        }
                        val safeName = (fileName ?: "GabiruSystem-update.apk")
                            .replace(Regex("[^a-zA-Z0-9._-]"), "_")
                        val directory = File(
                            getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS),
                            "updates"
                        )
                        directory.mkdirs()
                        directory.listFiles()?.forEach { it.delete() }
                        val target = File(directory, safeName)
                        val request = DownloadManager.Request(Uri.parse(url)).apply {
                            setTitle("Atualização do Gabiru System")
                            setDescription("Baixando $safeName")
                            setMimeType("application/vnd.android.package-archive")
                            setAllowedOverMetered(true)
                            setAllowedOverRoaming(false)
                            setNotificationVisibility(
                                DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED
                            )
                            setDestinationUri(Uri.fromFile(target))
                        }
                        val manager = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
                        val id = manager.enqueue(request)
                        getSharedPreferences("gabiru_updates", Context.MODE_PRIVATE)
                            .edit()
                            .putLong("download_id", id)
                            .putString("download_path", target.absolutePath)
                            .apply()
                        result.success(mapOf("id" to id, "path" to target.absolutePath))
                    }
                    "backgroundDownloadStatus" -> {
                        val preferences = getSharedPreferences(
                            "gabiru_updates",
                            Context.MODE_PRIVATE
                        )
                        val id = call.argument<Number>("id")?.toLong()
                            ?: preferences.getLong("download_id", -1)
                        if (id <= 0) {
                            result.success(mapOf("status" to "missing"))
                            return@setMethodCallHandler
                        }
                        val manager = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
                        manager.query(DownloadManager.Query().setFilterById(id)).use { cursor ->
                            if (!cursor.moveToFirst()) {
                                result.success(mapOf("status" to "missing", "id" to id))
                                return@setMethodCallHandler
                            }
                            val status = cursor.getInt(
                                cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS)
                            )
                            val received = cursor.getLong(
                                cursor.getColumnIndexOrThrow(
                                    DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR
                                )
                            )
                            val total = cursor.getLong(
                                cursor.getColumnIndexOrThrow(
                                    DownloadManager.COLUMN_TOTAL_SIZE_BYTES
                                )
                            )
                            val reason = cursor.getInt(
                                cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_REASON)
                            )
                            val label = when (status) {
                                DownloadManager.STATUS_PENDING -> "pending"
                                DownloadManager.STATUS_RUNNING -> "running"
                                DownloadManager.STATUS_PAUSED -> "paused"
                                DownloadManager.STATUS_SUCCESSFUL -> "successful"
                                DownloadManager.STATUS_FAILED -> "failed"
                                else -> "unknown"
                            }
                            result.success(
                                mapOf(
                                    "id" to id,
                                    "status" to label,
                                    "received" to received,
                                    "total" to total,
                                    "reason" to reason,
                                    "path" to preferences.getString("download_path", null)
                                )
                            )
                        }
                    }
                    "cancelBackgroundDownload" -> {
                        val id = call.argument<Number>("id")?.toLong() ?: -1
                        if (id > 0) {
                            val manager = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
                            manager.remove(id)
                        }
                        result.success(null)
                    }
                    "canInstallPackages" -> result.success(
                        Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                            packageManager.canRequestPackageInstalls()
                    )
                    "openInstallSettings" -> {
                        val intent = Intent(
                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.parse("package:$packageName")
                        )
                        startActivity(intent)
                        result.success(null)
                    }
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_PATH", "Caminho do APK ausente.", null)
                            return@setMethodCallHandler
                        }
                        val file = File(path)
                        if (!file.exists()) {
                            result.error("FILE_NOT_FOUND", "APK não encontrado.", null)
                            return@setMethodCallHandler
                        }
                        val uri = FileProvider.getUriForFile(
                            this,
                            "$packageName.update_provider",
                            file
                        )
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
