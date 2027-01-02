import 'package:conning_tower/main.dart';
import 'package:conning_tower/models/net_log.dart';
import 'package:http/http.dart' as http;

/// アプリ全体で使う、ゲームの通信の記録
final NetLog netLog = NetLog(
  load: () => localStorage.getString('KC_NET_LOG'),
  save: (json) => localStorage.setString('KC_NET_LOG', json),
);

/// アプリ自身がデータを取りに行く。ゲームの通信と重なったかを後で見分けられるように、動いている間を覚えておく
Future<http.Response> trackedGet(Uri url) => AppTraffic.instance.track(() => http.get(url));
