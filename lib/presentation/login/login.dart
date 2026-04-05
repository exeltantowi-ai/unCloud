import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:uncloud_app/components/session.dart';
import 'package:uncloud_app/presentation/dashboard/dashboard.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  /// Initializes the google_sign_in v7 singleton and attempts a lightweight
  /// silent sign-in on screen load.
  ///
  /// [serverClientId] is the web client ID from google-services.json (client_type 3).
  /// Required by the Android Credential Manager API — without it, authenticate()
  /// fails immediately even though the app itself never sends the ID token to a server.
  @override
  void initState() {
    super.initState();
    GoogleSignIn.instance.initialize(
      serverClientId:
          '613300497925-gm2iu8nk2cgindbc2aut4acia8641lkd.apps.googleusercontent.com',
    );
    GoogleSignIn.instance.attemptLightweightAuthentication();
  }

  /// Signs the user in with Google and navigates to [DashboardScreen].
  ///
  /// Stores the Google account ID (used as the LAN auth token in /ping and
  /// /folders requests) in SharedPreferences via [Preference.setPreferenceLogin].
  /// The serverClientId causes an ID token to be generated internally by the
  /// Credential Manager, but the app discards it — account.id is the sole auth credential.
  ///
  /// Throws [GoogleSignInException] on cancellation or error; the catch block
  /// shows a snackbar so the user can retry.
  Future<void> _signInWithGoogle(BuildContext context) async {
    try {
      final account = await GoogleSignIn.instance.authenticate();
      Preference.setPreferenceLogin(
        account.displayName ?? account.email,
        account.email,
        '', // no backend JWT
        '', // no backend JWT
        account.id, // Google account ID used for LAN auth
      );
      if (!context.mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const DashboardScreen()),
      );
    } on GoogleSignInException catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Login gagal')),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Login gagal')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.blue,
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 50),
            // Logo
            Container(
              width: 100,
              height: 100,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Center(
                child: Image.asset(
                  'assets/images/IconunCloud.png', // ganti dengan path gambarmu
                  fit: BoxFit.contain,
                ),
              ),
            ),
            const SizedBox(height: 20),
            // White rounded container
            Expanded(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(36),
                    topRight: Radius.circular(36),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      "Login",
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      "Sign in to continue.",
                      style: TextStyle(
                        fontSize: 16,
                        color: Colors.grey[600],
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 30),
                    // Google Button
                    ElevatedButton.icon(
                      icon: SvgPicture.asset(
                        'assets/images/google.svg',
                        width: 24, // atur ukuran icon
                        height: 24,
                      ),
                      label: const Text("Sign In With Google"),
                      onPressed: () {
                        _signInWithGoogle(context);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        textStyle: const TextStyle(fontSize: 16),
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Apple Button
                    // ElevatedButton.icon(
                    //   icon: const Icon(Icons.apple),
                    //   label: const Text("Sign In With Apple"),
                    //   onPressed: _signInWithApple,
                    //   style: ElevatedButton.styleFrom(
                    //     backgroundColor: Colors.black,
                    //     foregroundColor: Colors.white,
                    //     padding: const EdgeInsets.symmetric(vertical: 14),
                    //     shape: RoundedRectangleBorder(
                    //       borderRadius: BorderRadius.circular(8),
                    //     ),
                    //     textStyle: const TextStyle(fontSize: 16),
                    //   ),
                    // ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
