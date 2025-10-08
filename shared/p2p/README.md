# P2P Communication Layer - HADR Beacon App

## Overview

Secure peer-to-peer communication layer enabling encrypted emergency data exchange without infrastructure dependency. Implements cross-platform compatibility between iOS MultipeerConnectivity and Android Wi-Fi Direct.

## Architecture

### Cross-Platform P2P Stack
```
Application Layer (Emergency Messages, Location Data, Text)
                    ↓
Message Protocol Layer (P2PMessage - Encryption, Authentication)
                    ↓
Transport Layer (iOS: MultipeerConnectivity | Android: Wi-Fi Direct)
                    ↓
Network Layer (TCP Sockets, Session Management)
```

## Core Components

### 1. P2P Message Protocol
**Purpose**: Standardized message format for cross-platform communication
**Files**: `P2PMessage.swift`, `P2PMessage.kt`
**Features**:
- 32-byte fixed header with metadata
- AES-256-GCM encryption for message payloads
- Anti-replay protection with sequence numbers
- Message types: Emergency, Location, Medical, Text, File Transfer
- Priority-based message handling

#### Message Structure (64KB max)
```
┌─────────────────────────────────────────────────────────────────┐
│ Header (32 bytes)              │ Encrypted Payload (variable)   │
├─────────────────────────────────────────────────────────────────┤
│ Version│Type│Size│SenderID│Seq│ Emergency Data + Authentication │
│ (1)    │(1) │(4) │(8)     │(4)│ (JSON + AES-256-GCM)           │
└─────────────────────────────────────────────────────────────────┘
```

### 2. iOS MultipeerConnectivity Manager
**Purpose**: iOS P2P networking using Apple's MultipeerConnectivity framework
**File**: `MultipeerManager.swift` (299 lines)
**Features**:
- Automatic peer discovery and connection
- Secure ECDH handshake with session key establishment
- Concurrent session management (up to 8 peers)
- Message queuing and reliable delivery
- Background/foreground operation support

#### Key Capabilities
```swift
// Start advertising for connections
multipeerManager.startAdvertising()

// Connect to discovered peer
multipeerManager.connectToPeer(peerID)

// Send emergency data
try multipeerManager.sendEmergencyData(emergencyPayload)

// Send location update
try multipeerManager.sendLocationData(locationData)
```

### 3. Android Wi-Fi Direct Manager
**Purpose**: Android P2P networking using Wi-Fi Direct API
**File**: `WiFiDirectManager.kt` (299 lines)
**Features**:
- Wi-Fi Direct peer discovery and group formation
- TCP socket-based communication with encryption
- Group owner/client role management
- Automatic reconnection and error recovery
- Permission handling for Android 6.0+

#### Key Capabilities
```kotlin
// Start peer discovery
wifiDirectManager.startDiscovery()

// Connect to discovered device
wifiDirectManager.connectToPeer(device)

// Send emergency data
wifiDirectManager.sendEmergencyData(emergencyPayload)

// Send text message
wifiDirectManager.sendTextMessage("Help needed at location")
```

## Security Integration

### ECDH Key Exchange Protocol
```
1. BLE Discovery → Device Authentication
2. P2P Connection → TCP Socket Establishment  
3. Handshake Request → Ephemeral Public Key A
4. Handshake Response → Ephemeral Public Key B
5. Key Derivation → Shared Session Key (AES-256)
6. Secure Communication → All messages encrypted
```

### Message Security Features
- **Perfect Forward Secrecy**: New session keys for each connection
- **Anti-Replay Protection**: Sequence numbers prevent message replay
- **Message Authentication**: HMAC signatures verify message integrity
- **Timestamp Validation**: Messages expire after 5 minutes
- **Sender Verification**: Device ID validation in message headers

## Message Types and Payloads

### Emergency Data Message
```json
{
  "emergencyType": "medical|fire|accident|natural|security|search|general",
  "severity": "none|low|high|critical",
  "description": "Human-readable emergency description",
  "location": {
    "latitude": 37.7749,
    "longitude": -122.4194,
    "accuracy": 10.0,
    "timestamp": 1640995200000,
    "address": "123 Emergency St, City, State"
  },
  "victimCount": 3,
  "medicalInfo": {
    "bloodType": "O+",
    "allergies": ["penicillin"],
    "medications": ["insulin"],
    "conditions": ["diabetes"],
    "emergencyContacts": [...]
  },
  "contactInfo": {
    "name": "John Doe",
    "phone": "+1-555-0123",
    "relationship": "primary"
  }
}
```

### Location Data Message
```json
{
  "latitude": 37.7749,
  "longitude": -122.4194,
  "altitude": 100.5,
  "accuracy": 5.0,
  "timestamp": 1640995200000,
  "address": "Precise location description"
}
```

### Text Message
```json
{
  "text": "Emergency message content",
  "timestamp": 1640995200000,
  "priority": "normal|high|critical"
}
```

## Cross-Platform Compatibility

### iOS ↔ Android Communication
- **Discovery**: BLE advertising enables initial device discovery
- **Connection**: iOS MultipeerConnectivity connects to Android Wi-Fi Direct
- **Protocol**: Identical P2PMessage format ensures compatibility
- **Security**: Same ECDH key exchange and AES-256-GCM encryption

### Connection Flow
```
iOS Device (Advertiser)          Android Device (Browser)
        ↓                                ↓
BLE Advertisement        →      BLE Scan & Discovery
        ↓                                ↓
MultipeerConnectivity    ←→     Wi-Fi Direct Connection
        ↓                                ↓
TCP Socket Server        ←→     TCP Socket Client
        ↓                                ↓
ECDH Handshake          ←→      ECDH Handshake
        ↓                                ↓
Encrypted P2P Messages  ←→      Encrypted P2P Messages
```

## Performance Specifications

### Latency Targets
- **Connection Establishment**: <10 seconds from discovery to secure session
- **Message Delivery**: <1 second for emergency messages
- **Handshake Completion**: <3 seconds for ECDH key exchange
- **File Transfer**: 1-5 MB/s depending on distance and interference

### Throughput Capabilities
- **Text Messages**: 100+ messages/second
- **Location Updates**: 10 updates/second
- **Emergency Data**: <500ms critical message delivery
- **File Transfer**: Progressive transfer with resume capability

### Range and Reliability
- **Wi-Fi Direct Range**: 50-200 meters (line of sight)
- **MultipeerConnectivity Range**: 30-100 meters (varies by environment)
- **Connection Success Rate**: >90% in typical conditions
- **Message Delivery Rate**: >99% with automatic retry

## Power Management

### Battery Optimization
```
Battery Level    | P2P Behavior
> 80%           | Full functionality, all message types
60% - 80%       | Normal operation, reduced discovery frequency
40% - 60%       | Essential messages only, longer timeouts
20% - 40%       | Emergency messages only, minimal discovery
< 20%           | Critical messages only, connection on-demand
```

### Connection Management
- **Idle Timeout**: Disconnect after 5 minutes of inactivity
- **Keep-Alive**: Ping messages every 30 seconds when active
- **Reconnection**: Automatic retry with exponential backoff
- **Group Cleanup**: Remove stale connections automatically

## Error Handling and Recovery

### Connection Failures
- **Discovery Timeout**: Retry discovery after 30 seconds
- **Connection Refused**: Try alternative connection methods
- **Handshake Failure**: Reset session and retry with new keys
- **Network Interruption**: Automatic reconnection with session restoration

### Message Delivery
- **Encryption Failure**: Log error, retry with new session key
- **Transmission Error**: Retry up to 3 times with exponential backoff
- **Acknowledgment Timeout**: Mark message as failed, notify application
- **Invalid Message**: Log security event, drop message

## Testing Framework

### Unit Tests
- Message serialization/deserialization
- ECDH key exchange validation
- Encryption/decryption correctness
- Connection state management

### Integration Tests
- Cross-platform communication (iOS ↔ Android)
- Multi-peer scenarios (mesh networking)
- Error recovery and reconnection
- Performance under load

### Security Tests
- Key exchange security validation
- Message replay attack prevention
- Encryption strength verification
- Authentication bypass attempts

## Emergency Scenarios

### Disaster Optimizations
- **Mesh Relay**: Forward messages through intermediate devices
- **Store and Forward**: Queue messages when no direct connection
- **Priority Queuing**: Critical messages bypass normal queues
- **Graceful Degradation**: Basic text messaging when advanced features fail

### Multi-Device Coordination
- **Load Balancing**: Distribute connections across available devices
- **Redundant Paths**: Multiple routes for critical messages
- **Bandwidth Sharing**: Fair allocation of network resources
- **Emergency Override**: Priority access for rescue coordination

## Deployment Considerations

### Platform Requirements
- **iOS**: iOS 13.0+, MultipeerConnectivity framework
- **Android**: Android 6.0+ (API 23), Wi-Fi Direct support
- **Permissions**: Location, Wi-Fi, Bluetooth access required
- **Hardware**: Wi-Fi Direct capable device, BLE 5.0+ recommended

### Production Monitoring
- Connection success rates
- Message delivery statistics
- Handshake failure analysis
- Performance metrics (latency, throughput)
- Battery impact measurement

This P2P communication layer provides reliable, secure, and efficient emergency data exchange capabilities while maintaining cross-platform compatibility and optimizing for disaster relief scenarios.
