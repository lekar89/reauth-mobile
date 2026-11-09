import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'app.dart';
import 'handlers/face_photo_checker.dart';
import 'repository/device_credentials_store.dart';
import 'repository/verification_api_repository.dart';
import 'ui/screens/verification/cubit/verification_cubit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  const configuredUrl = String.fromEnvironment('API_BASE_URL');
  final baseUrl = configuredUrl.isNotEmpty
      ? configuredUrl
      : 'https://full.89.47.162.20.sslip.io';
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
