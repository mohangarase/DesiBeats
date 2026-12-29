import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'core/config/firebase_bootstrap.dart';
import 'core/theme/app_colors.dart';
import 'data/services/local_storage_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: AppColors.midnightNavy,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  await FirebaseBootstrap.initialize();
  final prefs = await SharedPreferences.getInstance();
  final localStorage = LocalStorageService(prefs);

  runApp(NocturneMusicApp(localStorage: localStorage));
}
