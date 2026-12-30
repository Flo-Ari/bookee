@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bookee/application/settings_feedback.dart';
import 'package:bookee/database_preview.dart';
import 'package:bookee/infrastructure/feedback_transport.dart';
import 'package:bookee/presentation/feedback_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';

class _LoopbackHttp extends HttpOverrides {}

void main() {
  testWidgets('fresh client keeps the draft across failure and a lost receipt',
      (tester) async {
    final process = await tester
        .runAsync(() => Process.start('node', ['cloud/feedback/fixture.js']));
    final fixture = process!;
    addTearDown(() async {
      fixture.kill();
      await fixture.exitCode.timeout(const Duration(seconds: 10));
    });
    unawaited(fixture.stderr.drain<void>());
    final address = await tester.runAsync(() => fixture.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .first
        .timeout(const Duration(seconds: 10)));
    final loopback = Uri.parse(address!);
    expect(loopback.host, '127.0.0.1');
    final relay = IOClient(HttpOverrides.runWithHttpOverrides(
        () => HttpClient()..findProxy = (_) => 'DIRECT', _LoopbackHttp()));
    addTearDown(relay.close);

    late Completer<http.Request> outgoing;
    late Completer<http.Response> incoming;
    final transport = HttpFeedbackTransport(
      origin: Uri.https('feedback.example.test'),
      client: MockClient((request) {
        outgoing.complete(request);
        return incoming.future;
      }),
    );
    final store = LedgerDatabase(seedTransactions: false);
    await store.open();
    final editor = find.byType(TextField);
    final send = find.widgetWithText(TextButton, '发送');
    const body = '  设置建议 😃\nrepo=elsewhere&issue=99\n末行  \n';
    final attempts = <String>{};

    Future<void> open() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
          MaterialApp(home: FeedbackPage(SettingsFeedback(store, transport))));
      await tester.pumpAndSettle();
    }

    Future<void> submit(int expectedStatus) async {
      outgoing = Completer<http.Request>();
      incoming = Completer<http.Response>();
      await tester.tap(send);
      await tester.pump();
      expect(outgoing.isCompleted, isTrue);
      final request = await outgoing.future;
      expect(request.url.path, '/v1/apps/bookee/feedback');
      expect(request.headers.containsKey('Authorization'), isFalse);
      expect(request.headers.containsKey('Cookie'), isFalse);
      attempts.add(request.headers['Idempotency-Key']!);
      final response = await tester.runAsync(() => relay.post(
          loopback.replace(path: request.url.path),
          headers: request.headers,
          body: request.bodyBytes));
      expect(response!.statusCode, expectedStatus);
      incoming.complete(response);
      await tester.pumpAndSettle();
    }

    await open();
    await tester.enterText(editor, body);
    await tester.pump();
    await submit(503);
    expect(tester.widget<TextField>(editor).controller!.text, body);
    await open();
    expect(tester.widget<TextField>(editor).controller!.text, body);
    await submit(502);
    expect(tester.widget<TextField>(editor).controller!.text, body);
    await open();
    await submit(200);
    expect(find.text('已发送'), findsOneWidget);
    expect(tester.widget<TextField>(editor).controller!.text, isEmpty);
    expect(attempts, hasLength(1));
    final count = await tester
        .runAsync(() => relay.get(loopback.replace(path: '/fixture-count')));
    expect(jsonDecode(count!.body), {'comments': 1, 'exact': true});
  },
      skip: !const bool.fromEnvironment('BOOKEE_TEST_WORKER'),
      timeout: const Timeout(Duration(minutes: 1)));
}
