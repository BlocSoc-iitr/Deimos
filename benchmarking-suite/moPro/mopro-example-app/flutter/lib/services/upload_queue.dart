import 'package:flutter/foundation.dart';

/// What became of one batch of results sent to the backend.
class UploadReply {
  /// The backend answered. [rejected] of the rows were refused as malformed.
  const UploadReply.answered({this.rejected = 0}) : failed = false, sent = true;

  /// The rows may not have arrived; they can be sent again.
  const UploadReply.failed() : failed = true, sent = true, rejected = 0;

  /// This phone doesn't upload (simulator or emulator).
  const UploadReply.notSent() : failed = false, sent = false, rejected = 0;

  final bool failed;
  final bool sent;
  final int rejected;
}

/// Holds results until the backend has them.
class UploadQueue extends ChangeNotifier {
  UploadQueue(this._send);

  // nginx refuses request bodies over 1 MB.
  static const int chunkSize = 10;

  final Future<UploadReply> Function(List<Map<String, dynamic>>) _send;
  final List<Map<String, dynamic>> _pending = [];
  Future<void>? _sending;

  int saved = 0;
  int rejected = 0;
  int notSent = 0;

  int get unsaved => _pending.length;
  bool get isSending => _sending != null;

  void add(Map<String, dynamic> result) {
    _pending.add(result);
    notifyListeners();
  }

  /// Starts the counts again. Unsaved results stay queued.
  void resetCounts() {
    saved = rejected = notSent = 0;
    notifyListeners();
  }

  /// Sends what is queued, stopping at the first failure.
  Future<void> flush() {
    if (_sending != null) return _sending!;
    if (_pending.isEmpty) return Future.value();
    final sending = _drain().whenComplete(() {
      _sending = null;
      notifyListeners();
    });
    _sending = sending;
    notifyListeners();
    return sending;
  }

  Future<void> _drain() async {
    while (_pending.isNotEmpty) {
      final chunk = _pending.take(chunkSize).toList();
      final reply = await _send(chunk);
      if (reply.failed) return;
      _pending.removeRange(0, chunk.length);
      if (reply.sent) {
        saved += chunk.length - reply.rejected;
        rejected += reply.rejected;
      } else {
        notSent += chunk.length;
      }
      notifyListeners();
    }
  }
}
