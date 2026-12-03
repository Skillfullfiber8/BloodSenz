import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'features/auth/presentation/auth_gate.dart';

class BloodSenzApp extends StatelessWidget {
  const BloodSenzApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'BloodSenz',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        home: const AuthGate(),
      );
}
