# P2P Data Exchange Protocol

## Overview
Peer-to-peer data exchange protocol for secure emergency information transfer after BLE discovery.

## Transport Layer

### iOS: MultipeerConnectivity
```
MCSession Configuration:
- Security Identity: App certificate
- Encryption: Required (AES-128)
- Maximum Peers: 8 simultaneous
- Connection Timeout: 30 seconds
- Data Mode: Reliable delivery
```

### Android: Wi-Fi Direct
```
WifiP2pConfig:
- Group Owner Intent: 15 (prefer to be GO)
- WPS Method: PBC (Push Button Configuration)
- Connection Timeout: 30 seconds
- Socket Type: TCP for reliability
- Port Range: 8000-8999
```

## Connection Establishment

### Phase 1: BLE Handshake
```
Beacon Device                    Search Device
     │                               │
     │◄──── BLE Advertisement ───────│
     │                               │
     │──── Scan Response ───────────►│
     │                               │
     │◄──── Connection Request ──────│
     │                               │
     │──── Connection Accept ───────►│
```

### Phase 2: P2P Setup
```
Beacon Device                    Search Device
     │                               │
     │◄──── P2P Service Request ─────│
     │                               │
     │──── P2P Service Advertise ───►│
     │                               │
     │◄──── P2P Connection ──────────│
     │                               │
     │──── P2P Session Established ─►│
```

### Phase 3: Secure Handshake
```
Beacon Device                    Search Device
     │                               │
     │◄──── ECDH Public Key ─────────│
     │                               │
     │──── ECDH Public Key ─────────►│
     │                               │
     │◄──── Session Key Confirm ─────│
     │                               │
     │──── Session Key Confirm ─────►│
```

## Message Format

### Base Message Structure
```json
{
  "version": "1.0",
  "messageId": "uuid-v4",
  "timestamp": 1696723200,
  "messageType": "emergency_data",
  "encrypted": true,
  "payload": "base64-encoded-encrypted-data"
}
```

### Message Types

#### 1. Emergency Data Message
```json
{
  "messageType": "emergency_data",
  "payload": {
    "emergencyLevel": "critical",
    "emergencyType": "medical",
    "victimCount": 1,
    "location": {
      "latitude": 37.7749,
      "longitude": -122.4194,
      "accuracy": 10.0,
      "timestamp": 1696723200
    },
    "medicalInfo": {
      "conditions": ["diabetes", "heart_condition"],
      "medications": ["insulin", "beta_blocker"],
      "allergies": ["penicillin"],
      "bloodType": "O+"
    },
    "contactInfo": {
      "name": "John Doe",
      "emergencyContact": "+1-555-0123",
      "relationship": "spouse"
    },
    "additionalInfo": "Trapped in building collapse, conscious but injured"
  }
}
```

#### 2. Status Update Message
```json
{
  "messageType": "status_update",
  "payload": {
    "batteryLevel": 45,
    "signalStrength": -65,
    "lastSeen": 1696723200,
    "status": "responding",
    "estimatedArrival": 300
  }
}
```

#### 3. Acknowledgment Message
```json
{
  "messageType": "acknowledgment",
  "payload": {
    "originalMessageId": "uuid-of-original-message",
    "status": "received",
    "responderInfo": {
      "type": "first_responder",
      "unit": "Fire Rescue 12",
      "eta": 600
    }
  }
}
```

#### 4. Capability Exchange
```json
{
  "messageType": "capability_exchange",
  "payload": {
    "deviceType": "smartphone",
    "appVersion": "1.0.0",
    "platform": "iOS",
    "capabilities": [
      "gps_location",
      "medical_data",
      "text_communication",
      "audio_communication"
    ],
    "batteryLevel": 78,
    "availableStorage": 1024000
  }
}
```

## Encryption Protocol

### Session Key Derivation
```
ECDH Shared Secret (32 bytes)
         ↓
HKDF-SHA256 Key Derivation
         ↓
Session Key (32 bytes) + IV (16 bytes)
```

### Message Encryption
```
Plaintext JSON → UTF-8 Bytes → AES-256-GCM Encrypt → Base64 Encode
                                      ↑
                               Session Key + Random IV
```

### Encryption Implementation
```
Algorithm: AES-256-GCM
Key Size: 256 bits (32 bytes)
IV Size: 96 bits (12 bytes) - random per message
Tag Size: 128 bits (16 bytes) - authentication tag
Padding: None (GCM mode)
```

## Data Transfer Protocol

### Reliable Delivery
```
Sender                          Receiver
   │                               │
   │──── Message + Sequence# ─────►│
   │                               │
   │◄──── ACK + Sequence# ─────────│
   │                               │
   │──── Next Message ────────────►│
```

### Error Handling
```
Timeout (5 seconds) → Retry (max 3 times) → Mark as Failed
Checksum Mismatch → Request Retransmission
Connection Lost → Attempt Reconnection (30 seconds)
```

### Flow Control
```
Window Size: 4 messages
Max Message Size: 64KB
Fragmentation: Automatic for large messages
Compression: Optional gzip for large payloads
```

## Security Features

### End-to-End Encryption
- **Key Exchange**: ECDH P-256 curve
- **Symmetric Encryption**: AES-256-GCM
- **Authentication**: Built-in GCM authentication
- **Forward Secrecy**: New session key per connection

### Message Authentication
```
Message Integrity:
1. AES-GCM authentication tag
2. Message sequence numbers
3. Timestamp validation (±5 minutes)
4. Sender identity verification
```

### Privacy Protection
- **No Persistent Storage**: Messages not saved after transmission
- **Ephemeral Keys**: Session keys destroyed after use
- **Minimal Metadata**: Only essential routing information
- **Perfect Forward Secrecy**: Past messages secure if key compromised

## Performance Specifications

### Latency Targets
- **Connection Setup**: <5 seconds
- **Key Exchange**: <2 seconds
- **Message Delivery**: <1 second for typical emergency data
- **Acknowledgment**: <500ms round-trip

### Throughput Requirements
- **Emergency Data**: ~2KB typical, 64KB maximum
- **Status Updates**: ~500 bytes
- **Acknowledgments**: ~200 bytes
- **Sustained Rate**: 10 messages/second maximum

### Resource Usage
- **Memory**: <1MB for P2P session management
- **CPU**: Minimal impact on UI responsiveness
- **Battery**: <50mA peak during active transfer
- **Network**: WiFi Direct ~100-200 meters range

## Platform-Specific Implementation

### iOS MultipeerConnectivity
```swift
// Session configuration
let session = MCSession(
    peer: peerID,
    securityIdentity: appCertificate,
    encryptionPreference: .required
)

// Data transmission
try session.send(
    encryptedData,
    toPeers: [targetPeer],
    with: .reliable
)
```

### Android Wi-Fi Direct
```kotlin
// Socket connection
val socket = Socket()
socket.connect(
    InetSocketAddress(groupOwnerAddress, 8888),
    30000 // 30 second timeout
)

// Data transmission
val outputStream = socket.getOutputStream()
outputStream.write(encryptedData)
```

## Error Codes and Recovery

### Connection Errors
- **P2P_UNAVAILABLE**: Platform doesn't support P2P
- **PERMISSION_DENIED**: User denied network permissions
- **CONNECTION_TIMEOUT**: Failed to establish connection
- **PEER_DISCONNECTED**: Remote peer disconnected

### Encryption Errors
- **KEY_EXCHANGE_FAILED**: ECDH handshake failed
- **ENCRYPTION_ERROR**: Failed to encrypt message
- **DECRYPTION_ERROR**: Failed to decrypt received message
- **AUTHENTICATION_FAILED**: Message authentication failed

### Recovery Strategies
- **Automatic Retry**: 3 attempts with exponential backoff
- **Fallback to BLE**: Basic status via BLE GATT if P2P fails
- **User Notification**: Clear error messages with suggested actions
- **Graceful Degradation**: Core functionality maintained

## Testing and Validation

### Unit Tests
- Message serialization/deserialization
- Encryption/decryption correctness
- Protocol state machine validation
- Error handling edge cases

### Integration Tests
- Cross-platform communication (iOS ↔ Android)
- Network condition simulation (poor signal, interference)
- Battery level impact testing
- Multi-device scenarios

### Security Testing
- Cryptographic implementation validation
- Man-in-the-middle attack resistance
- Message replay protection
- Key derivation correctness
