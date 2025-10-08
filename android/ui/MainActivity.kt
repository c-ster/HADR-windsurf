package com.hadr.beacon.ui

import android.Manifest
import android.content.pm.PackageManager
import android.os.Bundle
import android.os.BatteryManager
import android.content.Context
import android.content.IntentFilter
import android.content.Intent
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch

/**
 * Main activity for HADR Beacon App
 * Provides emergency mode selection and device discovery interface
 */
class MainActivity : ComponentActivity() {
    
    private lateinit var bleManager: BLEManager
    private lateinit var cryptoManager: CryptoManager
    private lateinit var authManager: AuthenticationManager
    
    private var currentMode by mutableStateOf(EmergencyMode.NONE)
    private var batteryLevel by mutableStateOf(1.0f)
    private var bluetoothState by mutableStateOf(BluetoothState.DISABLED)
    private var isAdvertising by mutableStateOf(false)
    private var isScanning by mutableStateOf(false)
    private var discoveredDevices by mutableStateOf<List<DiscoveredDevice>>(emptyList())
    
    // Permission launcher
    private val permissionLauncher = registerForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions()
    ) { permissions ->
        val allGranted = permissions.values.all { it }
        if (allGranted) {
            initializeBLE()
        } else {
            // Handle permission denial
            showPermissionError()
        }
    }
    
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        
        initializeManagers()
        requestPermissions()
        
        setContent {
            HADRBeaconTheme {
                MainScreen(
                    currentMode = currentMode,
                    batteryLevel = batteryLevel,
                    bluetoothState = bluetoothState,
                    isAdvertising = isAdvertising,
                    isScanning = isScanning,
                    discoveredDevices = discoveredDevices,
                    onEmergencyClick = { startEmergencyMode() },
                    onSearchClick = { startSearchMode() },
                    onStopClick = { stopCurrentMode() },
                    onDeviceClick = { device -> showDeviceDetails(device) }
                )
            }
        }
        
        // Monitor battery level
        monitorBatteryLevel()
    }
    
    private fun initializeManagers() {
        cryptoManager = CryptoManager()
        authManager = AuthenticationManager(cryptoManager)
    }
    
    private fun requestPermissions() {
        val permissions = arrayOf(
            Manifest.permission.BLUETOOTH,
            Manifest.permission.BLUETOOTH_ADMIN,
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.BLUETOOTH_ADVERTISE,
            Manifest.permission.BLUETOOTH_CONNECT,
            Manifest.permission.BLUETOOTH_SCAN
        )
        
        val missingPermissions = permissions.filter {
            ContextCompat.checkSelfPermission(this, it) != PackageManager.PERMISSION_GRANTED
        }
        
        if (missingPermissions.isNotEmpty()) {
            permissionLauncher.launch(missingPermissions.toTypedArray())
        } else {
            initializeBLE()
        }
    }
    
    private fun initializeBLE() {
        bleManager = BLEManager(this, cryptoManager, authManager)
        
        // Observe BLE state changes
        lifecycleScope.launch {
            bleManager.bluetoothState.collect { state ->
                bluetoothState = state
            }
        }
        
        lifecycleScope.launch {
            bleManager.isAdvertising.collect { advertising ->
                isAdvertising = advertising
            }
        }
        
        lifecycleScope.launch {
            bleManager.isScanning.collect { scanning ->
                isScanning = scanning
            }
        }
        
        lifecycleScope.launch {
            bleManager.discoveredDevices.collect { devices ->
                discoveredDevices = devices
            }
        }
    }
    
    private fun startEmergencyMode() {
        if (currentMode != EmergencyMode.NONE) return
        
        currentMode = EmergencyMode.EMERGENCY
        bleManager.startAdvertising(EmergencyStatus.CRITICAL, batteryLevel)
        
        println("EMERGENCY: Emergency beacon activated")
    }
    
    private fun startSearchMode() {
        if (currentMode != EmergencyMode.NONE) return
        
        currentMode = EmergencyMode.SEARCH
        bleManager.startScanning()
        
        println("SEARCH: Started scanning for emergency beacons")
    }
    
    private fun stopCurrentMode() {
        bleManager.stopAdvertising()
        bleManager.stopScanning()
        
        currentMode = EmergencyMode.NONE
        discoveredDevices = emptyList()
        
        println("STOP: Stopped all operations")
    }
    
    private fun showDeviceDetails(device: DiscoveredDevice) {
        // TODO: Show device details dialog and initiate P2P connection
        bleManager.connectToDevice(device)
    }
    
    private fun showPermissionError() {
        // TODO: Show permission error dialog
    }
    
    private fun monitorBatteryLevel() {
        val batteryManager = getSystemService(Context.BATTERY_SERVICE) as BatteryManager
        val level = batteryManager.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
        batteryLevel = level / 100.0f
        
        // Adjust BLE power settings
        if (::bleManager.isInitialized) {
            bleManager.adjustPowerSettings(batteryLevel)
        }
    }
}

/**
 * Main screen composable
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MainScreen(
    currentMode: EmergencyMode,
    batteryLevel: Float,
    bluetoothState: BluetoothState,
    isAdvertising: Boolean,
    isScanning: Boolean,
    discoveredDevices: List<DiscoveredDevice>,
    onEmergencyClick: () -> Unit,
    onSearchClick: () -> Unit,
    onStopClick: () -> Unit,
    onDeviceClick: (DiscoveredDevice) -> Unit
) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .padding(16.dp)
    ) {
        // Status Bar
        StatusBar(
            batteryLevel = batteryLevel,
            bluetoothState = bluetoothState,
            currentMode = currentMode
        )
        
        Spacer(modifier = Modifier.height(24.dp))
        
        // Main Action Buttons
        when (currentMode) {
            EmergencyMode.NONE -> {
                ModeSelectionButtons(
                    onEmergencyClick = onEmergencyClick,
                    onSearchClick = onSearchClick
                )
            }
            EmergencyMode.EMERGENCY -> {
                EmergencyActiveScreen(onStopClick = onStopClick)
            }
            EmergencyMode.SEARCH -> {
                SearchActiveScreen(
                    discoveredDevices = discoveredDevices,
                    onStopClick = onStopClick,
                    onDeviceClick = onDeviceClick
                )
            }
        }
    }
}

@Composable
fun StatusBar(
    batteryLevel: Float,
    bluetoothState: BluetoothState,
    currentMode: EmergencyMode
) {
    Card(
        modifier = Modifier.fillMaxWidth(),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant)
    ) {
        Column(
            modifier = Modifier.padding(16.dp)
        ) {
            // Battery Level
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = "🔋 Battery: ${(batteryLevel * 100).toInt()}%",
                    style = MaterialTheme.typography.bodyMedium,
                    color = when {
                        batteryLevel > 0.5f -> Color(0xFF4CAF50)
                        batteryLevel > 0.2f -> Color(0xFFFF9800)
                        else -> Color(0xFFF44336)
                    }
                )
                
                Text(
                    text = when (bluetoothState) {
                        BluetoothState.ENABLED -> "🔵 Bluetooth Ready"
                        BluetoothState.DISABLED -> "🔴 Bluetooth Off"
                        BluetoothState.UNSUPPORTED -> "🚫 BLE Not Supported"
                    },
                    style = MaterialTheme.typography.bodyMedium,
                    color = when (bluetoothState) {
                        BluetoothState.ENABLED -> Color(0xFF4CAF50)
                        else -> Color(0xFFF44336)
                    }
                )
            }
            
            Spacer(modifier = Modifier.height(8.dp))
            
            // Current Status
            Text(
                text = when (currentMode) {
                    EmergencyMode.NONE -> "⚪ Ready"
                    EmergencyMode.EMERGENCY -> "📡 Broadcasting Emergency"
                    EmergencyMode.SEARCH -> "🔍 Searching for Emergencies"
                },
                style = MaterialTheme.typography.bodyMedium,
                color = when (currentMode) {
                    EmergencyMode.NONE -> MaterialTheme.colorScheme.onSurfaceVariant
                    EmergencyMode.EMERGENCY -> Color(0xFFF44336)
                    EmergencyMode.SEARCH -> Color(0xFF2196F3)
                }
            )
        }
    }
}

@Composable
fun ModeSelectionButtons(
    onEmergencyClick: () -> Unit,
    onSearchClick: () -> Unit
) {
    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(24.dp)
    ) {
        // Emergency Button
        Button(
            onClick = onEmergencyClick,
            modifier = Modifier
                .fillMaxWidth()
                .height(80.dp),
            colors = ButtonDefaults.buttonColors(containerColor = Color(0xFFF44336)),
            shape = RoundedCornerShape(12.dp)
        ) {
            Text(
                text = "🆘 I NEED HELP",
                fontSize = 24.sp,
                fontWeight = FontWeight.Bold,
                color = Color.White
            )
        }
        
        // Search Button
        Button(
            onClick = onSearchClick,
            modifier = Modifier
                .fillMaxWidth()
                .height(80.dp),
            colors = ButtonDefaults.buttonColors(containerColor = Color(0xFF2196F3)),
            shape = RoundedCornerShape(12.dp)
        ) {
            Text(
                text = "🔍 I'M SEARCHING",
                fontSize = 24.sp,
                fontWeight = FontWeight.Bold,
                color = Color.White
            )
        }
    }
}

@Composable
fun EmergencyActiveScreen(onStopClick: () -> Unit) {
    Column(
        modifier = Modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(24.dp)
    ) {
        Card(
            modifier = Modifier.fillMaxWidth(),
            colors = CardDefaults.cardColors(containerColor = Color(0xFFFFEBEE))
        ) {
            Column(
                modifier = Modifier.padding(24.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Text(
                    text = "🚨 EMERGENCY BEACON ACTIVE",
                    fontSize = 20.sp,
                    fontWeight = FontWeight.Bold,
                    color = Color(0xFFF44336),
                    textAlign = TextAlign.Center
                )
                
                Spacer(modifier = Modifier.height(16.dp))
                
                Text(
                    text = "Your emergency beacon is broadcasting.\nNearby rescue devices can find you.",
                    fontSize = 16.sp,
                    textAlign = TextAlign.Center,
                    color = MaterialTheme.colorScheme.onSurface
                )
            }
        }
        
        Button(
            onClick = onStopClick,
            modifier = Modifier
                .fillMaxWidth()
                .height(60.dp),
            colors = ButtonDefaults.buttonColors(containerColor = Color(0xFFFF9800)),
            shape = RoundedCornerShape(8.dp)
        ) {
            Text(
                text = "⏹ STOP EMERGENCY BEACON",
                fontSize = 18.sp,
                fontWeight = FontWeight.Bold,
                color = Color.White
            )
        }
    }
}

@Composable
fun SearchActiveScreen(
    discoveredDevices: List<DiscoveredDevice>,
    onStopClick: () -> Unit,
    onDeviceClick: (DiscoveredDevice) -> Unit
) {
    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(16.dp)
    ) {
        // Stop Button
        Button(
            onClick = onStopClick,
            modifier = Modifier
                .fillMaxWidth()
                .height(50.dp),
            colors = ButtonDefaults.buttonColors(containerColor = Color(0xFFFF9800)),
            shape = RoundedCornerShape(8.dp)
        ) {
            Text(
                text = "⏹ STOP SEARCHING",
                fontSize = 16.sp,
                fontWeight = FontWeight.Bold,
                color = Color.White
            )
        }
        
        // Device List
        val emergencyDevices = discoveredDevices.filter { it.isEmergency }
        
        Text(
            text = if (emergencyDevices.isNotEmpty()) {
                "🚨 ${emergencyDevices.size} Emergency Device${if (emergencyDevices.size == 1) "" else "s"} Found"
            } else if (discoveredDevices.isNotEmpty()) {
                "${discoveredDevices.size} Device${if (discoveredDevices.size == 1) "" else "s"} Found"
            } else {
                "Searching for devices..."
            },
            fontSize = 18.sp,
            fontWeight = FontWeight.Bold,
            color = if (emergencyDevices.isNotEmpty()) Color(0xFFF44336) else Color(0xFF2196F3)
        )
        
        LazyColumn(
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            items(discoveredDevices) { device ->
                DeviceCard(
                    device = device,
                    onClick = { onDeviceClick(device) }
                )
            }
        }
    }
}

@Composable
fun DeviceCard(
    device: DiscoveredDevice,
    onClick: () -> Unit
) {
    Card(
        onClick = onClick,
        modifier = Modifier.fillMaxWidth(),
        colors = CardDefaults.cardColors(
            containerColor = when (device.packet.emergencyStatus) {
                EmergencyStatus.CRITICAL -> Color(0xFFFFEBEE)
                EmergencyStatus.HIGH_PRIORITY -> Color(0xFFFFF3E0)
                EmergencyStatus.LOW_PRIORITY -> Color(0xFFFFFDE7)
                else -> MaterialTheme.colorScheme.surface
            }
        )
    ) {
        Row(
            modifier = Modifier.padding(16.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            // Emergency Indicator
            Box(
                modifier = Modifier
                    .size(16.dp)
                    .background(
                        color = when (device.packet.emergencyStatus) {
                            EmergencyStatus.CRITICAL -> Color(0xFFF44336)
                            EmergencyStatus.HIGH_PRIORITY -> Color(0xFFFF9800)
                            EmergencyStatus.LOW_PRIORITY -> Color(0xFFFFEB3B)
                            else -> Color(0xFF4CAF50)
                        },
                        shape = RoundedCornerShape(8.dp)
                    )
            )
            
            Spacer(modifier = Modifier.width(12.dp))
            
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = when (device.packet.emergencyStatus) {
                        EmergencyStatus.CRITICAL -> "🚨 CRITICAL EMERGENCY"
                        EmergencyStatus.HIGH_PRIORITY -> "⚠️ URGENT EMERGENCY"
                        EmergencyStatus.LOW_PRIORITY -> "⚡ Minor Help Needed"
                        else -> "✅ Search & Rescue"
                    },
                    fontSize = 16.sp,
                    fontWeight = FontWeight.Bold,
                    color = when (device.packet.emergencyStatus) {
                        EmergencyStatus.CRITICAL -> Color(0xFFF44336)
                        EmergencyStatus.HIGH_PRIORITY -> Color(0xFFFF9800)
                        else -> MaterialTheme.colorScheme.onSurface
                    }
                )
                
                Text(
                    text = device.proximity.description,
                    fontSize = 14.sp,
                    color = Color(0xFF2196F3)
                )
                
                Text(
                    text = "🔋 ${(device.packet.batteryLevel / 255.0 * 100).toInt()}% • Signal: ${device.rssi} dBm",
                    fontSize = 12.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }
    }
}

// Supporting Types
enum class EmergencyMode {
    NONE, EMERGENCY, SEARCH
}

@Composable
fun HADRBeaconTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = lightColorScheme(),
        content = content
    )
}
