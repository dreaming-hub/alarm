import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

/// Handles direct BLE communication for offline alarm control
class BLEOfflineController with ChangeNotifier {
  BluetoothDevice? _connectedDevice;
  BluetoothCharacteristic? _writeCharacteristic;
  BluetoothCharacteristic? _notifyCharacteristic;
  bool _isConnected = false;

  // BLE Service UUIDs (customize based on your hardware)
  static const String SERVICE_UUID = '4fafc201-1fb5-459e-8fcc-c5c9c331914b';
  static const String WRITE_CHAR_UUID = 'beb5483e-36e1-4688-b7f5-ea07361b26a8';
  static const String NOTIFY_CHAR_UUID = 'beb5483e-36e1-4688-b7f5-ea07361b26a9';

  bool get isConnected => _isConnected;
  BluetoothDevice? get connectedDevice => _connectedDevice;

  /// Connect to alarm device via BLE
  Future<bool> connectToDevice(String deviceUuid) async {
    try {
      print('🔵 Searching for device: $deviceUuid');

      // Scan for devices
      final devices = <BluetoothDevice>[];

      await FlutterBluePlus.startScan(timeout: Duration(seconds: 10));

      final subscription = FlutterBluePlus.scanResults.listen((results) {
        for (final result in results) {
          if (result.device.remoteId.str == deviceUuid) {
            devices.add(result.device);
          }
        }
      });

      await Future.delayed(Duration(seconds: 10));
      await FlutterBluePlus.stopScan();
      await subscription.cancel();

      if (devices.isEmpty) {
        print('❌ Device not found');
        return false;
      }

      _connectedDevice = devices.first;

      // Connect
      await _connectedDevice!.connect(timeout: Duration(seconds: 15));
      print('✅ Connected to device');

      // Discover services
      final services = await _connectedDevice!.discoverServices();

      for (final service in services) {
        for (final characteristic in service.characteristics) {
          if (characteristic.properties.write ||
              characteristic.properties.writeWithoutResponse) {
            _writeCharacteristic = characteristic;
          }

          if (characteristic.properties.notify) {
            _notifyCharacteristic = characteristic;
            await _notifyCharacteristic!.setNotifyValue(true);

            // Listen for device responses
            _notifyCharacteristic!.value.listen((value) {
              _handleDeviceResponse(value);
            });
          }
        }
      }

      if (_writeCharacteristic == null) {
        print('❌ No writable characteristic found');
        await _connectedDevice!.disconnect();
        return false;
      }

      _isConnected = true;
      notifyListeners();

      print('✅ BLE setup complete');
      return true;

    } catch (e) {
      print('❌ BLE connection error: $e');
      _isConnected = false;
      notifyListeners();
      return false;
    }
  }

  /// Disconnect from device
  Future<void> disconnect() async {
    if (_connectedDevice != null) {
      await _connectedDevice!.disconnect();
      _connectedDevice = null;
      _writeCharacteristic = null;
      _notifyCharacteristic = null;
      _isConnected = false;
      notifyListeners();
      print('🔴 Disconnected from device');
    }
  }

  /// Send alarm state change via BLE (works offline)
  Future<bool> sendAlarmState(String state) async {
    if (!_isConnected || _writeCharacteristic == null) {
      print('❌ Not connected to device');
      return false;
    }

    try {
      final command = {
        'cmd': 'alarm_state',
        'state': state,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      };

      final data = jsonEncode(command);
      final bytes = utf8.encode(data);

      await _sendData(bytes);

      print('✅ Alarm state sent via BLE: $state');
      return true;

    } catch (e) {
      print('❌ Failed to send alarm state: $e');
      return false;
    }
  }

  /// Trigger SOS alarm (works offline)
  Future<bool> triggerSOSAlarm() async {
    if (!_isConnected || _writeCharacteristic == null) {
      print('❌ Not connected to device');
      return false;
    }

    try {
      final command = {
        'cmd': 'sos_alarm',
        'trigger': true,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      };

      final data = jsonEncode(command);
      final bytes = utf8.encode(data);

      await _sendData(bytes);

      print('🚨 SOS ALARM TRIGGERED VIA BLE');
      return true;

    } catch (e) {
      print('❌ Failed to trigger SOS: $e');
      return false;
    }
  }

  /// Stop SOS alarm
  Future<bool> stopSOSAlarm() async {
    if (!_isConnected || _writeCharacteristic == null) {
      print('❌ Not connected to device');
      return false;
    }

    try {
      final command = {
        'cmd': 'sos_alarm',
        'trigger': false,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      };

      final data = jsonEncode(command);
      final bytes = utf8.encode(data);

      await _sendData(bytes);

      print('✅ SOS alarm stopped via BLE');
      return true;

    } catch (e) {
      print('❌ Failed to stop SOS: $e');
      return false;
    }
  }

  /// Send voice recording data to device
  Future<bool> sendVoiceRecording(Uint8List voiceData) async {
    if (!_isConnected || _writeCharacteristic == null) {
      print('❌ Not connected to device');
      return false;
    }

    try {
      print('📤 Sending voice data (${voiceData.length} bytes)...');

      // Send header
      final header = {
        'cmd': 'voice_data',
        'size': voiceData.length,
        'sample_rate': 8000,
      };

      final headerBytes = utf8.encode(jsonEncode(header));
      await _sendData(headerBytes);

      // Wait for acknowledgment
      await Future.delayed(Duration(milliseconds: 100));

      // Send voice data in chunks
      const chunkSize = 512; // Adjust based on your device's MTU

      for (int i = 0; i < voiceData.length; i += chunkSize) {
        final end = (i + chunkSize < voiceData.length)
            ? i + chunkSize
            : voiceData.length;

        final chunk = voiceData.sublist(i, end);
        await _writeCharacteristic!.write(chunk, withoutResponse: false);

        // Small delay between chunks
        await Future.delayed(Duration(milliseconds: 50));

        // Progress
        final progress = ((i / voiceData.length) * 100).round();
        if (progress % 10 == 0) {
          print('📤 Progress: $progress%');
        }
      }

      print('✅ Voice data sent successfully');
      return true;

    } catch (e) {
      print('❌ Failed to send voice data: $e');
      return false;
    }
  }

  /// Request device status
  Future<Map<String, dynamic>?> getDeviceStatus() async {
    if (!_isConnected || _writeCharacteristic == null) {
      return null;
    }

    try {
      final command = {
        'cmd': 'get_status',
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      };

      final data = jsonEncode(command);
      final bytes = utf8.encode(data);

      await _sendData(bytes);

      // Wait for response (handled by notify characteristic)
      // In production, use a Future/Completer pattern
      await Future.delayed(Duration(seconds: 1));

      return null; // Would return parsed status from _lastResponse

    } catch (e) {
      print('❌ Failed to get device status: $e');
      return null;
    }
  }

  /// Send data in chunks (handles BLE packet size limits)
  Future<void> _sendData(List<int> data) async {
    const int chunkSize = 20; // Most BLE devices support 20-byte MTU

    for (int i = 0; i < data.length; i += chunkSize) {
      final end = (i + chunkSize < data.length) ? i + chunkSize : data.length;
      final chunk = data.sublist(i, end);

      await _writeCharacteristic!.write(chunk, withoutResponse: false);

      // Small delay to avoid overwhelming the device
      await Future.delayed(Duration(milliseconds: 20));
    }
  }

  /// Handle responses from device
  void _handleDeviceResponse(List<int> value) {
    try {
      final data = utf8.decode(value);
      final response = jsonDecode(data);

      print('📥 Device response: $response');

      // Handle different response types
      switch (response['type']) {
        case 'status':
          print('📊 Device status: ${response['data']}');
          break;

        case 'ack':
          print('✅ Command acknowledged');
          break;

        case 'error':
          print('❌ Device error: ${response['message']}');
          break;

        case 'alarm_triggered':
          print('🚨 Alarm triggered on device');
          break;
      }

      notifyListeners();

    } catch (e) {
      print('❌ Error parsing device response: $e');
    }
  }

  /// Check if device is in range (useful for offline detection)
  Future<bool> isDeviceInRange(String deviceUuid) async {
    try {
      final devices = <String>[];

      await FlutterBluePlus.startScan(timeout: Duration(seconds: 5));

      final subscription = FlutterBluePlus.scanResults.listen((results) {
        for (final result in results) {
          devices.add(result.device.remoteId.str);
        }
      });

      await Future.delayed(Duration(seconds: 5));
      await FlutterBluePlus.stopScan();
      await subscription.cancel();

      return devices.contains(deviceUuid);

    } catch (e) {
      print('❌ Range check error: $e');
      return false;
    }
  }
}