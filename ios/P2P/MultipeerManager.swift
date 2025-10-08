import Foundation
import MultipeerConnectivity
import Combine

/// iOS MultipeerConnectivity manager for secure P2P emergency communication
/// Handles session management, secure handshake, and encrypted data exchange
class MultipeerManager: NSObject, ObservableObject {
    
    // MARK: - Constants
    
    private static let serviceType = "hadr-beacon"
    private static let connectionTimeout: TimeInterval = 30.0
    private static let maxConcurrentSessions = 8
    
    // MARK: - Properties
    
    @Published var isAdvertising = false
    @Published var isBrowsing = false
    @Published var connectedPeers: [MCPeerID] = []
    @Published var discoveredPeers: [MCPeerID] = []
    
    private let peerID: MCPeerID
    private var session: MCSession
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    
    private var cryptoManager: CryptoManager
    private var keyExchangeManager: KeyExchangeManager
    private var authManager: AuthenticationManager
    
    // Session management
    private var activeSessions: [MCPeerID: P2PSession] = [:]
    private var sequenceNumbers: [MCPeerID: UInt32] = [:]
    private var messageQueue: [MCPeerID: [P2PMessage]] = [:]
    
    // Callbacks
    private var messageReceivedCallbacks: [(P2PMessage, MCPeerID) -> Void] = []
    private var connectionStateCallbacks: [(MCPeerID, Bool) -> Void] = []
    
    // MARK: - Initialization
    
    init(cryptoManager: CryptoManager, keyExchangeManager: KeyExchangeManager, authManager: AuthenticationManager) {
        self.cryptoManager = cryptoManager
        self.keyExchangeManager = keyExchangeManager
        self.authManager = authManager
        
        // Create unique peer ID
        let deviceName = UIDevice.current.name
        let uniqueID = UUID().uuidString.prefix(8)
        self.peerID = MCPeerID(displayName: "\(deviceName)-\(uniqueID)")
        
        // Initialize session
        self.session = MCSession(peer: peerID, securityIdentity: nil, encryptionPreference: .none) // We handle encryption ourselves
        
        super.init()
        
        session.delegate = self
        setupAdvertiser()
        setupBrowser()
    }
    
    deinit {
        stopAdvertising()
        stopBrowsing()
        disconnectAll()
    }
    
    // MARK: - Setup
    
    private func setupAdvertiser() {
        advertiser = MCNearbyServiceAdvertiser(
            peer: peerID,
            discoveryInfo: createDiscoveryInfo(),
            serviceType: Self.serviceType
        )
        advertiser?.delegate = self
    }
    
    private func setupBrowser() {
        browser = MCNearbyServiceBrowser(peer: peerID, serviceType: Self.serviceType)
        browser?.delegate = self
    }
    
    private func createDiscoveryInfo() -> [String: String] {
        // Include basic capability information for initial filtering
        return [
            "version": "1.0",
            "capabilities": "emergency,text,location",
            "battery": String(format: "%.0f", UIDevice.current.batteryLevel * 100)
        ]
    }
    
    // MARK: - Public Interface
    
    /// Start advertising for incoming connections
    func startAdvertising() {
        guard !isAdvertising else { return }
        
        advertiser?.startAdvertisingPeer()
        isAdvertising = true
        
        print("P2P: Started advertising as \(peerID.displayName)")
    }
    
    /// Stop advertising
    func stopAdvertising() {
        advertiser?.stopAdvertisingPeer()
        isAdvertising = false
        
        print("P2P: Stopped advertising")
    }
    
    /// Start browsing for nearby peers
    func startBrowsing() {
        guard !isBrowsing else { return }
        
        browser?.startBrowsingForPeers()
        isBrowsing = true
        
        print("P2P: Started browsing for peers")
    }
    
    /// Stop browsing
    func stopBrowsing() {
        browser?.stopBrowsingForPeers()
        isBrowsing = false
        discoveredPeers.removeAll()
        
        print("P2P: Stopped browsing")
    }
    
    /// Connect to a discovered peer
    /// - Parameter peer: Peer to connect to
    func connectToPeer(_ peer: MCPeerID) {
        guard !connectedPeers.contains(peer) else {
            print("P2P: Already connected to \(peer.displayName)")
            return
        }
        
        guard activeSessions.count < Self.maxConcurrentSessions else {
            print("P2P: Maximum concurrent sessions reached")
            return
        }
        
        // Invite peer to session
        browser?.invitePeer(peer, to: session, withContext: nil, timeout: Self.connectionTimeout)
        
        print("P2P: Inviting peer \(peer.displayName)")
    }
    
    /// Disconnect from a peer
    /// - Parameter peer: Peer to disconnect from
    func disconnectFromPeer(_ peer: MCPeerID) {
        session.cancelConnectPeer(peer)
        activeSessions.removeValue(forKey: peer)
        sequenceNumbers.removeValue(forKey: peer)
        messageQueue.removeValue(forKey: peer)
        
        print("P2P: Disconnected from \(peer.displayName)")
    }
    
    /// Disconnect from all peers
    func disconnectAll() {
        session.disconnect()
        activeSessions.removeAll()
        sequenceNumbers.removeAll()
        messageQueue.removeAll()
        connectedPeers.removeAll()
        
        print("P2P: Disconnected from all peers")
    }
    
    // MARK: - Message Sending
    
    /// Send emergency data to connected peers
    /// - Parameters:
    ///   - emergencyData: Emergency information to send
    ///   - peers: Specific peers to send to (nil for all connected peers)
    func sendEmergencyData(_ emergencyData: EmergencyDataPayload, to peers: [MCPeerID]? = nil) throws {
        let targetPeers = peers ?? connectedPeers
        let payloadData = try emergencyData.serialize()
        
        try sendMessage(
            type: .emergencyData,
            payload: payloadData,
            to: targetPeers,
            requiresAck: true
        )
    }
    
    /// Send text message to connected peers
    /// - Parameters:
    ///   - text: Text message to send
    ///   - peers: Specific peers to send to (nil for all connected peers)
    func sendTextMessage(_ text: String, to peers: [MCPeerID]? = nil) throws {
        let targetPeers = peers ?? connectedPeers
        let payloadData = text.data(using: .utf8) ?? Data()
        
        try sendMessage(
            type: .textMessage,
            payload: payloadData,
            to: targetPeers,
            requiresAck: false
        )
    }
    
    /// Send location data to connected peers
    /// - Parameters:
    ///   - location: Location information to send
    ///   - peers: Specific peers to send to (nil for all connected peers)
    func sendLocationData(_ location: LocationData, to peers: [MCPeerID]? = nil) throws {
        let targetPeers = peers ?? connectedPeers
        let payloadData = try JSONEncoder().encode(location)
        
        try sendMessage(
            type: .locationData,
            payload: payloadData,
            to: targetPeers,
            requiresAck: true
        )
    }
    
    /// Send generic message to peers
    private func sendMessage(type: MessageType, payload: Data, to peers: [MCPeerID], requiresAck: Bool) throws {
        for peer in peers {
            guard let session = activeSessions[peer], session.isEstablished else {
                print("P2P: No established session with \(peer.displayName)")
                continue
            }
            
            // Get next sequence number
            let sequenceNumber = getNextSequenceNumber(for: peer)
            
            // Create message
            let message = try P2PMessage(
                type: type,
                payload: payload,
                senderID: peerID.displayName,
                sequenceNumber: sequenceNumber
            )
            
            // Encrypt and send
            let encryptedData = try message.serialize(using: session.sessionKey, cryptoManager: cryptoManager)
            
            try self.session.send(encryptedData, toPeers: [peer], with: .reliable)
            
            print("P2P: Sent \(type) message to \(peer.displayName) (seq: \(sequenceNumber))")
        }
    }
    
    // MARK: - Message Receiving
    
    /// Register callback for received messages
    /// - Parameter callback: Callback function to handle received messages
    func registerMessageCallback(_ callback: @escaping (P2PMessage, MCPeerID) -> Void) {
        messageReceivedCallbacks.append(callback)
    }
    
    /// Register callback for connection state changes
    /// - Parameter callback: Callback function to handle connection changes
    func registerConnectionCallback(_ callback: @escaping (MCPeerID, Bool) -> Void) {
        connectionStateCallbacks.append(callback)
    }
    
    private func handleReceivedMessage(_ data: Data, from peer: MCPeerID) {
        guard let session = activeSessions[peer], session.isEstablished else {
            print("P2P: Received message from peer without established session")
            return
        }
        
        do {
            // Decrypt message
            let message = try P2PMessage.deserialize(
                from: data,
                using: session.sessionKey,
                cryptoManager: cryptoManager
            )
            
            // Validate message
            let lastSequence = sequenceNumbers[peer] ?? 0
            guard message.validate(expectedSender: peer.displayName, lastSequenceNumber: lastSequence) else {
                print("P2P: Invalid message from \(peer.displayName)")
                return
            }
            
            // Update sequence number
            sequenceNumbers[peer] = message.header.sequenceNumber
            
            // Handle message based on type
            switch message.header.type {
            case .handshakeRequest:
                try handleHandshakeRequest(message, from: peer)
            case .handshakeResponse:
                try handleHandshakeResponse(message, from: peer)
            case .keyExchange:
                try handleKeyExchange(message, from: peer)
            default:
                // Notify callbacks for application messages
                notifyMessageReceived(message, from: peer)
            }
            
            print("P2P: Received \(message.header.type) from \(peer.displayName)")
            
        } catch {
            print("P2P: Failed to process message from \(peer.displayName): \(error)")
        }
    }
    
    // MARK: - Secure Handshake
    
    private func initiateHandshake(with peer: MCPeerID) throws {
        // Generate ephemeral key pair for ECDH
        let publicKeyData = try keyExchangeManager.generateEphemeralKeyPair()
        
        // Create handshake request
        let message = try P2PMessage(
            type: .handshakeRequest,
            payload: publicKeyData,
            senderID: peerID.displayName,
            sequenceNumber: 1
        )
        
        // Send unencrypted handshake (no session key yet)
        let messageData = message.header.serialize() + message.payload
        try session.send(messageData, toPeers: [peer], with: .reliable)
        
        // Create pending session
        activeSessions[peer] = P2PSession(peer: peer, state: .handshaking)
        
        print("P2P: Initiated handshake with \(peer.displayName)")
    }
    
    private func handleHandshakeRequest(_ message: P2PMessage, from peer: MCPeerID) throws {
        // Generate our ephemeral key pair
        let ourPublicKey = try keyExchangeManager.generateEphemeralKeyPair()
        
        // Perform key exchange with peer's public key
        let sessionKey = try keyExchangeManager.performKeyExchange(with: message.payload)
        
        // Create handshake response
        let response = try P2PMessage(
            type: .handshakeResponse,
            payload: ourPublicKey,
            senderID: peerID.displayName,
            sequenceNumber: 1
        )
        
        // Send unencrypted response
        let responseData = response.header.serialize() + response.payload
        try session.send(responseData, toPeers: [peer], with: .reliable)
        
        // Create established session
        activeSessions[peer] = P2PSession(peer: peer, state: .established, sessionKey: sessionKey)
        
        print("P2P: Completed handshake with \(peer.displayName)")
    }
    
    private func handleHandshakeResponse(_ message: P2PMessage, from peer: MCPeerID) throws {
        guard var session = activeSessions[peer], session.state == .handshaking else {
            print("P2P: Unexpected handshake response from \(peer.displayName)")
            return
        }
        
        // Complete key exchange
        let sessionKey = try keyExchangeManager.performKeyExchange(with: message.payload)
        
        // Update session to established
        session.state = .established
        session.sessionKey = sessionKey
        activeSessions[peer] = session
        
        print("P2P: Established secure session with \(peer.displayName)")
    }
    
    private func handleKeyExchange(_ message: P2PMessage, from peer: MCPeerID) throws {
        // Handle key confirmation or rekeying
        print("P2P: Key exchange message from \(peer.displayName)")
    }
    
    // MARK: - Utility Methods
    
    private func getNextSequenceNumber(for peer: MCPeerID) -> UInt32 {
        let current = sequenceNumbers[peer] ?? 0
        let next = current + 1
        sequenceNumbers[peer] = next
        return next
    }
    
    private func notifyMessageReceived(_ message: P2PMessage, from peer: MCPeerID) {
        for callback in messageReceivedCallbacks {
            callback(message, peer)
        }
    }
    
    private func notifyConnectionStateChanged(_ peer: MCPeerID, connected: Bool) {
        for callback in connectionStateCallbacks {
            callback(peer, connected)
        }
    }
}

// MARK: - MCSessionDelegate

extension MultipeerManager: MCSessionDelegate {
    
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            
            switch state {
            case .connected:
                if !self.connectedPeers.contains(peerID) {
                    self.connectedPeers.append(peerID)
                    
                    // Initiate secure handshake
                    do {
                        try self.initiateHandshake(with: peerID)
                    } catch {
                        print("P2P: Failed to initiate handshake with \(peerID.displayName): \(error)")
                    }
                }
                self.notifyConnectionStateChanged(peerID, connected: true)
                
            case .connecting:
                print("P2P: Connecting to \(peerID.displayName)")
                
            case .notConnected:
                self.connectedPeers.removeAll { $0 == peerID }
                self.activeSessions.removeValue(forKey: peerID)
                self.sequenceNumbers.removeValue(forKey: peerID)
                self.messageQueue.removeValue(forKey: peerID)
                self.notifyConnectionStateChanged(peerID, connected: false)
                
            @unknown default:
                break
            }
        }
    }
    
    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        handleReceivedMessage(data, from: peerID)
    }
    
    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {
        // Handle incoming streams if needed for file transfer
        print("P2P: Received stream from \(peerID.displayName)")
    }
    
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {
        // Handle incoming resources
        print("P2P: Started receiving resource from \(peerID.displayName)")
    }
    
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {
        // Handle completed resource transfer
        print("P2P: Finished receiving resource from \(peerID.displayName)")
    }
}

// MARK: - MCNearbyServiceAdvertiserDelegate

extension MultipeerManager: MCNearbyServiceAdvertiserDelegate {
    
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        
        // Auto-accept invitations (in production, might want user confirmation)
        print("P2P: Received invitation from \(peerID.displayName)")
        invitationHandler(true, session)
    }
}

// MARK: - MCNearbyServiceBrowserDelegate

extension MultipeerManager: MCNearbyServiceBrowserDelegate {
    
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            
            if !self.discoveredPeers.contains(peerID) {
                self.discoveredPeers.append(peerID)
                print("P2P: Discovered peer \(peerID.displayName)")
            }
        }
    }
    
    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        DispatchQueue.main.async { [weak self] in
            self?.discoveredPeers.removeAll { $0 == peerID }
            print("P2P: Lost peer \(peerID.displayName)")
        }
    }
}

// MARK: - Supporting Types

/// P2P session state management
struct P2PSession {
    let peer: MCPeerID
    var state: SessionState
    var sessionKey: SymmetricKey?
    let createdAt: Date
    
    init(peer: MCPeerID, state: SessionState, sessionKey: SymmetricKey? = nil) {
        self.peer = peer
        self.state = state
        self.sessionKey = sessionKey
        self.createdAt = Date()
    }
    
    var isEstablished: Bool {
        return state == .established && sessionKey != nil
    }
}

/// Session states
enum SessionState {
    case connecting
    case handshaking
    case established
    case disconnected
}
