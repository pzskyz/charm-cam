package dev.charmcam.charm_cam_app

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.content.ContentUris
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.net.wifi.WifiNetworkSpecifier
import android.location.Location
import android.location.LocationManager
import android.os.Build
import android.provider.MediaStore
import android.util.Size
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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "charmcam/pick")
            .setMethodCallHandler { call, result ->
                if (call.method == "image") pickImage(result) else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "charmcam/album")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "list" -> background(result) { listAlbum() }
                    "thumb" -> background(result) {
                        thumb(call.argument<String>("uri") ?: "", call.argument<Int>("px") ?: 256)
                    }
                    "copy" -> background(result) { copyToCache(call.argument<String>("uri") ?: "") }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "charmcam/location")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "permit" -> requestLocationPermission(result)
                    "current" -> currentLocation(result)
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "charmcam/perm")
            .setMethodCallHandler { call, result ->
                if (call.method == "ble") requestBlePermissions(result) else result.notImplemented()
            }
    }

    // ---- Album "Charm-Cam" in the gallery (MediaStore; our own files need no permission) ----
    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        Thread {
            try {
                val r = work()
                runOnUiThread { result.success(r) }
            } catch (e: Exception) {
                runOnUiThread { result.error("album", e.message, null) }
            }
        }.start()
    }

    private fun listAlbum(): List<Map<String, Any>> {
        val out = ArrayList<Map<String, Any>>()
        val proj = arrayOf(
            MediaStore.Images.Media._ID, MediaStore.Images.Media.DISPLAY_NAME, MediaStore.Images.Media.SIZE,
            MediaStore.Images.Media.DATE_ADDED, MediaStore.Images.Media.WIDTH, MediaStore.Images.Media.HEIGHT
        )
        contentResolver.query(
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI, proj,
            "${MediaStore.Images.Media.BUCKET_DISPLAY_NAME} = ?", arrayOf("Charm-Cam"),
            "${MediaStore.Images.Media.DATE_ADDED} DESC, ${MediaStore.Images.Media._ID} DESC"
        )?.use { c ->
            while (c.moveToNext()) {
                val uri = ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, c.getLong(0))
                out.add(mapOf(
                    "uri" to uri.toString(), "name" to (c.getString(1) ?: ""), "size" to c.getLong(2),
                    "added" to c.getLong(3) * 1000L, "w" to c.getInt(4), "h" to c.getInt(5)
                ))
            }
        }
        return out
    }

    private fun thumb(uriText: String, px: Int): ByteArray {
        val uri = Uri.parse(uriText)
        val bmp: Bitmap = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            contentResolver.loadThumbnail(uri, Size(px, px), null) // honours the EXIF rotation
        } else {
            val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            contentResolver.openInputStream(uri)!!.use { BitmapFactory.decodeStream(it, null, o) }
            var sample = 1
            while (o.outWidth / (sample * 2) >= px) sample *= 2
            val d = BitmapFactory.Options().apply { inSampleSize = sample }
            contentResolver.openInputStream(uri)!!.use { BitmapFactory.decodeStream(it, null, d) }!!
        }
        val buf = java.io.ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.JPEG, 82, buf)
        return buf.toByteArray()
    }

    private fun copyToCache(uriText: String): String {
        val uri = Uri.parse(uriText)
        val out = java.io.File(cacheDir, "album_${uri.lastPathSegment}.jpg")
        contentResolver.openInputStream(uri)!!.use { inp -> out.outputStream().use { inp.copyTo(it) } }
        return out.absolutePath
    }

    // ---- Photo picker (system document UI, no storage permission needed) ----
    private var pickResult: MethodChannel.Result? = null

    private fun pickImage(result: MethodChannel.Result) {
        pickResult?.success(null)
        pickResult = result
        val i = Intent(Intent.ACTION_GET_CONTENT).apply {
            type = "image/*"
            addCategory(Intent.CATEGORY_OPENABLE)
        }
        startActivityForResult(Intent.createChooser(i, "Choose a photo"), 4712)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(code: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(code, resultCode, data)
        if (code != 4712) return
        val r = pickResult ?: return
        pickResult = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) { r.success(null); return }
        Thread {
            try {
                val out = java.io.File(cacheDir, "pick_${System.currentTimeMillis()}.jpg")
                contentResolver.openInputStream(uri)!!.use { inp -> out.outputStream().use { inp.copyTo(it) } }
                runOnUiThread { r.success(out.absolutePath) }
            } catch (e: Exception) {
                runOnUiThread { r.error("read", e.message, null) }
            }
        }.start()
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
        if (code == 4713) {
            // Approximate is enough for a geotag: accept either.
            locResult?.success(res.any { it == PackageManager.PERMISSION_GRANTED })
            locResult = null
        }
    }

    // ---- Location for geotags (LocationManager: no Play services) ----
    private var locResult: MethodChannel.Result? = null
    private val locPerms = arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)

    private fun hasLocation() = locPerms.any { checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }

    private fun requestLocationPermission(result: MethodChannel.Result) {
        if (hasLocation()) { result.success(true); return }
        locResult?.success(false)
        locResult = result
        requestPermissions(locPerms, 4713)
    }

    private fun fixMap(l: Location): Map<String, Any?> = mapOf(
        "lat" to l.latitude, "lon" to l.longitude,
        "alt" to (if (l.hasAltitude()) l.altitude else null), "time" to l.time
    )

    /** The newest known position; asks for a fresh one (10 s max) when that is over 2 minutes old. */
    @Suppress("MissingPermission")
    private fun currentLocation(result: MethodChannel.Result) {
        if (!hasLocation()) { result.success(null); return }
        val lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val providers = lm.getProviders(true)
        val last = providers.mapNotNull { runCatching { lm.getLastKnownLocation(it) }.getOrNull() }.maxByOrNull { it.time }
        val fresh = last != null && System.currentTimeMillis() - last.time < 120_000
        if (fresh || Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            result.success(last?.let { fixMap(it) })
            return
        }
        val provider = when {
            providers.contains(LocationManager.GPS_PROVIDER) -> LocationManager.GPS_PROVIDER
            providers.contains(LocationManager.NETWORK_PROVIDER) -> LocationManager.NETWORK_PROVIDER
            else -> null
        }
        if (provider == null) { result.success(last?.let { fixMap(it) }); return }
        var replied = false
        val signal = android.os.CancellationSignal()
        val timeout = android.os.Handler(mainLooper)
        timeout.postDelayed({
            if (!replied) { replied = true; signal.cancel(); result.success(last?.let { fixMap(it) }) }
        }, 10_000)
        lm.getCurrentLocation(provider, signal, mainExecutor) { l ->
            if (!replied) { replied = true; result.success((l ?: last)?.let { fixMap(it) }) }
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
