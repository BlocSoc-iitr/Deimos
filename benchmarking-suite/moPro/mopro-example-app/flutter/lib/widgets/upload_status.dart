import 'package:flutter/material.dart';
import 'package:Deimos/services/upload_queue.dart';
import 'package:Deimos/theme/app_theme.dart';
import 'package:Deimos/widgets/instrument_widgets.dart';

/// Says whether the results in [queue] were saved, with a way to try again.
class UploadStatus extends StatelessWidget {
  final UploadQueue queue;

  const UploadStatus({super.key, required this.queue});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: queue,
      builder: (context, _) {
        final canRetry = !queue.isSending && queue.unsaved > 0;
        final lines = <(String, Color)>[
          if (queue.saved > 0) ('Saved: ${queue.saved}', AppTheme.success),
          if (queue.isSending)
            ('Saving...', AppTheme.textDim)
          else if (queue.unsaved > 0)
            ('Not saved: ${queue.unsaved}', AppTheme.danger),
          if (queue.rejected > 0)
            ('Refused by the server: ${queue.rejected}', AppTheme.danger),
          if (queue.notSent > 0)
            ('Not uploaded: simulators don\'t send results', AppTheme.warning),
        ];
        return Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (text, color) in lines) SIMono(text, color: color),
                ],
              ),
            ),
            if (canRetry)
              Semantics(
                container: true,
                button: true,
                child: GestureDetector(
                  onTap: queue.flush,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    color: AppTheme.text,
                    child: const SIMono('RETRY', letterSpacing: 2, color: AppTheme.background),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
