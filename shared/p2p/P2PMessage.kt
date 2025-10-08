package com.hadr.beacon.p2p

import kotlinx.serialization.*
import kotlinx.serialization.json.*
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * P2P message protocol for secure emergency data exchange
 * Implements encrypted message format with authentication and reliability
 */
@Serializable
data class P2PMessage(
    val header: MessageHeader,
    val payload: ByteArray,
    val signature: ByteArray = ByteArray(0)
) {
    
    companion object {
        const val MAX_MESSAGE_SIZE = 1024 * 64 // 64KB max message size
        const val HEADER_SIZE = 32 // Fixed header size
        const val MAX_PAYLOAD_SIZE = MAX_MESSAGE_SIZE - HEADER_SIZE
        
        /**
         * Create new P2P message
         */
        fun create(
            type: MessageType,
            payload: ByteArray,
            senderID: String,
            sequenceNumber: UInt,
            timestamp: Long = System.currentTimeMillis()
        ): P2PMessage {
            require(payload.size <= MAX_PAYLOAD_SIZE) { "Payload too large" }
            
            val header = MessageHeader(
                version = 1u,
                type = type,
                payloadSize = payload.size.toUInt(),
                senderID = senderID.take(8).padEnd(8, '\u0000'),
                sequenceNumber = sequenceNumber,
                timestamp = timestamp,
                flags = MessageFlags(isEncrypted = type.requiresEncryption)
            )
            
            return P2PMessage(header, payload)
        }
    }
    
    /**
     * Serialize message for transmission with encryption
     */
    fun serialize(sessionKey: javax.crypto.SecretKey, cryptoManager: CryptoManager): ByteArray {
        // Create message data (header + payload)
        val messageData = header.serialize() + payload
        
        // Encrypt the entire message
        val encryptedMessage = cryptoManager.encryptMessage(messageData, sessionKey)
        
        // Create final packet: [encrypted_data][iv][tag]
        return encryptedMessage.data + encryptedMessage.iv + encryptedMessage.tag
    }
    
    /**
     * Serialize message without encryption (for handshake)
     */
    fun serializeUnencrypted(): ByteArray {
        return header.serialize() + payload
    }
    
    /**
     * Deserialize and decrypt message from transmission data
     */
    fun deserialize(
        data: ByteArray,
        sessionKey: javax.crypto.SecretKey,
        cryptoManager: CryptoManager
    ): P2PMessage {
        require(data.size >= 32) { "Invalid message format" }
        
        // Extract encrypted components
        val encryptedDataSize = data.size - 12 - 16 // Total - IV - Tag
        require(encryptedDataSize > 0) { "Invalid message format" }
        
        val encryptedData = data.sliceArray(0 until encryptedDataSize)
        val iv = data.sliceArray(encryptedDataSize until encryptedDataSize + 12)
        val tag = data.sliceArray(encryptedDataSize + 12 until data.size)
        
        // Create encrypted message structure
        val encryptedMessage = EncryptedMessage(encryptedData, iv, tag)
        
        // Decrypt message
        val decryptedData = cryptoManager.decryptMessage(encryptedMessage, sessionKey)
        
        // Parse header
        require(decryptedData.size >= HEADER_SIZE) { "Invalid message format" }
        
        val headerData = decryptedData.sliceArray(0 until HEADER_SIZE)
        val header = MessageHeader.deserialize(headerData)
        
        // Validate payload size
        require(decryptedData.size >= HEADER_SIZE + header.payloadSize.toInt()) { "Invalid message format" }
        
        // Extract payload
        val payloadStart = HEADER_SIZE
        val payloadEnd = payloadStart + header.payloadSize.toInt()
        val payload = decryptedData.sliceArray(payloadStart until payloadEnd)
        
        return P2PMessage(header, payload)
    }
    
    /**
     * Deserialize unencrypted message (for handshake)
     */
    fun deserializeUnencrypted(data: ByteArray): P2PMessage {
        require(data.size >= HEADER_SIZE) { "Invalid message format" }
        
        val headerData = data.sliceArray(0 until HEADER_SIZE)
        val header = MessageHeader.deserialize(headerData)
        
        require(data.size >= HEADER_SIZE + header.payloadSize.toInt()) { "Invalid message format" }
        
        val payload = data.sliceArray(HEADER_SIZE until HEADER_SIZE + header.payloadSize.toInt())
        
        return P2PMessage(header, payload)
    }
    
    /**
     * Validate message integrity and authenticity
     */
    fun validate(expectedSender: String? = null, lastSequenceNumber: UInt? = null): Boolean {
        // Check sender if specified
        if (expectedSender != null && header.senderID.trim('\u0000') != expectedSender) {
            return false
        }
        
        // Check sequence number for replay protection
        if (lastSequenceNumber != null && header.sequenceNumber <= lastSequenceNumber) {
            return false
        }
        
        // Check timestamp (within 5 minutes)
        val currentTime = System.currentTimeMillis()
        val timeDiff = kotlin.math.abs(currentTime - header.timestamp)
        if (timeDiff > 300000) { // 5 minutes
            return false
        }
        
        // Check payload size
        if (payload.size != header.payloadSize.toInt()) {
            return false
        }
        
        return true
    }
    
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (javaClass != other?.javaClass) return false
        
        other as P2PMessage
        
        if (header != other.header) return false
        if (!payload.contentEquals(other.payload)) return false
        if (!signature.contentEquals(other.signature)) return false
        
        return true
    }
    
    override fun hashCode(): Int {
        var result = header.hashCode()
        result = 31 * result + payload.contentHashCode()
        result = 31 * result + signature.contentHashCode()
        return result
    }
}

/**
 * Fixed-size message header (32 bytes)
 */
@Serializable
data class MessageHeader(
    val version: UByte,           // Protocol version (1 byte)
    val type: MessageType,        // Message type (1 byte)
    val payloadSize: UInt,        // Payload size in bytes (4 bytes)
    val senderID: String,         // Sender identifier (8 bytes, padded)
    val sequenceNumber: UInt,     // Sequence number for ordering (4 bytes)
    val timestamp: Long,          // Unix timestamp (8 bytes)
    val flags: MessageFlags,      // Message flags (1 byte)
    val reserved: ByteArray = ByteArray(5) // Reserved for future use (5 bytes)
) {
    
    companion object {
        const val SIZE = 32
        
        fun deserialize(data: ByteArray): MessageHeader {
            require(data.size >= SIZE) { "Invalid header size" }
            
            val buffer = ByteBuffer.wrap(data).order(ByteOrder.BIG_ENDIAN)
            
            val version = buffer.get().toUByte()
            val type = MessageType.fromByte(buffer.get()) ?: throw IllegalArgumentException("Invalid message type")
            val payloadSize = buffer.int.toUInt()
            
            val senderIDBytes = ByteArray(8)
            buffer.get(senderIDBytes)
            val senderID = String(senderIDBytes, Charsets.UTF_8)
            
            val sequenceNumber = buffer.int.toUInt()
            val timestamp = buffer.long
            val flags = MessageFlags(buffer.get().toUByte())
            
            val reserved = ByteArray(5)
            buffer.get(reserved)
            
            return MessageHeader(version, type, payloadSize, senderID, sequenceNumber, timestamp, flags, reserved)
        }
    }
    
    fun serialize(): ByteArray {
        val buffer = ByteBuffer.allocate(SIZE).order(ByteOrder.BIG_ENDIAN)
        
        buffer.put(version.toByte())
        buffer.put(type.value)
        buffer.putInt(payloadSize.toInt())
        
        val senderIDBytes = senderID.toByteArray(Charsets.UTF_8).take(8).toByteArray()
        buffer.put(senderIDBytes)
        if (senderIDBytes.size < 8) {
            buffer.put(ByteArray(8 - senderIDBytes.size))
        }
        
        buffer.putInt(sequenceNumber.toInt())
        buffer.putLong(timestamp)
        buffer.put(flags.rawValue.toByte())
        buffer.put(reserved)
        
        return buffer.array()
    }
}

/**
 * P2P message types for emergency communication
 */
enum class MessageType(val value: Byte) {
    HANDSHAKE_REQUEST(0x01),    // Initial connection request
    HANDSHAKE_RESPONSE(0x02),   // Connection response with public key
    KEY_EXCHANGE(0x03),         // ECDH key exchange completion
    EMERGENCY_DATA(0x10),       // Emergency information
    STATUS_UPDATE(0x11),        // Status update message
    ACKNOWLEDGMENT(0x12),       // Message acknowledgment
    CAPABILITY_EXCHANGE(0x13),  // Device capability information
    LOCATION_DATA(0x20),        // GPS/location information
    MEDICAL_DATA(0x21),         // Medical information
    TEXT_MESSAGE(0x30),         // Text communication
    AUDIO_DATA(0x31),           // Audio message data
    FILE_TRANSFER(0x40),        // File transfer data
    PING(0xF0.toByte()),        // Keep-alive ping
    ERROR(0xFF.toByte());       // Error message
    
    val requiresEncryption: Boolean
        get() = when (this) {
            HANDSHAKE_REQUEST, HANDSHAKE_RESPONSE, PING -> false
            else -> true
        }
    
    val priority: MessagePriority
        get() = when (this) {
            EMERGENCY_DATA, MEDICAL_DATA -> MessagePriority.CRITICAL
            LOCATION_DATA, STATUS_UPDATE -> MessagePriority.HIGH
            TEXT_MESSAGE, ACKNOWLEDGMENT -> MessagePriority.NORMAL
            FILE_TRANSFER, AUDIO_DATA -> MessagePriority.LOW
            else -> MessagePriority.NORMAL
        }
    
    companion object {
        fun fromByte(value: Byte): MessageType? {
            return values().find { it.value == value }
        }
    }
}

/**
 * Message priority levels
 */
enum class MessagePriority(val value: Int) {
    CRITICAL(4),
    HIGH(3),
    NORMAL(2),
    LOW(1);
    
    operator fun compareTo(other: MessagePriority): Int {
        return this.value.compareTo(other.value)
    }
}

/**
 * Message flags bitfield
 */
@Serializable
data class MessageFlags(val rawValue: UByte = 0u) {
    
    constructor(
        requiresAck: Boolean = false,
        isFragment: Boolean = false,
        isCompressed: Boolean = false,
        isEncrypted: Boolean = true
    ) : this(
        (if (requiresAck) 0x01u else 0u) or
        (if (isFragment) 0x02u else 0u) or
        (if (isCompressed) 0x04u else 0u) or
        (if (isEncrypted) 0x08u else 0u)
    )
    
    val requiresAck: Boolean get() = (rawValue and 0x01u) != 0u.toUByte()
    val isFragment: Boolean get() = (rawValue and 0x02u) != 0u.toUByte()
    val isCompressed: Boolean get() = (rawValue and 0x04u) != 0u.toUByte()
    val isEncrypted: Boolean get() = (rawValue and 0x08u) != 0u.toUByte()
}

// MARK: - Message Payloads

/**
 * Emergency data payload structure
 */
@Serializable
data class EmergencyDataPayload(
    val emergencyType: EmergencyType,
    val severity: EmergencyLevel,
    val description: String,
    val location: LocationData? = null,
    val victimCount: Int,
    val medicalInfo: MedicalInfo? = null,
    val contactInfo: ContactInfo? = null,
    val timestamp: Long = System.currentTimeMillis()
) {
    fun serialize(): ByteArray {
        return Json.encodeToString(serializer(), this).toByteArray(Charsets.UTF_8)
    }
    
    companion object {
        fun deserialize(data: ByteArray): EmergencyDataPayload {
            val jsonString = String(data, Charsets.UTF_8)
            return Json.decodeFromString(serializer(), jsonString)
        }
    }
}

/**
 * Location data structure
 */
@Serializable
data class LocationData(
    val latitude: Double,
    val longitude: Double,
    val altitude: Double? = null,
    val accuracy: Double,
    val timestamp: Long,
    val address: String? = null
)

/**
 * Medical information structure
 */
@Serializable
data class MedicalInfo(
    val bloodType: String? = null,
    val allergies: List<String> = emptyList(),
    val medications: List<String> = emptyList(),
    val conditions: List<String> = emptyList(),
    val emergencyContacts: List<ContactInfo> = emptyList()
)

/**
 * Contact information structure
 */
@Serializable
data class ContactInfo(
    val name: String,
    val phone: String? = null,
    val email: String? = null,
    val relationship: String? = null
)

/**
 * Emergency classification
 */
enum class EmergencyType {
    MEDICAL,
    FIRE,
    ACCIDENT,
    NATURAL_DISASTER,
    SECURITY,
    SEARCH_RESCUE,
    GENERAL
}

/**
 * Emergency severity levels
 */
enum class EmergencyLevel(val priority: Int) {
    NONE(0),
    LOW(1),
    HIGH(2),
    CRITICAL(3)
}

// MARK: - Errors

sealed class P2PError(message: String) : Exception(message) {
    object PayloadTooLarge : P2PError("Message payload exceeds maximum size limit")
    object InvalidMessageFormat : P2PError("Invalid message format or corrupted data")
    object InvalidMessageType : P2PError("Unknown or unsupported message type")
    object EncryptionFailed : P2PError("Failed to encrypt message data")
    object DecryptionFailed : P2PError("Failed to decrypt message data")
    object InvalidSignature : P2PError("Message signature verification failed")
    object ConnectionTimeout : P2PError("Connection attempt timed out")
    object SessionNotEstablished : P2PError("Secure session not established")
}
