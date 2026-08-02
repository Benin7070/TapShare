package com.tapshare.tapshare

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiNetworkSpecifier
import android.net.wifi.p2p.WifiP2pConfig
import android.net.wifi.p2p.WifiP2pGroup
import android.net.wifi.p2p.WifiP2pManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class WifiDirectManager(private val context: Context, private val methodChannel: MethodChannel) : MethodChannel.MethodCallHandler {
    private val wifiP2pManager: WifiP2pManager? by lazy {
        context.getSystemService(Context.WIFI_P2P_SERVICE) as? WifiP2pManager
    }
    private val channel: WifiP2pManager.Channel? by lazy {
        wifiP2pManager?.initialize(context, Looper.getMainLooper(), null)
    }
    private val connectivityManager: ConnectivityManager by lazy {
        context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    }
    private var networkCallback: ConnectivityManager.NetworkCallback? = null

    init {
        methodChannel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "checkHardwareState" -> {
                val error = checkAndPromptHardwareState()
                if (error != null) {
                    result.error(error, "Hardware requirement missing: $error", null)
                } else {
                    result.success(true)
                }
            }
            "createGroup" -> createGroup(call, result)
            "removeGroup" -> removeGroup(result)
            "connectToGroup" -> connectToGroup(call, result)
            "disconnectFromGroup" -> disconnectFromGroup(result)
            else -> result.notImplemented()
        }
    }

    private fun createGroup(call: MethodCall, result: MethodChannel.Result) {
        if (wifiP2pManager == null || channel == null) {
            result.error("WIFI_DIRECT_ERROR", "WifiP2pManager not available", null)
            return
        }

        val ssid = call.argument<String>("ssid")
        val password = call.argument<String>("password")

        val hardwareError = checkAndPromptHardwareState()
        if (hardwareError != null) {
            result.error(hardwareError, "Hardware requirement missing: $hardwareError", null)
            return
        }

        try {
            // First, remove any existing group to ensure a clean state
            wifiP2pManager?.removeGroup(channel!!, object : WifiP2pManager.ActionListener {
                override fun onSuccess() {
                    Handler(Looper.getMainLooper()).postDelayed({
                        proceedCreateGroup(ssid, password, result)
                    }, 500)
                }

                override fun onFailure(reason: Int) {
                    Handler(Looper.getMainLooper()).postDelayed({
                        proceedCreateGroup(ssid, password, result)
                    }, 500)
                }
            })
        } catch (e: SecurityException) {
            result.error("SECURITY_EXCEPTION", "Missing permissions", null)
        }
    }

    private fun proceedCreateGroup(ssid: String?, password: String?, result: MethodChannel.Result, retries: Int = 1) {
        try {
            val listener = object : WifiP2pManager.ActionListener {
                override fun onSuccess() {
                    // Group created successfully! Now we need the SSID and Passphrase
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        wifiP2pManager?.requestGroupInfo(channel!!) { group ->
                            if (group != null) {
                                wifiP2pManager?.requestConnectionInfo(channel!!) { connInfo ->
                                    val actualIp = connInfo?.groupOwnerAddress?.hostAddress ?: "192.168.49.1"
                                    val info = mapOf(
                                        "wifiSsid" to group.networkName,
                                        "wifiPassword" to group.passphrase,
                                        "hostIp" to actualIp,
                                        "port" to 8888
                                    )
                                    result.success(info)
                                }
                            } else {
                                result.error("GROUP_INFO_FAILED", "Group was created but info is null", null)
                            }
                        }
                    } else {
                        result.error("UNSUPPORTED", "Android 10+ required to read group info", null)
                    }
                }

                override fun onFailure(reason: Int) {
                    if (reason == 2 && retries > 0) { // 2 = BUSY
                        Handler(Looper.getMainLooper()).postDelayed({
                            proceedCreateGroup(ssid, password, result, retries - 1)
                        }, 1000)
                    } else {
                        result.error("CREATE_GROUP_FAILED", "Error code: $reason", null)
                    }
                }
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && ssid != null && password != null) {
                val config = WifiP2pConfig.Builder()
                    .setNetworkName(ssid)
                    .setPassphrase(password)
                    .build()
                wifiP2pManager?.createGroup(channel!!, config, listener)
            } else {
                wifiP2pManager?.createGroup(channel!!, listener)
            }
        } catch (e: SecurityException) {
            result.error("SECURITY_EXCEPTION", "Missing permissions", null)
        }
    }

    private fun removeGroup(result: MethodChannel.Result) {
        try {
            wifiP2pManager?.removeGroup(channel!!, object : WifiP2pManager.ActionListener {
                override fun onSuccess() {
                    result.success(true)
                }
                override fun onFailure(reason: Int) {
                    result.error("REMOVE_GROUP_FAILED", "Error code: $reason", null)
                }
            })
        } catch (e: SecurityException) {
            result.error("SECURITY_EXCEPTION", "Missing permissions", null)
        }
    }

    private fun connectToGroup(call: MethodCall, result: MethodChannel.Result) {
        val ssid = call.argument<String>("ssid")
        val password = call.argument<String>("password")

        if (ssid == null || password == null) {
            result.error("INVALID_ARGS", "Missing SSID or Password", null)
            return
        }

        val hardwareError = checkAndPromptHardwareState()
        if (hardwareError != null) {
            result.error(hardwareError, "Hardware requirement missing: $hardwareError", null)
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val specifier = WifiNetworkSpecifier.Builder()
                .setSsid(ssid)
                .setWpa2Passphrase(password)
                .build()

            val request = NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                .setNetworkSpecifier(specifier)
                .build()

            networkCallback = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    super.onAvailable(network)
                    // Bind the process to this specific network
                    connectivityManager.bindProcessToNetwork(network)
                    
                    // Delay slightly to ensure network stack is fully routed
                    Handler(Looper.getMainLooper()).postDelayed({
                        result.success(true)
                    }, 500)
                }

                override fun onUnavailable() {
                    super.onUnavailable()
                    result.error("CONNECT_FAILED", "Network unavailable", null)
                }
            }

            try {
                connectivityManager.requestNetwork(request, networkCallback!!)
            } catch (e: SecurityException) {
                result.error("SECURITY_EXCEPTION", "Missing permissions", null)
            }
        } else {
            result.error("UNSUPPORTED", "Android 10+ required for WifiNetworkSpecifier", null)
        }
    }

    private fun disconnectFromGroup(result: MethodChannel.Result) {
        if (networkCallback != null) {
            try {
                connectivityManager.unregisterNetworkCallback(networkCallback!!)
                connectivityManager.bindProcessToNetwork(null)
                networkCallback = null
            } catch (e: Exception) {
                // Ignore
            }
        }
        result.success(true)
    }

    private fun checkAndPromptHardwareState(): String? {
        val wifiManager = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? android.net.wifi.WifiManager
        if (wifiManager?.isWifiEnabled != true) {
            // Wi-Fi is OFF. We just return the error code so Flutter can handle it gracefully.
            return "WIFI_DISABLED"
        }

        val locationManager = context.getSystemService(Context.LOCATION_SERVICE) as? android.location.LocationManager
        var isLocationEnabled = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            isLocationEnabled = locationManager?.isLocationEnabled == true
        } else {
            val mode = android.provider.Settings.Secure.getInt(context.contentResolver, android.provider.Settings.Secure.LOCATION_MODE, android.provider.Settings.Secure.LOCATION_MODE_OFF)
            isLocationEnabled = mode != android.provider.Settings.Secure.LOCATION_MODE_OFF
        }

        if (!isLocationEnabled) {
            // Location is OFF. We just return the error code so Flutter can handle it gracefully.
            return "LOCATION_DISABLED"
        }

        return null // All hardware states are valid!
    }
}
