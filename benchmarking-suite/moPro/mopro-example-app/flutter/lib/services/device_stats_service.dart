import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:system_info2/system_info2.dart';
import 'package:mopro_flutter/mopro_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:Deimos/utils/hex.dart';

class DeviceStatsService {
  // Android copies an app's other folders to the owner's next phone, even with allowBackup="false".
  static Future<String> _installationId() async {
    final files = await getApplicationSupportDirectory();
    final file = File('${files.parent.path}/no_backup/installation_id');
    final saved = file.existsSync() ? file.readAsStringSync() : '';
    if (saved.isNotEmpty) return saved;

    final random = Random.secure();
    final id = toHex(List.generate(16, (_) => random.nextInt(256)));
    file.createSync(recursive: true);
    file.writeAsStringSync(id);
    return id;
  }

  static Future<Map<String, dynamic>> collectDeviceInfo() async {
    final deviceInfoPlugin = DeviceInfoPlugin();
    Map<String, dynamic> deviceData = {};

    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final androidInfo = await deviceInfoPlugin.androidInfo;
        deviceData = {
          'platform': 'Android',
          'device': androidInfo.model,                  // model code, e.g. SM-A525F
          'manufacturer': androidInfo.manufacturer,
          'deviceId': await _installationId(),
          'systemVersion': androidInfo.version.release, // OS version, e.g. 14
        };
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        final iosInfo = await deviceInfoPlugin.iosInfo;
        deviceData = {
          'platform': 'iOS',
          'device': iosDeviceName(iosInfo),
          'manufacturer': 'Apple',
          'deviceId': iosInfo.identifierForVendor,
          'systemVersion': iosInfo.systemVersion,
        };
      }
    } catch (e) {
      print('Error collecting device info: $e');
      deviceData = {'platform': 'Unknown', 'error': e.toString()};
    }

    return deviceData;
  }

  /// Whole-device free/total physical memory. Used on iOS (process-level via the
  /// native channel) for peak sampling; on Android prefer the process-level
  /// `/proc/self/status` readers below for low-noise measurement.
  static Future<({int free, int total})> getMemorySnapshot() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        return (
          free: SysInfo.getFreePhysicalMemory(),
          total: SysInfo.getTotalPhysicalMemory()
        );
      } catch (e) {
        print("Error getting memory info: $e");
      }
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        final memoryInfo = await MoproFlutter().getIOSMemoryUsage();
        final used = memoryInfo['used'] ?? 0;
        final total = memoryInfo['total'] ?? 0;
        return (free: total - used, total: total);
      } catch (e) {
        print("Error getting iOS memory info: $e");
      }
    }
    return (free: 0, total: 0);
  }

  /// Reads `VmRSS` from `/proc/self/status`, reported
  /// in kB, and returns it in bytes. Android-only (Linux procfs).
  static int _readResidentBytes() {
    try {
      for (final line in File('/proc/self/status').readAsLinesSync()) {
        if (line.startsWith('VmRSS:')) {
          final parts = line.trim().split(RegExp(r'\s+'));
          return (int.tryParse(parts[1]) ?? 0) * 1024;
        }
      }
    } catch (_) {}
    return 0;
  }

  /// Total process CPU time (utime + stime) in milliseconds.
  /// Android: parsed from `/proc/self/stat`. iOS: native mach thread times.
  static Future<int> getProcessCpuMs() async {
    if (Platform.isAndroid) {
      try {
        final content = File('/proc/self/stat').readAsStringSync();
        // The comm field (2nd) may contain spaces/parens; fields after the last
        // ')' start at `state`. utime/stime are overall fields 14/15 -> indices
        // 11/12 in this remainder.
        final after = content.substring(content.lastIndexOf(')') + 1).trim();
        final fields = after.split(RegExp(r'\s+'));
        final utime = int.tryParse(fields[11]) ?? 0;
        final stime = int.tryParse(fields[12]) ?? 0;
        const clkTck = 100; // sysconf(_SC_CLK_TCK), 100 on Android/Linux
        return ((utime + stime) * 1000 / clkTck).round();
      } catch (e) {
        print("Error reading Android CPU time: $e");
      }
    } else if (Platform.isIOS) {
      try {
        final cpu = await MoproFlutter().getIOSCpuUsage();
        return cpu['cpuTimeMs'] ?? 0;
      } catch (e) {
        print("Error getting iOS CPU time: $e");
      }
    }
    return 0;
  }

  /// Builds the memory metric map: just the peak (process RSS at its highest)
  /// and its share of device RAM. The "before/consumed" delta was dropped — it
  /// was residency-sensitive and misleading across a long-lived process.
  static Map<String, dynamic> buildMemoryInfo({
    required int totalPhysicalMemory,
    required int peakUsedMemory,
  }) {
    return {
      'totalPhysicalMemory': totalPhysicalMemory,
      'peakMemoryUsage': peakUsedMemory,
      'peakMemoryLoadInPercentage':
          totalPhysicalMemory > 0 ? (peakUsedMemory / totalPhysicalMemory * 100) : 0.0,
    };
  }

  /// Battery temperature in °C (proxy for device thermal state), or null if
  /// unavailable. Android only.
  static Future<double?> getBatteryTemperatureC() async {
    if (!Platform.isAndroid) return null;
    try {
      return await MoproFlutter().getBatteryTemperature();
    } catch (e) {
      print('Error reading battery temperature: $e');
      return null;
    }
  }

  // device_info_plus answers 'Unknown device' for a phone newer than its list.
  static String iosDeviceName(IosDeviceInfo info) =>
      info.modelName == 'Unknown device' ? info.utsname.machine : info.modelName;
}

/// Captures process-level peak memory and CPU time across one measured operation.
/// Usage: [start] immediately before, [finish] right after.
/// Samples the memory, because Android's own peak (`VmHWM`) only rises while the
/// app is open, and an app may not reset it.
class ResourceMonitor {
  Timer? _timer;
  final Stopwatch _window = Stopwatch();
  int _total = 0;
  int _cpuBefore = 0;
  int _peakUsed = 0;

  /// Current process resident memory in bytes (Android: VmRSS; iOS: footprint).
  Future<int> _currentUsedBytes() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return DeviceStatsService._readResidentBytes();
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      final s = await DeviceStatsService.getMemorySnapshot();
      return s.total - s.free;
    }
    return 0;
  }

  Future<void> start() async {
    _cpuBefore = await DeviceStatsService.getProcessCpuMs();
    if (defaultTargetPlatform == TargetPlatform.android) {
      _total = SysInfo.getTotalPhysicalMemory();
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      _total = (await DeviceStatsService.getMemorySnapshot()).total;
    }
    _peakUsed = await _currentUsedBytes();
    _window
      ..reset()
      ..start();

    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) async {
      final used = await _currentUsedBytes();
      if (used > _peakUsed) _peakUsed = used;
    });
  }

  /// Returns `{ 'memory': { totalPhysicalMemory, peakMemoryUsage,
  /// peakMemoryLoadInPercentage }, 'cpu': { cpuTimeMs, cpuPercent } }`.
  /// CPU utilisation is averaged over the monitor's own window.
  Future<Map<String, dynamic>> finish() async {
    _window.stop();
    _timer?.cancel();
    final last = await _currentUsedBytes();
    if (last > _peakUsed) _peakUsed = last;

    final cpuAfter = await DeviceStatsService.getProcessCpuMs();
    final cpuTimeMs = (cpuAfter - _cpuBefore) < 0 ? 0 : (cpuAfter - _cpuBefore);
    final wallMs = _window.elapsedMilliseconds;
    final cpuPercent = wallMs > 0 ? (cpuTimeMs / wallMs * 100) : 0.0;

    return {
      'memory': DeviceStatsService.buildMemoryInfo(
        totalPhysicalMemory: _total,
        peakUsedMemory: _peakUsed,
      ),
      'cpu': {
        'cpuTimeMs': cpuTimeMs,
        'cpuPercent': double.parse(cpuPercent.toStringAsFixed(2)),
      },
    };
  }
}
