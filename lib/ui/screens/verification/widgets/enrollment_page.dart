import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../widgets/verification_widgets.dart';
import '../cubit/verification_cubit.dart';
import '../cubit/verification_state.dart';

class EnrollmentPage extends StatefulWidget {
  const EnrollmentPage({super.key, required this.state});
  final VerificationState state;

  @override
  State<EnrollmentPage> createState() => _EnrollmentPageState();
}

class _EnrollmentPageState extends State<EnrollmentPage> {
  final token = TextEditingController();
  final label = TextEditingController(text: 'Мій телефон');

  @override
  void dispose() {
    token.dispose();
    label.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PageFrame(
    title: 'Прив’язка пристрою',
    children: [
      const Intro(
        Icons.phonelink_lock,
        'Підключіть телефон',
        'Отримайте одноразовий код прив’язки в адміністратора. QR із корпоративного сайту використовується пізніше.',
      ),
      const SizedBox(height: 20),
      TextField(
        controller: token,
        autocorrect: false,
        enableSuggestions: false,
        decoration: const InputDecoration(
          labelText: 'Код прив’язки',
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 14),
      TextField(
        controller: label,
        maxLength: 80,
        decoration: const InputDecoration(
          labelText: 'Назва пристрою',
          border: OutlineInputBorder(),
        ),
      ),
      if (widget.state.message != null) ErrorText(widget.state.message!),
      FilledButton(
        onPressed: widget.state.busy
            ? null
            : () => context.read<VerificationCubit>().enroll(
                token.text,
                label.text,
              ),
        child: Text(widget.state.busy ? 'Підключаємо…' : 'Прив’язати пристрій'),
      ),
    ],
  );
}
