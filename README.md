# HADR Beacon App

**Humanitarian Assistance and Disaster Relief Beacon Application**

## Overview

A lifeline mobile application for disaster-stricken areas, enabling distress signal broadcasting and search & rescue operations through decentralized, peer-to-peer networking without infrastructure dependency.

## Key Features

### Dual-Mode Operation
- **Distress Beacon Mode**: "I Need Help" - One-tap emergency broadcasting
- **Search & Rescue Mode**: "I'm Searching" - Proximity-based victim discovery

### Technical Capabilities
- **Bluetooth Low Energy 5.0+** for device discovery
- **Wi-Fi Direct/MultipeerConnectivity** for secure data exchange
- **End-to-end encryption** with ECDH key exchange
- **Rotating UUIDs** for privacy protection
- **Ultra-low power consumption** for 24+ hour operation
- **Cross-platform** iOS and Android support

## Architecture

### Communication Stack
1. **Discovery Layer**: BLE 5.0+ with custom advertisement packets
2. **Data Exchange Layer**: Wi-Fi Direct (Android) / MultipeerConnectivity (iOS)
3. **Security Layer**: ECDH key exchange with SHA-256 authentication
4. **Application Layer**: Standardized JSON payload with session encryption

### Platform Implementation
- **iOS**: Swift with CoreBluetooth and MultipeerConnectivity
- **Android**: Kotlin with BluetoothLE API and Wi-Fi Direct P2P
- **Minimum Requirements**: iOS 13+, Android API 23+ (Android 6.0)

## Development Timeline

### Phase 1: Core Development (Months 1-4)
- Month 1: Technical Architecture & Security Design
- Month 2: BLE Communication Layer
- Month 3: UI/UX Development & Basic Functionality
- Month 4: P2P Data Exchange & Power Management

### Phase 2: Security & Testing (Months 5-6)
- Month 5: Security Implementation & Audit
- Month 6: Comprehensive Testing & Optimization

### Phase 3: Deployment & Launch (Months 7-8)
- Month 7: App Store Preparation & Compliance
- Month 8: Launch & Go-to-Market

## Success Criteria
- **Technical Performance**: <2s activation time, >24hr battery life, >90% connection success rate
- **User Adoption**: 10,000+ downloads within 90 days of launch
- **Security Validation**: Zero critical vulnerabilities in security audit
- **Emergency Effectiveness**: Validated through emergency response organization testing

## Project Structure

```
hadr-beacon-app/
├── docs/                   # Documentation and specifications
├── shared/                 # Shared business logic and protocols
├── ios/                    # iOS-specific implementation
├── android/                # Android-specific implementation
├── tests/                  # Cross-platform testing
└── tools/                  # Development and deployment tools
```

## Getting Started

This project is currently in the initial setup phase. Development environment setup and architecture design are the immediate next steps.

## Stakeholders

- **Emergency Response Teams**
- **First Responders** 
- **Disaster Relief Organizations**
- **Local Communities**
- **NPS Community**

---

**Status**: Project Setup Phase  
**Next Phase**: Technical Architecture & Security Design  
**Target Launch**: Month 8 (estimated)
