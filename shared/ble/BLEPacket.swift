import Foundation

/// BLE advertisement packet structure for HADR Beacon App
/// Implements the 31-byte BLE advertisement format with emergency data and authentication
struct BLEPacket {
    
    // MARK: - Constants
    
    static let maxAdvertisementSize = 31 // BLE advertisement limit
    static let flagsSize = 3            // Standard BLE flags
    static let serviceUUIDSize = 17     // 1 byte type + 16 byte UUID
    static let serviceDataSize = 8      // Emergency data + signature
    static let txPowerSize = 3          // TX power level
    
    // MARK: - Properties
    
    let flags: BLEFlags
    let serviceUUID: UUID
    let serviceData: ServiceData
    let txPower: Int8
    
    // MARK: - Initialization
    
    init(serviceUUID: UUID, emergencyStatus: EmergencyStatus, batteryLevel: UInt8, capabilities: DeviceCapabilities, signature: Data, txPower: Int8 = 0) {
        self.flags = BLEFlags.defaultFlags
        self.serviceUUID = serviceUUID
        self.serviceData = ServiceData(
            emergencyStatus: emergencyStatus,
            batteryLevel: batteryLevel,
            capabilities: capabilities,
            signature: signature
        )
        self.txPower = txPower
    }
    
    // MARK: - Serialization
    
    /// Convert packet to BLE advertisement data
    /// - Returns: Data suitable for BLE advertising
    func serialize() -> Data {
        var data = Data()
        
        // Flags (3 bytes)
        data.append(flags.serialize())
        
        // Service UUID (17 bytes: 1 type + 16 UUID)
        data.append(0x11) // Complete 128-bit Service UUIDs
        data.append(serviceUUID.data)
        
        // Service Data (9 bytes: 1 type + 8 data)
        data.append(0x16) // Service Data - 16-bit UUID
        data.append(serviceData.serialize())
        
        // TX Power (3 bytes)
        data.append(0x0A) // TX Power Level
        data.append(UInt8(bitPattern: txPower))
        
        return data
    }
    
    /// Parse BLE advertisement data into packet
    /// - Parameter data: Raw BLE advertisement data
    /// - Returns: Parsed BLE packet or nil if invalid
    static func deserialize(from data: Data) -> BLEPacket? {
        guard data.count >= 20 else { return nil } // Minimum viable packet
        
        var offset = 0
        var flags: BLEFlags?
        var serviceUUID: UUID?
        var serviceData: ServiceData?
        var txPower: Int8 = 0
        
        // Parse TLV (Type-Length-Value) structure
        while offset < data.count {
            guard offset + 1 < data.count else { break }
            
            let length = Int(data[offset])
            let type = data[offset + 1]
            offset += 2
            
            guard offset + length - 1 <= data.count else { break }
            let value = data.subdata(in: offset..<offset + length - 1)
            offset += length - 1
            
            switch type {
            case 0x01: // Flags
                flags = BLEFlags.deserialize(from: value)
            case 0x11: // Complete 128-bit Service UUIDs
                if value.count == 16 {
                    serviceUUID = UUID(data: value)
                }
            case 0x16: // Service Data
                serviceData = ServiceData.deserialize(from: value)
            case 0x0A: // TX Power Level
                if value.count == 1 {
                    txPower = Int8(bitPattern: value[0])
                }
            default:
                break // Ignore unknown types
            }
        }
        
        guard let validFlags = flags,
              let validUUID = serviceUUID,
              let validServiceData = serviceData else {
            return nil
        }
        
        return BLEPacket(
            serviceUUID: validUUID,
            emergencyStatus: validServiceData.emergencyStatus,
            batteryLevel: validServiceData.batteryLevel,
            capabilities: validServiceData.capabilities,
            signature: validServiceData.signature,
            txPower: txPower
        )
    }
    
    /// Validate packet integrity and signature
    /// - Parameter cryptoManager: Crypto manager for signature verification
    /// - Returns: True if packet is valid and authentic
    func validate(using cryptoManager: CryptoManager) -> Bool {
        // Create signature input (UUID + service data without signature)
        var signatureInput = serviceUUID.data
        signatureInput.append(serviceData.serializeWithoutSignature())
        
        // Verify signature
        guard let masterKey = cryptoManager.getMasterKey() else {
            return false
        }
        
        let expectedSignature = cryptoManager.createTruncatedSignature(for: signatureInput, with: masterKey)
        return serviceData.signature == expectedSignature
    }
}

// MARK: - Supporting Types

/// BLE advertisement flags
struct BLEFlags {
    let limitedDiscoverable: Bool
    let generalDiscoverable: Bool
    let brEdrNotSupported: Bool
    
    static let defaultFlags = BLEFlags(
        limitedDiscoverable: false,
        generalDiscoverable: true,
        brEdrNotSupported: true
    )
    
    func serialize() -> Data {
        var flagByte: UInt8 = 0
        if limitedDiscoverable { flagByte |= 0x01 }
        if generalDiscoverable { flagByte |= 0x02 }
        if brEdrNotSupported { flagByte |= 0x04 }
        
        return Data([0x02, 0x01, flagByte]) // Length=2, Type=Flags, Value=flagByte
    }
    
    static func deserialize(from data: Data) -> BLEFlags? {
        guard data.count >= 1 else { return nil }
        let flagByte = data[0]
        
        return BLEFlags(
            limitedDiscoverable: (flagByte & 0x01) != 0,
            generalDiscoverable: (flagByte & 0x02) != 0,
            brEdrNotSupported: (flagByte & 0x04) != 0
        )
    }
}

/// Service data payload (8 bytes total)
struct ServiceData {
    let emergencyStatus: EmergencyStatus    // 1 byte
    let batteryLevel: UInt8                 // 1 byte (0-255 -> 0-100%)
    let capabilities: DeviceCapabilities    // 1 byte
    let reserved: UInt8                     // 1 byte (future use)
    let signature: Data                     // 4 bytes
    
    init(emergencyStatus: EmergencyStatus, batteryLevel: UInt8, capabilities: DeviceCapabilities, signature: Data) {
        self.emergencyStatus = emergencyStatus
        self.batteryLevel = batteryLevel
        self.capabilities = capabilities
        self.reserved = 0
        self.signature = signature.prefix(4) // Ensure 4 bytes
    }
    
    func serialize() -> Data {
        var data = Data()
        data.append(emergencyStatus.rawValue)
        data.append(batteryLevel)
        data.append(capabilities.rawValue)
        data.append(reserved)
        data.append(signature)
        return data
    }
    
    func serializeWithoutSignature() -> Data {
        var data = Data()
        data.append(emergencyStatus.rawValue)
        data.append(batteryLevel)
        data.append(capabilities.rawValue)
        data.append(reserved)
        return data
    }
    
    static func deserialize(from data: Data) -> ServiceData? {
        guard data.count >= 8 else { return nil }
        
        guard let emergencyStatus = EmergencyStatus(rawValue: data[0]) else { return nil }
        let batteryLevel = data[1]
        let capabilities = DeviceCapabilities(rawValue: data[2])
        let reserved = data[3]
        let signature = data.subdata(in: 4..<8)
        
        return ServiceData(
            emergencyStatus: emergencyStatus,
            batteryLevel: batteryLevel,
            capabilities: capabilities,
            signature: signature
        )
    }
}

/// Emergency status encoding (1 byte)
enum EmergencyStatus: UInt8, CaseIterable {
    case noEmergency = 0x00      // Search mode
    case lowPriority = 0x40      // Minor help needed
    case highPriority = 0x80     // Urgent emergency
    case critical = 0xC0         // Life-threatening
    
    var emergencyLevel: EmergencyLevel {
        switch self {
        case .noEmergency: return .none
        case .lowPriority: return .low
        case .highPriority: return .high
        case .critical: return .critical
        }
    }
    
    var emergencyType: EmergencyType {
        // Extract type from lower 4 bits (future enhancement)
        return .general
    }
    
    var hasMultipleVictims: Bool {
        return (rawValue & 0x01) != 0
    }
    
    var hasMedicalInfo: Bool {
        return (rawValue & 0x02) != 0
    }
    
    var hasLocationData: Bool {
        return (rawValue & 0x04) != 0
    }
}

/// Device capabilities (1 byte bitfield)
struct DeviceCapabilities {
    let rawValue: UInt8
    
    init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
    
    init(wifiDirect: Bool = false, multipeerConnectivity: Bool = false, extendedRange: Bool = false, audioComm: Bool = false, textComm: Bool = true, locationServices: Bool = false, medicalData: Bool = false) {
        var value: UInt8 = 0
        if wifiDirect { value |= 0x80 }
        if multipeerConnectivity { value |= 0x40 }
        if extendedRange { value |= 0x20 }
        if audioComm { value |= 0x10 }
        if textComm { value |= 0x08 }
        if locationServices { value |= 0x04 }
        if medicalData { value |= 0x02 }
        self.rawValue = value
    }
    
    var supportsWifiDirect: Bool { return (rawValue & 0x80) != 0 }
    var supportsMultipeerConnectivity: Bool { return (rawValue & 0x40) != 0 }
    var supportsExtendedRange: Bool { return (rawValue & 0x20) != 0 }
    var supportsAudioCommunication: Bool { return (rawValue & 0x10) != 0 }
    var supportsTextCommunication: Bool { return (rawValue & 0x08) != 0 }
    var supportsLocationServices: Bool { return (rawValue & 0x04) != 0 }
    var supportsMedicalData: Bool { return (rawValue & 0x02) != 0 }
}

// MARK: - UUID Extension

extension UUID {
    /// Convert UUID to Data representation
    var data: Data {
        return withUnsafeBytes(of: uuid) { Data($0) }
    }
    
    /// Create UUID from Data
    init?(data: Data) {
        guard data.count == 16 else { return nil }
        
        let uuid = data.withUnsafeBytes { bytes in
            return uuid_t(
                bytes[0], bytes[1], bytes[2], bytes[3],
                bytes[4], bytes[5], bytes[6], bytes[7],
                bytes[8], bytes[9], bytes[10], bytes[11],
                bytes[12], bytes[13], bytes[14], bytes[15]
            )
        }
        
        self.init(uuid: uuid)
    }
}
