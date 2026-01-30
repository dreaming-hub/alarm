import 'dart:io';
import 'dart:typed_data';
import 'package:alarm/alarm_system.dart';
import 'package:alarm/api_service.dart';
import 'package:alarm/control_button.dart';
import 'package:alarm/device_list.dart';
import 'package:alarm/settings_screen.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:http_parser/http_parser.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:intl/intl.dart';
import 'qr_scan_screen.dart';
import 'package:http/http.dart' as http;
class HomeScreen extends StatefulWidget {
  @override
  _HomeScreenState createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  late AnimationController _alarmAnimationController;
  late Animation<double> _alarmAnimation;
   ApiService? apiService;
  final Record _recorder = Record();
  bool _isRecording = false;
  String? _recordingPath;
  List<Map<String, dynamic>> _voiceRecordings = [];
  List<dynamic> connectedDevices = [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    apiService = Provider.of<ApiService>(context, listen: false);
  }

  @override
  void initState() {
    super.initState();
    _alarmAnimationController = AnimationController(
      duration: Duration(milliseconds: 500),
      vsync: this,
    );
    _alarmAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _alarmAnimationController, curve: Curves.easeInOut),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (apiService != null) {
        final alarmSystem = Provider.of<AlarmSystemProvider>(context, listen: false);

        // ✅ Get device UUID first
        final info = await DeviceInfoPlugin().androidInfo;
        final deviceUuid = info.id;

        // ✅ Initialize with device UUID so contacts are loaded
        alarmSystem.initialize(apiService!, deviceUuid: deviceUuid);

        registerCurrentDevice();
        fetchConnectedDevices();
        _loadVoiceRecordings();
        _autoFetchAndPrepareLatestRecording();
      }
    });
  }
  Future<void> _autoFetchAndPrepareLatestRecording() async {
    if (apiService == null) return;
    try {
      print('🎤 Fetching latest voice recording...');
      final latestRecording = await apiService!.getLatestVoiceRecording();

      if (latestRecording != null) {
        print('✅ Found recording: ${latestRecording['name']}');

        // Check if voice_data exists (new format)
        if (latestRecording['voice_data'] != null) {
          print('📥 Voice data (C array) available');
          // Optionally save as .h file
          // final voiceData = latestRecording['voice_data'] as String;
          // Save voiceData to file if needed
        }
        // Fallback to old file_url format
        else if (latestRecording['file_url'] != null) {
          final fileUrl = latestRecording['file_url'] as String;
          final localPath = await apiService!.downloadVoiceFile(fileUrl);
          print('📥 Local path: $localPath');
        }

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Latest voice recording ready: ${latestRecording['name']}')),
          );
        }
      } else {
        print('⚠️ No voice recordings found');
      }
    } catch (e) {
      print('❌ Error fetching latest recording: $e');
    }
  }

  Future<void> registerCurrentDevice() async {
    if (apiService == null) return;
    final info = await DeviceInfoPlugin().androidInfo;
    final deviceUuid = info.id;
    try {
      await apiService!.registerMobileDevice(deviceUuid, 'My Device', '{}');
    } catch (e) {
      print('Device registration failed: $e');
    }
  }

  Future<void> fetchConnectedDevices() async {
    if (apiService == null) return;
    try {
      final devices = await apiService!.getMobileDevices();
      setState(() => connectedDevices = devices);
    } catch (e) {
      print('Failed to fetch devices: $e');
    }
  }

  Future<void> _requestPermissions() async {
    await [Permission.microphone, Permission.storage].request();
  }

  Future<void> _startRecording() async {
    await _requestPermissions();

    final dir = await getTemporaryDirectory();
    _recordingPath = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.wav';

    try {
      await _recorder.start(
        path: _recordingPath!,
        encoder: AudioEncoder.wav,
        bitRate: 64000,           // 8-bit unsigned = 8000 Hz * 8 bits = 64 kbps
        samplingRate: 8000,       // MUST be 8000 Hz
        numChannels: 1,           // MUST be mono
      );

      setState(() {
        _isRecording = true;
      });

      print('✅ Recording started at $_recordingPath');
    } catch (e) {
      print('❌ Recording error: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Recording failed: $e')),
      );
    }
  }


  Future<void> _stopRecording() async {
    await _recorder.stop();
    setState(() => _isRecording = false);
    if (_recordingPath != null) {
      await _showSaveDialog();
    }
  }

  Future<void> _showSaveDialog() async {
    String name = '';
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Save Voice Recording'),
        content: TextField(
          decoration: InputDecoration(labelText: 'Name'),
          onChanged: (val) => name = val,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              if (name.isNotEmpty) {
                Navigator.pop(ctx);
                await convertAndSave(name);
              }
            },
            child: Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> convertAndSave(String name) async {
    try {
      if (_recordingPath == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('❌ No recording found')),
        );
        return;
      }

      print('\n📝 Starting voice recording save process...');
      print('🎤 Recording name: $name');

      // Step 1: Read original recorded file
      final recordedFile = File(_recordingPath!);
      final fileBytes = await recordedFile.readAsBytes();
      print('📥 Original file size: ${fileBytes.length} bytes');

      // Step 2: Convert 16-bit to 8-bit unsigned
      print('\n🔄 Converting 16-bit to 8-bit unsigned PCM...');
      final convertedBytes = convertTo8BitUnsigned(fileBytes);
      print('✅ PCM data converted: ${convertedBytes.length} bytes');

      // Step 3: Create proper WAV file with correct header
      print('\n🔨 Creating WAV file with proper header...');
      final wavFile = createWavFile(convertedBytes);
      print('✅ WAV file created: ${wavFile.length} bytes');

      // Step 4: Verify the WAV file
      print('\n📋 Verifying WAV file integrity...');
      verifyWavFile(wavFile);

      // Step 5: Save to temporary file
      final tempDir = await getTemporaryDirectory();
      final outputPath = '${tempDir.path}/alarm_voice_${DateTime.now().millisecondsSinceEpoch}.wav';
      final outputFile = File(outputPath);
      await outputFile.writeAsBytes(wavFile);
      print('\n💾 Saved to: $outputPath');

      final savedFileSize = await outputFile.length();
      print('✓ File size verified: $savedFileSize bytes');

      // Step 6: Upload to server
      print('\n📤 Uploading to server...');
      final uploadResult = await apiService!.uploadVoiceRecording(
        name: name,
        filePath: outputPath,
        sampleRate: 8000,
      );

      print('✅ Upload result: $uploadResult');

      // Step 7: Success notification
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ Voice recording saved: $name'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 3),
          ),
        );
      }

      // Step 8: Reload list
      await _loadVoiceRecordings();

      // Step 9: Cleanup
      try {
        await recordedFile.delete();
        await outputFile.delete();
        print('🧹 Temporary files cleaned');
      } catch (e) {
        print('⚠️ Cleanup warning (non-critical): $e');
      }

      // Step 10: Reset state
      setState(() {
        _recordingPath = null;
        _isRecording = false;
      });

      print('✅ Voice recording process completed!\n');

    } catch (e) {
      print('❌ ERROR: $e\n');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('❌ Error: $e'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 5),
          ),
        );
      }
    }
  }

// Convert 16-bit signed PCM to 8-bit unsigned PCM
  Uint8List convertTo8BitUnsigned(Uint8List wavData) {
    print('🔍 Input WAV file size: ${wavData.length} bytes');

    // Parse WAV header to find PCM data
    const int headerSize = 44;

    if (wavData.length < headerSize) {
      throw Exception('Invalid WAV file: too small');
    }

    // Verify RIFF/WAVE header
    String riff = String.fromCharCodes(wavData.sublist(0, 4));
    String wave = String.fromCharCodes(wavData.sublist(8, 12));

    if (riff != 'RIFF' || wave != 'WAVE') {
      throw Exception('Invalid RIFF/WAVE header');
    }

    print('✅ Valid RIFF/WAVE header detected');

    // Find fmt chunk to verify format
    int fmtOffset = 12;
    String fmtId = String.fromCharCodes(wavData.sublist(fmtOffset, fmtOffset + 4));

    if (fmtId != 'fmt ') {
      throw Exception('fmt chunk not found at expected location');
    }

    // Read format info (16-bit values, little-endian)
    int audioFormat = wavData[fmtOffset + 8] | (wavData[fmtOffset + 9] << 8);
    int channels = wavData[fmtOffset + 10] | (wavData[fmtOffset + 11] << 8);
    int sampleRate = wavData[fmtOffset + 12] |
    (wavData[fmtOffset + 13] << 8) |
    (wavData[fmtOffset + 14] << 16) |
    (wavData[fmtOffset + 15] << 24);
    int bitDepth = wavData[fmtOffset + 22] | (wavData[fmtOffset + 23] << 8);

    print('📋 Input format:');
    print('   Audio Format: $audioFormat (1=PCM)');
    print('   Channels: $channels');
    print('   Sample Rate: $sampleRate Hz');
    print('   Bit Depth: $bitDepth bits');

    if (audioFormat != 1) throw Exception('Only PCM format supported');

    // Find data chunk
    int dataOffset = fmtOffset + 8 + (wavData[fmtOffset + 4] | (wavData[fmtOffset + 5] << 8));

    String dataId = String.fromCharCodes(wavData.sublist(dataOffset, dataOffset + 4));
    if (dataId != 'data') {
      throw Exception('data chunk not found');
    }

    int dataSize = wavData[dataOffset + 4] |
    (wavData[dataOffset + 5] << 8) |
    (wavData[dataOffset + 6] << 16) |
    (wavData[dataOffset + 7] << 24);

    print('📦 PCM Data: $dataSize bytes');

    int pcmStart = dataOffset + 8;
    int pcmEnd = pcmStart + dataSize;

    if (pcmEnd > wavData.length) {
      throw Exception('PCM data size exceeds file size');
    }

    // Convert from 16-bit signed to 8-bit unsigned
    int numSamples = dataSize ~/ 2;
    Uint8List converted = Uint8List(numSamples);

    for (int i = 0; i < numSamples; i++) {
      // Read 16-bit signed sample (little-endian)
      int idx = pcmStart + (i * 2);
      int sample16 = wavData[idx] | (wavData[idx + 1] << 8);

      // Convert signed to unsigned (two's complement)
      if (sample16 > 32767) {
        sample16 -= 65536;
      }

      // Scale 16-bit (-32768 to 32767) to 8-bit (0 to 255)
      // Formula: (16bit_sample / 256) + 128
      int sample8 = ((sample16 >> 8) + 128).clamp(0, 255);
      converted[i] = sample8;
    }

    print('✅ Converted ${numSamples} samples (16-bit to 8-bit)');

    return converted;
  }

  /// Create a proper 8-bit unsigned PCM WAV file
  Uint8List createWavFile(Uint8List pcmData) {
    print('🔨 Creating WAV file...');
    print('   PCM data size: ${pcmData.length} bytes');

    const int sampleRate = 8000;
    const int channels = 1;
    const int bitDepth = 8;
    const int audioFormat = 1; // PCM

    int byteRate = sampleRate * channels * (bitDepth ~/ 8);
    int blockAlign = channels * (bitDepth ~/ 8);
    int fileSize = 36 + pcmData.length;

    print('📊 WAV Parameters:');
    print('   Sample Rate: $sampleRate Hz');
    print('   Channels: $channels (mono)');
    print('   Bit Depth: $bitDepth bits');
    print('   Byte Rate: $byteRate bytes/sec');
    print('   Block Align: $blockAlign bytes');
    print('   File Size: $fileSize bytes');

    // Create ByteData for header (44 bytes)
    ByteData header = ByteData(44);
    int offset = 0;

    // RIFF chunk descriptor
    header.setUint8(offset++, 0x52); // 'R'
    header.setUint8(offset++, 0x49); // 'I'
    header.setUint8(offset++, 0x46); // 'F'
    header.setUint8(offset++, 0x46); // 'F'

    // File size - 8 bytes
    header.setUint32(offset, fileSize, Endian.little);
    offset += 4;

    // WAVE identifier
    header.setUint8(offset++, 0x57); // 'W'
    header.setUint8(offset++, 0x41); // 'A'
    header.setUint8(offset++, 0x56); // 'V'
    header.setUint8(offset++, 0x45); // 'E'

    // fmt sub-chunk
    header.setUint8(offset++, 0x66); // 'f'
    header.setUint8(offset++, 0x6D); // 'm'
    header.setUint8(offset++, 0x74); // 't'
    header.setUint8(offset++, 0x20); // ' '

    // Subchunk1 size (16 bytes for PCM)
    header.setUint32(offset, 16, Endian.little);
    offset += 4;

    // Audio format (1 = PCM)
    header.setUint16(offset, audioFormat, Endian.little);
    offset += 2;

    // Number of channels (1 = mono)
    header.setUint16(offset, channels, Endian.little);
    offset += 2;

    // Sample rate (8000 Hz)
    header.setUint32(offset, sampleRate, Endian.little);
    offset += 4;

    // Byte rate
    header.setUint32(offset, byteRate, Endian.little);
    offset += 4;

    // Block align
    header.setUint16(offset, blockAlign, Endian.little);
    offset += 2;

    // Bits per sample (8)
    header.setUint16(offset, bitDepth, Endian.little);
    offset += 2;

    // data sub-chunk
    header.setUint8(offset++, 0x64); // 'd'
    header.setUint8(offset++, 0x61); // 'a'
    header.setUint8(offset++, 0x74); // 't'
    header.setUint8(offset++, 0x61); // 'a'

    // Subchunk2 size (PCM data size)
    header.setUint32(offset, pcmData.length, Endian.little);

    // Combine header + PCM data
    Uint8List wavFile = Uint8List(44 + pcmData.length);
    wavFile.setRange(0, 44, header.buffer.asUint8List());
    wavFile.setRange(44, 44 + pcmData.length, pcmData);

    print('✅ WAV file created: ${wavFile.length} bytes');

    return wavFile;
  }

  /// Verify WAV file structure
  void verifyWavFile(Uint8List wavData) {
    print('\n🔍 Verifying WAV file...');

    if (wavData.length < 44) {
      print('❌ File too small');
      return;
    }

    // Check RIFF/WAVE
    String riff = String.fromCharCodes(wavData.sublist(0, 4));
    String wave = String.fromCharCodes(wavData.sublist(8, 12));
    print('✅ RIFF: $riff');
    print('✅ WAVE: $wave');

    // Check fmt chunk
    String fmtId = String.fromCharCodes(wavData.sublist(12, 16));
    print('✅ fmt ID: $fmtId');

    // Read audio format, channels, sample rate, bit depth
    int audioFormat = wavData[20] | (wavData[21] << 8);
    int channels = wavData[22] | (wavData[23] << 8);
    int sampleRate = wavData[24] | (wavData[25] << 8) | (wavData[26] << 16) | (wavData[27] << 24);
    int bitDepth = wavData[34] | (wavData[35] << 8);

    print('✅ Audio Format: $audioFormat (1=PCM) ${audioFormat == 1 ? '✓' : '✗'}');
    print('✅ Channels: $channels (1=mono) ${channels == 1 ? '✓' : '✗'}');
    print('✅ Sample Rate: $sampleRate (8000=correct) ${sampleRate == 8000 ? '✓' : '✗'}');
    print('✅ Bit Depth: $bitDepth (8=correct) ${bitDepth == 8 ? '✓' : '✗'}');

    String dataId = String.fromCharCodes(wavData.sublist(36, 40));
    print('✅ data ID: $dataId');
  }


  String toHeaderString(Uint8List pcm) {
    final buf = StringBuffer();
    buf.writeln('#ifndef VOICE_H');
    buf.writeln('#define VOICE_H');
    buf.writeln('');
    buf.writeln('#include <Arduino.h>');
    buf.writeln('#include <avr/pgmspace.h>');
    buf.writeln('');
    buf.writeln('#define VOICE_SAMPLE_RATE 8000');
    buf.writeln('#define AUDIO_PIN 9');
    buf.writeln('');
    buf.writeln('const uint8_t voice_data[] PROGMEM = {');

    for (int i = 0; i < pcm.length; i++) {
      if (i % 16 == 0) buf.write('  ');
      buf.write('0x${pcm[i].toRadixString(16).padLeft(2, '0').toUpperCase()}');
      if (i < pcm.length - 1) buf.write(', ');
      if (i % 16 == 15) buf.writeln();
    }

    if (pcm.length % 16 != 0) buf.writeln();
    buf.writeln('};');
    buf.writeln('');
    buf.writeln('const size_t voice_data_size = ${pcm.length};');
    buf.writeln('');
    buf.writeln('#endif');
    return buf.toString();
  }

  Future<void> _loadVoiceRecordings() async {
    if (apiService == null) return;
    try {
      final recs = await apiService!.getVoiceRecordings();
      setState(() => _voiceRecordings = List<Map<String, dynamic>>.from(recs));
    } catch (e) {
      print('Load voice recs error: $e');
    }
  }

  @override
  void dispose() {
    _alarmAnimationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('BURGLAR ALARM SYSTEM', style: TextStyle(letterSpacing: 1.2)),
        centerTitle: true,
        actions: [
          // Add Device Button
          IconButton(
            icon: Icon(Icons.add, size: 28),
            tooltip: 'Add Device',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => QRScanScreen()),
              );
            },
          ),
          IconButton(
            icon: Icon(Icons.settings, size: 26),
            tooltip: 'Settings',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => SettingsScreen()),
              );
            },
          ),
          Consumer<AlarmSystemProvider>(
            builder: (_, alarm, __) {
              return IconButton(
                icon: alarm.isLoading
                    ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
                    : Icon(Icons.refresh),
                onPressed: alarm.isLoading ? null : alarm.loadData,
              );
            },
          ),
        ],
      ),
      body: Consumer<AlarmSystemProvider>(
        builder: (context, alarmSystem, child) {
          if (alarmSystem.currentState == SystemState.alarm) {
            _alarmAnimationController.repeat(reverse: true);
          } else {
            _alarmAnimationController.stop();
            _alarmAnimationController.reset();
          }

          return RefreshIndicator(
            onRefresh: alarmSystem.loadData,
            child: SingleChildScrollView(
              physics: AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildStatusCard(alarmSystem),
                  SizedBox(height: 20),
                  _buildControlPanel(alarmSystem),
                  SizedBox(height: 20),
                  _buildDeviceSection(alarmSystem),
                  SizedBox(height: 20),
                  _buildActivityLogSection(alarmSystem),
                  SizedBox(height: 20),
                  _buildVoiceRecorderSection(),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildStatusCard(AlarmSystemProvider alarmSystem) {
    return AnimatedBuilder(
      animation: _alarmAnimation,
      builder: (_, child) {
        return Card(
          color: alarmSystem.currentState == SystemState.alarm
              ? Color.lerp(Color(0xFF2D2D2D), Colors.red, _alarmAnimation.value)
              : Color(0xFF2D2D2D),
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        color: alarmSystem.stateColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    SizedBox(width: 12),
                    Text(
                      alarmSystem.stateDisplayName,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: alarmSystem.stateColor,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 8),
                Text(
                  'Last Updated: ${DateFormat('MMM dd, HH:mm').format(DateTime.now())}',
                  style: TextStyle(color: Colors.white70, fontSize: 14),
                ),
                if (alarmSystem.error != null) ...[
                  SizedBox(height: 12),
                  Container(
                    padding: EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.red.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Error: ${alarmSystem.error}',
                      style: TextStyle(color: Colors.red, fontSize: 12),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildControlPanel(AlarmSystemProvider alarmSystem) {
    return GridView.count(
      shrinkWrap: true,
      physics: NeverScrollableScrollPhysics(),
      crossAxisCount: 2,
      crossAxisSpacing: 16,
      mainAxisSpacing: 16,
      childAspectRatio: 1.3,
      children: [
        ControlButton(
          title: 'ON',
          icon: Icons.lock,
          color: Colors.green,
          isActive: alarmSystem.currentState == SystemState.armed,
          onPressed: () => alarmSystem.changeSystemState(SystemState.armed),
        ),
        ControlButton(
          title: 'OFF',
          icon: Icons.lock_open,
          color: Colors.red,
          isActive: alarmSystem.currentState == SystemState.disarmed,
          onPressed: () => alarmSystem.changeSystemState(SystemState.disarmed),
        ),
        ControlButton(
          title: 'ALARM',
          icon: Icons.warning,
          color: Colors.red,
          isActive: alarmSystem.currentState == SystemState.alarm,
          onPressed: () => alarmSystem.changeSystemState(SystemState.alarm),
        ),
        ControlButton(
          title: 'RESET',
          icon: Icons.restore,
          color: Colors.orange,
          isActive: alarmSystem.currentState == SystemState.stayArmed,
          onPressed: () => alarmSystem.changeSystemState(SystemState.stayArmed),
        ),
      ],
    );
  }

  Widget _buildDeviceSection(AlarmSystemProvider alarmSystem) {
    return Card(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Connected Mobile Devices',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                ),
               // TextButton.icon(
               //   onPressed: () {
               //     Navigator.push(
               //       context,
               //       MaterialPageRoute(builder: (_) => QRScanScreen()),
               //     );
               //   },
               //   icon: Icon(Icons.add, size: 16, color: Colors.blue),
               //   label: Text('Add', style: TextStyle(color: Colors.blue)),
               // ),
              ],
            ),
            SizedBox(height: 16),
            SizedBox(height: 200, child: buildDeviceList()),
          ],
        ),
      ),
    );
  }

  Widget buildDeviceList() {
    if (connectedDevices.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.devices, size: 48, color: Colors.grey),
            SizedBox(height: 12),
            Text('No devices connected', style: TextStyle(color: Colors.grey)),
            SizedBox(height: 8),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => QRScanScreen()),
                );
              },
           icon: Icon(Icons.qr_code_scanner),
           label: Text('Add First Device'),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      itemCount: connectedDevices.length,
      itemBuilder: (context, idx) {
        final d = connectedDevices[idx];
        return ListTile(
          leading: Icon(
            Icons.smartphone,
            color: d['status'] == 'online' ? Colors.green : Colors.red,
          ),
          title: Text(d['display_name'] ?? 'Unknown Device'),
          subtitle: Text('Last active: ${d['last_active_at']}'),
          trailing: Container(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: d['status'] == 'online' ? Colors.green : Colors.red,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              d['status'] ?? 'unknown',
              style: TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
        );
      },
    );
  }

  Widget _buildActivityLogSection(AlarmSystemProvider alarmSystem) {
    return Card(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Recent Activity',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
            ),
            SizedBox(height: 16),
            ListView.separated(
              shrinkWrap: true,
              physics: NeverScrollableScrollPhysics(),
              itemCount: alarmSystem.activityLogs.length.clamp(0, 5),
              separatorBuilder: (_, i) => Divider(color: Colors.white24, height: 1),
              itemBuilder: (ctx, i) {
                final log = alarmSystem.activityLogs[i];
                return ListTile(
                  leading: Icon(Icons.history, color: Colors.white70),
                  title: Text(log.event, style: TextStyle(color: Colors.white, fontSize: 14)),
                  subtitle: Text(
                    '${log.device} • ${DateFormat('MMM dd, HH:mm').format(DateTime.parse(log.timestamp))}',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  trailing: Text(log.user, style: TextStyle(color: Colors.white54, fontSize: 10)),
                );
              },
            ),
            if (alarmSystem.activityLogs.length > 5)
              TextButton(onPressed: () {/*Navigate*/}, child: Text('View All Activity')),
          ],
        ),
      ),
    );
  }

  Widget _buildVoiceRecorderSection() {
    return Card(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Voice Recorder',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                ),
                ElevatedButton.icon(
                  onPressed: _isRecording ? _stopRecording : _startRecording,
                  icon: Icon(_isRecording ? Icons.stop : Icons.mic),
                  label: Text(_isRecording ? 'Stop' : 'Record'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _isRecording ? Colors.red : Colors.green,
                  ),
                ),
              ],
            ),
            SizedBox(height: 16),
            if (_voiceRecordings.isNotEmpty)
              Container(
                height: 150,
                child: ListView.builder(
                  itemCount: _voiceRecordings.length,
                  itemBuilder: (ctx, i) {
                    final r = _voiceRecordings[i];
                    return ListTile(
                      leading: Icon(Icons.audiotrack, color: Colors.blue),
                      title: Text(r['name'], style: TextStyle(color: Colors.white)),
                      subtitle: Text(
                        'Saved: ${r['created_at']}',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                      trailing: IconButton(
                        icon: Icon(Icons.download, color: Colors.blue),
                        onPressed: () async {
                          if (apiService == null) return;
                          try {
                            final path = await apiService!.fetchAndSaveVoiceH(r['id']);
                            if (path != null && mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('✅ Downloaded: $path')),
                              );
                            }
                          } catch (e) {
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('❌ Download failed: $e')),
                              );
                            }
                          }
                        },
                      ),
                    );
                  },
                ),
              ),

          ],
        ),
      ),
    );
  }
}
