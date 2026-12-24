import 'dart:convert';
import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:http/http.dart' as http;
import 'upload_queue.dart';

class ApiService {
  // Base URL is configured per-environment at build time, e.g.
  //   flutter run --dart-define=BENCHMARK_API_BASE_URL=https://api.example.com
  // Defaults to the website, which forwards /api to the staging backend, so the
  // backend can move without an app update. Only real phones upload to it.
  static const String _customUrl = String.fromEnvironment('BENCHMARK_API_BASE_URL');
  static const String _baseUrl = _customUrl == '' ? 'https://deimos-werw.vercel.app' : _customUrl;

  static const String benchmarkBatchEndpoint = '$_baseUrl/api/benchmark-results';

  static final Future<bool> _uploadsAllowed = () async {
    if (_customUrl != '') return true;
    final info = DeviceInfoPlugin();
    if (Platform.isAndroid) return (await info.androidInfo).isPhysicalDevice;
    if (Platform.isIOS) return (await info.iosInfo).isPhysicalDevice;
    return false;
  }();

  /// Sends results in a single request.
  static Future<UploadReply> sendBenchmarks(
      List<Map<String, dynamic>> results) async {
    try {
      if (!await _uploadsAllowed) return const UploadReply.notSent();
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

      return readReply(response.statusCode, response.body);
    } catch (e) {
      print('✗ Error sending batch to backend: $e');
      return const UploadReply.failed();
    }
  }

  /// Reads the backend's answer to a batch upload.
  static UploadReply readReply(int status, String body) {
    try {
      final reply = jsonDecode(body) as Map<String, dynamic>;
      final rejected = reply['rejected'] as int? ?? 0;
      if (status == 201 && reply['success'] == true) {
        return UploadReply.answered(rejected: rejected);
      }
      // Every row was refused, so sending them again can't help.
      if (status == 400 && rejected > 0) {
        return UploadReply.answered(rejected: rejected);
      }
    } catch (_) {
      // Not the backend's JSON, e.g. a proxy's error page.
    }
    return const UploadReply.failed();
  }
}
