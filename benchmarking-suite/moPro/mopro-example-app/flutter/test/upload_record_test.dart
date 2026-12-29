import 'package:Deimos/models/benchmark_item.dart';
import 'package:Deimos/services/device_stats_service.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final result = BenchmarkResult(
    framework: 'arkworks',
    algorithm: 'SHA256',
    inputName: 'Input 1f',
    status: BenchmarkStatus.completed,
  );
  final input = InputData(name: 'Input 1f', description: '', values: ['1']);

  test('a result says which version of the benchmark made it', () {
    expect(result.toUpload(input, {})['benchmarkVersion'], BenchmarkResult.benchmarkVersion);
  });

  test('a result says when it was made, whatever the time zone of the phone', () {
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
}
