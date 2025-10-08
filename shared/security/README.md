# Security Framework - HADR Beacon App

## Overview

Comprehensive security framework providing military-grade protection for emergency communication while maintaining usability in disaster scenarios.

## Security Components

### Core Managers

#### 1. CryptoManager
**Purpose**: Core cryptographic operations
**Files**: `CryptoManager.swift`, `CryptoManager.kt`
**Key Features**:
- AES-256-GCM encryption/decryption
- HMAC-SHA256 signatures
- Secure random generation
- Master key management via Keychain/Keystore
- Rotating UUID generation

#### 2. KeyExchangeManager  
**Purpose**: ECDH key exchange protocol
**Files**: `KeyExchangeManager.swift`, `KeyExchangeManager.kt`
**Key Features**:
- NIST P-256 elliptic curve operations
- Ephemeral key pair generation
- Session key derivation using HKDF-SHA256
- Challenge-response confirmation
- Perfect forward secrecy

#### 3. PrivacyManager
**Purpose**: Privacy protection and tracking prevention
**Files**: `PrivacyManager.swift`
**Key Features**:
- UUID rotation every 15-20 minutes
- Metadata minimization
- Timing jitter for traffic analysis prevention
- Ephemeral device identifiers
- Secure data cleanup

#### 4. AuthenticationManager
**Purpose**: Message and device authentication
**Files**: `AuthenticationManager.swift`
**Key Features**:
- App signature verification (4-byte for BLE)
- Message authentication with timestamps
- Anti-replay protection via sequence numbers
- Device identity verification
- Secure state management

## Security Architecture

### Layered Protection
```
Application Security (Input validation, memory protection)
         ↓
Message Security (AES-256-GCM, authentication codes)
         ↓
Session Security (ECDH key exchange, forward secrecy)
         ↓
Transport Security (BLE signatures, P2P verification)
```

### Threat Mitigation
- **Passive Eavesdropping**: AES-256-GCM encryption
- **Man-in-the-Middle**: ECDH key exchange + signatures
- **Device Tracking**: Rotating UUIDs (15-20 min cycles)
- **App Spoofing**: Cryptographic app signatures
- **Replay Attacks**: Timestamps and sequence numbers
- **Data Exposure**: Ephemeral storage, perfect forward secrecy

## Implementation Guide

### iOS Integration
```swift
// Initialize security framework
let cryptoManager = CryptoManager()
let keyExchange = KeyExchangeManager(cryptoManager: cryptoManager)
let privacyManager = PrivacyManager(cryptoManager: cryptoManager)
let authManager = AuthenticationManager(cryptoManager: cryptoManager)

// Generate rotating UUID for BLE advertising
let currentUUID = privacyManager.getCurrentUUID()

// Create authenticated BLE advertisement
let adData = createAdvertisementData(uuid: currentUUID, status: emergencyStatus)
let signature = authManager.createAppSignature(for: adData)
```

### Android Integration
```kotlin
// Initialize security framework
val cryptoManager = CryptoManager()
val keyExchange = KeyExchangeManager(cryptoManager)
val authManager = AuthenticationManager(cryptoManager)

// Perform key exchange
val publicKey = keyExchange.generateEphemeralKeyPair()
val sessionKey = keyExchange.performKeyExchange(peerPublicKey)

// Encrypt emergency message
val encryptedMessage = cryptoManager.encryptMessage(messageData, sessionKey)
```

### Key Exchange Protocol
```
1. BLE Discovery with signature verification
2. Generate ephemeral ECDH key pairs
3. Exchange public keys over P2P transport
4. Compute shared secret using ECDH
5. Derive session key using HKDF-SHA256
6. Confirm key derivation with challenge-response
7. Begin encrypted communication
```

## Security Standards Compliance

### Cryptographic Standards
- **FIPS 140-2**: Cryptographic module validation
- **NIST SP 800-56A**: ECDH key agreement
- **NIST SP 800-108**: Key derivation functions
- **RFC 5869**: HKDF key derivation

### Privacy Standards
- **GDPR**: Data minimization and privacy by design
- **CCPA**: Consumer privacy rights compliance
- **HIPAA**: Health information protection

### Mobile Security
- **OWASP Mobile Top 10**: Application security guidelines
- **Common Criteria**: Security evaluation standards

## Testing Framework

### Security Tests
**File**: `SecurityTests.swift`
**Coverage**:
- Encryption/decryption correctness
- Key exchange protocol validation
- Signature verification
- UUID rotation and validation
- Anti-replay protection
- Performance benchmarks

### Test Categories
1. **Unit Tests**: Individual component functionality
2. **Integration Tests**: Cross-component communication
3. **Security Tests**: Cryptographic correctness
4. **Performance Tests**: Latency and throughput
5. **Adversarial Tests**: Attack resistance

## Performance Specifications

### Latency Targets
- **Key Generation**: <100ms
- **Encryption/Decryption**: <10ms for 1KB message
- **Signature Creation**: <5ms
- **UUID Rotation**: <1ms

### Memory Usage
- **CryptoManager**: <1MB persistent
- **KeyExchangeManager**: <512KB per session
- **PrivacyManager**: <256KB for UUID history
- **AuthenticationManager**: <1MB for sequence tracking

### Power Consumption
- **Encryption Operations**: <1mA peak
- **Key Exchange**: <5mA for 2-3 seconds
- **UUID Generation**: <0.1mA for <1ms
- **Signature Verification**: <0.5mA for <5ms

## Security Configuration

### Development Environment
```swift
// Debug mode - additional logging
#if DEBUG
let securityConfig = SecurityConfig(
    logLevel: .verbose,
    enableSecurityMetrics: true,
    allowWeakCrypto: false // Never allow even in debug
)
#endif
```

### Production Environment
```swift
// Production - minimal logging, maximum security
let securityConfig = SecurityConfig(
    logLevel: .error,
    enableSecurityMetrics: false,
    enforceStrictValidation: true,
    enableAntiTampering: true
)
```

## Emergency Considerations

### Disaster Scenario Optimizations
- **Reduced Key Rotation**: Extend UUID rotation to 30 minutes if battery <20%
- **Simplified Handshake**: Skip optional confirmation steps if critically low power
- **Graceful Degradation**: Basic emergency data transmission even if crypto fails
- **Recovery Mode**: Automatic security reset after extended disconnection

### Failsafe Mechanisms
- **Crypto Fallback**: Revert to basic authentication if advanced crypto unavailable
- **Battery Protection**: Disable non-essential security features when battery <10%
- **Emergency Override**: Allow unencrypted emergency beacon as last resort
- **Automatic Recovery**: Self-healing security state after system restart

## Deployment Checklist

### Pre-Deployment Security Audit
- [ ] All cryptographic implementations reviewed
- [ ] Key management procedures validated
- [ ] Privacy protection mechanisms tested
- [ ] Anti-replay protection verified
- [ ] Performance benchmarks met
- [ ] Cross-platform compatibility confirmed

### Security Monitoring
- [ ] Crypto operation failure rates
- [ ] Key exchange success rates
- [ ] UUID rotation timing accuracy
- [ ] Authentication failure patterns
- [ ] Performance degradation alerts

This security framework provides enterprise-grade protection while maintaining the simplicity and reliability required for emergency communication scenarios.
