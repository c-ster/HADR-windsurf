# System Architecture Components

## Component Interaction Diagram

```
┌─────────────────────────────────────────────────────────────────────────────────────┐
│                                 User Interface Layer                                │
├─────────────────────────────────────────────────────────────────────────────────────┤
│  BeaconModeUI  │  SearchModeUI  │  StatusDisplayUI  │  SettingsUI  │  EmergencyUI   │
└─────────────────────────────────────────────────────────────────────────────────────┘
                                          │
┌─────────────────────────────────────────────────────────────────────────────────────┐
│                              Application Logic Layer                                │
├─────────────────────────────────────────────────────────────────────────────────────┤
│           AppController           │         StateManager         │    EventBus     │
│     ┌─────────────────────────┐   │   ┌─────────────────────────┐ │                 │
│     │  BeaconController       │   │   │  AppState               │ │                 │
│     │  SearchController       │   │   │  SessionState           │ │                 │
│     │  EmergencyController    │   │   │  ConnectionState        │ │                 │
│     └─────────────────────────┘   │   └─────────────────────────┘ │                 │
└─────────────────────────────────────────────────────────────────────────────────────┘
                                          │
┌─────────────────────────────────────────────────────────────────────────────────────┐
│                             Communication Layer                                     │
├─────────────────────────────────────────────────────────────────────────────────────┤
│                    CommunicationManager                                             │
│  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐ │
│  │BLEManager   │  │P2PManager   │  │SecurityMgr  │  │PowerManager │  │DeviceManager│ │
│  │             │  │             │  │             │  │             │  │             │ │
│  │• Advertise  │  │• WiFi Direct│  │• ECDH       │  │• Battery    │  │• Discovery  │ │
│  │• Scan       │  │• Multipeer  │  │• AES-256    │  │• Scaling    │  │• Proximity  │ │
│  │• Connect    │  │• Sockets    │  │• Auth       │  │• Optimize   │  │• Ranking    │ │
│  └─────────────┘  └─────────────┘  └─────────────┘  └─────────────┘  └─────────────┘ │
└─────────────────────────────────────────────────────────────────────────────────────┘
                                          │
┌─────────────────────────────────────────────────────────────────────────────────────┐
│                              Platform Abstraction Layer                             │
├─────────────────────────────────────────────────────────────────────────────────────┤
│  ┌─────────────────────────────────────┐  ┌─────────────────────────────────────────┐ │
│  │           iOS Platform              │  │          Android Platform              │ │
│  │                                     │  │                                         │ │
│  │ • CoreBluetooth                     │  │ • BluetoothLE API                       │ │
│  │ • MultipeerConnectivity             │  │ • Wi-Fi Direct                          │ │
│  │ • CryptoKit                         │  │ • Security Crypto                       │ │
│  │ • Network Framework                 │  │ • ConnectivityManager                   │ │
│  │ • UserNotifications                 │  │ • NotificationManager                   │ │
│  └─────────────────────────────────────┘  └─────────────────────────────────────────┘ │
└─────────────────────────────────────────────────────────────────────────────────────┘
```

## Core Component Specifications

### 1. CommunicationManager
**Purpose**: Central orchestrator for all communication operations
**Responsibilities**:
- Coordinate BLE and P2P operations
- Manage component lifecycle
- Handle cross-component messaging
- Maintain system state consistency

```
Interface: CommunicationManager
├── startBeaconMode(emergencyData: EmergencyData)
├── startSearchMode(searchCriteria: SearchCriteria)
├── stopAllOperations()
├── getActiveConnections(): List<Connection>
├── sendEmergencyData(data: EmergencyData, target: Device)
└── registerEventListener(listener: EventListener)
```

### 2. BLEManager
**Purpose**: Bluetooth Low Energy operations management
**Responsibilities**:
- BLE advertising and scanning
- Device discovery and filtering
- Signal strength monitoring
- Connection state management

```
Interface: BLEManager
├── startAdvertising(serviceData: ServiceData)
├── stopAdvertising()
├── startScanning(serviceUUID: UUID)
├── stopScanning()
├── getDiscoveredDevices(): List<BLEDevice>
├── connectToDevice(device: BLEDevice)
└── disconnectFromDevice(device: BLEDevice)
```

### 3. P2PManager
**Purpose**: Peer-to-peer data exchange management
**Responsibilities**:
- P2P session establishment
- Secure data transmission
- Connection reliability
- Multi-peer support

```
Interface: P2PManager
├── createSession(peer: Peer): Session
├── joinSession(invitation: SessionInvitation): Session
├── sendData(data: Data, session: Session)
├── closeSession(session: Session)
├── getActiveSessions(): List<Session>
└── setSessionDelegate(delegate: SessionDelegate)
```

### 4. SecurityManager
**Purpose**: Cryptographic operations and security
**Responsibilities**:
- Key generation and exchange
- Message encryption/decryption
- Authentication and verification
- Secure storage management

```
Interface: SecurityManager
├── generateKeyPair(): KeyPair
├── performKeyExchange(publicKey: PublicKey): SharedSecret
├── encryptMessage(message: Data, key: Key): EncryptedData
├── decryptMessage(encrypted: EncryptedData, key: Key): Data
├── signData(data: Data): Signature
├── verifySignature(data: Data, signature: Signature): Boolean
└── generateRotatingUUID(): UUID
```

### 5. PowerManager
**Purpose**: Battery optimization and power management
**Responsibilities**:
- Battery level monitoring
- Dynamic power scaling
- Operation scheduling
- Power consumption optimization

```
Interface: PowerManager
├── getCurrentBatteryLevel(): Float
├── getBatteryOptimizationMode(): PowerMode
├── adjustOperationForBattery(operation: Operation): OptimizedOperation
├── scheduleOperation(operation: Operation, delay: TimeInterval)
├── registerBatteryLevelListener(listener: BatteryListener)
└── enableLowPowerMode(enabled: Boolean)
```

### 6. DeviceManager
**Purpose**: Device discovery and management
**Responsibilities**:
- Device discovery coordination
- Proximity calculation
- Device ranking and filtering
- Connection management

```
Interface: DeviceManager
├── discoverDevices(criteria: DiscoveryCriteria): List<Device>
├── calculateProximity(device: Device): Distance
├── rankDevicesByProximity(devices: List<Device>): List<Device>
├── filterDevicesByCapability(devices: List<Device>, capability: Capability): List<Device>
├── getDeviceInfo(device: Device): DeviceInfo
└── isDeviceCompatible(device: Device): Boolean
```

## Data Flow Architecture

### Beacon Mode Data Flow
```
User Tap "I Need Help"
         ↓
AppController.startBeaconMode()
         ↓
StateManager.setState(BEACON_ACTIVE)
         ↓
SecurityManager.generateRotatingUUID()
         ↓
BLEManager.startAdvertising(serviceData)
         ↓
[Wait for incoming connections]
         ↓
BLEManager.onConnectionRequest()
         ↓
P2PManager.createSession(peer)
         ↓
SecurityManager.performKeyExchange()
         ↓
P2PManager.sendData(emergencyData)
```

### Search Mode Data Flow
```
User Tap "I'm Searching"
         ↓
AppController.startSearchMode()
         ↓
StateManager.setState(SEARCH_ACTIVE)
         ↓
BLEManager.startScanning(serviceUUID)
         ↓
BLEManager.onDeviceDiscovered()
         ↓
DeviceManager.calculateProximity()
         ↓
DeviceManager.rankDevicesByProximity()
         ↓
User selects device from list
         ↓
BLEManager.connectToDevice()
         ↓
P2PManager.joinSession()
         ↓
SecurityManager.performKeyExchange()
         ↓
P2PManager.receiveData(emergencyData)
```

## State Management Architecture

### Application State Machine
```
States:
- DORMANT: No active operations
- BEACON_ACTIVE: Advertising emergency beacon
- SEARCH_ACTIVE: Scanning for beacons
- CONNECTING: Establishing P2P connection
- CONNECTED: P2P session active
- DATA_EXCHANGE: Transferring emergency data
- ERROR: Handling failure scenarios

Transitions:
DORMANT → BEACON_ACTIVE (user activates beacon)
DORMANT → SEARCH_ACTIVE (user starts search)
BEACON_ACTIVE → CONNECTING (incoming connection)
SEARCH_ACTIVE → CONNECTING (user selects device)
CONNECTING → CONNECTED (successful handshake)
CONNECTED → DATA_EXCHANGE (data transfer begins)
DATA_EXCHANGE → CONNECTED (transfer complete)
Any State → ERROR (failure occurs)
ERROR → DORMANT (recovery complete)
```

### State Persistence
```
StateManager responsibilities:
- Maintain current application state
- Persist critical state across app lifecycle
- Coordinate state transitions
- Notify components of state changes
- Handle state recovery after crashes
```

## Error Handling Architecture

### Error Categories
```
1. Hardware Errors
   - BLE unavailable
   - Wi-Fi disabled
   - Low battery

2. Permission Errors
   - Bluetooth denied
   - Location denied
   - Network access denied

3. Communication Errors
   - Connection timeout
   - Transmission failure
   - Encryption error

4. Application Errors
   - Invalid state transition
   - Data corruption
   - Memory allocation failure
```

### Error Recovery Strategy
```
Error Detection → Classification → Recovery Action → User Notification

Recovery Actions:
- Automatic Retry: Network timeouts, temporary failures
- Graceful Degradation: Reduce functionality but maintain core features
- User Intervention: Permission requests, hardware issues
- Failsafe Mode: Basic emergency functionality only
```

## Performance Optimization

### Memory Management
```
- Object pooling for frequently created objects
- Lazy loading of non-critical components
- Automatic cleanup of expired sessions
- Memory pressure monitoring and response
```

### CPU Optimization
```
- Background thread processing for heavy operations
- Efficient algorithms for proximity calculations
- Minimal UI updates during data exchange
- Power-aware operation scheduling
```

### Network Optimization
```
- Adaptive transmission intervals
- Message compression for large payloads
- Connection pooling and reuse
- Intelligent retry mechanisms
```

## Testing Architecture

### Component Testing
```
Each component includes:
- Unit tests for core functionality
- Mock implementations for dependencies
- Integration tests with real hardware
- Performance benchmarks
```

### System Testing
```
- End-to-end emergency scenarios
- Cross-platform compatibility testing
- Battery life validation
- Security penetration testing
- Stress testing with multiple devices
```

This architecture ensures modularity, testability, and maintainability while meeting the critical performance and security requirements for emergency communication.
