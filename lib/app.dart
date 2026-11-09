import 'package:flutter/material.dart';

import 'ui/screens/verification/verification_screen.dart';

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
