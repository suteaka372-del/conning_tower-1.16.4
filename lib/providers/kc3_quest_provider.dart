import 'dart:convert';
import 'dart:io';

import 'package:conning_tower/main.dart';
import 'package:conning_tower/models/feature/kancolle/quest_kc3.dart';
import 'package:flutter/foundation.dart';
import 'package:conning_tower/providers/net_log.dart';

/// KC3改 の任務データをネットから取得して端末に保存する (1日たったら取り直す)。
/// 読み込めたら [kKc3Quests] に入り、ほかの取得元にない任務に使われる
class Kc3QuestLoader {
  Kc3QuestLoader._();

  static const _maxAge = Duration(hours: 24);
  static const _timeout = Duration(seconds: 15);

  /// 取得に失敗したあと、もう一度試すまでの間隔
  static const _retryInterval = Duration(minutes: 5);

  /// 使っているデータを取得した時刻 (まだなければ null)
  static DateTime? updatedAt;

  static String? lastError;

  static DateTime? _lastAttempt;

  /// 新しいデータを使い始めたときに呼ぶ
  static void Function()? onUpdated;

  static Future<void>? _running;

  static File get _file => File(pathUtil.localKc3QuestsPath);

  /// 端末に保存したデータを読み、古ければ ([force] なら必ず) ネットから取り直す
  static Future<void> load({bool force = false}) {
    return _running ??= _load(force).whenComplete(() => _running = null);
  }

  /// 1日たっていたら (または、まだなければ) 取り直す。任務一覧を受け取ったときに呼ぶ
  static void refreshIfStale() {
    if (!questDataIsStale(updatedAt, _lastAttempt, maxAge: _maxAge, retryInterval: _retryInterval)) return;
    load().catchError((_) {});
  }

  static Future<void> _load(bool force) async {
    _lastAttempt = DateTime.now();
    try {
      if (updatedAt == null && _file.existsSync()) {
        await _apply(await _file.readAsString(), _file.lastModifiedSync());
      }
    } catch (e) {
      lastError = '$e';
    }
    final last = updatedAt;
    if (!force && last != null && DateTime.now().difference(last) < _maxAge) return;
    try {
      final response = await trackedGet(Uri.parse(kKc3QuestsUrl)).timeout(_timeout);
      if (response.statusCode != 200) throw HttpException('KC3 quests ${response.statusCode}');
      final text = utf8.decode(response.bodyBytes);
      // 壊れたデータは保存しない
      if (!await _apply(text, DateTime.now())) throw const FormatException('empty KC3 quests');
      final dir = _file.parent;
      if (!dir.existsSync()) dir.createSync(recursive: true);
      await _file.writeAsString(text);
    } catch (e) {
      lastError = '$e';
      if (force) rethrow;
    }
  }

  /// 読めたら使い始めて true
  static Future<bool> _apply(String json, DateTime time) async {
    final quests = await compute(parseKc3Quests, json);
    if (quests.isEmpty) return false;
    applyKc3Quests(quests);
    updatedAt = time;
    lastError = null;
    try {
      onUpdated?.call();
    } catch (_) {}
    return true;
  }

  /// 状態の表示 (KC3改 787件 12/20取得 / 未取得 など)
  static String statusText({required String Function(String ja, String en) text}) {
    final time = updatedAt?.toLocal();
    if (time != null) {
      return text('KC3改 ${kKc3Quests.length}件 (${time.month}/${time.day} 取得)',
          'KC3Kai: ${kKc3Quests.length} (${time.month}/${time.day})');
    }
    if (_running != null) return text('KC3改の任務データを取得中', 'Loading KC3Kai quests');
    return lastError == null
        ? text('KC3改の任務データ: 未取得', 'KC3Kai quests: not loaded')
        : text('KC3改の任務データを取得できませんでした ($lastError)', 'Could not load KC3Kai quests ($lastError)');
  }
}

/// 任務の外部データを取り直す時期か ([lastAttempt] から [retryInterval] たつまでは試し直さない)
bool questDataIsStale(DateTime? updatedAt, DateTime? lastAttempt,
    {required Duration maxAge, required Duration retryInterval, DateTime? now}) {
  now ??= DateTime.now();
  if (updatedAt != null && now.difference(updatedAt) < maxAge) return false;
  return lastAttempt == null || now.difference(lastAttempt) >= retryInterval;
}
