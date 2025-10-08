import Foundation
import CryptoKit

/// ECDH key exchange manager for secure P2P session establishment
/// Implements NIST P-256 elliptic curve Diffie-Hellman key exchange
class KeyExchangeManager {
    
    // MARK: - Constants
    
    private static let keyDerivationInfo = "HADR Beacon Session Key".data(using: .utf8)!
    private static let sessionKeySize = 32 // 256 bits
    
    // MARK: - Properties
    
    private var ephemeralPrivateKey: P256.KeyAgreement.PrivateKey?
    private var sessionKey: SymmetricKey?
    private let cryptoManager: CryptoManager
    
    // MARK: - Initialization
    
    init(cryptoManager: CryptoManager) {
        self.cryptoManager = cryptoManager
    }
    
    // MARK: - Key Exchange Protocol
    
    /// Generate ephemeral key pair for ECDH exchange
    /// - Returns: Public key to send to peer
    func generateEphemeralKeyPair() throws -> Data {
        let privateKey = P256.KeyAgreement.PrivateKey()
        ephemeralPrivateKey = privateKey
        
        // Return uncompressed public key (65 bytes: 0x04 + 32 bytes X + 32 bytes Y)
        return privateKey.publicKey.rawRepresentation
    }
    
    /// Perform ECDH key exchange with peer's public key
    /// - Parameter peerPublicKeyData: Peer's public key (65 bytes uncompressed)
    /// - Returns: Derived session key
    func performKeyExchange(with peerPublicKeyData: Data) throws -> SymmetricKey {
        guard let privateKey = ephemeralPrivateKey else {
            throw KeyExchangeError.noEphemeralKey
        }
        
        guard peerPublicKeyData.count == 65 else {
            throw KeyExchangeError.invalidPublicKeySize
        }
        
        // Create peer's public key from raw representation
        let peerPublicKey = try P256.KeyAgreement.PublicKey(rawRepresentation: peerPublicKeyData)
        
        // Perform ECDH to get shared secret
        let sharedSecret = try privateKey.sharedSecretFromKeyAgreement(with: peerPublicKey)
        
        // Derive session key using HKDF-SHA256
        let sessionKey = try deriveSessionKey(from: sharedSecret)
        self.sessionKey = sessionKey
        
        return sessionKey
    }
    
    /// Derive session key from ECDH shared secret using HKDF
    /// - Parameter sharedSecret: ECDH shared secret
    /// - Returns: Derived session key
    private func deriveSessionKey(from sharedSecret: SharedSecret) throws -> SymmetricKey {
        let derivedKey = sharedSecret.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: Data(), // No salt for simplicity
            sharedInfo: Self.keyDerivationInfo,
            outputByteCount: Self.sessionKeySize
        )
        
        return derivedKey
    }
    
    /// Get current session key
    /// - Returns: Active session key or nil if not established
    func getSessionKey() -> SymmetricKey? {
        return sessionKey
    }
    
    /// Verify key exchange completion with challenge-response
    /// - Parameter challenge: Random challenge from peer
    /// - Returns: Response to send back to peer
    func createKeyConfirmation(for challenge: Data) throws -> Data {
        guard let sessionKey = sessionKey else {
            throw KeyExchangeError.noSessionKey
        }
        
        // Create HMAC of challenge using session key
        return cryptoManager.createSignature(for: challenge, with: sessionKey)
    }
    
    /// Verify peer's key confirmation response
    /// - Parameters:
    ///   - challenge: Original challenge sent to peer
    ///   - response: Peer's response
    /// - Returns: True if verification successful
    func verifyKeyConfirmation(challenge: Data, response: Data) -> Bool {
        guard let sessionKey = sessionKey else {
            return false
        }
        
        return cryptoManager.verifySignature(for: challenge, signature: response, with: sessionKey)
    }
    
    // MARK: - Session Management
    
    /// Clear ephemeral keys and session data
    func clearSession() {
        ephemeralPrivateKey = nil
        sessionKey = nil
    }
    
    /// Check if session is established
    /// - Returns: True if session key is available
    func isSessionEstablished() -> Bool {
        return sessionKey != nil
    }
    
    // MARK: - Key Exchange Protocol Implementation
    
    /// Complete key exchange protocol as initiator
    /// - Parameter peerPublicKey: Peer's public key
    /// - Returns: Key exchange result with session key and confirmation data
    func initiateKeyExchange(with peerPublicKey: Data) throws -> KeyExchangeResult {
        // Perform ECDH
        let sessionKey = try performKeyExchange(with: peerPublicKey)
        
        // Generate challenge for confirmation
        let challenge = cryptoManager.generateRandomBytes(count: 32)
        let confirmation = try createKeyConfirmation(for: challenge)
        
        return KeyExchangeResult(
            sessionKey: sessionKey,
            challenge: challenge,
            confirmation: confirmation
        )
    }
    
    /// Complete key exchange protocol as responder
    /// - Parameters:
    ///   - peerPublicKey: Peer's public key
    ///   - peerChallenge: Challenge from peer
    ///   - peerConfirmation: Confirmation from peer
    /// - Returns: Key exchange result with session key and response
    func respondToKeyExchange(
        peerPublicKey: Data,
        peerChallenge: Data,
        peerConfirmation: Data
    ) throws -> KeyExchangeResult {
        // Perform ECDH
        let sessionKey = try performKeyExchange(with: peerPublicKey)
        
        // Verify peer's confirmation
        guard verifyKeyConfirmation(challenge: peerChallenge, response: peerConfirmation) else {
            throw KeyExchangeError.confirmationFailed
        }
        
        // Generate our own challenge and confirmation
        let challenge = cryptoManager.generateRandomBytes(count: 32)
        let confirmation = try createKeyConfirmation(for: challenge)
        
        return KeyExchangeResult(
            sessionKey: sessionKey,
            challenge: challenge,
            confirmation: confirmation
        )
    }
    
    // MARK: - Security Validation
    
    /// Validate public key format and curve parameters
    /// - Parameter publicKeyData: Public key to validate
    /// - Returns: True if valid P-256 public key
    func validatePublicKey(_ publicKeyData: Data) -> Bool {
        guard publicKeyData.count == 65 else { return false }
        guard publicKeyData[0] == 0x04 else { return false } // Uncompressed format
        
        do {
            _ = try P256.KeyAgreement.PublicKey(rawRepresentation: publicKeyData)
            return true
        } catch {
            return false
        }
    }
    
    /// Get public key fingerprint for verification
    /// - Parameter publicKeyData: Public key data
    /// - Returns: SHA-256 hash of public key
    func getPublicKeyFingerprint(_ publicKeyData: Data) -> Data {
        return Data(SHA256.hash(data: publicKeyData))
    }
}

// MARK: - Supporting Types

/// Key exchange result container
struct KeyExchangeResult {
    let sessionKey: SymmetricKey
    let challenge: Data
    let confirmation: Data
}

/// Key exchange protocol message
struct KeyExchangeMessage {
    let messageType: KeyExchangeMessageType
    let publicKey: Data?
    let challenge: Data?
    let confirmation: Data?
    
    /// Serialize message for transmission
    func serialize() throws -> Data {
        let encoder = JSONEncoder()
        let messageData = KeyExchangeMessageData(
            type: messageType.rawValue,
            publicKey: publicKey?.base64EncodedString(),
            challenge: challenge?.base64EncodedString(),
            confirmation: confirmation?.base64EncodedString()
        )
        return try encoder.encode(messageData)
    }
    
    /// Deserialize message from received data
    static func deserialize(from data: Data) throws -> KeyExchangeMessage {
        let decoder = JSONDecoder()
        let messageData = try decoder.decode(KeyExchangeMessageData.self, from: data)
        
        guard let messageType = KeyExchangeMessageType(rawValue: messageData.type) else {
            throw KeyExchangeError.invalidMessageType
        }
        
        return KeyExchangeMessage(
            messageType: messageType,
            publicKey: messageData.publicKey?.data(using: .utf8)?.base64Decoded(),
            challenge: messageData.challenge?.data(using: .utf8)?.base64Decoded(),
            confirmation: messageData.confirmation?.data(using: .utf8)?.base64Decoded()
        )
    }
}

/// Key exchange message types
enum KeyExchangeMessageType: String, CaseIterable {
    case keyExchangeRequest = "key_exchange_request"
    case keyExchangeResponse = "key_exchange_response"
    case keyConfirmation = "key_confirmation"
    case keyConfirmationAck = "key_confirmation_ack"
}

/// Serializable message data structure
private struct KeyExchangeMessageData: Codable {
    let type: String
    let publicKey: String?
    let challenge: String?
    let confirmation: String?
}

/// Key exchange errors
enum KeyExchangeError: Error, LocalizedError {
    case noEphemeralKey
    case noSessionKey
    case invalidPublicKeySize
    case invalidMessageType
    case confirmationFailed
    case keyDerivationFailed
    
    var errorDescription: String? {
        switch self {
        case .noEphemeralKey:
            return "No ephemeral key pair generated"
        case .noSessionKey:
            return "No session key established"
        case .invalidPublicKeySize:
            return "Invalid public key size"
        case .invalidMessageType:
            return "Invalid key exchange message type"
        case .confirmationFailed:
            return "Key exchange confirmation failed"
        case .keyDerivationFailed:
            return "Session key derivation failed"
        }
    }
}

// MARK: - Data Extensions

private extension Data {
    func base64Decoded() -> Data? {
        return Data(base64Encoded: String(data: self, encoding: .utf8) ?? "")
    }
}
