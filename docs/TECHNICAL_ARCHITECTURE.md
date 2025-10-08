# HADR Beacon App - Technical Architecture

## System Overview

The HADR Beacon App uses a layered architecture designed for emergency scenarios with infrastructure independence, security, and power efficiency as primary concerns.

## Architecture Layers

### Layer 1: Discovery Layer (BLE 5.0+)
**Purpose**: Device discovery and proximity detection
**Technology**: Bluetooth Low Energy with custom advertisement packets
**Power**: Ultra-low power consumption for 24+ hour operation

#### BLE Advertisement Structure
```
Custom Advertisement Packet (31 bytes max):
┌─────────────────────────────────────────────────────────────┐
│ Flags(3) │ UUID(17) │ Service Data(8) │ TX Power(3) │      │
├─────────────────────────────────────────────────────────────┤
│ 0x02 0x01 │ Rotating │ Status+Auth    │ RSSI Ref   │ Reserved │
│ 0x06      │ 128-bit  │ Signature      │ Level      │          │
└─────────────────────────────────────────────────────────────┘
```

#### Key Features
- **Rotating UUIDs**: 15-20 minute rotation for privacy
- **Authentication Signature**: 4-byte cryptographic signature
- **Status Encoding**: Emergency level, battery, capabilities
- **Power Scaling**: Dynamic advertising intervals based on battery

### Layer 2: Data Exchange Layer
**Purpose**: Secure peer-to-peer data transmission
**Technology**: Wi-Fi Direct (Android) / MultipeerConnectivity (iOS)
**Activation**: Only after successful BLE handshake

#### Connection Flow
```
BLE Discovery → Authentication → P2P Setup → Data Exchange
     ↓              ↓              ↓           ↓
  Proximity    Verify Signature  WiFi/MC    Encrypted
  Detection    & Capabilities    Session    Payload
```

#### Platform Implementation
- **iOS**: MultipeerConnectivity framework with MCSession
- **Android**: Wi-Fi Direct with WifiP2pManager
- **Fallback**: BLE GATT characteristics for basic data

### Layer 3: Security Layer
**Purpose**: End-to-end encryption and privacy protection
**Technology**: ECDH key exchange with AES-256 encryption

#### Security Protocol Stack
```
Application Data
       ↓
AES-256 Encryption (Session Key)
       ↓
ECDH Key Exchange (Per Connection)
       ↓
Signature Verification (App Authentication)
       ↓
Transport Layer (WiFi Direct/MultipeerConnectivity)
```

### Layer 4: Application Layer
**Purpose**: Emergency communication and user interface
**Technology**: Platform-native UI with shared business logic

## Component Architecture

### Core Components

#### 1. Communication Manager
**Responsibility**: Orchestrates BLE and P2P communication
**Platform**: Shared interface, platform-specific implementation

```
CommunicationManager
├── BLEManager (Discovery)
├── P2PManager (Data Exchange)
├── SecurityManager (Encryption)
└── PowerManager (Battery Optimization)
```

#### 2. BLE Manager
**Responsibility**: Bluetooth Low Energy operations
**Key Classes**:
- `BLEAdvertiser`: Beacon mode broadcasting
- `BLEScanner`: Search mode discovery
- `BLEConnection`: Connection state management

#### 3. P2P Manager
**Responsibility**: Peer-to-peer data exchange
**Key Classes**:
- `P2PSession`: Session management
- `P2PConnection`: Connection handling
- `P2PDataTransfer`: Reliable data transmission

#### 4. Security Manager
**Responsibility**: Cryptographic operations
**Key Classes**:
- `KeyExchange`: ECDH implementation
- `Encryption`: AES-256 operations
- `Authentication`: Signature verification

#### 5. Power Manager
**Responsibility**: Battery optimization
**Key Classes**:
- `PowerMonitor`: Battery level tracking
- `PowerScaler`: Dynamic power adjustment
- `PowerOptimizer`: Background operation management

## Data Flow Architecture

### Beacon Mode ("I Need Help")
```
User Activation
       ↓
Generate Rotating UUID
       ↓
Create Advertisement Packet
       ↓
Start BLE Advertising
       ↓
Monitor for Connections
       ↓
Handle P2P Data Exchange
```

### Search Mode ("I'm Searching")
```
User Activation
       ↓
Start BLE Scanning
       ↓
Filter Valid Beacons
       ↓
Rank by Proximity/Signal
       ↓
Initiate P2P Connection
       ↓
Exchange Emergency Data
```

## Cross-Platform Abstraction

### Shared Business Logic
```
shared/
├── protocols/
│   ├── BLEProtocol.kt/swift      # BLE packet definitions
│   ├── P2PProtocol.kt/swift      # Data exchange format
│   └── SecurityProtocol.kt/swift # Crypto specifications
├── models/
│   ├── BeaconStatus.kt/swift     # Emergency status model
│   ├── DeviceInfo.kt/swift       # Device capabilities
│   └── EmergencyData.kt/swift    # Emergency message format
└── utils/
    ├── PowerUtils.kt/swift       # Power calculations
    ├── CryptoUtils.kt/swift      # Crypto helpers
    └── NetworkUtils.kt/swift     # Network utilities
```

### Platform-Specific Implementation
```
Platform Layer (iOS/Android)
       ↓
Abstraction Layer (Shared Interfaces)
       ↓
Business Logic Layer (Shared)
       ↓
Data Layer (Shared Models)
```

## State Management

### Application States
```
DORMANT → BEACON_ACTIVE → CONNECTED → DATA_EXCHANGE
   ↓         ↓              ↓            ↓
   │    SEARCH_ACTIVE → DISCOVERING → CONNECTING
   │         ↓              ↓            ↓
   └─────────────── ERROR_STATE ←───────┘
```

### State Transitions
- **DORMANT**: No radio activity, minimal power consumption
- **BEACON_ACTIVE**: BLE advertising, waiting for connections
- **SEARCH_ACTIVE**: BLE scanning, discovering beacons
- **DISCOVERING**: Found beacons, ranking by proximity
- **CONNECTING**: Establishing P2P connection
- **CONNECTED**: P2P session established
- **DATA_EXCHANGE**: Transferring emergency data
- **ERROR_STATE**: Handling failures, attempting recovery

## Performance Specifications

### Power Consumption Targets
- **Dormant Mode**: <1mA (no radio activity)
- **Beacon Mode**: <10mA average (dynamic advertising)
- **Search Mode**: <15mA average (optimized scanning)
- **Data Exchange**: <50mA peak (brief P2P sessions)
- **Target Battery Life**: 24+ hours continuous operation

### Latency Requirements
- **Activation Time**: <2 seconds from tap to active
- **Discovery Time**: <10 seconds to find nearby beacons
- **Connection Time**: <5 seconds P2P establishment
- **Data Transfer**: <3 seconds for emergency payload

### Range Specifications
- **BLE Discovery**: 10-50 meters (environment dependent)
- **P2P Data Exchange**: 50-200 meters (WiFi Direct/MC)
- **Signal Strength**: RSSI-based proximity ranking
- **Interference Handling**: 2.4GHz coexistence protocols

## Error Handling & Resilience

### Failure Scenarios
1. **BLE Hardware Unavailable**: Graceful degradation message
2. **Permission Denied**: Clear user guidance for enabling
3. **Low Battery**: Automatic power scaling and user alerts
4. **Connection Failures**: Retry logic with exponential backoff
5. **Encryption Errors**: Secure fallback to basic status sharing

### Recovery Mechanisms
- **Automatic Retry**: Failed operations retry with backoff
- **Graceful Degradation**: Core functionality maintained
- **User Feedback**: Clear status indication and error messages
- **Logging**: Secure logging for debugging (no sensitive data)

## Security Architecture

### Threat Model
- **Passive Eavesdropping**: Mitigated by encryption
- **Active MITM**: Prevented by signature verification
- **Tracking**: Prevented by rotating identifiers
- **Spoofing**: Prevented by app signature validation
- **Data Exposure**: Minimized by ephemeral connections

### Security Controls
- **No Persistent Storage**: All data ephemeral
- **Minimal Data Exposure**: Only emergency-relevant information
- **Cryptographic Verification**: All connections authenticated
- **Privacy Protection**: No trackable identifiers
- **Secure Random**: Cryptographically secure UUID generation

## Deployment Architecture

### Development Environment
- **Local Testing**: Device-to-device communication
- **Simulator Limitations**: BLE requires physical hardware
- **Cross-Platform Testing**: iOS-Android interoperability
- **Performance Profiling**: Battery and memory monitoring

### Production Deployment
- **App Store Distribution**: iOS App Store and Google Play
- **Emergency Category**: Special app store category
- **No Backend Services**: Completely client-side operation
- **Update Mechanism**: Standard app store updates only

This architecture prioritizes simplicity, security, and reliability for emergency scenarios while maintaining cross-platform compatibility and optimal power consumption.
