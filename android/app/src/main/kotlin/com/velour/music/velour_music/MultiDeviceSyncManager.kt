package com.velour.music.velour_music

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import android.net.wifi.WpsInfo
import android.net.wifi.p2p.WifiP2pConfig
import android.net.wifi.p2p.WifiP2pDevice
import android.net.wifi.p2p.WifiP2pDeviceList
import android.net.wifi.p2p.WifiP2pInfo
import android.net.wifi.p2p.WifiP2pManager
import android.net.wifi.p2p.nsd.WifiP2pDnsSdServiceInfo
import android.net.wifi.p2p.nsd.WifiP2pDnsSdServiceRequest
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.BufferedWriter
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.abs

/**
 * Native Android Wi-Fi Direct + UDP (IMA-ADPCM) + TCP Control engine for
 * Local Multi-Device Audio Sync (Host master / Receiver synchronized speaker playback).
 */
class MultiDeviceSyncManager(
    private val context: Context,
    private val nativeAudioEngine: NativeAudioEngine,
    private val onSyncEvent: (event: String, payload: Map<String, Any?>) -> Unit
) {
    companion object {
        const val SERVICE_INSTANCE = "DesiBeatsSync"
        const val SERVICE_TYPE = "_desibeats_sync._tcp"
        const val CONTROL_PORT = 45890
        const val BEACON_PORT = 45891
        const val RECEIVER_UDP_PORT = 45892
        private const val TARGET_JITTER_PACKETS = 5 // ~50ms @ 10ms/packet
        private const val TARGET_JITTER_MS = 58L
        // Base transit budget from host tap -> Wi-Fi -> Receiver jitter buffer before HAL delta adjustment
        private const val BASE_TRANSIT_ALIGNMENT_MS = 45
    }

    private enum class Role { NONE, HOST, RECEIVER }

    private data class PeerMetadata(
        val deviceAddress: String,
        var deviceName: String,
        var sessionId: String? = null,
        var role: String = "unknown",
        var p2pStatus: Int = WifiP2pDevice.AVAILABLE,
        var p2pSsid: String? = null,
        var p2pPassphrase: String? = null
    )

    private data class ConnectedReceiverClient(
        val peerId: String,
        val deviceName: String,
        val socket: Socket,
        val writer: BufferedWriter,
        var udpAddress: InetAddress,
        var udpPort: Int = RECEIVER_UDP_PORT,
        var accepted: Boolean = false,
        var lastSeenMs: Long = System.currentTimeMillis(),
        var halBufferMs: Int = 40
    )

    private data class PendingOutgoingInvite(
        val requestId: String,
        val peerId: String,
        val deviceName: String
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val netWriteExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "DesiBeats-NetWrite").apply { isDaemon = true }
    }
    private val wifiP2pManager =
        context.getSystemService(Context.WIFI_P2P_SERVICE) as? WifiP2pManager
    private var p2pChannel: WifiP2pManager.Channel? = null
    private var receiverRegistered = false

    private val role = AtomicInteger(Role.NONE.ordinal)
    private var localDeviceName: String = Build.MODEL ?: "DesiBeats Device"
    private var sessionId: String = ""
    private var sessionHash: Int = 0
    private val trackGeneration = AtomicInteger(1)
    private val udpSequence = AtomicInteger(0)

    // Host networking state
    private val hostRunning = AtomicBoolean(false)
    private var tcpServerSocket: ServerSocket? = null
    private var hostUdpSocket: DatagramSocket? = null
    private var tcpAcceptThread: Thread? = null
    private var hostAudioThread: Thread? = null
    private var hostBeaconThread: Thread? = null
    private var hostBeaconSocket: DatagramSocket? = null
    private var localServiceInfo: WifiP2pDnsSdServiceInfo? = null
    private val receiversById = ConcurrentHashMap<String, ConnectedReceiverClient>()
    private val pendingOutgoingInvites = ConcurrentHashMap<String, PendingOutgoingInvite>()
    private val pendingIncomingRequests = ConcurrentHashMap<String, ConnectedReceiverClient>()

    // Receiver networking & sync state
    private val receiverRunning = AtomicBoolean(false)
    private val beaconListenerRunning = AtomicBoolean(false)
    private val serviceRequestActive = AtomicBoolean(false)
    private var receiverTcpSocket: Socket? = null
    private var receiverTcpWriter: BufferedWriter? = null
    private var receiverUdpSocket: DatagramSocket? = null
    private var receiverBeaconSocket: DatagramSocket? = null
    private var receiverControlThread: Thread? = null
    private var receiverUdpThread: Thread? = null
    private var receiverFeederThread: Thread? = null
    private var receiverBeaconThread: Thread? = null
    private var clockSyncThread: Thread? = null
    private var connectedHostAddress: InetAddress? = null
    private val jitterBuffer = AudioJitterBuffer()
    private val diagRecorder = SyncPcmDiagnostics(context, nativeAudioEngine)

    // Authoritative timeline / clock synchronization state
    @Volatile
    private var lastPlaybackStateJson: JSONObject? = null
    private val syncedPlaying = AtomicBoolean(false)
    private val syncedSpeedBits = AtomicInteger(java.lang.Float.floatToRawIntBits(1.0f))
    private val clockOffsetUs = AtomicLong(0L)
    private val clockSynced = AtomicBoolean(false)
    private val bestRttUs = AtomicLong(Long.MAX_VALUE)
    private val lastRttMs = AtomicLong(0L)
    private val lastDriftMs = AtomicInteger(0)
    private val resyncCount = AtomicInteger(0)
    private val decodeErrorCount = AtomicInteger(0)
    private val hostTimelinePosMs = AtomicLong(0L)
    private val hostTimelineStampUs = AtomicLong(0L)
    private val scheduledStartHostUs = AtomicLong(0L)

    private val discoveredPeers = ConcurrentHashMap<String, PeerMetadata>()
    private val serviceListeners = CopyOnWriteArrayList<WifiP2pDnsSdServiceRequest>()
    private var pendingTargetConnectAddress: String? = null
    private var pendingTargetRoleForConnect: Role = Role.NONE
    private var localOnlyHotspotReservation: WifiManager.LocalOnlyHotspotReservation? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var wakeLock: PowerManager.WakeLock? = null

    private val p2pReceiver = object : BroadcastReceiver() {
        @SuppressLint("MissingPermission")
        override fun onReceive(ctx: Context?, intent: Intent?) {
            when (intent?.action) {
                WifiP2pManager.WIFI_P2P_STATE_CHANGED_ACTION -> {
                    val state = intent.getIntExtra(
                        WifiP2pManager.EXTRA_WIFI_STATE,
                        WifiP2pManager.WIFI_P2P_STATE_DISABLED
                    )
                    if (state != WifiP2pManager.WIFI_P2P_STATE_ENABLED &&
                        !isHotspotActive() &&
                        !isWifiEnabled()
                    ) {
                        emitError("CONNECTION_FAILED", "Wi-Fi Direct is disabled on this device.")
                    }
                }
                WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION -> {
                    if (role.get() == Role.HOST.ordinal) return
                    val mgr = wifiP2pManager ?: return
                    val ch = p2pChannel ?: return
                    if (!hasSyncPermissions()) return
                    mgr.requestPeers(ch) { peers: WifiP2pDeviceList ->
                        for (dev in peers.deviceList) {
                            val existing = discoveredPeers[dev.deviceAddress]
                            discoveredPeers[dev.deviceAddress] = PeerMetadata(
                                deviceAddress = dev.deviceAddress,
                                deviceName = dev.deviceName ?: existing?.deviceName ?: "Android Device",
                                sessionId = existing?.sessionId,
                                role = existing?.role ?: "peer",
                                p2pStatus = dev.status,
                                p2pSsid = existing?.p2pSsid,
                                p2pPassphrase = existing?.p2pPassphrase
                            )
                        }
                        emitPeersSnapshot()
                    }
                }
                WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION -> {
                    val mgr = wifiP2pManager ?: return
                    val ch = p2pChannel ?: return
                    mgr.requestConnectionInfo(ch) { info: WifiP2pInfo? ->
                        if (info == null) return@requestConnectionInfo
                        handleP2pConnectionChanged(info)
                    }
                }
            }
        }
    }

    fun hasSyncPermissions(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.NEARBY_WIFI_DEVICES
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.ACCESS_FINE_LOCATION
            ) == PackageManager.PERMISSION_GRANTED
        }
    }

    fun requiredPermissions(): Array<String> {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            arrayOf(Manifest.permission.NEARBY_WIFI_DEVICES)
        } else {
            arrayOf(
                Manifest.permission.ACCESS_FINE_LOCATION,
                Manifest.permission.ACCESS_COARSE_LOCATION
            )
        }
    }

    fun isWifiEnabled(): Boolean {
        val wm = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        return wm?.isWifiEnabled == true
    }

    fun isHotspotActive(): Boolean {
        if (localOnlyHotspotReservation != null) return true
        val wm = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        val reflected = runCatching {
            val method = wm?.javaClass?.getDeclaredMethod("isWifiApEnabled")
            method?.isAccessible = true
            (method?.invoke(wm) as? Boolean) == true
        }.getOrDefault(false)
        if (reflected) return true

        val ifaces = runCatching { NetworkInterface.getNetworkInterfaces() }.getOrNull() ?: return false
        val wifiOff = wm?.isWifiEnabled != true
        while (ifaces.hasMoreElements()) {
            val ni = ifaces.nextElement()
            if (!ni.isUp || ni.isLoopback) continue
            val name = ni.name.lowercase()
            val isApIface = name.startsWith("ap") ||
                name.startsWith("swlan") ||
                name.startsWith("softap") ||
                name.startsWith("bridge") ||
                name.startsWith("tether") ||
                name == "wlan1" ||
                name == "wlan2"
            val isPotentialWifiAp = wifiOff && name.startsWith("wlan")
            if (!isApIface && !isPotentialWifiAp) continue
            val addrs = ni.inetAddresses
            while (addrs.hasMoreElements()) {
                val addr = addrs.nextElement()
                if (addr is Inet4Address && !addr.isLoopbackAddress) {
                    return true
                }
            }
        }
        return false
    }

    private fun getLocalHotspotOrLanIp(): String? {
        val ifaces = runCatching { NetworkInterface.getNetworkInterfaces() }.getOrNull() ?: return null
        var bestApPrivate: String? = null
        var fallbackAp: String? = null
        var bestWlanPrivate: String? = null
        var fallbackWlanIp: String? = null
        while (ifaces.hasMoreElements()) {
            val ni = ifaces.nextElement()
            if (!ni.isUp || ni.isLoopback) continue
            val name = ni.name.lowercase()
            val isApIface = name.startsWith("ap") ||
                name.startsWith("swlan") ||
                name.startsWith("softap") ||
                name.startsWith("bridge") ||
                name.startsWith("tether") ||
                name == "wlan1" ||
                name == "wlan2"
            val isWlan = name.startsWith("wlan")
            if (!isApIface && !isWlan) continue
            val addrs = ni.inetAddresses
            while (addrs.hasMoreElements()) {
                val addr = addrs.nextElement()
                if (addr is Inet4Address && !addr.isLoopbackAddress) {
                    val host = addr.hostAddress ?: continue
                    val isLan192Or172 = host.startsWith("192.168.") || host.startsWith("172.")
                    if (isApIface) {
                        if (isLan192Or172 && bestApPrivate == null) bestApPrivate = host
                        if (fallbackAp == null) fallbackAp = host
                    } else if (isWlan) {
                        if (isLan192Or172 && bestWlanPrivate == null) bestWlanPrivate = host
                        if (fallbackWlanIp == null) fallbackWlanIp = host
                    }
                }
            }
        }
        return bestApPrivate ?: fallbackAp ?: bestWlanPrivate ?: fallbackWlanIp
    }

    private fun findWifiNetwork(): Network? {
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return null
        val active = cm.activeNetwork
        if (active != null &&
            cm.getNetworkCapabilities(active)?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
        ) {
            return active
        }
        for (net in cm.allNetworks) {
            val caps = cm.getNetworkCapabilities(net)
            if (caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true) {
                return net
            }
        }
        return null
    }

    fun openWifiSettings(activity: Activity?): Boolean {
        if (activity == null) return false
        return runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                activity.startActivity(Intent(Settings.Panel.ACTION_WIFI))
            } else {
                activity.startActivity(Intent(Settings.ACTION_WIFI_SETTINGS))
            }
            true
        }.getOrElse {
            runCatching {
                activity.startActivity(Intent(Settings.ACTION_WIFI_SETTINGS))
                true
            }.getOrDefault(false)
        }
    }

    fun isLocationEnabledForSync(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) return true
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
            ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            lm.isLocationEnabled
        } else {
            lm.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        }
    }

    @Suppress("DEPRECATION")
    fun ensureWifiAndLocationReady(activity: Activity?, forHost: Boolean = false): String {
        if (forHost) {
            if (isHotspotActive()) {
                return "ready"
            }
            if (activity != null) {
                runCatching {
                    activity.startActivity(
                        Intent().setClassName(
                            "com.android.settings",
                            "com.android.settings.TetherSettings"
                        )
                    )
                }.onFailure {
                    runCatching {
                        activity.startActivity(Intent(Settings.ACTION_WIRELESS_SETTINGS))
                    }
                }
                return "hotspot_prompted"
            }
            return "hotspot_off"
        }

        val wm = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        if (wm != null && !wm.isWifiEnabled) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                if (activity != null) {
                    runCatching {
                        activity.startActivity(Intent(Settings.Panel.ACTION_WIFI))
                    }.onFailure {
                        runCatching { activity.startActivity(Intent(Settings.ACTION_WIFI_SETTINGS)) }
                    }
                    return "wifi_prompted"
                }
            } else {
                runCatching { wm.isWifiEnabled = true }
                if (wm.isWifiEnabled) return "ready"
            }
            return "wifi_off"
        }

        if (!isLocationEnabledForSync()) {
            if (activity != null) {
                runCatching {
                    activity.startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
                }
                return "location_prompted"
            }
            return "location_off"
        }
        return "ready"
    }

    private fun ensureP2pInitialized(): Boolean {
        val mgr = wifiP2pManager ?: return false
        if (p2pChannel == null) {
            p2pChannel = mgr.initialize(context, Looper.getMainLooper()) {
                emitError("STREAM_INTERRUPTED", "Wi-Fi Direct channel disconnected")
            }
        }
        if (!receiverRegistered) {
            val filter = IntentFilter().apply {
                addAction(WifiP2pManager.WIFI_P2P_STATE_CHANGED_ACTION)
                addAction(WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION)
                addAction(WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION)
                addAction(WifiP2pManager.WIFI_P2P_THIS_DEVICE_CHANGED_ACTION)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.registerReceiver(p2pReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                context.registerReceiver(p2pReceiver, filter)
            }
            receiverRegistered = true
        }
        return p2pChannel != null
    }

    @SuppressLint("MissingPermission")
    fun startHostSession(sessionId: String, deviceName: String): Boolean {
        val hotspotOn = isHotspotActive()
        if (!hotspotOn && (!hasSyncPermissions() || !ensureP2pInitialized())) {
            emitError("CONNECTION_FAILED", "Wi-Fi Direct permission or hardware unavailable")
            return false
        }
        stopAllSessions(notifyRemote = false)
        this.sessionId = sessionId.ifBlank { UUID.randomUUID().toString() }
        this.sessionHash = this.sessionId.hashCode()
        this.localDeviceName = deviceName.ifBlank { Build.MODEL ?: "DesiBeats Host" }
        role.set(Role.HOST.ordinal)
        trackGeneration.set(1)
        udpSequence.set(0)

        startTcpControlServer()
        startHostAudioBroadcaster()
        startHostBeaconThread()
        acquireSyncLocks()

        if (hotspotOn) {
            val hostIp = getLocalHotspotOrLanIp() ?: "192.168.43.1"
            emitEvent("hotspot_credentials", mapOf(
                "ssid" to "Mobile Hotspot Active",
                "passphrase" to "",
                "ip" to hostIp,
                "mode" to "system_hotspot"
            ))
        } else if (ensureP2pInitialized()) {
            val mgr = wifiP2pManager
            val ch = p2pChannel
            if (mgr != null && ch != null) {
                mgr.removeGroup(ch, object : WifiP2pManager.ActionListener {
                    override fun onSuccess() = createHostGroupAndService(mgr, ch)
                    override fun onFailure(reason: Int) = createHostGroupAndService(mgr, ch)
                })
            }
        }
        nativeAudioEngine.setHostTapEnabled(true)
        emitSessionChanged("host_active")
        return true
    }

    @SuppressLint("MissingPermission")
    @Suppress("DEPRECATION")
    fun startHotspotHostSession(
        activity: Activity?,
        sessionId: String,
        deviceName: String
    ): Boolean {
        if (!hasSyncPermissions()) {
            emitError("CONNECTION_FAILED", "Nearby Wi-Fi permission is required for Hotspot Host.")
            return false
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return startHostSession(sessionId, deviceName)
        }
        if (isHotspotActive()) {
            return startHostSession(sessionId, deviceName)
        }
        if (!isLocationEnabledForSync()) {
            if (activity != null) {
                runCatching {
                    activity.startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
                }
            }
            emitError("CONNECTION_FAILED", "Turn ON Location briefly to create an in-app Wi-Fi Hotspot.")
            return false
        }
        val wm = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        if (wm == null) {
            emitError("CONNECTION_FAILED", "Wi-Fi service unavailable on this device.")
            return false
        }

        stopAllSessions(notifyRemote = false)
        this.sessionId = sessionId.ifBlank { UUID.randomUUID().toString() }
        this.sessionHash = this.sessionId.hashCode()
        this.localDeviceName = deviceName.ifBlank { Build.MODEL ?: "DesiBeats Host" }
        role.set(Role.HOST.ordinal)
        trackGeneration.set(1)
        udpSequence.set(0)

        runCatching {
            wm.startLocalOnlyHotspot(object : WifiManager.LocalOnlyHotspotCallback() {
                override fun onStarted(reservation: WifiManager.LocalOnlyHotspotReservation) {
                    if (role.get() != Role.HOST.ordinal) {
                        runCatching { reservation.close() }
                        return
                    }
                    localOnlyHotspotReservation = reservation
                    val ssid: String
                    val passphrase: String
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        val cfg = reservation.softApConfiguration
                        ssid = cfg?.ssid ?: "DesiBeats-Hotspot"
                        passphrase = cfg?.passphrase ?: ""
                    } else {
                        val cfg = reservation.wifiConfiguration
                        ssid = cfg?.SSID ?: "DesiBeats-Hotspot"
                        passphrase = cfg?.preSharedKey ?: ""
                    }
                    startTcpControlServer()
                    startHostAudioBroadcaster()
                    startHostBeaconThread()
                    acquireSyncLocks()
                    nativeAudioEngine.setHostTapEnabled(true)
                    val hostIp = getLocalHotspotOrLanIp() ?: "192.168.49.1"
                    emitEvent("hotspot_credentials", mapOf(
                        "ssid" to ssid,
                        "passphrase" to passphrase,
                        "ip" to hostIp,
                        "mode" to "local_only_hotspot"
                    ))
                    emitSessionChanged("host_active")
                }

                override fun onStopped() {
                    localOnlyHotspotReservation = null
                    if (role.get() == Role.HOST.ordinal) {
                        stopAllSessions(notifyRemote = true)
                    }
                }

                override fun onFailed(reason: Int) {
                    if (reason == WifiManager.LocalOnlyHotspotCallback.ERROR_INCOMPATIBLE_MODE &&
                        isHotspotActive()
                    ) {
                        startTcpControlServer()
                        startHostAudioBroadcaster()
                        startHostBeaconThread()
                        acquireSyncLocks()
                        nativeAudioEngine.setHostTapEnabled(true)
                        val hostIp = getLocalHotspotOrLanIp() ?: "192.168.43.1"
                        emitEvent("hotspot_credentials", mapOf(
                            "ssid" to "Mobile Hotspot Active",
                            "passphrase" to "",
                            "ip" to hostIp,
                            "mode" to "system_hotspot"
                        ))
                        emitSessionChanged("host_active")
                        return
                    }
                    stopAllSessions(notifyRemote = false)
                    emitError(
                        "CONNECTION_FAILED",
                        "Could not start in-app Hotspot (code=$reason). Turn ON Phone Mobile Hotspot manually and tap Start Host."
                    )
                }
            }, mainHandler)
        }.onFailure { err ->
            stopAllSessions(notifyRemote = false)
            emitError("CONNECTION_FAILED", "Hotspot start error: ${err.message}")
            return false
        }
        return true
    }

    @SuppressLint("MissingPermission")
    private fun createHostGroupAndService(mgr: WifiP2pManager, ch: WifiP2pManager.Channel) {
        mgr.createGroup(ch, object : WifiP2pManager.ActionListener {
            override fun onSuccess() {
                fetchGroupCredentialsAndRegisterService(mgr, ch, attempt = 0)
            }

            override fun onFailure(reason: Int) {
                // Even if group already existed, request current group info & advertise service
                fetchGroupCredentialsAndRegisterService(mgr, ch, attempt = 0)
            }
        })
    }

    @SuppressLint("MissingPermission")
    private fun fetchGroupCredentialsAndRegisterService(
        mgr: WifiP2pManager,
        ch: WifiP2pManager.Channel,
        attempt: Int
    ) {
        if (role.get() != Role.HOST.ordinal) return
        mgr.requestGroupInfo(ch) { group ->
            if (group != null && !group.networkName.isNullOrBlank()) {
                registerDnsSdService(
                    mgr,
                    ch,
                    p2pSsid = group.networkName,
                    p2pPassphrase = group.passphrase
                )
            } else if (attempt < 5) {
                mainHandler.postDelayed({
                    fetchGroupCredentialsAndRegisterService(mgr, ch, attempt + 1)
                }, 350L)
            } else {
                registerDnsSdService(mgr, ch, p2pSsid = null, p2pPassphrase = null)
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun registerDnsSdService(
        mgr: WifiP2pManager,
        ch: WifiP2pManager.Channel,
        p2pSsid: String? = null,
        p2pPassphrase: String? = null
    ) {
        val record = mutableMapOf(
            "sessionId" to sessionId,
            "name" to localDeviceName,
            "role" to if (role.get() == Role.HOST.ordinal) "host" else "receiver",
            "port" to CONTROL_PORT.toString()
        )
        if (!p2pSsid.isNullOrBlank() && !p2pPassphrase.isNullOrBlank()) {
            record["ssid"] = p2pSsid
            record["psk"] = p2pPassphrase
        }
        val info = WifiP2pDnsSdServiceInfo.newInstance(SERVICE_INSTANCE, SERVICE_TYPE, record)
        localServiceInfo = info
        mgr.clearLocalServices(ch, object : WifiP2pManager.ActionListener {
            override fun onSuccess() {
                mgr.addLocalService(ch, info, null)
            }

            override fun onFailure(reason: Int) {
                mgr.addLocalService(ch, info, null)
            }
        })
    }

    @SuppressLint("MissingPermission")
    fun discoverPeersAndServices(): Boolean {
        probeHotspotGateway(getCandidateHotspotHostIps())
        if (!hasSyncPermissions()) {
            return discoveredPeers.isNotEmpty()
        }
        if (!ensureP2pInitialized()) {
            return isWifiEnabled() || isHotspotActive() || discoveredPeers.isNotEmpty()
        }
        val mgr = wifiP2pManager ?: return false
        val ch = p2pChannel ?: return false

        mgr.setDnsSdResponseListeners(
            ch,
            WifiP2pManager.DnsSdServiceResponseListener { instanceName, _, srcDevice ->
                if (instanceName.contains("DesiBeats", ignoreCase = true)) {
                    val existing = discoveredPeers[srcDevice.deviceAddress]
                    discoveredPeers[srcDevice.deviceAddress] = PeerMetadata(
                        deviceAddress = srcDevice.deviceAddress,
                        deviceName = srcDevice.deviceName ?: existing?.deviceName ?: "DesiBeats Peer",
                        sessionId = existing?.sessionId,
                        role = existing?.role ?: "host",
                        p2pStatus = srcDevice.status
                    )
                    emitPeersSnapshot()
                }
            },
            WifiP2pManager.DnsSdTxtRecordListener { _, txtRecord, srcDevice ->
                val sid = txtRecord["sessionId"]
                val name = txtRecord["name"] ?: srcDevice.deviceName ?: "DesiBeats Device"
                val peerRole = txtRecord["role"] ?: "host"
                val ssid = txtRecord["ssid"]
                val psk = txtRecord["psk"]
                val existing = discoveredPeers[srcDevice.deviceAddress]
                discoveredPeers[srcDevice.deviceAddress] = PeerMetadata(
                    deviceAddress = srcDevice.deviceAddress,
                    deviceName = name,
                    sessionId = sid ?: existing?.sessionId,
                    role = peerRole,
                    p2pStatus = srcDevice.status,
                    p2pSsid = ssid ?: existing?.p2pSsid,
                    p2pPassphrase = psk ?: existing?.p2pPassphrase
                )
                emitPeersSnapshot()
            }
        )

        if (serviceRequestActive.compareAndSet(false, true)) {
            mgr.clearServiceRequests(ch, object : WifiP2pManager.ActionListener {
                override fun onSuccess() {
                    val req = WifiP2pDnsSdServiceRequest.newInstance()
                    serviceListeners.add(req)
                    mgr.addServiceRequest(ch, req, null)
                    mgr.discoverServices(ch, null)
                }

                override fun onFailure(reason: Int) {
                    serviceRequestActive.set(false)
                    mgr.discoverPeers(ch, null)
                }
            })
        } else {
            mgr.discoverServices(ch, null)
        }
        mgr.discoverPeers(ch, null)
        return true
    }

    @SuppressLint("MissingPermission")
    fun sendConnectionRequestToPeer(deviceAddress: String, asHostInvite: Boolean): Boolean {
        if (deviceAddress.startsWith("lan:") && !asHostInvite) {
            val ipStr = deviceAddress.removePrefix("lan:")
            val hostAddr = runCatching { InetAddress.getByName(ipStr) }.getOrNull() ?: return false
            connectedHostAddress = hostAddr
            emitSessionChanged("connecting")
            connectReceiverTcp(hostAddr, sendJoinRequest = true, attempt = 0)
            return true
        }

        if (!hasSyncPermissions() || !ensureP2pInitialized()) return false
        val peer = discoveredPeers[deviceAddress]
        val existingClient = receiversById[deviceAddress]
        if (asHostInvite && existingClient != null) {
            val reqId = UUID.randomUUID().toString()
            pendingOutgoingInvites[reqId] = PendingOutgoingInvite(
                requestId = reqId,
                peerId = deviceAddress,
                deviceName = peer?.deviceName ?: existingClient.deviceName
            )
            sendJson(existingClient.writer, JSONObject().apply {
                put("type", "INVITE")
                put("requestId", reqId)
                put("sessionId", sessionId)
                put("hostName", localDeviceName)
            })
            return true
        }

        val mgr = wifiP2pManager ?: return false
        val ch = p2pChannel ?: return false
        pendingTargetConnectAddress = deviceAddress
        pendingTargetRoleForConnect = if (asHostInvite) Role.HOST else Role.RECEIVER

        val ssid = peer?.p2pSsid
        val psk = peer?.p2pPassphrase
        val config = if (!asHostInvite && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
            !ssid.isNullOrBlank() && !psk.isNullOrBlank()
        ) {
            // Silent zero-dialog P2P group join directly to Host's GO on Android 10+
            WifiP2pConfig.Builder()
                .setNetworkName(ssid)
                .setPassphrase(psk)
                .build()
        } else {
            WifiP2pConfig().apply {
                this.deviceAddress = deviceAddress
                wps.setup = WpsInfo.PBC
                groupOwnerIntent = if (asHostInvite) 15 else 0
            }
        }
        mgr.connect(ch, config, object : WifiP2pManager.ActionListener {
            override fun onSuccess() {
                emitSessionChanged(if (asHostInvite) "inviting" else "connecting")
            }

            override fun onFailure(reason: Int) {
                emitError("CONNECTION_FAILED", "Wi-Fi Direct connect failed (code=$reason)")
            }
        })
        return true
    }

    @SuppressLint("MissingPermission")
    fun startReceiverStandby(deviceName: String): Boolean {
        val canUseLan = isWifiEnabled() || isHotspotActive()
        val p2pReady = hasSyncPermissions() && ensureP2pInitialized()
        if (!canUseLan && !p2pReady) {
            emitError("CONNECTION_FAILED", "Wi-Fi or Wi-Fi Direct permission unavailable")
            return false
        }
        stopAllSessions(notifyRemote = false)
        discoveredPeers.clear()
        this.localDeviceName = deviceName.ifBlank { Build.MODEL ?: "DesiBeats Receiver" }
        role.set(Role.RECEIVER.ordinal)
        acquireSyncLocks()
        startReceiverBeaconListenerThread()
        probeHotspotGateway(getCandidateHotspotHostIps())
        val mgr = wifiP2pManager
        val ch = p2pChannel
        if (p2pReady && mgr != null && ch != null) {
            // Clear any stale cached P2P group on Receiver before discovering/connecting
            mgr.removeGroup(ch, object : WifiP2pManager.ActionListener {
                override fun onSuccess() {
                    registerDnsSdService(mgr, ch)
                    discoverPeersAndServices()
                }

                override fun onFailure(reason: Int) {
                    registerDnsSdService(mgr, ch)
                    discoverPeersAndServices()
                }
            })
        }
        emitSessionChanged("receiver_discovering")
        return true
    }

    fun respondToConnectionRequest(requestId: String, accept: Boolean) {
        if (role.get() == Role.HOST.ordinal) {
            val pending = pendingIncomingRequests.remove(requestId) ?: return
            if (accept) {
                if (nativeAudioEngine.isPlaying()) {
                    // Drain any stale pre-join tap frames BEFORE enabling UDP stream to this receiver
                    if (receiversById.values.none { it.accepted }) {
                        nativeAudioEngine.setHostTapEnabled(false)
                    }
                    nativeAudioEngine.setHostTapEnabled(true)
                }
                sendJson(pending.writer, JSONObject().apply {
                    put("type", "JOIN_RESPONSE")
                    put("requestId", requestId)
                    put("accepted", true)
                    put("sessionId", sessionId)
                    put("hostName", localDeviceName)
                    put("generation", trackGeneration.get())
                })
                val snap = lastPlaybackStateJson ?: if (nativeAudioEngine.isPlaying()) {
                    val hostNowUs = nowMicros()
                    JSONObject().apply {
                        put("type", "SYNC_SNAPSHOT")
                        put("sessionId", sessionId)
                        put("generation", trackGeneration.get())
                        put("hostTimestampUs", hostNowUs)
                        put("scheduledAtHostUs", hostNowUs + TARGET_JITTER_MS * 1000L)
                        put("positionMs", nativeAudioEngine.getPositionMs())
                        put("durationMs", nativeAudioEngine.getDurationMs())
                        put("isPlaying", true)
                        put("playbackSpeed", 1.0)
                        put("trackTitle", "DesiBeats Live Audio")
                    }
                } else {
                    null
                }
                snap?.let { snapshot ->
                    sendJson(pending.writer, JSONObject(snapshot.toString()).apply {
                        put("type", "SYNC_SNAPSHOT")
                        put("hostTimestampUs", nowMicros())
                        put("scheduledAtHostUs", nowMicros() + TARGET_JITTER_MS * 1000L)
                    })
                }
                pending.halBufferMs = pending.halBufferMs.coerceIn(15, 200)
                pending.accepted = true
                receiversById[pending.peerId] = pending
                recomputeSyncAlignment()
                android.util.Log.i("DesiBeatsSync", "HOST accepted ${pending.deviceName} (${pending.udpAddress.hostAddress}:${pending.udpPort}) isPlaying=${nativeAudioEngine.isPlaying()}")
                emitConnectedReceivers()
            } else {
                sendJson(pending.writer, JSONObject().apply {
                    put("type", "JOIN_RESPONSE")
                    put("requestId", requestId)
                    put("accepted", false)
                    put("reason", "Rejected by host")
                })
                netWriteExecutor.execute { runCatching { pending.socket.close() } }
            }
        } else if (role.get() == Role.RECEIVER.ordinal) {
            val writer = receiverTcpWriter ?: return
            sendJson(writer, JSONObject().apply {
                put("type", "INVITE_RESPONSE")
                put("requestId", requestId)
                put("accepted", accept)
                put("deviceName", localDeviceName)
                put("udpPort", RECEIVER_UDP_PORT)
                put("halBufferMs", nativeAudioEngine.getStreamOutputBufferMs())
            })
            if (accept) {
                activateReceiverMediaPipeline()
            } else {
                stopAllSessions(notifyRemote = false)
            }
        }
    }

    fun removeReceiver(peerId: String) {
        val client = receiversById.remove(peerId) ?: return
        recomputeSyncAlignment()
        sendJson(client.writer, JSONObject().apply {
            put("type", "REMOVED")
            put("sessionId", sessionId)
        })
        netWriteExecutor.execute { runCatching { client.socket.close() } }
        emitConnectedReceivers()
    }

    // -------------------------------------------------------------------------
    // Party Advanced Features (Local Volume, Speaker L/R, Party Messages, Power)
    // -------------------------------------------------------------------------

    private val extraReceiverJitterMs = AtomicLong(0L)
    private val localSyncOffsetMs = AtomicLong(0L)
    private val hostUserOffsetMs = AtomicInteger(0)

    fun setSyncOffsetMs(offsetMs: Int) {
        val clamped = offsetMs.coerceIn(-120, 400)
        if (role.get() == Role.HOST.ordinal) {
            hostUserOffsetMs.set(clamped)
            recomputeSyncAlignment()
            triggerResyncSnapshot()
        } else {
            localSyncOffsetMs.set(clamped.toLong())
        }
    }

    private fun recomputeSyncAlignment() {
        if (role.get() != Role.HOST.ordinal || receiversById.values.none { it.accepted }) {
            nativeAudioEngine.setHostSyncDelayMs(0)
            extraReceiverJitterMs.set(0L)
            return
        }
        val hostHalMs = nativeAudioEngine.getStreamOutputBufferMs().coerceIn(20, 220)
        var minRecvHal = Int.MAX_VALUE
        for (client in receiversById.values) {
            if (client.accepted && client.halBufferMs in 15..220) {
                minRecvHal = minOf(minRecvHal, client.halBufferMs)
            }
        }
        val recvHalMs = if (minRecvHal == Int.MAX_VALUE) 40 else minRecvHal
        // Positive user offset delays Receiver (fixes Receiver ahead);
        // negative user offset delays Host speaker (fixes Receiver behind).
        val desiredHostDelay = BASE_TRANSIT_ALIGNMENT_MS + recvHalMs - hostHalMs - hostUserOffsetMs.get()
        if (desiredHostDelay >= 0) {
            nativeAudioEngine.setHostSyncDelayMs(desiredHostDelay.coerceIn(0, 180))
            extraReceiverJitterMs.set(0L)
        } else {
            nativeAudioEngine.setHostSyncDelayMs(0)
            extraReceiverJitterMs.set((-desiredHostDelay).toLong().coerceIn(0L, 380L))
        }
    }

    fun setLocalReceiverVolume(gain: Float) {
        nativeAudioEngine.setReceiverVolume(gain)
    }

    fun setSpeakerChannelMode(mode: Int) {
        nativeAudioEngine.setSpeakerChannelMode(mode)
    }

    fun setAppInBackground(inBackground: Boolean) {
        if (inBackground) {
            stopPeerDiscoveryOnly()
            if (role.get() == Role.HOST.ordinal && !nativeAudioEngine.isPlaying()) {
                nativeAudioEngine.setHostTapEnabled(false)
            }
        } else if (role.get() == Role.HOST.ordinal && nativeAudioEngine.isPlaying()) {
            nativeAudioEngine.setHostTapEnabled(true)
        }
    }

    @SuppressLint("MissingPermission")
    fun stopPeerDiscoveryOnly() {
        val mgr = wifiP2pManager ?: return
        val ch = p2pChannel ?: return
        if (!hasSyncPermissions()) return
        serviceRequestActive.set(false)
        runCatching {
            mgr.stopPeerDiscovery(ch, null)
            mgr.clearServiceRequests(ch, null)
        }
    }

    @Volatile
    private var joinPinHashToSend: String = ""

    @Volatile
    private var joinQrTokenToSend: String = ""

    fun setPendingJoinCredentials(pinHash: String?, qrToken: String?) {
        joinPinHashToSend = pinHash ?: ""
        joinQrTokenToSend = qrToken ?: ""
    }

    fun sendPartyMessage(messageMap: Map<String, Any?>, targetDeviceId: String? = null) {
        val json = JSONObject(messageMap).apply {
            if (!has("type")) put("type", "PARTY_EVENT")
            put("sessionId", sessionId)
            put("senderTimestampUs", nowMicros())
        }
        if (role.get() == Role.HOST.ordinal) {
            if (targetDeviceId != null) {
                receiversById[targetDeviceId]?.let { client ->
                    if (client.accepted) sendJson(client.writer, json)
                }
            } else {
                for (client in receiversById.values) {
                    if (client.accepted) sendJson(client.writer, json)
                }
            }
        } else if (role.get() == Role.RECEIVER.ordinal) {
            receiverTcpWriter?.let { sendJson(it, json) }
        }
    }

    fun startPcmDiagnostics(durationSeconds: Int = 8): Map<String, Any?> {
        val isHostRole = role.get() == Role.HOST.ordinal
        val dir = diagRecorder.start(isHost = isHostRole, durationSeconds = durationSeconds)
        val safeSec = durationSeconds.coerceIn(2, 20)
        mainHandler.postDelayed({
            if (diagRecorder.isRecording.get()) {
                val report = diagRecorder.stop()
                emitEvent("pcm_diagnostics_report", report)
            }
        }, safeSec * 1000L)
        return mapOf(
            "running" to true,
            "dir" to dir,
            "durationSeconds" to safeSec,
            "role" to if (isHostRole) "host" else "receiver"
        )
    }

    fun stopPcmDiagnostics(): Map<String, Any?> {
        val report = diagRecorder.stop()
        emitEvent("pcm_diagnostics_report", report)
        return report
    }

    fun triggerResyncSnapshot() {
        if (role.get() != Role.HOST.ordinal) return
        val snap = lastPlaybackStateJson ?: return
        val refreshed = JSONObject(snap.toString()).apply {
            put("type", "SYNC_SNAPSHOT")
            put("hostTimestampUs", nowMicros())
            put("scheduledAtHostUs", nowMicros() + TARGET_JITTER_MS * 1000L)
            put("extraReceiverDelayMs", extraReceiverJitterMs.get())
        }
        for (client in receiversById.values) {
            if (client.accepted) sendJson(client.writer, refreshed)
        }
    }

    fun broadcastHostPlaybackCommand(commandMap: Map<String, Any?>) {
        if (role.get() != Role.HOST.ordinal) return
        val cmdType = commandMap["type"] as? String ?: "SYNC_SNAPSHOT"
        if (cmdType == "NEXT" || cmdType == "PREVIOUS" || cmdType == "SEEK" || cmdType == "TRACK_INFO") {
            trackGeneration.incrementAndGet()
            nativeAudioEngine.setHostTapEnabled(false)
            nativeAudioEngine.setHostTapEnabled(true)
        }
        val playing = commandMap["isPlaying"] as? Boolean ?: nativeAudioEngine.isPlaying()
        // Battery optimization: disable PCM ring tap while paused
        if (cmdType == "PAUSE" || !playing) {
            nativeAudioEngine.setHostTapEnabled(false)
        } else {
            nativeAudioEngine.setHostTapEnabled(true)
        }
        recomputeSyncAlignment()
        val hostNowUs = nowMicros()
        val payload = JSONObject().apply {
            put("type", cmdType)
            put("sessionId", sessionId)
            put("generation", trackGeneration.get())
            put("hostTimestampUs", hostNowUs)
            put("scheduledAtHostUs", hostNowUs + TARGET_JITTER_MS * 1000L)
            put("extraReceiverDelayMs", extraReceiverJitterMs.get())
            put("positionMs", (commandMap["positionMs"] as? Number)?.toLong() ?: nativeAudioEngine.getPositionMs())
            put("durationMs", (commandMap["durationMs"] as? Number)?.toLong() ?: nativeAudioEngine.getDurationMs())
            put("isPlaying", playing)
            put("playbackSpeed", (commandMap["playbackSpeed"] as? Number)?.toDouble() ?: 1.0)
            put("trackId", commandMap["trackId"] as? String ?: "")
            put("trackTitle", commandMap["trackTitle"] as? String ?: "DesiBeats")
            put("trackArtist", commandMap["trackArtist"] as? String ?: "")
        }
        lastPlaybackStateJson = payload
        if (!hostRunning.get()) return
        val speed = ((commandMap["playbackSpeed"] as? Number)?.toFloat() ?: 1.0f).coerceIn(0.5f, 2.0f)
        nativeAudioEngine.setPlaybackSpeed(speed)

        for (client in receiversById.values) {
            if (client.accepted) {
                sendJson(client.writer, payload)
            }
        }
    }

    fun stopAllSessions(notifyRemote: Boolean = true) {
        val prevRole = Role.values().getOrElse(role.get()) { Role.NONE }
        role.set(Role.NONE.ordinal)

        if (prevRole == Role.HOST && notifyRemote) {
            val term = JSONObject().apply {
                put("type", "TERMINATE")
                put("sessionId", sessionId)
            }
            for (c in receiversById.values) {
                sendJson(c.writer, term)
            }
        }

        hostRunning.set(false)
        receiverRunning.set(false)
        beaconListenerRunning.set(false)
        serviceRequestActive.set(false)
        clockSynced.set(false)
        if (diagRecorder.isRecording.get()) {
            val report = diagRecorder.stop()
            emitEvent("pcm_diagnostics_report", report)
        }
        nativeAudioEngine.setHostTapEnabled(false)
        nativeAudioEngine.setHostSyncDelayMs(0)
        extraReceiverJitterMs.set(0L)
        if (prevRole == Role.RECEIVER) {
            nativeAudioEngine.exitReceiverMode()
            stopReceiverForegroundService()
        }
        jitterBuffer.resetAll()

        runCatching { tcpServerSocket?.close() }
        tcpServerSocket = null
        runCatching { hostUdpSocket?.close() }
        hostUdpSocket = null
        runCatching { hostBeaconSocket?.close() }
        hostBeaconSocket = null
        val socketsToClose = receiversById.values.map { it.socket }
        receiversById.clear()
        pendingIncomingRequests.clear()
        pendingOutgoingInvites.clear()
        if (socketsToClose.isNotEmpty()) {
            netWriteExecutor.execute {
                socketsToClose.forEach { runCatching { it.close() } }
            }
        }

        runCatching { receiverTcpSocket?.close() }
        receiverTcpSocket = null
        receiverTcpWriter = null
        runCatching { receiverUdpSocket?.close() }
        receiverUdpSocket = null
        runCatching { receiverBeaconSocket?.close() }
        receiverBeaconSocket = null
        connectedHostAddress = null
        runCatching { localOnlyHotspotReservation?.close() }
        localOnlyHotspotReservation = null
        releaseSyncLocks()

        val mgr = wifiP2pManager
        val ch = p2pChannel
        if (mgr != null && ch != null) {
            runCatching {
                mgr.clearLocalServices(ch, null)
                mgr.removeGroup(ch, null)
            }
        }
        emitSessionChanged("idle")
    }

    fun destroy() {
        stopAllSessions(notifyRemote = true)
        if (receiverRegistered) {
            runCatching { context.unregisterReceiver(p2pReceiver) }
            receiverRegistered = false
        }
        p2pChannel = null
        netWriteExecutor.shutdown()
    }

    // -------------------------------------------------------------------------
    // Host TCP Control Server & UDP Broadcaster
    // -------------------------------------------------------------------------

    private fun startTcpControlServer() {
        hostRunning.set(true)
        tcpAcceptThread = Thread({
            try {
                val server = ServerSocket().apply {
                    reuseAddress = true
                    bind(InetSocketAddress(CONTROL_PORT))
                }
                tcpServerSocket = server
                while (hostRunning.get()) {
                    val sock = server.accept()
                    handleAcceptedPeerSocket(sock)
                }
            } catch (e: Throwable) {
                if (hostRunning.get()) {
                    emitError("CONNECTION_FAILED", "Host TCP control socket error: ${e.message}")
                }
            }
        }, "DesiBeats-SyncHostTcp").apply { start() }
    }

    private fun handleAcceptedPeerSocket(socket: Socket) {
        val peerIp = socket.inetAddress
        val fallbackId = peerIp.hostAddress ?: UUID.randomUUID().toString()
        Thread({
            var registeredKey = fallbackId
            try {
                socket.tcpNoDelay = true
                val reader = BufferedReader(InputStreamReader(socket.getInputStream()))
                val writer = BufferedWriter(OutputStreamWriter(socket.getOutputStream()))

                while (hostRunning.get() && !socket.isClosed) {
                    val line = reader.readLine() ?: break
                    val msg = runCatching { JSONObject(line) }.getOrNull() ?: continue
                    val type = msg.optString("type")
                    when (type) {
                        "HOST_PROBE" -> {
                            sendJson(writer, JSONObject().apply {
                                put("type", "HOST_PROBE_ACK")
                                put("sessionId", sessionId)
                                put("deviceName", localDeviceName)
                            })
                            break
                        }
                        "JOIN_REQUEST" -> {
                            val reqId = msg.optString("requestId", UUID.randomUUID().toString())
                            val peerId = msg.optString("deviceId", fallbackId)
                            registeredKey = peerId
                            val peerName = msg.optString("deviceName", "Receiver")
                            val udpPort = msg.optInt("udpPort", RECEIVER_UDP_PORT)
                            val halMs = msg.optInt("halBufferMs", 40).coerceIn(15, 220)
                            val client = ConnectedReceiverClient(
                                peerId = peerId,
                                deviceName = peerName,
                                socket = socket,
                                writer = writer,
                                udpAddress = peerIp,
                                udpPort = udpPort,
                                accepted = false,
                                halBufferMs = halMs
                            )
                            pendingIncomingRequests[reqId] = client
                            emitEvent("incoming_join_request", mapOf(
                                "requestId" to reqId,
                                "deviceId" to peerId,
                                "deviceName" to peerName,
                                "sessionId" to sessionId,
                                "pinHash" to msg.optString("pinHash", ""),
                                "qrToken" to msg.optString("qrToken", "")
                            ))
                        }
                        "INVITE_RESPONSE" -> {
                            val reqId = msg.optString("requestId")
                            val accepted = msg.optBoolean("accepted", false)
                            val peerName = msg.optString("deviceName", "Receiver")
                            val udpPort = msg.optInt("udpPort", RECEIVER_UDP_PORT)
                            val halMs = msg.optInt("halBufferMs", 40).coerceIn(15, 220)
                            pendingOutgoingInvites.remove(reqId)
                            if (accepted) {
                                val client = ConnectedReceiverClient(
                                    peerId = fallbackId,
                                    deviceName = peerName,
                                    socket = socket,
                                    writer = writer,
                                    udpAddress = peerIp,
                                    udpPort = udpPort,
                                    accepted = true,
                                    halBufferMs = halMs
                                )
                                receiversById[fallbackId] = client
                                recomputeSyncAlignment()
                                lastPlaybackStateJson?.let { snap ->
                                    sendJson(writer, JSONObject(snap.toString()).apply {
                                        put("type", "SYNC_SNAPSHOT")
                                        put("hostTimestampUs", nowMicros())
                                    })
                                }
                                emitConnectedReceivers()
                                emitEvent("invite_response", mapOf(
                                    "requestId" to reqId,
                                    "deviceId" to fallbackId,
                                    "deviceName" to peerName,
                                    "accepted" to true
                                ))
                            } else {
                                emitEvent("invite_response", mapOf(
                                    "requestId" to reqId,
                                    "deviceId" to fallbackId,
                                    "deviceName" to peerName,
                                    "accepted" to false
                                ))
                                runCatching { socket.close() }
                                break
                            }
                        }
                        "CLOCK_PING" -> {
                            val rxUs = nowMicros()
                            val clientTxUs = msg.optLong("clientTxUs", 0L)
                            val peerKey = msg.optString("deviceId", fallbackId)
                            val clientRef = receiversById[peerKey] ?: receiversById[fallbackId]
                            if (clientRef != null) {
                                clientRef.lastSeenMs = System.currentTimeMillis()
                                val reportedHal = msg.optInt("halBufferMs", -1)
                                if (reportedHal in 15..220 && reportedHal != clientRef.halBufferMs) {
                                    clientRef.halBufferMs = reportedHal
                                    recomputeSyncAlignment()
                                }
                            }
                            sendJson(writer, JSONObject().apply {
                                put("type", "CLOCK_PONG")
                                put("clientTxUs", clientTxUs)
                                put("serverRxUs", rxUs)
                                put("serverTxUs", nowMicros())
                                put("positionMs", nativeAudioEngine.getPositionMs())
                                put("isPlaying", nativeAudioEngine.isPlaying())
                                put("extraReceiverDelayMs", extraReceiverJitterMs.get())
                            })
                            if (msg.has("rttMs")) {
                                emitEvent("receiver_quality_report", mapOf(
                                    "deviceId" to peerKey,
                                    "rttMs" to msg.optInt("rttMs", 0),
                                    "packetLossPercent" to msg.optDouble("packetLossPercent", 0.0),
                                    "jitterBufferMs" to msg.optInt("jitterBufferMs", 0),
                                    "driftMs" to msg.optInt("driftMs", 0)
                                ))
                            }
                        }
                        else -> {
                            if (type.startsWith("PARTY_") || type == "HOST_TRANSFER") {
                                val relayMap = jsonObjectToMap(msg)
                                relayMap["senderPeerId"] = msg.optString("senderDeviceId", fallbackId)
                                emitEvent("party_message", relayMap)
                            }
                        }
                    }
                }
            } catch (_: Throwable) {
            } finally {
                val removed = receiversById.remove(registeredKey) ?: receiversById.remove(fallbackId)
                if (removed != null) {
                    recomputeSyncAlignment()
                    emitConnectedReceivers()
                    emitError("DEVICE_DISCONNECTED", "${removed.deviceName} disconnected")
                }
                runCatching { socket.close() }
            }
        }, "DesiBeats-HostPeer-$fallbackId").start()
    }

    private fun startHostAudioBroadcaster() {
        hostAudioThread = Thread({
            val sock = DatagramSocket()
            hostUdpSocket = sock
            val chunkFrames = 640 // ~13.3ms max @ 48 kHz
            val minBatchFrames = 480 // ~10ms low-latency UDP packet
            val pcmBuf = ShortArray(chunkFrames * 2)
            val tempBuf = ShortArray(chunkFrames * 2)
            val posOut = LongArray(1)
            val packetBytes = ByteArray(AudioSyncPacketCodec.HEADER_BYTES + chunkFrames)
            val adpcmState = AudioSyncPacketCodec.AdpcmEncoderState()
            val sendPacket = DatagramPacket(packetBytes, packetBytes.size)
            var lastGen = -1

            while (hostRunning.get()) {
                try {
                    var hasAcceptedReceiver = false
                    for (client in receiversById.values) {
                        if (client.accepted) {
                            hasAcceptedReceiver = true
                            break
                        }
                    }
                    if (!hasAcceptedReceiver || !nativeAudioEngine.isPlaying()) {
                        Thread.sleep(10)
                        continue
                    }

                    val batchGen = trackGeneration.get()
                    var filledFrames = 0
                    val batchStartMs = System.currentTimeMillis()
                    while (hostRunning.get() && filledFrames < minBatchFrames) {
                        if (trackGeneration.get() != batchGen) {
                            filledFrames = 0
                            break
                        }
                        val need = chunkFrames - filledFrames
                        val got = nativeAudioEngine.readHostTapPcm16(tempBuf, need, posOut)
                        if (got > 0) {
                            System.arraycopy(tempBuf, 0, pcmBuf, filledFrames * 2, got * 2)
                            filledFrames += got
                        } else {
                            if (filledFrames > 0 && System.currentTimeMillis() - batchStartMs >= 11L) {
                                break
                            }
                            if (!nativeAudioEngine.isPlaying()) break
                            Thread.sleep(2)
                        }
                    }
                    if (filledFrames <= 0 || trackGeneration.get() != batchGen) {
                        continue
                    }

                    val gen = batchGen
                    if (gen != lastGen) {
                        adpcmState.reset()
                        lastGen = gen
                    }
                    val seq = udpSequence.getAndIncrement()
                    val sr = nativeAudioEngine.getSampleRate()
                    diagRecorder.recordHostPreAdpcm(pcmBuf, filledFrames, filledFrames)
                    val len = AudioSyncPacketCodec.encodePacket(
                        sessionHash = sessionHash,
                        sequence = seq,
                        generation = gen,
                        positionMs = posOut[0],
                        hostTimestampUs = nowMicros(),
                        sampleRate = sr,
                        pcmStereo = pcmBuf,
                        frameCount = filledFrames,
                        state = adpcmState,
                        outBuffer = packetBytes
                    )

                    var sentCount = 0
                    for (client in receiversById.values) {
                        if (!client.accepted) continue
                        sendPacket.setData(packetBytes, 0, len)
                        sendPacket.address = client.udpAddress
                        sendPacket.port = client.udpPort
                        sock.send(sendPacket)
                        sentCount++
                    }
                    if (seq % 200 == 0) {
                        android.util.Log.i("DesiBeatsSync", "HOST sent udp seq=$seq frames=$filledFrames sr=$sr receivers=$sentCount")
                    }
                } catch (e: Throwable) {
                    if (hostRunning.get()) {
                        android.util.Log.w("DesiBeatsSync", "Host UDP audio send error: ${e.message}")
                        Thread.sleep(12)
                    }
                }
            }
            runCatching { sock.close() }
        }, "DesiBeats-HostAudioUdp").apply {
            priority = Thread.MAX_PRIORITY
            start()
        }
    }

    // -------------------------------------------------------------------------
    // Receiver Connection, Clock Sync, UDP Jitter Buffer & Drift Correction
    // -------------------------------------------------------------------------

    private fun handleP2pConnectionChanged(info: WifiP2pInfo) {
        if (!info.groupFormed) {
            if (role.get() == Role.RECEIVER.ordinal && receiverRunning.get()) {
                emitError("HOST_UNAVAILABLE", "Wi-Fi Direct group lost")
            }
            return
        }
        if (role.get() == Role.HOST.ordinal && info.isGroupOwner) {
            val mgr = wifiP2pManager
            val ch = p2pChannel
            if (mgr != null && ch != null) {
                fetchGroupCredentialsAndRegisterService(mgr, ch, attempt = 0)
            }
            return
        }
        val goAddr = info.groupOwnerAddress ?: return
        if (role.get() == Role.RECEIVER.ordinal && !info.isGroupOwner) {
            connectedHostAddress = goAddr
            if (!receiverRunning.get()) {
                connectReceiverTcp(goAddr, sendJoinRequest = true, attempt = 0)
            }
        } else if (role.get() == Role.RECEIVER.ordinal && info.isGroupOwner) {
            emitError(
                "CONNECTION_FAILED",
                "Receiver became P2P Group Owner unexpectedly. Tap Connect again to join Host."
            )
            val mgr = wifiP2pManager
            val ch = p2pChannel
            if (mgr != null && ch != null) {
                runCatching { mgr.removeGroup(ch, null) }
            }
        }
    }

    private fun findLocalAddressInSameSubnet(targetHost: InetAddress): InetAddress? {
        val targetBytes = targetHost.address
        if (targetBytes.size != 4) return null
        val ifaces = runCatching { NetworkInterface.getNetworkInterfaces() }.getOrNull()
            ?: return null
        var slash16Match: InetAddress? = null
        var wlanFallback: InetAddress? = null
        while (ifaces.hasMoreElements()) {
            val ni = ifaces.nextElement()
            if (!ni.isUp || ni.isLoopback) continue
            val isWlan = ni.name.lowercase().startsWith("wlan")
            val addrs = ni.inetAddresses
            while (addrs.hasMoreElements()) {
                val addr = addrs.nextElement()
                val b = addr.address
                if (b.size == 4 && !addr.isLoopbackAddress) {
                    if (b[0] == targetBytes[0] &&
                        b[1] == targetBytes[1] &&
                        b[2] == targetBytes[2]
                    ) {
                        return addr
                    }
                    if (b[0] == targetBytes[0] && b[1] == targetBytes[1] && slash16Match == null) {
                        slash16Match = addr
                    }
                    if (isWlan && wlanFallback == null) {
                        wlanFallback = addr
                    }
                }
            }
        }
        return slash16Match ?: wlanFallback
    }

    private fun openBoundTcpSocket(targetHost: InetAddress, timeoutMs: Int): Socket {
        val wifiNet = findWifiNetwork()
        val localBindIp = findLocalAddressInSameSubnet(targetHost)
        val sock = Socket()
        if (wifiNet != null) {
            runCatching { wifiNet.bindSocket(sock) }
        }
        if (localBindIp != null && wifiNet == null) {
            runCatching { sock.bind(InetSocketAddress(localBindIp, 0)) }
        }
        sock.connect(InetSocketAddress(targetHost, CONTROL_PORT), timeoutMs)
        sock.tcpNoDelay = true
        return sock
    }

    private fun connectReceiverTcp(
        hostAddr: InetAddress,
        sendJoinRequest: Boolean,
        attempt: Int
    ) {
        receiverRunning.set(true)
        clockSynced.set(false)
        bestRttUs.set(Long.MAX_VALUE)
        receiverControlThread = Thread({
            var intentionalStop = false
            try {
                // Force binding via TRANSPORT_WIFI network so Cellular Data never intercepts Hotspot/LAN sockets
                var activeTarget = hostAddr
                var sock = runCatching { openBoundTcpSocket(activeTarget, 3500) }.getOrNull()
                if (sock == null) {
                    for (cand in getCandidateHotspotHostIps()) {
                        if (cand.hostAddress == activeTarget.hostAddress) continue
                        val altSock = runCatching { openBoundTcpSocket(cand, 1800) }.getOrNull()
                        if (altSock != null) {
                            sock = altSock
                            activeTarget = cand
                            connectedHostAddress = cand
                            break
                        }
                    }
                }
                if (sock == null) {
                    sock = openBoundTcpSocket(hostAddr, 3500)
                }
                receiverTcpSocket = sock
                val writer = BufferedWriter(OutputStreamWriter(sock.getOutputStream()))
                val reader = BufferedReader(InputStreamReader(sock.getInputStream()))
                receiverTcpWriter = writer

                if (sendJoinRequest) {
                    val reqId = UUID.randomUUID().toString()
                    sendJson(writer, JSONObject().apply {
                        put("type", "JOIN_REQUEST")
                        put("requestId", reqId)
                        put("deviceId", localDeviceName)
                        put("deviceName", localDeviceName)
                        put("udpPort", RECEIVER_UDP_PORT)
                        put("halBufferMs", nativeAudioEngine.getStreamOutputBufferMs())
                        if (joinPinHashToSend.isNotEmpty()) put("pinHash", joinPinHashToSend)
                        if (joinQrTokenToSend.isNotEmpty()) put("qrToken", joinQrTokenToSend)
                    })
                    emitSessionChanged("awaiting_host_approval")
                }

                startReceiverClockSyncLoop(writer)

                while (receiverRunning.get() && !sock.isClosed) {
                    val line = reader.readLine() ?: break
                    val msg = runCatching { JSONObject(line) }.getOrNull() ?: continue
                    val type = msg.optString("type")
                    when (type) {
                        "JOIN_RESPONSE" -> {
                            val accepted = msg.optBoolean("accepted", false)
                            if (accepted) {
                                sessionId = msg.optString("sessionId", sessionId)
                                sessionHash = sessionId.hashCode()
                                trackGeneration.set(msg.optInt("generation", 1))
                                activateReceiverMediaPipeline()
                                emitSessionChanged("receiver_connected")
                            } else {
                                intentionalStop = true
                                emitError("CONNECTION_FAILED", msg.optString("reason", "Host rejected connection"))
                                stopAllSessions(notifyRemote = false)
                                break
                            }
                        }
                        "INVITE" -> {
                            emitEvent("incoming_host_invite", mapOf(
                                "requestId" to msg.optString("requestId"),
                                "sessionId" to msg.optString("sessionId"),
                                "hostName" to msg.optString("hostName", "Host")
                            ))
                        }
                        "CLOCK_PONG" -> {
                            val t4 = nowMicros()
                            val t1 = msg.optLong("clientTxUs", 0L)
                            val t2 = msg.optLong("serverRxUs", 0L)
                            val t3 = msg.optLong("serverTxUs", 0L)
                            if (t1 > 0L && t2 > 0L && t3 >= t2 && t4 >= t1) {
                                val rtt = (t4 - t1) - (t3 - t2)
                                val offset = ((t2 - t1) + (t3 - t4)) / 2L
                                lastRttMs.set((rtt / 1000L).coerceAtLeast(1L))
                                if (rtt < bestRttUs.get() || bestRttUs.get() == Long.MAX_VALUE) {
                                    bestRttUs.set(rtt)
                                    clockOffsetUs.set(offset)
                                } else {
                                    // Gentle EMA blend to absorb small oscillator drift
                                    val cur = clockOffsetUs.get()
                                    clockOffsetUs.set((cur * 4L + offset) / 5L)
                                }
                                clockSynced.set(true)
                                if (msg.has("extraReceiverDelayMs")) {
                                    extraReceiverJitterMs.set(
                                        msg.optLong("extraReceiverDelayMs", 0L).coerceIn(0L, 380L)
                                    )
                                }
                            }
                        }
                        "PLAY", "RESUME", "PAUSE", "NEXT", "PREVIOUS", "SEEK", "SET_SPEED", "TRACK_INFO", "SYNC_SNAPSHOT" -> {
                            handleHostSyncCommand(msg)
                        }
                        "REMOVED", "TERMINATE" -> {
                            intentionalStop = true
                            emitError("HOST_UNAVAILABLE", if (type == "REMOVED") "Removed by host" else "Host ended session")
                            stopAllSessions(notifyRemote = false)
                            break
                        }
                        else -> {
                            if (type.startsWith("PARTY_") || type == "HOST_TRANSFER") {
                                val relayMap = jsonObjectToMap(msg)
                                emitEvent("party_message", relayMap)
                            }
                        }
                    }
                }
            } catch (e: Throwable) {
                if (!intentionalStop && receiverRunning.get() && attempt < 7) {
                    val backoff = if (attempt < 3) 600L else 1200L
                    mainHandler.postDelayed({
                        if (role.get() == Role.RECEIVER.ordinal) {
                            connectReceiverTcp(hostAddr, sendJoinRequest = true, attempt = attempt + 1)
                        }
                    }, backoff)
                    return@Thread
                }
                if (!intentionalStop && role.get() == Role.RECEIVER.ordinal) {
                    emitError("HOST_UNAVAILABLE", "Host unreachable: ${e.message}")
                    stopAllSessions(notifyRemote = false)
                }
            }
        }, "DesiBeats-RecvTcp").apply { start() }
    }

    private val receiverAudioPrimed = AtomicBoolean(false)

    @Volatile
    private var receiverTrackTitle: String = "Nearby Audio Sync"

    @Volatile
    private var receiverTrackArtist: String = "Listening to Host"

    @Volatile
    private var receiverTrackDurationMs: Long = 0L

    @Volatile
    private var receiverTrackPositionMs: Long = 0L

    private fun activateReceiverMediaPipeline() {
        stopPeerDiscoveryOnly() // Battery saving: stop scanning once connected to Host
        receiverAudioPrimed.set(false)
        // Enter receiver mode paused until initial TARGET_JITTER_PACKETS prefill arrives
        nativeAudioEngine.enterReceiverMode(false)
        // Promote app to FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK so UDP & AAudio keep running with screen off
        updateReceiverForegroundService(
            title = receiverTrackTitle,
            artist = receiverTrackArtist,
            isPlaying = true,
            durationMs = receiverTrackDurationMs,
            positionMs = receiverTrackPositionMs
        )
        startReceiverUdpAndFeederThreads()
    }

    private fun handleHostSyncCommand(msg: JSONObject) {
        val type = msg.optString("type")
        val gen = msg.optInt("generation", trackGeneration.get())
        val posMs = msg.optLong("positionMs", 0L)
        val durMs = msg.optLong("durationMs", 0L)
        val playing = msg.optBoolean("isPlaying", false)
        android.util.Log.i("DesiBeatsSync", "RECV cmd=$type playing=$playing gen=$gen pos=$posMs clockSynced=${clockSynced.get()}")
        val speed = msg.optDouble("playbackSpeed", 1.0).toFloat().coerceIn(0.5f, 2.0f)
        val hostTsUs = msg.optLong("hostTimestampUs", nowMicros() + clockOffsetUs.get())
        val scheduledUs = msg.optLong("scheduledAtHostUs", hostTsUs)
        if (msg.has("extraReceiverDelayMs")) {
            extraReceiverJitterMs.set(
                msg.optLong("extraReceiverDelayMs", 0L).coerceIn(0L, 380L)
            )
        }

        syncedSpeedBits.set(java.lang.Float.floatToRawIntBits(speed))
        hostTimelinePosMs.set(posMs)
        hostTimelineStampUs.set(hostTsUs)

        if (gen != trackGeneration.get() || type == "SEEK" || type == "NEXT" || type == "PREVIOUS") {
            trackGeneration.set(gen)
            jitterBuffer.resetForGeneration(gen)
            nativeAudioEngine.resetReceiverBuffer(posMs)
            scheduledStartHostUs.set(scheduledUs)
            receiverAudioPrimed.set(false)
            if (playing) {
                nativeAudioEngine.setReceiverPlaying(false)
            }
        }

        val prevPlaying = syncedPlaying.getAndSet(playing)
        if (playing) {
            if (!prevPlaying) {
                scheduledStartHostUs.set(scheduledUs)
                receiverAudioPrimed.set(false)
                nativeAudioEngine.enterReceiverMode(false)
            } else if (receiverAudioPrimed.get()) {
                nativeAudioEngine.setReceiverPlaying(true)
            }
        } else {
            receiverAudioPrimed.set(false)
            nativeAudioEngine.setReceiverPlaying(false)
        }

        val title = msg.optString("trackTitle").ifBlank { receiverTrackTitle }
        val artist = msg.optString("trackArtist").ifBlank { receiverTrackArtist }
        updateReceiverForegroundService(
            title = title,
            artist = artist,
            isPlaying = playing,
            durationMs = durMs,
            positionMs = posMs
        )

        emitEvent("receiver_sync_state", mapOf(
            "type" to type,
            "generation" to gen,
            "positionMs" to posMs,
            "durationMs" to durMs,
            "isPlaying" to playing,
            "playbackSpeed" to speed.toDouble(),
            "trackId" to msg.optString("trackId"),
            "trackTitle" to msg.optString("trackTitle"),
            "trackArtist" to msg.optString("trackArtist"),
            "rttMs" to lastRttMs.get(),
            "clockOffsetMs" to (clockOffsetUs.get() / 1000.0),
            "driftMs" to lastDriftMs.get(),
            "packetLossPercent" to jitterBuffer.packetLossPercent(),
            "resyncCount" to resyncCount.get()
        ))
    }

    private fun startReceiverClockSyncLoop(writer: BufferedWriter) {
        clockSyncThread = Thread({
            var round = 0
            while (receiverRunning.get() && receiverTcpSocket?.isClosed == false) {
                sendJson(writer, JSONObject().apply {
                    put("type", "CLOCK_PING")
                    put("deviceId", localDeviceName)
                    put("clientTxUs", nowMicros())
                    put("rttMs", lastRttMs.get())
                    put("packetLossPercent", jitterBuffer.packetLossPercent())
                    put("jitterBufferMs", nativeAudioEngine.getReceiverBufferedMs())
                    put("driftMs", lastDriftMs.get())
                    put("halBufferMs", nativeAudioEngine.getStreamOutputBufferMs())
                })
                // Adaptive battery interval: 150ms warmup -> 2s playing -> 5s paused keepalive
                val sleepMs = when {
                    round++ < 4 -> 150L
                    syncedPlaying.get() -> 2000L
                    else -> 5000L
                }
                Thread.sleep(sleepMs)
            }
        }, "DesiBeats-ClockSync").apply { start() }
    }

    private fun startReceiverUdpAndFeederThreads() {
        if (receiverUdpSocket != null) return
        receiverUdpThread = Thread({
            try {
                // Bind to wildcard 0.0.0.0 so incoming UDP packets work across Hotspot (wlan0) AND Wi-Fi Direct (p2p0)
                val sock = DatagramSocket(null).apply {
                    reuseAddress = true
                    receiveBufferSize = 256 * 1024
                    bind(InetSocketAddress(RECEIVER_UDP_PORT))
                }
                receiverUdpSocket = sock
                android.util.Log.i("DesiBeatsSync", "RECV UDP listening on *:$RECEIVER_UDP_PORT sessionHash=$sessionHash")
                val buf = ByteArray(2048)
                val dp = DatagramPacket(buf, buf.size)
                var rxOkCount = 0L
                while (receiverRunning.get() && !sock.isClosed) {
                    sock.receive(dp)
                    val decoded = AudioSyncPacketCodec.decodePacket(dp.data, dp.length, sessionHash)
                    if (decoded == null) {
                        diagRecorder.recordUdpDecodeFailure()
                        if (decodeErrorCount.incrementAndGet() % 25 == 1) {
                            android.util.Log.w("DesiBeatsSync", "RECV UDP decode failed len=${dp.length} from=${dp.address?.hostAddress} expectedHash=$sessionHash")
                            emitError("DECODE_ERROR", "Malformed or corrupted UDP audio packet dropped")
                        }
                        continue
                    }
                    rxOkCount++
                    if (rxOkCount == 1L || rxOkCount % 200L == 0L) {
                        android.util.Log.i("DesiBeatsSync", "RECV udp ok #$rxOkCount seq=${decoded.sequence} frames=${decoded.frameCount} sr=${decoded.sampleRate} primed=${receiverAudioPrimed.get()} syncedPlaying=${syncedPlaying.get()}")
                    }
                    diagRecorder.recordUdpPacketArrival(decoded.sequence)
                    jitterBuffer.offer(decoded)
                }
            } catch (e: Throwable) {
                if (receiverRunning.get()) {
                    android.util.Log.w("DesiBeatsSync", "RECV UDP thread error: ${e.message}")
                }
            }
        }, "DesiBeats-RecvUdp").apply {
            priority = Thread.MAX_PRIORITY
            start()
        }

        receiverFeederThread = Thread({
            var diagCounter = 0
            var fedPackets = 0L
            while (receiverRunning.get()) {
                try {
                    if (!syncedPlaying.get()) {
                        Thread.sleep(10)
                        continue
                    }

                    // Respect scheduled start timestamp only at initial playback start
                    val isSyncedClock = clockSynced.get()
                    val estHostNowUs = nowMicros() + clockOffsetUs.get()
                    if (isSyncedClock) {
                        val schedUs = scheduledStartHostUs.get()
                        if (schedUs > estHostNowUs && (schedUs - estHostNowUs) < 250_000L) {
                            val waitMs = ((schedUs - estHostNowUs) / 1000L).coerceIn(1L, 30L)
                            Thread.sleep(waitMs)
                            continue
                        }
                        if (schedUs != 0L) {
                            scheduledStartHostUs.set(0L)
                        }
                    }

                    val currentBufMs = nativeAudioEngine.getReceiverBufferedMs()
                    val primed = receiverAudioPrimed.get()
                    val allowConceal = primed && currentBufMs < 20
                    val hasCushion = primed && currentBufMs >= 20
                    val polled = jitterBuffer.pollNextOrConceal(
                        TARGET_JITTER_PACKETS,
                        allowConcealment = allowConceal,
                        hasAudioCushion = hasCushion
                    )
                    if (polled == null) {
                        Thread.sleep(4)
                        continue
                    }
                    val pkt = polled.packet
                    diagRecorder.recordReceiverPostAdpcm(pkt.pcmInterleaved, pkt.frameCount, polled.concealed)
                    val pushedFrames = nativeAudioEngine.pushReceiverPcm16(
                        pcm = pkt.pcmInterleaved,
                        frameCount = pkt.frameCount,
                        srcSampleRate = pkt.sampleRate,
                        positionMs = pkt.positionMs
                    )
                    fedPackets++

                    // Only unpause AAudio playback once initial jitter packets have pre-filled C++ ringBuffer_
                    val targetJitterMs =
                        (TARGET_JITTER_MS + extraReceiverJitterMs.get() + localSyncOffsetMs.get())
                            .coerceIn(38L, 460L)
                    if (syncedPlaying.get() && !receiverAudioPrimed.get()) {
                        val primedMs = nativeAudioEngine.getReceiverBufferedMs()
                        val primeThresholdMs = (targetJitterMs - 7L).coerceIn(44L, 440L)
                        if (primedMs >= primeThresholdMs) {
                            receiverAudioPrimed.set(true)
                            nativeAudioEngine.setReceiverPlaying(true)
                            android.util.Log.i("DesiBeatsSync", "RECV primed ($primedMs ms, target=$targetJitterMs ms, pushed=$pushedFrames, fedPackets=$fedPackets) -> AAudio playing!")
                        }
                    }

                    // Regulate Receiver ring buffer watermark around targetJitterMs
                    // (automatically compensates Host/Receiver HAL buffer delta & user offset).
                    val recvBufMs = nativeAudioEngine.getReceiverBufferedMs()
                    val driftMs = recvBufMs - targetJitterMs.toInt()
                    lastDriftMs.set(driftMs)
                    if (receiverAudioPrimed.get() && fedPackets > 6) {
                        val lowBand = (targetJitterMs - 14L).coerceAtLeast(24L)
                        val highBand = targetJitterMs + 16L
                        val ratio = when {
                            recvBufMs in lowBand..highBand -> 1.0f
                            recvBufMs in 1 until lowBand.toInt() ->
                                (1.0f - (lowBand - recvBufMs) * 0.00022f).coerceIn(0.986f, 1.0f)
                            recvBufMs > highBand ->
                                (1.0f + (recvBufMs - highBand) * 0.00018f).coerceIn(1.0f, 1.014f)
                            else -> 1.0f
                        }
                        nativeAudioEngine.setDriftCorrectionRatio(ratio)
                    } else {
                        nativeAudioEngine.setDriftCorrectionRatio(1.0f)
                    }

                    if (++diagCounter % 20 == 0) {
                        val loss = jitterBuffer.packetLossPercent()
                        if (loss > 10.0) {
                            emitError("PACKET_LOSS", "High Wi-Fi Direct packet loss: ${"%.1f".format(loss)}%")
                        }
                        emitEvent("sync_diagnostics", mapOf(
                            "rttMs" to lastRttMs.get(),
                            "clockOffsetMs" to (clockOffsetUs.get() / 1000.0),
                            "driftMs" to driftMs,
                            "jitterBufferMs" to (nativeAudioEngine.getReceiverBufferedMs()),
                            "packetLossPercent" to loss,
                            "resyncCount" to resyncCount.get()
                        ))
                    }
                } catch (_: Throwable) {
                    Thread.sleep(8)
                }
            }
        }, "DesiBeats-RecvFeeder").apply {
            priority = Thread.MAX_PRIORITY
            start()
        }
    }

    private fun startHostBeaconThread() {
        hostBeaconThread = Thread({
            val sock = runCatching {
                DatagramSocket().apply { broadcast = true }
            }.getOrNull() ?: return@Thread
            hostBeaconSocket = sock
            val msgBytes = JSONObject().apply {
                put("magic", "DBSYNC_BEACON")
                put("sessionId", sessionId)
                put("deviceName", localDeviceName)
                put("port", CONTROL_PORT)
            }.toString().toByteArray(Charsets.UTF_8)

            while (hostRunning.get() && !sock.isClosed) {
                try {
                    val sentTargets = HashSet<String>()
                    fun sendTo(addr: InetAddress) {
                        val key = addr.hostAddress ?: return
                        if (sentTargets.add(key)) {
                            runCatching {
                                sock.send(DatagramPacket(msgBytes, msgBytes.size, addr, BEACON_PORT))
                            }
                        }
                    }
                    sendTo(InetAddress.getByName("255.255.255.255"))
                    val ifaces = runCatching { NetworkInterface.getNetworkInterfaces() }.getOrNull()
                    if (ifaces != null) {
                        while (ifaces.hasMoreElements()) {
                            val ni = ifaces.nextElement()
                            if (!ni.isUp || ni.isLoopback) continue
                            for (ia in ni.interfaceAddresses) {
                                ia.broadcast?.let { sendTo(it) }
                            }
                        }
                    }
                } catch (_: Throwable) {
                }
                Thread.sleep(1200)
            }
            runCatching { sock.close() }
        }, "DesiBeats-HostBeacon").apply { start() }
    }

    private fun startReceiverBeaconListenerThread() {
        if (beaconListenerRunning.getAndSet(true)) return
        receiverBeaconThread = Thread({
            val sock = runCatching {
                DatagramSocket(null).apply {
                    reuseAddress = true
                    broadcast = true
                    bind(InetSocketAddress(BEACON_PORT))
                }
            }.getOrNull()
            if (sock == null) {
                beaconListenerRunning.set(false)
                return@Thread
            }
            receiverBeaconSocket = sock
            val buf = ByteArray(1024)
            val dp = DatagramPacket(buf, buf.size)
            while (beaconListenerRunning.get() && !sock.isClosed) {
                try {
                    sock.receive(dp)
                    val str = String(dp.data, 0, dp.length, Charsets.UTF_8)
                    val json = runCatching { JSONObject(str) }.getOrNull() ?: continue
                    if (json.optString("magic") != "DBSYNC_BEACON") continue
                    val ip = dp.address?.hostAddress ?: continue
                    val sid = json.optString("sessionId")
                    val hostName = json.optString("deviceName", "DesiBeats Host")
                    val key = "lan:$ip"
                    discoveredPeers[key] = PeerMetadata(
                        deviceAddress = key,
                        deviceName = hostName,
                        sessionId = sid,
                        role = "host",
                        p2pStatus = WifiP2pDevice.AVAILABLE
                    )
                    emitPeersSnapshot()
                } catch (_: Throwable) {
                }
            }
            runCatching { sock.close() }
        }, "DesiBeats-RecvBeacon").apply { start() }
    }

    @Suppress("DEPRECATION")
    private fun getCandidateHotspotHostIps(): List<InetAddress> {
        val candidates = LinkedHashMap<String, InetAddress>()
        fun addCandidate(addr: InetAddress?) {
            if (addr is Inet4Address && !addr.isLoopbackAddress) {
                val host = addr.hostAddress ?: return
                if (!host.startsWith("127.")) {
                    candidates[host] = addr
                }
            }
        }

        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        if (cm != null) {
            val networks = buildList {
                cm.activeNetwork?.let { add(it) }
                addAll(cm.allNetworks.toList())
            }
            for (net in networks) {
                val caps = cm.getNetworkCapabilities(net)
                val isWifi = caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
                if (!isWifi && caps != null) continue
                val lp = cm.getLinkProperties(net) ?: continue
                for (route in lp.routes) {
                    val gw = route.gateway
                    if (gw is Inet4Address && !gw.isLoopbackAddress) {
                        addCandidate(gw)
                    }
                }
            }
        }

        val wm = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        val gwInt = wm?.dhcpInfo?.gateway ?: 0
        if (gwInt != 0) {
            val bytes = byteArrayOf(
                (gwInt and 0xff).toByte(),
                ((gwInt shr 8) and 0xff).toByte(),
                ((gwInt shr 16) and 0xff).toByte(),
                ((gwInt shr 24) and 0xff).toByte()
            )
            addCandidate(runCatching { InetAddress.getByAddress(bytes) }.getOrNull())
        }

        val ifaces = runCatching { NetworkInterface.getNetworkInterfaces() }.getOrNull()
        if (ifaces != null) {
            while (ifaces.hasMoreElements()) {
                val ni = ifaces.nextElement()
                if (!ni.isUp || ni.isLoopback) continue
                if (!ni.name.lowercase().startsWith("wlan")) continue
                val addrs = ni.inetAddresses
                while (addrs.hasMoreElements()) {
                    val addr = addrs.nextElement()
                    if (addr is Inet4Address && !addr.isLoopbackAddress) {
                        val b = addr.address
                        if (b.size == 4) {
                            val gwGuess = byteArrayOf(b[0], b[1], b[2], 1)
                            addCandidate(runCatching { InetAddress.getByAddress(gwGuess) }.getOrNull())
                        }
                    }
                }
            }
        }
        return candidates.values.toList()
    }

    private fun probeHotspotGateway(addrs: List<InetAddress>) {
        if (addrs.isEmpty() || role.get() != Role.RECEIVER.ordinal) return
        Thread({
            val wifiNet = findWifiNetwork()
            for (addr in addrs) {
                if (role.get() != Role.RECEIVER.ordinal) break
                val ip = addr.hostAddress ?: continue
                runCatching {
                    val sock = Socket()
                    if (wifiNet != null) {
                        runCatching { wifiNet.bindSocket(sock) }
                    }
                    sock.connect(InetSocketAddress(addr, CONTROL_PORT), 1200)
                    sock.soTimeout = 1200
                    val writer = BufferedWriter(OutputStreamWriter(sock.getOutputStream()))
                    val reader = BufferedReader(InputStreamReader(sock.getInputStream()))
                    sendJson(writer, JSONObject().apply { put("type", "HOST_PROBE") })
                    val line = reader.readLine()
                    runCatching { sock.close() }
                    if (line != null) {
                        val resp = runCatching { JSONObject(line) }.getOrNull()
                        if (resp != null && resp.optString("type") == "HOST_PROBE_ACK") {
                            val sid = resp.optString("sessionId")
                            val hostName = resp.optString("deviceName", "DesiBeats Host")
                            val key = "lan:$ip"
                            discoveredPeers[key] = PeerMetadata(
                                deviceAddress = key,
                                deviceName = "$hostName (Hotspot)",
                                sessionId = sid,
                                role = "host",
                                p2pStatus = WifiP2pDevice.AVAILABLE
                            )
                            emitPeersSnapshot()
                        }
                    }
                }
            }
        }, "DesiBeats-HotspotProbe").start()
    }

    private fun updateReceiverForegroundService(
        title: String = receiverTrackTitle,
        artist: String = receiverTrackArtist,
        isPlaying: Boolean = syncedPlaying.get(),
        durationMs: Long = receiverTrackDurationMs,
        positionMs: Long = receiverTrackPositionMs
    ) {
        val safeTitle = title.ifBlank { "Nearby Audio Sync" }
        val safeArtist = artist.ifBlank { "Listening to Host" }
        receiverTrackTitle = safeTitle
        receiverTrackArtist = safeArtist
        receiverTrackDurationMs = durationMs.coerceAtLeast(0L)
        receiverTrackPositionMs = positionMs.coerceAtLeast(0L)
        runCatching {
            val intent = Intent(context, MusicForegroundService::class.java).apply {
                action = MusicForegroundService.ACTION_UPDATE
                putExtra(MusicForegroundService.EXTRA_TITLE, safeTitle)
                putExtra(MusicForegroundService.EXTRA_ARTIST, safeArtist)
                putExtra(MusicForegroundService.EXTRA_IS_PLAYING, isPlaying)
                putExtra(MusicForegroundService.EXTRA_DURATION_MS, receiverTrackDurationMs)
                putExtra(MusicForegroundService.EXTRA_POSITION_MS, receiverTrackPositionMs)
            }
            ContextCompat.startForegroundService(context, intent)
        }
    }

    private fun stopReceiverForegroundService() {
        receiverTrackTitle = "Nearby Audio Sync"
        receiverTrackArtist = "Listening to Host"
        receiverTrackDurationMs = 0L
        receiverTrackPositionMs = 0L
        runCatching {
            val intent = Intent(context, MusicForegroundService::class.java).apply {
                action = MusicForegroundService.ACTION_STOP
            }
            context.startService(intent)
        }
    }

    @Suppress("DEPRECATION")
    private fun acquireSyncLocks() {
        if (wifiLock == null) {
            val wm = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            } else {
                WifiManager.WIFI_MODE_FULL_HIGH_PERF
            }
            wifiLock = runCatching {
                wm?.createWifiLock(mode, "DesiBeats:SyncWifiLock")?.apply {
                    setReferenceCounted(false)
                    acquire()
                }
            }.getOrNull()
        }
        if (wakeLock == null) {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
            wakeLock = runCatching {
                pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "DesiBeats:SyncWakeLock")?.apply {
                    setReferenceCounted(false)
                    acquire(4 * 60 * 60 * 1000L)
                }
            }.getOrNull()
        }
    }

    private fun releaseSyncLocks() {
        runCatching {
            if (wifiLock?.isHeld == true) wifiLock?.release()
        }
        wifiLock = null
        runCatching {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        }
        wakeLock = null
    }

    private fun nowMicros(): Long = System.nanoTime() / 1000L

    private fun jsonToStandardCodecValue(value: Any?): Any? = when (value) {
        null, JSONObject.NULL -> null
        is JSONObject -> jsonObjectToMap(value)
        is JSONArray -> jsonArrayToList(value)
        is Boolean, is Int, is Long, is Double, is String -> value
        is Float -> value.toDouble()
        is Number -> value.toDouble()
        else -> value.toString()
    }

    private fun jsonArrayToList(arr: JSONArray): List<Any?> {
        val list = ArrayList<Any?>(arr.length())
        for (i in 0 until arr.length()) {
            list.add(jsonToStandardCodecValue(arr.opt(i)))
        }
        return list
    }

    private fun jsonObjectToMap(obj: JSONObject): MutableMap<String, Any?> {
        val map = LinkedHashMap<String, Any?>()
        val keys = obj.keys()
        while (keys.hasNext()) {
            val k = keys.next()
            map[k] = jsonToStandardCodecValue(obj.opt(k))
        }
        return map
    }

    private fun sendJson(writer: BufferedWriter, json: JSONObject) {
        val payload = json.toString()
        val writeTask = Runnable {
            synchronized(writer) {
                runCatching {
                    writer.write(payload)
                    writer.newLine()
                    writer.flush()
                }
            }
        }
        if (Looper.myLooper() == Looper.getMainLooper()) {
            netWriteExecutor.execute(writeTask)
        } else {
            writeTask.run()
        }
    }

    private fun emitPeersSnapshot() {
        val list = discoveredPeers.values.map {
            mapOf(
                "deviceId" to it.deviceAddress,
                "deviceName" to it.deviceName,
                "sessionId" to it.sessionId,
                "role" to it.role,
                "status" to it.p2pStatus
            )
        }
        emitEvent("peers_discovered", mapOf("peers" to list))
    }

    private fun emitConnectedReceivers() {
        val list = receiversById.values.filter { it.accepted }.map {
            mapOf(
                "deviceId" to it.peerId,
                "deviceName" to it.deviceName,
                "udpPort" to it.udpPort
            )
        }
        emitEvent("connected_receivers_changed", mapOf("receivers" to list))
    }

    private fun emitSessionChanged(state: String) {
        emitEvent("session_state", mapOf(
            "state" to state,
            "sessionId" to sessionId,
            "role" to when (role.get()) {
                Role.HOST.ordinal -> "host"
                Role.RECEIVER.ordinal -> "receiver"
                else -> "none"
            }
        ))
    }

    private fun emitError(code: String, message: String) {
        emitEvent("sync_error", mapOf("code" to code, "message" to message))
    }

    private fun emitEvent(event: String, payload: Map<String, Any?>) {
        mainHandler.post {
            onSyncEvent(event, payload)
        }
    }
}
