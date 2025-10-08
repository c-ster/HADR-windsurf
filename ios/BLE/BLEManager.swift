import Foundation
import CoreBluetooth
import Combine

/// iOS BLE Manager using CoreBluetooth for HADR Beacon App
/// Handles both peripheral (beacon) and central (search) modes
class BLEManager: NSObject, ObservableObject {
    
    // MARK: - Constants
    
    private static let hadrServiceUUID = CBUUID(string: "550E8400-E29B-41D4-A716-446655440000")
    private static let advertisementInterval: TimeInterval = 1.0 // Default 1 second
    private static let scanTimeout: TimeInterval = 30.0 // 30 seconds
    
    // MARK: - Properties
    
    @Published var isAdvertising = false
    @Published var isScanning = false
    @Published var bluetoothState: CBManagerState = .unknown
    @Published var discoveredDevices: [DiscoveredDevice] = []
    
    private var centralManager: CBCentralManager?
    private var peripheralManager: CBPeripheralManager?
    private var deviceDiscovery: DeviceDiscovery
    private var cryptoManager: CryptoManager
    private var privacyManager: PrivacyManager
    private var authManager: AuthenticationManager
    
    private var currentAdvertisementData: [String: Any]?
    private var advertisingTimer: Timer?
    private var scanningTimer: Timer?
    
    // MARK: - Initialization
    
    init(cryptoManager: CryptoManager, privacyManager: PrivacyManager, authManager: AuthenticationManager) {
        self.cryptoManager = cryptoManager
        self.privacyManager = privacyManager
        self.authManager = authManager
        self.deviceDiscovery = DeviceDiscovery()
        
        super.init()
        
        setupBluetooth()
        setupDeviceDiscoveryCallbacks()
    }
    
    deinit {
        stopAdvertising()
        stopScanning()
        advertisingTimer?.invalidate()
        scanningTimer?.invalidate()
    }
    
    // MARK: - Bluetooth Setup
    
    private func setupBluetooth() {
        // Initialize managers on main queue for UI updates
        centralManager = CBCentralManager(delegate: self, queue: DispatchQueue.main)
        peripheralManager = CBPeripheralManager(delegate: self, queue: DispatchQueue.main)
    }
    
    private func setupDeviceDiscoveryCallbacks() {
        deviceDiscovery.registerDeviceUpdateCallback { [weak self] device in
            DispatchQueue.main.async {
                self?.updateDiscoveredDevicesList()
            }
        }
    }
    
    // MARK: - Beacon Mode (Advertising)
    
    /// Start advertising emergency beacon
    /// - Parameters:
    ///   - emergencyStatus: Current emergency status
    ///   - batteryLevel: Device battery level (0.0-1.0)
    func startAdvertising(emergencyStatus: EmergencyStatus, batteryLevel: Float) {
        guard let peripheralManager = peripheralManager,
              peripheralManager.state == .poweredOn else {
            print("BLE: Cannot start advertising - Bluetooth not ready")
            return
        }
        
        // Stop any existing advertising
        stopAdvertising()
        
        // Create advertisement packet
        let advertisementData = createAdvertisementData(
            emergencyStatus: emergencyStatus,
            batteryLevel: batteryLevel
        )
        
        // Start advertising
        peripheralManager.startAdvertising(advertisementData)
        currentAdvertisementData = advertisementData
        isAdvertising = true
        
        print("BLE: Started advertising emergency beacon")
        
        // Schedule periodic updates for UUID rotation
        scheduleAdvertisementUpdates()
    }
    
    /// Stop advertising beacon
    func stopAdvertising() {
        peripheralManager?.stopAdvertising()
        advertisingTimer?.invalidate()
        advertisingTimer = nil
        currentAdvertisementData = nil
        isAdvertising = false
        
        print("BLE: Stopped advertising")
    }
    
    /// Create BLE advertisement data
    private func createAdvertisementData(emergencyStatus: EmergencyStatus, batteryLevel: Float) -> [String: Any] {
        // Get current rotating UUID
        let serviceUUID = privacyManager.getCurrentUUID()
        
        // Create device capabilities
        let capabilities = DeviceCapabilities(
            multipeerConnectivity: true,
            textComm: true,
            locationServices: true,
            medicalData: emergencyStatus != .noEmergency
        )
        
        // Create service data with signature
        let serviceDataWithoutSig = Data([
            emergencyStatus.rawValue,
            UInt8(batteryLevel * 255),
            capabilities.rawValue,
            0 // reserved
        ])
        
        // Create signature
        var signatureInput = serviceUUID.data
        signatureInput.append(serviceDataWithoutSig)
        let signature = authManager.createAppSignature(for: signatureInput)
        
        // Complete service data
        var serviceData = serviceDataWithoutSig
        serviceData.append(signature)
        
        return [
            CBAdvertisementDataServiceUUIDsKey: [Self.hadrServiceUUID],
            CBAdvertisementDataServiceDataKey: [Self.hadrServiceUUID: serviceData],
            CBAdvertisementDataLocalNameKey: "HADR-Beacon"
        ]
    }
    
    /// Schedule periodic advertisement updates for UUID rotation
    private func scheduleAdvertisementUpdates() {
        advertisingTimer = Timer.scheduledTimer(withTimeInterval: 60.0, repeats: true) { [weak self] _ in
            self?.updateAdvertisement()
        }
    }
    
    /// Update advertisement with new UUID if needed
    private func updateAdvertisement() {
        guard isAdvertising,
              let currentData = currentAdvertisementData,
              let emergencyStatusByte = (currentData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data])?[Self.hadrServiceUUID]?.first else {
            return
        }
        
        let emergencyStatus = EmergencyStatus(rawValue: emergencyStatusByte) ?? .noEmergency
        let batteryLevel = UIDevice.current.batteryLevel
        
        // Restart advertising with updated data
        startAdvertising(emergencyStatus: emergencyStatus, batteryLevel: batteryLevel)
    }
    
    // MARK: - Search Mode (Scanning)
    
    /// Start scanning for emergency beacons
    func startScanning() {
        guard let centralManager = centralManager,
              centralManager.state == .poweredOn else {
            print("BLE: Cannot start scanning - Bluetooth not ready")
            return
        }
        
        // Stop any existing scan
        stopScanning()
        
        // Configure scan options
        let scanOptions: [String: Any] = [
            CBCentralManagerScanOptionAllowDuplicatesKey: true // Get RSSI updates
        ]
        
        // Start scanning for HADR service
        centralManager.scanForPeripherals(
            withServices: [Self.hadrServiceUUID],
            options: scanOptions
        )
        
        isScanning = true
        print("BLE: Started scanning for emergency beacons")
        
        // Set scan timeout
        scheduleScanTimeout()
    }
    
    /// Stop scanning for beacons
    func stopScanning() {
        centralManager?.stopScan()
        scanningTimer?.invalidate()
        scanningTimer = nil
        isScanning = false
        
        print("BLE: Stopped scanning")
    }
    
    /// Schedule scan timeout
    private func scheduleScanTimeout() {
        scanningTimer = Timer.scheduledTimer(withTimeInterval: Self.scanTimeout, repeats: false) { [weak self] _ in
            self?.stopScanning()
        }
    }
    
    // MARK: - Device Discovery Management
    
    /// Update the published discovered devices list
    private func updateDiscoveredDevicesList() {
        discoveredDevices = deviceDiscovery.getDiscoveredDevices()
    }
    
    /// Get devices filtered by emergency status
    /// - Parameter status: Emergency status to filter by
    /// - Returns: Filtered devices
    func getEmergencyDevices() -> [DiscoveredDevice] {
        return deviceDiscovery.getDevicesByEmergencyStatus(.critical) +
               deviceDiscovery.getDevicesByEmergencyStatus(.highPriority) +
               deviceDiscovery.getDevicesByEmergencyStatus(.lowPriority)
    }
    
    /// Connect to discovered device for P2P communication
    /// - Parameter device: Device to connect to
    func connectToDevice(_ device: DiscoveredDevice) {
        // This will be implemented when P2P layer is added
        print("BLE: Connection to device \(device.deviceID) requested")
        // TODO: Initiate P2P connection setup
    }
    
    // MARK: - Power Management
    
    /// Adjust advertising interval based on battery level
    /// - Parameter batteryLevel: Current battery level (0.0-1.0)
    func adjustPowerSettings(batteryLevel: Float) {
        var interval: TimeInterval
        
        switch batteryLevel {
        case 0.8...1.0:
            interval = 0.5 // 500ms - high frequency
        case 0.6..<0.8:
            interval = 1.0 // 1s - normal
        case 0.4..<0.6:
            interval = 2.0 // 2s - reduced
        case 0.2..<0.4:
            interval = 5.0 // 5s - low power
        default:
            interval = 10.0 // 10s - critical battery
        }
        
        // Apply power optimization through privacy manager
        let optimizedInterval = privacyManager.addTimingJitter(to: interval)
        
        print("BLE: Adjusted advertising interval to \(optimizedInterval)s for battery level \(batteryLevel)")
    }
    
    // MARK: - Utility Methods
    
    /// Get current BLE status
    /// - Returns: BLE status information
    func getBLEStatus() -> BLEStatus {
        return BLEStatus(
            bluetoothState: bluetoothState,
            isAdvertising: isAdvertising,
            isScanning: isScanning,
            discoveredDeviceCount: discoveredDevices.count,
            emergencyDeviceCount: getEmergencyDevices().count
        )
    }
}

// MARK: - CBCentralManagerDelegate

extension BLEManager: CBCentralManagerDelegate {
    
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        bluetoothState = central.state
        
        switch central.state {
        case .poweredOn:
            print("BLE: Central manager powered on")
        case .poweredOff:
            print("BLE: Central manager powered off")
            stopScanning()
        case .unauthorized:
            print("BLE: Bluetooth access unauthorized")
        case .unsupported:
            print("BLE: Bluetooth not supported on this device")
        default:
            print("BLE: Central manager state: \(central.state.rawValue)")
        }
    }
    
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        
        // Extract service data
        guard let serviceData = advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data],
              let hadrData = serviceData[Self.hadrServiceUUID],
              hadrData.count >= 8 else {
            return
        }
        
        // Parse service data
        guard let emergencyStatus = EmergencyStatus(rawValue: hadrData[0]) else {
            return
        }
        
        let batteryLevel = hadrData[1]
        let capabilities = DeviceCapabilities(rawValue: hadrData[2])
        let signature = hadrData.subdata(in: 4..<8)
        
        // Create device ID from peripheral identifier
        let deviceID = peripheral.identifier.uuidString
        
        // Get service UUID (should be rotating UUID)
        guard let serviceUUIDs = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID],
              let serviceUUID = serviceUUIDs.first,
              let uuid = UUID(uuidString: serviceUUID.uuidString) else {
            return
        }
        
        // Create BLE packet
        let packet = BLEPacket(
            serviceUUID: uuid,
            emergencyStatus: emergencyStatus,
            batteryLevel: batteryLevel,
            capabilities: capabilities,
            signature: signature,
            txPower: 0 // Not available in advertisement data
        )
        
        // Validate packet signature
        guard packet.validate(using: cryptoManager) else {
            print("BLE: Invalid signature from device \(deviceID)")
            return
        }
        
        // Add to device discovery
        deviceDiscovery.addOrUpdateDevice(
            deviceID: deviceID,
            packet: packet,
            rssi: RSSI.intValue
        )
        
        print("BLE: Discovered device \(deviceID.prefix(8)) - Emergency: \(emergencyStatus), RSSI: \(RSSI)")
    }
}

// MARK: - CBPeripheralManagerDelegate

extension BLEManager: CBPeripheralManagerDelegate {
    
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        switch peripheral.state {
        case .poweredOn:
            print("BLE: Peripheral manager powered on")
        case .poweredOff:
            print("BLE: Peripheral manager powered off")
            stopAdvertising()
        case .unauthorized:
            print("BLE: Bluetooth access unauthorized")
        case .unsupported:
            print("BLE: Bluetooth advertising not supported")
        default:
            print("BLE: Peripheral manager state: \(peripheral.state.rawValue)")
        }
    }
    
    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        if let error = error {
            print("BLE: Failed to start advertising: \(error.localizedDescription)")
            isAdvertising = false
        } else {
            print("BLE: Successfully started advertising")
            isAdvertising = true
        }
    }
}

// MARK: - Supporting Types

/// BLE status information
struct BLEStatus {
    let bluetoothState: CBManagerState
    let isAdvertising: Bool
    let isScanning: Bool
    let discoveredDeviceCount: Int
    let emergencyDeviceCount: Int
    
    var isReady: Bool {
        return bluetoothState == .poweredOn
    }
    
    var statusDescription: String {
        switch bluetoothState {
        case .poweredOn:
            return "Ready"
        case .poweredOff:
            return "Bluetooth Off"
        case .unauthorized:
            return "Access Denied"
        case .unsupported:
            return "Not Supported"
        default:
            return "Not Ready"
        }
    }
}
