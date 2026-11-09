import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../widgets/verification_widgets.dart';
import '../cubit/verification_cubit.dart';
import '../cubit/verification_state.dart';

class ScannerPage extends StatefulWidget {
  const ScannerPage({super.key, required this.state});
  final VerificationState state;

  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage> {
  final manualCode = TextEditingController();
  bool handling = false;

  @override
  void dispose() {
    manualCode.dispose();
    super.dispose();
  }

  Future<void> claim(String code) async {
    if (handling || widget.state.busy) return;
    setState(() => handling = true);
    await context.read<VerificationCubit>().claim(code);
    if (mounted &&
        context.read<VerificationCubit>().state.step == FlowStep.scanner) {
      setState(() => handling = false);
    }
  }

  @override
  Widget build(BuildContext context) => PageFrame(
    title: 'Сканування QR',
    actions: [
      IconButton(
        tooltip: 'Видалити локальну прив’язку',
        icon: const Icon(Icons.phonelink_erase),
        onPressed: () async {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Видалити токен із телефона?'),
              content: const Text(
                'Для відкликання пристрою на сервері зверніться до адміністратора.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Скасувати'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Видалити'),
                ),
              ],
            ),
          );
          if (confirmed == true && context.mounted) {
            await context.read<VerificationCubit>().forgetDevice();
          }
        },
      ),
    ],
    children: [
      const Intro(
        Icons.qr_code_scanner,
        'Відскануйте код на сайті',
        'Відкрийте профіль у корпоративному порталі та наведіть камеру на QR-код.',
      ),
      const SizedBox(height: 16),
      ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          height: 300,
          child: MobileScanner(
            onDetect: (capture) {
              for (final barcode in capture.barcodes) {
                final code = barcode.rawValue;
                if (code != null && code.startsWith('reauth:v1:')) {
                  unawaited(claim(code));
                  break;
                }
              }
            },
          ),
        ),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: manualCode,
        autocorrect: false,
        enableSuggestions: false,
        decoration: const InputDecoration(
          labelText: 'Або вставте вміст QR для тесту',
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 10),
      OutlinedButton(
        onPressed: handling || widget.state.busy
            ? null
            : () => claim(manualCode.text),
        child: const Text('Перевірити код'),
      ),
      if (widget.state.message != null) ErrorText(widget.state.message!),
    ],
  );
}
