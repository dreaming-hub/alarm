import 'dart:async';
import 'dart:io';
import 'package:alarm/b_l_e_offline_controller.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import '../api_service.dart';
import 'package:flutter/material.dart';
import 'offline_manager.dart';
import 'package:url_launcher/url_launcher.dart';

enum SystemState {
  disarmed,
  armed,
  stayArmed,
  alarm
}

class Device {
  final int id;
  final String name;
  final String type;
  String status;
  int battery;
  String lastActivity;
  final String zone;
  final bool hasAudio;
  final bool audioEnabled;

  Device({
    required this.id,
    required this.name,
    required this.type,
    required this.status,
    required this.battery,
    required this.lastActivity,
    required this.zone,
    this.hasAudio = false,
    this.audioEnabled = true,
  });

  factory Device.fromJson(Map<String, dynamic> json) {
    return Device(
      id: json['id'],
      name: json['name'],
      type: json['type'],
      status: json['status'],
      battery: json['battery'],
      lastActivity: json['last_activity'],
      zone: json['zone'],
      hasAudio: json['has_audio'] ?? false,
      audioEnabled: json['audio_enabled'] ?? true,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'type': type,
      'status': status,
      'battery': battery,
      'last_activity': lastActivity,
      'zone': zone,
      'has_audio': hasAudio,
      'audio_enabled': audioEnabled,
    };
  }

  String get typeIcon {
    switch (type) {
      case 'door': return '🚪';
      case 'window': return '🪟';
      case 'motion': return '👁️';
      case 'camera': return '📹';
      case 'smoke': return '🔥';
      default: return '📟';
    }
  }
}

class ActivityLog {
  final String timestamp;
  final String event;
  final String device;
  final String user;

  ActivityLog({
    required this.timestamp,
    required this.event,
    required this.device,
    required this.user,
  });

  factory ActivityLog.fromJson(Map<String, dynamic> json) {
    return ActivityLog(
      timestamp: json['timestamp'],
      event: json['event'],
      device: json['device'],
      user: json['user'],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'timestamp': timestamp,
      'event': event,
      'device': device,
      'user': user,
    };
  }
}

class AlarmSystemProvider with ChangeNotifier {
  SystemState _currentState = SystemState.disarmed;
  List<Device> _devices = [];
  List<ActivityLog> _activityLogs = [];
  bool _isLoading = false;
  String? _error;
  late ApiService _apiService;
  final AudioPlayer _audioPlayer = AudioPlayer();
  bool _isAudioEnabled = true;
  double _audioVolume = 0.8;
  bool _isAlarmSounding = false;

  // Emergency contacts
  List<String> _emergencyCallNumbers = [];
  List<String> _emergencySMSNumbers = [];

  List<String> get emergencyCallNumbers => _emergencyCallNumbers;
  List<String> get emergencySMSNumbers => _emergencySMSNumbers;

  // OFFLINE SUPPORT
  late OfflineManager _offlineManager;
  late BLEOfflineController _bleController;
  bool _isOfflineMode = false;
  bool _isSOSMode = false;

  // Getters
  SystemState get currentState => _currentState;
  List<Device> get devices => _devices;
  List<ActivityLog> get activityLogs => _activityLogs;
  bool get isLoading => _isLoading;
  String? get error => _error;
  bool get isAudioEnabled => _isAudioEnabled;
  double get audioVolume => _audioVolume;
  bool get isAlarmSounding => _isAlarmSounding;
  bool get isOfflineMode => _isOfflineMode;
  bool get isSOSMode => _isSOSMode;
  bool get hasPendingSync => _offlineManager.hasPendingActions;
  int get pendingActionsCount => _offlineManager.pendingActionsCount;
  SystemState _lastLoggedState = SystemState.disarmed;  // ✅ TRACK LAST LOGGED STATE
  Timer? _stateChangeDebounce;  // ✅ DEBOUNCE TIMER
  int get audioDevicesCount =>
      _devices.where((device) => device.hasAudio && device.status == 'online').length;

  int get connectedDevicesCount =>
      _devices.where((device) => device.status == 'online').length;

  int get totalDevicesCount => _devices.length;

  String? _currentVoiceRecordingPath;

  String? _currentVoiceRecordingName;

  String? get currentVoiceRecordingPath => _currentVoiceRecordingPath;
  String? get currentVoiceRecordingName => _currentVoiceRecordingName;

  String get stateDisplayName {
    switch (_currentState) {
      case SystemState.disarmed: return 'DISARMED';
      case SystemState.armed: return 'ARMED';
      case SystemState.stayArmed: return 'STAY ARM';
      case SystemState.alarm: return _isSOSMode ? 'SOS ALARM' : 'ALARM';
    }
  }

  Color get stateColor {
    switch (_currentState) {
      case SystemState.disarmed: return Colors.grey;
      case SystemState.armed: return Colors.green;
      case SystemState.stayArmed: return Colors.orange;
      case SystemState.alarm: return _isSOSMode ? Colors.purple : Colors.red;
    }
  }

  // ✅ FIXED: Removed method definitions from inside initialize()
  void initialize(ApiService apiService, {String? deviceUuid}) async {
    _apiService = apiService;

    // Initialize offline manager
    _offlineManager = OfflineManager();
    await _offlineManager.initialize();

    // Initialize BLE controller
    _bleController = BLEOfflineController();

    // Listen to connectivity changes
    _offlineManager.addListener(_onConnectivityChanged);

    // Check if we're in SOS mode
    _isSOSMode = _offlineManager.isSOSMode();

    // Load data (online or offline)
    loadData();

    // ✅ NEW: Load emergency contacts if device UUID provided
    if (deviceUuid != null && deviceUuid.isNotEmpty) {
      try {
        await loadContactNumbers(deviceUuid);
      } catch (e) {
        print('⚠️ Could not load contacts on init: $e');
      }
    }
  }

  void _onConnectivityChanged() {
    final wasOffline = _isOfflineMode;
    _isOfflineMode = !_offlineManager.isOnline;

    if (wasOffline && !_isOfflineMode) {
      print('🌐 Back online - syncing data');
      _offlineManager.syncPendingActions();
      loadData();
    } else if (!wasOffline && _isOfflineMode) {
      print('📵 Gone offline - switching to offline mode');
      _loadOfflineData();
    }

    notifyListeners();
  }

  Future<void> loadData() async {
    _setLoading(true);

    try {
      if (_offlineManager.isOnline) {
        await Future.wait([
          loadDevices(),
          loadSystemState(),
          loadActivityLogs(),
        ]);

        await _saveToOfflineStorage();
        _error = null;
      } else {
        await _loadOfflineData();
      }
    } catch (e) {
      _error = e.toString();
      print('❌ Error loading data: $e');
      await _loadOfflineData();
    } finally {
      _setLoading(false);
    }
  }

  Future<void> _saveToOfflineStorage() async {
    try {
      await _offlineManager.saveSystemState(_stateToString(_currentState));
      await _offlineManager.saveDevices(_devices.map((d) => d.toJson()).toList());
      await _offlineManager.saveActivityLogs(_activityLogs.map((l) => l.toJson()).toList());

      if (_currentVoiceRecordingPath != null && _currentVoiceRecordingName != null) {
        await _offlineManager.saveVoiceRecording(
            _currentVoiceRecordingPath!,
            _currentVoiceRecordingName!
        );
      }

      print('💾 Data saved to offline storage');
    } catch (e) {
      print('❌ Error saving to offline storage: $e');
    }
  }

  Future<void> _loadOfflineData() async {
    try {
      final stateData = _offlineManager.getSystemState();
      if (stateData != null) {
        _updateState(_parseState(stateData['state']));
      }

      final devicesData = _offlineManager.getDevices();
      _devices = devicesData.map((d) => Device.fromJson(d)).toList();

      final logsData = _offlineManager.getActivityLogs();
      _activityLogs = logsData.map((l) => ActivityLog.fromJson(l)).toList();

      final voiceData = _offlineManager.getVoiceRecording();
      if (voiceData != null) {
        _currentVoiceRecordingPath = voiceData['path'];
        _currentVoiceRecordingName = voiceData['name'];
      }

      print('💾 Data loaded from offline storage');
      print('📱 Devices: ${_devices.length}, Logs: ${_activityLogs.length}');

      _isOfflineMode = true;
      notifyListeners();

    } catch (e) {
      print('❌ Error loading offline data: $e');
      final offlineDevices = _apiService.getOfflineDevices();
      _devices = offlineDevices.map((data) => Device.fromJson(data)).toList();
    }
  }

  Future<void> setCurrentVoiceRecording(String recordingPath, String recordingName) async {
    _currentVoiceRecordingPath = recordingPath;
    _currentVoiceRecordingName = recordingName;

    await _offlineManager.saveVoiceRecording(recordingPath, recordingName);

    print('🎵 Current alarm voice: $recordingName');
    notifyListeners();
  }

  Future<void> prepareRecordingForDevice(String deviceUuid) async {
    try {
      if (_currentVoiceRecordingPath == null) {
        print('❌ No recording set');
        return;
      }

      final file = File(_currentVoiceRecordingPath!);
      final fileBytes = await file.readAsBytes();

      print('📤 Sending ${_currentVoiceRecordingName} to device...');

      if (_bleController.isConnected) {
        final success = await _bleController.sendVoiceRecording(fileBytes);
        if (success) {
          print('✅ Voice recording sent via BLE');
          return;
        }
      }

      if (_offlineManager.isOnline) {
        print('📤 Sending via API...');
      } else {
        print('⚠️ Offline - recording queued for sync');
      }

    } catch (e) {
      print('❌ Error preparing recording: $e');
    }
  }

  Future<void> loadDevices() async {
    try {
      print('📡 Loading devices...');
      final devicesData = await _apiService.getDevices();

      _devices = devicesData.map((data) {
        return Device.fromJson(data);
      }).toList();

      print('✅ Loaded ${_devices.length} devices');
      notifyListeners();

    } catch (e) {
      print('❌ Device loading error: $e');
      throw Exception('Failed to load devices: $e');
    }
  }

  Future<void> loadSystemState() async {
    try {
      final stateData = await _apiService.getSystemState();
      _updateState(_parseState(stateData['state']));
    } catch (e) {
      throw Exception('Failed to load system state: $e');
    }
  }

  Future<void> loadActivityLogs() async {
    try {
      final logsData = await _apiService.getActivityLogs();
      _activityLogs = logsData.map((data) => ActivityLog.fromJson(data)).toList();
      notifyListeners();
    } catch (e) {
      throw Exception('Failed to load activity logs: $e');
    }
  }

  /// Load emergency contact numbers from server
  Future<void> loadContactNumbers(String deviceUuid) async {
    try {
      print('📞 Loading contact numbers for: $deviceUuid');

      final response = await _apiService.getContactNumbers(deviceUuid);

      if (response['success'] == true) {
        final contacts = response['contacts'] as List;

        _emergencyCallNumbers.clear();
        _emergencySMSNumbers.clear();

        for (var contact in contacts) {
          if (contact['number_type'] == 'call' && contact['is_active'] == 1) {
            _emergencyCallNumbers.add(contact['phone_number'].toString());
          } else if (contact['number_type'] == 'sms' && contact['is_active'] == 1) {
            _emergencySMSNumbers.add(contact['phone_number'].toString());
          }
        }

        print('✅ Loaded ${_emergencyCallNumbers.length} call numbers');
        print('✅ Loaded ${_emergencySMSNumbers.length} SMS numbers');
        print('📞 Call numbers: $_emergencyCallNumbers');
        print('📱 SMS numbers: $_emergencySMSNumbers');

        notifyListeners();
      }
    } catch (e) {
      print('❌ Error loading contact numbers: $e');
    }
  }

  Future changeSystemState(SystemState newState) async {
    _setLoading(true);
    try {
      if (_offlineManager.isOnline) {
        print('🌐 Online - Updating state on server: ${_stateToString(newState)}');
        await _apiService.updateSystemState(_stateToString(newState));
        await loadActivityLogs();
      } else {
        print('📱 Offline - Queuing state change: ${_stateToString(newState)}');
        await _offlineManager.queueAction({
          'type': 'state_change',
          'state': _stateToString(newState),
        });
        if (_bleController.isConnected) {
          await _bleController.sendAlarmState(_stateToString(newState));
        }
      }

      // ✅ UPDATE STATE FIRST
      _updateState(newState);
      await _handleStateAudio(newState);
      await _offlineManager.saveSystemState(_stateToString(newState));

      // ✅ ADD ACTIVITY LOG ONLY IF STATE ACTUALLY CHANGED (NOT REPEATED)
      if (_lastLoggedState != newState) {
        _lastLoggedState = newState;

        // ✅ CANCEL PREVIOUS DEBOUNCE TIMER
        _stateChangeDebounce?.cancel();

        // ✅ DEBOUNCE: Wait 500ms to group rapid clicks, then log once
        _stateChangeDebounce = Timer(Duration(milliseconds: 500), () {
          _activityLogs.insert(
            0,
            ActivityLog(
              timestamp: DateTime.now().toIso8601String(),
              event: 'System ${_stateToString(newState)}${_offlineManager.isOnline ? '' : ' (Offline)'}',
              device: 'Mobile App',
              user: 'Local User',
            ),
          );
          print('✅ Activity logged: System ${_stateToString(newState)}');
          notifyListeners();
        });
      } else {
        print('⏭️ State not changed, skipping log');
      }

      _error = null;
    } catch (e) {
      _error = e.toString();
      print('❌ Error changing state: $e');
    } finally {
      _setLoading(false);
    }
  }

  /// Trigger SOS alarm (works completely offline)
  Future<void> triggerSOSAlarm() async {
    print('🚨🚨🚨 SOS ALARM TRIGGERED 🚨🚨🚨');

    _isSOSMode = true;
    await _offlineManager.enableSOSMode();

    _updateState(SystemState.alarm);

    await _playAlarmSound();

    // ✅ Call emergency contacts
    await _callEmergencyContacts();

    if (_bleController.isConnected) {
      await _bleController.triggerSOSAlarm();
    }

    await _offlineManager.queueAction({
      'type': 'sos_alarm',
      'triggered': true,
    });

    _activityLogs.insert(0, ActivityLog(
      timestamp: DateTime.now().toIso8601String(),
      event: '🚨 SOS ALARM TRIGGERED',
      device: 'Mobile App',
      user: 'Emergency',
    ));

    notifyListeners();
  }

  /// Call all emergency contacts
  Future<void> _callEmergencyContacts() async {
    if (_emergencyCallNumbers.isEmpty && _emergencySMSNumbers.isEmpty) {
      print('⚠️ No emergency contacts configured');
      return;
    }

    print('📞 Calling emergency contacts...');
    print('📞 Call list: $_emergencyCallNumbers');
    print('📱 SMS list: $_emergencySMSNumbers');

    for (String number in _emergencyCallNumbers) {
      try {
        print('☎️ Calling: $number');
        await _makePhoneCall(number);
        await Future.delayed(Duration(seconds: 2));
      } catch (e) {
        print('❌ Failed to call $number: $e');
      }
    }

    for (String number in _emergencySMSNumbers) {
      try {
        print('📱 Sending SMS to: $number');
        await _sendSMS(number, '🚨 EMERGENCY ALERT: Alarm system triggered!');
        await Future.delayed(Duration(seconds: 1));
      } catch (e) {
        print('❌ Failed to send SMS to $number: $e');
      }
    }
  }

  /// Make phone call
  Future<void> _makePhoneCall(String phoneNumber) async {
    try {
      final cleanNumber = phoneNumber.replaceAll(RegExp(r'[^\d+]'), '');
      final uri = Uri(scheme: 'tel', path: cleanNumber);

      print('📞 Calling: $uri');

      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      } else {
        print('❌ Cannot launch phone call');
      }
    } catch (e) {
      print('❌ Phone call error: $e');
    }
  }

  /// Send SMS
  Future<void> _sendSMS(String phoneNumber, String message) async {
    try {
      final cleanNumber = phoneNumber.replaceAll(RegExp(r'[^\d+]'), '');
      final uri = Uri(
        scheme: 'sms',
        path: cleanNumber,
        queryParameters: {'body': message},
      );

      print('📱 Sending SMS: $uri');

      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      } else {
        print('❌ Cannot launch SMS');
      }
    } catch (e) {
      print('❌ SMS error: $e');
    }
  }

  /// Stop SOS alarm
  Future<void> stopSOSAlarm() async {
    print('✅ SOS Alarm stopped');

    _isSOSMode = false;
    await _offlineManager.disableSOSMode();

    await _stopAlarmSound();

    if (_bleController.isConnected) {
      await _bleController.stopSOSAlarm();
    }

    await _offlineManager.queueAction({
      'type': 'sos_alarm',
      'triggered': false,
    });

    notifyListeners();
  }

  Future<bool> connectToDeviceForOffline(String deviceUuid) async {
    return await _bleController.connectToDevice(deviceUuid);
  }

  Future<void> disconnectBLE() async {
    await _bleController.disconnect();
  }

  Future<void> _handleStateAudio(SystemState state) async {
    if (!_isAudioEnabled) return;

    try {
      switch (state) {
        case SystemState.armed:
          await _playSystemSound('armed');
          print('🔊 System Armed');
          break;
        case SystemState.disarmed:
          await _stopAlarmSound();
          await _playSystemSound('disarmed');
          print('🔊 System Disarmed');
          break;
        case SystemState.stayArmed:
          await _playSystemSound('stay_armed');
          print('🔊 Stay Arm Activated');
          break;
        case SystemState.alarm:
          await _playAlarmSound();
          print('🚨 ALARM! SECURITY BREACH DETECTED!');
          break;
      }
    } catch (e) {
      print('Audio error: $e');
    }
  }

  Future<void> _playSystemSound(String soundType) async {
    try {
      print('🔔 *BEEP* ($soundType)');
    } catch (e) {
      print('System sound error: $e');
    }
  }

  Future<void> _playAlarmSound() async {
    try {
      _isAlarmSounding = true;
      print('🚨 *ALARM SOUND PLAYING* 🚨');

      if (_currentVoiceRecordingPath != null) {
        await _audioPlayer.play(DeviceFileSource(_currentVoiceRecordingPath!));
        await _audioPlayer.setReleaseMode(ReleaseMode.loop);
      }

      notifyListeners();
    } catch (e) {
      print('Alarm sound error: $e');
    }
  }

  Future<void> _stopAlarmSound() async {
    try {
      _isAlarmSounding = false;
      await _audioPlayer.stop();
      print('🔇 Alarm sound stopped');
      notifyListeners();
    } catch (e) {
      print('Stop alarm error: $e');
    }
  }

  void setAudioEnabled(bool enabled) {
    _isAudioEnabled = enabled;
    if (!enabled) {
      _stopAlarmSound();
    }
    print('🔊 Audio ${enabled ? 'enabled' : 'disabled'}');
    notifyListeners();
  }

  void setAudioVolume(double volume) {
    _audioVolume = volume.clamp(0.0, 1.0);
    try {
      _audioPlayer.setVolume(_audioVolume);
    } catch (e) {
      print('Volume error: $e');
    }
    print('🔊 Volume set to: ${(_audioVolume * 100).round()}%');
    notifyListeners();
  }

  Future<void> refreshDevices() async {
    try {
      await loadDevices();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
    }
  }

  Future<void> refreshDevicesManually() async {
    print('🔄 Manual device refresh requested');
    _setLoading(true);
    try {
      await loadDevices();
      _error = null;
      print('✅ Manual refresh successful');
    } catch (e) {
      _error = e.toString();
      print('❌ Manual refresh failed: $e');
    } finally {
      _setLoading(false);
    }
  }

  bool get isOnline => _offlineManager.isOnline && _error == null;

  void _updateState(SystemState newState) {
    _currentState = newState;
    notifyListeners();
  }

  void _setLoading(bool loading) {
    _isLoading = loading;
    notifyListeners();
  }

  SystemState _parseState(String state) {
    switch (state.toLowerCase()) {
      case 'armed': return SystemState.armed;
      case 'stay_arm': return SystemState.stayArmed;
      case 'alarm': return SystemState.alarm;
      default: return SystemState.disarmed;
    }
  }

  String _stateToString(SystemState state) {
    switch (state) {
      case SystemState.armed: return 'armed';
      case SystemState.stayArmed: return 'stay_arm';
      case SystemState.alarm: return 'alarm';
      default: return 'disarmed';
    }
  }

  @override
  void dispose() {
    _stateChangeDebounce?.cancel();
    _audioPlayer.dispose();
    _bleController.disconnect();
    _offlineManager.removeListener(_onConnectivityChanged);
    super.dispose();
  }
}