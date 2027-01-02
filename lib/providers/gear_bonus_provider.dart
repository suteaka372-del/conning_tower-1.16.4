import 'dart:convert';
import 'dart:io';

import 'package:conning_tower/main.dart';
import 'package:conning_tower/models/feature/kancolle/gear_bonus/js_literal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:conning_tower/providers/net_log.dart';

/// 装備ボーナス・隠れた補正のデータ (KC3Kai, MIT License)
class GearBonusData {
  const GearBonusData({required this.table, required this.gunfit, required this.countries, this.fetchedAt, this.bundled = false});

  /// GearBonus.js の表 (装備 ID / t2_ / t3_ → 定義、synergyGears)
  final Map<String, dynamic> table;

  /// gunfit.json (戦艦の主砲ごとの命中の補正)
  final Map<String, dynamic> gunfit;

  /// Meta.js の countryCtypeMap (国 → 艦型)
  final Map<String, List<int>> countries;

  /// 取得した日 (YYYY-MM-DD)
  final String? fetchedAt;

  /// アプリに同梱した分 (まだ取得できていない)
  final bool bundled;

  static GearBonusData fromJson(Map json, {bool bundled = false}) => GearBonusData(
        table: Map<String, dynamic>.from(json['table'] as Map),
        gunfit: Map<String, dynamic>.from(json['gunfit'] as Map),
        countries: {
          for (final e in (json['countries'] as Map).entries)
            '${e.key}': [for (final v in e.value as List) (v as num).toInt()],
        },
        fetchedAt: json['fetchedAt'] as String?,
        bundled: bundled,
      );

  Map<String, dynamic> toJson() => {
        'source': kGearBonusSource,
        'fetchedAt': fetchedAt,
        'table': table,
        'gunfit': gunfit,
        'countries': countries,
      };
}

const String kGearBonusSource = 'KC3Kai (MIT License) https://github.com/KC3Kai/KC3Kai';
const String _kc3Raw = 'https://raw.githubusercontent.com/KC3Kai/KC3Kai/master/src';
const String kGearBonusJsUrl = '$_kc3Raw/library/objects/GearBonus.js';
const String kKc3MetaJsUrl = '$_kc3Raw/library/modules/Meta.js';
const String kKc3GunfitUrl = '$_kc3Raw/data/gunfit.json';
const String _bundledAsset = 'assets/kc3/gear_bonus.json';

/// KC3Kai のファイルから、使う形に直す (表は実行せずにデータとして読む)
GearBonusData parseKc3Sources({required String gearBonusJs, required String metaJs, required String gunfitJson, String? fetchedAt}) {
  final table = parseKc3GearBonus(gearBonusJs);
  final countries = parseKc3CountryMap(metaJs);
  final gunfit = jsonDecode(gunfitJson);
  if (gunfit is! Map || table.length < 50 || countries.isEmpty) throw const FormatException('unexpected KC3Kai data');
  return GearBonusData(table: table, gunfit: Map<String, dynamic>.from(gunfit), countries: countries, fetchedAt: fetchedAt);
}

GearBonusData _parseSourcesInBackground(List<String> args) =>
    parseKc3Sources(gearBonusJs: args[0], metaJs: args[1], gunfitJson: args[2], fetchedAt: args[3]);

GearBonusData _decodeCache(String text) => GearBonusData.fromJson(jsonDecode(text) as Map);

GearBonusData _decodeBundled(String text) => GearBonusData.fromJson(jsonDecode(text) as Map, bundled: true);

/// 装備ボーナスのデータを読む。端末に保存したもの (なければ同梱したもの) を使い、1日たったら KC3Kai から取り直す
class GearBonusLoader {
  GearBonusLoader._();

  static const _maxAge = Duration(days: 1);
  static const _timeout = Duration(seconds: 30);

  static GearBonusData? data;
  static DateTime? checkedAt;
  static String? error;

  /// 状態が変わったら増える
  static final ValueNotifier<int> revision = ValueNotifier(0);

  static Future<void>? _running;

  static bool get loading => _running != null;

  static File get _cacheFile => File(pathUtil.localGearBonusPath);

  static Future<void> load({bool force = false}) {
    final running = _running ??= _load(force).whenComplete(() {
      _running = null;
      revision.value++;
    });
    revision.value++;
    return running;
  }

  static Future<void> _load(bool force) async {
    DateTime? cachedAt;
    try {
      if (data == null && _cacheFile.existsSync()) {
        cachedAt = _cacheFile.lastModifiedSync();
        data = await compute(_decodeCache, await _cacheFile.readAsString());
        checkedAt = cachedAt;
      }
    } catch (e) {
      error = '$e';
    }
    if (data == null) {
      try {
        data = await compute(_decodeBundled, await rootBundle.loadString(_bundledAsset));
      } catch (e) {
        error = '$e';
      }
    }
    revision.value++;
    final last = checkedAt ?? cachedAt;
    if (!force && data?.bundled == false && last != null && DateTime.now().difference(last) < _maxAge) return;
    // 同梱のまま取得に失敗したときは、1時間は取り直さない
    if (!force && data?.bundled == true && checkedAt != null && DateTime.now().difference(checkedAt!) < const Duration(hours: 1)) {
      return;
    }
    try {
      final texts = await Future.wait([_get(kGearBonusJsUrl), _get(kKc3MetaJsUrl), _get(kKc3GunfitUrl)]);
      final now = DateTime.now();
      final date = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final parsed = await compute(_parseSourcesInBackground, [...texts, date]);
      data = parsed;
      checkedAt = now;
      error = null;
      await _cacheFile.parent.create(recursive: true);
      await _cacheFile.writeAsString(jsonEncode(parsed.toJson()));
    } catch (e) {
      // 取れなければ、前のもの (同梱を含む) を使い続ける
      error = '$e';
      checkedAt = DateTime.now();
    }
  }

  static Future<String> _get(String url) async {
    final res = await trackedGet(Uri.parse(url)).timeout(_timeout);
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}: $url');
    return utf8.decode(res.bodyBytes);
  }

  /// テスト用
  @visibleForTesting
  static void setForTest(GearBonusData? value) {
    data = value;
    checkedAt = DateTime.now();
    revision.value++;
  }
}
