import 'package:jwt_decoder/jwt_decoder.dart';
import 'package:uncloud_app/components/constant.dart';
import 'package:uncloud_app/components/session.dart';
import 'package:uncloud_app/domain/entities/login.dart';

Uri getUrl({required String pathUrl, Map<String, dynamic>? params}) {
  Uri uri = Uri.http(server, appAPI + pathUrl, params);
  return uri;
}

Map<String, dynamic> decode(String token) {
  return JwtDecoder.decode(token);
}

// Ambil field tertentu
String? getId(String token) => decode(token)['id'] as String?;
String? getGoogleId(String token) => decode(token)['google_id'] as String?;
String? getEmail(String token) => decode(token)['email'] as String?;
String? getFullName(String token) => decode(token)['full_name'] as String?;
String? getAvatarUrl(String token) => decode(token)['avatar_url'] as String?;

// Cek expired
Future<bool> isExpired(String token) async {
  // kalau token kosong → anggap expired
  if (token.isEmpty) return true;

  // kalau token masih valid → langsung return false
  if (!JwtDecoder.isExpired(token)) return false;

  // --- token expired → coba refresh ---
  final refreshToken = await Preference.getRefreshToken();
  final result = await LoginModel.refresh(refreshToken);

  if (result.status) {
    // refresh sukses → simpan token baru
    Preference.setToken(result.accessToken, result.refreshToken);
    return false; // sekarang tidak expired lagi
  } else {
    // refresh gagal → session expired → user harus login ulang
    return true;
  }
}
