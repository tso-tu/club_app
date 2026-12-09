import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/club_shift_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light, 
      systemNavigationBarColor: Color(0xFF080D17),
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const BlackBearsApp());
}

class BlackBearsApp extends StatelessWidget {
  const BlackBearsApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF168CFF);
    return MaterialApp(
      title: 'Black Bears Club',
      debugShowCheckedModeBanner: false,
      darkTheme: _buildTheme(seed),
      themeMode: ThemeMode.dark,
      home: const ClubShiftScreen(),
    );
  }

  ThemeData _buildTheme(Color seed) {
    final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark,);
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xFF080D17),
      appBarTheme: const AppBarThemeData(
        backgroundColor: Color(0xFF080D17),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
        ),
      ),
      cardTheme: CardThemeData(
        color: const Color(0xFF111A29),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: const Color(0xFF111A29),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
    );
  }
}