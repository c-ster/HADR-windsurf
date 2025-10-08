package com.hadr.beacon.ble

import android.bluetooth.*
import android.bluetooth.le.*
import android.content.Context
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.*
import java.util.concurrent.ConcurrentHashMap

/**
 * Android BLE Manager using BluetoothLE API for HADR Beacon App
 * Handles both advertising (beacon) and scanning (search) modes
 */
class BLEManager(
    private val context: Context,
    private val cryptoManager: CryptoManager,
    private val authManager: AuthenticationManager
) {
    
    companion object {
        private val HADR_SERVICE_UUID = ParcelUuid.fromString("550E8400-E29B-41D4-A716-446655440000")
        private const val ADVERTISEMENT_INTERVAL_MS = 1000L // 1 second default
        private const val SCAN_TIMEOUT_MS = 30000L // 30 seconds
        private const val MAX_DISCOVERED_DEVICES = 50
    }
    
    // MARK: - Properties
    
    private val bluetoothManager = context.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager
    private val bluetoothAdapter = bluetoothManager.adapter
    
    private var advertiser: BluetoothLeAdvertiser? = null
    private var scanner: BluetoothLeScanner? = null
    private var deviceDiscovery = DeviceDiscovery()
    
    private val handler = Handler(Looper.getMainLooper())
    private var advertisingCallback: AdvertiseCallback? = null
    private var scanCallback: ScanCallback? = null
    private var scanTimeoutRunnable: Runnable? = null
    
    // State flows for reactive UI
    private val _isAdvertising = MutableStateFlow(false)
    val isAdvertising: StateFlow<Boolean> = _isAdvertising.asStateFlow()
    
    private val _isScanning = MutableStateFlow(false)
    val isScanning: StateFlow<Boolean> = _isScanning.asStateFlow()
    
    private val _bluetoothState = MutableStateFlow(getBluetoothState())
    val bluetoothState: StateFlow<BluetoothState> = _bluetoothState.asStateFlow()
    
    private val _discoveredDevices = MutableStateFlow<List<DiscoveredDevice>>(emptyList())
    val discoveredDevices: StateFlow<List<DiscoveredDevice>> = _discoveredDevices.asStateFlow()
    
    // MARK: - Initialization
    
    init {
        setupBluetooth()
        setupDeviceDiscoveryCallbacks()
    }
    
    private fun setupBluetooth() {
        advertiser = bluetoothAdapter?.bluetoothLeAdvertiser
        scanner = bluetoothAdapter?.bluetoothLeScanner
        updateBluetoothState()
    }
    
    private fun setupDeviceDiscoveryCallbacks() {
        deviceDiscovery.registerDeviceUpdateCallback { device ->
            handler.post {
                updateDiscoveredDevicesList()
            }
        }
    }
    
    // MARK: - Beacon Mode (Advertising)
    
    /**
     * Start advertising emergency beacon
     * @param emergencyStatus Current emergency status
     * @param batteryLevel Device battery level (0.0-1.0)
     */
    fun startAdvertising(emergencyStatus: EmergencyStatus, batteryLevel: Float) {
        if (!isBluetoothReady()) {
            println("BLE: Cannot start advertising - Bluetooth not ready")
            return
        }
        
        // Stop any existing advertising
        stopAdvertising()
        
        val advertiseSettings = AdvertiseSettings.Builder()
            .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY)
            .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_MEDIUM)
            .setConnectable(true)
            .setTimeout(0) // Advertise indefinitely
            .build()
        
        val advertiseData = createAdvertiseData(emergencyStatus, batteryLevel)
        
        advertisingCallback = object : AdvertiseCallback() {
            override fun onStartSuccess(settingsInEffect: AdvertiseSettings?) {
                _isAdvertising.value = true
                println("BLE: Started advertising emergency beacon")
            }
            
            override fun onStartFailure(errorCode: Int) {
                _isAdvertising.value = false
                println("BLE: Failed to start advertising: $errorCode")
            }
        }
        
        advertiser?.startAdvertising(advertiseSettings, advertiseData, advertisingCallback)
    }
    
    /**
     * Stop advertising beacon
     */
    fun stopAdvertising() {
        advertisingCallback?.let { callback ->
            advertiser?.stopAdvertising(callback)
        }
        advertisingCallback = null
        _isAdvertising.value = false
        println("BLE: Stopped advertising")
    }
    
    /**
     * Create BLE advertisement data
     */
    private fun createAdvertiseData(emergencyStatus: EmergencyStatus, batteryLevel: Float): AdvertiseData {
        // Create device capabilities
        val capabilities = DeviceCapabilities(
            wifiDirect = true,
            textComm = true,
            locationServices = true,
            medicalData = emergencyStatus != EmergencyStatus.NO_EMERGENCY
        )
        
        // Create service data with signature
        val serviceDataWithoutSig = byteArrayOf(
            emergencyStatus.value,
            (batteryLevel * 255).toInt().toByte(),
            capabilities.rawValue,
            0 // reserved
        )
        
        // Create signature (using current rotating UUID)
        val currentUUID = getCurrentRotatingUUID()
        val signatureInput = currentUUID.toByteArray() + serviceDataWithoutSig
        val signature = authManager.createAppSignature(signatureInput)
        
        // Complete service data
        val serviceData = serviceDataWithoutSig + signature
        
        return AdvertiseData.Builder()
            .setIncludeDeviceName(false)
            .setIncludeTxPowerLevel(true)
            .addServiceUuid(HADR_SERVICE_UUID)
            .addServiceData(HADR_SERVICE_UUID, serviceData)
            .build()
    }
    
    // MARK: - Search Mode (Scanning)
    
    /**
     * Start scanning for emergency beacons
     */
    fun startScanning() {
        if (!isBluetoothReady()) {
            println("BLE: Cannot start scanning - Bluetooth not ready")
            return
        }
        
        // Stop any existing scan
        stopScanning()
        
        val scanSettings = ScanSettings.Builder()
            .setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
            .setReportDelay(0) // Report immediately
            .build()
        
        val scanFilter = ScanFilter.Builder()
            .setServiceUuid(HADR_SERVICE_UUID)
            .build()
        
        scanCallback = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, result: ScanResult) {
                processScanResult(result)
            }
            
            override fun onBatchScanResults(results: MutableList<ScanResult>) {
                results.forEach { processScanResult(it) }
            }
            
            override fun onScanFailed(errorCode: Int) {
                _isScanning.value = false
                println("BLE: Scan failed with error: $errorCode")
            }
        }
        
        scanner?.startScan(listOf(scanFilter), scanSettings, scanCallback)
        _isScanning.value = true
        
        // Set scan timeout
        scheduleScanTimeout()
        
        println("BLE: Started scanning for emergency beacons")
    }
    
    /**
     * Stop scanning for beacons
     */
    fun stopScanning() {
        scanCallback?.let { callback ->
            scanner?.stopScan(callback)
        }
        scanCallback = null
        scanTimeoutRunnable?.let { handler.removeCallbacks(it) }
        scanTimeoutRunnable = null
        _isScanning.value = false
        println("BLE: Stopped scanning")
    }
    
    /**
     * Process scan result and add to device discovery
     */
    private fun processScanResult(result: ScanResult) {
        val device = result.device
        val rssi = result.rssi
        val scanRecord = result.scanRecord ?: return
        
        // Extract service data
        val serviceData = scanRecord.getServiceData(HADR_SERVICE_UUID) ?: return
        if (serviceData.size < 8) return
        
        // Parse service data
        val emergencyStatusByte = serviceData[0]
        val emergencyStatus = EmergencyStatus.fromByte(emergencyStatusByte) ?: return
        val batteryLevel = serviceData[1].toUByte().toByte()
        val capabilities = DeviceCapabilities(serviceData[2])
        val signature = serviceData.sliceArray(4..7)
        
        // Create device ID
        val deviceID = device.address
        
        // Get service UUID (rotating UUID)
        val serviceUUIDs = scanRecord.serviceUuids
        val rotatingUUID = serviceUUIDs?.find { it != HADR_SERVICE_UUID }?.uuid
            ?: UUID.fromString(HADR_SERVICE_UUID.toString())
        
        // Create BLE packet
        val packet = BLEPacket(
            serviceUUID = rotatingUUID,
            emergencyStatus = emergencyStatus,
            batteryLevel = batteryLevel.toUByte().toInt(),
            capabilities = capabilities,
            signature = signature,
            txPower = scanRecord.txPowerLevel.toByte()
        )
        
        // Validate packet signature
        if (!packet.validate(cryptoManager)) {
            println("BLE: Invalid signature from device $deviceID")
            return
        }
        
        // Add to device discovery
        deviceDiscovery.addOrUpdateDevice(deviceID, packet, rssi)
        
        println("BLE: Discovered device ${deviceID.take(8)} - Emergency: $emergencyStatus, RSSI: $rssi")
    }
    
    /**
     * Schedule scan timeout
     */
    private fun scheduleScanTimeout() {
        scanTimeoutRunnable = Runnable { stopScanning() }
        handler.postDelayed(scanTimeoutRunnable!!, SCAN_TIMEOUT_MS)
    }
    
    // MARK: - Device Discovery Management
    
    /**
     * Update the published discovered devices list
     */
    private fun updateDiscoveredDevicesList() {
        _discoveredDevices.value = deviceDiscovery.getDiscoveredDevices()
    }
    
    /**
     * Get devices filtered by emergency status
     */
    fun getEmergencyDevices(): List<DiscoveredDevice> {
        return deviceDiscovery.getDevicesByEmergencyStatus(EmergencyStatus.CRITICAL) +
               deviceDiscovery.getDevicesByEmergencyStatus(EmergencyStatus.HIGH_PRIORITY) +
               deviceDiscovery.getDevicesByEmergencyStatus(EmergencyStatus.LOW_PRIORITY)
    }
    
    /**
     * Connect to discovered device for P2P communication
     */
    fun connectToDevice(device: DiscoveredDevice) {
        println("BLE: Connection to device ${device.deviceID} requested")
        // TODO: Initiate P2P connection setup when P2P layer is implemented
    }
    
    // MARK: - Power Management
    
    /**
     * Adjust advertising settings based on battery level
     */
    fun adjustPowerSettings(batteryLevel: Float) {
        val mode = when {
            batteryLevel > 0.8f -> AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY
            batteryLevel > 0.6f -> AdvertiseSettings.ADVERTISE_MODE_BALANCED
            batteryLevel > 0.4f -> AdvertiseSettings.ADVERTISE_MODE_LOW_POWER
            else -> AdvertiseSettings.ADVERTISE_MODE_LOW_POWER
        }
        
        val txPower = when {
            batteryLevel > 0.8f -> AdvertiseSettings.ADVERTISE_TX_POWER_HIGH
            batteryLevel > 0.6f -> AdvertiseSettings.ADVERTISE_TX_POWER_MEDIUM
            batteryLevel > 0.4f -> AdvertiseSettings.ADVERTISE_TX_POWER_LOW
            else -> AdvertiseSettings.ADVERTISE_TX_POWER_ULTRA_LOW
        }
        
        println("BLE: Adjusted power settings for battery level $batteryLevel")
    }
    
    // MARK: - Bluetooth State Management
    
    private fun isBluetoothReady(): Boolean {
        return bluetoothAdapter?.isEnabled == true && 
               context.packageManager.hasSystemFeature(PackageManager.FEATURE_BLUETOOTH_LE)
    }
    
    private fun getBluetoothState(): BluetoothState {
        return when {
            bluetoothAdapter == null -> BluetoothState.UNSUPPORTED
            !bluetoothAdapter.isEnabled -> BluetoothState.DISABLED
            !context.packageManager.hasSystemFeature(PackageManager.FEATURE_BLUETOOTH_LE) -> BluetoothState.UNSUPPORTED
            else -> BluetoothState.ENABLED
        }
    }
    
    private fun updateBluetoothState() {
        _bluetoothState.value = getBluetoothState()
    }
    
    // MARK: - Utility Methods
    
    /**
     * Get current rotating UUID (placeholder - should integrate with PrivacyManager)
     */
    private fun getCurrentRotatingUUID(): UUID {
        // TODO: Integrate with PrivacyManager when available
        return UUID.randomUUID()
    }
    
    /**
     * Get current BLE status
     */
    fun getBLEStatus(): BLEStatus {
        return BLEStatus(
            bluetoothState = _bluetoothState.value,
            isAdvertising = _isAdvertising.value,
            isScanning = _isScanning.value,
            discoveredDeviceCount = _discoveredDevices.value.size,
            emergencyDeviceCount = getEmergencyDevices().size
        )
    }
    
    /**
     * Clean up resources
     */
    fun cleanup() {
        stopAdvertising()
        stopScanning()
        deviceDiscovery.clearAllDevices()
    }
}

// MARK: - Supporting Types

/**
 * Bluetooth state enumeration
 */
enum class BluetoothState {
    ENABLED,
    DISABLED,
    UNSUPPORTED
}

/**
 * Emergency status enumeration
 */
enum class EmergencyStatus(val value: Byte) {
    NO_EMERGENCY(0x00),
    LOW_PRIORITY(0x40),
    HIGH_PRIORITY(0x80.toByte()),
    CRITICAL(0xC0.toByte());
    
    companion object {
        fun fromByte(value: Byte): EmergencyStatus? {
            return values().find { it.value == value }
        }
    }
}

/**
 * Device capabilities bitfield
 */
data class DeviceCapabilities(val rawValue: Byte) {
    
    constructor(
        wifiDirect: Boolean = false,
        multipeerConnectivity: Boolean = false,
        extendedRange: Boolean = false,
        audioComm: Boolean = false,
        textComm: Boolean = true,
        locationServices: Boolean = false,
        medicalData: Boolean = false
    ) : this(
        (if (wifiDirect) 0x80 else 0) or
        (if (multipeerConnectivity) 0x40 else 0) or
        (if (extendedRange) 0x20 else 0) or
        (if (audioComm) 0x10 else 0) or
        (if (textComm) 0x08 else 0) or
        (if (locationServices) 0x04 else 0) or
        (if (medicalData) 0x02 else 0)
    ).toByte()
    
    val supportsWifiDirect: Boolean get() = (rawValue.toInt() and 0x80) != 0
    val supportsMultipeerConnectivity: Boolean get() = (rawValue.toInt() and 0x40) != 0
    val supportsExtendedRange: Boolean get() = (rawValue.toInt() and 0x20) != 0
    val supportsAudioCommunication: Boolean get() = (rawValue.toInt() and 0x10) != 0
    val supportsTextCommunication: Boolean get() = (rawValue.toInt() and 0x08) != 0
    val supportsLocationServices: Boolean get() = (rawValue.toInt() and 0x04) != 0
    val supportsMedicalData: Boolean get() = (rawValue.toInt() and 0x02) != 0
}

/**
 * BLE status information
 */
data class BLEStatus(
    val bluetoothState: BluetoothState,
    val isAdvertising: Boolean,
    val isScanning: Boolean,
    val discoveredDeviceCount: Int,
    val emergencyDeviceCount: Int
) {
    val isReady: Boolean get() = bluetoothState == BluetoothState.ENABLED
    
    val statusDescription: String get() = when (bluetoothState) {
        BluetoothState.ENABLED -> "Ready"
        BluetoothState.DISABLED -> "Bluetooth Disabled"
        BluetoothState.UNSUPPORTED -> "BLE Not Supported"
    }
}

// MARK: - Extensions

/**
 * Convert UUID to byte array
 */
private fun UUID.toByteArray(): ByteArray {
    val buffer = java.nio.ByteBuffer.allocate(16)
    buffer.putLong(mostSignificantBits)
    buffer.putLong(leastSignificantBits)
    return buffer.array()
}
