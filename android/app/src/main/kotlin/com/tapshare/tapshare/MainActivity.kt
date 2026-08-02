package com.tapshare.tapshare

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.tapshare/intent"
    private var initialIntentData: List<Map<String, Any?>>? = null
    private var methodChannel: MethodChannel? = null
    private var wifiDirectManager: WifiDirectManager? = null
    private val executor = java.util.concurrent.Executors.newSingleThreadExecutor()
    private val mainHandler = android.os.Handler(android.os.Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIntent(intent, true)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleIntent(intent, false)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        
        val wifiDirectChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.tapshare/wifi_direct")
        wifiDirectManager = WifiDirectManager(this, wifiDirectChannel)

        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialIntent" -> {
                    result.success(initialIntentData)
                    initialIntentData = null
                }
                "startBleAdvertising" -> {
                    val uuidStr = call.argument<String>("uuid") ?: "0000ffe0-0000-1000-8000-00805f9b34fb"
                    val manufacturerData = call.argument<ByteArray>("manufacturerData")
                    startBleAdvertising(uuidStr, manufacturerData, result)
                }
                "stopBleAdvertising" -> {
                    stopBleAdvertising(result)
                }
                else -> result.notImplemented()
            }
        }
    }

    private var advertiseCallback: android.bluetooth.le.AdvertiseCallback? = null

    private fun startBleAdvertising(uuidStr: String, manufacturerData: ByteArray?, result: MethodChannel.Result) {
        val bluetoothManager = getSystemService(android.content.Context.BLUETOOTH_SERVICE) as android.bluetooth.BluetoothManager
        val adapter = bluetoothManager.adapter
        if (adapter == null || !adapter.isEnabled) {
            result.error("BLUETOOTH_DISABLED", "Bluetooth is not enabled", null)
            return
        }
        val advertiser = adapter.bluetoothLeAdvertiser
        if (advertiser == null) {
            result.error("ADVERTISER_NOT_SUPPORTED", "BLE Advertising not supported", null)
            return
        }
        
        // Stop existing advertisement before starting a new one
        if (advertiseCallback != null) {
            try {
                advertiser.stopAdvertising(advertiseCallback)
            } catch (e: SecurityException) { /* ignore */ }
            advertiseCallback = null
        }

        val settings = android.bluetooth.le.AdvertiseSettings.Builder()
            .setAdvertiseMode(android.bluetooth.le.AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY)
            .setTxPowerLevel(android.bluetooth.le.AdvertiseSettings.ADVERTISE_TX_POWER_HIGH)
            .setConnectable(false) // We don't need GATT connections for proximity detection
            .build()

        val data = android.bluetooth.le.AdvertiseData.Builder()
            .setIncludeDeviceName(false)
            .addServiceUuid(android.os.ParcelUuid.fromString(uuidStr))
            .build()

        // Only add scan response if manufacturer data fits (max ~25 bytes)
        var scanResponse: android.bluetooth.le.AdvertiseData? = null
        if (manufacturerData != null && manufacturerData.isNotEmpty() && manufacturerData.size <= 24) {
            scanResponse = android.bluetooth.le.AdvertiseData.Builder()
                .addManufacturerData(0xFFFF, manufacturerData)
                .build()
        }

        advertiseCallback = object : android.bluetooth.le.AdvertiseCallback() {
            override fun onStartSuccess(settingsInEffect: android.bluetooth.le.AdvertiseSettings) {
                result.success(true)
            }
            override fun onStartFailure(errorCode: Int) {
                advertiseCallback = null
                result.error("ADVERTISE_FAILED", "Error code: $errorCode", null)
            }
        }

        try {
            if (scanResponse != null) {
                advertiser.startAdvertising(settings, data, scanResponse, advertiseCallback)
            } else {
                advertiser.startAdvertising(settings, data, advertiseCallback)
            }
        } catch (e: SecurityException) {
            advertiseCallback = null
            result.error("SECURITY_EXCEPTION", e.message, null)
        }
    }

    private fun stopBleAdvertising(result: MethodChannel.Result) {
        if (advertiseCallback == null) {
            result.success(true)
            return
        }
        val bluetoothManager = getSystemService(android.content.Context.BLUETOOTH_SERVICE) as android.bluetooth.BluetoothManager
        val advertiser = bluetoothManager.adapter?.bluetoothLeAdvertiser
        try {
            advertiser?.stopAdvertising(advertiseCallback)
        } catch (e: SecurityException) {
            // Ignore
        }
        advertiseCallback = null
        result.success(true)
    }

    private fun handleIntent(intent: Intent?, isInitial: Boolean) {
        if (intent == null) return

        val action = intent.action
        val type = intent.type

        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return

        // Process ContentResolver queries on a background thread to avoid ANR/black screen
        executor.execute {
            val resultList = mutableListOf<Map<String, Any?>>()

            if (Intent.ACTION_SEND == action && type != null) {
                val uri = intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
                if (uri != null) {
                    extractUriMetadata(uri, type)?.let { resultList.add(it) }
                }
            } else if (Intent.ACTION_SEND_MULTIPLE == action && type != null) {
                val uris = intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
                uris?.forEach { uri ->
                    extractUriMetadata(uri, type)?.let { resultList.add(it) }
                }
            }

            mainHandler.post {
                if (resultList.isNotEmpty()) {
                    if (isInitial && methodChannel == null) {
                        initialIntentData = resultList
                    } else {
                        methodChannel?.invokeMethod("onNewIntent", resultList)
                    }
                }
            }
        }
    }

    private fun extractUriMetadata(uri: Uri, fallbackMimeType: String?): Map<String, Any?>? {
        var name: String? = null
        var size: Long = 0L

        try {
            contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIndex = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (nameIndex != -1) {
                        name = cursor.getString(nameIndex)
                    }
                    val sizeIndex = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (sizeIndex != -1 && !cursor.isNull(sizeIndex)) {
                        size = cursor.getLong(sizeIndex)
                    }
                }
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }

        if (name == null) {
            name = uri.lastPathSegment ?: "shared_file"
        }

        val mimeType = contentResolver.getType(uri) ?: fallbackMimeType ?: "*/*"

        return mapOf(
            "contentUri" to uri.toString(),
            "name" to name,
            "size" to size,
            "mimeType" to mimeType
        )
    }
}
