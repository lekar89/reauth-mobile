import 'package:flutter/material.dart';

import '../../../widgets/verification_widgets.dart';

class StatusPage extends StatelessWidget {
  const StatusPage(
    this.title,
    this.message, {
    super.key,
    this.busy = false,
    this.error,
    this.onRetry,
    this.onRestart,
    this.retryLabel = 'Повторити запит',
  });
  final String title;
  final String message;
  final bool busy;
  final String? error;
  final VoidCallback? onRetry;
  final VoidCallback? onRestart;
  final String retryLabel;

  @override
  Widget build(BuildContext context) => PageFrame(
    title: title,
    children: [
      Intro(busy ? Icons.sync : Icons.check_circle_outline, title, message),
      if (busy) ...[
        const SizedBox(height: 24),
        const Center(child: CircularProgressIndicator()),
      ],
      if (error != null) ErrorText(error!),
      if (!busy && onRetry != null) ...[
        const SizedBox(height: 20),
        FilledButton(onPressed: onRetry, child: Text(retryLabel)),
      ],
      if (!busy && onRestart != null)
        TextButton(
          onPressed: onRestart,
          child: const Text('Почати з новим QR-кодом'),
        ),
    ],
  );
}
