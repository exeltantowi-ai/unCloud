import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class Preference {
  static void setPreferenceLogin(
      String userName, email, token, refreshToken, googleID) async {
    final pref = await SharedPreferences.getInstance();
    pref.setString("user_name", userName);
    pref.setString("email", email);
    pref.setString("googleID", googleID);
    pref.setString("token", token);
    pref.setString("refresh_token", refreshToken);
  }

  static void setToken(token, refreshToken) async {
    final pref = await SharedPreferences.getInstance();
    pref.setString("token", token);
    pref.setString("refresh_token", refreshToken);
  }

  static Future<String> getGoogleID() async {
    SharedPreferences pref = await SharedPreferences.getInstance();
    return pref.getString("googleID") ?? "";
  }

  static Future<String> getEmail() async {
    SharedPreferences pref = await SharedPreferences.getInstance();
    return pref.getString("email") ?? "";
  }

  static Future<String> getUserName() async {
    SharedPreferences pref = await SharedPreferences.getInstance();
    return pref.getString("user_name") ?? "";
  }

  static Future<String> getToken() async {
    SharedPreferences pref = await SharedPreferences.getInstance();
    return pref.getString("token") ?? "";
  }

  static Future<String> getRefreshToken() async {
    SharedPreferences pref = await SharedPreferences.getInstance();
    return pref.getString("refresh_token") ?? "";
  }

  /// Simpan list koneksi (array of map)
  static Future<void> setConnections(
      List<Map<String, dynamic>> connections, String storageConnections) async {
    final pref = await SharedPreferences.getInstance();
    // ubah List<Map> ke List<String>
    final jsonList = connections.map((e) => jsonEncode(e)).toList();
    await pref.setStringList(storageConnections, jsonList);
  }

  /// Ambil list koneksi (array)
  static Future<List<Map<String, dynamic>>> getConnections(
      String storageConnections) async {
    final pref = await SharedPreferences.getInstance();
    final jsonList = pref.getStringList(storageConnections) ?? [];
    // ubah kembali List<String> → List<Map>
    return jsonList.map((e) => jsonDecode(e) as Map<String, dynamic>).toList();
  }

  /// Tambahkan koneksi baru ke list yang sudah ada
  static Future<void> addConnection(
    Map<String, dynamic> newConn,
    String storageConnections,
  ) async {
    final pref = await SharedPreferences.getInstance();
    final jsonList = pref.getStringList(storageConnections) ?? [];

    // decode semua data lama
    final connections =
        jsonList.map((e) => jsonDecode(e) as Map<String, dynamic>).toList();

    final newIp = newConn['ip'];

    // cek apakah sudah ada IP yang sama
    final existingIndex = connections.indexWhere((conn) => conn['ip'] == newIp);

    if (existingIndex != -1) {
      // kalau sudah ada → update data lama
      connections[existingIndex] = newConn;
    } else {
      // kalau belum ada → tambahkan
      connections.add(newConn);
    }

    // simpan ulang ke SharedPreferences
    final encoded = connections.map((conn) => jsonEncode(conn)).toList();

    await pref.setStringList(storageConnections, encoded);
  }

  /// Simpan list koneksi (misal Storage_Connection, Client_Connection, dsb)
  static Future<void> saveConnections(
      String key, List<dynamic> connections) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(connections);
    await prefs.setString(key, encoded);
  }

  /// Hapus semua koneksi
  static Future<void> clearConnections(String storageConnections) async {
    final pref = await SharedPreferences.getInstance();
    await pref.remove(storageConnections);
  }
}
