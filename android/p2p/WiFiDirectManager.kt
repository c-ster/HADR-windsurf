package com.hadr.beacon.p2p

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.wifi.p2p.*
import android.net.wifi.p2p.WifiP2pManager.*
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.io.*
import java.net.*
import java.util.concurrent.ConcurrentHashMap

/**
 * Android Wi-Fi Direct manager for secure P2P emergency communication
 * Handles peer discovery, connection management, and encrypted data exchange
 */
class WiFiDirectManager(
    private val context: Context,
    private val cryptoManager: CryptoManager,
    private val keyExchangeManager: KeyExchangeManager,
    private val authManager: AuthenticationManager
) {
    
    companion object {
        private const val SERVER_PORT = 8888
        private const val CONNECTION_TIMEOUT_MS = 30000L
        private const val MAX_CONCURRENT_CONNECTIONS = 8
        private const val DISCOVERY_INTERVAL_MS = 30000L
    }
    
    // MARK: - Properties
    
    private val wifiP2pManager = context.getSystemService(Context.WIFI_P2P_SERVICE) as WifiP2pManager
    private val channel = wifiP2pManager.initialize(context, context.mainLooper, null)
    
    private val scope = CoroutineScope(Dispatchers.IO + SupervisorJob())
    
    // State flows for reactive UI
    private val _isDiscovering = MutableStateFlow(false)
    val isDiscovering: StateFlow<Boolean> = _isDiscovering.asStateFlow()
    
    private val _isGroupOwner = MutableStateFlow(false)
    val isGroupOwner: StateFlow<Boolean> = _isGroupOwner.asStateFlow()
    
    private val _connectedPeers = MutableStateFlow<List<WifiP2pDevice>>(emptyList())
    val connectedPeers: StateFlow<List<WifiP2pDevice>> = _connectedPeers.asStateFlow()
    
    private val _discoveredPeers = MutableStateFlow<List<WifiP2pDevice>>(emptyList())
    val discoveredPeers: StateFlow<List<WifiP2pDevice>> = _discoveredPeers.asStateFlow()
    
    // Connection management
    private val activeSessions = ConcurrentHashMap<String, P2PSession>()
    private val sequenceNumbers = ConcurrentHashMap<String, UInt>()
    private val clientSockets = ConcurrentHashMap<String, Socket>()
    
    // Server components
    private var serverSocket: ServerSocket? = null
    private var serverJob: Job? = null
    
    // Callbacks
    private val messageReceivedCallbacks = mutableListOf<(P2PMessage, String) -> Unit>()
    private val connectionStateCallbacks = mutableListOf<(String, Boolean) -> Unit>()
    
    // Broadcast receiver for Wi-Fi P2P events
    private val broadcastReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                WifiP2pManager.WIFI_P2P_STATE_CHANGED_ACTION -> {
                    val state = intent.getIntExtra(WifiP2pManager.EXTRA_WIFI_STATE, -1)
                    handleWiFiP2PStateChanged(state == WifiP2pManager.WIFI_P2P_STATE_ENABLED)
                }
                WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION -> {
                    requestPeers()
                }
                WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION -> {
                    val networkInfo = intent.getParcelableExtra<android.net.NetworkInfo>(WifiP2pManager.EXTRA_NETWORK_INFO)
                    if (networkInfo?.isConnected == true) {
                        requestConnectionInfo()
                    }
                }
                WifiP2pManager.WIFI_P2P_THIS_DEVICE_CHANGED_ACTION -> {
                    // Handle device info changes
                }
            }
        }
    }
    
    init {
        registerBroadcastReceiver()
    }
    
    // MARK: - Public Interface
    
    /**
     * Start peer discovery
     */
    fun startDiscovery() {
        if (_isDiscovering.value) return
        
        wifiP2pManager.discoverPeers(channel, object : ActionListener {
            override fun onSuccess() {
                _isDiscovering.value = true
                println("P2P: Started peer discovery")
                schedulePeriodicDiscovery()
            }
            
            override fun onFailure(reason: Int) {
                println("P2P: Failed to start discovery: ${getErrorString(reason)}")
            }
        })
    }
    
    /**
     * Stop peer discovery
     */
    fun stopDiscovery() {
        wifiP2pManager.stopPeerDiscovery(channel, object : ActionListener {
            override fun onSuccess() {
                _isDiscovering.value = false
                println("P2P: Stopped peer discovery")
            }
            
            override fun onFailure(reason: Int) {
                println("P2P: Failed to stop discovery: ${getErrorString(reason)}")
            }
        })
    }
    
    /**
     * Connect to a discovered peer
     */
    fun connectToPeer(device: WifiP2pDevice) {
        if (activeSessions.size >= MAX_CONCURRENT_CONNECTIONS) {
            println("P2P: Maximum concurrent connections reached")
            return
        }
        
        val config = WifiP2pConfig().apply {
            deviceAddress = device.deviceAddress
            wps.setup = WpsInfo.PBC
        }
        
        wifiP2pManager.connect(channel, config, object : ActionListener {
            override fun onSuccess() {
                println("P2P: Connecting to ${device.deviceName}")
            }
            
            override fun onFailure(reason: Int) {
                println("P2P: Failed to connect to ${device.deviceName}: ${getErrorString(reason)}")
            }
        })
    }
    
    /**
     * Disconnect from all peers
     */
    fun disconnectAll() {
        // Close all client connections
        clientSockets.values.forEach { socket ->
            try {
                socket.close()
            } catch (e: Exception) {
                println("P2P: Error closing client socket: ${e.message}")
            }
        }
        clientSockets.clear()
        
        // Stop server
        stopServer()
        
        // Remove Wi-Fi P2P group
        wifiP2pManager.removeGroup(channel, object : ActionListener {
            override fun onSuccess() {
                println("P2P: Disconnected from all peers")
                activeSessions.clear()
                sequenceNumbers.clear()
                _connectedPeers.value = emptyList()
                _isGroupOwner.value = false
            }
            
            override fun onFailure(reason: Int) {
                println("P2P: Failed to remove group: ${getErrorString(reason)}")
            }
        })
    }
    
    // MARK: - Message Sending
    
    /**
     * Send emergency data to connected peers
     */
    suspend fun sendEmergencyData(emergencyData: EmergencyDataPayload, to peers: List<String>? = null) {
        val targetPeers = peers ?: activeSessions.keys.toList()
        val payloadData = emergencyData.serialize()
        
        sendMessage(
            type = MessageType.EMERGENCY_DATA,
            payload = payloadData,
            to = targetPeers,
            requiresAck = true
        )
    }
    
    /**
     * Send text message to connected peers
     */
    suspend fun sendTextMessage(text: String, to peers: List<String>? = null) {
        val targetPeers = peers ?: activeSessions.keys.toList()
        val payloadData = text.toByteArray(Charsets.UTF_8)
        
        sendMessage(
            type = MessageType.TEXT_MESSAGE,
            payload = payloadData,
            to = targetPeers,
            requiresAck = false
        )
    }
    
    /**
     * Send location data to connected peers
     */
    suspend fun sendLocationData(location: LocationData, to peers: List<String>? = null) {
        val targetPeers = peers ?: activeSessions.keys.toList()
        val payloadData = kotlinx.serialization.json.Json.encodeToString(LocationData.serializer(), location).toByteArray()
        
        sendMessage(
            type = MessageType.LOCATION_DATA,
            payload = payloadData,
            to = targetPeers,
            requiresAck = true
        )
    }
    
    /**
     * Send generic message to peers
     */
    private suspend fun sendMessage(type: MessageType, payload: ByteArray, to peers: List<String>, requiresAck: Boolean) {
        for (peerAddress in peers) {
            val session = activeSessions[peerAddress]
            if (session?.isEstablished != true) {
                println("P2P: No established session with $peerAddress")
                continue
            }
            
            try {
                // Get next sequence number
                val sequenceNumber = getNextSequenceNumber(peerAddress)
                
                // Create message
                val message = P2PMessage.create(
                    type = type,
                    payload = payload,
                    senderID = getDeviceId(),
                    sequenceNumber = sequenceNumber
                )
                
                // Encrypt and send
                val encryptedData = message.serialize(session.sessionKey!!, cryptoManager)
                
                val socket = clientSockets[peerAddress]
                if (socket?.isConnected == true) {
                    val outputStream = socket.getOutputStream()
                    
                    // Send message length first (4 bytes)
                    val lengthBytes = ByteArray(4)
                    lengthBytes[0] = (encryptedData.size shr 24).toByte()
                    lengthBytes[1] = (encryptedData.size shr 16).toByte()
                    lengthBytes[2] = (encryptedData.size shr 8).toByte()
                    lengthBytes[3] = encryptedData.size.toByte()
                    
                    outputStream.write(lengthBytes)
                    outputStream.write(encryptedData)
                    outputStream.flush()
                    
                    println("P2P: Sent ${type.name} message to $peerAddress (seq: $sequenceNumber)")
                }
                
            } catch (e: Exception) {
                println("P2P: Failed to send message to $peerAddress: ${e.message}")
            }
        }
    }
    
    // MARK: - Connection Management
    
    private fun requestPeers() {
        wifiP2pManager.requestPeers(channel) { peerList ->
            val peers = peerList.deviceList.toList()
            _discoveredPeers.value = peers
            println("P2P: Discovered ${peers.size} peers")
        }
    }
    
    private fun requestConnectionInfo() {
        wifiP2pManager.requestConnectionInfo(channel) { info ->
            if (info.groupFormed) {
                _isGroupOwner.value = info.isGroupOwner
                
                if (info.isGroupOwner) {
                    // Start server to accept incoming connections
                    startServer()
                } else {
                    // Connect to group owner
                    connectToGroupOwner(info.groupOwnerAddress)
                }
            }
        }
    }
    
    private fun startServer() {
        if (serverJob?.isActive == true) return
        
        serverJob = scope.launch {
            try {
                serverSocket = ServerSocket(SERVER_PORT)
                println("P2P: Server started on port $SERVER_PORT")
                
                while (isActive) {
                    try {
                        val clientSocket = serverSocket?.accept()
                        if (clientSocket != null) {
                            launch {
                                handleClientConnection(clientSocket)
                            }
                        }
                    } catch (e: Exception) {
                        if (isActive) {
                            println("P2P: Server accept error: ${e.message}")
                        }
                    }
                }
            } catch (e: Exception) {
                println("P2P: Server start error: ${e.message}")
            }
        }
    }
    
    private fun stopServer() {
        serverJob?.cancel()
        serverSocket?.close()
        serverSocket = null
        println("P2P: Server stopped")
    }
    
    private suspend fun connectToGroupOwner(groupOwnerAddress: InetAddress) {
        withContext(Dispatchers.IO) {
            try {
                val socket = Socket()
                socket.connect(InetSocketAddress(groupOwnerAddress, SERVER_PORT), CONNECTION_TIMEOUT_MS.toInt())
                
                val peerAddress = groupOwnerAddress.hostAddress ?: "unknown"
                clientSockets[peerAddress] = socket
                
                // Initiate secure handshake
                initiateHandshake(peerAddress, socket)
                
                // Start message receiving
                launch {
                    handleIncomingMessages(socket, peerAddress)
                }
                
                println("P2P: Connected to group owner $peerAddress")
                
            } catch (e: Exception) {
                println("P2P: Failed to connect to group owner: ${e.message}")
            }
        }
    }
    
    private suspend fun handleClientConnection(clientSocket: Socket) {
        val peerAddress = clientSocket.remoteSocketAddress.toString()
        clientSockets[peerAddress] = clientSocket
        
        try {
            // Handle incoming handshake
            handleIncomingMessages(clientSocket, peerAddress)
            
            println("P2P: Client connected: $peerAddress")
            
        } catch (e: Exception) {
            println("P2P: Client connection error: ${e.message}")
            clientSocket.close()
            clientSockets.remove(peerAddress)
        }
    }
    
    // MARK: - Secure Handshake
    
    private suspend fun initiateHandshake(peerAddress: String, socket: Socket) {
        try {
            // Generate ephemeral key pair for ECDH
            val publicKeyData = keyExchangeManager.generateEphemeralKeyPair()
            
            // Create handshake request
            val message = P2PMessage.create(
                type = MessageType.HANDSHAKE_REQUEST,
                payload = publicKeyData,
                senderID = getDeviceId(),
                sequenceNumber = 1u
            )
            
            // Send unencrypted handshake
            val messageData = message.serializeUnencrypted()
            socket.getOutputStream().write(messageData)
            socket.getOutputStream().flush()
            
            // Create pending session
            activeSessions[peerAddress] = P2PSession(
                peerAddress = peerAddress,
                state = SessionState.HANDSHAKING
            )
            
            println("P2P: Initiated handshake with $peerAddress")
            
        } catch (e: Exception) {
            println("P2P: Handshake initiation failed: ${e.message}")
        }
    }
    
    private suspend fun handleIncomingMessages(socket: Socket, peerAddress: String) {
        val inputStream = socket.getInputStream()
        
        try {
            while (socket.isConnected && !socket.isClosed) {
                // Read message length (4 bytes)
                val lengthBytes = ByteArray(4)
                var bytesRead = 0
                while (bytesRead < 4) {
                    val read = inputStream.read(lengthBytes, bytesRead, 4 - bytesRead)
                    if (read == -1) break
                    bytesRead += read
                }
                
                if (bytesRead < 4) break
                
                val messageLength = ((lengthBytes[0].toInt() and 0xFF) shl 24) or
                                  ((lengthBytes[1].toInt() and 0xFF) shl 16) or
                                  ((lengthBytes[2].toInt() and 0xFF) shl 8) or
                                  (lengthBytes[3].toInt() and 0xFF)
                
                // Read message data
                val messageData = ByteArray(messageLength)
                bytesRead = 0
                while (bytesRead < messageLength) {
                    val read = inputStream.read(messageData, bytesRead, messageLength - bytesRead)
                    if (read == -1) break
                    bytesRead += read
                }
                
                if (bytesRead < messageLength) break
                
                // Process message
                handleReceivedMessage(messageData, peerAddress)
            }
        } catch (e: Exception) {
            println("P2P: Message receiving error from $peerAddress: ${e.message}")
        } finally {
            socket.close()
            clientSockets.remove(peerAddress)
            activeSessions.remove(peerAddress)
            sequenceNumbers.remove(peerAddress)
            notifyConnectionStateChanged(peerAddress, false)
        }
    }
    
    private suspend fun handleReceivedMessage(data: ByteArray, peerAddress: String) {
        val session = activeSessions[peerAddress]
        
        try {
            val message = if (session?.isEstablished == true) {
                // Decrypt message
                P2PMessage.deserialize(data, session.sessionKey!!, cryptoManager)
            } else {
                // Handle unencrypted handshake messages
                P2PMessage.deserializeUnencrypted(data)
            }
            
            // Handle message based on type
            when (message.header.type) {
                MessageType.HANDSHAKE_REQUEST -> handleHandshakeRequest(message, peerAddress)
                MessageType.HANDSHAKE_RESPONSE -> handleHandshakeResponse(message, peerAddress)
                MessageType.KEY_EXCHANGE -> handleKeyExchange(message, peerAddress)
                else -> {
                    // Validate and notify for application messages
                    if (validateMessage(message, peerAddress)) {
                        notifyMessageReceived(message, peerAddress)
                    }
                }
            }
            
        } catch (e: Exception) {
            println("P2P: Failed to process message from $peerAddress: ${e.message}")
        }
    }
    
    // MARK: - Utility Methods
    
    private fun registerBroadcastReceiver() {
        val intentFilter = IntentFilter().apply {
            addAction(WifiP2pManager.WIFI_P2P_STATE_CHANGED_ACTION)
            addAction(WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION)
            addAction(WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION)
            addAction(WifiP2pManager.WIFI_P2P_THIS_DEVICE_CHANGED_ACTION)
        }
        context.registerReceiver(broadcastReceiver, intentFilter)
    }
    
    private fun handleWiFiP2PStateChanged(enabled: Boolean) {
        println("P2P: Wi-Fi P2P ${if (enabled) "enabled" else "disabled"}")
        if (!enabled) {
            _isDiscovering.value = false
            _connectedPeers.value = emptyList()
            _discoveredPeers.value = emptyList()
        }
    }
    
    private fun schedulePeriodicDiscovery() {
        scope.launch {
            while (_isDiscovering.value) {
                delay(DISCOVERY_INTERVAL_MS)
                if (_isDiscovering.value) {
                    wifiP2pManager.discoverPeers(channel, null)
                }
            }
        }
    }
    
    private fun getNextSequenceNumber(peerAddress: String): UInt {
        val current = sequenceNumbers[peerAddress] ?: 0u
        val next = current + 1u
        sequenceNumbers[peerAddress] = next
        return next
    }
    
    private fun getDeviceId(): String {
        return android.provider.Settings.Secure.getString(
            context.contentResolver,
            android.provider.Settings.Secure.ANDROID_ID
        ).take(8)
    }
    
    private fun validateMessage(message: P2PMessage, peerAddress: String): Boolean {
        val lastSequence = sequenceNumbers[peerAddress] ?: 0u
        return message.validate(peerAddress, lastSequence)
    }
    
    private fun notifyMessageReceived(message: P2PMessage, peerAddress: String) {
        messageReceivedCallbacks.forEach { callback ->
            callback(message, peerAddress)
        }
    }
    
    private fun notifyConnectionStateChanged(peerAddress: String, connected: Boolean) {
        connectionStateCallbacks.forEach { callback ->
            callback(peerAddress, connected)
        }
    }
    
    private fun getErrorString(reason: Int): String {
        return when (reason) {
            ERROR -> "Internal error"
            P2P_UNSUPPORTED -> "P2P unsupported"
            BUSY -> "Busy"
            else -> "Unknown error ($reason)"
        }
    }
    
    /**
     * Register callback for received messages
     */
    fun registerMessageCallback(callback: (P2PMessage, String) -> Unit) {
        messageReceivedCallbacks.add(callback)
    }
    
    /**
     * Register callback for connection state changes
     */
    fun registerConnectionCallback(callback: (String, Boolean) -> Unit) {
        connectionStateCallbacks.add(callback)
    }
    
    /**
     * Clean up resources
     */
    fun cleanup() {
        stopDiscovery()
        disconnectAll()
        context.unregisterReceiver(broadcastReceiver)
        scope.cancel()
    }
}

// MARK: - Supporting Types

/**
 * P2P session state management
 */
data class P2PSession(
    val peerAddress: String,
    var state: SessionState,
    var sessionKey: javax.crypto.SecretKey? = null,
    val createdAt: Long = System.currentTimeMillis()
) {
    val isEstablished: Boolean
        get() = state == SessionState.ESTABLISHED && sessionKey != null
}

/**
 * Session states
 */
enum class SessionState {
    CONNECTING,
    HANDSHAKING,
    ESTABLISHED,
    DISCONNECTED
}
