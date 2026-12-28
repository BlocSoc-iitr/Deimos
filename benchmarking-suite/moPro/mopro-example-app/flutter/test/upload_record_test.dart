import 'dart:io';

import 'package:Deimos/models/benchmark_item.dart';
import 'package:Deimos/services/device_stats_service.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a result says when it was made, whatever the time zone of the phone', () {
    final result = BenchmarkResult(
      framework: 'arkworks',
      algorithm: 'SHA256',
      inputName: 'Input 1f',
      status: BenchmarkStatus.completed,
    );
    final input = InputData(name: 'Input 1f', description: '', values: ['1']);

    final before = DateTime.now();
    final sent = DateTime.parse(result.toUpload(input, {})['timestamp']);
    final after = DateTime.now();

    expect(sent.isUtc, isTrue, reason: 'without a zone the server takes the time for UTC');
    expect(sent.isBefore(before), isFalse);
    expect(sent.isAfter(after), isFalse);
  });

  test('an iPhone goes by its name, or by its code while it is too new to have one', () {
    IosDeviceInfo iPhone(String code, String name) => IosDeviceInfo.fromMap({
          'name': 'iPhone',
          'systemName': 'iOS',
          'systemVersion': '26.0',
          'model': 'iPhone',
          'modelName': name,
          'localizedModel': 'iPhone',
          'freeDiskSize': 0,
          'totalDiskSize': 0,
          'isPhysicalDevice': true,
          'physicalRamSize': 0,
          'availableRamSize': 0,
          'isiOSAppOnMac': false,
          'isiOSAppOnVision': false,
          'utsname': {
            'sysname': 'Darwin',
            'nodename': 'iPhone',
            'release': '',
            'version': '',
            'machine': code,
          },
        });

    expect(DeviceStatsService.iosDeviceName(iPhone('iPhone18,3', 'iPhone 17')), 'iPhone 17');
    expect(DeviceStatsService.iosDeviceName(iPhone('iPhone19,2', 'Unknown device')), 'iPhone19,2');
  });

  test('an Android phone keeps its own ID, whatever build and app data it shares with another phone', () async {
    final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    void answer(String channel, Object reply) =>
        messenger.setMockMethodCallHandler(MethodChannel(channel), (_) async => reply);
    answer('dev.fluttercommunity.plus/device_info', {
      for (final text in ['board', 'bootloader', 'brand', 'device', 'display', 'fingerprint', 'hardware', 'host', 'manufacturer', 'model', 'product', 'tags', 'type']) text: '',
      for (final size in ['freeDiskSize', 'totalDiskSize', 'physicalRamSize', 'availableRamSize']) size: 0,
      'id': 'BP4A.251205.006',
      'isPhysicalDevice': true,
      'isLowRamDevice': false,
      'version': {'release': '16', 'sdkInt': 36, 'codename': '', 'incremental': ''},
    });
    final phones = Directory.systemTemp.createTempSync().path;
    addTearDown(() => Directory(phones).deleteSync(recursive: true));
    Future<Object?> idOf(String phone) async {
      answer('plugins.flutter.io/path_provider', '$phones/$phone/files');
      return (await DeviceStatsService.collectDeviceInfo())['deviceId'];
    }

    final id = await idOf('old');
    expect(id, isNotNull);
    expect(await idOf('old'), id);

    // Android copies an app's data to the owner's next phone, except for these folders.
    Process.runSync('cp', ['-r', '$phones/old', '$phones/new']);
    Process.runSync('rm', ['-rf', for (final folder in ['no_backup', 'cache', 'code_cache']) '$phones/new/$folder']);
    expect(await idOf('new'), isNot(id));
  });
}
