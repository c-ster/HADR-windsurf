package com.hadr.beacon.ble

import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.*
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.*

/**
 * Device discovery and management for HADR Beacon App
 * Handles discovered device ranking, filtering, and proximity calculations
 */
class DeviceDiscovery {
    
    companion object {
        private const val RSSI_UPDATE_INTERVAL_MS = 1000L // 1 second
        private const val DEVICE_TIMEOUT_MS = 30000L // 30 seconds
        private const val MAX_DISCOVERED_DEVICES = 50
        private const val PROXIMITY_UPDATE_THRESHOLD = 5 // dBm change to trigger update
    }
    
    // MARK: - Properties
    
    private val discoveredDevices = ConcurrentHashMap<String, DiscoveredDevice>()
    private val deviceUpdateCallbacks = mutableListOf<(DiscoveredDevice) -> Unit>()
    private val cleanupScope = CoroutineScope(Dispatchers.Default + SupervisorJob())
    
    private val _discoveredDevicesList = MutableStateFlow<List<DiscoveredDevice>>(emptyList())
    val discoveredDevicesList: StateFlow<List<DiscoveredDevice>> = _discoveredDevicesList.asStateFlow()
    
    init {
        startCleanupTimer()
    }
    
    // MARK: - Device Discovery
    
    /**
     * Add or update discovered device
     */
    fun addOrUpdateDevice(
        deviceID: String,
        packet: BLEPacket,
        rssi: Int,
        timestamp: Long = System.currentTimeMillis()
    ) {
        val proximity = calculateProximity(rssi)
        
        val existingDevice = discoveredDevices[deviceID]
        
        val updatedDevice = if (existingDevice != null) {
            // Update existing device
            DiscoveredDevice(
                deviceID = deviceID,
                packet = packet,
                rssi = rssi,
                proximity = proximity,
                firstSeen = existingDevice.firstSeen,
                lastSeen = timestamp,
                updateCount = existingDevice.updateCount + 1
            )
        } else {
            // New device discovered
            DiscoveredDevice(
                deviceID = deviceID,
                packet = packet,
                rssi = rssi,
                proximity = proximity,
                firstSeen = timestamp,
                lastSeen = timestamp,
                updateCount = 1
            )
        }
        
        discoveredDevices[deviceID] = updatedDevice
        
        // Notify callbacks if significant change or new device
        if (existingDevice == null || shouldNotifyUpdate(existingDevice, updatedDevice)) {
            notifyDeviceUpdate(updatedDevice)
        }
        
        // Update published list
        updateDiscoveredDevicesList()
        
        // Manage memory by removing oldest devices if needed
        if (discoveredDevices.size > MAX_DISCOVERED_DEVICES) {
            removeOldestDevice()
        }
    }
    
    /**
     * Get all discovered devices sorted by priority
     */
    fun getDiscoveredDevices(): List<DiscoveredDevice> {
        val currentTime = System.currentTimeMillis()
        val activeDevices = discoveredDevices.values.filter { device ->
            currentTime - device.lastSeen < DEVICE_TIMEOUT_MS
        }
        
        return activeDevices.sortedWith { device1, device2 ->
            // Primary sort: Emergency priority
            val priority1 = device1.packet.emergencyStatus.priority
            val priority2 = device2.packet.emergencyStatus.priority
            
            if (priority1 != priority2) {
                priority2.compareTo(priority1) // Higher priority first
            } else {
                // Secondary sort: Proximity (closer devices first)
                device1.proximity.distanceMeters.compareTo(device2.proximity.distanceMeters)
            }
        }
    }
    
    /**
     * Get devices filtered by emergency status
     */
    fun getDevicesByEmergencyStatus(status: EmergencyStatus): List<DiscoveredDevice> {
        return getDiscoveredDevices().filter { device ->
            device.packet.emergencyStatus == status
        }
    }
    
    /**
     * Get devices within specified proximity
     */
    fun getDevicesWithinProximity(maxDistance: Double): List<DiscoveredDevice> {
        return getDiscoveredDevices().filter { device ->
            device.proximity.distanceMeters <= maxDistance
        }
    }
    
    // MARK: - Proximity Calculation
    
    /**
     * Calculate proximity from RSSI value
     */
    private fun calculateProximity(rssi: Int): DeviceProximity {
        // RSSI to distance calculation (approximate)
        // Formula: Distance = 10^((TX_Power - RSSI) / (10 * N))
        // Where TX_Power = 0 dBm (assumed), N = 2 (free space path loss)
        
        val txPower = 0.0 // Assumed transmission power
        val pathLossExponent = 2.0 // Free space
        
        val distance = 10.0.pow((txPower - rssi) / (10.0 * pathLossExponent))
        
        val category = when {
            distance <= 1.0 -> ProximityCategory.IMMEDIATE
            distance <= 5.0 -> ProximityCategory.NEAR
            distance <= 15.0 -> ProximityCategory.MEDIUM
            else -> ProximityCategory.FAR
        }
        
        return DeviceProximity(
            rssi = rssi,
            distanceMeters = distance,
            category = category,
            accuracy = calculateAccuracy(rssi)
        )
    }
    
    /**
     * Calculate distance accuracy based on RSSI
     */
    private fun calculateAccuracy(rssi: Int): Double {
        // Higher RSSI = better accuracy
        // RSSI typically ranges from -30 (very close) to -100 (far)
        val normalizedRSSI = rssi.coerceIn(-100, -30)
        val accuracy = (normalizedRSSI + 100).toDouble() / 70.0 // Normalize to 0-1
        return accuracy.coerceAtLeast(0.1) // Minimum 10% accuracy
    }
    
    // MARK: - Device Management
    
    /**
     * Remove device from discovery list
     */
    fun removeDevice(deviceID: String) {
        discoveredDevices.remove(deviceID)
        updateDiscoveredDevicesList()
    }
    
    /**
     * Clear all discovered devices
     */
    fun clearAllDevices() {
        discoveredDevices.clear()
        updateDiscoveredDevicesList()
    }
    
    /**
     * Remove oldest device to manage memory
     */
    private fun removeOldestDevice() {
        val oldestDevice = discoveredDevices.values.minByOrNull { it.firstSeen }
        oldestDevice?.let { device ->
            discoveredDevices.remove(device.deviceID)
        }
    }
    
    /**
     * Start cleanup timer to remove stale devices
     */
    private fun startCleanupTimer() {
        cleanupScope.launch {
            while (isActive) {
                delay(DEVICE_TIMEOUT_MS / 2)
                cleanupStaleDevices()
            }
        }
    }
    
    /**
     * Remove devices that haven't been seen recently
     */
    private fun cleanupStaleDevices() {
        val currentTime = System.currentTimeMillis()
        val staleDevices = discoveredDevices.filter { (_, device) ->
            currentTime - device.lastSeen > DEVICE_TIMEOUT_MS
        }
        
        staleDevices.forEach { (deviceID, _) ->
            discoveredDevices.remove(deviceID)
        }
        
        if (staleDevices.isNotEmpty()) {
            updateDiscoveredDevicesList()
        }
    }
    
    // MARK: - Callbacks and Notifications
    
    /**
     * Register callback for device updates
     */
    fun registerDeviceUpdateCallback(callback: (DiscoveredDevice) -> Unit) {
        deviceUpdateCallbacks.add(callback)
    }
    
    /**
     * Notify all callbacks of device update
     */
    private fun notifyDeviceUpdate(device: DiscoveredDevice) {
        deviceUpdateCallbacks.forEach { callback ->
            try {
                callback(device)
            } catch (e: Exception) {
                println("Error in device update callback: ${e.message}")
            }
        }
    }
    
    /**
     * Update the published discovered devices list
     */
    private fun updateDiscoveredDevicesList() {
        _discoveredDevicesList.value = getDiscoveredDevices()
    }
    
    /**
     * Determine if update should trigger notification
     */
    private fun shouldNotifyUpdate(old: DiscoveredDevice, new: DiscoveredDevice): Boolean {
        // Notify on emergency status change
        if (old.packet.emergencyStatus != new.packet.emergencyStatus) {
            return true
        }
        
        // Notify on significant RSSI change
        if (abs(old.rssi - new.rssi) >= PROXIMITY_UPDATE_THRESHOLD) {
            return true
        }
        
        // Notify on battery level change
        if (old.packet.batteryLevel != new.packet.batteryLevel) {
            return true
        }
        
        return false
    }
    
    // MARK: - Statistics
    
    /**
     * Get discovery statistics
     */
    fun getDiscoveryStats(): DiscoveryStats {
        val devices = discoveredDevices.values.toList()
        val emergencyDevices = devices.filter { it.packet.emergencyStatus != EmergencyStatus.NO_EMERGENCY }
        
        return DiscoveryStats(
            totalDevices = devices.size,
            emergencyDevices = emergencyDevices.size,
            averageRSSI = if (devices.isEmpty()) 0 else devices.map { it.rssi }.average().toInt(),
            oldestDevice = devices.minByOrNull { it.firstSeen }?.firstSeen,
            newestDevice = devices.maxByOrNull { it.firstSeen }?.firstSeen
        )
    }
    
    /**
     * Clean up resources
     */
    fun cleanup() {
        cleanupScope.cancel()
        discoveredDevices.clear()
        deviceUpdateCallbacks.clear()
    }
}

// MARK: - Supporting Types

/**
 * Discovered device information
 */
data class DiscoveredDevice(
    val deviceID: String,
    val packet: BLEPacket,
    val rssi: Int,
    val proximity: DeviceProximity,
    val firstSeen: Long,
    val lastSeen: Long,
    val updateCount: Int
) {
    /**
     * Check if device is in emergency state
     */
    val isEmergency: Boolean
        get() = packet.emergencyStatus != EmergencyStatus.NO_EMERGENCY
    
    /**
     * Get device age since first discovery
     */
    val age: Long
        get() = System.currentTimeMillis() - firstSeen
    
    /**
     * Get time since last update
     */
    val timeSinceLastSeen: Long
        get() = System.currentTimeMillis() - lastSeen
}

/**
 * Device proximity information
 */
data class DeviceProximity(
    val rssi: Int,
    val distanceMeters: Double,
    val category: ProximityCategory,
    val accuracy: Double // 0.0 to 1.0
) {
    /**
     * Get human-readable distance description
     */
    val description: String
        get() = when (category) {
            ProximityCategory.IMMEDIATE -> "Very Close (<1m)"
            ProximityCategory.NEAR -> "Near (1-5m)"
            ProximityCategory.MEDIUM -> "Medium (5-15m)"
            ProximityCategory.FAR -> "Far (>15m)"
        }
}

/**
 * Proximity categories
 */
enum class ProximityCategory(val priority: Int) {
    IMMEDIATE(4),
    NEAR(3),
    MEDIUM(2),
    FAR(1)
}

/**
 * Emergency status with priority
 */
enum class EmergencyStatus(val value: Byte, val priority: Int) {
    NO_EMERGENCY(0x00, 0),
    LOW_PRIORITY(0x40, 1),
    HIGH_PRIORITY(0x80.toByte(), 2),
    CRITICAL(0xC0.toByte(), 3);
    
    companion object {
        fun fromByte(value: Byte): EmergencyStatus? {
            return values().find { it.value == value }
        }
    }
}

/**
 * Discovery statistics
 */
data class DiscoveryStats(
    val totalDevices: Int,
    val emergencyDevices: Int,
    val averageRSSI: Int,
    val oldestDevice: Long?,
    val newestDevice: Long?
) {
    val emergencyRatio: Double
        get() = if (totalDevices > 0) emergencyDevices.toDouble() / totalDevices else 0.0
}
