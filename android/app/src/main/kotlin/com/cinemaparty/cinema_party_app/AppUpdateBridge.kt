package com.cinemaparty.cinema_party_app

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * جسر لتثبيت ملف APK محمّل من داخل التطبيق عبر FileProvider وصلاحية REQUEST_INSTALL_PACKAGES.
 */
class AppUpdateBridge(private val context: Context) : MethodChannel.MethodCallHandler {

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getUpdatesDir" -> {
                val dir = File(context.cacheDir, "updates").apply { mkdirs() }
                result.success(dir.absolutePath)
            }
            "installApk" -> {
                val path = call.argument<String>("path")
                if (path.isNullOrBlank()) {
                    result.error("INVALID_PATH", "APK path is required", null)
                    return
                }
                installApk(path, result)
            }
            "getSupportedAbis" -> {
                result.success(Build.SUPPORTED_ABIS.toList())
            }
            else -> result.notImplemented()
        }
    }

    private fun installApk(path: String, result: MethodChannel.Result) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                !context.packageManager.canRequestPackageInstalls()
            ) {
                val permIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:${context.packageName}")
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(permIntent)
                result.success("NEED_PERMISSION")
                return
            }

            val apkFile = File(path)
            if (!apkFile.exists()) {
                result.error("FILE_NOT_FOUND", "APK file does not exist", null)
                return
            }

            val contentUri = FileProvider.getUriForFile(
                context,
                "${context.packageName}.fileprovider",
                apkFile
            )

            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            context.startActivity(installIntent)
            result.success("LAUNCHED")
        } catch (t: Throwable) {
            result.error("INSTALL_FAILED", t.message ?: "Failed to launch installer", null)
        }
    }
}
