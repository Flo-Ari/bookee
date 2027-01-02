import 'dart:async';
import 'dart:convert';

import 'package:bookee/database_preview.dart';
import 'package:bookee/infrastructure/feedback_transport.dart';
import 'package:bookee/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _placeholder = '请编辑您使用本应用的意见和建议，我会尽快更新';
const _body = '  设置建议 😃\nrepo=other/project&issue=999\n最后一行  \n';
final _editor = find.byType(TextField);
final _send = find.widgetWithText(TextButton, '发送');

Future<void> _openFeedback(WidgetTester tester) async {
  if (find.byType(BookeeBottomNav).evaluate().isNotEmpty &&
      find.text('设置').evaluate().isNotEmpty) {
    await tester.tap(find.descendant(
        of: find.byType(BookeeBottomNav), matching: find.text('设置')));
    await tester.pumpAndSettle();
  }
  final row = find.widgetWithText(ListTile, '反馈');
  await tester.scrollUntilVisible(row, 140,
      scrollable: find.descendant(
          of: find.byKey(const ValueKey('settings-list')),
          matching: find.byType(Scrollable)));
  await tester.tap(row);
  await tester.pumpAndSettle();
}

String _draft(WidgetTester tester) =>
    tester.widget<TextField>(_editor).controller!.text;
bool _canSend(WidgetTester tester) =>
    tester.widget<TextButton>(_send).onPressed != null;

String _checkRequest(http.Request request, String body) {
  expect(request.method, 'POST');
  expect(request.url,
      Uri.parse('https://feedback.example.test/v1/apps/bookee/feedback'));
  expect(request.headers.keys,
      unorderedEquals(['Content-Type', 'Idempotency-Key']));
  expect(request.followRedirects, isFalse);
  expect(request.headers.containsKey('Authorization'), isFalse);
  expect(request.headers.containsKey('Cookie'), isFalse);
  expect(jsonDecode(utf8.decode(request.bodyBytes)), {'body': body});
  final id = request.headers['Idempotency-Key']!;
  expect(id, matches(RegExp(r'^[0-9a-f]{32}$')));
  return id;
}

http.Response _receipt(int code, String id, String status) =>
    http.Response(jsonEncode({'submissionId': id, 'status': status}), code);

HttpFeedbackTransport _transport(MockClient client) => HttpFeedbackTransport(
      origin: Uri.parse('https://feedback.example.test'),
      client: client,
    );

void main() {
  testWidgets('unconfigured settings opens an editor and keeps a local draft',
      (tester) async {
    final store = LedgerDatabase(seedTransactions: false);
    await store.open();
    await tester.pumpWidget(LedgerApp(store));
    await tester.pumpAndSettle();
    await _openFeedback(tester);

    expect(find.text(_placeholder), findsOneWidget);
    expect(find.textContaining('反馈将公开发布到 GitHub'), findsOneWidget);
    expect(find.text('反馈服务暂不可用'), findsOneWidget);
    expect(_canSend(tester), isFalse);
    await tester.enterText(_editor, _body);
    expect(_canSend(tester), isFalse);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await _openFeedback(tester);
    expect(_draft(tester), _body);
  });

  testWidgets(
      'only explicit Send submits the exact body once and clears on success',
      (tester) async {
    final store = LedgerDatabase(seedTransactions: false);
    await store.open();
    final responseGate = Completer<void>();
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      final id = _checkRequest(request, _body);
      await responseGate.future;
      return _receipt(201, id, 'sent');
    });
    final transport = _transport(client);
    await tester.pumpWidget(LedgerApp(store, feedbackTransport: transport));
    await tester.pumpAndSettle();
    await _openFeedback(tester);

    expect(_canSend(tester), isFalse);
    await tester.enterText(_editor, '  \n');
    await tester.pump();
    expect(_canSend(tester), isFalse);
    await tester.enterText(_editor, _body);
    await tester.pump();
    expect(requests, 0);

    // Both taps can arrive before Flutter rebuilds the action as disabled.
    await tester.tap(_send);
    await tester.tap(_send);
    await tester.pump();
    expect(requests, 1);
    expect(find.text('发送中…'), findsOneWidget);
    expect(_canSend(tester), isFalse);
    expect(tester.widget<TextField>(_editor).readOnly, isTrue);
    responseGate.complete();
    await tester.pumpAndSettle();
    expect(find.text('已发送'), findsOneWidget);
    expect(_draft(tester), isEmpty);
    expect(_canSend(tester), isFalse);
  });

  testWidgets(
      'confirmed rejection keeps an editable draft and allows a new send',
      (tester) async {
    final store = LedgerDatabase(seedTransactions: false);
    await store.open();
    const revised = '修订建议';
    final attempts = <String>[];
    final transport = _transport(MockClient((request) async {
      final id = _checkRequest(request, attempts.isEmpty ? _body : revised);
      attempts.add(id);
      return attempts.length == 1
          ? _receipt(422, id, 'rejected')
          : _receipt(201, id, 'sent');
    }));
    await tester.pumpWidget(LedgerApp(store, feedbackTransport: transport));
    await tester.pumpAndSettle();
    await _openFeedback(tester);
    await tester.enterText(_editor, _body);
    await tester.pump();
    await tester.tap(_send);
    await tester.pumpAndSettle();

    expect(find.text('发送失败，请重试'), findsOneWidget);
    expect(_draft(tester), _body);
    expect(tester.widget<TextField>(_editor).readOnly, isFalse);
    await tester.enterText(_editor, revised);
    await tester.pump();
    await tester.tap(_send);
    await tester.pumpAndSettle();
    expect(attempts.toSet(), hasLength(2));
    expect(find.text('已发送'), findsOneWidget);
  });

  testWidgets('lost receipt survives restart and retries the same operation',
      (tester) async {
    final store = LedgerDatabase(seedTransactions: false);
    await store.open();
    final attempts = <String>[];
    final serviceWrites = <String, String>{};
    final transport = _transport(MockClient((request) async {
      final id = _checkRequest(request, _body);
      attempts.add(id);
      switch (attempts.length) {
        case 1:
          serviceWrites[id] = _body;
          throw http.ClientException('Simulated lost receipt');
        case 2:
          return http.Response('{}', 503);
        case 3:
          return http.Response('{}', 429, headers: {'Retry-After': '60'});
        default:
          return _receipt(200, id, 'sent');
      }
    }));

    Future<void> launchEditor() async {
      await tester.pumpWidget(LedgerApp(store, feedbackTransport: transport));
      await tester.pumpAndSettle();
      await _openFeedback(tester);
    }

    await launchEditor();
    await tester.enterText(_editor, _body);
    await tester.pump();
    await tester.tap(_send);
    await tester.pumpAndSettle();
    expect(find.text('发送结果未确认，请重试'), findsOneWidget);
    expect(_draft(tester), _body);
    expect(tester.widget<TextField>(_editor).readOnly, isTrue);

    await tester.pumpWidget(const SizedBox());
    await launchEditor();
    expect(_draft(tester), _body);
    expect(find.text('发送结果未确认，请重试'), findsOneWidget);
    expect(attempts, hasLength(1));

    await tester.tap(_send);
    await tester.pumpAndSettle();
    expect(find.text('反馈服务暂不可用，请稍后重试'), findsOneWidget);
    expect(attempts, hasLength(2));
    expect(_draft(tester), _body);

    await tester.tap(_send);
    await tester.pumpAndSettle();
    expect(find.text('发送过于频繁，请稍后重试'), findsOneWidget);
    expect(_draft(tester), _body);

    await tester.tap(_send);
    await tester.pumpAndSettle();
    expect(attempts, List.filled(4, attempts.first));
    expect(serviceWrites, {attempts.first: _body});
    expect(find.text('已发送'), findsOneWidget);
    expect(_draft(tester), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await launchEditor();
    expect(_draft(tester), isEmpty);
    expect(attempts, hasLength(4));
  });

  test('transport requires a bare HTTPS origin', () {
    final client =
        MockClient((_) async => throw StateError('Unexpected request'));
    for (final uri in [
      'http://feedback.example.test',
      'https://feedback.example.test/different-route',
      'https://feedback.example.test/?issue=99',
      'https://feedback.example.test/#another-target',
      'https://name@feedback.example.test',
    ]) {
      expect(
          () => HttpFeedbackTransport(
                origin: Uri.parse(uri),
                client: client,
              ),
          throwsArgumentError);
    }
  });
}
