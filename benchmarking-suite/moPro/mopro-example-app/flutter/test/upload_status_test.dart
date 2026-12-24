import 'dart:async';

import 'package:Deimos/services/api_service.dart';
import 'package:Deimos/services/upload_queue.dart';
import 'package:Deimos/widgets/upload_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> ids(List<Map<String, dynamic>> rows) =>
    [for (final row in rows) row['id'] as int];

void main() {
  Future<void> show(WidgetTester tester, UploadQueue queue) =>
      tester.pumpWidget(MaterialApp(home: Scaffold(body: UploadStatus(queue: queue))));

  testWidgets('a failed upload says so, and RETRY sends only what is unsaved', (tester) async {
    final requests = <List<int>>[];
    var online = true;
    final queue = UploadQueue((rows) async {
      requests.add(ids(rows));
      return online ? const UploadReply.answered() : const UploadReply.failed();
    });
    await show(tester, queue);

    for (var i = 0; i < 10; i++) {
      queue.add({'id': i});
    }
    await queue.flush();
    online = false;
    queue.add({'id': 10});
    queue.add({'id': 11});
    await queue.flush();
    await tester.pump();
    expect(find.text('Saved: 10'), findsOneWidget);
    expect(find.text('Not saved: 2'), findsOneWidget);

    online = true;
    requests.clear();
    await tester.tap(find.text('RETRY'));
    await tester.pumpAndSettle();
    expect(requests, [[10, 11]]);
    expect(find.text('Saved: 12'), findsOneWidget);
    expect(find.textContaining('Not saved'), findsNothing);
    expect(find.text('RETRY'), findsNothing);
  });

  testWidgets('a long queue is sent ten at a time, and never twice at once', (tester) async {
    final requests = <List<int>>[];
    final reply = Completer<UploadReply>();
    final queue = UploadQueue((rows) {
      requests.add(ids(rows));
      return reply.future;
    });
    await show(tester, queue);

    for (var i = 0; i < 23; i++) {
      queue.add({'id': i});
    }
    final first = queue.flush();
    final second = queue.flush();
    await tester.pump();
    expect(find.text('Saving...'), findsOneWidget);
    expect(find.text('RETRY'), findsNothing);
    expect(requests.length, 1);

    reply.complete(const UploadReply.answered());
    await first;
    await second;
    await tester.pump();
    expect(requests.map((r) => r.length), [10, 10, 3]);
    expect(requests.expand((r) => r), List.generate(23, (i) => i));
    expect(find.text('Saved: 23'), findsOneWidget);
  });

  testWidgets('rows the server refused are not called saved', (tester) async {
    final queue = UploadQueue((rows) async => const UploadReply.answered(rejected: 1));
    await show(tester, queue);

    queue.add({'id': 0});
    queue.add({'id': 1});
    await queue.flush();
    await tester.pump();
    expect(find.text('Saved: 1'), findsOneWidget);
    expect(find.text('Refused by the server: 1'), findsOneWidget);
  });

  testWidgets('a simulator never reads as saved', (tester) async {
    final queue = UploadQueue((rows) async => const UploadReply.notSent());
    await show(tester, queue);

    queue.add({'id': 0});
    await queue.flush();
    await tester.pump();
    expect(find.text('Not uploaded: simulators don\'t send results'), findsOneWidget);
    expect(find.textContaining('Saved'), findsNothing);
  });

  // The answers backend/controllers/benchmarkResultController.js gives, and
  // ones that come from whatever sits in front of it.
  test('only the backend saying so counts as saved', () {
    void check(int status, String body, {required bool failed, int rejected = 0}) {
      final reply = ApiService.readReply(status, body);
      expect((reply.failed, reply.rejected), (failed, rejected), reason: '$status $body');
    }

    check(201, '{"success":true,"inserted":2,"rejected":0,"total":2}', failed: false);
    check(201, '{"success":true,"inserted":1,"rejected":1,"total":2}', failed: false, rejected: 1);
    check(400, '{"error":"No valid benchmark results","total":2,"rejected":2}', failed: false, rejected: 2);
    check(500, '{"error":"connect ECONNREFUSED"}', failed: true);
    check(429, '{"error": "Too many requests. Please try again later."}', failed: true);
    check(200, '<html>Sign in to this Wi-Fi</html>', failed: true);
    check(502, 'Bad Gateway', failed: true);
  });
}
