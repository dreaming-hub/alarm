import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:http/http.dart' as http;
import 'home_screen.dart';
import 'api_service.dart';
import 'package:wifi_iot/wifi_iot.dart';

class BluetoothDevicePickerScreen extends StatefulWidget {
  final String scannedQRCode;

  const BluetoothDevicePickerScreen({Key? key, required this.scannedQRCode}) : super(key: key);

  @override
  _BluetoothDevicePickerScreenState createState() => _BluetoothDevicePickerScreenState();
}

class _BluetoothDevicePickerScreenState extends State<BluetoothDevicePickerScreen> {
  List<BluetoothDevice> devicesList = [];
  bool isScanning = false;
  bool isRegistering = false;
  BluetoothDevice? connectedDevice;

  @override
  void initState() {
    super.initState();
    _startBluetoothScan();
  }

  Future<void> _startBluetoothScan() async {
    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.location
    ].request();

    if (statuses.values.any((s) => !s.isGranted)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bluetooth & Location permissions required'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() {
      isScanning = true;
      devicesList.clear();
    });

    try {
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 15));

      FlutterBluePlus.scanResults.listen((results) {
        final seen = <String>{};
        final filtered = results.map((r) => r.device).where((d) {
          final idStr = d.remoteId.str;
          if (d.name.isEmpty || seen.contains(idStr)) return false;
          seen.add(idStr);
          return true;
        }).toList();

        if (mounted) {
          setState(() => devicesList = filtered);
        }
      });

      Future.delayed(const Duration(seconds: 15), () {
        if (mounted) {
          FlutterBluePlus.stopScan();
          setState(() => isScanning = false);
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() => isScanning = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to start Bluetooth scan: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _connectAndRegister(BluetoothDevice device) async {
    if (isRegistering) return;

    setState(() => isRegistering = true);

    try {
      await FlutterBluePlus.stopScan();
      print('📱 Connecting to device: ${device.name} (${device.remoteId})');

      await device.connect(timeout: const Duration(seconds: 15));
      print('✅ Connected to device successfully');

      setState(() => connectedDevice = device);

      final result = await ApiService().registerMobileDevice(
        device.remoteId.str,
        device.name.isNotEmpty ? device.name : 'Unknown Device',
        widget.scannedQRCode,
      );

      if (result['status'] == 'registered' || result['success'] == true) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Successfully paired with ${device.name}'),
              backgroundColor: Colors.green,
            ),
          );

          // Show WiFi setup dialog and send credentials via Bluetooth
          await showWiFiSetupDialog(context, device);

          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => HomeScreen()),
                (_) => false,
          );
        }
      } else {
        throw Exception(result['error'] ?? 'Registration failed');
      }
    } catch (e) {
      print('❌ Connection/Registration error: $e');
      try {
        await device.disconnect();
      } catch (_) {}
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to pair: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => isRegistering = false);
      }
    }
  }

  Future<void> showWiFiSetupDialog(BuildContext context, BluetoothDevice device) async {
    String selectedNetwork = '';
    String password = '';
    List<String> wifiNetworks = [];
    bool isScanning = false;
    bool hasStoredCredentials = false;
    Map<String, String>? storedWifi;

    // Check for stored credentials first
    try {
      storedWifi = await getStoredWifiCredentials(device.remoteId.str);
      if (storedWifi != null) {
        hasStoredCredentials = true;
      }
    } catch (e) {
      print('Error checking stored credentials: $e');
    }

    // Scan WiFi networks
    try {
      bool isEnabled = await WiFiForIoTPlugin.isEnabled();
      if (!isEnabled) {
        await WiFiForIoTPlugin.setEnabled(true);
      }

      var scanResults = await WiFiForIoTPlugin.loadWifiList();
      wifiNetworks = scanResults.map((e) => e.ssid).whereType<String>().toSet().toList();
    } catch (e) {
      wifiNetworks = [];
      print('WiFi scan error: $e');
    }

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: const Text('Connect Device to Wi-Fi'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (hasStoredCredentials) ...[
                    Container(
                      padding: EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.green.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.green),
                      ),
                      child: Column(
                        children: [
                          Icon(Icons.wifi, color: Colors.green),
                          SizedBox(height: 8),
                          Text(
                            'Found saved WiFi: ${storedWifi!['ssid']}',
                            style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold),
                          ),
                          SizedBox(height: 8),
                          ElevatedButton(
                            onPressed: () async {
                              await sendWifiCredentialsViaBluetooth(
                                  device,
                                  storedWifi !['ssid']!,
                                  storedWifi ['password']!
                              );
                              Navigator.pop(context);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Saved WiFi credentials sent!')),
                              );
                            },
                            child: Text('Use Saved WiFi'),
                            style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: 16),
                    Text('Or select a different network:', style: TextStyle(fontWeight: FontWeight.bold)),
                    SizedBox(height: 12),
                  ],

                  Row(
                    children: [
                      Expanded(
                        child: wifiNetworks.isEmpty
                            ? const Text('No Wi-Fi networks found.')
                            : DropdownButtonFormField<String>(
                          decoration: const InputDecoration(labelText: 'Wi-Fi Network'),
                          items: wifiNetworks
                              .map((ssid) => DropdownMenuItem(value: ssid, child: Text(ssid)))
                              .toList(),
                          onChanged: (val) => setState(() => selectedNetwork = val ?? ''),
                        ),
                      ),
                      IconButton(
                        icon: isScanning
                            ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : Icon(Icons.refresh),
                        onPressed: isScanning ? null : () async {
                          setState(() => isScanning = true);
                          try {
                            var scanResults = await WiFiForIoTPlugin.loadWifiList();
                            wifiNetworks = scanResults.map((e) => e.ssid).whereType<String>().toSet().toList();
                          } catch (e) {
                            print('Refresh error: $e');
                          }
                          setState(() => isScanning = false);
                        },
                      ),
                    ],
                  ),

                  SizedBox(height: 12),
                  TextField(
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Password',
                      suffixIcon: Icon(Icons.visibility_off),
                    ),
                    onChanged: (val) => password = val,
                  ),
                ],
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel')
                ),
                ElevatedButton(
                  onPressed: () async {
                    if (selectedNetwork.isNotEmpty && password.isNotEmpty) {
                      // Save to backend
                      await saveWifiCredentials(device.remoteId.str, selectedNetwork, password);

                      // Send via Bluetooth to device
                      await sendWifiCredentialsViaBluetooth(device, selectedNetwork, password);

                      Navigator.pop(context);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Wi-Fi credentials sent to device!')),
                      );
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Please select network and enter password'),
                          backgroundColor: Colors.orange,
                        ),
                      );
                    }
                  },
                  child: const Text('Connect'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // Get stored WiFi credentials from backend
  Future<Map<String, String>?> getStoredWifiCredentials(String deviceUuid) async {
    try {
      final url = Uri.parse('http://alarm.vpminfotech.com/index.php?action=get_wifi_credentials&device_uuid=$deviceUuid');
      final response = await http.get(url);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['wifi'] != null) {
          return {
            'ssid': data['wifi']['ssid'],
            'password': data['wifi']['password'],
          };
        }
      }
    } catch (e) {
      print('Error getting stored credentials: $e');
    }
    return null;
  }

  // Save WiFi credentials to backend
  Future<void> saveWifiCredentials(String deviceUuid, String ssid, String password) async {
    final url = Uri.parse('http://alarm.vpminfotech.com/index.php?action=save_wifi_credentials');
    final body = jsonEncode({
      'device_uuid': deviceUuid,
      'ssid': ssid,
      'password': password,
    });

    final response = await http.post(
      url,
      headers: {'Content-Type': 'application/json'},
      body: body,
    );

    if (response.statusCode != 200) {
      throw Exception('Failed to save wifi credentials');
    }
  }

  // Send WiFi credentials to device via Bluetooth
  Future<void> sendWifiCredentialsViaBluetooth(BluetoothDevice device, String ssid, String password) async {
    try {
      // Find the device's services and characteristics
      List<BluetoothService> services = await device.discoverServices();

      BluetoothCharacteristic? writeCharacteristic;

      // Look for a writable characteristic (you may need to adjust this based on your device)
      for (BluetoothService service in services) {
        for (BluetoothCharacteristic characteristic in service.characteristics) {
          if (characteristic.properties.write || characteristic.properties.writeWithoutResponse) {
            writeCharacteristic = characteristic;
            break;
          }
        }
        if (writeCharacteristic != null) break;
      }

      if (writeCharacteristic == null) {
        throw Exception('No writable characteristic found');
      }

      // Create WiFi configuration message
      final wifiConfig = {
        'cmd': 'wifi_config',
        'ssid': ssid,
        'password': password,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      };

      final configData = jsonEncode(wifiConfig);
      final bytes = utf8.encode(configData);

      // Send in chunks if needed (BLE has size limits)
      const int chunkSize = 20; // Most BLE devices support 20-byte chunks
      for (int i = 0; i < bytes.length; i += chunkSize) {
        final end = (i + chunkSize < bytes.length) ? i + chunkSize : bytes.length;
        final chunk = bytes.sublist(i, end);

        await writeCharacteristic.write(chunk, withoutResponse: false);

        // Small delay between chunks
        await Future.delayed(Duration(milliseconds: 50));
      }

      print('✅ WiFi credentials sent via Bluetooth successfully');

    } catch (e) {
      print('❌ Failed to send WiFi credentials via Bluetooth: $e');
      throw Exception('Failed to send WiFi credentials via Bluetooth: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Select Bluetooth Device'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: isScanning ? null : _startBluetoothScan,
          ),
        ],
      ),
      body: Column(
        children: [
          // QR Code confirmation
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            margin: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.blue.withOpacity(0.1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.blue),
            ),
            child: const Row(
              children: [
                Icon(Icons.qr_code, color: Colors.blue),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'QR Code scanned successfully. Select a device to pair.',
                    style: TextStyle(color: Colors.blue, fontWeight: FontWeight.w500),
                  ),
                ),
              ],
            ),
          ),

          // Device List
          Expanded(
            child: isScanning
                ? const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('Scanning for Bluetooth devices...'),
                  SizedBox(height: 8),
                  Text(
                    'Make sure your alarm device is powered on and in pairing mode',
                    style: TextStyle(color: Colors.grey),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            )
                : devicesList.isEmpty
                ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24.0),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.bluetooth_disabled, size: 64, color: Colors.grey),
                    SizedBox(height: 16),
                    Text(
                      'No devices found',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Make sure the alarm device is:\n• Powered on\n• In pairing mode\n• Within range (usually 2-10 meters)',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey),
                    ),
                  ],
                ),
              ),
            )
                : ListView.separated(
              padding: const EdgeInsets.all(8),
              itemCount: devicesList.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final device = devicesList[index];
                final isConnected = connectedDevice?.remoteId == device.remoteId;

                return Card(
                  color: isConnected ? Colors.green.withOpacity(0.1) : null,
                  child: ListTile(
                    leading: Icon(
                      isConnected ? Icons.bluetooth_connected : Icons.bluetooth,
                      color: isConnected ? Colors.green : Colors.blue,
                      size: 32,
                    ),
                    title: Text(
                      device.name,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('ID: ${device.remoteId}'),
                        Text(
                          isConnected ? 'Connected - Ready to setup WiFi' : 'Tap to pair with this device',
                          style: TextStyle(
                            color: isConnected ? Colors.green : Colors.blue,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    trailing: isRegistering
                        ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                        : Icon(
                      isConnected ? Icons.check_circle : Icons.arrow_forward_ios,
                      color: isConnected ? Colors.green : null,
                    ),
                    onTap: isRegistering ? null : () => _showPairDialog(device),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showPairDialog(BluetoothDevice device) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Pair with Device'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Device: ${device.name}'),
            Text('ID: ${device.remoteId}'),
            const SizedBox(height: 16),
            const Text('This will:'),
            const Text('• Connect to the device via Bluetooth'),
            const Text('• Register it with your alarm system'),
            const Text('• Set up WiFi connection'),
            const Text('• Enable device operation'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Pair Device'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _connectAndRegister(device);
    }
  }

  @override
  void dispose() {
    FlutterBluePlus.stopScan();
    connectedDevice?.disconnect();
    super.dispose();
  }
}
