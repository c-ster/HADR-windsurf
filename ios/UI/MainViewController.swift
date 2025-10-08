import UIKit
import Combine

/// Main view controller for HADR Beacon App
/// Provides emergency mode selection and status display optimized for stress scenarios
class MainViewController: UIViewController {
    
    // MARK: - Properties
    
    private var bleManager: BLEManager!
    private var cryptoManager: CryptoManager!
    private var privacyManager: PrivacyManager!
    private var authManager: AuthenticationManager!
    
    private var cancellables = Set<AnyCancellable>()
    private var currentMode: EmergencyMode = .none
    private var batteryLevel: Float = 1.0
    
    // MARK: - UI Components
    
    @IBOutlet private weak var statusBar: UIView!
    @IBOutlet private weak var batteryIndicator: UIProgressView!
    @IBOutlet private weak var connectionStatusLabel: UILabel!
    @IBOutlet private weak var bluetoothStatusLabel: UILabel!
    
    @IBOutlet private weak var mainContainer: UIView!
    @IBOutlet private weak var emergencyButton: UIButton!
    @IBOutlet private weak var searchButton: UIButton!
    @IBOutlet private weak var stopButton: UIButton!
    
    @IBOutlet private weak var deviceListContainer: UIView!
    @IBOutlet private weak var deviceTableView: UITableView!
    @IBOutlet private weak var discoveredDevicesLabel: UILabel!
    
    private var discoveredDevices: [DiscoveredDevice] = []
    
    // MARK: - Lifecycle
    
    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
        initializeManagers()
        setupBindings()
        updateBatteryLevel()
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateUI()
    }
    
    // MARK: - Setup
    
    private func setupUI() {
        // Configure for emergency scenarios - high contrast, large touch targets
        view.backgroundColor = UIColor.systemBackground
        
        // Status bar styling
        statusBar.backgroundColor = UIColor.systemGray6
        statusBar.layer.cornerRadius = 8
        
        // Emergency button - large, red, prominent
        emergencyButton.backgroundColor = UIColor.systemRed
        emergencyButton.setTitleColor(.white, for: .normal)
        emergencyButton.titleLabel?.font = UIFont.boldSystemFont(ofSize: 24)
        emergencyButton.layer.cornerRadius = 12
        emergencyButton.contentEdgeInsets = UIEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        
        // Search button - large, blue, secondary action
        searchButton.backgroundColor = UIColor.systemBlue
        searchButton.setTitleColor(.white, for: .normal)
        searchButton.titleLabel?.font = UIFont.boldSystemFont(ofSize: 24)
        searchButton.layer.cornerRadius = 12
        searchButton.contentEdgeInsets = UIEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        
        // Stop button - initially hidden
        stopButton.backgroundColor = UIColor.systemOrange
        stopButton.setTitleColor(.white, for: .normal)
        stopButton.titleLabel?.font = UIFont.boldSystemFont(ofSize: 20)
        stopButton.layer.cornerRadius = 8
        stopButton.isHidden = true
        
        // Battery indicator
        batteryIndicator.progressTintColor = UIColor.systemGreen
        batteryIndicator.trackTintColor = UIColor.systemGray4
        
        // Device table view
        deviceTableView.delegate = self
        deviceTableView.dataSource = self
        deviceTableView.register(DeviceTableViewCell.self, forCellReuseIdentifier: "DeviceCell")
        deviceTableView.separatorStyle = .singleLine
        deviceTableView.backgroundColor = UIColor.systemBackground
        
        // Initially hide device list
        deviceListContainer.isHidden = true
        
        // Accessibility
        setupAccessibility()
    }
    
    private func setupAccessibility() {
        emergencyButton.accessibilityLabel = "Emergency Help Button"
        emergencyButton.accessibilityHint = "Tap to broadcast emergency beacon"
        
        searchButton.accessibilityLabel = "Search and Rescue Button"
        searchButton.accessibilityHint = "Tap to search for emergency beacons"
        
        stopButton.accessibilityLabel = "Stop Current Operation"
        stopButton.accessibilityHint = "Tap to stop broadcasting or searching"
        
        batteryIndicator.accessibilityLabel = "Battery Level"
        connectionStatusLabel.accessibilityLabel = "Connection Status"
        bluetoothStatusLabel.accessibilityLabel = "Bluetooth Status"
    }
    
    private func initializeManagers() {
        // Initialize security framework
        cryptoManager = CryptoManager()
        privacyManager = PrivacyManager(cryptoManager: cryptoManager)
        authManager = AuthenticationManager(cryptoManager: cryptoManager)
        
        // Initialize BLE manager
        bleManager = BLEManager(
            cryptoManager: cryptoManager,
            privacyManager: privacyManager,
            authManager: authManager
        )
    }
    
    private func setupBindings() {
        // Monitor BLE state changes
        bleManager.$bluetoothState
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                self?.updateBluetoothStatus(state)
            }
            .store(in: &cancellables)
        
        // Monitor advertising state
        bleManager.$isAdvertising
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isAdvertising in
                self?.updateAdvertisingStatus(isAdvertising)
            }
            .store(in: &cancellables)
        
        // Monitor scanning state
        bleManager.$isScanning
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isScanning in
                self?.updateScanningStatus(isScanning)
            }
            .store(in: &cancellables)
        
        // Monitor discovered devices
        bleManager.$discoveredDevices
            .receive(on: DispatchQueue.main)
            .sink { [weak self] devices in
                self?.updateDiscoveredDevices(devices)
            }
            .store(in: &cancellables)
        
        // Monitor battery level
        Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            self?.updateBatteryLevel()
        }
    }
    
    // MARK: - Actions
    
    @IBAction private func emergencyButtonTapped(_ sender: UIButton) {
        guard currentMode == .none else { return }
        
        // Haptic feedback for emergency action
        let impactFeedback = UIImpactFeedbackGenerator(style: .heavy)
        impactFeedback.impactOccurred()
        
        // Start emergency beacon
        currentMode = .emergency
        bleManager.startAdvertising(emergencyStatus: .critical, batteryLevel: batteryLevel)
        
        updateUI()
        
        // Log emergency activation
        print("EMERGENCY: Emergency beacon activated")
    }
    
    @IBAction private func searchButtonTapped(_ sender: UIButton) {
        guard currentMode == .none else { return }
        
        // Haptic feedback
        let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
        impactFeedback.impactOccurred()
        
        // Start search mode
        currentMode = .search
        bleManager.startScanning()
        
        updateUI()
        
        print("SEARCH: Started scanning for emergency beacons")
    }
    
    @IBAction private func stopButtonTapped(_ sender: UIButton) {
        // Stop current operation
        bleManager.stopAdvertising()
        bleManager.stopScanning()
        
        currentMode = .none
        discoveredDevices.removeAll()
        
        updateUI()
        
        print("STOP: Stopped all operations")
    }
    
    // MARK: - UI Updates
    
    private func updateUI() {
        switch currentMode {
        case .none:
            emergencyButton.isHidden = false
            searchButton.isHidden = false
            stopButton.isHidden = true
            deviceListContainer.isHidden = true
            
            emergencyButton.setTitle("🆘 I NEED HELP", for: .normal)
            searchButton.setTitle("🔍 I'M SEARCHING", for: .normal)
            
        case .emergency:
            emergencyButton.isHidden = true
            searchButton.isHidden = true
            stopButton.isHidden = false
            deviceListContainer.isHidden = true
            
            stopButton.setTitle("⏹ STOP EMERGENCY BEACON", for: .normal)
            
        case .search:
            emergencyButton.isHidden = true
            searchButton.isHidden = true
            stopButton.isHidden = false
            deviceListContainer.isHidden = false
            
            stopButton.setTitle("⏹ STOP SEARCHING", for: .normal)
        }
        
        updateConnectionStatus()
    }
    
    private func updateBluetoothStatus(_ state: CBManagerState) {
        DispatchQueue.main.async { [weak self] in
            switch state {
            case .poweredOn:
                self?.bluetoothStatusLabel.text = "🔵 Bluetooth Ready"
                self?.bluetoothStatusLabel.textColor = UIColor.systemGreen
            case .poweredOff:
                self?.bluetoothStatusLabel.text = "🔴 Bluetooth Off"
                self?.bluetoothStatusLabel.textColor = UIColor.systemRed
            case .unauthorized:
                self?.bluetoothStatusLabel.text = "🚫 Bluetooth Access Denied"
                self?.bluetoothStatusLabel.textColor = UIColor.systemRed
            default:
                self?.bluetoothStatusLabel.text = "⚪ Bluetooth Not Ready"
                self?.bluetoothStatusLabel.textColor = UIColor.systemOrange
            }
        }
    }
    
    private func updateAdvertisingStatus(_ isAdvertising: Bool) {
        if isAdvertising && currentMode == .emergency {
            connectionStatusLabel.text = "📡 Broadcasting Emergency"
            connectionStatusLabel.textColor = UIColor.systemRed
        }
    }
    
    private func updateScanningStatus(_ isScanning: Bool) {
        if isScanning && currentMode == .search {
            connectionStatusLabel.text = "🔍 Searching for Emergencies"
            connectionStatusLabel.textColor = UIColor.systemBlue
        }
    }
    
    private func updateConnectionStatus() {
        switch currentMode {
        case .none:
            connectionStatusLabel.text = "⚪ Ready"
            connectionStatusLabel.textColor = UIColor.systemGray
        case .emergency:
            connectionStatusLabel.text = "📡 Broadcasting Emergency"
            connectionStatusLabel.textColor = UIColor.systemRed
        case .search:
            connectionStatusLabel.text = "🔍 Searching for Emergencies"
            connectionStatusLabel.textColor = UIColor.systemBlue
        }
    }
    
    private func updateBatteryLevel() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        batteryLevel = UIDevice.current.batteryLevel
        
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            
            self.batteryIndicator.progress = self.batteryLevel
            
            // Update battery color based on level
            if self.batteryLevel > 0.5 {
                self.batteryIndicator.progressTintColor = UIColor.systemGreen
            } else if self.batteryLevel > 0.2 {
                self.batteryIndicator.progressTintColor = UIColor.systemOrange
            } else {
                self.batteryIndicator.progressTintColor = UIColor.systemRed
            }
            
            // Adjust BLE power settings based on battery
            self.bleManager.adjustPowerSettings(batteryLevel: self.batteryLevel)
        }
    }
    
    private func updateDiscoveredDevices(_ devices: [DiscoveredDevice]) {
        discoveredDevices = devices
        
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            
            self.deviceTableView.reloadData()
            
            let emergencyCount = devices.filter { $0.isEmergency }.count
            let totalCount = devices.count
            
            if totalCount == 0 {
                self.discoveredDevicesLabel.text = "No devices found"
            } else if emergencyCount > 0 {
                self.discoveredDevicesLabel.text = "🚨 \(emergencyCount) Emergency Device\(emergencyCount == 1 ? "" : "s") Found"
                self.discoveredDevicesLabel.textColor = UIColor.systemRed
            } else {
                self.discoveredDevicesLabel.text = "\(totalCount) Device\(totalCount == 1 ? "" : "s") Found"
                self.discoveredDevicesLabel.textColor = UIColor.systemBlue
            }
        }
    }
}

// MARK: - UITableViewDataSource

extension MainViewController: UITableViewDataSource {
    
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return discoveredDevices.count
    }
    
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "DeviceCell", for: indexPath) as! DeviceTableViewCell
        let device = discoveredDevices[indexPath.row]
        cell.configure(with: device)
        return cell
    }
}

// MARK: - UITableViewDelegate

extension MainViewController: UITableViewDelegate {
    
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        
        let device = discoveredDevices[indexPath.row]
        
        // Show device details or initiate connection
        showDeviceDetails(device)
    }
    
    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return 80
    }
    
    private func showDeviceDetails(_ device: DiscoveredDevice) {
        let alert = UIAlertController(
            title: "Emergency Device",
            message: """
            Status: \(device.packet.serviceData.emergencyStatus.description)
            Distance: \(device.proximity.description)
            Battery: \(Int(Float(device.packet.serviceData.batteryLevel) / 255.0 * 100))%
            Signal: \(device.rssi) dBm
            """,
            preferredStyle: .alert
        )
        
        alert.addAction(UIAlertAction(title: "Connect", style: .default) { _ in
            // TODO: Initiate P2P connection
            self.bleManager.connectToDevice(device)
        })
        
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        
        present(alert, animated: true)
    }
}

// MARK: - Supporting Types

enum EmergencyMode {
    case none
    case emergency
    case search
}

extension EmergencyStatus {
    var description: String {
        switch self {
        case .noEmergency: return "No Emergency"
        case .lowPriority: return "Minor Help Needed"
        case .highPriority: return "Urgent Emergency"
        case .critical: return "Critical Emergency"
        }
    }
}
