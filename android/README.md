# Android Implementation

Android-specific implementation of the HADR Beacon App using Kotlin, BluetoothLE API, and Wi-Fi Direct P2P.

## Requirements

- **Android Version**: API 23+ (Android 6.0)
- **Target SDK**: API 34 (Android 14)
- **Kotlin**: 1.8+
- **Hardware**: BLE 5.0+ capable devices with Wi-Fi Direct support

## Key Android APIs

### Bluetooth Low Energy
- **BluetoothLeAdvertiser**: For beacon mode advertising
- **BluetoothLeScanner**: For search mode scanning
- **BluetoothGatt**: For connection management
- **ScanCallback**: For discovery results handling

### Wi-Fi Direct
- **WifiP2pManager**: For peer-to-peer networking
- **WifiP2pDevice**: For device representation
- **WifiP2pGroup**: For group management
- **WifiP2pInfo**: For connection information

### Additional APIs
- **Security Crypto**: For ECDH and encryption
- **PowerManager**: For power optimization
- **NotificationManager**: For emergency alerts
- **Vibrator**: For haptic feedback
- **LocationManager**: For permission handling

## Architecture

```
android/
├── app/
│   ├── src/main/
│   │   ├── java/com/hadr/beacon/
│   │   │   ├── app/              # Application and activities
│   │   │   ├── ui/               # User interface components
│   │   │   ├── ble/              # Bluetooth Low Energy implementation
│   │   │   ├── p2p/              # Wi-Fi Direct implementation
│   │   │   ├── security/         # Android-specific security
│   │   │   ├── power/            # Power management
│   │   │   └── utils/            # Android utilities
│   │   ├── res/                  # Resources (layouts, strings, etc.)
│   │   └── AndroidManifest.xml   # App manifest
│   ├── src/test/                 # Unit tests
│   └── src/androidTest/          # Instrumentation tests
├── gradle/                       # Gradle configuration
└── build.gradle                  # Project build configuration
```

## Key Features

### BLE Implementation
- Foreground service for continuous operation
- Adaptive scanning intervals
- RSSI-based distance estimation
- Battery-aware advertising

### Wi-Fi Direct
- Peer discovery and connection
- Group owner negotiation
- Socket-based data transfer
- Connection lifecycle management

### Android-Specific Optimizations
- Doze mode and app standby handling
- Battery optimization whitelist
- Foreground service notifications
- Runtime permission management

## Permissions Required

```xml
<!-- Bluetooth permissions -->
<uses-permission android:name="android.permission.BLUETOOTH" />
<uses-permission android:name="android.permission.BLUETOOTH_ADMIN" />
<uses-permission android:name="android.permission.BLUETOOTH_ADVERTISE" />
<uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
<uses-permission android:name="android.permission.BLUETOOTH_SCAN" />

<!-- Wi-Fi Direct permissions -->
<uses-permission android:name="android.permission.ACCESS_WIFI_STATE" />
<uses-permission android:name="android.permission.CHANGE_WIFI_STATE" />
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />

<!-- Foreground service -->
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.WAKE_LOCK" />
```

## Development Setup

1. Open project in Android Studio
2. Configure SDK versions and dependencies
3. Set up signing configuration
4. Enable developer options on test device
5. Build and install on physical device (BLE requires hardware)

## Testing

- **Unit Tests**: JUnit for core functionality
- **Integration Tests**: Espresso for UI testing
- **Device Tests**: Cross-platform communication with iOS
- **Performance Tests**: Battery and memory usage

## Deployment

- **Development**: Direct APK installation
- **Internal Testing**: Google Play Console internal testing
- **Production**: Google Play Store with emergency category
