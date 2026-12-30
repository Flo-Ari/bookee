import 'dart:convert';
import 'dart:math';

import '../domain/ledger_store.dart';

enum FeedbackResult {
  sent,
  rejected,
  uncertain,
  unavailable,
  localFailure,
  tooLong,
  rateLimited,
}

abstract interface class FeedbackTransport {
  Future<FeedbackResult> submit(String body, String submissionId);
}

class FeedbackDraft {
  const FeedbackDraft(this.body, [this.submissionId]);

  final String body;
  final String? submissionId;
}

class SettingsFeedback {
  SettingsFeedback(this._store, this._transport);

  static const _preferenceKey = 'settings_feedback_draft';
  final LedgerStore _store;
  final FeedbackTransport? _transport;
  FeedbackDraft? _draft;
  Future<void> _lastWrite = Future.value();
  bool _sending = false;

  bool get available => _transport != null;
  FeedbackDraft get draft => _draft!;

  Future<FeedbackDraft> load() async {
    if (_draft case final draft?) return draft;
    final saved = await _store.preference(_preferenceKey);
    if (saved == null || saved.isEmpty) return _draft = const FeedbackDraft('');
    final value = jsonDecode(saved) as Map<String, dynamic>;
    return _draft = FeedbackDraft(
      value['body'] as String,
      value['submissionId'] as String?,
    );
  }

  Future<void> _write(FeedbackDraft draft) {
    // Serialize writes so the final edit cannot overwrite a pending send.
    return _lastWrite = _lastWrite.catchError((Object _) {}).then(
          (_) => _store.setPreference(
            _preferenceKey,
            draft.body.isEmpty
                ? ''
                : jsonEncode(
                    {'body': draft.body, 'submissionId': draft.submissionId}),
          ),
        );
  }

  void edit(String body) {
    if (_sending || draft.submissionId != null) return;
    _draft = FeedbackDraft(body);
    _write(draft).ignore();
  }

  Future<FeedbackResult> send() async {
    final transport = _transport;
    if (transport == null) return FeedbackResult.unavailable;
    if (_sending || draft.body.trim().isEmpty) {
      return FeedbackResult.rejected;
    }

    _sending = true;
    try {
      final previousId = draft.submissionId;
      final FeedbackDraft pending;
      try {
        pending = FeedbackDraft(draft.body, previousId ?? _newId());
        // Save the operation before making a request. A restart can safely
        // repeat the same operation if the service received the request.
        await _write(pending);
      } catch (_) {
        return FeedbackResult.localFailure;
      }
      _draft = pending;

      final FeedbackResult result;
      try {
        result = await transport.submit(pending.body, pending.submissionId!);
      } catch (_) {
        return FeedbackResult.uncertain;
      }
      if (result != FeedbackResult.sent &&
          result != FeedbackResult.rejected &&
          (result != FeedbackResult.tooLong || previousId != null))
        return result;

      _draft = FeedbackDraft(result == FeedbackResult.sent ? '' : pending.body);
      // If this write fails, the persisted operation can still be replayed
      // with its original ID and the service will return the same receipt.
      await _write(draft).catchError((Object _) {});
      return result;
    } finally {
      _sending = false;
    }
  }

  String _newId() {
    final random = Random.secure();
    return List.generate(
            16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
  }
}
