import 'package:flutter/material.dart';
import 'package:uncloud_app/components/session.dart';
import 'package:uncloud_app/dashboard/dashboard.dart';
import 'package:uncloud_app/helper/helper.dart';
import 'package:uncloud_app/login/login.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final ok = await ensureStoragePermission();
  if (!ok) {
    debugPrint('Izin storage belum diberikan');
    return;
  }
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  Future<bool> isLoggedIn() async {
    final email = await Preference.getEmail();
    return email.isNotEmpty; // kalau email ada → sudah login
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter Demo',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      home: FutureBuilder<bool>(
        future: isLoggedIn(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            // sementara loading
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          } else {
            if (snapshot.data == true) {
              // sudah login → Dashboard
              return const DashboardScreen();
            } else {
              // belum login → LoginScreen
              return const LoginScreen();
            }
          }
        },
      ),
    );
  }
}
