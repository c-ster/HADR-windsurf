# HADR Beacon App - Product Requirements Document

**Version**: 2.0  
**Last Updated**: October 6, 2025  
**Product Manager**: Craig  

## Executive Summary

### Objective
Develop a lifeline mobile application for individuals in disaster-stricken areas, enabling them to send and receive distress signals using smartphones without reliance on external infrastructure through a decentralized, peer-to-peer network.

### Scope
Cross-platform mobile application (iOS/Android) with dual-mode functionality for emergency beacon broadcasting and search & rescue operations, featuring intelligent power management, end-to-end encryption, and infrastructure-independent operation.

## Problem Statement

Current emergency communication solutions suffer from critical limitations:
- Dependency on existing cellular/internet infrastructure that frequently fails during disasters
- Complex interfaces that are difficult to use under stress
- Privacy concerns and potential tracking vulnerabilities
- High power consumption reducing device operational time
- Lack of secure peer-to-peer discovery mechanisms

## Core Features

### Mode 1: Distress Beacon ("I Need Help")
- **One-Tap Activation**: Single, large button interface for immediate activation
- **Status Input**: Optional critical information input through simplified interface
- **Controlled Broadcasting**: Minimal BLE advertising with Wi-Fi Direct activation only on secure connection requests
- **Ephemeral Identity**: Rotating identifiers to prevent tracking
- **Power Optimization**: Ultra-low-power BLE advertising with dynamic scaling

### Mode 2: Search & Rescue ("I'm Searching") 
- **One-Tap Scanning**: Large button to begin proximity-based device discovery
- **Secure Discovery**: BLE scanning with cryptographic signature verification
- **Proximity Ranking**: Signal strength-based ordering of detected beacons
- **Connection by Consent**: Secure handshake protocol for data exchange
- **Real-time Updates**: Dynamic list refresh with signal strength indicators

## Technical Requirements

### Communication Protocol Stack
- **Layer 1 (Discovery)**: Bluetooth Low Energy 5.0+ with custom advertisement packets
- **Layer 2 (Data Exchange)**: Wi-Fi Direct (Android) / MultipeerConnectivity (iOS)
- **Cryptographic Handshake**: ECDH key exchange with SHA-256 authentication
- **Message Format**: Standardized JSON payload with session-based encryption

### Security & Privacy Framework
- **Zero Activity When Dormant**: No radio transmission unless explicitly activated
- **Rotating Identifiers**: 15-20 minute UUID rotation cycle during active sessions
- **Signal Authentication**: Cryptographic signature verification for legitimate app detection
- **Minimal Data Exposure**: Personal information only shared after secure connection establishment
- **No Central Storage**: Completely decentralized with no server-side data retention

### Power Management System
- **Dynamic Power Scaling**: Automatic adjustment based on battery level and network conditions
- **Intelligent Broadcasting**: Power-aware transmission intervals with exponential backoff
- **Background Optimization**: Foreground-only operation with clear user indication
- **Battery Monitoring**: Real-time power consumption feedback to users

## Success Metrics
- **Technical Performance**: <2s activation time, >24hr battery life, >90% connection success rate
- **User Adoption**: 10,000+ downloads within 90 days of launch
- **Emergency Effectiveness**: Validated through emergency response organization testing
- **Security Validation**: Zero critical vulnerabilities in security audit

## Compliance & Regulatory Considerations

### Data Privacy Compliance
- **GDPR**: No personal data retention, user consent for all data processing
- **CCPA**: Clear privacy disclosures and user control over data sharing
- **HIPAA**: Medical status information encrypted and access-controlled

### Emergency Communications Standards
- **FCC Part 97**: Amateur radio integration compliance where applicable
- **International Emergency Frequencies**: Coordination with existing emergency communication protocols
- **Incident Command System (ICS)**: Integration compatibility with standardized emergency response procedures

## Assumptions
- Target users have smartphones with BLE 5.0+ capability
- Emergency scenarios will have some devices within BLE range (10-50 meters)
- Users can complete basic app setup before emergency situations arise
- Battery technology will support minimum 24-hour operation under emergency conditions
- App store distribution will be approved for emergency/safety category applications
