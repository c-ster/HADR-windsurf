import Foundation
import CryptoKit

/// Authentication manager for device and message verification
/// Handles app signature verification, message authentication, and anti-replay protection
class AuthenticationManager {
    
    // MARK: - Constants
    
    private static let appSignatureSize = 4 // 4 bytes for BLE advertisements
    private static let timestampToleranceSeconds: TimeInterval = 300 // 5 minutes
    private static let maxSequenceNumberGap = 1000 // Maximum allowed sequence gap
    private static let appCertificateData = "HADR_BEACON_APP_CERT_2024".data(using: .utf8)!
    
    // MARK: - Properties
    
    private let cryptoManager: CryptoManager
    private var lastSequenceNumbers: [String: UInt32] = [:] // Device ID -> last sequence
    private var replayProtectionWindow: [String: Set<UInt32>] = [:] // Recent sequences per device
    
    // MARK: - Initialization
    
    init(cryptoManager: CryptoManager) {
        self.cryptoManager = cryptoManager
    }
    
    // MARK: - App Authentication
    
    /// Create app signature for BLE advertisement authentication
    /// - Parameter advertisementData: BLE advertisement payload
    /// - Returns: 4-byte truncated signature for BLE packet
    func createAppSignature(for advertisementData: Data) -> Data {
        guard let masterKey = cryptoManager.getMasterKey() else {
            print("Auth: Master key unavailable for signature creation")
            return Data(repeating: 0x00, count: Self.appSignatureSize)
        }
        
        // Combine advertisement data with app certificate
        var signatureInput = advertisementData
        signatureInput.append(Self.appCertificateData)
        
        return cryptoManager.createTruncatedSignature(for: signatureInput, with: masterKey)
    }
    
    /// Verify app signature from BLE advertisement
    /// - Parameters:
    ///   - advertisementData: Original advertisement data (without signature)
    ///   - signature: 4-byte signature from advertisement
    /// - Returns: True if signature is valid
    func verifyAppSignature(for advertisementData: Data, signature: Data) -> Bool {
        guard signature.count == Self.appSignatureSize else {
            print("Auth: Invalid signature size: \(signature.count)")
            return false
        }
        
        guard let masterKey = cryptoManager.getMasterKey() else {
            print("Auth: Master key unavailable for signature verification")
            return false
        }
        
        // Recreate signature input
        var signatureInput = advertisementData
        signatureInput.append(Self.appCertificateData)
        
        let expectedSignature = cryptoManager.createTruncatedSignature(for: signatureInput, with: masterKey)
        return signature == expectedSignature
    }
    
    // MARK: - Message Authentication
    
    /// Create authenticated message with timestamp and sequence number
    /// - Parameters:
    ///   - message: Original message data
    ///   - sessionKey: Session key for authentication
    ///   - deviceID: Sender device identifier
    /// - Returns: Authenticated message container
    func createAuthenticatedMessage(
        _ message: Data,
        with sessionKey: SymmetricKey,
        from deviceID: String
    ) -> AuthenticatedMessage {
        let timestamp = Date()
        let sequenceNumber = getNextSequenceNumber(for: deviceID)
        
        // Create message header
        let header = MessageHeader(
            timestamp: timestamp,
            sequenceNumber: sequenceNumber,
            deviceID: deviceID
        )
        
        // Serialize header and combine with message
        let headerData = header.serialize()
        var authenticatedData = headerData
        authenticatedData.append(message)
        
        // Create HMAC authentication code
        let authCode = cryptoManager.createSignature(for: authenticatedData, with: sessionKey)
        
        return AuthenticatedMessage(
            header: header,
            payload: message,
            authenticationCode: authCode
        )
    }
    
    /// Verify authenticated message
    /// - Parameters:
    ///   - authenticatedMessage: Message to verify
    ///   - sessionKey: Session key for verification
    /// - Returns: Original message data if verification succeeds
    func verifyAuthenticatedMessage(
        _ authenticatedMessage: AuthenticatedMessage,
        with sessionKey: SymmetricKey
    ) throws -> Data {
        // Verify timestamp
        try verifyTimestamp(authenticatedMessage.header.timestamp)
        
        // Verify sequence number (anti-replay)
        try verifySequenceNumber(
            authenticatedMessage.header.sequenceNumber,
            for: authenticatedMessage.header.deviceID
        )
        
        // Recreate authenticated data
        let headerData = authenticatedMessage.header.serialize()
        var authenticatedData = headerData
        authenticatedData.append(authenticatedMessage.payload)
        
        // Verify authentication code
        let isValid = cryptoManager.verifySignature(
            for: authenticatedData,
            signature: authenticatedMessage.authenticationCode,
            with: sessionKey
        )
        
        guard isValid else {
            throw AuthenticationError.invalidAuthenticationCode
        }
        
        // Update sequence tracking
        updateSequenceTracking(
            authenticatedMessage.header.sequenceNumber,
            for: authenticatedMessage.header.deviceID
        )
        
        return authenticatedMessage.payload
    }
    
    // MARK: - Timestamp Validation
    
    /// Verify message timestamp is within acceptable range
    /// - Parameter timestamp: Message timestamp to verify
    private func verifyTimestamp(_ timestamp: Date) throws {
        let now = Date()
        let timeDifference = abs(now.timeIntervalSince(timestamp))
        
        guard timeDifference <= Self.timestampToleranceSeconds else {
            throw AuthenticationError.timestampOutOfRange
        }
    }
    
    // MARK: - Sequence Number Management
    
    /// Get next sequence number for device
    /// - Parameter deviceID: Device identifier
    /// - Returns: Next sequence number
    private func getNextSequenceNumber(for deviceID: String) -> UInt32 {
        let current = lastSequenceNumbers[deviceID] ?? 0
        let next = current.addingReportingOverflow(1).partialValue
        lastSequenceNumbers[deviceID] = next
        return next
    }
    
    /// Verify sequence number for anti-replay protection
    /// - Parameters:
    ///   - sequenceNumber: Received sequence number
    ///   - deviceID: Sender device identifier
    private func verifySequenceNumber(_ sequenceNumber: UInt32, for deviceID: String) throws {
        // Initialize tracking for new device
        if replayProtectionWindow[deviceID] == nil {
            replayProtectionWindow[deviceID] = Set<UInt32>()
        }
        
        // Check for replay attack
        guard !replayProtectionWindow[deviceID]!.contains(sequenceNumber) else {
            throw AuthenticationError.replayAttackDetected
        }
        
        // Check sequence number is not too far in the future
        let lastSequence = lastSequenceNumbers[deviceID] ?? 0
        let gap = sequenceNumber > lastSequence ? 
            sequenceNumber - lastSequence : 
            lastSequence - sequenceNumber
        
        guard gap <= Self.maxSequenceNumberGap else {
            throw AuthenticationError.sequenceNumberGapTooLarge
        }
    }
    
    /// Update sequence number tracking after successful verification
    /// - Parameters:
    ///   - sequenceNumber: Verified sequence number
    ///   - deviceID: Device identifier
    private func updateSequenceTracking(_ sequenceNumber: UInt32, for deviceID: String) {
        // Add to replay protection window
        replayProtectionWindow[deviceID]?.insert(sequenceNumber)
        
        // Update last seen sequence
        let currentLast = lastSequenceNumbers[deviceID] ?? 0
        if sequenceNumber > currentLast {
            lastSequenceNumbers[deviceID] = sequenceNumber
        }
        
        // Clean up old sequence numbers (keep last 100)
        if let window = replayProtectionWindow[deviceID], window.count > 100 {
            let sortedSequences = window.sorted()
            let toKeep = Set(sortedSequences.suffix(100))
            replayProtectionWindow[deviceID] = toKeep
        }
    }
    
    // MARK: - Device Identity Verification
    
    /// Verify device identity using public key fingerprint
    /// - Parameters:
    ///   - deviceID: Claimed device identifier
    ///   - publicKey: Device's public key
    /// - Returns: True if device identity is valid
    func verifyDeviceIdentity(deviceID: String, publicKey: Data) -> Bool {
        // Create expected device ID from public key hash
        let publicKeyHash = Data(SHA256.hash(data: publicKey))
        let expectedDeviceID = publicKeyHash.prefix(16).base64EncodedString()
        
        return deviceID == expectedDeviceID
    }
    
    /// Create device identity from public key
    /// - Parameter publicKey: Device's public key
    /// - Returns: Device identifier string
    func createDeviceIdentity(from publicKey: Data) -> String {
        let publicKeyHash = Data(SHA256.hash(data: publicKey))
        return publicKeyHash.prefix(16).base64EncodedString()
    }
    
    // MARK: - Security State Management
    
    /// Clear authentication state for device
    /// - Parameter deviceID: Device to clear state for
    func clearDeviceState(_ deviceID: String) {
        lastSequenceNumbers.removeValue(forKey: deviceID)
        replayProtectionWindow.removeValue(forKey: deviceID)
    }
    
    /// Clear all authentication state
    func clearAllState() {
        lastSequenceNumbers.removeAll()
        replayProtectionWindow.removeAll()
    }
    
    /// Get authentication statistics
    /// - Returns: Current authentication state statistics
    func getAuthenticationStats() -> AuthenticationStats {
        return AuthenticationStats(
            trackedDevices: lastSequenceNumbers.count,
            totalSequenceNumbers: replayProtectionWindow.values.reduce(0) { $0 + $1.count },
            oldestTimestamp: lastSequenceNumbers.values.min(),
            newestTimestamp: lastSequenceNumbers.values.max()
        )
    }
}

// MARK: - Supporting Types

/// Message header with authentication metadata
struct MessageHeader {
    let timestamp: Date
    let sequenceNumber: UInt32
    let deviceID: String
    
    /// Serialize header to data
    func serialize() -> Data {
        var data = Data()
        
        // Timestamp (8 bytes)
        let timestampInt = UInt64(timestamp.timeIntervalSince1970 * 1000) // Milliseconds
        data.append(withUnsafeBytes(of: timestampInt.bigEndian) { Data($0) })
        
        // Sequence number (4 bytes)
        data.append(withUnsafeBytes(of: sequenceNumber.bigEndian) { Data($0) })
        
        // Device ID length (1 byte) + Device ID
        let deviceIDData = deviceID.data(using: .utf8) ?? Data()
        data.append(UInt8(deviceIDData.count))
        data.append(deviceIDData)
        
        return data
    }
    
    /// Deserialize header from data
    static func deserialize(from data: Data) throws -> (MessageHeader, Int) {
        guard data.count >= 13 else { // Minimum: 8 + 4 + 1 + 0
            throw AuthenticationError.invalidMessageFormat
        }
        
        var offset = 0
        
        // Timestamp
        let timestampData = data.subdata(in: offset..<offset+8)
        let timestampInt = timestampData.withUnsafeBytes { $0.load(as: UInt64.self).bigEndian }
        let timestamp = Date(timeIntervalSince1970: Double(timestampInt) / 1000.0)
        offset += 8
        
        // Sequence number
        let sequenceData = data.subdata(in: offset..<offset+4)
        let sequenceNumber = sequenceData.withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }
        offset += 4
        
        // Device ID
        let deviceIDLength = Int(data[offset])
        offset += 1
        
        guard offset + deviceIDLength <= data.count else {
            throw AuthenticationError.invalidMessageFormat
        }
        
        let deviceIDData = data.subdata(in: offset..<offset+deviceIDLength)
        let deviceID = String(data: deviceIDData, encoding: .utf8) ?? ""
        offset += deviceIDLength
        
        let header = MessageHeader(
            timestamp: timestamp,
            sequenceNumber: sequenceNumber,
            deviceID: deviceID
        )
        
        return (header, offset)
    }
}

/// Authenticated message container
struct AuthenticatedMessage {
    let header: MessageHeader
    let payload: Data
    let authenticationCode: Data
    
    /// Serialize authenticated message
    func serialize() -> Data {
        var data = header.serialize()
        
        // Payload length (4 bytes) + payload
        let payloadLength = UInt32(payload.count)
        data.append(withUnsafeBytes(of: payloadLength.bigEndian) { Data($0) })
        data.append(payload)
        
        // Authentication code length (1 byte) + auth code
        data.append(UInt8(authenticationCode.count))
        data.append(authenticationCode)
        
        return data
    }
    
    /// Deserialize authenticated message
    static func deserialize(from data: Data) throws -> AuthenticatedMessage {
        let (header, headerSize) = try MessageHeader.deserialize(from: data)
        var offset = headerSize
        
        guard offset + 4 <= data.count else {
            throw AuthenticationError.invalidMessageFormat
        }
        
        // Payload
        let payloadLengthData = data.subdata(in: offset..<offset+4)
        let payloadLength = Int(payloadLengthData.withUnsafeBytes { $0.load(as: UInt32.self).bigEndian })
        offset += 4
        
        guard offset + payloadLength <= data.count else {
            throw AuthenticationError.invalidMessageFormat
        }
        
        let payload = data.subdata(in: offset..<offset+payloadLength)
        offset += payloadLength
        
        // Authentication code
        guard offset < data.count else {
            throw AuthenticationError.invalidMessageFormat
        }
        
        let authCodeLength = Int(data[offset])
        offset += 1
        
        guard offset + authCodeLength <= data.count else {
            throw AuthenticationError.invalidMessageFormat
        }
        
        let authenticationCode = data.subdata(in: offset..<offset+authCodeLength)
        
        return AuthenticatedMessage(
            header: header,
            payload: payload,
            authenticationCode: authenticationCode
        )
    }
}

/// Authentication statistics
struct AuthenticationStats {
    let trackedDevices: Int
    let totalSequenceNumbers: Int
    let oldestTimestamp: UInt32?
    let newestTimestamp: UInt32?
}

/// Authentication errors
enum AuthenticationError: Error, LocalizedError {
    case invalidAuthenticationCode
    case timestampOutOfRange
    case replayAttackDetected
    case sequenceNumberGapTooLarge
    case invalidMessageFormat
    case deviceIdentityMismatch
    
    var errorDescription: String? {
        switch self {
        case .invalidAuthenticationCode:
            return "Message authentication code is invalid"
        case .timestampOutOfRange:
            return "Message timestamp is outside acceptable range"
        case .replayAttackDetected:
            return "Replay attack detected - duplicate sequence number"
        case .sequenceNumberGapTooLarge:
            return "Sequence number gap is too large"
        case .invalidMessageFormat:
            return "Message format is invalid"
        case .deviceIdentityMismatch:
            return "Device identity does not match public key"
        }
    }
}
