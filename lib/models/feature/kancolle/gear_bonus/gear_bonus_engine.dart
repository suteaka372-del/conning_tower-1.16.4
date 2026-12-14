// 装備ボーナス (ステータス画面に出る、特定の艦にだけ付く補正) の計算。
// KC3Kai (MIT License, https://github.com/KC3Kai/KC3Kai) の
//   src/library/objects/Gear.js の accumulateShipBonusGear / equipmentTotalStatsOnShipBonus、
//   src/library/modules/RemodelDb.js (改装の系統)、src/library/modules/Meta.js の countryCtypeMap (艦型 → 国)
// を Dart に移したもの。ボーナスの表そのもの (GearBonus.js) は gear_bonus_data.dart で読み込む。

import 'dart:math';

/// 表に出てくる能力値 (KC3Kai / ゲームの api 名)
const List<String> kBonusStats = ['houg', 'raig', 'tyku', 'tais', 'saku', 'houm', 'houk', 'souk', 'leng', 'soku', 'baku'];

/// 能力値の日本語名
const Map<String, String> kBonusStatNames = {
  'houg': '火力',
  'raig': '雷装',
  'tyku': '対空',
  'tais': '対潜',
  'saku': '索敵',
  'houm': '命中',
  'houk': '回避',
  'souk': '装甲',
  'leng': '射程',
  'soku': '速力',
  'baku': '爆装',
};

/// 装備のマスターデータ (ボーナスの判定に使う分だけ)
class BonusGearMaster {
  const BonusGearMaster({required this.id, required this.name, required this.type, this.stats = const {}});

  final int id;
  final String name;

  /// api_type (5つの数)
  final List<int> type;

  /// 素の性能 (api 名 → 値)
  final Map<String, int> stats;

  int stat(String key) => stats[key] ?? 0;
  int get type1 => type.length > 1 ? type[1] : 0;
  int get type2 => type.length > 2 ? type[2] : 0;
  int get type3 => type.length > 3 ? type[3] : 0;

  static const _radarTypes = [12, 13, 93];

  /// 水上電探 (KC3Kai: 索敵 5 以上の電探)
  bool get isSurfaceRadar => _radarTypes.contains(type2) && stat('saku') > 4;

  /// 対空電探 (対空 2 以上の電探)
  bool get isAirRadar => _radarTypes.contains(type2) && stat('tyku') > 1;

  /// 命中 3 以上の電探
  bool get isHighAccuracyRadar => _radarTypes.contains(type2) && stat('houm') > 2;

  /// 爆戦 (戦闘爆撃機)。名前や数値では決まらず、ID で決まっている
  bool get isFighterBomber => const [7, 57].contains(type2) && const [60, 154, 219, 447, 487].contains(id);
}

/// 艦のマスターデータ (ボーナスの判定に使う分だけ)
class BonusShipMaster {
  const BonusShipMaster({
    required this.id,
    required this.name,
    required this.stype,
    required this.ctype,
    this.afterShipId = 0,
  });

  final int id;
  final String name;
  final int stype;
  final int ctype;

  /// 改装後の艦 (0 = なし)
  final int afterShipId;
}

/// 改装の系統。KC3Kai の RemodelDb.mkDb と同じ求め方:
/// 「どの艦の改装先にもなっていない艦」(と api_mst_shipupgrade の api_original_ship_id) を元の艦とし、改装先をたどる
class ShipForms {
  ShipForms._(this.originOf, this.groups);

  /// 艦 → 元の艦
  final Map<int, int> originOf;

  /// 元の艦 → 系統 (元の艦から改装の順に。改装が一周するものは一周まで)
  final Map<int, List<int>> groups;

  /// [ships] はマスターデータの順。[upgradeOriginals] は api_mst_shipupgrade の (api_current_ship_id, api_original_ship_id) をその順に
  factory ShipForms.build(List<BonusShipMaster> ships, [List<(int current, int original)> upgradeOriginals = const []]) {
    final remodelTo = <int, int>{};
    final shipIds = <int>[];
    final targets = <int>{};
    for (final s in ships) {
      if (!isRegularShipId(s.id)) continue;
      shipIds.add(s.id);
      if (s.afterShipId > 0) {
        remodelTo[s.id] = s.afterShipId;
        targets.add(s.afterShipId);
      }
    }
    final originals = [for (final id in shipIds) if (!targets.contains(id)) id];
    for (final (current, original) in upgradeOriginals) {
      if (current == 0) continue;
      if (!originals.contains(original)) originals.add(original);
    }
    final originOf = <int, int>{};
    final groups = <int, List<int>>{};
    for (final x in originals) {
      final group = [x];
      var cur = x;
      while (remodelTo[cur] != null && !group.contains(remodelTo[cur])) {
        cur = remodelTo[cur]!;
        group.add(cur);
      }
      groups[x] = group;
      for (final y in group) {
        originOf[y] = x;
      }
    }
    return ShipForms._(originOf, groups);
  }

  /// 艦娘 (深海棲艦ではない) の ID か
  static bool isRegularShipId(int id) => id > 0 && id <= 1500;

  int? origin(int shipId) => originOf[shipId];

  /// 同じ艦娘の系統 (元の艦から順に)
  List<int> group(int shipId) {
    final o = originOf[shipId];
    return o == null ? const [] : groups[o] ?? const [];
  }

  /// 系統の中で何番目の改装か (元の艦 = 0。分からなければ -1)
  int remodelIndex(int shipId) => group(shipId).indexOf(shipId);
}

/// ボーナスの判定に使う艦の情報
class BonusShip {
  const BonusShip({
    required this.masterId,
    required this.name,
    required this.classId,
    required this.stype,
    required this.originId,
    required this.nation,
    this.remodelGroup = const [],
  });

  final int masterId;
  final String name;
  final int classId;
  final int stype;

  /// 元の艦 (改装前)
  final int? originId;

  /// 国 (KC3Kai の名前: Japan, UnitedStates, …)
  final String nation;

  /// 同じ艦娘の系統
  final List<int> remodelGroup;

  int get remodelIndex => remodelGroup.indexOf(masterId);
}

/// 艦型 → 国 (KC3Kai の countryCtypeMap。知らない艦型は日本)
String nationOfClass(int ctype, Map<String, List<int>> countryMap) {
  for (final e in countryMap.entries) {
    if (e.value.contains(ctype)) return e.key;
  }
  return 'Japan';
}

/// 国の日本語名
const Map<String, String> kNationNames = {
  'Japan': '日本',
  'UnitedStates': 'アメリカ',
  'UnitedKingdom': 'イギリス',
  'Italy': 'イタリア',
  'Netherlands': 'オランダ',
  'Australia': 'オーストラリア',
  'Sweden': 'スウェーデン',
  'Germany': 'ドイツ',
  'France': 'フランス',
  'Norway': 'ノルウェー',
  'Russia': 'ソ連',
};

/// 積んでいる装備1つ
class GearPiece {
  const GearPiece(this.master, [this.stars = 0]);

  final BonusGearMaster master;
  final int stars;
}

int _int(Object? v) => v is num ? v.toInt() : 0;
num _num(Object? v) => v is num ? v : 0;
List<int>? _ints(Object? v) => v is List ? [for (final x in v) if (x is num) x.toInt()] : null;

/// 計算の途中の数え上げ (KC3Kai は表を作り直して数を書き込むが、ここでは表を変えずに別に持つ)
class _Counters {
  _Counters(this.table) {
    final sg = table['synergyGears'];
    if (sg is Map) {
      for (final e in sg.entries) {
        if (e.value is num) synergy['${e.key}'] = e.value as num;
      }
    }
  }

  final Map<String, dynamic> table;
  final Map<String, num> synergy = {};
  final Map<String, int> count = {};
  final Map<String, List<int>> starsDist = {};

  Map? get _synergyDefs => table['synergyGears'] is Map ? table['synergyGears'] as Map : null;

  void _addTo(String key, int stars) {
    final def = table[key];
    if (def is! Map) return;
    if (def['count'] is num) count[key] = (count[key] ?? _int(def['count'])) + 1;
    if (def['starsDist'] is List) {
      final dist = starsDist[key] ??= List.filled(11, 0);
      dist[stars.clamp(0, 10)] += 1;
    }
  }

  /// KC3Kai の accumulateShipBonusGear
  void accumulate(GearPiece piece) {
    final gear = piece.master;
    final defs = _synergyDefs;
    if (defs != null) {
      for (final e in defs.entries) {
        final key = '${e.key}';
        if (!key.endsWith('Ids') || e.value is! List) continue;
        switch (key) {
          case 'surfaceRadarIds':
            if (gear.isSurfaceRadar) synergy['surfaceRadar'] = (synergy['surfaceRadar'] ?? 0) + 1;
          case 'airRadarIds':
            if (gear.isAirRadar) synergy['airRadar'] = (synergy['airRadar'] ?? 0) + 1;
          case 'highAccuracyRadarIds':
            // KC3Kai: 命中 8 以上の電探 (isHighAccuracyRadar とは別の決め方)
            if (gear.type1 == 8 && gear.stat('houm') >= 8) {
              synergy['highAccuracyRadar'] = (synergy['highAccuracyRadar'] ?? 0) + 1;
            }
          case 'rotorcraftIds':
            if (gear.type2 == 25) synergy['rotorcraft'] = (synergy['rotorcraft'] ?? 0) + 1;
          case 'aaMachineGunIds':
            if (gear.type2 == 21) synergy['aaMachineGun'] = (synergy['aaMachineGun'] ?? 0) + 1;
          default:
            final base = key.substring(0, key.length - 3);
            if ((e.value as List).contains(gear.id)) {
              final minStars = _int(defs['${base}MinStars']);
              if (minStars > 0 && piece.stars < minStars) break;
              synergy[base] = (synergy[base] ?? 0) + 1;
              if ((synergy['${base}Nonexist'] ?? 0) != 0) synergy['${base}Nonexist'] = 0;
            }
        }
      }
    }
    _addTo('${gear.id}', piece.stars);
    if (gear.type.isNotEmpty) {
      _addTo('t2_${gear.type2}', piece.stars);
      _addTo('t3_${gear.type3}', piece.stars);
    }
  }

  int countOf(String key) => count[key] ?? _int((table[key] as Map?)?['count']);
}

/// 装備ボーナスの合計 (能力値 → 値)。[pieces] は補強増設も含めた、積んでいる装備すべて
Map<String, num> gearBonusTotals(Map<String, dynamic> table, BonusShip ship, List<GearPiece> pieces,
    {List<String> stats = kBonusStats}) {
  return {
    for (final stat in stats)
      if (_statTotal(table, ship, pieces, stat) case final v when v != 0) stat: v,
  };
}

/// KC3Kai の equipmentTotalStatsOnShipBonus (能力値1つ分。数え上げは毎回作り直す)
num _statTotal(Map<String, dynamic> table, BonusShip ship, List<GearPiece> pieces, String apiName) {
  if (pieces.isEmpty) return 0;
  final c = _Counters(table);
  for (final p in pieces) {
    c.accumulate(p);
  }
  num total = 0;

  void apply(Map def, String gearKey) {
    if (!shipMatchesBonusDef(def, ship)) return;
    if (def['distinctGears'] is List) {
      final key = 'countOnceIds${(def['distinctGears'] as List).join('_')}';
      c.synergy[key] = (c.synergy[key] ?? 0) + 1;
      if (c.synergy[key]! > 1) return;
    }
    var gearCount = c.countOf(gearKey);
    final dist = c.starsDist[gearKey];
    final minStars = _int(def['minStars']);
    if (minStars > 0 && (table[gearKey] as Map?)?['starsDist'] is List) {
      gearCount = 0;
      for (var s = minStars; s <= 10; s++) {
        gearCount += dist?[s] ?? 0;
      }
      if (gearCount == 0) return;
    }
    final minCount = _int(def['minCount']);
    if (minCount > 0) {
      var required = gearCount;
      if (def['distinctGears'] is List) {
        required = 0;
        for (final id in def['distinctGears'] as List) {
          required += c.countOf('$id');
        }
      }
      if (required < minCount) return;
    }
    if (def['single'] is Map) total += _num((def['single'] as Map)[apiName]);
    if (def['multiple'] is Map) {
      final cap = _int(def['countCap']);
      total += _num((def['multiple'] as Map)[apiName]) * (cap > 0 ? min(cap, gearCount) : gearCount);
    }
    final synergy = def['synergy'];
    void applySynergy(Map s) {
      final flags = [for (final f in (s['flags'] as List? ?? const [])) '$f'];
      if (!flags.every((f) => (c.synergy[f] ?? 0) > 0)) return;
      if (s['single'] is Map) total += _num((s['single'] as Map)[apiName]);
      if (s['multiple'] is Map) {
        final countFlag = s['countFlag'];
        final amount = countFlag is num ? (c.synergy[flags[countFlag.toInt()]] ?? 0) : gearCount;
        final cap = _int(s['countCap']);
        total += _num((s['multiple'] as Map)[apiName]) * (cap > 0 ? min(cap, amount) : amount);
      }
      if (s['distinct'] is Map) {
        final key = '${flags.join('_')}Applied';
        c.synergy[key] = (c.synergy[key] ?? 0) + 1;
        if (c.synergy[key]! < 2) total += _num((s['distinct'] as Map)[apiName]);
      }
      if (s['byCount'] is Map) {
        final byCount = s['byCount'] as Map;
        final gearName = '${byCount['gear']}';
        final amount = gearName == 'this' ? gearCount : (c.synergy[gearName] ?? 0);
        final values = byCount['${amount.toInt()}'];
        if (byCount['distinct'] == true) {
          final key = '${flags.join('_')}Applied';
          c.synergy[key] = (c.synergy[key] ?? 0) + 1;
          if (c.synergy[key]! < 2 && values is Map) total += _num(values[apiName]);
        } else if (values is Map) {
          total += _num(values[apiName]);
        }
      }
      if (s['byStars'] is Map) {
        final byStars = s['byStars'] as Map;
        final starDist = c.starsDist['${byStars['gearId']}'] ?? const <int>[];
        int countFrom(int from, [int to = 11]) {
          var n = 0;
          for (var i = from; i < to && i < starDist.length; i++) {
            n += starDist[i];
          }
          return n;
        }

        final isMultiple = byStars['multiple'] == true;
        final countCap = byStars['countCap'] is num ? _int(byStars['countCap']) : 1 << 30;
        final lessStars = _int(byStars['noStarsLessThan']);
        if (lessStars == 0 || countFrom(0, lessStars) == 0) {
          for (final e in byStars.entries) {
            final minStars = int.tryParse('${e.key}');
            if (minStars == null || e.value is! Map) continue;
            final n = countFrom(minStars);
            if (n > 0) total += _num((e.value as Map)[apiName]) * min(countCap, isMultiple ? n : 1);
          }
        }
      }
    }

    if (synergy is List) {
      for (final s in synergy) {
        if (s is Map) applySynergy(s);
      }
    } else if (synergy is Map) {
      applySynergy(synergy);
    }
    if (def['speedCap'] is num && apiName == 'soku') total = min(_num(def['speedCap']), total);
  }

  for (final key in table.keys) {
    final info = table[key];
    if (info is! Map || c.countOf(key) <= 0) continue;
    for (final def in bonusDefsForShip(info, ship)) {
      apply(def, key);
    }
  }
  return total;
}

/// 装備1種類 (表の1項目) のうち、その艦に関係する定義 (艦型・国・艦ごと)。艦の条件はまだ見ていない
List<Map> bonusDefsForShip(Map info, BonusShip ship) {
  final out = <Map>[];
  void addAll(Object? v) {
    if (v is List) {
      for (final d in v) {
        if (d is Map) out.add(d);
      }
    } else if (v is Map) {
      out.add(v);
    }
  }

  final byClass = info['byClass'];
  if (byClass is Map) {
    var v = byClass['${ship.classId}'];
    // 同じボーナスの別の艦型を指している
    if (v != null && v is! Map && v is! List) v = byClass['$v'];
    addAll(v);
  }
  final byNation = info['byNation'];
  if (byNation is Map) {
    var v = byNation[ship.nation];
    if (v is String) v = byNation[v];
    if (v is num && byClass is Map) v = byClass['${v.toInt()}'];
    addAll(v);
  }
  addAll(info['byShip']);
  return out;
}

/// 艦の条件 (艦・元の艦・艦型・艦種・改装段階) を満たすか
bool shipMatchesBonusDef(Map def, BonusShip ship) {
  bool inList(String key, int? value) => _ints(def[key])?.contains(value) ?? true;
  bool notInList(String key, int? value) => !(_ints(def[key])?.contains(value) ?? false);
  if (!inList('ids', ship.masterId) || !notInList('excludes', ship.masterId)) return false;
  if (!inList('origins', ship.originId) || !notInList('excludeOrigins', ship.originId)) return false;
  if (!inList('classes', ship.classId) || !notInList('excludeClasses', ship.classId)) return false;
  if (!inList('stypes', ship.stype) || !notInList('excludeStypes', ship.stype)) return false;
  final remodel = def['remodel'];
  final remodelCap = def['remodelCap'];
  if ((remodel is num && remodel != 0) || remodelCap is num) {
    final index = ship.remodelIndex;
    if (remodel is num && index < remodel) return false;
    if (remodelCap is num && index > remodelCap) return false;
  }
  return true;
}

/// その艦に付く可能性のある、ある装備のボーナスの定義 (艦の条件を満たすものだけ)。
/// 装備そのものの項目と、装備の種類 (t2_ / t3_) の項目の両方を見る
List<({String key, Map def})> gearBonusRules(Map<String, dynamic> table, BonusShip ship, BonusGearMaster gear) {
  final out = <({String key, Map def})>[];
  for (final key in ['${gear.id}', 't2_${gear.type2}', 't3_${gear.type3}']) {
    final info = table[key];
    if (info is! Map || info['count'] is! num) continue;
    for (final def in bonusDefsForShip(info, ship)) {
      if (shipMatchesBonusDef(def, ship)) out.add((key: key, def: def));
    }
  }
  return out;
}

/// その装備にボーナスの項目があるか (表に載っているか)
bool gearHasBonusEntry(Map<String, dynamic> table, BonusGearMaster gear) =>
    ['${gear.id}', 't2_${gear.type2}', 't3_${gear.type3}'].any((k) => table[k] is Map && (table[k] as Map)['count'] is num);
