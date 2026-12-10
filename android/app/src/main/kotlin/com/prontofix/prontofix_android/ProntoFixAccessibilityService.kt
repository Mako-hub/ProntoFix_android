package com.prontofix.prontofix_android

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.Context
import android.graphics.Path
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.DisplayMetrics
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

class ProntoFixAccessibilityService : AccessibilityService() {
    companion object {
        @Volatile
        var instance: ProntoFixAccessibilityService? = null
            private set

        @Volatile
        var stateListener: ((Boolean) -> Unit)? = null

        fun isConnected(): Boolean = instance != null
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var cursorX: Float = 0.5f
    private var cursorY: Float = 0.5f
    private var pointerDown = false
    private var pointerButton = 0
    private var downX: Float = 0.5f
    private var downY: Float = 0.5f
    private var downTimeMs: Long = 0L

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        mainHandler.post { stateListener?.invoke(true) }
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        // Gesture-only remote control service; no window content reading needed.
    }

    override fun onInterrupt() {
        pointerDown = false
    }

    override fun onDestroy() {
        pointerDown = false
        if (instance === this) {
            instance = null
        }
        mainHandler.post { stateListener?.invoke(false) }
        super.onDestroy()
    }

    private fun getScreenDimensions(): Pair<Float, Float> {
        val wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bounds = wm.currentWindowMetrics.bounds
            Pair(max(1, bounds.width()).toFloat(), max(1, bounds.height()).toFloat())
        } else {
            val metrics = DisplayMetrics()
            @Suppress("DEPRECATION")
            wm.defaultDisplay.getRealMetrics(metrics)
            Pair(max(1, metrics.widthPixels).toFloat(), max(1, metrics.heightPixels).toFloat())
        }
    }

    private fun clamp(value: Float, minVal: Float, maxVal: Float): Float =
        max(minVal, min(maxVal, value))

    fun injectInput(event: Map<String, Any?>) {
        val kind = event["kind"] as? String ?: return
        mainHandler.post {
            when (kind) {
                "move" -> {
                    val x = (event["x"] as? Number)?.toFloat() ?: return@post
                    val y = (event["y"] as? Number)?.toFloat() ?: return@post
                    cursorX = clamp(x, 0f, 1f)
                    cursorY = clamp(y, 0f, 1f)
                }

                "down" -> {
                    val button = (event["button"] as? Number)?.toInt() ?: 0
                    pointerDown = true
                    pointerButton = button
                    downX = cursorX
                    downY = cursorY
                    downTimeMs = System.currentTimeMillis()
                }

                "up" -> {
                    if (!pointerDown) return@post
                    pointerDown = false
                    val (w, h) = getScreenDimensions()
                    val sx = clamp(downX * w, 1f, w - 1f)
                    val sy = clamp(downY * h, 1f, h - 1f)
                    val ex = clamp(cursorX * w, 1f, w - 1f)
                    val ey = clamp(cursorY * h, 1f, h - 1f)
                    val distance = hypot((ex - sx).toDouble(), (ey - sy).toDouble())
                    val elapsed = (System.currentTimeMillis() - downTimeMs).coerceIn(50L, 1200L)

                    when {
                        pointerButton == 2 -> {
                            // Right click maps to Android long press
                            dispatchStroke(sx, sy, sx, sy, 550L)
                        }

                        distance < 18.0 -> {
                            // Tap (or long press if held > 450ms)
                            val duration = if (elapsed > 450L) elapsed.coerceAtMost(800L) else 65L
                            dispatchStroke(ex, ey, ex, ey, duration)
                        }

                        else -> {
                            // Drag / swipe
                            val duration = elapsed.coerceIn(120L, 600L)
                            dispatchStroke(sx, sy, ex, ey, duration)
                        }
                    }
                }

                "wheel" -> {
                    val dx = (event["dx"] as? Number)?.toFloat() ?: 0f
                    val dy = (event["dy"] as? Number)?.toFloat() ?: 0f
                    val (w, h) = getScreenDimensions()
                    val cx = clamp(cursorX * w, w * 0.15f, w * 0.85f)
                    val cy = clamp(cursorY * h, h * 0.2f, h * 0.8f)
                    val scrollY = if (abs(dy) >= abs(dx)) {
                        if (dy > 0) -h * 0.22f else h * 0.22f
                    } else 0f
                    val scrollX = if (abs(dx) > abs(dy)) {
                        if (dx > 0) -w * 0.25f else w * 0.25f
                    } else 0f
                    val ex = clamp(cx + scrollX, 10f, w - 10f)
                    val ey = clamp(cy + scrollY, 10f, h - 10f)
                    dispatchStroke(cx, cy, ex, ey, 220L)
                }

                "keydown" -> {
                    val key = (event["key"] as? String) ?: ""
                    when (key) {
                        "Escape", "BrowserBack" -> performGlobalAction(GLOBAL_ACTION_BACK)
                        "Home", "Meta" -> performGlobalAction(GLOBAL_ACTION_HOME)
                        "ContextMenu", "F2" -> performGlobalAction(GLOBAL_ACTION_RECENTS)
                    }
                }

                "release" -> {
                    pointerDown = false
                }
            }
        }
    }

    private fun dispatchStroke(x1: Float, y1: Float, x2: Float, y2: Float, durationMs: Long) {
        val path = Path().apply {
            moveTo(x1, y1)
            if (x1 != x2 || y1 != y2) {
                lineTo(x2, y2)
            }
        }
        val stroke = GestureDescription.StrokeDescription(path, 0L, durationMs.coerceAtLeast(40L))
        val gesture = GestureDescription.Builder().addStroke(stroke).build()
        dispatchGesture(gesture, null, null)
    }
}
