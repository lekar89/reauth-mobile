import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../widgets/verification_widgets.dart';
import '../cubit/verification_cubit.dart';
import '../cubit/verification_state.dart';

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
          ValueListenableBuilder<CameraValue>(
            valueListenable: controller!,
            builder: (context, value, _) {
              final orientation =
                  value.previewPauseOrientation ??
                  value.lockedCaptureOrientation ??
                  value.deviceOrientation;
              final isLandscape =
                  orientation == DeviceOrientation.landscapeLeft ||
                  orientation == DeviceOrientation.landscapeRight;
              final previewAspectRatio = isLandscape
                  ? value.aspectRatio
                  : 1 / value.aspectRatio;
              const previewHeight = 360.0;

              return ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: SizedBox(
                  height: previewHeight,
                  child: FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: previewHeight * previewAspectRatio,
                      height: previewHeight,
                      child: CameraPreview(controller!),
                    ),
                  ),
                ),
              );
            },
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
