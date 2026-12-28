import 'package:Deimos/models/benchmark_item.dart';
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
}
