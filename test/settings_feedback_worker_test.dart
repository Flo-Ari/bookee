@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:bookee/application/settings_feedback.dart';
import 'package:bookee/database_native.dart';
import 'package:bookee/infrastructure/feedback_transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:http/testing.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

void main() {
  test('fresh client reopens its SQLite draft after failure and a lost receipt',
      () async {
    ffi.sqfliteFfiInit();
    databaseFactory = ffi.databaseFactoryFfi;
    final dir =
        await Directory.systemTemp.createTemp('bookee-feedback-client-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/ledger.db';
    final fixture = await Process.start('node', ['cloud/feedback/fixture.js']);
    addTearDown(() async {
      fixture.kill();
      await fixture.exitCode.timeout(const Duration(seconds: 10));
    });
    fixture.stderr.drain<void>().ignore();
    final address = await fixture.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .first
        .timeout(const Duration(seconds: 15));
    final loopback = Uri.parse(address);
    expect(loopback.host, '127.0.0.1');
    final relay = IOClient(HttpClient()..findProxy = (_) => 'DIRECT');
    addTearDown(relay.close);

    const body = '  设置建议 😃\nrepo=elsewhere&issue=99\n末行  \n';
    final attempts = <String>[];
    final statuses = <int>[];
    final transport = HttpFeedbackTransport(
      origin: Uri.https('feedback.example.test'),
      client: MockClient((request) async {
        expect(request.url.path, '/v1/apps/bookee/feedback');
        expect(request.headers.containsKey('Authorization'), isFalse);
        expect(request.headers.containsKey('Cookie'), isFalse);
        expect(jsonDecode(utf8.decode(request.bodyBytes)), {'body': body});
        attempts.add(request.headers['Idempotency-Key']!);
        final response = await relay.post(
          loopback.replace(path: request.url.path),
          headers: request.headers,
          body: request.bodyBytes,
        );
        statuses.add(response.statusCode);
        return response;
      }),
    );

    Future<void> runSession(
        Future<void> Function(SettingsFeedback) action) async {
      final store = LedgerDatabase(databasePath: path);
      await store.open();
      try {
        final feedback = SettingsFeedback(store, transport);
        await feedback.load();
        await action(feedback);
      } finally {
        await store.db.close();
      }
    }

    await runSession((feedback) async {
      expect(feedback.draft.body, isEmpty);
      feedback.edit(body);
      expect(attempts, isEmpty);
      expect(await feedback.send(), FeedbackResult.unavailable);
    });
    await runSession((feedback) async {
      expect(feedback.draft.body, body);
      expect(feedback.draft.submissionId, attempts.first);
      expect(await feedback.send(), FeedbackResult.uncertain);
    });
    await runSession((feedback) async {
      expect(feedback.draft.body, body);
      expect(feedback.draft.submissionId, attempts.first);
      expect(await feedback.send(), FeedbackResult.sent);
    });
    await runSession((feedback) async {
      expect(feedback.draft.body, isEmpty);
      expect(feedback.draft.submissionId, isNull);
    });
    expect(statuses, [503, 502, 200]);
    expect(attempts, List.filled(3, attempts.first));
    final count = await relay.get(loopback.replace(path: '/fixture-count'));
    expect(jsonDecode(count.body), {'comments': 1, 'exact': true});
  },
      skip: !const bool.fromEnvironment('BOOKEE_TEST_WORKER'),
      timeout: const Timeout(Duration(minutes: 1)));
}
