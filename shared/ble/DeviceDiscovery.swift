import Foundation

/// Device discovery and management for HADR Beacon App
/// Handles discovered device ranking, filtering, and proximity calculations
class DeviceDiscovery {
    
    // MARK: - Constants
    
    private static let rssiUpdateInterval: TimeInterval = 1.0 // 1 second
    private static let deviceTimeoutInterval: TimeInterval = 30.0 // 30 seconds
    private static let maxDiscoveredDevices = 50 // Memory management
    private static let proximityUpdateThreshold = 5 // dBm change to trigger update
    
    // MARK: - Properties
    
    private var discoveredDevices: [String: DiscoveredDevice] = [:]
    private var deviceUpdateCallbacks: [(DiscoveredDevice) -> Void] = []
    private var cleanupTimer: Timer?
    
    // MARK: - Initialization
    
    init() {
        startCleanupTimer()
    }
    
    deinit {
        cleanupTimer?.invalidate()
    }
    
    // MARK: - Device Discovery
    
    /// Add or update discovered device
    /// - Parameters:
    ///   - deviceID: Unique device identifier
    ///   - packet: BLE packet data
    ///   - rssi: Signal strength indicator
    ///   - timestamp: Discovery timestamp
    func addOrUpdateDevice(deviceID: String, packet: BLEPacket, rssi: Int, timestamp: Date = Date()) {
        let proximity = calculateProximity(rssi: rssi)
        
        if let existingDevice = discoveredDevices[deviceID] {
            // Update existing device
            let updatedDevice = DiscoveredDevice(
                deviceID: deviceID,
                packet: packet,
                rssi: rssi,
                proximity: proximity,
                firstSeen: existingDevice.firstSeen,
                lastSeen: timestamp,
                updateCount: existingDevice.updateCount + 1
            )
            
            discoveredDevices[deviceID] = updatedDevice
            
            // Notify callbacks if significant change
            if shouldNotifyUpdate(old: existingDevice, new: updatedDevice) {
                notifyDeviceUpdate(updatedDevice)
            }
        } else {
            // New device discovered
            let newDevice = DiscoveredDevice(
                deviceID: deviceID,
                packet: packet,
                rssi: rssi,
                proximity: proximity,
                firstSeen: timestamp,
                lastSeen: timestamp,
                updateCount: 1
            )
            
            discoveredDevices[deviceID] = newDevice
            notifyDeviceUpdate(newDevice)
            
            // Manage memory by removing oldest devices if needed
            if discoveredDevices.count > Self.maxDiscoveredDevices {
                removeOldestDevice()
            }
        }
    }
    
    /// Get all discovered devices sorted by priority
    /// - Returns: Array of devices sorted by emergency priority and proximity
    func getDiscoveredDevices() -> [DiscoveredDevice] {
        let activeDevices = discoveredDevices.values.filter { device in
            Date().timeIntervalSince(device.lastSeen) < Self.deviceTimeoutInterval
        }
        
        return activeDevices.sorted { device1, device2 in
            // Primary sort: Emergency priority
            if device1.packet.serviceData.emergencyStatus != device2.packet.serviceData.emergencyStatus {
                return device1.packet.serviceData.emergencyStatus.rawValue > device2.packet.serviceData.emergencyStatus.rawValue
            }
            
            // Secondary sort: Proximity (closer devices first)
            return device1.proximity.distanceMeters < device2.proximity.distanceMeters
        }
    }
    
    /// Get devices filtered by emergency status
    /// - Parameter status: Emergency status to filter by
    /// - Returns: Devices matching the emergency status
    func getDevicesByEmergencyStatus(_ status: EmergencyStatus) -> [DiscoveredDevice] {
        return getDiscoveredDevices().filter { device in
            device.packet.serviceData.emergencyStatus == status
        }
    }
    
    /// Get devices within specified proximity
    /// - Parameter maxDistance: Maximum distance in meters
    /// - Returns: Devices within the specified distance
    func getDevicesWithinProximity(_ maxDistance: Double) -> [DiscoveredDevice] {
        return getDiscoveredDevices().filter { device in
            device.proximity.distanceMeters <= maxDistance
        }
    }
    
    // MARK: - Proximity Calculation
    
    /// Calculate proximity from RSSI value
    /// - Parameter rssi: Received Signal Strength Indicator
    /// - Returns: Proximity information with distance estimate
    private func calculateProximity(rssi: Int) -> DeviceProximity {
        // RSSI to distance calculation (approximate)
        // Formula: Distance = 10^((TX_Power - RSSI) / (10 * N))
        // Where TX_Power = 0 dBm (assumed), N = 2 (free space path loss)
        
        let txPower = 0.0 // Assumed transmission power
        let pathLossExponent = 2.0 // Free space
        
        let distance = pow(10.0, (txPower - Double(rssi)) / (10.0 * pathLossExponent))
        
        let category: ProximityCategory
        if distance <= 1.0 {
            category = .immediate
        } else if distance <= 5.0 {
            category = .near
        } else if distance <= 15.0 {
            category = .medium
        } else {
            category = .far
        }
        
        return DeviceProximity(
            rssi: rssi,
            distanceMeters: distance,
            category: category,
            accuracy: calculateAccuracy(rssi: rssi)
        )
    }
    
    /// Calculate distance accuracy based on RSSI
    /// - Parameter rssi: Signal strength
    /// - Returns: Accuracy percentage (0.0 to 1.0)
    private func calculateAccuracy(rssi: Int) -> Double {
        // Higher RSSI = better accuracy
        // RSSI typically ranges from -30 (very close) to -100 (far)
        let normalizedRSSI = max(-100, min(-30, rssi))
        let accuracy = Double(normalizedRSSI + 100) / 70.0 // Normalize to 0-1
        return max(0.1, accuracy) // Minimum 10% accuracy
    }
    
    // MARK: - Device Management
    
    /// Remove device from discovery list
    /// - Parameter deviceID: Device to remove
    func removeDevice(_ deviceID: String) {
        discoveredDevices.removeValue(forKey: deviceID)
    }
    
    /// Clear all discovered devices
    func clearAllDevices() {
        discoveredDevices.removeAll()
    }
    
    /// Remove oldest device to manage memory
    private func removeOldestDevice() {
        guard let oldestDevice = discoveredDevices.values.min(by: { $0.firstSeen < $1.firstSeen }) else {
            return
        }
        discoveredDevices.removeValue(forKey: oldestDevice.deviceID)
    }
    
    /// Start cleanup timer to remove stale devices
    private func startCleanupTimer() {
        cleanupTimer = Timer.scheduledTimer(withTimeInterval: Self.deviceTimeoutInterval / 2, repeats: true) { [weak self] _ in
            self?.cleanupStaleDevices()
        }
    }
    
    /// Remove devices that haven't been seen recently
    private func cleanupStaleDevices() {
        let now = Date()
        let staleDevices = discoveredDevices.filter { _, device in
            now.timeIntervalSince(device.lastSeen) > Self.deviceTimeoutInterval
        }
        
        for (deviceID, _) in staleDevices {
            discoveredDevices.removeValue(forKey: deviceID)
        }
    }
    
    // MARK: - Callbacks and Notifications
    
    /// Register callback for device updates
    /// - Parameter callback: Callback function to call on device updates
    func registerDeviceUpdateCallback(_ callback: @escaping (DiscoveredDevice) -> Void) {
        deviceUpdateCallbacks.append(callback)
    }
    
    /// Notify all callbacks of device update
    /// - Parameter device: Updated device
    private func notifyDeviceUpdate(_ device: DiscoveredDevice) {
        for callback in deviceUpdateCallbacks {
            callback(device)
        }
    }
    
    /// Determine if update should trigger notification
    /// - Parameters:
    ///   - old: Previous device state
    ///   - new: New device state
    /// - Returns: True if update is significant enough to notify
    private func shouldNotifyUpdate(old: DiscoveredDevice, new: DiscoveredDevice) -> Bool {
        // Notify on emergency status change
        if old.packet.serviceData.emergencyStatus != new.packet.serviceData.emergencyStatus {
            return true
        }
        
        // Notify on significant RSSI change
        if abs(old.rssi - new.rssi) >= Self.proximityUpdateThreshold {
            return true
        }
        
        // Notify on battery level change
        if old.packet.serviceData.batteryLevel != new.packet.serviceData.batteryLevel {
            return true
        }
        
        return false
    }
    
    // MARK: - Statistics
    
    /// Get discovery statistics
    /// - Returns: Current discovery statistics
    func getDiscoveryStats() -> DiscoveryStats {
        let devices = Array(discoveredDevices.values)
        let emergencyDevices = devices.filter { $0.packet.serviceData.emergencyStatus != .noEmergency }
        
        return DiscoveryStats(
            totalDevices: devices.count,
            emergencyDevices: emergencyDevices.count,
            averageRSSI: devices.isEmpty ? 0 : devices.map { $0.rssi }.reduce(0, +) / devices.count,
            oldestDevice: devices.min(by: { $0.firstSeen < $1.firstSeen })?.firstSeen,
            newestDevice: devices.max(by: { $0.firstSeen < $1.firstSeen })?.firstSeen
        )
    }
}

// MARK: - Supporting Types

/// Discovered device information
struct DiscoveredDevice {
    let deviceID: String
    let packet: BLEPacket
    let rssi: Int
    let proximity: DeviceProximity
    let firstSeen: Date
    let lastSeen: Date
    let updateCount: Int
    
    /// Check if device is in emergency state
    var isEmergency: Bool {
        return packet.serviceData.emergencyStatus != .noEmergency
    }
    
    /// Get device age since first discovery
    var age: TimeInterval {
        return Date().timeIntervalSince(firstSeen)
    }
    
    /// Get time since last update
    var timeSinceLastSeen: TimeInterval {
        return Date().timeIntervalSince(lastSeen)
    }
}

/// Device proximity information
struct DeviceProximity {
    let rssi: Int
    let distanceMeters: Double
    let category: ProximityCategory
    let accuracy: Double // 0.0 to 1.0
    
    /// Get human-readable distance description
    var description: String {
        switch category {
        case .immediate:
            return "Very Close (<1m)"
        case .near:
            return "Near (1-5m)"
        case .medium:
            return "Medium (5-15m)"
        case .far:
            return "Far (>15m)"
        }
    }
}

/// Proximity categories
enum ProximityCategory: String, CaseIterable {
    case immediate = "immediate"
    case near = "near"
    case medium = "medium"
    case far = "far"
    
    var priority: Int {
        switch self {
        case .immediate: return 4
        case .near: return 3
        case .medium: return 2
        case .far: return 1
        }
    }
}

/// Discovery statistics
struct DiscoveryStats {
    let totalDevices: Int
    let emergencyDevices: Int
    let averageRSSI: Int
    let oldestDevice: Date?
    let newestDevice: Date?
    
    var emergencyRatio: Double {
        return totalDevices > 0 ? Double(emergencyDevices) / Double(totalDevices) : 0.0
    }
}
