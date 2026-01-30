import 'package:alarm/schedule_management_screen.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'api_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({Key? key}) : super(key: key);

  @override
  _SettingsScreenState createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late SharedPreferences _prefs;
  late ApiService _apiService;
  String _deviceUuid = '';
  bool _isLoading = true;
  bool _isSyncing = false;

  // Settings values
  int _exitDelay = 70;
  int _entryDelay = 60;
  int _alarmDuration = 5;
  bool _alarmSound = true;
  bool _sensorLowBatteryAlarm = true;
  bool _alarmNotification = true;
  bool _countdownWithTickTone = true;
  bool _alarmCall = true;
  bool _alarmSMS = true;
  int _unansweredPhoneRedialTimes = 2;
  List<String> _alarmCallNumbers = [];
  List<String> _alarmSMSNumbers = [];
  String _hubLanguage = 'English';
  String _virtualPassword = '';

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    _prefs = await SharedPreferences.getInstance();
    _apiService = Provider.of<ApiService>(context, listen: false);

    // Get device UUID
    final info = await DeviceInfoPlugin().androidInfo;
    _deviceUuid = info.id;

    // Load settings from server first, then fallback to local
    await _loadSettingsFromServer();
  }

  Future<void> _loadSettingsFromServer() async {
    setState(() => _isLoading = true);

    try {
      // Try to load from server
      final serverSettings = await _apiService.getSettings(_deviceUuid);

      setState(() {
        _exitDelay = serverSettings['exit_delay'] ?? 70;
        _entryDelay = serverSettings['entry_delay'] ?? 60;
        _alarmDuration = serverSettings['alarm_duration'] ?? 5;
        _alarmSound = serverSettings['alarm_sound'] == 1 || serverSettings['alarm_sound'] == true;
        _sensorLowBatteryAlarm = serverSettings['sensor_low_battery_alarm'] == 1 || serverSettings['sensor_low_battery_alarm'] == true;
        _alarmNotification = serverSettings['alarm_notification'] == 1 || serverSettings['alarm_notification'] == true;
        _countdownWithTickTone = serverSettings['countdown_with_tick_tone'] == 1 || serverSettings['countdown_with_tick_tone'] == true;
        _alarmCall = serverSettings['alarm_call'] == 1 || serverSettings['alarm_call'] == true;
        _alarmSMS = serverSettings['alarm_sms'] == 1 || serverSettings['alarm_sms'] == true;
        _unansweredPhoneRedialTimes = serverSettings['unanswered_phone_redial_times'] ?? 2;
        _alarmCallNumbers = List<String>.from(serverSettings['alarm_call_numbers'] ?? []);
        _alarmSMSNumbers = List<String>.from(serverSettings['alarm_sms_numbers'] ?? []);
        _hubLanguage = serverSettings['hub_language'] ?? 'English';
        _virtualPassword = serverSettings['virtual_password'] ?? '';
      });

      // Save to local storage as backup
      await _saveToLocalStorage();

      print('✅ Settings loaded from server');

    } catch (e) {
      print('⚠️ Failed to load from server, using local storage: $e');
      // Fallback to local storage
      await _loadFromLocalStorage();
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _loadFromLocalStorage() async {
    setState(() {
      _exitDelay = _prefs.getInt('exit_delay') ?? 70;
      _entryDelay = _prefs.getInt('entry_delay') ?? 60;
      _alarmDuration = _prefs.getInt('alarm_duration') ?? 5;
      _alarmSound = _prefs.getBool('alarm_sound') ?? true;
      _sensorLowBatteryAlarm = _prefs.getBool('sensor_low_battery_alarm') ?? true;
      _alarmNotification = _prefs.getBool('alarm_notification') ?? true;
      _countdownWithTickTone = _prefs.getBool('countdown_tick_tone') ?? true;
      _alarmCall = _prefs.getBool('alarm_call') ?? true;
      _alarmSMS = _prefs.getBool('alarm_sms') ?? true;
      _unansweredPhoneRedialTimes = _prefs.getInt('unanswered_redial') ?? 2;
      _alarmCallNumbers = _prefs.getStringList('alarm_call_numbers') ?? [];
      _alarmSMSNumbers = _prefs.getStringList('alarm_sms_numbers') ?? [];
      _hubLanguage = _prefs.getString('hub_language') ?? 'English';
      _virtualPassword = _prefs.getString('virtual_password') ?? '';
    });
  }

  Future<void> _saveToLocalStorage() async {
    await _prefs.setInt('exit_delay', _exitDelay);
    await _prefs.setInt('entry_delay', _entryDelay);
    await _prefs.setInt('alarm_duration', _alarmDuration);
    await _prefs.setBool('alarm_sound', _alarmSound);
    await _prefs.setBool('sensor_low_battery_alarm', _sensorLowBatteryAlarm);
    await _prefs.setBool('alarm_notification', _alarmNotification);
    await _prefs.setBool('countdown_tick_tone', _countdownWithTickTone);
    await _prefs.setBool('alarm_call', _alarmCall);
    await _prefs.setBool('alarm_sms', _alarmSMS);
    await _prefs.setInt('unanswered_redial', _unansweredPhoneRedialTimes);
    await _prefs.setStringList('alarm_call_numbers', _alarmCallNumbers);
    await _prefs.setStringList('alarm_sms_numbers', _alarmSMSNumbers);
    await _prefs.setString('hub_language', _hubLanguage);
    await _prefs.setString('virtual_password', _virtualPassword);
  }

  Future<void> _saveSettings() async {
    setState(() => _isSyncing = true);

    try {
      // Save to local storage first
      await _saveToLocalStorage();

      // Prepare settings data
      final settingsData = {
        'exit_delay': _exitDelay,
        'entry_delay': _entryDelay,
        'alarm_duration': _alarmDuration,
        'alarm_sound': _alarmSound,
        'sensor_low_battery_alarm': _sensorLowBatteryAlarm,
        'alarm_notification': _alarmNotification,
        'countdown_with_tick_tone': _countdownWithTickTone,
        'alarm_call': _alarmCall,
        'alarm_sms': _alarmSMS,
        'unanswered_phone_redial_times': _unansweredPhoneRedialTimes,
        'alarm_call_numbers': _alarmCallNumbers,
        'alarm_sms_numbers': _alarmSMSNumbers,
        'hub_language': _hubLanguage,
        'virtual_password': _virtualPassword,
        'device_uuid': _deviceUuid,
      };

      print('💾 Saving with device context: device_uuid=$_deviceUuid');

      // Save to server
      await _apiService.saveSettings(
        deviceUuid: _deviceUuid,
        settings: settingsData,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ Settings saved and synced to server'),
            backgroundColor: Colors.green,
          ),
        );
      }

    } catch (e) {
      print('❌ Error saving settings: $e');
      if (mounted) {
        // Check for foreign key constraint error
        if (e.toString().contains('1452') || e.toString().contains('foreign key')) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('⚠️ Contact number sync failed. Please try again or check internet connection.'),
              backgroundColor: Colors.red,
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('⚠️ Saved locally only. Sync failed: $e'),
              backgroundColor: Colors.orange,
            ),
          );
        }
      }
    } finally {
      setState(() => _isSyncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Settings')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Setting'),
        centerTitle: true,
        actions: [
          // Sync indicator
          if (_isSyncing)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.sync),
            tooltip: 'Sync settings',
            onPressed: _isSyncing ? null : _loadSettingsFromServer,
          ),
          IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
      body: ListView(
        children: [
          // Server sync status
          Container(
            margin: const EdgeInsets.all(8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.blue.withOpacity(0.1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.blue),
            ),
            child: Row(
              children: [
                Icon(Icons.cloud_done, color: Colors.blue, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Settings synced with server',
                    style: TextStyle(color: Colors.blue, fontSize: 12),
                  ),
                ),
                Text(
                  'Device: ${_deviceUuid.substring(0, 8)}...',
                  style: TextStyle(color: Colors.blue.withOpacity(0.7), fontSize: 10),
                ),
              ],
            ),
          ),

          // Timer Section
          _buildSectionDivider(),

          _buildNavigationTile(
            'Exit delay',
            '$_exitDelay s',
                () => _showDelayPicker(
              'Exit delay',
              _exitDelay,
                  (value) {
                setState(() => _exitDelay = value);
                _saveSettings();
              },
            ),
          ),
          _buildNavigationTile(
            'Schedule',
            _getScheduleSubtitle(),
                () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ScheduleManagementScreen(),
                ),
              );

            },
          ),

          // Alarm Section
          _buildSectionHeader('Alarm'),

          _buildSwitchTile(
            'Alarm sound',
            _alarmSound,
                (value) {
              setState(() => _alarmSound = value);
              _saveSettings();
            },
          ),

          _buildNavigationTile(
            'Alarm duration',
            '$_alarmDuration min',
                () => _showDurationPicker(
              'Alarm duration',
              _alarmDuration,
                  (value) {
                setState(() => _alarmDuration = value);
                _saveSettings();
              },
            ),
          ),

          _buildSwitchTile(
            'Sensor low battery alarm',
            _sensorLowBatteryAlarm,
                (value) {
              setState(() => _sensorLowBatteryAlarm = value);
              _saveSettings();
            },
          ),

          _buildSwitchTile(
            'Alarm notification',
            _alarmNotification,
                (value) {
              setState(() => _alarmNotification = value);
              _saveSettings();
            },
          ),

          _buildNavigationTile(
            'Entry delay',
            '$_entryDelay s',
                () => _showDelayPicker(
              'Entry delay',
              _entryDelay,
                  (value) {
                setState(() => _entryDelay = value);
                _saveSettings();
              },
            ),
          ),

          _buildSwitchTile(
            'Countdown with tick tone',
            _countdownWithTickTone,
                (value) {
              setState(() => _countdownWithTickTone = value);
              _saveSettings();
            },
          ),

          // Contact Section
          _buildSectionHeader('Contact'),

          _buildNavigationTile(
            'Alarm call numbers',
            _alarmCallNumbers.isEmpty
                ? 'Add numbers'
                : '${_alarmCallNumbers.length} number${_alarmCallNumbers.length > 1 ? 's' : ''}',
                () => _showPhoneNumbersManager('Alarm Call Numbers', _alarmCallNumbers, (numbers) {
              setState(() => _alarmCallNumbers = numbers);
              _saveSettings();
            }),
          ),

          _buildNavigationTile(
            'Alarm SMS numbers',
            _alarmSMSNumbers.isEmpty
                ? 'Add numbers'
                : '${_alarmSMSNumbers.length} number${_alarmSMSNumbers.length > 1 ? 's' : ''}',
                () => _showPhoneNumbersManager('Alarm SMS Numbers', _alarmSMSNumbers, (numbers) {
              setState(() => _alarmSMSNumbers = numbers);
              _saveSettings();
            }),
          ),

          _buildSwitchTile(
            'Alarm call',
            _alarmCall,
                (value) {
              setState(() => _alarmCall = value);
              _saveSettings();
            },
          ),

          _buildSwitchTile(
            'Alarm SMS',
            _alarmSMS,
                (value) {
              setState(() => _alarmSMS = value);
              _saveSettings();
            },
          ),

          _buildNavigationTile(
            'Unanswered phone redial times',
            '$_unansweredPhoneRedialTimes',
                () => _showRedialTimesPicker(),
          ),

          // Others Section
          _buildSectionHeader('Others'),

          _buildNavigationTile(
            'Factory reset',
            '',
                () => _showFactoryResetDialog(),
          ),

          _buildNavigationTile(
            'Hub language',
            _hubLanguage,
                () => _showLanguagePicker(),
          ),

          _buildNavigationTile(
            'Virtual password',
            _virtualPassword.isEmpty ? '' : '••••••',
                () => _showPasswordDialog(),
          ),

          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _buildSectionDivider() {
    return Container(height: 10, color: Colors.grey[900]);
  }

  Widget _buildSectionHeader(String title) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: Colors.grey[900],
      child: Text(title, style: TextStyle(color: Colors.grey[600], fontSize: 13)),
    );
  }

  Widget _buildNavigationTile(String title, String trailing, VoidCallback onTap) {
    return ListTile(
      title: Text(title, style: const TextStyle(fontSize: 16)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailing.isNotEmpty)
            Text(trailing, style: TextStyle(color: Colors.grey[500], fontSize: 15)),
          const SizedBox(width: 8),
          Icon(Icons.chevron_right, color: Colors.grey[600]),
        ],
      ),
      onTap: onTap,
    );
  }

  Widget _buildSwitchTile(String title, bool value, ValueChanged<bool> onChanged) {
    return SwitchListTile(
      title: Text(title, style: const TextStyle(fontSize: 16)),
      value: value,
      onChanged: onChanged,
      activeColor: Colors.green,
    );
  }

  void _showPhoneNumbersManager(String title, List<String> currentNumbers, ValueChanged<List<String>> onChanged) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final isCallType = title.contains('Call');

            return Container(
              padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.grey[900],
                      borderRadius: BorderRadius.only(
                        topLeft: Radius.circular(16),
                        topRight: Radius.circular(16),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                        IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
                      ],
                    ),
                  ),
                  Container(
                    constraints: BoxConstraints(maxHeight: 300),
                    child: currentNumbers.isEmpty
                        ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32.0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.phone_disabled, size: 48, color: Colors.grey[600]),
                            SizedBox(height: 16),
                            Text('No numbers added yet', style: TextStyle(color: Colors.grey[600])),
                          ],
                        ),
                      ),
                    )
                        : ListView.builder(
                      shrinkWrap: true,
                      itemCount: currentNumbers.length,
                      itemBuilder: (context, index) {
                        return ListTile(
                          leading: CircleAvatar(backgroundColor: Colors.blue, child: Text('${index + 1}')),
                          title: Text(currentNumbers[index], style: const TextStyle(fontSize: 16)),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete, color: Colors.red),
                            onPressed: () async {
                              final numberToDelete = currentNumbers[index];
                              setModalState(() => currentNumbers.removeAt(index));
                              onChanged(currentNumbers);

                              // Delete from server with device context
                              try {
                                print('🗑️ Deleting contact: $numberToDelete for device: $_deviceUuid');
                                await _apiService.deleteContactNumber(
                                  deviceUuid: _deviceUuid,
                                  phoneNumber: numberToDelete,
                                );
                                print('✅ Contact deleted from server');
                              } catch (e) {
                                print('⚠️ Error deleting on server: $e');
                              }
                            },
                          ),
                        );
                      },
                    ),
                  ),
                  Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      children: [
                        if (currentNumbers.length >= 6)
                          Container(
                            padding: EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.orange.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.info, color: Colors.orange, size: 20),
                                SizedBox(width: 8),
                                Expanded(child: Text('Maximum 6 numbers allowed', style: TextStyle(color: Colors.orange))),
                              ],
                            ),
                          ),
                        SizedBox(height: 12),
                        ElevatedButton.icon(
                          onPressed: currentNumbers.length >= 6
                              ? null
                              : () {
                            Navigator.pop(context);
                            _showAddPhoneNumberDialog(title, currentNumbers, isCallType, (newNumber) async {
                              if (newNumber.isNotEmpty && !currentNumbers.contains(newNumber)) {
                                // ✅ Add number with device context
                                try {
                                  setState(() => _isSyncing = true);

                                  final numberType = isCallType ? 'call' : 'sms';
                                  print('📱 Adding $numberType contact: $newNumber for device: $_deviceUuid');

                                  final result = await _apiService.addContactNumber(
                                    deviceUuid: _deviceUuid,
                                    phoneNumber: newNumber,
                                    numberType: numberType,
                                    contactName: '',
                                  );

                                  if (result['success'] == true) {
                                    print('✅ Contact added successfully');
                                    currentNumbers.add(newNumber);
                                    onChanged(currentNumbers);

                                    Future.delayed(Duration(milliseconds: 300), () {
                                      if (mounted) {
                                        _showPhoneNumbersManager(title, currentNumbers, onChanged);
                                      }
                                    });

                                    if (mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text('✅ Contact added: $newNumber'),
                                          backgroundColor: Colors.green,
                                        ),
                                      );
                                    }
                                  }
                                } catch (e) {
                                  print('❌ Error adding contact: $e');

                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('❌ Error adding contact: $e'),
                                        backgroundColor: Colors.red,
                                      ),
                                    );
                                  }
                                } finally {
                                  setState(() => _isSyncing = false);
                                }
                              }
                            });
                          },
                          icon: const Icon(Icons.add),
                          label: Text('Add Number (${currentNumbers.length}/6)'),
                          style: ElevatedButton.styleFrom(
                            minimumSize: Size(double.infinity, 50),
                            backgroundColor: Colors.blue,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showAddPhoneNumberDialog(String title, List<String> currentNumbers, bool isCallType, ValueChanged<String> onAdd) {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text('Add ${isCallType ? 'Call' : 'SMS'} Number'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  hintText: 'Enter phone number',
                  prefixIcon: Icon(Icons.phone),
                  helperText: 'e.g., +1234567890 or 1234567890',
                ),
                autofocus: true,
              ),
              SizedBox(height: 12),
              if (currentNumbers.isNotEmpty)
                Container(
                  padding: EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.blue.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Current numbers:', style: TextStyle(fontSize: 12, color: Colors.grey[600])),
                      SizedBox(height: 4),
                      ...currentNumbers.map((num) => Text('• $num', style: TextStyle(fontSize: 12, color: Colors.blue))).toList(),
                    ],
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final number = controller.text.trim();
                if (number.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please enter a phone number'), backgroundColor: Colors.orange),
                  );
                  return;
                }
                if (currentNumbers.contains(number)) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('This number is already added'), backgroundColor: Colors.orange),
                  );
                  return;
                }
                Navigator.pop(context);
                onAdd(number);
              },
              child: const Text('Add'),
            ),
          ],
        );
      },
    );
  }

  void _showDelayPicker(String title, int currentValue, ValueChanged<int> onChanged) {
    showModalBottomSheet(
      context: context,
      builder: (context) {
        return Container(
          height: 250,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: 13,
                  itemBuilder: (context, index) {
                    final value = (index + 1) * 10;
                    return ListTile(
                      title: Text('$value s'),
                      trailing: value == currentValue ? const Icon(Icons.check, color: Colors.green) : null,
                      onTap: () {
                        onChanged(value);
                        Navigator.pop(context);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showDurationPicker(String title, int currentValue, ValueChanged<int> onChanged) {
    showModalBottomSheet(
      context: context,
      builder: (context) {
        return Container(
          height: 250,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: 10,
                  itemBuilder: (context, index) {
                    final value = index + 1;
                    return ListTile(
                      title: Text('$value min'),
                      trailing: value == currentValue ? const Icon(Icons.check, color: Colors.green) : null,
                      onTap: () {
                        onChanged(value);
                        Navigator.pop(context);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showRedialTimesPicker() {
    showModalBottomSheet(
      context: context,
      builder: (context) {
        return Container(
          height: 250,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(16.0),
                child: Text('Unanswered phone redial times', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: 5,
                  itemBuilder: (context, index) {
                    return ListTile(
                      title: Text('$index'),
                      trailing: index == _unansweredPhoneRedialTimes ? const Icon(Icons.check, color: Colors.green) : null,
                      onTap: () {
                        setState(() => _unansweredPhoneRedialTimes = index);
                        _saveSettings();
                        Navigator.pop(context);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showLanguagePicker() {
    final languages = ['English', 'Spanish', 'French', 'German', 'Chinese'];
    showModalBottomSheet(
      context: context,
      builder: (context) {
        return Container(
          height: 300,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(16.0),
                child: Text('Hub language', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: languages.length,
                  itemBuilder: (context, index) {
                    final lang = languages[index];
                    return ListTile(
                      title: Text(lang),
                      trailing: lang == _hubLanguage ? const Icon(Icons.check, color: Colors.green) : null,
                      onTap: () {
                        setState(() => _hubLanguage = lang);
                        _saveSettings();
                        Navigator.pop(context);
                      },
                    );
                  },
                ),
              ),

            ],
          ),
        );
      },
    );
  }

  void _showPasswordDialog() {
    final controller = TextEditingController(text: _virtualPassword);
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Virtual password'),
          content: TextField(
            controller: controller,
            obscureText: true,
            keyboardType: TextInputType.number,
            maxLength: 6,
            decoration: const InputDecoration(hintText: 'Enter 6-digit password', prefixIcon: Icon(Icons.lock)),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                if (controller.text.length == 6) {
                  setState(() => _virtualPassword = controller.text);
                  _saveSettings();
                  Navigator.pop(context);
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Password must be 6 digits'), backgroundColor: Colors.red),
                  );
                }
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  void _showFactoryResetDialog() {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Factory Reset'),
          content: const Text('This will reset all settings to default values. Are you sure?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                await _prefs.clear();
                setState(() {
                  _exitDelay = 70;
                  _entryDelay = 60;
                  _alarmDuration = 5;
                  _alarmSound = true;
                  _sensorLowBatteryAlarm = true;
                  _alarmNotification = true;
                  _countdownWithTickTone = true;
                  _alarmCall = true;
                  _alarmSMS = true;
                  _unansweredPhoneRedialTimes = 2;
                  _alarmCallNumbers = [];
                  _alarmSMSNumbers = [];
                  _hubLanguage = 'English';
                  _virtualPassword = '';
                });
                await _saveSettings();
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Settings reset to defaults'), backgroundColor: Colors.green),
                );
              },
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              child: const Text('Reset'),
            ),
          ],
        );
      },
    );
  }
}
