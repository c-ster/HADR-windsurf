import UIKit

/// Custom table view cell for displaying discovered emergency devices
/// Optimized for quick recognition in stress scenarios
class DeviceTableViewCell: UITableViewCell {
    
    // MARK: - UI Components
    
    private let containerView = UIView()
    private let emergencyIndicator = UIView()
    private let statusLabel = UILabel()
    private let distanceLabel = UILabel()
    private let batteryLabel = UILabel()
    private let signalStrengthView = SignalStrengthView()
    private let timeLabel = UILabel()
    
    // MARK: - Initialization
    
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupUI()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupUI()
    }
    
    // MARK: - Setup
    
    private func setupUI() {
        backgroundColor = UIColor.systemBackground
        selectionStyle = .default
        
        // Container view
        containerView.backgroundColor = UIColor.systemGray6
        containerView.layer.cornerRadius = 8
        containerView.layer.borderWidth = 1
        containerView.layer.borderColor = UIColor.systemGray4.cgColor
        
        // Emergency indicator (colored circle)
        emergencyIndicator.layer.cornerRadius = 8
        emergencyIndicator.layer.borderWidth = 2
        emergencyIndicator.layer.borderColor = UIColor.white.cgColor
        
        // Status label (main emergency status)
        statusLabel.font = UIFont.boldSystemFont(ofSize: 16)
        statusLabel.numberOfLines = 1
        
        // Distance label
        distanceLabel.font = UIFont.systemFont(ofSize: 14)
        distanceLabel.textColor = UIColor.systemBlue
        distanceLabel.numberOfLines = 1
        
        // Battery label
        batteryLabel.font = UIFont.systemFont(ofSize: 12)
        batteryLabel.textColor = UIColor.systemGray
        batteryLabel.numberOfLines = 1
        
        // Time label (last seen)
        timeLabel.font = UIFont.systemFont(ofSize: 12)
        timeLabel.textColor = UIColor.systemGray2
        timeLabel.numberOfLines = 1
        
        // Add subviews
        contentView.addSubview(containerView)
        containerView.addSubview(emergencyIndicator)
        containerView.addSubview(statusLabel)
        containerView.addSubview(distanceLabel)
        containerView.addSubview(batteryLabel)
        containerView.addSubview(signalStrengthView)
        containerView.addSubview(timeLabel)
        
        setupConstraints()
        setupAccessibility()
    }
    
    private func setupConstraints() {
        // Disable autoresizing masks
        [containerView, emergencyIndicator, statusLabel, distanceLabel, 
         batteryLabel, signalStrengthView, timeLabel].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
        }
        
        NSLayoutConstraint.activate([
            // Container view
            containerView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            containerView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            containerView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            containerView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),
            
            // Emergency indicator
            emergencyIndicator.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 12),
            emergencyIndicator.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            emergencyIndicator.widthAnchor.constraint(equalToConstant: 16),
            emergencyIndicator.heightAnchor.constraint(equalToConstant: 16),
            
            // Status label
            statusLabel.leadingAnchor.constraint(equalTo: emergencyIndicator.trailingAnchor, constant: 12),
            statusLabel.topAnchor.constraint(equalTo: containerView.topAnchor, constant: 8),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: signalStrengthView.leadingAnchor, constant: -8),
            
            // Distance label
            distanceLabel.leadingAnchor.constraint(equalTo: statusLabel.leadingAnchor),
            distanceLabel.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 2),
            distanceLabel.trailingAnchor.constraint(lessThanOrEqualTo: signalStrengthView.leadingAnchor, constant: -8),
            
            // Battery and time labels (bottom row)
            batteryLabel.leadingAnchor.constraint(equalTo: statusLabel.leadingAnchor),
            batteryLabel.bottomAnchor.constraint(equalTo: containerView.bottomAnchor, constant: -8),
            
            timeLabel.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -12),
            timeLabel.bottomAnchor.constraint(equalTo: batteryLabel.bottomAnchor),
            
            // Signal strength view
            signalStrengthView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -12),
            signalStrengthView.centerYAnchor.constraint(equalTo: containerView.centerYAnchor, constant: -8),
            signalStrengthView.widthAnchor.constraint(equalToConstant: 30),
            signalStrengthView.heightAnchor.constraint(equalToConstant: 20)
        ])
    }
    
    private func setupAccessibility() {
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    
    // MARK: - Configuration
    
    func configure(with device: DiscoveredDevice) {
        let emergencyStatus = device.packet.serviceData.emergencyStatus
        let batteryLevel = Float(device.packet.serviceData.batteryLevel) / 255.0
        let proximity = device.proximity
        
        // Configure emergency indicator color and status
        switch emergencyStatus {
        case .critical:
            emergencyIndicator.backgroundColor = UIColor.systemRed
            statusLabel.text = "🚨 CRITICAL EMERGENCY"
            statusLabel.textColor = UIColor.systemRed
            containerView.layer.borderColor = UIColor.systemRed.cgColor
            containerView.layer.borderWidth = 2
            
        case .highPriority:
            emergencyIndicator.backgroundColor = UIColor.systemOrange
            statusLabel.text = "⚠️ URGENT EMERGENCY"
            statusLabel.textColor = UIColor.systemOrange
            containerView.layer.borderColor = UIColor.systemOrange.cgColor
            containerView.layer.borderWidth = 2
            
        case .lowPriority:
            emergencyIndicator.backgroundColor = UIColor.systemYellow
            statusLabel.text = "⚡ Minor Help Needed"
            statusLabel.textColor = UIColor.systemOrange
            containerView.layer.borderColor = UIColor.systemYellow.cgColor
            containerView.layer.borderWidth = 1
            
        case .noEmergency:
            emergencyIndicator.backgroundColor = UIColor.systemGreen
            statusLabel.text = "✅ Search & Rescue"
            statusLabel.textColor = UIColor.systemGreen
            containerView.layer.borderColor = UIColor.systemGray4.cgColor
            containerView.layer.borderWidth = 1
        }
        
        // Configure distance
        distanceLabel.text = proximity.description
        
        // Configure battery level
        let batteryPercentage = Int(batteryLevel * 100)
        batteryLabel.text = "🔋 \(batteryPercentage)%"
        
        if batteryLevel > 0.5 {
            batteryLabel.textColor = UIColor.systemGreen
        } else if batteryLevel > 0.2 {
            batteryLabel.textColor = UIColor.systemOrange
        } else {
            batteryLabel.textColor = UIColor.systemRed
        }
        
        // Configure signal strength
        signalStrengthView.configure(rssi: device.rssi)
        
        // Configure time (last seen)
        let timeSinceLastSeen = device.timeSinceLastSeen
        if timeSinceLastSeen < 5 {
            timeLabel.text = "Now"
            timeLabel.textColor = UIColor.systemGreen
        } else if timeSinceLastSeen < 30 {
            timeLabel.text = "\(Int(timeSinceLastSeen))s ago"
            timeLabel.textColor = UIColor.systemBlue
        } else {
            timeLabel.text = ">\(Int(timeSinceLastSeen))s ago"
            timeLabel.textColor = UIColor.systemGray
        }
        
        // Configure accessibility
        accessibilityLabel = """
        \(statusLabel.text ?? "Device"), \
        \(distanceLabel.text ?? "Unknown distance"), \
        Battery \(batteryPercentage) percent, \
        Signal strength \(signalStrengthView.accessibilityLabel ?? "unknown")
        """
        
        accessibilityHint = "Tap to view details and connect to this device"
    }
    
    // MARK: - Reuse
    
    override func prepareForReuse() {
        super.prepareForReuse()
        
        // Reset to default state
        emergencyIndicator.backgroundColor = UIColor.systemGray
        statusLabel.text = nil
        statusLabel.textColor = UIColor.label
        distanceLabel.text = nil
        batteryLabel.text = nil
        timeLabel.text = nil
        containerView.layer.borderColor = UIColor.systemGray4.cgColor
        containerView.layer.borderWidth = 1
    }
}

// MARK: - Signal Strength View

/// Custom view for displaying signal strength bars
class SignalStrengthView: UIView {
    
    private let barCount = 4
    private var bars: [UIView] = []
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        setupBars()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupBars()
    }
    
    private func setupBars() {
        // Create signal strength bars
        for i in 0..<barCount {
            let bar = UIView()
            bar.backgroundColor = UIColor.systemGray4
            bar.layer.cornerRadius = 1
            addSubview(bar)
            bars.append(bar)
            
            bar.translatesAutoresizingMaskIntoConstraints = false
            
            let barWidth: CGFloat = 4
            let barSpacing: CGFloat = 2
            let barHeight = CGFloat(4 + i * 4) // Increasing height
            
            NSLayoutConstraint.activate([
                bar.widthAnchor.constraint(equalToConstant: barWidth),
                bar.heightAnchor.constraint(equalToConstant: barHeight),
                bar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: CGFloat(i) * (barWidth + barSpacing)),
                bar.bottomAnchor.constraint(equalTo: bottomAnchor)
            ])
        }
    }
    
    func configure(rssi: Int) {
        // Convert RSSI to signal strength (0-4 bars)
        let signalStrength: Int
        
        if rssi >= -50 {
            signalStrength = 4 // Excellent
        } else if rssi >= -60 {
            signalStrength = 3 // Good
        } else if rssi >= -70 {
            signalStrength = 2 // Fair
        } else if rssi >= -80 {
            signalStrength = 1 // Poor
        } else {
            signalStrength = 0 // Very poor
        }
        
        // Update bar colors
        for (index, bar) in bars.enumerated() {
            if index < signalStrength {
                // Active bars - color based on signal quality
                if signalStrength >= 3 {
                    bar.backgroundColor = UIColor.systemGreen
                } else if signalStrength >= 2 {
                    bar.backgroundColor = UIColor.systemYellow
                } else {
                    bar.backgroundColor = UIColor.systemRed
                }
            } else {
                // Inactive bars
                bar.backgroundColor = UIColor.systemGray5
            }
        }
        
        // Accessibility
        accessibilityLabel = "\(signalStrength) out of \(barCount) signal strength"
    }
}
