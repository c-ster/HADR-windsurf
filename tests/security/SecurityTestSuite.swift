import XCTest
import CryptoKit
@testable import HADRBeacon

/// Comprehensive security testing suite for HADR Beacon App
/// Validates cryptographic operations, key exchange, and security protocols
class SecurityTestSuite: XCTestCase {
    
    // MARK: - Test Components
    
    private var cryptoManager: CryptoManager!
    private var keyExchangeManager: KeyExchangeManager!
    private var authManager: AuthenticationManager!
    private var privacyManager: PrivacyManager!
    
    // MARK: - Setup
    
    override func setUp() {
        super.setUp()
        cryptoManager = CryptoManager()
        keyExchangeManager = KeyExchangeManager(cryptoManager: cryptoManager)
        authManager = AuthenticationManager(cryptoManager: cryptoManager)
        privacyManager = PrivacyManager(cryptoManager: cryptoManager)
    }
    
    override func tearDown() {
        cryptoManager = nil
        keyExchangeManager = nil
        authManager = nil
        privacyManager = nil
        super.tearDown()
    }
    
    // MARK: - Cryptographic Tests
    
    func testAESEncryptionDecryption() {
        // Test AES-256-GCM encryption/decryption
        let testData = "Emergency test message".data(using: .utf8)!
        let key = SymmetricKey(size: .bits256)
        
        do {
            // Encrypt
            let encryptedMessage = try cryptoManager.encryptMessage(testData, with: key)
            
            // Verify encrypted data is different
            XCTAssertNotEqual(encryptedMessage.data, testData)
            XCTAssertEqual(encryptedMessage.iv.count, 12) // GCM IV size
            XCTAssertEqual(encryptedMessage.tag.count, 16) // GCM tag size
            
            // Decrypt
            let decryptedData = try cryptoManager.decryptMessage(encryptedMessage, with: key)
            
            // Verify decryption success
            XCTAssertEqual(decryptedData, testData)
            
        } catch {
            XCTFail("AES encryption/decryption failed: \(error)")
        }
    }
    
    func testHMACSignatureVerification() {
        // Test HMAC-SHA256 signature creation and verification
        let testData = "Test signature data".data(using: .utf8)!
        let key = SymmetricKey(size: .bits256)
        
        // Create signature
        let signature = cryptoManager.createSignature(for: testData, with: key)
        XCTAssertEqual(signature.count, 32) // SHA256 output size
        
        // Verify correct signature
        let isValid = cryptoManager.verifySignature(for: testData, signature: signature, with: key)
        XCTAssertTrue(isValid)
        
        // Test with wrong data
        let wrongData = "Wrong data".data(using: .utf8)!
        let isInvalid = cryptoManager.verifySignature(for: wrongData, signature: signature, with: key)
        XCTAssertFalse(isInvalid)
        
        // Test with wrong key
        let wrongKey = SymmetricKey(size: .bits256)
        let isInvalidKey = cryptoManager.verifySignature(for: testData, signature: signature, with: wrongKey)
        XCTAssertFalse(isInvalidKey)
    }
    
    func testSecureRandomGeneration() {
        // Test secure random byte generation
        let randomBytes1 = cryptoManager.generateSecureRandomBytes(count: 32)
        let randomBytes2 = cryptoManager.generateSecureRandomBytes(count: 32)
        
        XCTAssertEqual(randomBytes1.count, 32)
        XCTAssertEqual(randomBytes2.count, 32)
        XCTAssertNotEqual(randomBytes1, randomBytes2) // Should be different
    }
    
    func testMasterKeyManagement() {
        // Test master key creation and retrieval
        do {
            // Create master key
            let masterKey1 = try cryptoManager.getOrCreateMasterKey()
            XCTAssertNotNil(masterKey1)
            
            // Retrieve same master key
            let masterKey2 = try cryptoManager.getOrCreateMasterKey()
            XCTAssertEqual(masterKey1.withUnsafeBytes { Data($0) },
                          masterKey2.withUnsafeBytes { Data($0) })
            
        } catch {
            XCTFail("Master key management failed: \(error)")
        }
    }
    
    // MARK: - Key Exchange Tests
    
    func testECDHKeyExchange() {
        // Test ECDH key exchange between two parties
        let alice = KeyExchangeManager(cryptoManager: cryptoManager)
        let bob = KeyExchangeManager(cryptoManager: cryptoManager)
        
        do {
            // Generate key pairs
            let alicePublicKey = try alice.generateEphemeralKeyPair()
            let bobPublicKey = try bob.generateEphemeralKeyPair()
            
            XCTAssertEqual(alicePublicKey.count, 65) // Uncompressed P-256 public key
            XCTAssertEqual(bobPublicKey.count, 65)
            
            // Perform key exchange
            let aliceSessionKey = try alice.performKeyExchange(with: bobPublicKey)
            let bobSessionKey = try bob.performKeyExchange(with: alicePublicKey)
            
            // Verify both parties derived the same session key
            XCTAssertEqual(aliceSessionKey.withUnsafeBytes { Data($0) },
                          bobSessionKey.withUnsafeBytes { Data($0) })
            
        } catch {
            XCTFail("ECDH key exchange failed: \(error)")
        }
    }
    
    func testKeyConfirmation() {
        // Test challenge-response key confirmation
        let alice = KeyExchangeManager(cryptoManager: cryptoManager)
        let bob = KeyExchangeManager(cryptoManager: cryptoManager)
        
        do {
            // Perform key exchange
            let alicePublicKey = try alice.generateEphemeralKeyPair()
            let bobPublicKey = try bob.generateEphemeralKeyPair()
            
            let aliceSessionKey = try alice.performKeyExchange(with: bobPublicKey)
            let bobSessionKey = try bob.performKeyExchange(with: alicePublicKey)
            
            // Test key confirmation
            let challenge = cryptoManager.generateSecureRandomBytes(count: 32)
            let aliceResponse = try alice.createKeyConfirmation(for: challenge)
            let bobResponse = try bob.createKeyConfirmation(for: challenge)
            
            // Verify confirmations
            XCTAssertTrue(alice.verifyKeyConfirmation(challenge: challenge, response: aliceResponse))
            XCTAssertTrue(bob.verifyKeyConfirmation(challenge: challenge, response: bobResponse))
            
            // Cross-verify (should work since same session key)
            XCTAssertTrue(alice.verifyKeyConfirmation(challenge: challenge, response: bobResponse))
            XCTAssertTrue(bob.verifyKeyConfirmation(challenge: challenge, response: aliceResponse))
            
        } catch {
            XCTFail("Key confirmation failed: \(error)")
        }
    }
    
    // MARK: - Privacy Tests
    
    func testUUIDRotation() {
        // Test rotating UUID generation
        let timestamp1 = Date().timeIntervalSince1970
        let timestamp2 = timestamp1 + 900 // 15 minutes later
        
        do {
            let uuid1 = try privacyManager.generateRotatingUUID(for: timestamp1)
            let uuid2 = try privacyManager.generateRotatingUUID(for: timestamp2)
            
            // UUIDs should be different for different time periods
            XCTAssertNotEqual(uuid1, uuid2)
            
            // Same timestamp should generate same UUID
            let uuid1_repeat = try privacyManager.generateRotatingUUID(for: timestamp1)
            XCTAssertEqual(uuid1, uuid1_repeat)
            
        } catch {
            XCTFail("UUID rotation failed: \(error)")
        }
    }
    
    func testTimingJitter() {
        // Test timing jitter for traffic analysis prevention
        let baseInterval: TimeInterval = 1.0
        let jitteredIntervals = (0..<100).map { _ in
            privacyManager.addTimingJitter(to: baseInterval)
        }
        
        // All intervals should be within reasonable range
        for interval in jitteredIntervals {
            XCTAssertGreaterThan(interval, baseInterval * 0.8)
            XCTAssertLessThan(interval, baseInterval * 1.2)
        }
        
        // Should have some variation
        let uniqueIntervals = Set(jitteredIntervals.map { Int($0 * 1000) })
        XCTAssertGreaterThan(uniqueIntervals.count, 10)
    }
    
    // MARK: - Authentication Tests
    
    func testAppSignatureGeneration() {
        // Test app signature creation for BLE advertisements
        let testData = "BLE advertisement data".data(using: .utf8)!
        
        let signature = authManager.createAppSignature(for: testData)
        XCTAssertEqual(signature.count, 4) // Truncated signature for BLE
        
        // Verify signature is deterministic
        let signature2 = authManager.createAppSignature(for: testData)
        XCTAssertEqual(signature, signature2)
        
        // Different data should produce different signature
        let differentData = "Different data".data(using: .utf8)!
        let differentSignature = authManager.createAppSignature(for: differentData)
        XCTAssertNotEqual(signature, differentSignature)
    }
    
    func testMessageAuthentication() {
        // Test message authentication with timestamps
        let messageData = "Emergency message".data(using: .utf8)!
        let timestamp = Date().timeIntervalSince1970
        
        do {
            let authCode = try authManager.createMessageAuthentication(
                for: messageData,
                timestamp: timestamp,
                sequenceNumber: 1
            )
            
            // Verify authentication
            let isValid = authManager.verifyMessageAuthentication(
                for: messageData,
                authCode: authCode,
                timestamp: timestamp,
                sequenceNumber: 1
            )
            XCTAssertTrue(isValid)
            
            // Test with wrong sequence number
            let isInvalidSeq = authManager.verifyMessageAuthentication(
                for: messageData,
                authCode: authCode,
                timestamp: timestamp,
                sequenceNumber: 2
            )
            XCTAssertFalse(isInvalidSeq)
            
        } catch {
            XCTFail("Message authentication failed: \(error)")
        }
    }
    
    func testAntiReplayProtection() {
        // Test sequence number validation for replay protection
        let messageData = "Test message".data(using: .utf8)!
        let deviceID = "test-device"
        
        // First message should be accepted
        XCTAssertTrue(authManager.validateSequenceNumber(1, for: deviceID))
        
        // Higher sequence number should be accepted
        XCTAssertTrue(authManager.validateSequenceNumber(2, for: deviceID))
        XCTAssertTrue(authManager.validateSequenceNumber(5, for: deviceID))
        
        // Lower sequence number should be rejected (replay attack)
        XCTAssertFalse(authManager.validateSequenceNumber(3, for: deviceID))
        XCTAssertFalse(authManager.validateSequenceNumber(1, for: deviceID))
        
        // Same sequence number should be rejected
        XCTAssertFalse(authManager.validateSequenceNumber(5, for: deviceID))
    }
    
    // MARK: - Performance Tests
    
    func testEncryptionPerformance() {
        // Test encryption performance for emergency scenarios
        let testData = Data(repeating: 0x42, count: 1024) // 1KB test data
        let key = SymmetricKey(size: .bits256)
        
        measure {
            for _ in 0..<100 {
                do {
                    let _ = try cryptoManager.encryptMessage(testData, with: key)
                } catch {
                    XCTFail("Encryption failed: \(error)")
                }
            }
        }
    }
    
    func testKeyExchangePerformance() {
        // Test key exchange performance
        measure {
            for _ in 0..<10 {
                do {
                    let alice = KeyExchangeManager(cryptoManager: cryptoManager)
                    let bob = KeyExchangeManager(cryptoManager: cryptoManager)
                    
                    let alicePublicKey = try alice.generateEphemeralKeyPair()
                    let bobPublicKey = try bob.generateEphemeralKeyPair()
                    
                    let _ = try alice.performKeyExchange(with: bobPublicKey)
                    let _ = try bob.performKeyExchange(with: alicePublicKey)
                } catch {
                    XCTFail("Key exchange failed: \(error)")
                }
            }
        }
    }
    
    func testUUIDGenerationPerformance() {
        // Test UUID generation performance
        measure {
            for _ in 0..<1000 {
                do {
                    let timestamp = Date().timeIntervalSince1970
                    let _ = try privacyManager.generateRotatingUUID(for: timestamp)
                } catch {
                    XCTFail("UUID generation failed: \(error)")
                }
            }
        }
    }
    
    // MARK: - Security Attack Tests
    
    func testEncryptionWithWrongKey() {
        // Test that decryption fails with wrong key
        let testData = "Secret message".data(using: .utf8)!
        let correctKey = SymmetricKey(size: .bits256)
        let wrongKey = SymmetricKey(size: .bits256)
        
        do {
            let encryptedMessage = try cryptoManager.encryptMessage(testData, with: correctKey)
            
            // Should fail with wrong key
            XCTAssertThrowsError(try cryptoManager.decryptMessage(encryptedMessage, with: wrongKey))
            
        } catch {
            XCTFail("Encryption test setup failed: \(error)")
        }
    }
    
    func testTamperedCiphertext() {
        // Test that tampered ciphertext is detected
        let testData = "Important message".data(using: .utf8)!
        let key = SymmetricKey(size: .bits256)
        
        do {
            var encryptedMessage = try cryptoManager.encryptMessage(testData, with: key)
            
            // Tamper with the ciphertext
            encryptedMessage.data[0] ^= 0x01
            
            // Should fail authentication
            XCTAssertThrowsError(try cryptoManager.decryptMessage(encryptedMessage, with: key))
            
        } catch {
            XCTFail("Tamper test setup failed: \(error)")
        }
    }
    
    func testTamperedAuthTag() {
        // Test that tampered authentication tag is detected
        let testData = "Authenticated message".data(using: .utf8)!
        let key = SymmetricKey(size: .bits256)
        
        do {
            var encryptedMessage = try cryptoManager.encryptMessage(testData, with: key)
            
            // Tamper with the authentication tag
            encryptedMessage.tag[0] ^= 0x01
            
            // Should fail authentication
            XCTAssertThrowsError(try cryptoManager.decryptMessage(encryptedMessage, with: key))
            
        } catch {
            XCTFail("Auth tag tamper test setup failed: \(error)")
        }
    }
    
    func testTimestampValidation() {
        // Test that old timestamps are rejected
        let messageData = "Time-sensitive message".data(using: .utf8)!
        let oldTimestamp = Date().timeIntervalSince1970 - 400 // 6+ minutes ago
        
        do {
            let authCode = try authManager.createMessageAuthentication(
                for: messageData,
                timestamp: oldTimestamp,
                sequenceNumber: 1
            )
            
            // Should reject old timestamp
            let isValid = authManager.verifyMessageAuthentication(
                for: messageData,
                authCode: authCode,
                timestamp: oldTimestamp,
                sequenceNumber: 1
            )
            XCTAssertFalse(isValid)
            
        } catch {
            XCTFail("Timestamp validation test failed: \(error)")
        }
    }
    
    // MARK: - Integration Tests
    
    func testEndToEndEncryption() {
        // Test complete end-to-end encryption workflow
        let alice = KeyExchangeManager(cryptoManager: cryptoManager)
        let bob = KeyExchangeManager(cryptoManager: cryptoManager)
        
        do {
            // Key exchange
            let alicePublicKey = try alice.generateEphemeralKeyPair()
            let bobPublicKey = try bob.generateEphemeralKeyPair()
            
            let aliceSessionKey = try alice.performKeyExchange(with: bobPublicKey)
            let bobSessionKey = try bob.performKeyExchange(with: alicePublicKey)
            
            // Message encryption/decryption
            let emergencyMessage = "EMERGENCY: Need immediate assistance at location 37.7749,-122.4194"
            let messageData = emergencyMessage.data(using: .utf8)!
            
            // Alice encrypts message
            let encryptedMessage = try cryptoManager.encryptMessage(messageData, with: aliceSessionKey)
            
            // Bob decrypts message
            let decryptedData = try cryptoManager.decryptMessage(encryptedMessage, with: bobSessionKey)
            let decryptedMessage = String(data: decryptedData, encoding: .utf8)
            
            XCTAssertEqual(decryptedMessage, emergencyMessage)
            
        } catch {
            XCTFail("End-to-end encryption failed: \(error)")
        }
    }
    
    func testSecurityFrameworkIntegration() {
        // Test integration between all security components
        let deviceID = "test-device-001"
        let timestamp = Date().timeIntervalSince1970
        
        do {
            // Generate rotating UUID
            let uuid = try privacyManager.generateRotatingUUID(for: timestamp)
            
            // Create BLE advertisement data
            let adData = uuid.data + Data([0x80, 0xFF, 0x01, 0x00]) // Emergency status + battery + capabilities
            
            // Create app signature
            let signature = authManager.createAppSignature(for: adData)
            
            // Verify signature
            let verificationData = adData + signature
            let isValid = authManager.verifyAppSignature(for: verificationData)
            XCTAssertTrue(isValid)
            
            // Test with tampered data
            var tamperedData = verificationData
            tamperedData[0] ^= 0x01
            let isInvalid = authManager.verifyAppSignature(for: tamperedData)
            XCTAssertFalse(isInvalid)
            
        } catch {
            XCTFail("Security framework integration failed: \(error)")
        }
    }
}

// MARK: - Test Utilities

extension SecurityTestSuite {
    
    /// Helper to generate test emergency data
    private func createTestEmergencyData() -> Data {
        let emergencyInfo = [
            "type": "medical",
            "severity": "critical",
            "description": "Heart attack victim needs immediate assistance",
            "location": ["lat": 37.7749, "lng": -122.4194],
            "timestamp": Date().timeIntervalSince1970
        ] as [String: Any]
        
        return try! JSONSerialization.data(withJSONObject: emergencyInfo)
    }
    
    /// Helper to measure execution time
    private func measureExecutionTime<T>(_ operation: () throws -> T) rethrows -> (result: T, time: TimeInterval) {
        let startTime = CFAbsoluteTimeGetCurrent()
        let result = try operation()
        let timeElapsed = CFAbsoluteTimeGetCurrent() - startTime
        return (result, timeElapsed)
    }
}
