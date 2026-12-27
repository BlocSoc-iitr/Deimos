import 'dart:convert';
import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:http/http.dart' as http;

class ApiService {
  // Base URL is configured per-environment at build time, e.g.
  //   flutter run --dart-define=BENCHMARK_API_BASE_URL=https://api.example.com
  // Defaults to the staging host, which only takes results from real phones.
  // Prefer an HTTPS URL to avoid exposing benchmark/device data over plaintext.
  static const String _customUrl = String.fromEnvironment('BENCHMARK_API_BASE_URL');
  static const String _baseUrl = _customUrl == '' ? 'http://3.86.145.121' : _customUrl;

  static const String benchmarkEndpoint = '$_baseUrl/api/benchmark-result';
  static const String benchmarkBatchEndpoint = '$_baseUrl/api/benchmark-results';

  static final Future<bool> _uploadsAllowed = () async {
    if (_customUrl != '') return true;
    final info = DeviceInfoPlugin();
    if (Platform.isAndroid) return (await info.androidInfo).isPhysicalDevice;
    if (Platform.isIOS) return (await info.iosInfo).isPhysicalDevice;
    return false;
  }();

  static Future<bool> sendBenchmarkData(Map<String, dynamic> benchmarkData) async {
    try {
      if (!await _uploadsAllowed) return false;
      print('=== Sending Data to Backend ===');
      print('Data: ${jsonEncode(benchmarkData)}');
      
      final response = await http.post(
        Uri.parse(benchmarkEndpoint),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(benchmarkData),
      );

      print('=== Backend Response ===');
      print('Status Code: ${response.statusCode}');
      print('Response Body: ${response.body}');
      
      if (response.statusCode == 200 || response.statusCode == 201) {
        print('✓ Data successfully sent to backend');
        return true;
      } else {
        print('✗ Failed to send data: ${response.statusCode}');
        return false;
      }
    } catch (e) {
      print('✗ Error sending data to backend: $e');
      return false;
    }
  }

  /// Sends many benchmark results in a single request. Returns a summary map
  /// `{inserted, skipped, total}` on success, or null on failure.
  static Future<Map<String, dynamic>?> sendBenchmarkBatch(
      List<Map<String, dynamic>> results) async {
    try {
      if (!await _uploadsAllowed) return {'inserted': 0, 'skipped': 0, 'total': results.length};
      print('=== Sending Batch (${results.length}) to Backend ===');
      final response = await http
          .post(
            Uri.parse(benchmarkBatchEndpoint),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'results': results}),
          )
          .timeout(const Duration(seconds: 30));

      print('=== Backend Response ===');
      print('Status Code: ${response.statusCode}');
      print('Response Body: ${response.body}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      return null;
    } catch (e) {
      print('✗ Error sending batch to backend: $e');
      return null;
    }
  }
}
