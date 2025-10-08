import Foundation

/// P2P message protocol for secure emergency data exchange
/// Implements encrypted message format with authentication and reliability
struct P2PMessage {
    
    // MARK: - Constants
    
    static let maxMessageSize = 1024 * 64 // 64KB max message size
    static let headerSize = 32 // Fixed header size
    static let maxPayloadSize = maxMessageSize - headerSize
    
    // MARK: - Properties
    
    let header: MessageHeader
    let payload: Data
    let signature: Data
    
    // MARK: - Initialization
    
    init(type: MessageType, payload: Data, senderID: String, sequenceNumber: UInt32, timestamp: TimeInterval = Date().timeIntervalSince1970) throws {
        
        guard payload.count <= Self.maxPayloadSize else {
            throw P2PError.payloadTooLarge
        }
        
        self.header = MessageHeader(
            version: 1,
            type: type,
            payloadSize: UInt32(payload.count),
            senderID: senderID,
            sequenceNumber: sequenceNumber,
            timestamp: timestamp,
            flags: MessageFlags()
        )
        
        self.payload = payload
        self.signature = Data() // Will be set during encryption
    }
    
    // MARK: - Serialization
    
    /// Serialize message for transmission
    /// - Parameter sessionKey: Encryption key for secure transmission
    /// - Returns: Encrypted message data ready for transmission
    func serialize(using sessionKey: SymmetricKey, cryptoManager: CryptoManager) throws -> Data {
        // Create message data (header + payload)
        var messageData = Data()
        messageData.append(header.serialize())
        messageData.append(payload)
        
        // Encrypt the entire message
        let encryptedMessage = try cryptoManager.encryptMessage(messageData, with: sessionKey)
        
        // Create final packet: [encrypted_data][signature]
        var finalData = Data()
        finalData.append(encryptedMessage.data)
        finalData.append(encryptedMessage.iv)
        finalData.append(encryptedMessage.tag)
        
        return finalData
    }
    
    /// Deserialize and decrypt message from transmission data
    /// - Parameters:
    ///   - data: Encrypted message data
    ///   - sessionKey: Decryption key
    ///   - cryptoManager: Crypto manager for decryption
    /// - Returns: Decrypted P2P message
    static func deserialize(from data: Data, using sessionKey: SymmetricKey, cryptoManager: CryptoManager) throws -> P2PMessage {
        
        guard data.count >= 32 else { // Minimum size check
            throw P2PError.invalidMessageFormat
        }
        
        // Extract encrypted components
        let encryptedDataSize = data.count - 12 - 16 // Total - IV - Tag
        guard encryptedDataSize > 0 else {
            throw P2PError.invalidMessageFormat
        }
        
        let encryptedData = data.prefix(encryptedDataSize)
        let iv = data.subdata(in: encryptedDataSize..<(encryptedDataSize + 12))
        let tag = data.suffix(16)
        
        // Create encrypted message structure
        let encryptedMessage = EncryptedMessage(data: encryptedData, iv: iv, tag: tag)
        
        // Decrypt message
        let decryptedData = try cryptoManager.decryptMessage(encryptedMessage, with: sessionKey)
        
        // Parse header
        guard decryptedData.count >= MessageHeader.size else {
            throw P2PError.invalidMessageFormat
        }
        
        let headerData = decryptedData.prefix(MessageHeader.size)
        let header = try MessageHeader.deserialize(from: headerData)
        
        // Validate payload size
        guard decryptedData.count >= MessageHeader.size + Int(header.payloadSize) else {
            throw P2PError.invalidMessageFormat
        }
        
        // Extract payload
        let payloadStart = MessageHeader.size
        let payloadEnd = payloadStart + Int(header.payloadSize)
        let payload = decryptedData.subdata(in: payloadStart..<payloadEnd)
        
        return P2PMessage(
            type: header.type,
            payload: payload,
            senderID: header.senderID,
            sequenceNumber: header.sequenceNumber,
            timestamp: header.timestamp
        )
    }
    
    // MARK: - Validation
    
    /// Validate message integrity and authenticity
    /// - Parameters:
    ///   - expectedSender: Expected sender identifier
    ///   - lastSequenceNumber: Last received sequence number for replay protection
    /// - Returns: True if message is valid
    func validate(expectedSender: String? = nil, lastSequenceNumber: UInt32? = nil) -> Bool {
        // Check sender if specified
        if let expectedSender = expectedSender, header.senderID != expectedSender {
            return false
        }
        
        // Check sequence number for replay protection
        if let lastSeq = lastSequenceNumber, header.sequenceNumber <= lastSeq {
            return false
        }
        
        // Check timestamp (within 5 minutes)
        let currentTime = Date().timeIntervalSince1970
        let timeDiff = abs(currentTime - header.timestamp)
        if timeDiff > 300 { // 5 minutes
            return false
        }
        
        // Check payload size
        if payload.count != Int(header.payloadSize) {
            return false
        }
        
        return true
    }
}

// MARK: - Message Header

/// Fixed-size message header (32 bytes)
struct MessageHeader {
    
    static let size = 32
    
    let version: UInt8           // Protocol version (1 byte)
    let type: MessageType        // Message type (1 byte)
    let payloadSize: UInt32      // Payload size in bytes (4 bytes)
    let senderID: String         // Sender identifier (8 bytes, truncated)
    let sequenceNumber: UInt32   // Sequence number for ordering (4 bytes)
    let timestamp: TimeInterval  // Unix timestamp (8 bytes)
    let flags: MessageFlags      // Message flags (1 byte)
    let reserved: Data           // Reserved for future use (5 bytes)
    
    init(version: UInt8, type: MessageType, payloadSize: UInt32, senderID: String, sequenceNumber: UInt32, timestamp: TimeInterval, flags: MessageFlags) {
        self.version = version
        self.type = type
        self.payloadSize = payloadSize
        self.senderID = String(senderID.prefix(8)).padding(toLength: 8, withPad: "\0", startingAt: 0)
        self.sequenceNumber = sequenceNumber
        self.timestamp = timestamp
        self.flags = flags
        self.reserved = Data(count: 5)
    }
    
    func serialize() -> Data {
        var data = Data()
        data.append(version)
        data.append(type.rawValue)
        data.append(withUnsafeBytes(of: payloadSize.bigEndian) { Data($0) })
        data.append(senderID.data(using: .utf8)?.prefix(8) ?? Data(count: 8))
        data.append(withUnsafeBytes(of: sequenceNumber.bigEndian) { Data($0) })
        data.append(withUnsafeBytes(of: timestamp.bitPattern.bigEndian) { Data($0) })
        data.append(flags.rawValue)
        data.append(reserved)
        return data
    }
    
    static func deserialize(from data: Data) throws -> MessageHeader {
        guard data.count >= size else {
            throw P2PError.invalidMessageFormat
        }
        
        var offset = 0
        
        let version = data[offset]
        offset += 1
        
        guard let type = MessageType(rawValue: data[offset]) else {
            throw P2PError.invalidMessageType
        }
        offset += 1
        
        let payloadSize = data.subdata(in: offset..<offset+4).withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }
        offset += 4
        
        let senderIDData = data.subdata(in: offset..<offset+8)
        let senderID = String(data: senderIDData, encoding: .utf8)?.trimmingCharacters(in: .controlCharacters) ?? ""
        offset += 8
        
        let sequenceNumber = data.subdata(in: offset..<offset+4).withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }
        offset += 4
        
        let timestampBits = data.subdata(in: offset..<offset+8).withUnsafeBytes { $0.load(as: UInt64.self).bigEndian }
        let timestamp = TimeInterval(bitPattern: timestampBits)
        offset += 8
        
        let flags = MessageFlags(rawValue: data[offset])
        offset += 1
        
        let reserved = data.subdata(in: offset..<offset+5)
        
        return MessageHeader(
            version: version,
            type: type,
            payloadSize: payloadSize,
            senderID: senderID,
            sequenceNumber: sequenceNumber,
            timestamp: timestamp,
            flags: flags
        )
    }
}

// MARK: - Message Types

/// P2P message types for emergency communication
enum MessageType: UInt8, CaseIterable {
    case handshakeRequest = 0x01    // Initial connection request
    case handshakeResponse = 0x02   // Connection response with public key
    case keyExchange = 0x03         // ECDH key exchange completion
    case emergencyData = 0x10       // Emergency information
    case statusUpdate = 0x11        // Status update message
    case acknowledgment = 0x12      // Message acknowledgment
    case capabilityExchange = 0x13  // Device capability information
    case locationData = 0x20        // GPS/location information
    case medicalData = 0x21         // Medical information
    case textMessage = 0x30         // Text communication
    case audioData = 0x31           // Audio message data
    case fileTransfer = 0x40        // File transfer data
    case ping = 0xF0               // Keep-alive ping
    case error = 0xFF              // Error message
    
    var requiresEncryption: Bool {
        switch self {
        case .handshakeRequest, .handshakeResponse, .ping:
            return false
        default:
            return true
        }
    }
    
    var priority: MessagePriority {
        switch self {
        case .emergencyData, .medicalData:
            return .critical
        case .locationData, .statusUpdate:
            return .high
        case .textMessage, .acknowledgment:
            return .normal
        case .fileTransfer, .audioData:
            return .low
        default:
            return .normal
        }
    }
}

/// Message priority levels
enum MessagePriority: Int, Comparable {
    case critical = 4
    case high = 3
    case normal = 2
    case low = 1
    
    static func < (lhs: MessagePriority, rhs: MessagePriority) -> Bool {
        return lhs.rawValue < rhs.rawValue
    }
}

/// Message flags bitfield
struct MessageFlags {
    let rawValue: UInt8
    
    init(rawValue: UInt8 = 0) {
        self.rawValue = rawValue
    }
    
    init(requiresAck: Bool = false, isFragment: Bool = false, isCompressed: Bool = false, isEncrypted: Bool = true) {
        var value: UInt8 = 0
        if requiresAck { value |= 0x01 }
        if isFragment { value |= 0x02 }
        if isCompressed { value |= 0x04 }
        if isEncrypted { value |= 0x08 }
        self.rawValue = value
    }
    
    var requiresAck: Bool { return (rawValue & 0x01) != 0 }
    var isFragment: Bool { return (rawValue & 0x02) != 0 }
    var isCompressed: Bool { return (rawValue & 0x04) != 0 }
    var isEncrypted: Bool { return (rawValue & 0x08) != 0 }
}

// MARK: - Message Payloads

/// Emergency data payload structure
struct EmergencyDataPayload: Codable {
    let emergencyType: EmergencyType
    let severity: EmergencyLevel
    let description: String
    let location: LocationData?
    let victimCount: Int
    let medicalInfo: MedicalInfo?
    let contactInfo: ContactInfo?
    let timestamp: TimeInterval
    
    func serialize() throws -> Data {
        return try JSONEncoder().encode(self)
    }
    
    static func deserialize(from data: Data) throws -> EmergencyDataPayload {
        return try JSONDecoder().decode(EmergencyDataPayload.self, from: data)
    }
}

/// Location data structure
struct LocationData: Codable {
    let latitude: Double
    let longitude: Double
    let altitude: Double?
    let accuracy: Double
    let timestamp: TimeInterval
    let address: String?
}

/// Medical information structure
struct MedicalInfo: Codable {
    let bloodType: String?
    let allergies: [String]
    let medications: [String]
    let conditions: [String]
    let emergencyContacts: [ContactInfo]
}

/// Contact information structure
struct ContactInfo: Codable {
    let name: String
    let phone: String?
    let email: String?
    let relationship: String?
}

/// Emergency classification
enum EmergencyType: String, Codable, CaseIterable {
    case medical = "medical"
    case fire = "fire"
    case accident = "accident"
    case natural = "natural_disaster"
    case security = "security"
    case search = "search_rescue"
    case general = "general"
}

/// Emergency severity levels
enum EmergencyLevel: String, Codable, CaseIterable {
    case none = "none"
    case low = "low"
    case high = "high"
    case critical = "critical"
    
    var priority: Int {
        switch self {
        case .none: return 0
        case .low: return 1
        case .high: return 2
        case .critical: return 3
        }
    }
}

// MARK: - Errors

enum P2PError: Error, LocalizedError {
    case payloadTooLarge
    case invalidMessageFormat
    case invalidMessageType
    case encryptionFailed
    case decryptionFailed
    case invalidSignature
    case connectionTimeout
    case sessionNotEstablished
    
    var errorDescription: String? {
        switch self {
        case .payloadTooLarge:
            return "Message payload exceeds maximum size limit"
        case .invalidMessageFormat:
            return "Invalid message format or corrupted data"
        case .invalidMessageType:
            return "Unknown or unsupported message type"
        case .encryptionFailed:
            return "Failed to encrypt message data"
        case .decryptionFailed:
            return "Failed to decrypt message data"
        case .invalidSignature:
            return "Message signature verification failed"
        case .connectionTimeout:
            return "Connection attempt timed out"
        case .sessionNotEstablished:
            return "Secure session not established"
        }
    }
}
