import 'dart:convert';
import 'package:http/http.dart' as http;

// ============================================================================
// DEVICE REGISTRY SERVICE - Complete Integration
// ============================================================================

class DeviceRegistryService {
  final String baseUrl;

  DeviceRegistryService({required this.baseUrl});

  // ============================================================================
  // DEVICE RECOGNITION & REGISTRATION
  // ============================================================================

  /// Check if device exists in the registry
  Future<DeviceExistsResponse> checkDeviceExists(String deviceUuid) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl?action=device_check_exists'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'device_uuid': deviceUuid}),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return DeviceExistsResponse.fromJson(data);
      } else {
        throw Exception('Failed to check device: ${response.statusCode}');
      }
    } catch (e) {
      print('❌ Error checking device exists: $e');
      return DeviceExistsResponse(exists: false);
    }
  }

  /// Register a new device or update existing device
  Future<DeviceRegistrationResponse?> registerDevice({
    required String deviceUuid,
    required String deviceName,
    required String deviceType,
    required String connectionType,
    String? macAddress,
    String? ipAddress,
    String? bleServiceUuid,
    String? qrData,
    String? batteryLevel,
    String? signalStrength,
    String? firmwareVersion,
    String? zoneName,
    String? manufacturer,
    String? model,
    String? capabilities,
  }) async {
    try {
      final requestBody = {
        'device_uuid': deviceUuid,
        'device_name': deviceName,
        'device_type': deviceType,
        'connection_type': connectionType,
      };

      // Add optional fields
      if (macAddress != null) requestBody['mac_address'] = macAddress;
      if (ipAddress != null) requestBody['ip_address'] = ipAddress;
      if (bleServiceUuid != null) requestBody['ble_service_uuid'] = bleServiceUuid;
      if (qrData != null) requestBody['qr_data'] = qrData;
      if (batteryLevel != null) requestBody['battery_level'] = batteryLevel;
      if (signalStrength != null) requestBody['signal_strength'] = signalStrength;
      if (firmwareVersion != null) requestBody['firmware_version'] = firmwareVersion;
      if (zoneName != null) requestBody['zone_name'] = zoneName;
      if (manufacturer != null) requestBody['manufacturer'] = manufacturer;
      if (model != null) requestBody['model'] = model;
      if (capabilities != null) requestBody['capabilities'] = capabilities;

      print('📝 Registering device: $deviceName ($deviceUuid)');

      final response = await http.post(
        Uri.parse('$baseUrl?action=device_register'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(requestBody),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        print('✅ Device registered: ${data['message']}');
        return DeviceRegistrationResponse.fromJson(data);
      } else {
        print('❌ Registration failed: ${response.statusCode}');
        return null;
      }
    } catch (e) {
      print('❌ Error registering device: $e');
      return null;
    }
  }

  /// Get complete device information
  Future<DeviceInfo?> getDeviceInfo(String deviceUuid) async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl?action=device_info&device_uuid=$deviceUuid'),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return DeviceInfo.fromJson(data);
      } else {
        return null;
      }
    } catch (e) {
      print('❌ Error getting device info: $e');
      return null;
    }
  }

  /// Send device heartbeat to update status
  Future<bool> sendHeartbeat(
      String deviceUuid, {
        int? batteryLevel,
        int? signalStrength,
        double? temperature,
        double? cpuUsage,
        double? memoryUsage,
      }) async {
    try {
      final requestBody = {
        'device_uuid': deviceUuid,
      };

      if (batteryLevel != null) requestBody['battery_level'] = batteryLevel.toString();
      if (signalStrength != null) requestBody['signal_strength'] = signalStrength as String;
      if (temperature != null) requestBody['temperature'] = temperature as String;
      if (cpuUsage != null) requestBody['cpu_usage'] = cpuUsage as String;
      if (memoryUsage != null) requestBody['memory_usage'] = memoryUsage as String;

      final response = await http.post(
        Uri.parse('$baseUrl?action=device_heartbeat'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(requestBody),
      );

      return response.statusCode == 200;
    } catch (e) {
      print('❌ Error sending heartbeat: $e');
      return false;
    }
  }

  // ============================================================================
  // DEVICE QUERIES
  // ============================================================================

  /// Get all devices
  Future<List<DeviceInfo>> getAllDevices() async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl?action=device_list'),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true) {
          return (data['devices'] as List)
              .map((device) => DeviceInfo.fromJson(device))
              .toList();
        }
      }
      return [];
    } catch (e) {
      print('❌ Error getting all devices: $e');
      return [];
    }
  }

  /// Get devices by type
  Future<List<DeviceInfo>> getDevicesByType(String deviceType) async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl?action=device_list_by_type&type=$deviceType'),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true) {
          return (data['devices'] as List)
              .map((device) => DeviceInfo.fromJson(device))
              .toList();
        }
      }
      return [];
    } catch (e) {
      print('❌ Error getting devices by type: $e');
      return [];
    }
  }

  /// Get devices that need attention (offline or low battery)
  Future<List<DeviceInfo>> getDevicesNeedingAttention() async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl?action=device_need_attention'),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true) {
          return (data['devices'] as List)
              .map((device) => DeviceInfo.fromJson(device))
              .toList();
        }
      }
      return [];
    } catch (e) {
      print('❌ Error getting devices needing attention: $e');
      return [];
    }
  }

  // ============================================================================
  // DEVICE SETTINGS
  // ============================================================================

  /// Update a device setting
  Future<bool> updateDeviceSetting(
      String deviceUuid,
      String settingKey,
      dynamic settingValue,
      ) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl?action=device_update_setting'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'device_uuid': deviceUuid,
          'setting_key': settingKey,
          'setting_value': settingValue,
        }),
      );

      return response.statusCode == 200;
    } catch (e) {
      print('❌ Error updating device setting: $e');
      return false;
    }
  }

  // ============================================================================
  // DEVICE RELATIONSHIPS
  // ============================================================================

  /// Create a relationship between two devices
  Future<bool> createDeviceRelationship(
      String parentDeviceUuid,
      String childDeviceUuid,
      String relationshipType,
      ) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl?action=device_create_relationship'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'parent_device_uuid': parentDeviceUuid,
          'child_device_uuid': childDeviceUuid,
          'relationship_type': relationshipType,
        }),
      );

      return response.statusCode == 200;
    } catch (e) {
      print('❌ Error creating device relationship: $e');
      return false;
    }
  }
}

// ============================================================================
// DATA MODELS
// ============================================================================

class DeviceExistsResponse {
  final bool exists;
  final int? deviceId;
  final String? deviceName;
  final String? deviceType;
  final String? status;
  final String? lastSeenAt;

  DeviceExistsResponse({
    required this.exists,
    this.deviceId,
    this.deviceName,
    this.deviceType,
    this.status,
    this.lastSeenAt,
  });

  factory DeviceExistsResponse.fromJson(Map<String, dynamic> json) {
    return DeviceExistsResponse(
      exists: json['exists'] ?? false,
      deviceId: json['device_id'],
      deviceName: json['device_name'],
      deviceType: json['device_type'],
      status: json['status'],
      lastSeenAt: json['last_seen_at'],
    );
  }
}

class DeviceRegistrationResponse {
  final bool success;
  final String message;
  final int deviceId;
  final bool isNew;

  DeviceRegistrationResponse({
    required this.success,
    required this.message,
    required this.deviceId,
    required this.isNew,
  });

  factory DeviceRegistrationResponse.fromJson(Map<String, dynamic> json) {
    return DeviceRegistrationResponse(
      success: json['success'] ?? false,
      message: json['message'] ?? '',
      deviceId: json['device_id'] ?? 0,
      isNew: json['is_new'] ?? false,
    );
  }
}

class DeviceInfo {
  final int? id;
  final String deviceUuid;
  final String deviceName;
  final String deviceType;
  final String connectionType;
  final String? macAddress;
  final String? ipAddress;
  final String? bleServiceUuid;
  final String? qrData;
  final String status;
  final int? batteryLevel;
  final int? signalStrength;
  final String? firmwareVersion;
  final String? zoneName;
  final String? physicalLocation;
  final String? manufacturer;
  final String? model;
  final String? serialNumber;
  final Map<String, dynamic>? capabilities;
  final List<String>? tags;
  final DateTime? registeredAt;
  final DateTime? lastSeenAt;
  final String? lastActivityType;
  final bool? isActive;
  final bool? isCritical;
  final bool? notificationEnabled;

  DeviceInfo({
    this.id,
    required this.deviceUuid,
    required this.deviceName,
    required this.deviceType,
    required this.connectionType,
    this.macAddress,
    this.ipAddress,
    this.bleServiceUuid,
    this.qrData,
    required this.status,
    this.batteryLevel,
    this.signalStrength,
    this.firmwareVersion,
    this.zoneName,
    this.physicalLocation,
    this.manufacturer,
    this.model,
    this.serialNumber,
    this.capabilities,
    this.tags,
    this.registeredAt,
    this.lastSeenAt,
    this.lastActivityType,
    this.isActive,
    this.isCritical,
    this.notificationEnabled,
  });

  factory DeviceInfo.fromJson(Map<String, dynamic> json) {
    return DeviceInfo(
      id: json['id'],
      deviceUuid: json['device_uuid'] ?? '',
      deviceName: json['device_name'] ?? '',
      deviceType: json['device_type'] ?? '',
      connectionType: json['connection_type'] ?? '',
      macAddress: json['mac_address'],
      ipAddress: json['ip_address'],
      bleServiceUuid: json['ble_service_uuid'],
      qrData: json['qr_data'],
      status: json['status'] ?? 'offline',
      batteryLevel: json['battery_level'],
      signalStrength: json['signal_strength'],
      firmwareVersion: json['firmware_version'],
      zoneName: json['zone_name'],
      physicalLocation: json['physical_location'],
      manufacturer: json['manufacturer'],
      model: json['model'],
      serialNumber: json['serial_number'],
      capabilities: json['capabilities'] != null
          ? (json['capabilities'] is String
          ? jsonDecode(json['capabilities'])
          : json['capabilities'])
          : null,
      tags: json['tags'] != null
          ? (json['tags'] is String
          ? List<String>.from(jsonDecode(json['tags']))
          : List<String>.from(json['tags']))
          : null,
      registeredAt: json['registered_at'] != null
          ? DateTime.parse(json['registered_at'])
          : null,
      lastSeenAt: json['last_seen_at'] != null
          ? DateTime.parse(json['last_seen_at'])
          : null,
      lastActivityType: json['last_activity_type'],
      isActive: json['is_active'] == 1 || json['is_active'] == true,
      isCritical: json['is_critical'] == 1 || json['is_critical'] == true,
      notificationEnabled: json['notification_enabled'] == 1 ||
          json['notification_enabled'] == true,
    );
  }

  // Helper methods
  bool get isOnline => status == 'online';
  bool get isOffline => status == 'offline';
  bool get hasBattery => batteryLevel != null;
  bool get isLowBattery => batteryLevel != null && batteryLevel! < 20;
  bool get isCriticalBattery => batteryLevel != null && batteryLevel! < 10;

  bool hasCapability(String capability) {
    if (capabilities == null) return false;
    return capabilities![capability] == true;
  }

  String get batteryStatusText {
    if (batteryLevel == null) return 'N/A';
    if (batteryLevel! >= 75) return 'Good';
    if (batteryLevel! >= 50) return 'Fair';
    if (batteryLevel! >= 20) return 'Low';
    return 'Critical';
  }

  String get signalStatusText {
    if (signalStrength == null) return 'N/A';
    if (signalStrength! >= -50) return 'Excellent';
    if (signalStrength! >= -65) return 'Good';
    if (signalStrength! >= -75) return 'Fair';
    return 'Poor';
  }
}
