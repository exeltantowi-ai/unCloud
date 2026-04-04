import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:uncloud_app/components/session.dart';

import 'package:uncloud_app/components/shared.dart';

class DashboardConnection {
  int id;
  String ipServer;
  int port;
  String imei;
  String deviceName;
  String createdDate;
  String? updatedDate;
  String userID;

  DashboardConnection({
    required this.id,
    required this.ipServer,
    required this.port,
    required this.imei,
    required this.deviceName,
    required this.createdDate,
    required this.updatedDate,
    required this.userID,
  });

  static Future<List<DashboardConnection>> getDashboardConnection() async {
    Uri uri = getUrl(pathUrl: '/dashboard');
    final apiResult = await http.get(
      uri,
      headers: {
        "Content-Type": "application/json",
        "Authorization": "Bearer ${await Preference.getToken()}",
      },
    );

    var jsonObject = json.decode(apiResult.body);
    List<dynamic> list = (jsonObject as Map<String, dynamic>)['data'];
    List<DashboardConnection> dashboardConnectionList = [];
    for (int i = 0; i < list.length; i++) {
      dashboardConnectionList.add(DashboardConnection(
        deviceName: list[i]["device_name"],
        port: list[i]["port"],
        imei: list[i]["imei"],
        ipServer: list[i]["ip_server"],
        id: list[i]["ID"],
        userID: list[i]["user_id"],
        updatedDate: list[i]["updated_date"],
        createdDate: list[i]["created_date"],
      ));
    }
    return dashboardConnectionList;
  }

  static Future<String> createDashboardConnection(
      DashboardConnection req) async {
    Map bodyData = {
      "ip_server": req.ipServer,
      "port": req.port,
      "imei": req.imei,
      "device_name": req.deviceName,
    };
    var body = json.encode(bodyData);

    Uri uri = getUrl(pathUrl: '/dashboard');
    var response = await http.post(uri,
        headers: {
          "Content-Type": "application/json",
          "Authorization": "Bearer ${await Preference.getToken()}",
        },
        body: body);

    var jsonObj = json.decode(response.body);
    dynamic message = (jsonObj as Map<String, dynamic>)['message'];
    return message == null ? "" : message.toString();
  }

  static Future<String> deleteDashboardConnection(
      DashboardConnection req) async {
    Map bodyData = {
      "ip_server": req.ipServer,
      "port": req.port,
      "imei": req.imei,
      "device_name": req.deviceName
    };
    var body = json.encode(bodyData);

    Uri uri = getUrl(pathUrl: '/dashboard');
    var response = await http.delete(uri,
        headers: {
          "Content-Type": "application/json",
          "Authorization": "Bearer ${await Preference.getToken()}",
        },
        body: body);

    var jsonObj = json.decode(response.body);
    dynamic message = (jsonObj as Map<String, dynamic>)['message'];
    return message == null ? "" : message.toString();
  }
}
