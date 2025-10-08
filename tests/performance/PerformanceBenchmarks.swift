import XCTest
import CryptoKit
@testable import HADRBeacon

/// Performance benchmarking suite for HADR Beacon App
/// Validates performance targets for emergency scenarios
class PerformanceBenchmarks: XCTestCase {
    
    // MARK: - Performance Targets
    
    private struct PerformanceTargets {
        static let emergencyActivationTime: TimeInterval = 2.0 // <2 seconds
        static let deviceDiscoveryTime: TimeInterval = 5.0 // <5 seconds
        static let connectionEstablishmentTime: TimeInterval = 10.0 // <10 seconds
        static let messageDeliveryTime: TimeInterval = 1.0 // <1 second
        static let encryptionTime: TimeInterval = 0.01 // <10ms for 1KB
        static let keyExchangeTime: TimeInterval = 0.1 // <100ms
        static let uuidGenerationTime: TimeInterval = 0.001 // <1ms
        static let batteryLifeHours: TimeInterval = 24.0 // >24 hours
    }
    
    // MARK: - Test Components
    
    private var cryptoManager: CryptoManager!
    private var keyExchangeManager: KeyExchangeManager!
    private var authManager: AuthenticationManager!
    private var privacyManager: PrivacyManager!
    private var bleManager: BLEManager!
    private var multipeerManager: MultipeerManager!
    
    // MARK: - Setup
    
    override func setUp() {
        super.setUp()
        setupManagers()
    }
    
    override func tearDown() {
        cleanupManagers()
        super.tearDown()
    }
    
    private func setupManagers() {
        cryptoManager = CryptoManager()
        keyExchangeManager = KeyExchangeManager(cryptoManager: cryptoManager)
        authManager = AuthenticationManager(cryptoManager: cryptoManager)
        privacyManager = PrivacyManager(cryptoManager: cryptoManager)
        
        bleManager = BLEManager(
            cryptoManager: cryptoManager,
            privacyManager: privacyManager,
            authManager: authManager
        )
        
        multipeerManager = MultipeerManager(
            cryptoManager: cryptoManager,
            keyExchangeManager: keyExchangeManager,
            authManager: authManager
        )
    }
    
    private func cleanupManagers() {
        bleManager?.stopAdvertising()
        bleManager?.stopScanning()
        multipeerManager?.disconnectAll()
        multipeerManager?.stopAdvertising()
        multipeerManager?.stopBrowsing()
    }
    
    // MARK: - Emergency Activation Performance
    
    func testEmergencyActivationTime() {
        // Test emergency beacon activation time (target: <2 seconds)
        let activationTimes = measureMultiple(iterations: 10) {
            // Simulate complete emergency activation workflow
            let startTime = CFAbsoluteTimeGetCurrent()
            
            // Step 1: Initialize security components (should be pre-initialized)
            let _ = cryptoManager.getMasterKey()
            
            // Step 2: Generate rotating UUID
            let timestamp = Date().timeIntervalSince1970
            let _ = try! privacyManager.generateRotatingUUID(for: timestamp)
            
            // Step 3: Create BLE advertisement
            let emergencyStatus = EmergencyStatus.critical
            let batteryLevel: Float = 0.8
            
            // Step 4: Start BLE advertising
            bleManager.startAdvertising(emergencyStatus: emergencyStatus, batteryLevel: batteryLevel)
            
            let endTime = CFAbsoluteTimeGetCurrent()
            return endTime - startTime
        }
        
        let averageTime = activationTimes.reduce(0, +) / Double(activationTimes.count)
        let maxTime = activationTimes.max() ?? 0
        
        print("Emergency Activation Performance:")
        print("  Average time: \(String(format: "%.3f", averageTime))s")
        print("  Maximum time: \(String(format: "%.3f", maxTime))s")
        print("  Target: <\(PerformanceTargets.emergencyActivationTime)s")
        
        XCTAssertLessThan(averageTime, PerformanceTargets.emergencyActivationTime,
                         "Emergency activation too slow: \(averageTime)s > \(PerformanceTargets.emergencyActivationTime)s")
        XCTAssertLessThan(maxTime, PerformanceTargets.emergencyActivationTime * 1.5,
                         "Maximum activation time too slow: \(maxTime)s")
    }
    
    func testBLEAdvertisementCreationTime() {
        // Test BLE advertisement packet creation time
        measure {
            for _ in 0..<1000 {
                let serviceUUID = UUID()
                let emergencyStatus = EmergencyStatus.critical
                let batteryLevel: UInt8 = 200
                let capabilities = DeviceCapabilities(
                    multipeerConnectivity: true,
                    textComm: true,
                    locationServices: true
                )
                
                // Create service data
                let serviceDataWithoutSig = Data([
                    emergencyStatus.rawValue,
                    batteryLevel,
                    capabilities.rawValue,
                    0
                ])
                
                // Create signature
                var signatureInput = serviceUUID.data
                signatureInput.append(serviceDataWithoutSig)
                let _ = authManager.createAppSignature(for: signatureInput)
                
                // Create packet
                let _ = BLEPacket(
                    serviceUUID: serviceUUID,
                    emergencyStatus: emergencyStatus,
                    batteryLevel: batteryLevel,
                    capabilities: capabilities,
                    signature: Data(repeating: 0, count: 4),
                    txPower: 0
                )
            }
        }
    }
    
    // MARK: - Cryptographic Performance
    
    func testEncryptionPerformance() {
        // Test AES-256-GCM encryption performance (target: <10ms for 1KB)
        let testSizes = [256, 512, 1024, 2048, 4096] // bytes
        let key = SymmetricKey(size: .bits256)
        
        for size in testSizes {
            let testData = Data(repeating: 0x42, count: size)
            
            let encryptionTimes = measureMultiple(iterations: 100) {
                let startTime = CFAbsoluteTimeGetCurrent()
                let _ = try! cryptoManager.encryptMessage(testData, with: key)
                let endTime = CFAbsoluteTimeGetCurrent()
                return endTime - startTime
            }
            
            let averageTime = encryptionTimes.reduce(0, +) / Double(encryptionTimes.count)
            
            print("Encryption Performance (\(size) bytes):")
            print("  Average time: \(String(format: "%.3f", averageTime * 1000))ms")
            
            if size == 1024 {
                XCTAssertLessThan(averageTime, PerformanceTargets.encryptionTime,
                                 "1KB encryption too slow: \(averageTime * 1000)ms > \(PerformanceTargets.encryptionTime * 1000)ms")
            }
        }
    }
    
    func testDecryptionPerformance() {
        // Test AES-256-GCM decryption performance
        let testData = Data(repeating: 0x42, count: 1024) // 1KB
        let key = SymmetricKey(size: .bits256)
        let encryptedMessage = try! cryptoManager.encryptMessage(testData, with: key)
        
        measure {
            for _ in 0..<100 {
                let _ = try! cryptoManager.decryptMessage(encryptedMessage, with: key)
            }
        }
    }
    
    func testKeyExchangePerformance() {
        // Test ECDH key exchange performance (target: <100ms)
        let keyExchangeTimes = measureMultiple(iterations: 50) {
            let startTime = CFAbsoluteTimeGetCurrent()
            
            let alice = KeyExchangeManager(cryptoManager: cryptoManager)
            let bob = KeyExchangeManager(cryptoManager: cryptoManager)
            
            let alicePublicKey = try! alice.generateEphemeralKeyPair()
            let bobPublicKey = try! bob.generateEphemeralKeyPair()
            
            let _ = try! alice.performKeyExchange(with: bobPublicKey)
            let _ = try! bob.performKeyExchange(with: alicePublicKey)
            
            let endTime = CFAbsoluteTimeGetCurrent()
            return endTime - startTime
        }
        
        let averageTime = keyExchangeTimes.reduce(0, +) / Double(keyExchangeTimes.count)
        let maxTime = keyExchangeTimes.max() ?? 0
        
        print("Key Exchange Performance:")
        print("  Average time: \(String(format: "%.3f", averageTime * 1000))ms")
        print("  Maximum time: \(String(format: "%.3f", maxTime * 1000))ms")
        print("  Target: <\(PerformanceTargets.keyExchangeTime * 1000)ms")
        
        XCTAssertLessThan(averageTime, PerformanceTargets.keyExchangeTime,
                         "Key exchange too slow: \(averageTime * 1000)ms > \(PerformanceTargets.keyExchangeTime * 1000)ms")
    }
    
    func testUUIDGenerationPerformance() {
        // Test rotating UUID generation performance (target: <1ms)
        let uuidTimes = measureMultiple(iterations: 1000) {
            let startTime = CFAbsoluteTimeGetCurrent()
            let timestamp = Date().timeIntervalSince1970
            let _ = try! privacyManager.generateRotatingUUID(for: timestamp)
            let endTime = CFAbsoluteTimeGetCurrent()
            return endTime - startTime
        }
        
        let averageTime = uuidTimes.reduce(0, +) / Double(uuidTimes.count)
        let maxTime = uuidTimes.max() ?? 0
        
        print("UUID Generation Performance:")
        print("  Average time: \(String(format: "%.3f", averageTime * 1000))ms")
        print("  Maximum time: \(String(format: "%.3f", maxTime * 1000))ms")
        print("  Target: <\(PerformanceTargets.uuidGenerationTime * 1000)ms")
        
        XCTAssertLessThan(averageTime, PerformanceTargets.uuidGenerationTime,
                         "UUID generation too slow: \(averageTime * 1000)ms > \(PerformanceTargets.uuidGenerationTime * 1000)ms")
    }
    
    // MARK: - Message Processing Performance
    
    func testP2PMessageProcessingPerformance() {
        // Test P2P message creation and processing performance
        let emergencyData = EmergencyDataPayload(
            emergencyType: .medical,
            severity: .critical,
            description: "Performance test emergency message",
            location: LocationData(
                latitude: 37.7749,
                longitude: -122.4194,
                accuracy: 5.0,
                timestamp: Date().timeIntervalSince1970
            ),
            victimCount: 1,
            timestamp: Date().timeIntervalSince1970
        )
        
        let sessionKey = SymmetricKey(size: .bits256)
        
        measure {
            for i in 0..<100 {
                do {
                    // Create message
                    let payloadData = try emergencyData.serialize()
                    let message = try P2PMessage(
                        type: .emergencyData,
                        payload: payloadData,
                        senderID: "test-device",
                        sequenceNumber: UInt32(i + 1)
                    )
                    
                    // Encrypt
                    let encryptedData = try message.serialize(using: sessionKey, cryptoManager: cryptoManager)
                    
                    // Decrypt
                    let _ = try P2PMessage.deserialize(from: encryptedData, using: sessionKey, cryptoManager: cryptoManager)
                    
                } catch {
                    XCTFail("Message processing failed: \(error)")
                }
            }
        }
    }
    
    func testBLEPacketProcessingPerformance() {
        // Test BLE packet validation performance
        let testPackets = (0..<100).map { i in
            createTestBLEPacket(deviceID: "device-\(i)")
        }
        
        measure {
            for packet in testPackets {
                let _ = packet.validate(using: cryptoManager)
                let serialized = packet.serialize()
                let _ = BLEPacket.deserialize(from: serialized)
            }
        }
    }
    
    // MARK: - Memory Performance
    
    func testMemoryUsageUnderLoad() {
        // Test memory usage with multiple concurrent operations
        let initialMemory = getMemoryUsage()
        
        // Create multiple managers and perform operations
        var managers: [(CryptoManager, KeyExchangeManager, AuthenticationManager)] = []
        
        for _ in 0..<10 {
            let crypto = CryptoManager()
            let keyExchange = KeyExchangeManager(cryptoManager: crypto)
            let auth = AuthenticationManager(cryptoManager: crypto)
            managers.append((crypto, keyExchange, auth))
        }
        
        // Perform operations
        for (crypto, keyExchange, auth) in managers {
            let testData = Data(repeating: 0x42, count: 1024)
            let key = SymmetricKey(size: .bits256)
            
            let _ = try! crypto.encryptMessage(testData, with: key)
            let _ = try! keyExchange.generateEphemeralKeyPair()
            let _ = auth.createAppSignature(for: testData)
        }
        
        let peakMemory = getMemoryUsage()
        let memoryIncrease = peakMemory - initialMemory
        
        print("Memory Usage:")
        print("  Initial: \(initialMemory / 1024 / 1024)MB")
        print("  Peak: \(peakMemory / 1024 / 1024)MB")
        print("  Increase: \(memoryIncrease / 1024 / 1024)MB")
        
        // Clean up
        managers.removeAll()
        
        let finalMemory = getMemoryUsage()
        let memoryLeak = finalMemory - initialMemory
        
        print("  Final: \(finalMemory / 1024 / 1024)MB")
        print("  Potential leak: \(memoryLeak / 1024 / 1024)MB")
        
        // Memory increase should be reasonable (less than 50MB for 10 managers)
        XCTAssertLessThan(memoryIncrease, 50 * 1024 * 1024, "Memory usage too high: \(memoryIncrease / 1024 / 1024)MB")
        
        // Memory leak should be minimal (less than 5MB)
        XCTAssertLessThan(memoryLeak, 5 * 1024 * 1024, "Potential memory leak: \(memoryLeak / 1024 / 1024)MB")
    }
    
    // MARK: - Battery Performance Simulation
    
    func testBatteryOptimizedPerformance() {
        // Test performance under battery optimization constraints
        let batteryLevels: [Float] = [1.0, 0.8, 0.6, 0.4, 0.2, 0.1]
        
        for batteryLevel in batteryLevels {
            print("Testing performance at \(Int(batteryLevel * 100))% battery:")
            
            // Adjust power settings
            bleManager.adjustPowerSettings(batteryLevel: batteryLevel)
            
            // Test BLE operations
            let bleStartTime = CFAbsoluteTimeGetCurrent()
            bleManager.startAdvertising(emergencyStatus: .critical, batteryLevel: batteryLevel)
            let bleTime = CFAbsoluteTimeGetCurrent() - bleStartTime
            
            print("  BLE activation: \(String(format: "%.3f", bleTime * 1000))ms")
            
            // Test crypto operations (should not be affected by battery level)
            let cryptoTimes = measureMultiple(iterations: 10) {
                let testData = Data(repeating: 0x42, count: 1024)
                let key = SymmetricKey(size: .bits256)
                
                let startTime = CFAbsoluteTimeGetCurrent()
                let _ = try! cryptoManager.encryptMessage(testData, with: key)
                let endTime = CFAbsoluteTimeGetCurrent()
                return endTime - startTime
            }
            
            let avgCryptoTime = cryptoTimes.reduce(0, +) / Double(cryptoTimes.count)
            print("  Encryption: \(String(format: "%.3f", avgCryptoTime * 1000))ms")
            
            bleManager.stopAdvertising()
        }
    }
    
    // MARK: - Stress Testing
    
    func testHighLoadPerformance() {
        // Test performance under high load conditions
        let concurrentOperations = 50
        let group = DispatchGroup()
        var operationTimes: [TimeInterval] = []
        let operationTimesLock = NSLock()
        
        for i in 0..<concurrentOperations {
            group.enter()
            
            DispatchQueue.global().async {
                let startTime = CFAbsoluteTimeGetCurrent()
                
                // Perform multiple operations concurrently
                let crypto = CryptoManager()
                let keyExchange = KeyExchangeManager(cryptoManager: crypto)
                let auth = AuthenticationManager(cryptoManager: crypto)
                
                do {
                    // Crypto operations
                    let testData = Data(repeating: UInt8(i), count: 1024)
                    let key = SymmetricKey(size: .bits256)
                    let encrypted = try crypto.encryptMessage(testData, with: key)
                    let _ = try crypto.decryptMessage(encrypted, with: key)
                    
                    // Key exchange
                    let publicKey = try keyExchange.generateEphemeralKeyPair()
                    let _ = try keyExchange.performKeyExchange(with: publicKey)
                    
                    // Authentication
                    let _ = auth.createAppSignature(for: testData)
                    
                    let endTime = CFAbsoluteTimeGetCurrent()
                    let operationTime = endTime - startTime
                    
                    operationTimesLock.lock()
                    operationTimes.append(operationTime)
                    operationTimesLock.unlock()
                    
                } catch {
                    XCTFail("High load operation \(i) failed: \(error)")
                }
                
                group.leave()
            }
        }
        
        group.wait()
        
        let averageTime = operationTimes.reduce(0, +) / Double(operationTimes.count)
        let maxTime = operationTimes.max() ?? 0
        let minTime = operationTimes.min() ?? 0
        
        print("High Load Performance (\(concurrentOperations) concurrent operations):")
        print("  Average time: \(String(format: "%.3f", averageTime * 1000))ms")
        print("  Maximum time: \(String(format: "%.3f", maxTime * 1000))ms")
        print("  Minimum time: \(String(format: "%.3f", minTime * 1000))ms")
        
        // Under high load, operations should still complete within reasonable time
        XCTAssertLessThan(averageTime, 0.1, "High load average time too slow: \(averageTime * 1000)ms")
        XCTAssertLessThan(maxTime, 0.5, "High load maximum time too slow: \(maxTime * 1000)ms")
    }
    
    // MARK: - Utility Methods
    
    private func measureMultiple(iterations: Int, operation: () -> TimeInterval) -> [TimeInterval] {
        var times: [TimeInterval] = []
        for _ in 0..<iterations {
            times.append(operation())
        }
        return times
    }
    
    private func getMemoryUsage() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: 1) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        
        return result == KERN_SUCCESS ? info.resident_size : 0
    }
    
    private func createTestBLEPacket(deviceID: String) -> BLEPacket {
        let serviceUUID = UUID()
        let emergencyStatus = EmergencyStatus.critical
        let batteryLevel: UInt8 = 200
        let capabilities = DeviceCapabilities(
            multipeerConnectivity: true,
            textComm: true,
            locationServices: true
        )
        
        let serviceDataWithoutSig = Data([
            emergencyStatus.rawValue,
            batteryLevel,
            capabilities.rawValue,
            0
        ])
        
        var signatureInput = serviceUUID.data
        signatureInput.append(serviceDataWithoutSig)
        let signature = authManager.createAppSignature(for: signatureInput)
        
        return BLEPacket(
            serviceUUID: serviceUUID,
            emergencyStatus: emergencyStatus,
            batteryLevel: batteryLevel,
            capabilities: capabilities,
            signature: signature,
            txPower: 0
        )
    }
}
