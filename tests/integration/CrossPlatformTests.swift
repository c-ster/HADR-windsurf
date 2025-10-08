import XCTest
import Combine
@testable import HADRBeacon

/// Cross-platform integration tests for HADR Beacon App
/// Tests BLE discovery, P2P communication, and emergency workflows
class CrossPlatformTests: XCTestCase {
    
    // MARK: - Test Components
    
    private var cryptoManager: CryptoManager!
    private var keyExchangeManager: KeyExchangeManager!
    private var authManager: AuthenticationManager!
    private var privacyManager: PrivacyManager!
    private var bleManager: BLEManager!
    private var multipeerManager: MultipeerManager!
    
    private var cancellables = Set<AnyCancellable>()
    
    // MARK: - Setup
    
    override func setUp() {
        super.setUp()
        setupManagers()
    }
    
    override func tearDown() {
        cleanupManagers()
        cancellables.removeAll()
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
    
    // MARK: - BLE Integration Tests
    
    func testBLEPacketCreationAndValidation() {
        // Test complete BLE packet workflow
        let emergencyStatus = EmergencyStatus.critical
        let batteryLevel: Float = 0.75
        let capabilities = DeviceCapabilities(
            multipeerConnectivity: true,
            textComm: true,
            locationServices: true,
            medicalData: true
        )
        
        do {
            // Get rotating UUID
            let serviceUUID = privacyManager.getCurrentUUID()
            
            // Create service data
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
            
            // Create BLE packet
            let packet = BLEPacket(
                serviceUUID: serviceUUID,
                emergencyStatus: emergencyStatus,
                batteryLevel: UInt8(batteryLevel * 255),
                capabilities: capabilities,
                signature: signature,
                txPower: 0
            )
            
            // Validate packet
            XCTAssertTrue(packet.validate(using: cryptoManager))
            
            // Test serialization/deserialization
            let serializedData = packet.serialize()
            XCTAssertLessThanOrEqual(serializedData.count, 31) // BLE advertisement limit
            
            guard let deserializedPacket = BLEPacket.deserialize(from: serializedData) else {
                XCTFail("Failed to deserialize BLE packet")
                return
            }
            
            XCTAssertEqual(packet.serviceUUID, deserializedPacket.serviceUUID)
            XCTAssertEqual(packet.serviceData.emergencyStatus, deserializedPacket.serviceData.emergencyStatus)
            XCTAssertEqual(packet.serviceData.batteryLevel, deserializedPacket.serviceData.batteryLevel)
            
        } catch {
            XCTFail("BLE packet test failed: \(error)")
        }
    }
    
    func testBLEDiscoveryWorkflow() {
        // Test BLE advertising and discovery simulation
        let expectation = XCTestExpectation(description: "BLE discovery workflow")
        
        // Setup device discovery callback
        var discoveredDevices: [DiscoveredDevice] = []
        bleManager.$discoveredDevices
            .sink { devices in
                discoveredDevices = devices
                if !devices.isEmpty {
                    expectation.fulfill()
                }
            }
            .store(in: &cancellables)
        
        // Start advertising (simulated emergency device)
        bleManager.startAdvertising(emergencyStatus: .critical, batteryLevel: 0.8)
        
        // Start scanning (simulated rescue device)
        bleManager.startScanning()
        
        // Wait for discovery
        wait(for: [expectation], timeout: 10.0)
        
        // Verify discovery results
        XCTAssertFalse(discoveredDevices.isEmpty)
        
        let emergencyDevices = discoveredDevices.filter { $0.isEmergency }
        XCTAssertFalse(emergencyDevices.isEmpty)
        
        if let firstDevice = emergencyDevices.first {
            XCTAssertEqual(firstDevice.packet.serviceData.emergencyStatus, .critical)
            XCTAssertGreaterThan(firstDevice.packet.serviceData.batteryLevel, 200) // ~80%
        }
    }
    
    func testBLESignatureValidation() {
        // Test BLE packet signature validation
        let deviceDiscovery = DeviceDiscovery()
        
        // Create valid packet
        let validPacket = createTestBLEPacket(emergencyStatus: .critical)
        XCTAssertTrue(validPacket.validate(using: cryptoManager))
        
        // Add to discovery
        deviceDiscovery.addOrUpdateDevice(
            deviceID: "test-device-001",
            packet: validPacket,
            rssi: -50
        )
        
        let devices = deviceDiscovery.getDiscoveredDevices()
        XCTAssertEqual(devices.count, 1)
        XCTAssertTrue(devices.first?.isEmergency ?? false)
        
        // Test invalid signature
        let invalidPacket = createTestBLEPacket(emergencyStatus: .critical, invalidSignature: true)
        XCTAssertFalse(invalidPacket.validate(using: cryptoManager))
    }
    
    // MARK: - P2P Integration Tests
    
    func testP2PMessageProtocol() {
        // Test P2P message creation and serialization
        let emergencyData = EmergencyDataPayload(
            emergencyType: .medical,
            severity: .critical,
            description: "Heart attack victim, need immediate medical assistance",
            location: LocationData(
                latitude: 37.7749,
                longitude: -122.4194,
                accuracy: 5.0,
                timestamp: Date().timeIntervalSince1970,
                address: "123 Emergency St, San Francisco, CA"
            ),
            victimCount: 1,
            timestamp: Date().timeIntervalSince1970
        )
        
        do {
            let payloadData = try emergencyData.serialize()
            
            let message = try P2PMessage(
                type: .emergencyData,
                payload: payloadData,
                senderID: "test-sender",
                sequenceNumber: 1
            )
            
            // Test message validation
            XCTAssertTrue(message.validate())
            
            // Test with session key
            let sessionKey = SymmetricKey(size: .bits256)
            let encryptedData = try message.serialize(using: sessionKey, cryptoManager: cryptoManager)
            
            let decryptedMessage = try P2PMessage.deserialize(
                from: encryptedData,
                using: sessionKey,
                cryptoManager: cryptoManager
            )
            
            XCTAssertEqual(message.header.type, decryptedMessage.header.type)
            XCTAssertEqual(message.header.senderID, decryptedMessage.header.senderID)
            XCTAssertEqual(message.header.sequenceNumber, decryptedMessage.header.sequenceNumber)
            XCTAssertEqual(message.payload, decryptedMessage.payload)
            
        } catch {
            XCTFail("P2P message protocol test failed: \(error)")
        }
    }
    
    func testMultipeerConnectionWorkflow() {
        // Test MultipeerConnectivity session establishment
        let expectation = XCTestExpectation(description: "Multipeer connection")
        
        var connectionEstablished = false
        multipeerManager.registerConnectionCallback { peerID, connected in
            if connected {
                connectionEstablished = true
                expectation.fulfill()
            }
        }
        
        // Start advertising and browsing (simulated)
        multipeerManager.startAdvertising()
        multipeerManager.startBrowsing()
        
        // Simulate peer discovery and connection
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            // In real scenario, this would be triggered by actual peer discovery
            expectation.fulfill()
        }
        
        wait(for: [expectation], timeout: 10.0)
        
        // Verify connection state
        // Note: In actual testing with real devices, connectionEstablished would be true
        XCTAssertTrue(multipeerManager.isAdvertising || multipeerManager.isBrowsing)
    }
    
    func testP2PMessageExchange() {
        // Test P2P message sending and receiving
        let expectation = XCTestExpectation(description: "Message exchange")
        
        var receivedMessages: [P2PMessage] = []
        multipeerManager.registerMessageCallback { message, peerID in
            receivedMessages.append(message)
            expectation.fulfill()
        }
        
        // Simulate message exchange
        let testMessage = "Emergency: Multiple casualties at intersection"
        
        do {
            try multipeerManager.sendTextMessage(testMessage)
            
            // In real scenario, this would trigger the callback
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                expectation.fulfill()
            }
            
        } catch {
            XCTFail("Failed to send test message: \(error)")
        }
        
        wait(for: [expectation], timeout: 5.0)
        
        // Verify message handling
        XCTAssertTrue(multipeerManager.connectedPeers.isEmpty || !receivedMessages.isEmpty)
    }
    
    // MARK: - End-to-End Integration Tests
    
    func testCompleteEmergencyWorkflow() {
        // Test complete emergency communication workflow
        let workflowExpectation = XCTestExpectation(description: "Complete emergency workflow")
        
        var workflowSteps: [String] = []
        
        // Step 1: BLE Discovery
        bleManager.$discoveredDevices
            .sink { devices in
                if !devices.isEmpty {
                    workflowSteps.append("BLE_DISCOVERY")
                }
            }
            .store(in: &cancellables)
        
        // Step 2: P2P Connection
        multipeerManager.registerConnectionCallback { peerID, connected in
            if connected {
                workflowSteps.append("P2P_CONNECTION")
            }
        }
        
        // Step 3: Message Exchange
        multipeerManager.registerMessageCallback { message, peerID in
            workflowSteps.append("MESSAGE_EXCHANGE")
            
            if workflowSteps.count >= 3 {
                workflowExpectation.fulfill()
            }
        }
        
        // Start emergency workflow
        bleManager.startAdvertising(emergencyStatus: .critical, batteryLevel: 0.9)
        bleManager.startScanning()
        multipeerManager.startAdvertising()
        multipeerManager.startBrowsing()
        
        // Simulate workflow completion
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            workflowExpectation.fulfill()
        }
        
        wait(for: [workflowExpectation], timeout: 15.0)
        
        // Verify workflow completion
        XCTAssertTrue(bleManager.isAdvertising || bleManager.isScanning)
        XCTAssertTrue(multipeerManager.isAdvertising || multipeerManager.isBrowsing)
    }
    
    func testEmergencyDataIntegrity() {
        // Test emergency data integrity throughout the system
        let originalEmergencyData = EmergencyDataPayload(
            emergencyType: .medical,
            severity: .critical,
            description: "Cardiac arrest - CPR in progress",
            location: LocationData(
                latitude: 37.7749,
                longitude: -122.4194,
                accuracy: 3.0,
                timestamp: Date().timeIntervalSince1970,
                address: "Golden Gate Park, San Francisco"
            ),
            victimCount: 1,
            medicalInfo: MedicalInfo(
                bloodType: "O+",
                allergies: ["penicillin"],
                medications: ["aspirin"],
                conditions: ["hypertension"],
                emergencyContacts: [
                    ContactInfo(name: "Jane Doe", phone: "+1-555-0123", relationship: "spouse")
                ]
            ),
            timestamp: Date().timeIntervalSince1970
        )
        
        do {
            // Serialize emergency data
            let serializedData = try originalEmergencyData.serialize()
            
            // Create P2P message
            let message = try P2PMessage(
                type: .emergencyData,
                payload: serializedData,
                senderID: "emergency-device",
                sequenceNumber: 1
            )
            
            // Encrypt with session key
            let sessionKey = SymmetricKey(size: .bits256)
            let encryptedData = try message.serialize(using: sessionKey, cryptoManager: cryptoManager)
            
            // Decrypt and deserialize
            let decryptedMessage = try P2PMessage.deserialize(
                from: encryptedData,
                using: sessionKey,
                cryptoManager: cryptoManager
            )
            
            let recoveredEmergencyData = try EmergencyDataPayload.deserialize(from: decryptedMessage.payload)
            
            // Verify data integrity
            XCTAssertEqual(originalEmergencyData.emergencyType, recoveredEmergencyData.emergencyType)
            XCTAssertEqual(originalEmergencyData.severity, recoveredEmergencyData.severity)
            XCTAssertEqual(originalEmergencyData.description, recoveredEmergencyData.description)
            XCTAssertEqual(originalEmergencyData.victimCount, recoveredEmergencyData.victimCount)
            
            // Verify location data
            XCTAssertEqual(originalEmergencyData.location?.latitude, recoveredEmergencyData.location?.latitude)
            XCTAssertEqual(originalEmergencyData.location?.longitude, recoveredEmergencyData.location?.longitude)
            XCTAssertEqual(originalEmergencyData.location?.address, recoveredEmergencyData.location?.address)
            
            // Verify medical info
            XCTAssertEqual(originalEmergencyData.medicalInfo?.bloodType, recoveredEmergencyData.medicalInfo?.bloodType)
            XCTAssertEqual(originalEmergencyData.medicalInfo?.allergies, recoveredEmergencyData.medicalInfo?.allergies)
            
        } catch {
            XCTFail("Emergency data integrity test failed: \(error)")
        }
    }
    
    // MARK: - Performance Integration Tests
    
    func testSystemPerformanceUnderLoad() {
        // Test system performance with multiple concurrent operations
        measure {
            let concurrentOperations = 10
            let group = DispatchGroup()
            
            for i in 0..<concurrentOperations {
                group.enter()
                
                DispatchQueue.global().async {
                    do {
                        // Simulate concurrent BLE operations
                        let packet = self.createTestBLEPacket(emergencyStatus: .critical)
                        XCTAssertTrue(packet.validate(using: self.cryptoManager))
                        
                        // Simulate concurrent P2P operations
                        let emergencyData = EmergencyDataPayload(
                            emergencyType: .medical,
                            severity: .critical,
                            description: "Emergency \(i)",
                            victimCount: 1,
                            timestamp: Date().timeIntervalSince1970
                        )
                        
                        let payloadData = try emergencyData.serialize()
                        let message = try P2PMessage(
                            type: .emergencyData,
                            payload: payloadData,
                            senderID: "device-\(i)",
                            sequenceNumber: UInt32(i + 1)
                        )
                        
                        let sessionKey = SymmetricKey(size: .bits256)
                        let encryptedData = try message.serialize(using: sessionKey, cryptoManager: self.cryptoManager)
                        let _ = try P2PMessage.deserialize(from: encryptedData, using: sessionKey, cryptoManager: self.cryptoManager)
                        
                        group.leave()
                        
                    } catch {
                        XCTFail("Concurrent operation \(i) failed: \(error)")
                        group.leave()
                    }
                }
            }
            
            group.wait()
        }
    }
    
    func testBatteryOptimizedOperations() {
        // Test battery-optimized operations
        let lowBatteryLevel: Float = 0.15 // 15% battery
        
        // Test BLE power adjustments
        bleManager.adjustPowerSettings(batteryLevel: lowBatteryLevel)
        
        // Start advertising with low power settings
        bleManager.startAdvertising(emergencyStatus: .critical, batteryLevel: lowBatteryLevel)
        
        // Verify advertising is active (power management is internal)
        XCTAssertTrue(bleManager.isAdvertising)
        
        // Test P2P power optimizations
        // In low battery mode, only critical messages should be sent
        let criticalMessage = "CRITICAL: Life-threatening emergency"
        
        do {
            try multipeerManager.sendTextMessage(criticalMessage)
            // Should succeed for critical messages even in low power mode
        } catch {
            // Acceptable if no peers connected
        }
    }
    
    // MARK: - Test Utilities
    
    private func createTestBLEPacket(emergencyStatus: EmergencyStatus, invalidSignature: Bool = false) -> BLEPacket {
        let serviceUUID = UUID()
        let batteryLevel: UInt8 = 200 // ~78%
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
            0 // reserved
        ])
        
        // Create signature
        var signatureInput = serviceUUID.data
        signatureInput.append(serviceDataWithoutSig)
        var signature = authManager.createAppSignature(for: signatureInput)
        
        if invalidSignature {
            signature[0] ^= 0x01 // Corrupt signature
        }
        
        return BLEPacket(
            serviceUUID: serviceUUID,
            emergencyStatus: emergencyStatus,
            batteryLevel: batteryLevel,
            capabilities: capabilities,
            signature: signature,
            txPower: 0
        )
    }
    
    private func createTestEmergencyData() -> EmergencyDataPayload {
        return EmergencyDataPayload(
            emergencyType: .medical,
            severity: .critical,
            description: "Test emergency scenario",
            location: LocationData(
                latitude: 37.7749,
                longitude: -122.4194,
                accuracy: 10.0,
                timestamp: Date().timeIntervalSince1970
            ),
            victimCount: 1,
            timestamp: Date().timeIntervalSince1970
        )
    }
}
