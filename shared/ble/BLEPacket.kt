package com.hadr.beacon.ble

import java.util.*
import java.nio.ByteBuffer

/**
 * BLE advertisement packet structure for HADR Beacon App
 * Implements the 31-byte BLE advertisement format with emergency data and authentication
 */
data class BLEPacket(
    val serviceUUID: UUID,
    val emergencyStatus: EmergencyStatus,
    val batteryLevel: Int, // 0-255 mapped to 0-100%
    val capabilities: DeviceCapabilities,
    val signature: ByteArray,
    val txPower: Byte = 0
) {
    
    companion object {
        const val MAX_ADVERTISEMENT_SIZE = 31
        const val FLAGS_SIZE = 3
        const val SERVICE_UUID_SIZE = 17
        const val SERVICE_DATA_SIZE = 8
        const val TX_POWER_SIZE = 3
        const val SIGNATURE_SIZE = 4
    }
    
    /**
     * Convert packet to BLE advertisement data
     */
    fun serialize(): ByteArray {
        val buffer = ByteBuffer.allocate(MAX_ADVERTISEMENT_SIZE)
        
        // Flags (3 bytes)
        buffer.put(0x02) // Length
        buffer.put(0x01) // Type: Flags
        buffer.put(0x06) // General discoverable, BR/EDR not supported
        
        // Service UUID (17 bytes: 1 length + 1 type + 16 UUID)
        buffer.put(0x11) // Length
        buffer.put(0x07) // Type: Complete 128-bit Service UUIDs
        buffer.put(serviceUUID.toByteArray())
        
        // Service Data (9 bytes: 1 length + 1 type + 2 UUID + 4 data + 4 signature)
        buffer.put(0x08) // Length
        buffer.put(0x16) // Type: Service Data
        buffer.put(createServiceData())
        
        return buffer.array().sliceArray(0 until buffer.position())
    }
    
    /**
     * Create service data payload
     */
    private fun createServiceData(): ByteArray {
        return byteArrayOf(
            emergencyStatus.value,
            batteryLevel.toByte(),
            capabilities.rawValue,
            0, // reserved
            signature[0],
            signature[1], 
            signature[2],
            signature[3]
        )
    }
    
    /**
     * Create service data without signature (for signature generation)
     */
    fun createServiceDataWithoutSignature(): ByteArray {
        return byteArrayOf(
            emergencyStatus.value,
            batteryLevel.toByte(),
            capabilities.rawValue,
            0 // reserved
        )
    }
    
    /**
     * Validate packet integrity and signature
     */
    fun validate(cryptoManager: CryptoManager): Boolean {
        // Create signature input (UUID + service data without signature)
        val signatureInput = serviceUUID.toByteArray() + createServiceDataWithoutSignature()
        
        // Get master key for verification
        val masterKey = cryptoManager.getMasterKey() ?: return false
        
        // Verify signature
        val expectedSignature = cryptoManager.createTruncatedSignature(signatureInput, masterKey)
        return signature.contentEquals(expectedSignature)
    }
    
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (javaClass != other?.javaClass) return false
        
        other as BLEPacket
        
        if (serviceUUID != other.serviceUUID) return false
        if (emergencyStatus != other.emergencyStatus) return false
        if (batteryLevel != other.batteryLevel) return false
        if (capabilities != other.capabilities) return false
        if (!signature.contentEquals(other.signature)) return false
        if (txPower != other.txPower) return false
        
        return true
    }
    
    override fun hashCode(): Int {
        var result = serviceUUID.hashCode()
        result = 31 * result + emergencyStatus.hashCode()
        result = 31 * result + batteryLevel
        result = 31 * result + capabilities.hashCode()
        result = 31 * result + signature.contentHashCode()
        result = 31 * result + txPower
        return result
    }
    
    companion object {
        /**
         * Parse BLE advertisement data into packet
         */
        fun deserialize(data: ByteArray): BLEPacket? {
            if (data.size < 20) return null // Minimum viable packet
            
            var offset = 0
            var serviceUUID: UUID? = null
            var serviceData: ByteArray? = null
            var txPower: Byte = 0
            
            // Parse TLV (Type-Length-Value) structure
            while (offset < data.size) {
                if (offset + 1 >= data.size) break
                
                val length = data[offset].toInt() and 0xFF
                val type = data[offset + 1]
                offset += 2
                
                if (offset + length - 1 > data.size) break
                val value = data.sliceArray(offset until offset + length - 1)
                offset += length - 1
                
                when (type.toInt() and 0xFF) {
                    0x07 -> { // Complete 128-bit Service UUIDs
                        if (value.size == 16) {
                            serviceUUID = UUID.fromByteArray(value)
                        }
                    }
                    0x16 -> { // Service Data
                        if (value.size >= 8) {
                            serviceData = value
                        }
                    }
                    0x0A -> { // TX Power Level
                        if (value.size == 1) {
                            txPower = value[0]
                        }
                    }
                }
            }
            
            // Validate required fields
            val validUUID = serviceUUID ?: return null
            val validServiceData = serviceData ?: return null
            
            if (validServiceData.size < 8) return null
            
            // Parse service data
            val emergencyStatus = EmergencyStatus.fromByte(validServiceData[0]) ?: return null
            val batteryLevel = validServiceData[1].toInt() and 0xFF
            val capabilities = DeviceCapabilities(validServiceData[2])
            val signature = validServiceData.sliceArray(4..7)
            
            return BLEPacket(
                serviceUUID = validUUID,
                emergencyStatus = emergencyStatus,
                batteryLevel = batteryLevel,
                capabilities = capabilities,
                signature = signature,
                txPower = txPower
            )
        }
    }
}

// MARK: - UUID Extensions

/**
 * Convert UUID to byte array
 */
fun UUID.toByteArray(): ByteArray {
    val buffer = ByteBuffer.allocate(16)
    buffer.putLong(mostSignificantBits)
    buffer.putLong(leastSignificantBits)
    return buffer.array()
}

/**
 * Create UUID from byte array
 */
fun UUID.Companion.fromByteArray(bytes: ByteArray): UUID? {
    if (bytes.size != 16) return null
    
    val buffer = ByteBuffer.wrap(bytes)
    val mostSigBits = buffer.long
    val leastSigBits = buffer.long
    
    return UUID(mostSigBits, leastSigBits)
}
