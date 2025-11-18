import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:uncloud_app/components/shared.dart';

class LoginModel {
  String accessToken;
  String refreshToken;
  bool status = false;

  LoginModel({
    required this.accessToken,
    required this.refreshToken,
    this.status = false,
  });

  static Future<LoginModel> login(String idToken) async {
    Uri uri = getUrl(pathUrl: '/login');

    Map bodyData = {
      'id_token': idToken,
    };

    var body = json.encode(bodyData);
    var response = await http.post(uri,
        headers: {
          "Content-Type": "application/json",
        },
        body: body);

    var jsonObj = json.decode(response.body);
    dynamic resultData = (jsonObj as Map<String, dynamic>)['data'];
    LoginModel userData;
    if (response.statusCode == 200) {
      userData = LoginModel(
          accessToken: resultData["access_token"],
          refreshToken: resultData["refresh_token"],
          status: true);
    } else {
      userData = LoginModel(accessToken: "", refreshToken: "", status: false);
    }

    return userData;
  }

  static Future<LoginModel> refresh(String idToken) async {
    Uri uri = getUrl(pathUrl: '/refresh');

    Map bodyData = {
      'refresh_token': idToken,
    };

    var body = json.encode(bodyData);
    var response = await http.post(uri,
        headers: {
          "Content-Type": "application/json",
        },
        body: body);

    var jsonObj = json.decode(response.body);
    dynamic resultData = (jsonObj as Map<String, dynamic>)['data'];
    LoginModel userData;
    if (response.statusCode == 200) {
      userData = LoginModel(
          accessToken: resultData["access_token"],
          refreshToken: resultData["refresh_token"],
          status: true);
    } else {
      userData = LoginModel(accessToken: "", refreshToken: "", status: false);
    }

    return userData;
  }
}
