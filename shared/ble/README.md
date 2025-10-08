# BLE Communication Layer - HADR Beacon App

## Overview

Cross-platform Bluetooth Low Energy communication layer for emergency device discovery and proximity detection.

## Components

### Core BLE Components

#### 1. BLEPacket
**Purpose**: 31-byte optimized BLE advertisement packet structure
**Files**: `BLEPacket.swift`, `BLEPacket.kt`
**Features**:
- Emergency status encoding (4 levels)
- Battery level monitoring (0-100%)
- Device capabilities bitfield
- 4-byte cryptographic signature
- Cross-platform serialization/deserialization

#### 2. DeviceDiscovery
**Purpose**: Device ranking, filtering, and proximity calculations
**Files**: `DeviceDiscovery.swift`, `DeviceDiscovery.kt`
**Features**:
- RSSI-based distance estimation
- Emergency priority sorting
- Automatic device timeout (30 seconds)
- Memory management (50 device limit)
- Real-time device list updates

#### 3. BLEManager
**Purpose**: Platform-specific BLE operations
**Files**: `ios/BLE/BLEManager.swift`, `android/ble/BLEManager.kt`
**Features**:
- Dual-mode operation (advertising + scanning)
- Power-aware settings based on battery level
- Signature verification for security
- Reactive UI updates via StateFlow/Published

## BLE Advertisement Structure

### Packet Layout (31 bytes maximum)
```
┌─────────────────────────────────────────────────────────────────────────────────────────────────────────┐
│ Flags (3 bytes)    │ Service UUID (17 bytes)        │ Service Data (9 bytes)         │ TX Power (3 bytes) │
├─────────────────────────────────────────────────────────────────────────────────────────────────────────┤
│ 0x02 0x01 0x06     │ 0x11 + 16-byte rotating UUID   │ 0x08 + Emergency + Signature   │ 0x0A + Power Level │
│ (General Discovery)│ (HADR Service + Privacy UUID)  │ (Status + Battery + Auth)       │ (RSSI Reference)   │
└─────────────────────────────────────────────────────────────────────────────────────────────────────────┘
```

### Service Data Payload (8 bytes)
```
Byte 0: Emergency Status (4 levels: None, Low, High, Critical)
Byte 1: Battery Level (0-255 mapped to 0-100%)
Byte 2: Device Capabilities (8-bit flags)
Byte 3: Reserved (future use)
Bytes 4-7: Authentication Signature (4-byte HMAC truncation)
```

## Platform Implementation

### iOS Implementation
```swift
// Initialize BLE Manager
let bleManager = BLEManager(
    cryptoManager: cryptoManager,
    privacyManager: privacyManager,
    authManager: authManager
)

// Start emergency beacon
bleManager.startAdvertising(
    emergencyStatus: .critical,
    batteryLevel: 0.75
)

// Start searching for beacons
bleManager.startScanning()

// Monitor discovered devices
bleManager.$discoveredDevices
    .sink { devices in
        // Update UI with emergency devices
        let emergencyDevices = devices.filter { $0.isEmergency }
    }
```

### Android Implementation
```kotlin
// Initialize BLE Manager
val bleManager = BLEManager(context, cryptoManager, authManager)

// Start emergency beacon
bleManager.startAdvertising(
    EmergencyStatus.CRITICAL,
    0.75f
)

// Start searching for beacons
bleManager.startScanning()

// Monitor discovered devices
bleManager.discoveredDevices.collect { devices ->
    // Update UI with emergency devices
    val emergencyDevices = devices.filter { it.isEmergency }
}
```

## Device Discovery Process

### Discovery Flow
```
BLE Scan → Packet Validation → Signature Verification → Proximity Calculation → Priority Ranking
    ↓              ↓                    ↓                      ↓                    ↓
Advertisement  Parse Service      Verify HMAC           Calculate Distance    Sort by Emergency
Reception      Data Structure     Signature             from RSSI            Level + Proximity
```

### Proximity Calculation
- **Immediate**: <1 meter (RSSI > -40 dBm)
- **Near**: 1-5 meters (RSSI -40 to -60 dBm)
- **Medium**: 5-15 meters (RSSI -60 to -80 dBm)
- **Far**: >15 meters (RSSI < -80 dBm)

### Priority Ranking
1. **Emergency Level**: Critical > High > Low > None
2. **Proximity**: Closer devices ranked higher
3. **Battery Level**: Higher battery preferred for rescue coordination
4. **Signal Strength**: Stronger signal indicates better connection reliability

## Power Management

### Battery-Aware Advertising
```
Battery Level    | Advertising Mode      | TX Power Level
> 80%           | Low Latency (100ms)   | High (+4 dBm)
60% - 80%       | Balanced (500ms)      | Medium (0 dBm)
40% - 60%       | Low Power (1000ms)    | Low (-4 dBm)
20% - 40%       | Low Power (2000ms)    | Ultra Low (-12 dBm)
< 20%           | Low Power (5000ms)    | Ultra Low (-20 dBm)
```

### Scanning Optimization
```
Battery Level    | Scan Mode            | Scan Window/Interval
> 80%           | Low Latency          | Continuous
60% - 80%       | Balanced             | 30s on, 5s off
40% - 60%       | Low Power            | 20s on, 10s off
20% - 40%       | Low Power            | 10s on, 20s off
< 20%           | Low Power            | 5s on, 30s off
```

## Security Integration

### Signature Verification
```swift
// iOS signature verification
func validatePacket(_ packet: BLEPacket) -> Bool {
    let signatureInput = packet.serviceUUID.data + packet.createServiceDataWithoutSignature()
    let expectedSignature = authManager.createAppSignature(for: signatureInput)
    return packet.signature == expectedSignature
}
```

```kotlin
// Android signature verification
fun validatePacket(packet: BLEPacket): Boolean {
    val signatureInput = packet.serviceUUID.toByteArray() + packet.createServiceDataWithoutSignature()
    val expectedSignature = authManager.createAppSignature(signatureInput)
    return packet.signature.contentEquals(expectedSignature)
}
```

### Privacy Protection
- **Rotating UUIDs**: Service UUID changes every 15-20 minutes
- **Timing Jitter**: Random delays prevent traffic analysis
- **Minimal Data**: Only emergency-essential information exposed
- **Ephemeral Storage**: No persistent device tracking

## Testing and Validation

### Unit Tests
- BLE packet serialization/deserialization
- Proximity calculation accuracy
- Device ranking algorithms
- Signature verification

### Integration Tests
- Cross-platform communication (iOS ↔ Android)
- Multi-device discovery scenarios
- Power management validation
- Range and interference testing

### Performance Metrics
- **Discovery Time**: <5 seconds to find nearby emergency devices
- **Battery Impact**: <10mA average during active scanning
- **Range**: 10-50 meters depending on environment
- **Accuracy**: ±2 meters proximity estimation

## Emergency Scenarios

### Disaster Optimization
- **Reduced Scanning**: Extend intervals when battery <20%
- **Priority Filtering**: Focus on critical emergencies first
- **Graceful Degradation**: Basic discovery even with crypto failures
- **Auto-Recovery**: Resume normal operation when conditions improve

### Multi-Device Coordination
- **Collision Avoidance**: Random advertising delays
- **Load Balancing**: Distribute scanning across available devices
- **Mesh Discovery**: Relay emergency information through intermediate devices
- **Battery Sharing**: Coordinate power usage across rescue team devices

## Deployment Checklist

### Pre-Deployment Validation
- [ ] Cross-platform packet compatibility verified
- [ ] Signature verification working on both platforms
- [ ] Power management tested across battery levels
- [ ] Range testing in various environments completed
- [ ] Multi-device scenarios validated

### Performance Monitoring
- [ ] Discovery success rate >90%
- [ ] Average discovery time <5 seconds
- [ ] Battery consumption within targets
- [ ] Signal strength accuracy validated
- [ ] Memory usage within limits (50 device max)

This BLE communication layer provides the foundation for reliable emergency device discovery while maintaining security, privacy, and power efficiency required for disaster scenarios.
