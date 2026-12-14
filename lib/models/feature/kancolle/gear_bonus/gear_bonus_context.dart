// 装備ボーナスの計算に使うマスターデータ (ゲームのデータ) と、説明の文章。

import 'package:conning_tower/models/data/kcsapi/start2/get_data_entity.dart';
import 'package:conning_tower/providers/gear_bonus_provider.dart';

import 'gear_bonus_engine.dart';
import 'gear_fit.dart';

/// api_mst_shipupgrade の (api_current_ship_id, api_original_ship_id)。ゲームのデータを読んだときに入れる
List<(int, int)> shipUpgradeOriginals = const [];

/// api_mst_shipupgrade (JSON の一覧) から取り出す
List<(int, int)> parseShipUpgradeOriginals(Object? raw) {
  if (raw is! List) return const [];
  int v(Object? x) => x is num ? x.toInt() : 0;
  return [
    for (final e in raw)
      if (e is Map) (v(e['api_current_ship_id']), v(e['api_original_ship_id'])),
  ];
}

/// マスターデータとボーナスの表をまとめたもの
class GearBonusContext {
  GearBonusContext._(this.bonus, this.shipMasters, this.gearMasters, this.forms, this._shipSource);

  final GearBonusData bonus;
  final Map<int, BonusShipMaster> shipMasters;
  final Map<int, BonusGearMaster> gearMasters;
  final ShipForms forms;
  final Object? _shipSource;

  static GearBonusContext? _last;
  static Object? _lastGears;

  /// ゲームのマスターデータとボーナスの表から作る (同じものなら前に作ったものを使う)
  static GearBonusContext of(
    GearBonusData bonus,
    Map<int, GetDataApiDataApiMstShipEntity>? shipInfo,
    Map<int, GetDataApiDataApiMstSlotitemEntity>? slotItemInfo,
  ) {
    final last = _last;
    if (last != null && identical(last.bonus, bonus) && identical(last._shipSource, shipInfo) && identical(_lastGears, slotItemInfo)) {
      return last;
    }
    final ships = <int, BonusShipMaster>{
      for (final s in (shipInfo ?? const <int, GetDataApiDataApiMstShipEntity>{}).values)
        if (ShipForms.isRegularShipId(s.apiId))
          s.apiId: BonusShipMaster(
            id: s.apiId,
            name: s.apiName,
            stype: s.apiStype,
            ctype: s.apiCtype,
            afterShipId: int.tryParse(s.apiAftershipid ?? '') ?? 0,
          ),
    };
    final gears = <int, BonusGearMaster>{
      for (final g in (slotItemInfo ?? const <int, GetDataApiDataApiMstSlotitemEntity>{}).values)
        if (g.apiId < 1500) g.apiId: gearMasterOf(g),
    };
    final forms = ShipForms.build(ships.values.toList(), shipUpgradeOriginals);
    _lastGears = slotItemInfo;
    return _last = GearBonusContext._(bonus, ships, gears, forms, shipInfo);
  }

  /// テストなどで、マスターデータを直接渡して作る
  static GearBonusContext fromMasters(GearBonusData bonus, List<BonusShipMaster> ships, List<BonusGearMaster> gears,
          [List<(int, int)> upgrades = const []]) =>
      GearBonusContext._(bonus, {for (final s in ships) s.id: s}, {for (final g in gears) g.id: g}, ShipForms.build(ships, upgrades), null);

  static BonusGearMaster gearMasterOf(GetDataApiDataApiMstSlotitemEntity g) => BonusGearMaster(
        id: g.apiId,
        name: g.apiName,
        type: [for (final t in g.apiType) (t as num).toInt()],
        stats: {
          'houg': g.apiHoug,
          'raig': g.apiRaig,
          'tyku': g.apiTyku,
          'tais': g.apiTais,
          'saku': g.apiSaku,
          'houm': g.apiHoum,
          'houk': g.apiHouk,
          'souk': g.apiSouk,
          'leng': g.apiLeng,
          'baku': g.apiBaku,
          'luck': g.apiLuck,
          'taik': g.apiTaik,
        },
      );

  String shipName(int id) => shipMasters[id]?.name ?? '#$id';
  String gearName(int id) => gearMasters[id]?.name ?? '#$id';

  BonusShip? bonusShip(int masterId) {
    final m = shipMasters[masterId];
    if (m == null) return null;
    return BonusShip(
      masterId: masterId,
      name: m.name,
      classId: m.ctype,
      stype: m.stype,
      originId: forms.origin(masterId),
      nation: nationOfClass(m.ctype, bonus.countries),
      remodelGroup: forms.group(masterId),
    );
  }

  FitShip? fitShip(int masterId, {int level = 1}) {
    final m = shipMasters[masterId];
    if (m == null) return null;
    return FitShip(masterId: masterId, stype: m.stype, ctype: m.ctype, married: level >= 100);
  }

  /// 装備ボーナスの合計 ([pieces] は (装備 ID, ★))
  Map<String, num> totals(int shipMasterId, List<(int, int)> pieces) {
    final ship = bonusShip(shipMasterId);
    if (ship == null) return const {};
    return gearBonusTotals(bonus.table, ship, [
      for (final (id, stars) in pieces)
        if (gearMasters[id] != null) GearPiece(gearMasters[id]!, stars),
    ]);
  }

  /// その装備を ★[stars] で [count] 個積んだときの装備ボーナス (ほかの装備はなし)
  Map<String, num> bonusWith(int shipMasterId, int gearId, {int stars = 0, int count = 1}) =>
      totals(shipMasterId, [for (var i = 0; i < count; i++) (gearId, stars)]);

  /// その艦にその装備のボーナスの定義があるか
  List<({String key, Map def})> rules(int shipMasterId, int gearId) {
    final ship = bonusShip(shipMasterId);
    final gear = gearMasters[gearId];
    if (ship == null || gear == null) return const [];
    return gearBonusRules(bonus.table, ship, gear);
  }

  // ---- 説明の文章 ----

  static String _number(num v) => v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1);

  /// 能力値の並び (火力+2 対空+1)
  static String statsText(Map values) {
    final parts = <String>[];
    for (final key in kBonusStats) {
      final v = values[key];
      if (v is! num || v == 0) continue;
      final name = kBonusStatNames[key]!;
      parts.add('$name${v > 0 ? '+' : '−'}${_number(v.abs())}');
    }
    return parts.join(' ');
  }

  /// 一緒に積む装備の名前 (synergyGears の名前から)
  String synergyLabel(String flag) {
    const known = {
      'surfaceRadar': '水上電探',
      'airRadar': '対空電探',
      'highAccuracyRadar': '命中8以上の電探',
      'aaMachineGun': '対空機銃',
      'rotorcraft': '回転翼機',
      'helicopter': '哨戒ヘリ',
    };
    if (flag.endsWith('Nonexist')) return '${synergyLabel(flag.substring(0, flag.length - 8))}がない';
    final k = known[flag];
    if (k != null) return k;
    final ids = (bonus.table['synergyGears'] as Map?)?['${flag}Ids'];
    if (ids is List && ids.isNotEmpty) {
      final names = [for (final id in ids) if (id is num) gearName(id.toInt())];
      final minStars = (bonus.table['synergyGears'] as Map?)?['${flag}MinStars'];
      final star = minStars is num && minStars > 0 ? '(★${minStars.toInt()}以上)' : '';
      if (names.length <= 2) return '${names.join('・')}$star';
      return '${names.first}など${names.length}種$star';
    }
    return flag;
  }

  String _remodelName(BonusShip ship, num index) {
    final group = ship.remodelGroup;
    final i = index.toInt();
    return i >= 0 && i < group.length ? shipName(group[i]) : '$i段階目の改装';
  }

  /// ボーナスの定義1つの説明 (条件と中身)
  List<String> describe(Map def, BonusShip ship) {
    final conditions = <String>[];
    if (def['remodel'] is num && def['remodel'] != 0) conditions.add('${_remodelName(ship, def['remodel'] as num)}から');
    if (def['remodelCap'] is num) conditions.add('${_remodelName(ship, def['remodelCap'] as num)}まで');
    if (def['minStars'] is num) conditions.add('★${def['minStars']}以上');
    if (def['minCount'] is num) conditions.add('${def['minCount']}つ以上積んだとき');
    if (def['distinctGears'] is List) {
      final names = [for (final id in def['distinctGears'] as List) if (id is num) gearName(id.toInt())];
      conditions.add('${names.length > 1 ? '${names.first}などと合わせて' : ''}1回だけ');
    }
    final head = conditions.isEmpty ? '' : '${conditions.join('・')}: ';
    final lines = <String>[];
    if (def['single'] is Map) lines.add('${head}1つでも ${statsText(def['single'] as Map)}');
    if (def['multiple'] is Map) {
      final cap = def['countCap'] is num ? ' (${def['countCap']}つまで)' : '';
      lines.add('${head}1つごとに ${statsText(def['multiple'] as Map)}$cap');
    }
    final synergy = def['synergy'];
    final synergies = synergy is List ? synergy.whereType<Map>().toList() : (synergy is Map ? [synergy] : const <Map>[]);
    for (final s in synergies) {
      final flags = [for (final f in (s['flags'] as List? ?? const [])) synergyLabel('$f')];
      final withText = '$head${flags.join('と')}と一緒なら';
      if (s['single'] is Map) lines.add('$withText ${statsText(s['single'] as Map)}');
      if (s['multiple'] is Map) {
        final cap = s['countCap'] is num ? ' (${s['countCap']}つまで)' : '';
        lines.add('$withText 1つごとに ${statsText(s['multiple'] as Map)}$cap');
      }
      if (s['distinct'] is Map) lines.add('$withText ${statsText(s['distinct'] as Map)} (1回だけ)');
      if (s['byCount'] is Map) {
        final byCount = s['byCount'] as Map;
        final gear = '${byCount['gear']}' == 'this' ? 'この装備' : synergyLabel('${byCount['gear']}');
        final parts = [
          for (final e in byCount.entries)
            if (int.tryParse('${e.key}') != null && e.value is Map) '${e.key}つで ${statsText(e.value as Map)}',
        ];
        lines.add('$withText ($gearが) ${parts.join(' / ')}');
      }
      if (s['byStars'] is Map) {
        final byStars = s['byStars'] as Map;
        final gearId = byStars['gearId'];
        final gear = gearId is num ? gearName(gearId.toInt()) : 'その装備';
        final parts = [
          for (final e in byStars.entries)
            if (int.tryParse('${e.key}') != null && e.value is Map) '★${e.key}以上で ${statsText(e.value as Map)}',
        ];
        lines.add('$withText ($gear) ${parts.join(' / ')}');
      }
    }
    if (def['speedCap'] is num) lines.add('速力の上がり方は最大で${def['speedCap']}まで');
    return lines;
  }

  /// その艦にその装備で付くボーナスの説明 (定義ごと)
  List<String> describeFor(int shipMasterId, int gearId) {
    final ship = bonusShip(shipMasterId);
    if (ship == null) return const [];
    return [for (final r in rules(shipMasterId, gearId)) ...describe(r.def, ship)];
  }

  /// 装備ごとの、ボーナスが付く艦 (説明が同じ艦をまとめる)。[shipIds] を指定すると、その艦だけ
  List<({List<String> lines, List<int> shipIds})> shipsWithBonus(int gearId, {Iterable<int>? shipIds}) {
    final gear = gearMasters[gearId];
    if (gear == null || !gearHasBonusEntry(bonus.table, gear)) return const [];
    final groups = <String, ({List<String> lines, List<int> shipIds})>{};
    for (final id in shipIds ?? shipMasters.keys) {
      final ship = bonusShip(id);
      if (ship == null) continue;
      final rules = gearBonusRules(bonus.table, ship, gear);
      if (rules.isEmpty) continue;
      final lines = [for (final r in rules) ...describe(r.def, ship)];
      if (lines.isEmpty) continue;
      final key = lines.join('\n');
      (groups[key] ??= (lines: lines, shipIds: <int>[])).shipIds.add(id);
    }
    return groups.values.toList()..sort((a, b) => b.shipIds.length.compareTo(a.shipIds.length));
  }
}
