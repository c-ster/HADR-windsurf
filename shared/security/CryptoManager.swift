import Foundation
import CryptoKit
import Security

/// Core cryptographic operations manager for HADR Beacon App
/// Provides secure encryption, decryption, and key management
class CryptoManager {
    
    // MARK: - Constants
    
    private static let masterKeyTag = "com.hadr.beacon.masterkey"
    private static let keySize = 32 // 256 bits
    private static let ivSize = 12  // 96 bits for GCM
    private static let tagSize = 16 // 128 bits for GCM
    
    // MARK: - Properties
    
    private var masterKey: SymmetricKey?
    private let keychain = Keychain()
    
    // MARK: - Initialization
    
    init() {
        loadOrGenerateMasterKey()
    }
    
    // MARK: - Master Key Management
    
    /// Load existing master key or generate new one
    private func loadOrGenerateMasterKey() {
        if let existingKey = keychain.loadKey(tag: Self.masterKeyTag) {
            masterKey = existingKey
        } else {
            let newKey = SymmetricKey(size: .bits256)
            keychain.storeKey(newKey, tag: Self.masterKeyTag)
            masterKey = newKey
        }
    }
    
    /// Get master key for UUID rotation and signatures
    func getMasterKey() -> SymmetricKey? {
        return masterKey
    }
    
    // MARK: - Message Encryption/Decryption
    
    /// Encrypt message data using AES-256-GCM
    /// - Parameters:
    ///   - data: Plain text data to encrypt
    ///   - key: Session key for encryption
    /// - Returns: Encrypted data with IV and authentication tag
    func encryptMessage(_ data: Data, with key: SymmetricKey) throws -> EncryptedMessage {
        let iv = generateRandomBytes(count: Self.ivSize)
        let sealedBox = try AES.GCM.seal(data, using: key, nonce: AES.GCM.Nonce(data: iv))
        
        guard let ciphertext = sealedBox.ciphertext,
              let tag = sealedBox.tag else {
            throw CryptoError.encryptionFailed
        }
        
        return EncryptedMessage(
            iv: iv,
            ciphertext: ciphertext,
            tag: tag
        )
    }
    
    /// Decrypt message data using AES-256-GCM
    /// - Parameters:
    ///   - encryptedMessage: Encrypted message with IV and tag
    ///   - key: Session key for decryption
    /// - Returns: Decrypted plain text data
    func decryptMessage(_ encryptedMessage: EncryptedMessage, with key: SymmetricKey) throws -> Data {
        let nonce = try AES.GCM.Nonce(data: encryptedMessage.iv)
        let sealedBox = try AES.GCM.SealedBox(
            nonce: nonce,
            ciphertext: encryptedMessage.ciphertext,
            tag: encryptedMessage.tag
        )
        
        return try AES.GCM.open(sealedBox, using: key)
    }
    
    // MARK: - Digital Signatures
    
    /// Create HMAC signature for data authentication
    /// - Parameters:
    ///   - data: Data to sign
    ///   - key: Signing key
    /// - Returns: HMAC-SHA256 signature
    func createSignature(for data: Data, with key: SymmetricKey) -> Data {
        let signature = HMAC<SHA256>.authenticationCode(for: data, using: key)
        return Data(signature)
    }
    
    /// Verify HMAC signature
    /// - Parameters:
    ///   - data: Original data
    ///   - signature: Signature to verify
    ///   - key: Verification key
    /// - Returns: True if signature is valid
    func verifySignature(for data: Data, signature: Data, with key: SymmetricKey) -> Bool {
        let expectedSignature = HMAC<SHA256>.authenticationCode(for: data, using: key)
        return Data(expectedSignature) == signature
    }
    
    /// Create truncated signature for BLE advertisements (4 bytes)
    /// - Parameters:
    ///   - data: Data to sign
    ///   - key: Signing key
    /// - Returns: 4-byte truncated signature
    func createTruncatedSignature(for data: Data, with key: SymmetricKey) -> Data {
        let fullSignature = createSignature(for: data, with: key)
        return fullSignature.prefix(4)
    }
    
    // MARK: - UUID Generation
    
    /// Generate rotating UUID for privacy protection
    /// - Parameter timestamp: Time window for rotation (15-20 minutes)
    /// - Returns: Rotating UUID based on master key and timestamp
    func generateRotatingUUID(for timestamp: TimeInterval) throws -> UUID {
        guard let masterKey = masterKey else {
            throw CryptoError.masterKeyUnavailable
        }
        
        let timeWindow = Int(timestamp / (15 * 60)) // 15-minute windows
        let timeData = withUnsafeBytes(of: timeWindow.bigEndian) { Data($0) }
        
        let rotationSeed = HMAC<SHA256>.authenticationCode(for: timeData, using: masterKey)
        let rotationBytes = Data(rotationSeed.prefix(16))
        
        return UUID(uuid: (
            rotationBytes[0], rotationBytes[1], rotationBytes[2], rotationBytes[3],
            rotationBytes[4], rotationBytes[5], rotationBytes[6], rotationBytes[7],
            rotationBytes[8], rotationBytes[9], rotationBytes[10], rotationBytes[11],
            rotationBytes[12], rotationBytes[13], rotationBytes[14], rotationBytes[15]
        ))
    }
    
    // MARK: - Random Generation
    
    /// Generate cryptographically secure random bytes
    /// - Parameter count: Number of bytes to generate
    /// - Returns: Random data
    func generateRandomBytes(count: Int) -> Data {
        var bytes = Data(count: count)
        let result = bytes.withUnsafeMutableBytes { mutableBytes in
            SecRandomCopyBytes(kSecRandomDefault, count, mutableBytes.bindMemory(to: UInt8.self).baseAddress!)
        }
        
        guard result == errSecSuccess else {
            // Fallback to CryptoKit if SecRandom fails
            return Data((0..<count).map { _ in UInt8.random(in: 0...255) })
        }
        
        return bytes
    }
    
    // MARK: - Memory Security
    
    /// Securely clear sensitive data from memory
    /// - Parameter data: Data to clear
    func secureClear(_ data: inout Data) {
        data.withUnsafeMutableBytes { bytes in
            memset_s(bytes.baseAddress, bytes.count, 0, bytes.count)
        }
    }
    
    /// Securely clear symmetric key from memory
    /// - Parameter key: Key to clear (handled by CryptoKit automatically)
    func secureClear(_ key: inout SymmetricKey?) {
        key = nil // CryptoKit handles secure cleanup
    }
}

// MARK: - Supporting Types

/// Encrypted message container
struct EncryptedMessage {
    let iv: Data           // 12 bytes - initialization vector
    let ciphertext: Data   // Variable - encrypted payload
    let tag: Data          // 16 bytes - authentication tag
    
    /// Total size of encrypted message
    var totalSize: Int {
        return iv.count + ciphertext.count + tag.count
    }
    
    /// Serialize to data for transmission
    func serialize() -> Data {
        var result = Data()
        result.append(iv)
        result.append(ciphertext)
        result.append(tag)
        return result
    }
    
    /// Deserialize from received data
    static func deserialize(from data: Data) throws -> EncryptedMessage {
        guard data.count >= CryptoManager.ivSize + CryptoManager.tagSize else {
            throw CryptoError.invalidMessageFormat
        }
        
        let iv = data.prefix(CryptoManager.ivSize)
        let tag = data.suffix(CryptoManager.tagSize)
        let ciphertext = data.dropFirst(CryptoManager.ivSize).dropLast(CryptoManager.tagSize)
        
        return EncryptedMessage(
            iv: Data(iv),
            ciphertext: Data(ciphertext),
            tag: Data(tag)
        )
    }
}

/// Cryptographic errors
enum CryptoError: Error, LocalizedError {
    case masterKeyUnavailable
    case encryptionFailed
    case decryptionFailed
    case invalidMessageFormat
    case keyGenerationFailed
    case signatureVerificationFailed
    
    var errorDescription: String? {
        switch self {
        case .masterKeyUnavailable:
            return "Master key is not available"
        case .encryptionFailed:
            return "Failed to encrypt message"
        case .decryptionFailed:
            return "Failed to decrypt message"
        case .invalidMessageFormat:
            return "Invalid encrypted message format"
        case .keyGenerationFailed:
            return "Failed to generate cryptographic key"
        case .signatureVerificationFailed:
            return "Signature verification failed"
        }
    }
}

// MARK: - Keychain Helper

/// Secure keychain storage for cryptographic keys
private class Keychain {
    
    /// Store symmetric key in keychain
    /// - Parameters:
    ///   - key: Key to store
    ///   - tag: Unique identifier for key
    func storeKey(_ key: SymmetricKey, tag: String) {
        let keyData = key.withUnsafeBytes { Data($0) }
        
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: tag,
            kSecAttrService as String: "HADRBeacon",
            kSecValueData as String: keyData,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        
        // Delete existing key first
        SecItemDelete(query as CFDictionary)
        
        // Add new key
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            print("Failed to store key in keychain: \(status)")
            return
        }
    }
    
    /// Load symmetric key from keychain
    /// - Parameter tag: Unique identifier for key
    /// - Returns: Loaded key or nil if not found
    func loadKey(tag: String) -> SymmetricKey? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: tag,
            kSecAttrService as String: "HADRBeacon",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        
        guard status == errSecSuccess,
              let keyData = result as? Data else {
            return nil
        }
        
        return SymmetricKey(data: keyData)
    }
}
