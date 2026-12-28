import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// The SHA-256 of 'abc', from the examples for FIPS 180-4.
const _sha256 = 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';

void main() {
  late Directory app;
  late File key, released;

  setUp(() {
    app = Directory.systemTemp.createTempSync();
    final keys = Directory('${app.path}/assets/groth16/zkey')..createSync(recursive: true);
    File('${keys.path}/SHA256SUMS').writeAsStringSync('$_sha256  small.zkey\n');
    key = File('${keys.path}/small.zkey');
    released = File('${app.path}/small-ba7816bf8f01.zkey')..writeAsStringSync('abc');
    Directory('${app.path}/tool').createSync();
    File('tool/fetch_keys.sh').copySync('${app.path}/tool/fetch_keys.sh');
  });
  tearDown(() => app.deleteSync(recursive: true));

  ProcessResult fetch() =>
      Process.runSync('${app.path}/tool/fetch_keys.sh', [], environment: {'KEYS_URL': 'file://${app.path}'});

  test('gets a missing key, but not one that is already there', () {
    expect(fetch().exitCode, 0);
    expect(key.readAsStringSync(), 'abc');

    released.deleteSync();
    expect(fetch().exitCode, 0);
  });

  test('replaces an outdated key', () {
    key.writeAsStringSync('outdated');
    expect(fetch().exitCode, 0);
    expect(key.readAsStringSync(), 'abc');
  });

  test('refuses a damaged key', () {
    released.writeAsStringSync('ab');
    expect(fetch().exitCode, isNot(0));
    expect(key.existsSync(), isFalse);
  });
}
