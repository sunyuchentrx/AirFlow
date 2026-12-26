package com.airflow.airflow

import android.app.Activity
import android.content.Intent
import android.net.VpnService
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_NAME = "com.airflow/android_vpn"
        private const val VPN_PERMISSION_REQUEST = 4096
    }

    private var pendingStartResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL_NAME
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "startVpn" -> handleStartVpn(result)
                "stopVpn" -> {
                    val stopIntent = Intent(this, AirFlowVpnService::class.java).apply {
                        action = AirFlowVpnService.ACTION_STOP
                    }
                    startService(stopIntent)
                    result.success(true)
                }
                "protectSocket" -> {
                    val fd = call.argument<Int>("fd") ?: -1
                    val ok = if (fd >= 0) {
                        AirFlowVpnService.activeInstance?.protectSocket(fd) ?: false
                    } else {
                        false
                    }
                    result.success(ok)
                }
                "isVpnRunning" -> result.success(AirFlowVpnService.isRunning)
                else -> result.notImplemented()
            }
        }
    }

    private fun handleStartVpn(result: MethodChannel.Result) {
        val prepareIntent = VpnService.prepare(this)
        if (prepareIntent != null) {
            pendingStartResult = result
            @Suppress("DEPRECATION")
            startActivityForResult(prepareIntent, VPN_PERMISSION_REQUEST)
        } else {
            launchVpnService(result)
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == VPN_PERMISSION_REQUEST) {
            val result = pendingStartResult
            pendingStartResult = null
            if (result == null) return
            if (resultCode == Activity.RESULT_OK) {
                launchVpnService(result)
            } else {
                result.error("VPN_PERMISSION_DENIED", "用户取消了 VPN 授权", null)
            }
        }
    }

    private fun launchVpnService(result: MethodChannel.Result) {
        var replied = false
        AirFlowVpnService.onEstablishedListener = { fd ->
            runOnUiThread {
                if (!replied) {
                    replied = true
                    if (fd >= 0) {
                        result.success(fd)
                    } else {
                        result.error("VPN_ESTABLISH_FAILED", "无法建立 Android VPN 接口", null)
                    }
                }
            }
        }
        val intent = Intent(this, AirFlowVpnService::class.java).apply {
            action = AirFlowVpnService.ACTION_START
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }
}
