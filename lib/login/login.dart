import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:uncloud_app/components/session.dart';
import 'package:uncloud_app/components/shared.dart';
import 'package:uncloud_app/dashboard/dashboard.dart';
import 'package:uncloud_app/model/login.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  // final TextEditingController _referralController = TextEditingController();
  final GoogleSignIn _googleSignIn = GoogleSignIn(
    scopes: ['email', 'profile'],
    serverClientId:
        '489064653501-n7rrkrj9c8uej0873kp8l91dctvm5bqv.apps.googleusercontent.com', // Web Client ID
  );

  Future<void> _signInWithGoogle(BuildContext context) async {
    try {
      _googleSignIn.disconnect();
      _googleSignIn.signInSilently();
      GoogleSignInAccount? account = await _googleSignIn.signIn();

      if (account != null) {
        GoogleSignInAuthentication auth = await account.authentication;

        String? idToken = auth.idToken;
        LoginModel.login(idToken!).then((result) {
          if (result.status) {
            Preference.setPreferenceLogin(
                account.displayName!,
                account.email,
                result.accessToken,
                result.refreshToken,
                getGoogleId(result.accessToken));
            if (!context.mounted) return;
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (_) => const DashboardScreen()),
            );
          } else {
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Login gagal')),
            );
          }
        });
      }
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Login gagal')),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _googleSignIn.disconnect();
    _googleSignIn.signInSilently();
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
