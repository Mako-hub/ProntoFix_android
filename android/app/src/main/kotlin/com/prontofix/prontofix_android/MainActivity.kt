package com.prontofix.prontofix_android

import android.content.ContentValues
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    companion object {
        private const val METHOD_CHANNEL = "com.prontofix.android/native"
        private const val REMOTE_INPUT_EVENTS = "com.prontofix.android/remote_input_state"
    }

    private lateinit var identityManager: DeviceIdentityManager
    private var remoteInputEnabled = false
    private var eventSink: EventChannel.EventSink? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingDeepLink: Map<String, String>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        pendingDeepLink = parseDeepLink(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = parseDeepLink(intent)
        if (link != null) {
            pendingDeepLink = link
            mainHandler.post {
                flutterEngine?.dartExecutor?.binaryMessenger?.let { messenger ->
                    MethodChannel(messenger, METHOD_CHANNEL).invokeMethod("onDeepLink", link)
                }
            }
        }
    }

    private fun parseDeepLink(intent: Intent?): Map<String, String>? {
        val uri = intent?.data ?: return null
        if (uri.scheme?.lowercase() != "prontofix") return null
        if (uri.host?.lowercase() != "connect") return null

        val pathSegment = uri.lastPathSegment ?: ""
        val rawId = if (pathSegment.isNotEmpty()) pathSegment else (uri.getQueryParameter("id") ?: "")
        val digits = rawId.filter { it.isDigit() }
        if (digits.length != 9) return null

        val ticket = uri.getQueryParameter("ticket")?.trim() ?: ""
        val safeTicket = if (Regex("^[A-Za-z0-9_\\-]{1,32}$").matches(ticket)) ticket else ""

        return mapOf(
            "roomId" to digits,
            "ticket" to safeTicket
        )
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        identityManager = DeviceIdentityManager(applicationContext)

        ProntoFixAccessibilityService.stateListener = { connected ->
            if (!connected) {
                remoteInputEnabled = false
            }
            emitRemoteInputState(if (connected) "accessibility_connected" else "accessibility_disconnected")
        }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, REMOTE_INPUT_EVENTS)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    emitRemoteInputState("listen")
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "deepLink.consume" -> {
                        val link = pendingDeepLink
                        pendingDeepLink = null
                        result.success(link)
                    }

                    "identity.available" -> result.success(identityManager.isAvailable())
                    "identity.get" -> result.success(identityManager.getOrCreate())
                    "identity.regenerate" -> result.success(identityManager.regenerate())
                    "identity.sign" -> {
                        val nonce = call.argument<String>("nonce") ?: ""
                        result.success(identityManager.sign(nonce))
                    }

                    "screenShare.startService" -> {
                        try {
                            ScreenShareForegroundService.start(applicationContext)
                            // Give Android a brief window to complete startForeground() before MediaProjection starts.
                            waitForForegroundService(result, attemptsRemaining = 25)
                        } catch (e: Exception) {
                            result.error("FOREGROUND_SERVICE_ERROR", e.message, null)
                        }
                    }

                    "screenShare.stopService" -> {
                        ScreenShareForegroundService.stop(applicationContext)
                        result.success(true)
                    }

                    "remoteInput.status" -> {
                        result.success(buildRemoteInputStatus())
                    }

                    "remoteInput.enable" -> {
                        if (!ProntoFixAccessibilityService.isConnected()) {
                            remoteInputEnabled = false
                            result.success(
                                mapOf(
                                    "ok" to false,
                                    "enabled" to false,
                                    "backend" to "android-accessibility",
                                    "error" to "ACCESSIBILITY_NOT_ENABLED"
                                )
                            )
                        } else {
                            remoteInputEnabled = true
                            emitRemoteInputState("enabled")
                            result.success(
                                mapOf(
                                    "ok" to true,
                                    "enabled" to true,
                                    "backend" to "android-accessibility"
                                )
                            )
                        }
                    }

                    "remoteInput.disable" -> {
                        remoteInputEnabled = false
                        emitRemoteInputState("disabled")
                        result.success(mapOf("ok" to true, "enabled" to false))
                    }

                    "remoteInput.inject" -> {
                        @Suppress("UNCHECKED_CAST")
                        val payload = call.arguments as? Map<String, Any?>
                        if (remoteInputEnabled && payload != null) {
                            ProntoFixAccessibilityService.instance?.injectInput(payload)
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    }

                    "remoteInput.openAccessibilitySettings" -> {
                        try {
                            val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SETTINGS_ERROR", e.message, null)
                        }
                    }

                    "file.saveToDownloads" -> {
                        val name = call.argument<String>("name") ?: "prontofix_file"
                        val mime = call.argument<String>("mime") ?: "application/octet-stream"
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null) {
                            result.error("INVALID_ARGS", "Missing file bytes", null)
                        } else {
                            try {
                                val savedPath = saveBytesToDownloads(name, mime, bytes)
                                result.success(savedPath)
                            } catch (e: Exception) {
                                result.error("SAVE_ERROR", e.message, null)
                            }
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onResume() {
        super.onResume()
        emitRemoteInputState("resume")
    }

    override fun onDestroy() {
        remoteInputEnabled = false
        ScreenShareForegroundService.stop(applicationContext)
        ProntoFixAccessibilityService.stateListener = null
        super.onDestroy()
    }

    private fun waitForForegroundService(result: MethodChannel.Result, attemptsRemaining: Int) {
        if (ScreenShareForegroundService.isRunning || attemptsRemaining <= 0) {
            result.success(ScreenShareForegroundService.isRunning)
            return
        }
        mainHandler.postDelayed({
            waitForForegroundService(result, attemptsRemaining - 1)
        }, 40L)
    }

    private fun buildRemoteInputStatus(reason: String = ""): Map<String, Any> {
        val available = ProntoFixAccessibilityService.isConnected()
        if (!available) remoteInputEnabled = false
        return mapOf(
            "available" to available,
            "enabled" to (available && remoteInputEnabled),
            "backend" to if (available) "android-accessibility" else "unsupported",
            "reason" to reason
        )
    }

    private fun emitRemoteInputState(reason: String) {
        val state = buildRemoteInputStatus(reason)
        mainHandler.post {
            eventSink?.success(state)
        }
    }

    private fun sanitizeFileName(raw: String): String {
        val cleaned = raw.replace(Regex("[^a-zA-Z0-9._\\- ]"), "_").trim()
        return if (cleaned.isEmpty()) "prontofix_file" else cleaned.take(120)
    }

    private fun saveBytesToDownloads(rawName: String, mime: String, bytes: ByteArray): String {
        val safeName = sanitizeFileName(rawName)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, safeName)
                put(MediaStore.Downloads.MIME_TYPE, mime)
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/ProntoFix")
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Cannot create Downloads entry")
            resolver.openOutputStream(uri)?.use { out ->
                out.write(bytes)
                out.flush()
            } ?: throw IllegalStateException("Cannot open Downloads output stream")
            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            "Downloads/ProntoFix/$safeName"
        } else {
            val dir = File(
                applicationContext.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS),
                "ProntoFix"
            )
            if (!dir.exists()) dir.mkdirs()
            val outFile = File(dir, safeName)
            FileOutputStream(outFile).use { it.write(bytes) }
            outFile.absolutePath
        }
    }
}
