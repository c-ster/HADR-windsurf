package com.hadr.beacon.security

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.KeyStore
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.Mac
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec
import java.util.*
import java.nio.ByteBuffer

/**
 * Core cryptographic operations manager for HADR Beacon App
 * Provides secure encryption, decryption, and key management
 */
class CryptoManager {
    
    companion object {
        private const val MASTER_KEY_ALIAS = "hadr_beacon_master_key"
        private const val KEY_SIZE = 256 // bits
        private const val IV_SIZE = 12  // bytes for GCM
        private const val TAG_SIZE = 16 // bytes for GCM
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val AES_GCM_TRANSFORMATION = "AES/GCM/NoPadding"
        private const val HMAC_ALGORITHM = "HmacSHA256"
    }
    
    private val keyStore: KeyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
    private val secureRandom = SecureRandom()
    private var masterKey: SecretKey? = null
    
    init {
        loadOrGenerateMasterKey()
    }
    
    // MARK: - Master Key Management
    
    /**
     * Load existing master key or generate new one
     */
    private fun loadOrGenerateMasterKey() {
        masterKey = if (keyStore.containsAlias(MASTER_KEY_ALIAS)) {
            keyStore.getKey(MASTER_KEY_ALIAS, null) as SecretKey
        } else {
            generateAndStoreMasterKey()
        }
    }
    
    /**
     * Generate and store new master key in Android Keystore
     */
    private fun generateAndStoreMasterKey(): SecretKey {
        val keyGenerator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
        
        val keyGenParameterSpec = KeyGenParameterSpec.Builder(
            MASTER_KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT or KeyProperties.PURPOSE_SIGN
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(KEY_SIZE)
            .setUserAuthenticationRequired(false)
            .build()
        
        keyGenerator.init(keyGenParameterSpec)
        return keyGenerator.generateKey()
    }
    
    /**
     * Get master key for UUID rotation and signatures
     */
    fun getMasterKey(): SecretKey? = masterKey
    
    // MARK: - Message Encryption/Decryption
    
    /**
     * Encrypt message data using AES-256-GCM
     * @param data Plain text data to encrypt
     * @param key Session key for encryption
     * @return Encrypted message with IV and authentication tag
     */
    @Throws(CryptoException::class)
    fun encryptMessage(data: ByteArray, key: SecretKey): EncryptedMessage {
        try {
            val iv = generateRandomBytes(IV_SIZE)
            val cipher = Cipher.getInstance(AES_GCM_TRANSFORMATION)
            val gcmSpec = GCMParameterSpec(TAG_SIZE * 8, iv)
            
            cipher.init(Cipher.ENCRYPT_MODE, key, gcmSpec)
            val encryptedData = cipher.doFinal(data)
            
            // GCM mode appends the tag to the ciphertext
            val ciphertext = encryptedData.sliceArray(0 until encryptedData.size - TAG_SIZE)
            val tag = encryptedData.sliceArray(encryptedData.size - TAG_SIZE until encryptedData.size)
            
            return EncryptedMessage(iv, ciphertext, tag)
        } catch (e: Exception) {
            throw CryptoException("Encryption failed", e)
        }
    }
    
    /**
     * Decrypt message data using AES-256-GCM
     * @param encryptedMessage Encrypted message with IV and tag
     * @param key Session key for decryption
     * @return Decrypted plain text data
     */
    @Throws(CryptoException::class)
    fun decryptMessage(encryptedMessage: EncryptedMessage, key: SecretKey): ByteArray {
        try {
            val cipher = Cipher.getInstance(AES_GCM_TRANSFORMATION)
            val gcmSpec = GCMParameterSpec(TAG_SIZE * 8, encryptedMessage.iv)
            
            cipher.init(Cipher.DECRYPT_MODE, key, gcmSpec)
            
            // Combine ciphertext and tag for GCM decryption
            val encryptedData = encryptedMessage.ciphertext + encryptedMessage.tag
            return cipher.doFinal(encryptedData)
        } catch (e: Exception) {
            throw CryptoException("Decryption failed", e)
        }
    }
    
    // MARK: - Digital Signatures
    
    /**
     * Create HMAC signature for data authentication
     * @param data Data to sign
     * @param key Signing key
     * @return HMAC-SHA256 signature
     */
    fun createSignature(data: ByteArray, key: SecretKey): ByteArray {
        val mac = Mac.getInstance(HMAC_ALGORITHM)
        mac.init(key)
        return mac.doFinal(data)
    }
    
    /**
     * Verify HMAC signature
     * @param data Original data
     * @param signature Signature to verify
     * @param key Verification key
     * @return True if signature is valid
     */
    fun verifySignature(data: ByteArray, signature: ByteArray, key: SecretKey): Boolean {
        val expectedSignature = createSignature(data, key)
        return signature.contentEquals(expectedSignature)
    }
    
    /**
     * Create truncated signature for BLE advertisements (4 bytes)
     * @param data Data to sign
     * @param key Signing key
     * @return 4-byte truncated signature
     */
    fun createTruncatedSignature(data: ByteArray, key: SecretKey): ByteArray {
        val fullSignature = createSignature(data, key)
        return fullSignature.sliceArray(0 until 4)
    }
    
    // MARK: - UUID Generation
    
    /**
     * Generate rotating UUID for privacy protection
     * @param timestamp Time window for rotation (15-20 minutes)
     * @return Rotating UUID based on master key and timestamp
     */
    @Throws(CryptoException::class)
    fun generateRotatingUUID(timestamp: Long): UUID {
        val masterKey = this.masterKey ?: throw CryptoException("Master key unavailable")
        
        val timeWindow = timestamp / (15 * 60 * 1000) // 15-minute windows
        val timeData = ByteBuffer.allocate(8).putLong(timeWindow).array()
        
        val rotationSeed = createSignature(timeData, masterKey)
        val rotationBytes = rotationSeed.sliceArray(0 until 16)
        
        val buffer = ByteBuffer.wrap(rotationBytes)
        val mostSigBits = buffer.long
        val leastSigBits = buffer.long
        
        return UUID(mostSigBits, leastSigBits)
    }
    
    // MARK: - Random Generation
    
    /**
     * Generate cryptographically secure random bytes
     * @param count Number of bytes to generate
     * @return Random data
     */
    fun generateRandomBytes(count: Int): ByteArray {
        val bytes = ByteArray(count)
        secureRandom.nextBytes(bytes)
        return bytes
    }
    
    // MARK: - Memory Security
    
    /**
     * Securely clear sensitive data from memory
     * @param data Data to clear
     */
    fun secureClear(data: ByteArray) {
        Arrays.fill(data, 0.toByte())
    }
    
    /**
     * Create session key from raw bytes
     * @param keyBytes Raw key material
     * @return SecretKey for AES operations
     */
    fun createSessionKey(keyBytes: ByteArray): SecretKey {
        require(keyBytes.size == KEY_SIZE / 8) { "Invalid key size: ${keyBytes.size}" }
        return SecretKeySpec(keyBytes, KeyProperties.KEY_ALGORITHM_AES)
    }
}

/**
 * Encrypted message container
 */
data class EncryptedMessage(
    val iv: ByteArray,           // 12 bytes - initialization vector
    val ciphertext: ByteArray,   // Variable - encrypted payload
    val tag: ByteArray           // 16 bytes - authentication tag
) {
    
    /**
     * Total size of encrypted message
     */
    val totalSize: Int
        get() = iv.size + ciphertext.size + tag.size
    
    /**
     * Serialize to byte array for transmission
     */
    fun serialize(): ByteArray {
        val result = ByteArray(totalSize)
        var offset = 0
        
        System.arraycopy(iv, 0, result, offset, iv.size)
        offset += iv.size
        
        System.arraycopy(ciphertext, 0, result, offset, ciphertext.size)
        offset += ciphertext.size
        
        System.arraycopy(tag, 0, result, offset, tag.size)
        
        return result
    }
    
    companion object {
        /**
         * Deserialize from received data
         * @param data Serialized encrypted message
         * @return EncryptedMessage object
         */
        @Throws(CryptoException::class)
        fun deserialize(data: ByteArray): EncryptedMessage {
            if (data.size < CryptoManager.IV_SIZE + CryptoManager.TAG_SIZE) {
                throw CryptoException("Invalid message format: too short")
            }
            
            val iv = data.sliceArray(0 until CryptoManager.IV_SIZE)
            val tag = data.sliceArray(data.size - CryptoManager.TAG_SIZE until data.size)
            val ciphertext = data.sliceArray(CryptoManager.IV_SIZE until data.size - CryptoManager.TAG_SIZE)
            
            return EncryptedMessage(iv, ciphertext, tag)
        }
    }
    
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (javaClass != other?.javaClass) return false
        
        other as EncryptedMessage
        
        if (!iv.contentEquals(other.iv)) return false
        if (!ciphertext.contentEquals(other.ciphertext)) return false
        if (!tag.contentEquals(other.tag)) return false
        
        return true
    }
    
    override fun hashCode(): Int {
        var result = iv.contentHashCode()
        result = 31 * result + ciphertext.contentHashCode()
        result = 31 * result + tag.contentHashCode()
        return result
    }
}

/**
 * Cryptographic exceptions
 */
class CryptoException(message: String, cause: Throwable? = null) : Exception(message, cause)

/**
 * Cryptographic error types
 */
enum class CryptoError(val message: String) {
    MASTER_KEY_UNAVAILABLE("Master key is not available"),
    ENCRYPTION_FAILED("Failed to encrypt message"),
    DECRYPTION_FAILED("Failed to decrypt message"),
    INVALID_MESSAGE_FORMAT("Invalid encrypted message format"),
    KEY_GENERATION_FAILED("Failed to generate cryptographic key"),
    SIGNATURE_VERIFICATION_FAILED("Signature verification failed")
}
