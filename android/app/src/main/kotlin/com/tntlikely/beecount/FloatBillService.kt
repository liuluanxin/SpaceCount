package com.tntlikely.beecount

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.TextView
import java.io.File
import java.io.FileOutputStream
import kotlin.math.abs

class FloatBillService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private var windowManager: WindowManager? = null
    private var button: TextView? = null
    private var toast: TextView? = null
    private var projection: MediaProjection? = null
    private var lastTapAt = 0L
    private var capturing = false
    private var downX = 0f
    private var downY = 0f
    private var startX = 0
    private var startY = 0
    private var dragged = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        rememberStrings(this, intent?.extras?.let { bundle ->
            mapOf(
                "button" to bundle.getString("button"),
                "tapAgain" to bundle.getString("tapAgain"),
                "recognizing" to bundle.getString("recognizing"),
                "permission" to bundle.getString("permission"),
                "notificationTitle" to bundle.getString("notificationTitle"),
                "notificationBody" to bundle.getString("notificationBody"),
            )
        })
        startAsForeground(withProjection = intent?.hasExtra(EXTRA_RESULT_CODE) == true)
        if (!Settings.canDrawOverlays(this)) {
            stopSelf()
            return START_NOT_STICKY
        }
        showButton()
        val resultCode = intent?.getIntExtra(EXTRA_RESULT_CODE, 0) ?: 0
        val data = if (Build.VERSION.SDK_INT >= 33) {
            intent?.getParcelableExtra(EXTRA_RESULT_DATA, Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent?.getParcelableExtra(EXTRA_RESULT_DATA)
        }
        if (resultCode != 0 && data != null) {
            attachProjection(resultCode, data)
        }
        if (intent?.action == ACTION_CAPTURE) {
            captureNow()
        }
        return START_STICKY
    }

    override fun onDestroy() {
        hideToast()
        button?.let { view ->
            try {
                windowManager?.removeView(view)
            } catch (_: Exception) {
            }
        }
        button = null
        projection?.stop()
        projection = null
        running = false
        super.onDestroy()
    }

    private fun startAsForeground(withProjection: Boolean) {
        ensureChannel()
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setContentTitle(pref("notificationTitle", "小悬浮记账"))
            .setContentText(pref("notificationBody", "双击按钮记录当前页账单"))
            .setSmallIcon(android.R.drawable.ic_menu_camera)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= 34) {
            val type = if (withProjection) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION or
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            } else {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            }
            startForeground(NOTIFICATION_ID, notification, type)
        } else if (Build.VERSION.SDK_INT >= 29 && withProjection) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun attachProjection(resultCode: Int, data: Intent) {
        startAsForeground(withProjection = true)
        val manager = getSystemService(MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        projection?.stop()
        projection = manager.getMediaProjection(resultCode, data)
        projection?.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() {
                projection = null
            }
        }, handler)
    }

    private fun showButton() {
        if (button != null) return
        windowManager = getSystemService(WINDOW_SERVICE) as WindowManager
        val size = (48 * resources.displayMetrics.density).toInt()
        val view = TextView(this).apply {
            text = pref("button", "双击\n记账")
            setTextColor(Color.parseColor("#3A2D00"))
            textSize = 11f
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#F8C91C"))
            }
        }
        val params = overlayParams(size, size).apply {
            gravity = Gravity.TOP or Gravity.START
            x = resources.displayMetrics.widthPixels - size - (14 * resources.displayMetrics.density).toInt()
            y = resources.displayMetrics.heightPixels - size - (120 * resources.displayMetrics.density).toInt()
        }
        view.setOnTouchListener { _, event -> onButtonTouch(view, params, event) }
        windowManager?.addView(view, params)
        button = view
        running = true
    }

    private fun onButtonTouch(view: View, params: WindowManager.LayoutParams, event: MotionEvent): Boolean {
        when (event.action) {
            MotionEvent.ACTION_DOWN -> {
                downX = event.rawX
                downY = event.rawY
                startX = params.x
                startY = params.y
                dragged = false
            }
            MotionEvent.ACTION_MOVE -> {
                val dx = event.rawX - downX
                val dy = event.rawY - downY
                if (abs(dx) > 12 || abs(dy) > 12) dragged = true
                if (dragged) {
                    params.x = startX + dx.toInt()
                    params.y = startY + dy.toInt()
                    windowManager?.updateViewLayout(view, params)
                }
            }
            MotionEvent.ACTION_UP -> {
                if (!dragged) onTap()
            }
        }
        return true
    }

    private fun onTap() {
        if (capturing) return
        val now = System.currentTimeMillis()
        if (now - lastTapAt > 320) {
            lastTapAt = now
            showToast(pref("tapAgain", "再点一次即可记录当前页"))
            return
        }
        lastTapAt = 0
        if (projection == null) {
            showToast(pref("permission", "需要打开悬浮窗和截屏权限，这次没有记账"))
            FloatBillBridge.requestProjectionForCapture(this)
            return
        }
        captureNow()
    }

    private fun captureNow() {
        val active = projection
        if (active == null) {
            showToast(pref("permission", "需要打开悬浮窗和截屏权限，这次没有记账"))
            FloatBillBridge.notifyPermissionMissing()
            return
        }
        capturing = true
        button?.visibility = View.INVISIBLE
        showToast(pref("recognizing", "正在识别当前页面…"))
        handler.postDelayed({ takeScreenshot(active) }, 180)
        handler.postDelayed({
            if (capturing) {
                capturing = false
                button?.visibility = View.VISIBLE
            }
        }, 2500)
    }

    private fun takeScreenshot(active: MediaProjection) {
        val metrics = resources.displayMetrics
        val width = metrics.widthPixels
        val height = metrics.heightPixels
        val density = metrics.densityDpi
        val reader = ImageReader.newInstance(width, height, PixelFormat.RGBA_8888, 2)
        var display: VirtualDisplay? = null
        reader.setOnImageAvailableListener({ source ->
            val image = source.acquireLatestImage() ?: return@setOnImageAvailableListener
            try {
                val plane = image.planes[0]
                val buffer = plane.buffer
                val pixelStride = plane.pixelStride
                val rowStride = plane.rowStride
                val rowPadding = rowStride - pixelStride * width
                val bitmap = Bitmap.createBitmap(
                    width + rowPadding / pixelStride,
                    height,
                    Bitmap.Config.ARGB_8888,
                )
                bitmap.copyPixelsFromBuffer(buffer)
                val cropped = Bitmap.createBitmap(bitmap, 0, 0, width, height)
                val dir = File(cacheDir, "float_bill").apply { mkdirs() }
                val file = File(dir, "capture_${System.currentTimeMillis()}.png")
                FileOutputStream(file).use { cropped.compress(Bitmap.CompressFormat.PNG, 100, it) }
                handler.post {
                    button?.visibility = View.VISIBLE
                    capturing = false
                    FloatBillBridge.notifyCaptured(this@FloatBillService, file.absolutePath)
                }
            } catch (_: Exception) {
                handler.post {
                    button?.visibility = View.VISIBLE
                    capturing = false
                    showToast(pref("permission", "需要打开悬浮窗和截屏权限，这次没有记账"))
                }
            } finally {
                image.close()
                display?.release()
                reader.close()
            }
        }, handler)
        display = active.createVirtualDisplay(
            "float-bill",
            width,
            height,
            density,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
            reader.surface,
            null,
            handler,
        )
    }

    fun showResult(text: String) {
        handler.post { showToast(text) }
    }

    private fun showToast(text: String) {
        hideToast()
        val view = TextView(this).apply {
            this.text = text
            setTextColor(Color.parseColor("#1C1C1E"))
            textSize = 13f
            setPadding(36, 28, 36, 28)
            background = GradientDrawable().apply {
                cornerRadius = 28f
                setColor(Color.WHITE)
            }
        }
        val params = overlayParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
        ).apply {
            gravity = Gravity.BOTTOM
            y = (18 * resources.displayMetrics.density).toInt()
            horizontalMargin = 0.04f
        }
        try {
            windowManager?.addView(view, params)
            toast = view
            handler.postDelayed({ hideToast() }, 3200)
        } catch (_: Exception) {
        }
    }

    private fun hideToast() {
        toast?.let { view ->
            try {
                windowManager?.removeView(view)
            } catch (_: Exception) {
            }
        }
        toast = null
    }

    private fun overlayParams(width: Int, height: Int): WindowManager.LayoutParams {
        val type = if (Build.VERSION.SDK_INT >= 26) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }
        return WindowManager.LayoutParams(
            width,
            height,
            type,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT,
        )
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < 26) return
        val manager = getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL_ID) == null) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "小悬浮记账", NotificationManager.IMPORTANCE_LOW),
            )
        }
    }

    private fun pref(key: String, fallback: String): String {
        return getSharedPreferences(PREFS, MODE_PRIVATE).getString(key, fallback) ?: fallback
    }

    companion object {
        const val ACTION_CAPTURE = "com.tntlikely.beecount.FLOAT_CAPTURE"
        private const val EXTRA_RESULT_CODE = "resultCode"
        private const val EXTRA_RESULT_DATA = "resultData"
        private const val CHANNEL_ID = "float_bill"
        private const val NOTIFICATION_ID = 7101
        private const val PREFS = "float_bill_prefs"
        @Volatile
        var running = false
        private var instance: FloatBillService? = null

        fun rememberStrings(context: Context, strings: Map<*, *>?) {
            if (strings == null) return
            val editor = context.getSharedPreferences(PREFS, MODE_PRIVATE).edit()
            for ((key, value) in strings) {
                if (key is String && value is String) editor.putString(key, value)
            }
            editor.apply()
        }

        fun start(context: Context) {
            val intent = Intent(context, FloatBillService::class.java)
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent) else context.startService(intent)
        }

        fun startWithProjection(context: Context, resultCode: Int, data: Intent) {
            val intent = Intent(context, FloatBillService::class.java)
            intent.putExtra(EXTRA_RESULT_CODE, resultCode)
            intent.putExtra(EXTRA_RESULT_DATA, data)
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent) else context.startService(intent)
        }

        fun requestCapture(context: Context) {
            val intent = Intent(context, FloatBillService::class.java)
            intent.action = ACTION_CAPTURE
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent) else context.startService(intent)
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, FloatBillService::class.java))
        }

        fun showResult(text: String) {
            instance?.showResult(text)
        }
    }

    override fun onCreate() {
        super.onCreate()
        instance = this
    }
}
