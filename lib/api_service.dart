import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:http_parser/http_parser.dart';
import 'package:path_provider/path_provider.dart';

class ApiService {

  static const String baseUrl = 'http://alarm.vpminfotech.com/index.php';

  // For local testing, use your local IP address:
  // static const String baseUrl = 'http://192.168.1.100/burglar_alarm_api';

  final Map<String, String> _headers = {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };

  Future<bool> _checkConnection() async {
    try {
      final connectivityResult = await (Connectivity().checkConnectivity());
      return connectivityResult != ConnectivityResult.none;
    } catch (e) {
      print('❌ Connection check error: $e');
      return false;
    }
  }


  Future<Map<String, dynamic>> _makeRequest({
    required String method,
    required String endpoint,
    Map<String, dynamic>? body,
  }) async {
    if (!await _checkConnection()) {
      throw Exception('No internet connection');
    }
    // Fix URL construction
    final url = endpoint.startsWith('?')
        ? Uri.parse('$baseUrl$endpoint')  // For query parameters
        : Uri.parse('$baseUrl/$endpoint'); // For path endpoints

    http.Response response;
    //final url = Uri.parse('$baseUrl/$endpoint');
    //http.Response response;

    try {
      switch (method.toUpperCase()) {
        case 'GET':
          response = await http.get(url, headers: _headers);
          break;
        case 'POST':
          response = await http.post(
            url,
            headers: _headers,
            body: body != null ? json.encode(body) : null,
          );
          break;
        case 'PUT':
          response = await http.put(
            url,
            headers: _headers,
            body: body != null ? json.encode(body) : null,
          );
          break;
        case 'DELETE':
          response = await http.delete(url, headers: _headers);
          break;
        default:
          throw Exception('Unsupported HTTP method: $method');
      }

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return json.decode(response.body);
      } else {
        throw Exception('API Error: ${response.statusCode} - ${response.body}');
      }
    } catch (e) {
      if (e is FormatException) {
        throw Exception('Invalid response format from server');
      }
      rethrow;
    }
  }


  Future<List<dynamic>> getMobileDevices() async {
    final res = await _makeRequest(method: 'GET', endpoint: '?action=mobile_devices');
    return res['devices'] ?? [];
  }
  Future<Map<String, dynamic>> generateRegistrationToken() async {
    return await _makeRequest(method:'POST', endpoint:'?action=generate_token');
  }
  Future<Map<String, dynamic>> getDeviceInfo(String deviceUuid) async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl?action=device_info&device_uuid=$deviceUuid'),
        headers: _headers,
      );

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      } else {
        throw Exception('Failed to get device info');
      }
    } catch (e) {
      print('❌ Error getting device info: $e');
      rethrow;
    }
  }

  /// Send heartbeat to update device status
  Future<void> sendHeartbeat(String deviceUuid, {
    int? batteryLevel,
    int? signalStrength,
  }) async {
    try {
      final body = {
        'device_uuid': deviceUuid,
      };

      if (batteryLevel != null) body['battery_level'] = batteryLevel as String;
      if (signalStrength != null) body['signal_strength'] = signalStrength as String;

      await http.post(
        Uri.parse('$baseUrl?action=device_heartbeat'),
        headers: _headers,
        body: jsonEncode(body),
      );
    } catch (e) {
      print('❌ Heartbeat error: $e');
    }
  }

  // ============================================================================
  // ALARM SCHEDULE MANAGEMENT
  // ============================================================================

  /// Save alarm schedules to server
  Future<void> saveSchedules({
    required String deviceUuid,
    required List<Map<String, dynamic>> schedules,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl?action=save_schedules'),
        headers: _headers,
        body: jsonEncode({
          'device_uuid': deviceUuid,
          'schedules': schedules,
        }),
      );

      if (response.statusCode != 200) {
        throw Exception('Failed to save schedules');
      }
    } catch (e) {
      print('❌ Error saving schedules: $e');
      rethrow;
    }
  }

  /// Get alarm schedules from server
  Future<List<Map<String, dynamic>>> getSchedules(String deviceUuid) async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl?action=get_schedules&device_uuid=$deviceUuid'),
        headers: _headers,
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return List<Map<String, dynamic>>.from(data['schedules'] ?? []);
      } else {
        return [];
      }
    } catch (e) {
      print('❌ Error getting schedules: $e');
      return [];
    }
  }

  // ============================================================================
  // SYSTEM STATE
  // ============================================================================

  /// Update alarm system state
  Future<void> updateSystemState(String state, {String? user}) async {
    try {
      await http.post(
        Uri.parse('$baseUrl?action=system_state'),
        headers: _headers,
        body: jsonEncode({
          'state': state,
          'user': user ?? 'Mobile App',
        }),
      );
    } catch (e) {
      print('❌ Error updating state: $e');
      rethrow;
    }
  }

  /// Get current system state
  Future<Map<String, dynamic>> getSystemState() async {
    if (!await _checkConnection()) {
      throw Exception('No internet connection');
    }

    final response = await http.get(
      Uri.parse('$baseUrl?action=system_state'),
      headers: _headers,
    );

    if (response.statusCode == 200) {
      return jsonDecode(response.body);
    } else {
      throw Exception('Failed to get system state');
    }
  }

  /// Registers a mobile device using the provided token.
  /// Register mobile device without token
  Future<Map<String, dynamic>> registerMobileDevice(
      String deviceUUID,
      String displayName,
      String qrData,
      ) async {
    if (!await _checkConnection()) {
      throw Exception('No internet connection');
    }

    final Uri url = Uri.parse('$baseUrl?action=register_mobile_device');
    final String body = jsonEncode({
      'device_uuid': deviceUUID,
      'display_name': displayName,
      'qr_data': qrData,
    });

    print('📡 Registration Request: $url');
    print('📡 Request Body: $body');

    final response = await http.post(url, headers: _headers, body: body);

    print('📡 Response Status: ${response.statusCode}');
    print('📡 Response Body: ${response.body}');

    if (response.statusCode != 200) {
      throw Exception('HTTP ${response.statusCode}: ${response.body}');
    }

    return jsonDecode(response.body) as Map<String, dynamic>;
  }


// Add this new method to ApiService class
  Future<Map<String, dynamic>?> getLatestVoiceRecording() async {
    try {
      final response = await _makeRequest(
          method: 'GET',
          endpoint: '?action=get_voice_recordings'
      );

      final recordings = response['recordings'] as List?;

      if (recordings != null && recordings.isNotEmpty) {
        // Return the most recent recording (first one since ordered by DESC)
        return Map<String, dynamic>.from(recordings.first);
      }
      return null;
    } catch (e) {
      print('Error fetching latest recording: $e');
      return null;
    }
  }

// Add this method to download the voice file
  Future<String> downloadVoiceFile(String fileUrl) async {
    try {
      final uri = Uri.parse('http://alarm.vpminfotech.com/$fileUrl');
      final response = await http.get(uri);

      if (response.statusCode == 200) {
        final dir = await getApplicationDocumentsDirectory();
        final file = File('${dir.path}/voice_alarm.wav');
        await file.writeAsBytes(response.bodyBytes);
        print('✅ Voice file downloaded to: ${file.path}');
        return file.path;
      } else {
        throw Exception('Failed to download voice file');
      }
    } catch (e) {
      print('❌ Download error: $e');
      rethrow;
    }
  }
  Future<Map<String, dynamic>> uploadVoiceRecording({
    required String name,
    required String filePath,
    int sampleRate = 8000,
  }) async {
    try {
      final file = File(filePath);

      // Verify file exists
      if (!await file.exists()) {
        throw Exception('File does not exist: $filePath');
      }

      final fileSize = await file.length();
      print('📤 Uploading file: $name | Size: $fileSize bytes | Path: $filePath');

      // Create URI
      final uri = Uri.parse('${baseUrl}?action=save_voice_recording');
      print('🌐 Upload URL: $uri');

      // Create multipart request
      final request = http.MultipartRequest('POST', uri);

      // Add text fields
      request.fields['name'] = name;
      request.fields['sample_rate'] = sampleRate.toString();

      print('📋 Fields: name=$name, sample_rate=$sampleRate');

      // Add file with proper content type
      final stream = http.ByteStream(file.openRead());
      final multipartFile = http.MultipartFile(
        'voice_file', // MUST match PHP: $_FILES['voice_file']
        stream,
        fileSize,
        filename: 'voice_recording.wav',
        contentType: MediaType('audio', 'wav'),
      );

      request.files.add(multipartFile);
      print('📎 File added to request');

      // Send request
      print('⏳ Sending request...');
      final response = await request.send();

      // Read response
      final responseBody = await response.stream.bytesToString();
      print('✅ Response Status: ${response.statusCode}');
      print('📄 Response Body: $responseBody');

      // Handle response
      if (response.statusCode == 200) {
        final jsonResponse = json.decode(responseBody);
        print('✅ Upload successful: $jsonResponse');
        return jsonResponse;
      } else {
        print('❌ Server error: ${response.statusCode}');
        print('❌ Error details: $responseBody');
        throw Exception('Upload failed: ${response.statusCode} - $responseBody');
      }

    } catch (e) {
      print('❌ Upload exception: $e');
      rethrow;
    }
  }
// Add this method to fetch and save voice.h file
  Future<String?> fetchAndSaveVoiceH(int recordingId) async {
    try {
      final recordings = await getVoiceRecordings();

      // Find the recording by ID
      final recording = recordings.firstWhere(
            (r) => r['id'] == recordingId,
        orElse: () => null,
      );

      if (recording != null && recording['voice_data'] != null) {
        String voiceDataString = recording['voice_data'];

        // Save to local file as voice.h
        final dir = await getApplicationDocumentsDirectory();
        final file = File('${dir.path}/voice.h');
        await file.writeAsString(voiceDataString);

        print('✅ Voice header file saved at: ${file.path}');
        return file.path;
      }
      return null;
    } catch (e) {
      print('❌ Error fetching voice file: $e');
      return null;
    }
  }


  Future<dynamic> register(Map<String, dynamic> userData) async {
    final response = await http.post(
      Uri.parse('$baseUrl?action=register'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(userData),
    );
    return jsonDecode(response.body);
  }
  Future<Map<String, dynamic>> saveWifiCredentials({
    required String deviceUuid,
    required String ssid,
    required String password,
  }) async {
    return await _makeRequest(
      method: 'POST',
      endpoint: '?action=save_wifi_credentials',
      body: {
        'device_uuid': deviceUuid,
        'ssid': ssid,
        'password': password,
      },
    );
  }

  Future<Map<String, dynamic>?> getWifiCredentials(String deviceUuid) async {
    final response = await _makeRequest(
      method: 'GET',
      endpoint: '?action=get_wifi_credentials&device_uuid=$deviceUuid',
    );
    return response['wifi'];
  }
// Add this method to ApiService class
  Future<Map<String, dynamic>> saveVoiceRecording({
    required String name,
    required String voiceData,
    int sampleRate = 8000,
  }) async {
    return await _makeRequest(
      method: 'POST',
      endpoint: '?action=save_voice_recording',
      body: {
        'name': name,
        'voice_data': voiceData,
        'sample_rate': sampleRate,
      },
    );
  }

  Future<List<dynamic>> getVoiceRecordings() async {
    final response = await _makeRequest(method: 'GET', endpoint: '?action=get_voice_recordings');
    return response['recordings'] ?? [];
  }



// System Control Endpoints
 // Future<Map<String, dynamic>> getSystemState() async {
 //   return await _makeRequest(method: 'GET', endpoint: '?action=system_state');
 // }


  /// Get device settings from server
  Future<Map<String, dynamic>> getSettings(String deviceUuid) async {
    try {
      print('📥 Fetching settings for device: $deviceUuid');

      final response = await _makeRequest(
        method: 'GET',
        endpoint: '?action=get_settings&device_uuid=$deviceUuid',
      );

      if (response['success'] == true) {
        print('✅ Settings loaded successfully');
        return response['settings'];
      } else {
        throw Exception(response['error'] ?? 'Failed to load settings');
      }
    } catch (e) {
      print('❌ Error loading settings: $e');
      rethrow;
    }
  }

  /// Save device settings to server
  Future<Map<String, dynamic>> saveSettings({
    required String deviceUuid,
    required Map<String, dynamic> settings,
  }) async {
    try {
      print('💾 Saving settings for device: $deviceUuid');
      print('📋 Settings data: $settings');

      // Add device_uuid to settings
      settings['device_uuid'] = deviceUuid;

      final response = await _makeRequest(
        method: 'POST',
        endpoint: '?action=save_settings',
        body: settings,
      );

      if (response['success'] == true) {
        print('✅ Settings saved successfully');
        return response;
      } else {
        throw Exception(response['error'] ?? 'Failed to save settings');
      }
    } catch (e) {
      print('❌ Error saving settings: $e');
      rethrow;
    }
  }

  /// Sync settings from server when device connects
  Future<Map<String, dynamic>> syncSettingsFromServer(String deviceUuid) async {
    try {
      print('🔄 Syncing settings from server for: $deviceUuid');

      final response = await _makeRequest(
        method: 'GET',
        endpoint: '?action=sync_settings_to_device&device_uuid=$deviceUuid',
      );

      if (response['success'] == true) {
        print('✅ Settings synced at: ${response['synced_at']}');
        return response['settings'];
      } else {
        throw Exception(response['error'] ?? 'Failed to sync settings');
      }
    } catch (e) {
      print('❌ Error syncing settings: $e');
      rethrow;
    }
  }

  /// Get all device settings (admin view)
  Future<List<Map<String, dynamic>>> getAllSettings() async {
    try {
      final response = await _makeRequest(
        method: 'GET',
        endpoint: '?action=get_all_settings',
      );

      if (response['success'] == true) {
        return List<Map<String, dynamic>>.from(response['settings']);
      } else {
        throw Exception(response['error'] ?? 'Failed to load all settings');
      }
    } catch (e) {
      print('❌ Error loading all settings: $e');
      rethrow;
    }
  }

  /// Delete a contact number
  Future<void> deleteContactNumber({
    required String deviceUuid,
    required String phoneNumber,
  }) async {
    try {
      print('🗑️ Deleting contact number: $phoneNumber');

      final response = await _makeRequest(
        method: 'POST',
        endpoint: '?action=delete_contact_number',
        body: {
          'device_uuid': deviceUuid,
          'phone_number': phoneNumber,
        },
      );

      if (response['success'] == true) {
        print('✅ Contact number deleted');
      } else {
        throw Exception(response['error'] ?? 'Failed to delete contact number');
      }
    } catch (e) {
      print('❌ Error deleting contact number: $e');
      rethrow;
    }
  }
  /// Get emergency contact numbers for a device
  Future<Map<String, dynamic>> getContactNumbers(String deviceUuid) async {
    try {
      print('📞 Fetching contact numbers for: $deviceUuid');

      final response = await _makeRequest(
        method: 'GET',
        endpoint: '?action=get_contact_numbers&device_uuid=$deviceUuid',
      );

      if (response['success'] == true) {
        print('✅ Found ${response['total_contacts']} contacts');
        return response;
      } else {
        throw Exception(response['error'] ?? 'Failed to load contacts');
      }
    } catch (e) {
      print('❌ Error fetching contacts: $e');
      rethrow;
    }
  }
  Future<List<Map<String, dynamic>>> getDevices() async {
    try {
      print('🌐 Checking connection for devices...');
      if (!await _checkConnection()) {
        print('❌ No internet connection, using offline devices');
        return getOfflineDevices();
      }

      print('📡 Making API request to: ${baseUrl}?action=devices');
      final response = await _makeRequest(method: 'GET', endpoint: '?action=devices');
      print('📡 API Response: $response');

      final devices = response['devices'] ?? [];
      if (devices.isEmpty) {
        print('⚠️ Server returned empty devices, using offline fallback');
        return getOfflineDevices();
      }

      print('✅ API returned ${devices.length} devices');
      return List<Map<String, dynamic>>.from(devices);
    } catch (e) {
      print('❌ API Error: $e, using offline devices');
      return getOfflineDevices();
    }
  }

  // Device Management Endpoints
 // Future<List<dynamic>> getDevices() async {
 //   final response = await _makeRequest(method: 'GET', endpoint: '?action=devices');
 //   return response['devices'] ?? [];
 // }


  Future<Map<String, dynamic>> updateDevice(int deviceId, Map<String, dynamic> deviceData) async {
    return await _makeRequest(
      method: 'PUT',
      endpoint: 'devices/$deviceId',
      body: deviceData,
    );
  }

  Future<Map<String, dynamic>> addDevice(Map<String, dynamic> deviceData) async {
    return await _makeRequest(
      method: 'POST',
      endpoint: 'devices',
      body: deviceData,
    );
  }

  Future<Map<String, dynamic>> deleteDevice(int deviceId) async {
    return await _makeRequest(method: 'DELETE', endpoint: 'devices/$deviceId');
  }

  // Activity Log Endpoints
  Future<List<dynamic>> getActivityLogs({int? limit}) async {
    String endpoint = '?action=logs';
    final response = await _makeRequest(method: 'GET', endpoint: endpoint);
    return response['logs'] ?? [];
  }
  Future<Map<String, dynamic>> addActivityLog(Map<String, dynamic> logData) async {
    return await _makeRequest(
      method: 'POST',
      endpoint:'?action=logs' ,
      body: logData,
    );
  }

  // Emergency Endpoints
  Future<Map<String, dynamic>> triggerAlarm() async {
    return await _makeRequest(
      method: 'POST',
      endpoint: 'system/alarm',
      body: {'action': 'trigger'},
    );
  }

  Future<Map<String, dynamic>> silenceAlarm() async {
    return await _makeRequest(
      method: 'POST',
      endpoint: 'system/alarm',
      body: {'action': 'silence'},
    );
  }
  /// Add emergency contact number with proper device validation
  Future addContactNumber({
    required String deviceUuid,
    required String phoneNumber,
    required String numberType, // 'call' or 'sms'
    String? contactName,
  }) async {
    try {
      print('📱 Adding contact: $phoneNumber (type: $numberType) for device: $deviceUuid');

      final response = await _makeRequest(
        method: 'POST',
        endpoint: '?action=add_contact_number',
        body: {
          'device_uuid': deviceUuid,        // ✅ MUST include this
          'phone_number': phoneNumber,
          'number_type': numberType,
          'contact_name': contactName ?? '',
        },
      );

      if (response['success'] == true) {
        print('✅ Contact number added successfully');
        return response;
      } else {
        throw Exception(response['error'] ?? 'Failed to add contact number');
      }
    } catch (e) {
      print('❌ Error adding contact: $e');
      rethrow;
    }
  }

  // Testing endpoint for development
  Future<Map<String, dynamic>> testConnection() async {
    try {
      return await _makeRequest(method: 'GET', endpoint: 'test');
    } catch (e) {
      return {'status': 'error', 'message': e.toString()};
    }
  }

  // Utility methods for offline fallback
  Map<String, dynamic> getOfflineSystemState() {
    return {
      'state': 'disarmed',
      'timestamp': DateTime.now().toIso8601String(),
      'offline': true,
    };
  }

  List<Map<String, dynamic>> getOfflineDevices() {
    return [
      {
        'id': 1,
        'name': 'Main Door Sensor',
        'type': 'door',
        'status': 'online',
        'battery': 85,
        'last_activity': DateTime.now().subtract(Duration(minutes: 15)).toIso8601String(),
        'zone': 'Entry',
      },
      {
        'id': 2,
        'name': 'Living Room Motion',
        'type': 'motion',
        'status': 'online',
        'battery': 92,
        'last_activity': DateTime.now().subtract(Duration(minutes: 30)).toIso8601String(),
        'zone': 'Interior',
      },
      {
        'id': 3,
        'name': 'Window Sensor 1',
        'type': 'window',
        'status': 'offline',
        'battery': 23,
        'last_activity': DateTime.now().subtract(Duration(hours: 2)).toIso8601String(),
        'zone': 'Perimeter',
      },
      {
        'id': 4,
        'name': 'Kitchen Motion',
        'type': 'motion',
        'status': 'online',
        'battery': 67,
        'last_activity': DateTime.now().subtract(Duration(minutes: 5)).toIso8601String(),
        'zone': 'Interior',
      },
      {
        'id': 5,
        'name': 'Back Door Sensor',
        'type': 'door',
        'status': 'online',
        'battery': 88,
        'last_activity': DateTime.now().subtract(Duration(minutes: 45)).toIso8601String(),
        'zone': 'Entry',
      },
    ];
  }

  List<Map<String, dynamic>> getOfflineActivityLogs() {
    return [
      {
        'timestamp': DateTime.now().subtract(Duration(minutes: 10)).toIso8601String(),
        'event': 'System Disarmed',
        'device': 'Control Panel',
        'user': 'Admin',
      },
      {
        'timestamp': DateTime.now().subtract(Duration(hours: 1)).toIso8601String(),
        'event': 'Motion Detected',
        'device': 'Living Room Motion',
        'user': 'System',
      },
      {
        'timestamp': DateTime.now().subtract(Duration(hours: 8)).toIso8601String(),
        'event': 'System Armed (Stay)',
        'device': 'Control Panel',
        'user': 'Admin',
      },
    ];
  }
}