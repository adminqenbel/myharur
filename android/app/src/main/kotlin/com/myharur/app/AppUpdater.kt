package com.myharur.app

import android.app.Activity
import android.app.DownloadManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors

/** A single OS-managed, resumable self-update. No auth tokens or public storage. */
class AppUpdater(private val activity: Activity) {
    private val downloads = activity.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
    private val prefs = activity.getSharedPreferences("apk_update", Context.MODE_PRIVATE)
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var verifiedId = -1L
    private var channel: MethodChannel? = null
    fun close() {
        channel?.setMethodCallHandler(null)
        worker.shutdown()
    }
    private val file: File get() = File(activity.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
        ?: throw IllegalStateException("storage"), "myharur-update.apk")

    fun attach(messenger: BinaryMessenger) {
        worker.execute {
            try {
                if (prefs.getLong("id", -1) >= 0 && prefs.getLong("build", 0) <= version(installed())) clear()
            } catch (_: Exception) { /* A missing removable volume must not block startup. */ }
        }
        channel = MethodChannel(messenger, "com.myharur.app/updater")
        channel!!.setMethodCallHandler { call, result ->
            worker.execute {
                try {
                    val value: Any? = when (call.method) {
                        "device" -> mapOf("abis" to Build.SUPPORTED_ABIS.toList(), "sdk" to Build.VERSION.SDK_INT)
                        "status" -> status()
                        "start" -> start(call.arguments as? Map<*, *> ?: emptyMap<Any, Any>())
                        "cancel" -> { clear(); null }
                        "install" -> {
                            val id = prefs.getLong("id", -1)
                            verify(id) // Recheck at the trust boundary, even after process restart.
                            main.post {
                                try {
                                    if (Build.VERSION.SDK_INT >= 26 && !activity.packageManager.canRequestPackageInstalls()) {
                                        activity.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                            Uri.parse("package:${activity.packageName}")))
                                        result.success("permission")
                                    } else {
                                        val uri = downloads.getUriForDownloadedFile(id) ?: error("missing")
                                        val intent = Intent(Intent.ACTION_VIEW)
                                            .setDataAndType(uri, "application/vnd.android.package-archive")
                                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                        activity.startActivity(intent)
                                        result.success("installer")
                                    }
                                } catch (_: Exception) { result.error("install_failed", "install_failed", null) }
                            }
                            return@execute
                        }
                        else -> { main.post { result.notImplemented() }; return@execute }
                    }
                    main.post { result.success(value) }
                } catch (_: Exception) {
                    if (call.method == "install") {
                        try { clear() } catch (_: Exception) { /* Storage may be unavailable. */ }
                    }
                    main.post { result.error("update_failed", "update_failed", null) }
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun installed(): PackageInfo = activity.packageManager.getPackageInfo(activity.packageName,
        if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES)

    @Suppress("DEPRECATION")
    private fun version(info: PackageInfo): Long = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()

    @Suppress("DEPRECATION")
    private fun signers(info: PackageInfo): Set<String> {
        val signatures = if (Build.VERSION.SDK_INT >= 28) info.signingInfo?.apkContentsSigners else info.signatures
        return signatures?.map { hex(MessageDigest.getInstance("SHA-256").digest(it.toByteArray())) }?.toSet() ?: emptySet()
    }

    private fun start(args: Map<*, *>): Map<String, Any> {
        val build = (args["build"] as? Number)?.toLong() ?: error("build")
        val bytes = (args["bytes"] as? Number)?.toLong() ?: error("bytes")
        val hash = args["sha256"] as? String ?: error("hash")
        val url = args["url"] as? String ?: error("url")
        val uri = Uri.parse(url)
        require(uri.scheme == "https" && uri.host == "github.com" && uri.port == -1 &&
            uri.userInfo == null && uri.query == null && uri.fragment == null &&
            Regex("/adminqenbel/myharur/releases/download/v[0-9]+\\.[0-9]+\\.[0-9]+\\+$build-[0-9]+/(myharur|app-arm64-v8a-release|app-armeabi-v7a-release|app-x86_64-release)\\.apk").matches(uri.path ?: ""))
        require(bytes in 1..MAX_BYTES && Regex("[a-f0-9]{64}").matches(hash) && build > version(installed()))
        // Only the permanent production identity can perform in-place self updates.
        require(signers(installed()) == setOf(SIGNER))
        if (prefs.getString("hash", null) == hash && prefs.getLong("build", 0) == build &&
            prefs.getLong("bytes", 0) == bytes && prefs.getString("url", null) == url) {
            val current = status()
            if (current["state"] in listOf("downloading", "paused", "ready")) return current
        }
        clear()
        require((file.parentFile?.usableSpace ?: 0L) > bytes + 10 * 1024 * 1024)
        val request = DownloadManager.Request(uri)
            .setTitle("MyHarur update")
            .setDescription("MyHarur build $build")
            .setMimeType("application/vnd.android.package-archive")
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE)
            .setAllowedOverMetered(true)
            .setAllowedOverRoaming(false)
            .setDestinationInExternalFilesDir(activity, Environment.DIRECTORY_DOWNLOADS, file.name)
        val id = downloads.enqueue(request)
        prefs.edit().putLong("id", id).putLong("build", build).putLong("bytes", bytes)
            .putString("hash", hash).putString("url", url).commit()
        return mapOf("state" to "downloading", "received" to 0L, "total" to bytes, "build" to build)
    }

    private fun status(): Map<String, Any> {
        val id = prefs.getLong("id", -1)
        if (id < 0) return mapOf("state" to "idle")
        val build = prefs.getLong("build", 0)
        if (build <= version(installed())) { clear(); return mapOf("state" to "idle") }
        downloads.query(DownloadManager.Query().setFilterById(id)).use { cursor ->
            if (cursor == null || !cursor.moveToFirst()) { clear(); return mapOf("state" to "idle") }
            val received = cursor.getLong(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
            val total = prefs.getLong("bytes", 0)
            if (received > total || received > MAX_BYTES) { clear(); return mapOf("state" to "failed") }
            val state = when (cursor.getInt(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))) {
                DownloadManager.STATUS_SUCCESSFUL -> {
                    try { if (verifiedId != id) verify(id); "ready" }
                    catch (_: Exception) { clear(); "failed" }
                }
                DownloadManager.STATUS_FAILED -> "failed"
                DownloadManager.STATUS_PAUSED -> "paused"
                else -> "downloading"
            }
            return mapOf("state" to state, "received" to received, "total" to total, "build" to build)
        }
    }

    @Suppress("DEPRECATION")
    private fun verify(id: Long) {
        require(id >= 0 && id == prefs.getLong("id", -1))
        require(downloads.getUriForDownloadedFile(id) != null)
        val bytes = prefs.getLong("bytes", 0)
        require(bytes in 1..MAX_BYTES && file.length() == bytes)
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().buffered().use { input ->
            val buffer = ByteArray(64 * 1024)
            var count: Int
            var read = 0L
            while (input.read(buffer).also { count = it } != -1) {
                read += count
                require(read <= bytes)
                digest.update(buffer, 0, count)
            }
            require(read == bytes)
        }
        require(hex(digest.digest()) == prefs.getString("hash", null))
        val archive = activity.packageManager.getPackageArchiveInfo(file.absolutePath,
            if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES)
            ?: error("apk")
        val current = installed()
        require(archive.packageName == activity.packageName && version(archive) == prefs.getLong("build", 0) &&
            version(archive) > version(current) && signers(archive) == setOf(SIGNER) && signers(current) == setOf(SIGNER))
        verifiedId = id
    }

    private fun clear() {
        val id = prefs.getLong("id", -1)
        if (id >= 0) downloads.remove(id)
        if (file.exists()) file.delete()
        prefs.edit().clear().commit()
        verifiedId = -1
    }

    private fun hex(bytes: ByteArray) = bytes.joinToString("") { "%02x".format(it.toInt() and 255) }

    companion object {
        private const val MAX_BYTES = 150L * 1024 * 1024
        private const val SIGNER = "ba62a3f9f02bbe9c7541be0411bb6e19506363196958b1609e251655d2136620"
    }
}
