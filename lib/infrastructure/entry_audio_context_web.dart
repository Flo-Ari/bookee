import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/services.dart';
import 'package:web/web.dart';

import '../application/entry_feedback.dart';

class BrowserAudio {
  AudioContext? _context;
  Future<void>? _resume;
  AudioContext get _audio => _context ??= AudioContext();

  void unlock() {
    // Call resume synchronously from the tap handler, before cue loading or
    // saving can cross the browser's user-activation boundary.
    if (_audio.state == 'running') return;
    final pending = _audio.resume().toDart.then<void>((_) {});
    _resume = pending;
    unawaited(pending
        .then<void>((_) {}, onError: (Object _, StackTrace __) {})
        .whenComplete(() {
      if (identical(_resume, pending)) _resume = null;
    }));
  }

  (Future<void> Function(), Future<void> Function())? load(EntryCue cue) {
    final buffer = _decode(cue);
    var disposed = false;
    // Preload errors are observed even if the cue never plays.
    unawaited(buffer.then<void>((_) {}, onError: (Object _, StackTrace __) {}));
    return (
      () async {
        await _resume;
        final decoded = await buffer;
        if (disposed) return;
        if (_audio.state != 'running')
          throw StateError('Browser audio is suspended');
        final source = _audio.createBufferSource()..buffer = decoded;
        source.connect(_audio.destination);
        source.start();
      },
      () async {
        disposed = true;
      }
    );
  }

  Future<AudioBuffer> _decode(EntryCue cue) async {
    final bytes = await rootBundle.load('assets/sounds/${cue.name}.wav');
    final asset = Uint8List.fromList(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
    return _audio.decodeAudioData(asset.buffer.toJS).toDart;
  }
}
