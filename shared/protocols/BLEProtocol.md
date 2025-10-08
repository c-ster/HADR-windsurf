# BLE Protocol Specification

## Overview
Bluetooth Low Energy protocol for HADR Beacon App device discovery and proximity detection.

## Advertisement Packet Structure

### Standard BLE Advertisement (31 bytes maximum)
```
Byte Position: 0  1  2  3  4  5  6  7  8  9  10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30
              ┌──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┐
              │  │  │  │           UUID (16 bytes)              │    Service Data (8 bytes)   │  │  │  │
              │Flags │  │                                       │                             │TX│  │  │
              │(3)   │  │                                       │                             │Pwr│  │  │
              └──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┴──┘
```

### HADR Beacon Advertisement Structure
```
┌─────────────────────────────────────────────────────────────────────────────────────────────────────────┐
│ Flags (3 bytes)    │ Service UUID (17 bytes)        │ Service Data (8 bytes)      │ TX Power (3 bytes) │
├─────────────────────────────────────────────────────────────────────────────────────────────────────────┤
│ 0x02 0x01 0x06     │ 0x16 + 16-byte rotating UUID   │ Status + Auth Signature     │ 0x0A 0x08 + dBm   │
│ (General Discovery)│ (Custom HADR Service)          │ (Emergency + Crypto)        │ (TX Power Level)   │
└─────────────────────────────────────────────────────────────────────────────────────────────────────────┘
```

## Service UUID Generation

### Base UUID Structure
```
HADR Base UUID: 550e8400-e29b-41d4-a716-446655440000
                ^^^^^^^^                    ^^^^^^^^
                App ID                      Rotating
```

### Rotating Component (4 bytes)
- **Rotation Period**: 15-20 minutes
- **Generation**: HMAC-SHA256 based on timestamp + device secret
- **Privacy**: Prevents long-term tracking
- **Collision Avoidance**: High entropy ensures uniqueness

### UUID Rotation Algorithm
```
timestamp = current_time_minutes / 15  // 15-minute windows
device_secret = secure_random_256_bits  // Generated at first launch
rotation_seed = HMAC-SHA256(device_secret, timestamp)
rotating_uuid = base_uuid XOR rotation_seed[0:4]
```

## Service Data Payload (8 bytes)

### Byte Layout
```
Byte 0: Emergency Status
Byte 1: Battery Level
Byte 2: Capabilities
Byte 3: Reserved
Bytes 4-7: Authentication Signature (4 bytes)
```

### Emergency Status (Byte 0)
```
Bit 7-6: Emergency Level
  00 = No Emergency (Search Mode)
  01 = Low Priority Help Needed
  10 = High Priority Emergency
  11 = Critical Life-Threatening

Bit 5-4: Status Type
  00 = General Distress
  01 = Medical Emergency
  10 = Trapped/Rescue Needed
  11 = Other Emergency

Bit 3-0: Additional Flags
  Bit 3: Has Medical Info
  Bit 2: Has Location Data
  Bit 1: Multiple Victims
  Bit 0: Reserved
```

### Battery Level (Byte 1)
```
0x00-0xFF: Battery percentage (0-255 mapped to 0-100%)
0xFF = Unknown/External Power
0x00 = Critical Battery (<5%)
```

### Capabilities (Byte 2)
```
Bit 7: WiFi Direct Support
Bit 6: MultipeerConnectivity Support
Bit 5: Extended Range Available
Bit 4: Audio Communication
Bit 3: Text Communication
Bit 2: Location Services
Bit 1: Medical Data
Bit 0: Reserved
```

### Authentication Signature (Bytes 4-7)
```
4-byte HMAC-SHA256 truncated signature
Input: UUID + Service Data (bytes 0-3) + App Certificate
Purpose: Verify legitimate HADR Beacon App
Prevents: Spoofing by malicious apps
```

## BLE Operation Modes

### Beacon Mode (Advertising)
```
Advertising Parameters:
- Interval: 100ms - 2000ms (dynamic based on battery)
- TX Power: -20dBm to +4dBm (configurable)
- Connectable: Yes (for P2P setup)
- Scannable: Yes (for extended data)
- Timeout: None (continuous until stopped)
```

### Search Mode (Scanning)
```
Scanning Parameters:
- Window: 50ms - 500ms (battery dependent)
- Interval: 100ms - 1000ms (battery dependent)
- Active Scan: Yes (to get scan response)
- Filter: Service UUID + signature validation
- Timeout: None (continuous until stopped)
```

## Power Optimization

### Dynamic Advertising Intervals
```
Battery Level    | Advertising Interval | TX Power
> 80%           | 100ms               | +4dBm
60% - 80%       | 200ms               | 0dBm
40% - 60%       | 500ms               | -4dBm
20% - 40%       | 1000ms              | -8dBm
< 20%           | 2000ms              | -12dBm
```

### Scanning Optimization
```
Battery Level    | Scan Window/Interval | Duration
> 80%           | 50ms/100ms          | Continuous
60% - 80%       | 100ms/200ms         | 30s on, 5s off
40% - 60%       | 200ms/500ms         | 20s on, 10s off
20% - 40%       | 300ms/1000ms        | 10s on, 20s off
< 20%           | 500ms/2000ms        | 5s on, 30s off
```

## Security Considerations

### Privacy Protection
- **No Permanent Identifiers**: UUIDs rotate every 15-20 minutes
- **Minimal Data Exposure**: Only emergency-relevant information
- **Ephemeral Connections**: No persistent pairing or bonding
- **Signal Randomization**: Transmission timing includes random jitter

### Authentication
- **App Signature Verification**: 4-byte HMAC prevents spoofing
- **Certificate Validation**: Apps must be signed with valid certificate
- **Replay Protection**: Timestamp-based signature prevents replay attacks
- **Integrity Checking**: Full packet integrity verification

### Threat Mitigation
- **Passive Eavesdropping**: Limited by rotating identifiers
- **Active Tracking**: Prevented by UUID rotation and random timing
- **Spoofing Attacks**: Mitigated by cryptographic signatures
- **Denial of Service**: Rate limiting and validation checks

## Implementation Notes

### iOS Considerations
- **Background Advertising**: Limited to 30 seconds, requires foreground
- **Service UUID Filtering**: Use CBCentralManager service filtering
- **Permission Handling**: Bluetooth permission required
- **Power Management**: Integrate with iOS Low Power Mode

### Android Considerations
- **Foreground Service**: Required for continuous operation
- **Permission Model**: Location permission required for BLE scanning
- **Manufacturer Variations**: Different BLE implementations across OEMs
- **Doze Mode**: Whitelist app for battery optimization exemption

### Cross-Platform Compatibility
- **Endianness**: All multi-byte values in little-endian format
- **UUID Format**: Standard 128-bit UUID format
- **Signature Algorithm**: Consistent HMAC-SHA256 implementation
- **Timing Synchronization**: UTC-based timestamp for rotation sync
