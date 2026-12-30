package com.tntlikely.beecount

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

object FloatBillBridge {
    const val CHANNEL = "com.tntlikely.beecount/float_bill"

    @Volatile
    var messenger: BinaryMessenger? = null

    private val main = Handler(Looper.getMainLooper())
    private var pendingEnable: MethodChannel.Result? = null
    private var pendingCapture = false

    fun beginEnable(activity: Activity, result: MethodChannel.Result, strings: Map<*, *>?) {
        if (!Settings.canDrawOverlays(activity)) {
            result.error("overlay", "overlay permission missing", null)
            return
        }
        pendingEnable?.error("busy", "enable already pending", null)
        pendingEnable = result
        FloatBillService.rememberStrings(activity, strings)
        activity.startActivity(Intent(activity, FloatCaptureActivity::class.java))
    }

    fun onProjectionResult(context: Context, granted: Boolean, resultCode: Int, data: Intent?) {
        val pending = pendingEnable
        pendingEnable = null
        if (!granted || data == null) {
            pending?.success(false)
            if (pendingCapture) {
                pendingCapture = false
                notifyFlutter("onPermissionMissing", null)
            }
            return
        }
        FloatBillService.startWithProjection(context, resultCode, data)
        pending?.success(true)
        if (pendingCapture) {
            pendingCapture = false
            FloatBillService.requestCapture(context)
        }
    }

    fun requestProjectionForCapture(context: Context) {
        pendingCapture = true
        val intent = Intent(context, FloatCaptureActivity::class.java)
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
    }

    fun notifyCaptured(context: Context, path: String) {
        if (messenger == null) {
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            if (launch != null) {
                launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                launch.putExtra("float_capture_path", path)
                context.startActivity(launch)
            }
            return
        }
        notifyFlutter("onCaptured", path)
    }

    fun notifyPermissionMissing() {
        notifyFlutter("onPermissionMissing", null)
    }

    private fun notifyFlutter(method: String, argument: Any?) {
        val current = messenger
        if (current == null) return
        main.post {
            MethodChannel(current, CHANNEL).invokeMethod(method, argument)
        }
    }
}
