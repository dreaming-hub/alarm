import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'settings_manager.dart';
import 'qr_scan_screen.dart';
import 'home_screen.dart';
import 'device_registry_service.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({Key? key}) : super(key: key);

  @override
  _SplashScreenState createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  late Animation<double> _scaleAnimation;
  bool _showAddButton = false;
  bool _showDeviceSelection = false;
  List<Map<String, dynamic>> _connectedDevices = [];
  bool _isLoadingDevices = true;

  @override
  void initState() {
    super.initState();

    _animationController = AnimationController(
      duration: Duration(milliseconds: 1500),
      vsync: this,
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _animationController,
        curve: Interval(0.0, 0.5, curve: Curves.easeIn),
      ),
    );

    _scaleAnimation = Tween<double>(begin: 0.5, end: 1.0).animate(
      CurvedAnimation(
        parent: _animationController,
        curve: Interval(0.0, 0.5, curve: Curves.easeOut),
      ),
    );

    _checkSetupStatus();
  }

  Future<void> _checkSetupStatus() async {
    final settingsManager = SettingsManager();
    await settingsManager.initialize();

    // Start animation
    _animationController.forward();

    // Wait for animation
    await Future.delayed(Duration(milliseconds: 1000));

    // Load previously connected devices
    await _loadConnectedDevices();

    if (_connectedDevices.isEmpty) {
      // No devices - show add button for first setup
      if (mounted) {
        setState(() {
          _showAddButton = true;
          _isLoadingDevices = false;
        });
      }
    } else if (_connectedDevices.length == 1) {
      // Single device - connect automatically
      final deviceUuid = _connectedDevices[0]['device_uuid'];
      await settingsManager.setConnectedDeviceUuid(deviceUuid);
      await settingsManager.setFirstTimeSetup(false);

      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => HomeScreen()),
        );
      }
    } else {
      // Multiple devices - show selection
      if (mounted) {
        setState(() {
          _showDeviceSelection = true;
          _showAddButton = true; // Also show add button to add more
          _isLoadingDevices = false;
        });
      }
    }
  }

  Future<void> _loadConnectedDevices() async {
    try {
      final deviceRegistry = Provider.of<DeviceRegistryService>(context, listen: false);

      // Get all mobile phone devices registered to this app
      final devices = await deviceRegistry.getDevicesByType('mobile_phone');

      if (mounted) {
        setState(() {
          _connectedDevices = devices.map((device) => {
            'device_uuid': device.deviceUuid,
            'device_name': device.deviceName,
            'last_seen': device.lastSeenAt?.toString() ?? 'Unknown',
            'status': device.status,
          }).toList();
        });
      }
    } catch (e) {
      print('❌ Error loading devices: $e');
      setState(() {
        _connectedDevices = [];
      });
    }
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Color(0xFF1E1E1E),
      body: Stack(
        children: [
          // Gradient Background
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF1E1E1E),
                  Color(0xFF2D2D2D),
                  Color(0xFF1E1E1E),
                ],
              ),
            ),
          ),

          // Main Content
          Center(
            child: AnimatedBuilder(
              animation: _animationController,
              builder: (context, child) {
                return FadeTransition(
                  opacity: _fadeAnimation,
                  child: ScaleTransition(
                    scale: _scaleAnimation,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // App Icon/Logo
                        Container(
                          width: 120,
                          height: 120,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Colors.blue, Colors.blue.shade700],
                            ),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.blue.withOpacity(0.3),
                                blurRadius: 30,
                                spreadRadius: 10,
                              ),
                            ],
                          ),
                          child: Icon(
                            Icons.security,
                            size: 60,
                            color: Colors.white,
                          ),
                        ),

                        SizedBox(height: 30),

                        // App Name
                        Text(
                          'Alarm Control',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 32,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 2,
                          ),
                        ),

                        SizedBox(height: 10),

                        // Tagline
                        Text(
                          'Smart Security System',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 16,
                            letterSpacing: 1,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          // Add Device Button (shows at top-right)
          if (_showAddButton && !_isLoadingDevices)
            Positioned(
              top: 60,
              right: 20,
              child: _buildAddButton(),
            ),

          // Device Selection (shows at bottom if multiple devices)
          if (_showDeviceSelection && !_isLoadingDevices)
            Positioned(
              bottom: 80,
              left: 20,
              right: 20,
              child: _buildDeviceSelection(),
            ),

          // Setup Instructions (shows for first-time users)
          if (_showAddButton && !_showDeviceSelection && !_isLoadingDevices)
            Positioned(
              bottom: 100,
              left: 40,
              right: 40,
              child: FadeTransition(
                opacity: _fadeAnimation,
                child: _buildSetupInstructions(),
              ),
            ),

          // Loading Indicator
          if (_isLoadingDevices)
            Positioned(
              bottom: 100,
              left: 0,
              right: 0,
              child: Center(
                child: Column(
                  children: [
                    CircularProgressIndicator(color: Colors.blue),
                    SizedBox(height: 16),
                    Text(
                      'Loading devices...',
                      style: TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
              ),
            ),

          // Version Info
          Positioned(
            bottom: 20,
            left: 0,
            right: 0,
            child: FadeTransition(
              opacity: _fadeAnimation,
              child: Text(
                'Version 1.0.0',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white38,
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAddButton() {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 600),
      curve: Curves.elasticOut,
      builder: (context, value, child) {
        return Transform.scale(
          scale: value,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: _navigateToQRScan,
              borderRadius: BorderRadius.circular(30),
              child: Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Colors.blue, Colors.blue.shade700],
                  ),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.blue.withOpacity(0.4),
                      blurRadius: 15,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: Icon(
                  Icons.add,
                  color: Colors.white,
                  size: 32,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDeviceSelection() {
    return Container(
      constraints: BoxConstraints(maxHeight: 300),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.devices, color: Colors.blue, size: 20),
              SizedBox(width: 8),
              Text(
                'Select Device',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          SizedBox(height: 16),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: _connectedDevices.length,
              itemBuilder: (context, index) {
                final device = _connectedDevices[index];
                return _buildDeviceCard(device);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDeviceCard(Map<String, dynamic> device) {
    final isOnline = device['status'] == 'online';

    return Container(
      margin: EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _connectToDevice(device['device_uuid'], device['device_name']),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.05),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isOnline ? Colors.green : Colors.orange,
                width: 2,
              ),
            ),
            child: Row(
              children: [
                // Device Icon
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: isOnline
                        ? Colors.green.withOpacity(0.2)
                        : Colors.orange.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.security,
                    color: isOnline ? Colors.green : Colors.orange,
                    size: 28,
                  ),
                ),

                SizedBox(width: 16),

                // Device Info
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        device['device_name'] ?? 'Unknown Device',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(height: 4),
                      Row(
                        children: [
                          Container(
                            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: isOnline ? Colors.green : Colors.orange,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              isOnline ? 'ONLINE' : 'OFFLINE',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Last seen: ${_formatDate(device['last_seen'])}',
                            style: TextStyle(
                              color: Colors.white54,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                Icon(
                  Icons.arrow_forward_ios,
                  color: Colors.white54,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSetupInstructions() {
    return Column(
      children: [
        Icon(
          Icons.arrow_upward,
          color: Colors.white54,
          size: 30,
        ),
        SizedBox(height: 10),
        Text(
          'Tap the + button to add your alarm device',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white70,
            fontSize: 16,
          ),
        ),
        SizedBox(height: 20),
        Container(
          padding: EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.05),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: Colors.white.withOpacity(0.1),
            ),
          ),
          child: Column(
            children: [
              _buildSetupStep(
                Icons.qr_code_scanner,
                'Scan QR Code',
                'on your alarm device',
              ),
              SizedBox(height: 12),
              _buildSetupStep(
                Icons.bluetooth,
                'Connect via Bluetooth',
                'or Wi-Fi',
              ),
              SizedBox(height: 12),
              _buildSetupStep(
                Icons.check_circle,
                'Start Controlling',
                'your alarm system',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSetupStep(IconData icon, String title, String subtitle) {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: Colors.blue.withOpacity(0.2),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            icon,
            color: Colors.blue,
            size: 20,
          ),
        ),
        SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                subtitle,
                style: TextStyle(
                  color: Colors.white54,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _formatDate(String? dateStr) {
    if (dateStr == null || dateStr == 'Unknown') return 'Never';

    try {
      final date = DateTime.parse(dateStr);
      final now = DateTime.now();
      final difference = now.difference(date);

      if (difference.inMinutes < 1) return 'Just now';
      if (difference.inHours < 1) return '${difference.inMinutes}m ago';
      if (difference.inDays < 1) return '${difference.inHours}h ago';
      if (difference.inDays < 7) return '${difference.inDays}d ago';

      return '${date.day}/${date.month}/${date.year}';
    } catch (e) {
      return 'Unknown';
    }
  }

  void _navigateToQRScan() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => QRScanScreen(),
      ),
    );
  }

  Future<void> _connectToDevice(String deviceUuid, String deviceName) async {
    final settingsManager = SettingsManager();

    // Save selected device
    await settingsManager.setConnectedDeviceUuid(deviceUuid);
    await settingsManager.setDeviceName(deviceName);
    await settingsManager.setFirstTimeSetup(false);

    // Navigate to home screen
    if (mounted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => HomeScreen()),
      );
    }
  }
}