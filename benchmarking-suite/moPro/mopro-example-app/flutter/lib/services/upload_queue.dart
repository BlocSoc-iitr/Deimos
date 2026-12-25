import 'package:flutter/foundation.dart';

class UploadReply {
  const UploadReply.answered({this.rejected = 0}) : failed = false, sent = true;

  const UploadReply.failed() : failed = true, sent = true, rejected = 0;

  const UploadReply.notSent() : failed = false, sent = false, rejected = 0;

  final bool failed;
  final bool sent;
  final int rejected;
}

class UploadQueue extends ChangeNotifier {
  UploadQueue(this._send);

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

  void resetCounts() {
    saved = rejected = notSent = 0;
    notifyListeners();
  }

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
      // nginx allows 30 requests a minute, too few to send a full Run All in parts.
      final batch = _pending.toList();
      final reply = await _send(batch);
      if (reply.failed) return;
      _pending.removeRange(0, batch.length);
      if (reply.sent) {
        saved += batch.length - reply.rejected;
        rejected += reply.rejected;
      } else {
        notSent += batch.length;
      }
      notifyListeners();
    }
  }
}
