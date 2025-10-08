# Shared Components

This directory contains shared business logic, protocols, and utilities that are used across both iOS and Android implementations.

## Structure

```
shared/
├── protocols/          # Communication protocol definitions
├── security/           # Cryptographic utilities and security protocols
├── models/            # Data models and structures
├── utils/             # Common utilities and helpers
└── tests/             # Shared component tests
```

## Key Components

### Communication Protocols
- BLE advertisement packet structure
- Wi-Fi Direct/MultipeerConnectivity message formats
- Handshake and authentication protocols

### Security Framework
- ECDH key exchange implementation
- UUID rotation algorithms
- Encryption/decryption utilities
- Signature verification

### Data Models
- Beacon status structures
- Device discovery models
- Emergency message formats

### Utilities
- Power management algorithms
- Signal strength calculations
- Error handling patterns

## Usage

These shared components are designed to be integrated into platform-specific implementations while maintaining consistent behavior across iOS and Android versions of the app.

## Testing

Shared components include comprehensive unit tests to ensure reliability across platforms. Tests focus on:
- Protocol compliance
- Security implementation correctness
- Cross-platform compatibility
- Edge case handling
