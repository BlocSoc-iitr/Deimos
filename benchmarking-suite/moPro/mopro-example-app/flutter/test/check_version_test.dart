import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _app = 'mopro-example-app/flutter';
const _page = '$_app/lib/pages/page.dart', _circuit = '$_app/assets/circuit.json';
const _reason = 'Same numbers: only a button moves';

void main() {
  late Directory repo;

  void git(List<String> arguments) {
    final done = Process.runSync('git', ['-c', 'user.name=x', '-c', 'user.email=x', ...arguments], workingDirectory: repo.path);
    expect(done.exitCode, 0, reason: '$arguments: ${done.stderr}');
  }

  void commit(String message, {String? change, int? version}) {
    void write(String path, String text) => File('${repo.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    if (change != null) write(change, message);
    if (version != null) write('$_app/lib/models/benchmark_item.dart', 'static const benchmarkVersion = $version;');
    git(['add', '-A']);
    git(['commit', '-q', '--allow-empty', '-m', message]);
  }

  setUp(() {
    repo = Directory.systemTemp.createTempSync();
    git(['init', '-q', '-b', 'dev']);
    Directory('${repo.path}/$_app/tool').createSync(recursive: true);
    File('tool/check_version.sh').copySync('${repo.path}/$_app/tool/check_version.sh');
    commit('start', version: 2);
    git(['checkout', '-q', '-b', 'pr']);
  });
  tearDown(() => repo.deleteSync(recursive: true));

  // As GitHub does it: the PR merged into dev.
  bool passes() {
    git(['checkout', '-q', '--detach', 'dev']);
    git(['merge', '-q', '--no-ff', '-m', 'merge', 'pr']);
    final code = Process.runSync('${repo.path}/$_app/tool/check_version.sh', []).exitCode;
    git(['checkout', '-q', 'pr']);
    return code == 0;
  }

  test('a change to the app needs a higher version', () {
    commit('fix the input size', change: _page);
    expect(passes(), isFalse);
    commit('lower it', version: 1);
    expect(passes(), isFalse);
    commit('raise it', version: 3);
    expect(passes(), isTrue);
  });

  test('or a reason why the numbers stay the same, given after the last change', () {
    commit(_reason, change: _page);
    expect(passes(), isTrue);
    commit('fix a circuit', change: _circuit);
    expect(passes(), isFalse);
  });

  test("what others merged meanwhile neither excuses a change nor asks for a new reason", () {
    commit('fix a circuit', change: _circuit);
    git(['checkout', '-q', 'dev']);
    commit(_reason, change: _page);
    git(['checkout', '-q', 'pr']);
    expect(passes(), isFalse);

    commit(_reason);
    git(['merge', '-q', '-m', "Merge branch 'dev'", 'dev']);
    expect(passes(), isTrue);
  });

  test('docs, tests and tools are free to change', () {
    for (final path in ['README.md', 'test/a.dart', 'tool/a.sh']) {
      commit('change $path', change: '$_app/$path');
    }
    commit('change a Rust test', change: 'mopro-example-app/tests/a.rs');
    expect(passes(), isTrue);
  });
}
