package dev.charmcam.charm_cam_app

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiNetworkSpecifier
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Channel "charmcam/wifi": join the camera's hotspot for this app only
 * (WifiNetworkSpecifier, Android 10+) and route the process through it, so
 * plain HTTP to 192.168.4.1 works without touching the phone's saved networks.
 */
class MainActivity : FlutterActivity() {
    private var callback: ConnectivityManager.NetworkCallback? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "charmcam/wifi")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "join" -> join(
                        call.argument<String>("ssid") ?: "",
                        call.argument<String>("pass") ?: "",
                        result
                    )
                    "leave" -> { leave(); result.success(null) }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "charmcam/perm")
            .setMethodCallHandler { call, result ->
                if (call.method == "ble") requestBlePermissions(result) else result.notImplemented()
            }
    }

    // ---- Bluetooth runtime permissions (no plugin) ----
    private var permResult: MethodChannel.Result? = null

    private fun requestBlePermissions(result: MethodChannel.Result) {
        val perms = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
            arrayOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
        else arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
        if (perms.all { checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }) {
            result.success(true)
            return
        }
        permResult?.success(false)
        permResult = result
        requestPermissions(perms, 4711)
    }

    override fun onRequestPermissionsResult(code: Int, perms: Array<out String>, res: IntArray) {
        super.onRequestPermissionsResult(code, perms, res)
        if (code == 4711) {
            permResult?.success(res.isNotEmpty() && res.all { it == PackageManager.PERMISSION_GRANTED })
            permResult = null
        }
    }

    private fun join(ssid: String, pass: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.error("unsupported", "Android 10 or newer is required; join the camera Wi-Fi manually", null)
            return
        }
        leave()
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val spec = WifiNetworkSpecifier.Builder().setSsid(ssid).apply {
            if (pass.isNotEmpty()) setWpa2Passphrase(pass)
        }.build()
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .setNetworkSpecifier(spec)
            .build()

        var replied = false
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                cm.bindProcessToNetwork(network)
                if (!replied) { replied = true; runOnUiThread { result.success(true) } }
            }
            override fun onUnavailable() {
                if (!replied) {
                    replied = true
                    runOnUiThread { result.error("unavailable", "Could not join $ssid", null) }
                }
            }
            override fun onLost(network: Network) {
                cm.bindProcessToNetwork(null)
            }
        }
        callback = cb
        cm.requestNetwork(request, cb, 30_000)
    }

    private fun leave() {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        callback?.let { runCatching { cm.unregisterNetworkCallback(it) } }
        callback = null
        cm.bindProcessToNetwork(null)
    }

    override fun onDestroy() {
        leave()
        super.onDestroy()
    }
}
