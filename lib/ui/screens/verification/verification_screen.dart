import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'cubit/verification_cubit.dart';
import 'cubit/verification_state.dart';
import 'widgets/capture_page.dart';
import 'widgets/enrollment_page.dart';
import 'widgets/scanner_page.dart';
import 'widgets/status_page.dart';

class FlowPage extends StatelessWidget {
  const FlowPage({super.key});

  @override
  Widget build(
    BuildContext context,
  ) => BlocBuilder<VerificationCubit, VerificationState>(
    builder: (context, state) => switch (state.step) {
      FlowStep.loading => const StatusPage(
        'Підготовка',
        'Читаємо дані пристрою.',
        busy: true,
      ),
      FlowStep.enrollment => EnrollmentPage(state: state),
      FlowStep.scanner => ScannerPage(state: state),
      FlowStep.eyesOpen ||
      FlowStep.eyesClosed ||
      FlowStep.facePhoto ||
      FlowStep.actionPhoto => CapturePage(state: state),
      FlowStep.livenessPending => StatusPage(
        'Перевірка кадрів',
        'Передаємо результат локального завдання.',
        busy: state.busy,
        error: state.message,
        onRetry: context.read<VerificationCubit>().retryLiveness,
        onRestart: context.read<VerificationCubit>().startAgain,
      ),
      FlowStep.evidencePending => StatusPage(
        'Передавання фото',
        'Зачекайте на відповідь сервера.',
        busy: state.busy,
        error: state.message,
        onRetry: context.read<VerificationCubit>().retryEvidence,
        onRestart: context.read<VerificationCubit>().startAgain,
      ),
      FlowStep.finished => StatusPage(
        'Перевірку завершено',
        'Поверніться на корпоративний сайт і натисніть «Перевірити результат».',
        onRetry: context.read<VerificationCubit>().startAgain,
        retryLabel: 'Сканувати інший QR',
      ),
    },
  );
}
