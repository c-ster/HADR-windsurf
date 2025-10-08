import XCTest
import CryptoKit
@testable import HADRBeacon

/// Comprehensive security framework tests
/// Validates cryptographic operations, key exchange, and privacy protection
class SecurityTests: XCTestCase {
    
    var cryptoManager: CryptoManager!
    var keyExchangeManager: KeyExchangeManager!
    var privacyManager: PrivacyManager!
    
    override func setUp() {
        super.setUp()
        cryptoManager = CryptoManager()
        keyExchangeManager = KeyExchangeManager(cryptoManager: cryptoManager)
        privacyManager = PrivacyManager(cryptoManager: cryptoManager)
    }
    
    override func tearDown() {
        cryptoManager = nil
        keyExchangeManager = nil
        privacyManager = nil
        super.tearDown()
    }
    
    // MARK: - CryptoManager Tests
    
    func testMessageEncryptionDecryption() {
        // Given
        let originalMessage = "Emergency: Need medical assistance".data(using: .utf8)!
        let sessionKey = SymmetricKey(size: .bits256)
        
        // When
        do {
            let encryptedMessage = try cryptoManager.encryptMessage(originalMessage, with: sessionKey)
            let decryptedMessage = try cryptoManager.decryptMessage(encryptedMessage, with: sessionKey)
            
            // Then
            XCTAssertEqual(originalMessage, decryptedMessage)
            XCTAssertEqual(encryptedMessage.iv.count, 12) // 96 bits
            XCTAssertEqual(encryptedMessage.tag.count, 16) // 128 bits
            XCTAssertNotEqual(encryptedMessage.ciphertext, originalMessage)
        } catch {
            XCTFail("Encryption/decryption failed: \(error)")
        }
    }
    
    func testEncryptionWithDifferentKeys() {
        // Given
        let message = "Test message".data(using: .utf8)!
        let key1 = SymmetricKey(size: .bits256)
        let key2 = SymmetricKey(size: .bits256)
        
        // When
        do {
            let encrypted1 = try cryptoManager.encryptMessage(message, with: key1)
            let encrypted2 = try cryptoManager.encryptMessage(message, with: key2)
            
            // Then - different keys should produce different ciphertexts
            XCTAssertNotEqual(encrypted1.ciphertext, encrypted2.ciphertext)
            
            // Should not decrypt with wrong key
            XCTAssertThrowsError(try cryptoManager.decryptMessage(encrypted1, with: key2))
        } catch {
            XCTFail("Encryption test failed: \(error)")
        }
    }
    
    func testSignatureCreationAndVerification() {
        // Given
        let data = "Important emergency data".data(using: .utf8)!
        let signingKey = SymmetricKey(size: .bits256)
        
        // When
        let signature = cryptoManager.createSignature(for: data, with: signingKey)
        let isValid = cryptoManager.verifySignature(for: data, signature: signature, with: signingKey)
        
        // Then
        XCTAssertTrue(isValid)
        XCTAssertEqual(signature.count, 32) // SHA-256 output
        
        // Test with wrong key
        let wrongKey = SymmetricKey(size: .bits256)
        let isInvalid = cryptoManager.verifySignature(for: data, signature: signature, with: wrongKey)
        XCTAssertFalse(isInvalid)
    }
    
    func testTruncatedSignature() {
        // Given
        let data = "BLE advertisement data".data(using: .utf8)!
        let key = SymmetricKey(size: .bits256)
        
        // When
        let truncatedSig = cryptoManager.createTruncatedSignature(for: data, with: key)
        
        // Then
        XCTAssertEqual(truncatedSig.count, 4) // 4 bytes for BLE
        
        // Should be prefix of full signature
        let fullSig = cryptoManager.createSignature(for: data, with: key)
        XCTAssertEqual(truncatedSig, fullSig.prefix(4))
    }
    
    func testRotatingUUIDGeneration() {
        // Given
        let timestamp1 = Date().timeIntervalSince1970
        let timestamp2 = timestamp1 + (15 * 60) // 15 minutes later
        
        // When
        do {
            let uuid1 = try cryptoManager.generateRotatingUUID(for: timestamp1)
            let uuid2 = try cryptoManager.generateRotatingUUID(for: timestamp2)
            let uuid1Again = try cryptoManager.generateRotatingUUID(for: timestamp1)
            
            // Then
            XCTAssertNotEqual(uuid1, uuid2) // Different time windows
            XCTAssertEqual(uuid1, uuid1Again) // Same time window
        } catch {
            XCTFail("UUID generation failed: \(error)")
        }
    }
    
    func testRandomBytesGeneration() {
        // Given
        let count = 32
        
        // When
        let bytes1 = cryptoManager.generateRandomBytes(count: count)
        let bytes2 = cryptoManager.generateRandomBytes(count: count)
        
        // Then
        XCTAssertEqual(bytes1.count, count)
        XCTAssertEqual(bytes2.count, count)
        XCTAssertNotEqual(bytes1, bytes2) // Should be different
    }
    
    // MARK: - KeyExchangeManager Tests
    
    func testEphemeralKeyPairGeneration() {
        // When
        do {
            let publicKey = try keyExchangeManager.generateEphemeralKeyPair()
            
            // Then
            XCTAssertEqual(publicKey.count, 65) // Uncompressed P-256 key
            XCTAssertEqual(publicKey[0], 0x04) // Uncompressed format marker
        } catch {
            XCTFail("Key pair generation failed: \(error)")
        }
    }
    
    func testKeyExchangeProtocol() {
        // Given
        let manager1 = KeyExchangeManager(cryptoManager: cryptoManager)
        let manager2 = KeyExchangeManager(cryptoManager: cryptoManager)
        
        // When
        do {
            let publicKey1 = try manager1.generateEphemeralKeyPair()
            let publicKey2 = try manager2.generateEphemeralKeyPair()
            
            let sessionKey1 = try manager1.performKeyExchange(with: publicKey2)
            let sessionKey2 = try manager2.performKeyExchange(with: publicKey1)
            
            // Then - both should derive the same session key
            let testData = "test".data(using: .utf8)!
            let encrypted1 = try cryptoManager.encryptMessage(testData, with: sessionKey1)
            let decrypted2 = try cryptoManager.decryptMessage(encrypted1, with: sessionKey2)
            
            XCTAssertEqual(testData, decrypted2)
        } catch {
            XCTFail("Key exchange failed: \(error)")
        }
    }
    
    func testKeyConfirmationProtocol() {
        // Given
        let manager1 = KeyExchangeManager(cryptoManager: cryptoManager)
        let manager2 = KeyExchangeManager(cryptoManager: cryptoManager)
        
        // When
        do {
            let publicKey1 = try manager1.generateEphemeralKeyPair()
            let publicKey2 = try manager2.generateEphemeralKeyPair()
            
            _ = try manager1.performKeyExchange(with: publicKey2)
            _ = try manager2.performKeyExchange(with: publicKey1)
            
            let challenge = cryptoManager.generateRandomBytes(count: 32)
            let confirmation1 = try manager1.createKeyConfirmation(for: challenge)
            let isValid = manager2.verifyKeyConfirmation(challenge: challenge, response: confirmation1)
            
            // Then
            XCTAssertTrue(isValid)
        } catch {
            XCTFail("Key confirmation failed: \(error)")
        }
    }
    
    func testPublicKeyValidation() {
        // Given
        do {
            let validKey = try keyExchangeManager.generateEphemeralKeyPair()
            let invalidKey = Data(repeating: 0x00, count: 65)
            let shortKey = Data(repeating: 0x04, count: 32)
            
            // When/Then
            XCTAssertTrue(keyExchangeManager.validatePublicKey(validKey))
            XCTAssertFalse(keyExchangeManager.validatePublicKey(invalidKey))
            XCTAssertFalse(keyExchangeManager.validatePublicKey(shortKey))
        } catch {
            XCTFail("Public key validation test failed: \(error)")
        }
    }
    
    // MARK: - PrivacyManager Tests
    
    func testUUIDRotation() {
        // Given
        let uuid1 = privacyManager.getCurrentUUID()
        
        // When - simulate time passage
        Thread.sleep(forTimeInterval: 0.1)
        let uuid2 = privacyManager.getCurrentUUID()
        
        // Then - should be same UUID (not enough time passed)
        XCTAssertEqual(uuid1, uuid2)
    }
    
    func testUUIDValidation() {
        // Given
        let currentTime = Date()
        let validUUID = privacyManager.getCurrentUUID()
        let randomUUID = UUID()
        
        // When/Then
        XCTAssertTrue(privacyManager.validateUUID(validUUID, receivedAt: currentTime))
        XCTAssertFalse(privacyManager.validateUUID(randomUUID, receivedAt: currentTime))
    }
    
    func testEmergencyDataMinimization() {
        // Given
        let fullData = EmergencyData(
            emergencyLevel: .critical,
            emergencyType: .medical,
            victimCount: 2,
            location: LocationData(latitude: 37.7749, longitude: -122.4194, accuracy: 10.0, timestamp: Date()),
            medicalInfo: MedicalInfo(conditions: ["diabetes"], medications: ["insulin"], allergies: [], bloodType: "O+"),
            batteryLevel: 0.75,
            timestamp: Date()
        )
        
        // When
        let minimized = privacyManager.minimizeEmergencyData(fullData)
        
        // Then
        XCTAssertEqual(minimized.emergencyLevel, .critical)
        XCTAssertEqual(minimized.emergencyType, .medical)
        XCTAssertEqual(minimized.victimCount, 2)
        XCTAssertTrue(minimized.hasLocation)
        XCTAssertTrue(minimized.hasMedicalInfo)
        XCTAssertEqual(minimized.batteryLevel, 0.75)
    }
    
    func testTimingJitter() {
        // Given
        let baseInterval: TimeInterval = 1.0
        
        // When
        let jitteredIntervals = (0..<100).map { _ in
            privacyManager.addTimingJitter(to: baseInterval)
        }
        
        // Then
        let minInterval = jitteredIntervals.min()!
        let maxInterval = jitteredIntervals.max()!
        
        XCTAssertGreaterThan(minInterval, 0.1) // Minimum threshold
        XCTAssertLessThan(maxInterval, baseInterval * 1.3) // Maximum jitter
        XCTAssertNotEqual(jitteredIntervals[0], jitteredIntervals[1]) // Should be different
    }
    
    func testEphemeralDeviceID() {
        // When
        let id1 = privacyManager.createEphemeralDeviceID()
        let id2 = privacyManager.createEphemeralDeviceID()
        
        // Then
        XCTAssertNotEqual(id1, id2)
        XCTAssertFalse(id1.isEmpty)
        XCTAssertFalse(id2.isEmpty)
    }
    
    // MARK: - Integration Tests
    
    func testEndToEndEncryptedCommunication() {
        // Given
        let alice = KeyExchangeManager(cryptoManager: CryptoManager())
        let bob = KeyExchangeManager(cryptoManager: CryptoManager())
        let message = "Emergency at coordinates 37.7749, -122.4194".data(using: .utf8)!
        
        // When - Key exchange
        do {
            let alicePublicKey = try alice.generateEphemeralKeyPair()
            let bobPublicKey = try bob.generateEphemeralKeyPair()
            
            let aliceSessionKey = try alice.performKeyExchange(with: bobPublicKey)
            let bobSessionKey = try bob.performKeyExchange(with: alicePublicKey)
            
            // Encrypt with Alice's key, decrypt with Bob's key
            let encrypted = try cryptoManager.encryptMessage(message, with: aliceSessionKey)
            let decrypted = try cryptoManager.decryptMessage(encrypted, with: bobSessionKey)
            
            // Then
            XCTAssertEqual(message, decrypted)
        } catch {
            XCTFail("End-to-end test failed: \(error)")
        }
    }
    
    func testSecurityUnderAdversarialConditions() {
        // Given
        let legitimateKey = SymmetricKey(size: .bits256)
        let attackerKey = SymmetricKey(size: .bits256)
        let sensitiveData = "Patient has severe allergic reaction to penicillin".data(using: .utf8)!
        
        // When
        do {
            let encrypted = try cryptoManager.encryptMessage(sensitiveData, with: legitimateKey)
            
            // Attacker tries to decrypt with wrong key
            XCTAssertThrowsError(try cryptoManager.decryptMessage(encrypted, with: attackerKey))
            
            // Attacker tries to modify ciphertext
            var modifiedEncrypted = encrypted
            modifiedEncrypted.ciphertext[0] ^= 0x01 // Flip one bit
            XCTAssertThrowsError(try cryptoManager.decryptMessage(modifiedEncrypted, with: legitimateKey))
            
        } catch {
            XCTFail("Adversarial test setup failed: \(error)")
        }
    }
    
    // MARK: - Performance Tests
    
    func testEncryptionPerformance() {
        let message = Data(repeating: 0x42, count: 1024) // 1KB message
        let key = SymmetricKey(size: .bits256)
        
        measure {
            do {
                _ = try cryptoManager.encryptMessage(message, with: key)
            } catch {
                XCTFail("Performance test failed: \(error)")
            }
        }
    }
    
    func testKeyExchangePerformance() {
        measure {
            do {
                let manager = KeyExchangeManager(cryptoManager: cryptoManager)
                _ = try manager.generateEphemeralKeyPair()
            } catch {
                XCTFail("Key exchange performance test failed: \(error)")
            }
        }
    }
}
