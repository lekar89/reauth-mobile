import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'data/device_credentials_store.dart';
import 'data/verification_api_repository.dart';
import 'verification/face_photo_checker.dart';
import 'verification/verification_cubit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  const configuredUrl = String.fromEnvironment('API_BASE_URL');
  final baseUrl = configuredUrl.isNotEmpty
      ? configuredUrl
      : defaultTargetPlatform == TargetPlatform.android
      ? 'http://10.0.2.2:8000'
      : 'http://127.0.0.1:8000';
  runApp(
    BlocProvider(
      create: (_) => VerificationCubit(
        api: VerificationApiRepository(baseUrl: baseUrl),
        credentialsStore: DeviceCredentialsStore(const FlutterSecureStorage()),
        faceChecker: FacePhotoChecker(),
      )..initialize(),
      child: const ReAuthApp(),
    ),
  );
}

class ReAuthApp extends StatelessWidget {
  const ReAuthApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ReAuth',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1D6357)),
      scaffoldBackgroundColor: const Color(0xFFF5F8F5),
    ),
    home: const FlowPage(),
  );
}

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

class CapturePage extends StatefulWidget {
  const CapturePage({super.key, required this.state});
  final VerificationState state;

  @override
  State<CapturePage> createState() => _CapturePageState();
}

class _CapturePageState extends State<CapturePage> with WidgetsBindingObserver {
  CameraController? controller;
  String? cameraError;
  bool opening = false;
  bool taking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(openCamera());
  }

  Future<void> openCamera() async {
    if (opening || controller != null) return;
    opening = true;
    try {
      final cameras = await availableCameras();
      final front = cameras.where(
        (camera) => camera.lensDirection == CameraLensDirection.front,
      );
      if (front.isEmpty) {
        throw CameraException('no_front_camera', 'Front camera unavailable');
      }
      final next = CameraController(
        front.first,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      await next.initialize();
      if (!mounted) {
        await next.dispose();
        return;
      }
      setState(() {
        controller = next;
        cameraError = null;
      });
    } on Exception {
      if (mounted) {
        setState(
          () => cameraError = 'Фронтальна камера недоступна. Перевірте дозвіл.',
        );
      }
    } finally {
      opening = false;
    }
  }

  void closeCamera() {
    final old = controller;
    controller = null;
    if (old != null) unawaited(old.dispose());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) closeCamera();
    if (state == AppLifecycleState.resumed) unawaited(openCamera());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    closeCamera();
    super.dispose();
  }

  Future<void> takePhoto() async {
    final camera = controller;
    if (taking || camera == null || !camera.value.isInitialized) return;
    setState(() => taking = true);
    try {
      final photo = await camera.takePicture();
      if (!mounted) {
        try {
          await File(photo.path).delete();
        } on FileSystemException {
          // Temporary file cleanup is best effort if the screen was closed.
        }
        return;
      }
      await context.read<VerificationCubit>().acceptPhoto(photo.path);
    } on CameraException {
      if (mounted) {
        setState(
          () => cameraError = 'Не вдалося зробити фото. Спробуйте ще раз.',
        );
      }
    } finally {
      if (mounted) setState(() => taking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (title, instruction) = switch (widget.state.step) {
      FlowStep.eyesOpen => (
        '1 / 4 · Очі відкриті',
        'Подивіться прямо в камеру з відкритими очима.',
      ),
      FlowStep.eyesClosed => (
        '2 / 4 · Очі закриті',
        'Заплющте обидва ока й зробіть кадр.',
      ),
      FlowStep.facePhoto => (
        '3 / 4 · Фото обличчя',
        'Знову відкрийте очі. Цей кадр сервер порівняє з еталоном.',
      ),
      _ => (
        '4 / 4 · Другий кадр',
        'Зробіть другий кадр так, як вас проінструктували під час реєстрації.',
      ),
    };
    return PageFrame(
      title: 'Перевірка особи',
      children: [
        Text(
          widget.state.challenge?.clientLabel ?? '',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        Text(widget.state.challenge?.resourceLabel ?? ''),
        const SizedBox(height: 14),
        Intro(Icons.face, title, instruction),
        const SizedBox(height: 16),
        if (controller != null && controller!.value.isInitialized)
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: SizedBox(height: 360, child: CameraPreview(controller!)),
          )
        else
          Container(
            height: 240,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFE4ECE8),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              cameraError ?? 'Відкриваємо камеру…',
              textAlign: TextAlign.center,
            ),
          ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: widget.state.busy || taking || controller == null
              ? null
              : takePhoto,
          icon: const Icon(Icons.camera_alt),
          label: Text(
            widget.state.busy || taking ? 'Перевіряємо…' : 'Зробити кадр',
          ),
        ),
        if (widget.state.message != null) ErrorText(widget.state.message!),
        if (cameraError != null)
          TextButton(
            onPressed: openCamera,
            child: const Text('Повторити відкриття камери'),
          ),
        const SizedBox(height: 12),
        const Text(
          'Локальне завдання з очима — прототип; воно не доводить захист від підміни зображення.',
        ),
      ],
    );
  }
}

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

class PageFrame extends StatelessWidget {
  const PageFrame({
    super.key,
    required this.title,
    required this.children,
    this.actions,
  });
  final String title;
  final List<Widget> children;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title), actions: actions),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ),
    ),
  );
}

class Intro extends StatelessWidget {
  const Intro(this.icon, this.title, this.text, {super.key});
  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 34),
          const SizedBox(height: 12),
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(text),
        ],
      ),
    ),
  );
}

class ErrorText extends StatelessWidget {
  const ErrorText(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(
      text,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}
