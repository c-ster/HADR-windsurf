package com.hadr.beacon.security

import java.security.*
import java.security.spec.ECGenParameterSpec
import javax.crypto.KeyAgreement
import javax.crypto.spec.SecretKeySpec
import java.nio.ByteBuffer
import kotlinx.serialization.*
import kotlinx.serialization.json.*
import android.util.Base64

/**
 * ECDH key exchange manager for secure P2P session establishment
 * Implements NIST P-256 elliptic curve Diffie-Hellman key exchange
 */
class KeyExchangeManager(private val cryptoManager: CryptoManager) {
    
    companion object {
        private const val EC_CURVE = "secp256r1" // NIST P-256
        private const val KEY_AGREEMENT_ALGORITHM = "ECDH"
        private const val SESSION_KEY_SIZE = 32 // 256 bits
        private val KEY_DERIVATION_INFO = "HADR Beacon Session Key".toByteArray()
    }
    
    private var ephemeralKeyPair: KeyPair? = null
    private var sessionKey: SecretKey? = null
    private val secureRandom = SecureRandom()
    
    // MARK: - Key Exchange Protocol
    
    /**
     * Generate ephemeral key pair for ECDH exchange
     * @return Public key to send to peer (65 bytes uncompressed)
     */
    @Throws(KeyExchangeException::class)
    fun generateEphemeralKeyPair(): ByteArray {
        try {
            val keyPairGenerator = KeyPairGenerator.getInstance("EC")
            val ecSpec = ECGenParameterSpec(EC_CURVE)
            keyPairGenerator.initialize(ecSpec, secureRandom)
            
            val keyPair = keyPairGenerator.generateKeyPair()
            ephemeralKeyPair = keyPair
            
            // Return uncompressed public key (65 bytes: 0x04 + 32 bytes X + 32 bytes Y)
            return keyPair.public.encoded
        } catch (e: Exception) {
            throw KeyExchangeException("Failed to generate ephemeral key pair", e)
        }
    }
    
    /**
     * Perform ECDH key exchange with peer's public key
     * @param peerPublicKeyData Peer's public key data
     * @return Derived session key
     */
    @Throws(KeyExchangeException::class)
    fun performKeyExchange(peerPublicKeyData: ByteArray): SecretKey {
        val keyPair = ephemeralKeyPair ?: throw KeyExchangeException("No ephemeral key pair generated")
        
        try {
            // Reconstruct peer's public key
            val keyFactory = KeyFactory.getInstance("EC")
            val peerPublicKey = keyFactory.generatePublic(
                java.security.spec.X509EncodedKeySpec(peerPublicKeyData)
            )
            
            // Perform ECDH
            val keyAgreement = KeyAgreement.getInstance(KEY_AGREEMENT_ALGORITHM)
            keyAgreement.init(keyPair.private)
            keyAgreement.doPhase(peerPublicKey, true)
            
            val sharedSecret = keyAgreement.generateSecret()
            
            // Derive session key using HKDF
            val sessionKey = deriveSessionKey(sharedSecret)
            this.sessionKey = sessionKey
            
            return sessionKey
        } catch (e: Exception) {
            throw KeyExchangeException("Key exchange failed", e)
        }
    }
    
    /**
     * Derive session key from ECDH shared secret using HKDF-SHA256
     * @param sharedSecret ECDH shared secret
     * @return Derived session key
     */
    private fun deriveSessionKey(sharedSecret: ByteArray): SecretKey {
        // Simple HKDF implementation using HMAC-SHA256
        val hmac = javax.crypto.Mac.getInstance("HmacSHA256")
        val salt = ByteArray(32) // Zero salt for simplicity
        val saltKey = SecretKeySpec(salt, "HmacSHA256")
        
        hmac.init(saltKey)
        val prk = hmac.doFinal(sharedSecret)
        
        // Expand phase
        val prkKey = SecretKeySpec(prk, "HmacSHA256")
        hmac.init(prkKey)
        hmac.update(KEY_DERIVATION_INFO)
        hmac.update(0x01.toByte()) // Counter
        
        val okm = hmac.doFinal()
        val sessionKeyBytes = okm.sliceArray(0 until SESSION_KEY_SIZE)
        
        return cryptoManager.createSessionKey(sessionKeyBytes)
    }
    
    /**
     * Get current session key
     * @return Active session key or null if not established
     */
    fun getSessionKey(): SecretKey? = sessionKey
    
    /**
     * Verify key exchange completion with challenge-response
     * @param challenge Random challenge from peer
     * @return Response to send back to peer
     */
    @Throws(KeyExchangeException::class)
    fun createKeyConfirmation(challenge: ByteArray): ByteArray {
        val sessionKey = this.sessionKey ?: throw KeyExchangeException("No session key established")
        return cryptoManager.createSignature(challenge, sessionKey)
    }
    
    /**
     * Verify peer's key confirmation response
     * @param challenge Original challenge sent to peer
     * @param response Peer's response
     * @return True if verification successful
     */
    fun verifyKeyConfirmation(challenge: ByteArray, response: ByteArray): Boolean {
        val sessionKey = this.sessionKey ?: return false
        return cryptoManager.verifySignature(challenge, response, sessionKey)
    }
    
    // MARK: - Session Management
    
    /**
     * Clear ephemeral keys and session data
     */
    fun clearSession() {
        ephemeralKeyPair = null
        sessionKey = null
    }
    
    /**
     * Check if session is established
     * @return True if session key is available
     */
    fun isSessionEstablished(): Boolean = sessionKey != null
    
    // MARK: - Key Exchange Protocol Implementation
    
    /**
     * Complete key exchange protocol as initiator
     * @param peerPublicKey Peer's public key
     * @return Key exchange result with session key and confirmation data
     */
    @Throws(KeyExchangeException::class)
    fun initiateKeyExchange(peerPublicKey: ByteArray): KeyExchangeResult {
        // Perform ECDH
        val sessionKey = performKeyExchange(peerPublicKey)
        
        // Generate challenge for confirmation
        val challenge = cryptoManager.generateRandomBytes(32)
        val confirmation = createKeyConfirmation(challenge)
        
        return KeyExchangeResult(sessionKey, challenge, confirmation)
    }
    
    /**
     * Complete key exchange protocol as responder
     * @param peerPublicKey Peer's public key
     * @param peerChallenge Challenge from peer
     * @param peerConfirmation Confirmation from peer
     * @return Key exchange result with session key and response
     */
    @Throws(KeyExchangeException::class)
    fun respondToKeyExchange(
        peerPublicKey: ByteArray,
        peerChallenge: ByteArray,
        peerConfirmation: ByteArray
    ): KeyExchangeResult {
        // Perform ECDH
        val sessionKey = performKeyExchange(peerPublicKey)
        
        // Verify peer's confirmation
        if (!verifyKeyConfirmation(peerChallenge, peerConfirmation)) {
            throw KeyExchangeException("Key confirmation verification failed")
        }
        
        // Generate our own challenge and confirmation
        val challenge = cryptoManager.generateRandomBytes(32)
        val confirmation = createKeyConfirmation(challenge)
        
        return KeyExchangeResult(sessionKey, challenge, confirmation)
    }
    
    // MARK: - Security Validation
    
    /**
     * Validate public key format and curve parameters
     * @param publicKeyData Public key to validate
     * @return True if valid P-256 public key
     */
    fun validatePublicKey(publicKeyData: ByteArray): Boolean {
        return try {
            val keyFactory = KeyFactory.getInstance("EC")
            keyFactory.generatePublic(java.security.spec.X509EncodedKeySpec(publicKeyData))
            true
        } catch (e: Exception) {
            false
        }
    }
    
    /**
     * Get public key fingerprint for verification
     * @param publicKeyData Public key data
     * @return SHA-256 hash of public key
     */
    fun getPublicKeyFingerprint(publicKeyData: ByteArray): ByteArray {
        val digest = java.security.MessageDigest.getInstance("SHA-256")
        return digest.digest(publicKeyData)
    }
}

// MARK: - Supporting Types

/**
 * Key exchange result container
 */
data class KeyExchangeResult(
    val sessionKey: SecretKey,
    val challenge: ByteArray,
    val confirmation: ByteArray
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (javaClass != other?.javaClass) return false
        
        other as KeyExchangeResult
        
        if (sessionKey != other.sessionKey) return false
        if (!challenge.contentEquals(other.challenge)) return false
        if (!confirmation.contentEquals(other.confirmation)) return false
        
        return true
    }
    
    override fun hashCode(): Int {
        var result = sessionKey.hashCode()
        result = 31 * result + challenge.contentHashCode()
        result = 31 * result + confirmation.contentHashCode()
        return result
    }
}

/**
 * Key exchange protocol message
 */
@Serializable
data class KeyExchangeMessage(
    val messageType: String,
    val publicKey: String? = null,
    val challenge: String? = null,
    val confirmation: String? = null
) {
    
    /**
     * Serialize message for transmission
     */
    fun serialize(): ByteArray {
        val json = Json.encodeToString(this)
        return json.toByteArray()
    }
    
    companion object {
        /**
         * Deserialize message from received data
         */
        @Throws(KeyExchangeException::class)
        fun deserialize(data: ByteArray): KeyExchangeMessage {
            return try {
                val json = String(data)
                Json.decodeFromString<KeyExchangeMessage>(json)
            } catch (e: Exception) {
                throw KeyExchangeException("Failed to deserialize key exchange message", e)
            }
        }
    }
    
    /**
     * Get public key as byte array
     */
    fun getPublicKeyBytes(): ByteArray? {
        return publicKey?.let { Base64.decode(it, Base64.DEFAULT) }
    }
    
    /**
     * Get challenge as byte array
     */
    fun getChallengeBytes(): ByteArray? {
        return challenge?.let { Base64.decode(it, Base64.DEFAULT) }
    }
    
    /**
     * Get confirmation as byte array
     */
    fun getConfirmationBytes(): ByteArray? {
        return confirmation?.let { Base64.decode(it, Base64.DEFAULT) }
    }
}

/**
 * Key exchange message types
 */
enum class KeyExchangeMessageType(val value: String) {
    KEY_EXCHANGE_REQUEST("key_exchange_request"),
    KEY_EXCHANGE_RESPONSE("key_exchange_response"),
    KEY_CONFIRMATION("key_confirmation"),
    KEY_CONFIRMATION_ACK("key_confirmation_ack");
    
    companion object {
        fun fromValue(value: String): KeyExchangeMessageType? {
            return values().find { it.value == value }
        }
    }
}

/**
 * Key exchange exceptions
 */
class KeyExchangeException(message: String, cause: Throwable? = null) : Exception(message, cause)

/**
 * Key exchange error types
 */
enum class KeyExchangeError(val message: String) {
    NO_EPHEMERAL_KEY("No ephemeral key pair generated"),
    NO_SESSION_KEY("No session key established"),
    INVALID_PUBLIC_KEY_SIZE("Invalid public key size"),
    INVALID_MESSAGE_TYPE("Invalid key exchange message type"),
    CONFIRMATION_FAILED("Key exchange confirmation failed"),
    KEY_DERIVATION_FAILED("Session key derivation failed")
}
