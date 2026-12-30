import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../application/settings_feedback.dart';

class FeedbackPage extends StatefulWidget {
  const FeedbackPage(this.feedback, {super.key});

  final SettingsFeedback feedback;

  @override
  State<FeedbackPage> createState() => _FeedbackPageState();
}

class _FeedbackPageState extends State<FeedbackPage> {
  final _body = TextEditingController();
  bool _loaded = false;
  bool _sending = false;
  FeedbackResult? _result;
  SettingsFeedback get _feedback => widget.feedback;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final draft = await _feedback.load();
      if (!mounted) return;
      _body.text = draft.body;
      setState(() => _loaded = true);
    } catch (_) {
      if (mounted) setState(() => _result = FeedbackResult.localFailure);
    }
  }

  bool get _canSend =>
      _loaded &&
      _feedback.available &&
      !_sending &&
      _body.text.trim().isNotEmpty;
  bool get _pending => _loaded && _feedback.draft.submissionId != null;

  Future<void> _send() async {
    if (!_canSend) return;
    FocusScope.of(context).unfocus();
    setState(() => _sending = true);
    final result = await _feedback.send();
    if (!mounted) return;
    if (result == FeedbackResult.sent) _body.clear();
    setState(() {
      _sending = false;
      _result = result;
    });
  }

  String? get _status {
    if (_sending) return '发送中…';
    if (!_feedback.available) return '反馈服务暂不可用';
    return switch (_result) {
      FeedbackResult.sent => '已发送',
      FeedbackResult.rejected => '发送失败，请重试',
      FeedbackResult.uncertain => '发送结果未确认，请重试',
      FeedbackResult.unavailable => '反馈服务暂不可用，请稍后重试',
      FeedbackResult.tooLong => '反馈内容过长',
      FeedbackResult.rateLimited => '发送过于频繁，请稍后重试',
      FeedbackResult.localFailure => _loaded ? '无法保存草稿' : '无法读取草稿',
      null => _pending ? '发送结果未确认，请重试' : null,
    };
  }

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_sending,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('反馈'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: TextButton(
                onPressed: _canSend ? _send : null,
                child: const Text('发送'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              TextField(
                controller: _body,
                readOnly: !_loaded || _sending || _pending,
                minLines: 6,
                maxLines: 12,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                onChanged: (body) {
                  _feedback.edit(body);
                  setState(() => _result = null);
                },
                decoration: InputDecoration(
                  hintText: '请编辑您使用本应用的意见和建议，我会尽快更新',
                  hintMaxLines: 3,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: colors.outlineVariant),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('反馈将公开发布到 GitHub 小书账本反馈 #7。请勿填写账单、资产余额、联系方式或凭据。'),
              ),
              if (_status case final status?)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Semantics(liveRegion: true, child: Text(status)),
                ),
              if (_pending && !_sending)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => Clipboard.setData(
                        ClipboardData(text: _feedback.draft.submissionId!)),
                    child: const Text('复制反馈编号'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
