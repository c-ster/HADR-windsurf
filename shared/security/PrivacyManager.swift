import Foundation
import CryptoKit

/// Privacy protection manager for HADR Beacon App
/// Handles UUID rotation, metadata minimization, and tracking prevention
class PrivacyManager {
    
    // MARK: - Constants
    
    private static let rotationInterval: TimeInterval = 15 * 60 // 15 minutes
    private static let maxRotationJitter: TimeInterval = 5 * 60 // ±5 minutes
    private static let uuidHistoryLimit = 10 // Keep last 10 UUIDs for validation
    
    // MARK: - Properties
    
    private let cryptoManager: CryptoManager
    private var currentUUID: UUID?
    private var lastRotationTime: Date?
    private var uuidHistory: [UUID] = []
    private var rotationTimer: Timer?
    
    // MARK: - Initialization
    
    init(cryptoManager: CryptoManager) {
        self.cryptoManager = cryptoManager
        scheduleNextRotation()
    }
    
    deinit {
        rotationTimer?.invalidate()
    }
    
    // MARK: - UUID Rotation Management
    
    /// Get current rotating UUID, generating new one if needed
    /// - Returns: Current UUID for BLE advertising
    func getCurrentUUID() -> UUID {
        if shouldRotateUUID() {
            rotateUUID()
        }
        
        return currentUUID ?? generateInitialUUID()
    }
    
    /// Check if UUID should be rotated based on time
    /// - Returns: True if rotation is needed
    private func shouldRotateUUID() -> Bool {
        guard let lastRotation = lastRotationTime else {
            return true // First time, need to generate
        }
        
        let timeSinceRotation = Date().timeIntervalSince(lastRotation)
        return timeSinceRotation >= Self.rotationInterval
    }
    
    /// Generate initial UUID on first launch
    /// - Returns: New rotating UUID
    private func generateInitialUUID() -> UUID {
        let uuid = generateRotatingUUID()
        currentUUID = uuid
        lastRotationTime = Date()
        addToHistory(uuid)
        return uuid
    }
    
    /// Rotate to new UUID and update history
    private func rotateUUID() {
        let newUUID = generateRotatingUUID()
        
        // Add current UUID to history before rotating
        if let current = currentUUID {
            addToHistory(current)
        }
        
        currentUUID = newUUID
        lastRotationTime = Date()
        addToHistory(newUUID)
        
        print("Privacy: UUID rotated to \(newUUID.uuidString.prefix(8))...")
        
        // Schedule next rotation with jitter
        scheduleNextRotation()
    }
    
    /// Generate new rotating UUID based on current time window
    /// - Returns: Time-based rotating UUID
    private func generateRotatingUUID() -> UUID {
        do {
            let currentTime = Date().timeIntervalSince1970
            return try cryptoManager.generateRotatingUUID(for: currentTime)
        } catch {
            print("Privacy: Failed to generate rotating UUID, using random: \(error)")
            return UUID() // Fallback to random UUID
        }
    }
    
    /// Add UUID to history and maintain size limit
    /// - Parameter uuid: UUID to add to history
    private func addToHistory(_ uuid: UUID) {
        uuidHistory.append(uuid)
        
        // Keep only recent UUIDs
        if uuidHistory.count > Self.uuidHistoryLimit {
            uuidHistory.removeFirst(uuidHistory.count - Self.uuidHistoryLimit)
        }
    }
    
    /// Schedule next UUID rotation with random jitter
    private func scheduleNextRotation() {
        rotationTimer?.invalidate()
        
        // Add random jitter to prevent synchronized rotations
        let jitter = Double.random(in: -Self.maxRotationJitter...Self.maxRotationJitter)
        let nextRotationInterval = Self.rotationInterval + jitter
        
        rotationTimer = Timer.scheduledTimer(withTimeInterval: nextRotationInterval, repeats: false) { [weak self] _ in
            self?.rotateUUID()
        }
    }
    
    // MARK: - UUID Validation
    
    /// Validate if received UUID is from legitimate HADR app
    /// - Parameters:
    ///   - uuid: UUID to validate
    ///   - timestamp: Timestamp when UUID was received
    /// - Returns: True if UUID is valid for given time window
    func validateUUID(_ uuid: UUID, receivedAt timestamp: Date) -> Bool {
        // Check against multiple time windows to account for clock drift
        let timeWindows = [
            timestamp.timeIntervalSince1970,
            timestamp.timeIntervalSince1970 - Self.rotationInterval,
            timestamp.timeIntervalSince1970 + Self.rotationInterval
        ]
        
        for timeWindow in timeWindows {
            do {
                let expectedUUID = try cryptoManager.generateRotatingUUID(for: timeWindow)
                if expectedUUID == uuid {
                    return true
                }
            } catch {
                continue
            }
        }
        
        return false
    }
    
    /// Check if UUID is in recent history (for duplicate detection)
    /// - Parameter uuid: UUID to check
    /// - Returns: True if UUID was recently used
    func isRecentUUID(_ uuid: UUID) -> Bool {
        return uuidHistory.contains(uuid)
    }
    
    // MARK: - Metadata Minimization
    
    /// Minimize emergency data for privacy protection
    /// - Parameter emergencyData: Full emergency data
    /// - Returns: Minimized data with only essential information
    func minimizeEmergencyData(_ emergencyData: EmergencyData) -> MinimizedEmergencyData {
        return MinimizedEmergencyData(
            emergencyLevel: emergencyData.emergencyLevel,
            emergencyType: emergencyData.emergencyType,
            victimCount: emergencyData.victimCount,
            hasLocation: emergencyData.location != nil,
            hasMedicalInfo: emergencyData.medicalInfo != nil,
            batteryLevel: emergencyData.batteryLevel,
            timestamp: emergencyData.timestamp
        )
    }
    
    /// Create privacy-safe device identifier
    /// - Returns: Ephemeral device identifier
    func createEphemeralDeviceID() -> String {
        let randomBytes = cryptoManager.generateRandomBytes(count: 16)
        return randomBytes.base64EncodedString()
    }
    
    // MARK: - Tracking Prevention
    
    /// Add timing jitter to prevent traffic analysis
    /// - Parameter baseInterval: Base timing interval
    /// - Returns: Jittered interval
    func addTimingJitter(to baseInterval: TimeInterval) -> TimeInterval {
        let maxJitter = baseInterval * 0.2 // ±20% jitter
        let jitter = Double.random(in: -maxJitter...maxJitter)
        return max(0.1, baseInterval + jitter) // Minimum 100ms
    }
    
    /// Randomize transmission timing to prevent correlation
    /// - Parameter count: Number of random intervals to generate
    /// - Returns: Array of randomized intervals
    func generateRandomizedIntervals(count: Int) -> [TimeInterval] {
        return (0..<count).map { _ in
            Double.random(in: 0.5...2.0) // 500ms to 2s intervals
        }
    }
    
    // MARK: - Secure Cleanup
    
    /// Securely clear all privacy-sensitive data
    func clearPrivacyData() {
        currentUUID = nil
        lastRotationTime = nil
        uuidHistory.removeAll()
        rotationTimer?.invalidate()
        rotationTimer = nil
        
        print("Privacy: All privacy data cleared")
    }
    
    /// Get privacy status for debugging
    /// - Returns: Current privacy protection status
    func getPrivacyStatus() -> PrivacyStatus {
        return PrivacyStatus(
            currentUUIDAge: lastRotationTime.map { Date().timeIntervalSince($0) },
            nextRotationIn: rotationTimer?.fireDate.map { $0.timeIntervalSinceNow },
            uuidHistoryCount: uuidHistory.count,
            rotationInterval: Self.rotationInterval
        )
    }
}

// MARK: - Supporting Types

/// Minimized emergency data for privacy protection
struct MinimizedEmergencyData {
    let emergencyLevel: EmergencyLevel
    let emergencyType: EmergencyType
    let victimCount: Int
    let hasLocation: Bool
    let hasMedicalInfo: Bool
    let batteryLevel: Float
    let timestamp: Date
}

/// Privacy protection status
struct PrivacyStatus {
    let currentUUIDAge: TimeInterval?
    let nextRotationIn: TimeInterval?
    let uuidHistoryCount: Int
    let rotationInterval: TimeInterval
    
    var isHealthy: Bool {
        guard let age = currentUUIDAge else { return false }
        return age < rotationInterval * 1.5 // Allow some buffer
    }
}

/// Emergency data structure (placeholder - should match actual implementation)
struct EmergencyData {
    let emergencyLevel: EmergencyLevel
    let emergencyType: EmergencyType
    let victimCount: Int
    let location: LocationData?
    let medicalInfo: MedicalInfo?
    let batteryLevel: Float
    let timestamp: Date
}

/// Emergency level enumeration
enum EmergencyLevel: String, CaseIterable {
    case none = "none"
    case low = "low"
    case high = "high"
    case critical = "critical"
}

/// Emergency type enumeration
enum EmergencyType: String, CaseIterable {
    case general = "general"
    case medical = "medical"
    case rescue = "rescue"
    case other = "other"
}

/// Location data structure
struct LocationData {
    let latitude: Double
    let longitude: Double
    let accuracy: Double
    let timestamp: Date
}

/// Medical information structure
struct MedicalInfo {
    let conditions: [String]
    let medications: [String]
    let allergies: [String]
    let bloodType: String?
}
