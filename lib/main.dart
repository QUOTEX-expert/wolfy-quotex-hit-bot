import 'package:flutter/material.dart';

import 'ui/dashboard_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const WolfyApp());
}

class WolfyApp extends StatelessWidget {
  const WolfyApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'WOLFY QUOTEX HIT BOT',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: const Color(0xFF0A0E0B),
          colorScheme: const ColorScheme.dark(
            primary: Color(0xFFB9F34A),
            secondary: Color(0xFF86B83E),
            surface: Color(0xFF141A15),
            error: Color(0xFFFF6F72),
          ),
          fontFamily: 'Roboto',
          useMaterial3: true,
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: const Color(0xFF101612),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
          ),
        ),
        home: const DashboardScreen(),
      );
}
