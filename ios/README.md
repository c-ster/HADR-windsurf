# iOS Implementation

iOS-specific implementation of the HADR Beacon App using Swift, CoreBluetooth, and MultipeerConnectivity frameworks.

## Requirements

- **iOS Version**: 13.0+
- **Xcode**: 12.0+
- **Swift**: 5.0+
- **Hardware**: BLE 5.0+ capable devices

## Key Frameworks

### CoreBluetooth
- **CBPeripheralManager**: For beacon mode advertising
- **CBCentralManager**: For search mode scanning
- **CBService/CBCharacteristic**: For data exchange setup

### MultipeerConnectivity
- **MCSession**: For secure peer-to-peer data exchange
- **MCNearbyServiceAdvertiser**: For service broadcasting
- **MCNearbyServiceBrowser**: For service discovery

### Additional Frameworks
- **CryptoKit**: For ECDH key exchange and encryption
- **Network**: For network state monitoring
- **UserNotifications**: For emergency alerts
- **AVFoundation**: For audio/haptic feedback

## Architecture

```
ios/
├── HADRBeacon/                 # Main app target
│   ├── App/                    # App lifecycle and configuration
│   ├── UI/                     # User interface components
│   ├── BLE/                    # Bluetooth Low Energy implementation
│   ├── P2P/                    # MultipeerConnectivity implementation
│   ├── Security/               # iOS-specific security implementation
│   ├── Power/                  # Power management
│   └── Utils/                  # iOS utilities
├── HADRBeaconTests/           # Unit tests
├── HADRBeaconUITests/         # UI tests
└── HADRBeacon.xcodeproj       # Xcode project
```

## Key Features

### BLE Implementation
- Background advertising support (with limitations)
- Efficient scanning with service UUIDs
- RSSI-based proximity detection
- Power-optimized advertising intervals

### MultipeerConnectivity
- Automatic peer discovery
- Secure session establishment
- Reliable data transmission
- Connection state management

### iOS-Specific Optimizations
- Background app refresh handling
- Low power mode adaptation
- Notification scheduling
- Accessibility support (VoiceOver)

## Development Setup

1. Open `HADRBeacon.xcodeproj` in Xcode
2. Configure development team and bundle identifier
3. Enable required capabilities:
   - Background Modes (Bluetooth peripheral/central)
   - Bluetooth usage descriptions
   - Local networking permissions
4. Build and run on physical device (BLE requires hardware)

## Testing

- **Unit Tests**: Core functionality and business logic
- **Integration Tests**: BLE and MultipeerConnectivity
- **UI Tests**: Emergency scenario workflows
- **Device Tests**: Cross-platform communication with Android

## Deployment

- **Development**: Xcode direct deployment
- **TestFlight**: Beta testing with emergency responders
- **App Store**: Production release with emergency category
