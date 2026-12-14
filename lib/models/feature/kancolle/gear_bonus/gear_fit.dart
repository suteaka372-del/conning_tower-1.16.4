// 隠れた補正 (ステータス画面には出ない、主砲などの「フィット」)。KC3Kai (MIT License) の
//   src/library/objects/Ship.js の shellingGunFitAccuracy (砲撃の命中の補正・過重量の減少) と、
//   同じファイルの攻撃力の計算にある軽巡・ザラ級のフィット (火力の補正)、
//   src/data/gunfit.json (戦艦の主砲ごとの命中の補正)
// を Dart に移したもの。KC3Kai 自身が「確定していない」としている所もそのまま (説明に出す)。

import 'dart:math';

/// 補正を判定する艦
class FitShip {
  const FitShip({required this.masterId, required this.stype, required this.ctype, this.married = false});

  final int masterId;
  final int stype;
  final int ctype;

  /// ケッコンカッコカリ済み (Lv100 以上)
  final bool married;
}

/// 補正の種類
enum FitKind { accuracy, firepower }

/// 補正1つ分の説明 (どの装備で、どの艦に、どれだけ)
class FitNote {
  const FitNote({
    required this.gearIds,
    required this.kind,
    required this.text,
    this.dayValue,
    this.nightValue,
    this.shipLabel = '',
    this.uncertain = false,
  });

  final List<int> gearIds;
  final FitKind kind;

  /// 効果の説明 (例: 命中 +4×√個数)
  final String text;

  /// 1個積んだときの値 (昼・夜。分かるときだけ)
  final double? dayValue;
  final double? nightValue;

  /// 対象の艦の説明 (装備から見るとき用。例: 軽巡・重雷装・練巡)
  final String shipLabel;

  /// KC3Kai でも確かめ切れていない
  final bool uncertain;
}

// 艦種 (api_stype)
const _dd = 2, _cl = 3, _clt = 4, _ca = 5, _cav = 6, _fbb = 8, _bb = 9, _bbv = 10, _av = 16, _ct = 21;

const _classNames = {
  28: '睦月型',
  81: 'タシュケント級',
  87: 'John C.Butler級',
  91: 'Fletcher級',
  82: 'J級',
  41: '阿賀野型',
  52: '大淀型',
  9: '最上型',
  64: 'Zara級',
};

// 軽巡のフィット砲 (14cm・15.2cm 単装/連装、三連装、単装高角砲)
const _clSingle = [4, 11];
const _clTwin = [65, 119, 139];
const _clTwin2 = [303, 310, 359, 360, 361, 407, 518];
const _clTriple = [5, 235];
// 軽巡の火力の補正の対象 (KC3Kai の攻撃力の計算)
const _clFpSingle = [4, 11];
const _clFpTwin = [65, 119, 139, 303, 310, 359, 360, 361, 407, 518, 534, 535];
// 水母の副砲以外の主砲の減少 (日進・Commandant Teste・神威改 など)
const _avTargets = [581, 690, 586, 491, 372, 499];
const _av14cm = [4, 119, 310, 11, 65, 139, 247];
const _av203 = [6, 50, 90, 162, 340, 341, 520];

/// 戦艦の主砲ごとの命中の補正 (gunfit.json)。艦 → 定義 (ほかの艦を指していれば、たどる)
Map? _gunfitOf(Map gunfit, int shipId) {
  var info = gunfit['$shipId'];
  if (info is num) info = gunfit['${info.toInt()}'];
  return info is Map ? info : null;
}

/// 戦艦の主砲の重さの区分と、その区分の命中の補正 (昼・夜・ケッコン後の倍率)。分からなければ null
({String weight, double day, double night, double married, bool unknown})? battleshipGunFit(Map gunfit, int shipId, int gearId) {
  final info = _gunfitOf(gunfit, shipId);
  final classes = info?['weightClass'];
  if (classes is! Map) return null;
  for (final e in classes.entries) {
    if (e.value is List && (e.value as List).contains(gearId)) {
      final acc = (info!['accuracy'] as Map?)?[e.key];
      if (acc is! Map) return (weight: '${e.key}', day: 0, night: 0, married: 1, unknown: true);
      double v(Object? x) => x is num ? x.toDouble() : 0;
      return (weight: '${e.key}', day: v(acc['day']), night: v(acc['night']), married: acc['married'] is num ? v(acc['married']) : 1, unknown: false);
    }
  }
  return null;
}

int _count(List<int> gearIds, List<int> targets) => gearIds.where(targets.contains).length;

/// 砲撃の命中の補正の合計 (KC3Kai の shellingGunFitAccuracy)。[gearIds] は積んでいる装備 (補強増設も含む)
double gunFitAccuracy(FitShip ship, List<int> gearIds, Map gunfit, {bool night = false}) {
  double result = 0;
  double r(List<int> targets) => sqrt(_count(gearIds, targets));
  switch (ship.stype) {
    case _dd:
      switch (ship.ctype) {
        case 28:
          result += 5 * r([229, 293]);
        case 81:
          result += 5 * r([282]);
        case 87:
          result += 4 * r([308, 313]);
        case 91:
          result += 4 * r([284, 308, 313]);
          if (_count(gearIds, [284]) >= 2) result += 4;
        case 82:
          result += 3 * r([260, 261, 262]);
          result += 3 * r([280]);
      }
      if (ship.masterId == 147) result += 5 * r([282]);
    case _cl || _clt || _ct:
      final agano = ship.ctype == 41;
      final ooyodo = ship.ctype == 52;
      result += 4 * r(_clSingle);
      result += (agano ? 8 : (ooyodo ? 5 : 3)) * r(_clTwin);
      result += (agano ? 7 : 0) * r(_clTwin2);
      result += (ooyodo ? 7 : 0) * r(_clTriple);
      result += (ship.masterId == 488 ? 10 : 0) * r([229]);
    case _ca || _cav:
      if (night) {
        result += gearIds.contains(6) ? 10 : (gearIds.contains(90) ? 15 : (gearIds.contains(50) ? 15 : 0));
      }
      if (ship.ctype == 9) result += 2 * r([5]) + 5 * r([235]);
      if (ship.ctype == 64) result += r([162]);
    case _fbb || _bb || _bbv:
      final byWeight = <String, (int, double, double)>{};
      for (final id in gearIds) {
        final fit = battleshipGunFit(gunfit, ship.masterId, id);
        if (fit == null || fit.unknown) continue;
        var value = night ? fit.night : fit.day;
        if (ship.married) value *= fit.married;
        final before = byWeight[fit.weight];
        byWeight[fit.weight] = ((before?.$1 ?? 0) + 1, value, 0);
      }
      for (final (count, value, _) in byWeight.values) {
        result += value * sqrt(count);
      }
    case _av:
      if (_avTargets.contains(ship.masterId)) {
        final small = _count(gearIds, _av14cm);
        final big = _count(gearIds, _av203);
        result -= 6 * small;
        result -= 10 * big;
        if (big > 0 && small == 0) result -= 8;
      }
  }
  return result;
}

/// 火力の補正 (軽巡・練巡などの 14cm/15.2cm 砲、ザラ級の 203mm/53)。対潜攻撃以外の攻撃力に足される
double gunFitFirepower(FitShip ship, List<int> gearIds) {
  double result = 0;
  // KC3Kai のとおり艦種 2・3・21 (駆逐・軽巡・練巡)。駆逐艦はふつうこれらの砲を積めない
  if (const [_dd, _cl, _ct].contains(ship.stype)) {
    result += sqrt(_count(gearIds, _clFpSingle)) + 2 * sqrt(_count(gearIds, _clFpTwin));
  }
  if (ship.ctype == 64) result += sqrt(_count(gearIds, [162]));
  return result;
}

String _signed(double v) {
  final s = v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
  return v >= 0 ? '+$s' : s;
}

String _perCount(double k, String what) => '$what ${k >= 0 ? '+' : '−'}${_kText(k.abs())}×√個数';

String _kText(double k) => k == k.roundToDouble() ? '${k.toInt()}' : k.toStringAsFixed(1);

/// その艦の隠れた補正の一覧。[gearName] は装備の名前
List<FitNote> fitNotesForShip(FitShip ship, Map gunfit) {
  final notes = <FitNote>[];
  void acc(List<int> ids, double k, {bool uncertain = false, String? extra}) {
    if (k == 0) return;
    notes.add(FitNote(
      gearIds: ids,
      kind: FitKind.accuracy,
      text: '${_perCount(k, '命中')}${extra ?? ''}',
      dayValue: k,
      nightValue: k,
      uncertain: uncertain,
    ));
  }

  switch (ship.stype) {
    case _dd:
      switch (ship.ctype) {
        case 28:
          acc([229, 293], 5);
        case 81:
          acc([282], 5);
        case 87:
          acc([308, 313], 4);
        case 91:
          acc([284, 308, 313], 4, extra: ' (Mk.30 を2つ以上で さらに+4)');
        case 82:
          acc([260, 261, 262], 3);
          acc([280], 3);
      }
      if (ship.masterId == 147) acc([282], 5);
    case _cl || _clt || _ct:
      final agano = ship.ctype == 41;
      final ooyodo = ship.ctype == 52;
      acc(_clSingle, 4);
      acc(_clTwin, agano ? 8 : (ooyodo ? 5 : 3));
      if (agano) acc(_clTwin2, 7, uncertain: true);
      if (ooyodo) acc(_clTriple, 7);
      if (ship.masterId == 488) acc([229], 10);
    case _ca || _cav:
      notes.add(const FitNote(gearIds: [6], kind: FitKind.accuracy, text: '夜戦の命中 +10 (1つでも)', nightValue: 10));
      notes.add(const FitNote(
          gearIds: [90, 50], kind: FitKind.accuracy, text: '夜戦の命中 +15 (1つでも。20.3cm連装砲があればそちらの+10)', nightValue: 15));
      if (ship.ctype == 9) {
        acc([5], 2);
        acc([235], 5);
      }
      if (ship.ctype == 64) acc([162], 1);
    case _fbb || _bb || _bbv:
      final info = _gunfitOf(gunfit, ship.masterId);
      final classes = info?['weightClass'];
      if (classes is Map) {
        for (final e in classes.entries) {
          if (e.value is! List) continue;
          final ids = [for (final v in e.value as List) if (v is num) v.toInt()];
          if (ids.isEmpty) continue;
          final fit = battleshipGunFit(gunfit, ship.masterId, ids.first);
          if (fit == null) continue;
          if (fit.unknown) {
            notes.add(FitNote(gearIds: ids, kind: FitKind.accuracy, text: '命中の補正は分かっていない', uncertain: true));
            continue;
          }
          final m = ship.married ? fit.married : 1.0;
          final day = fit.day * m;
          final night = fit.night * m;
          final marriedText = fit.married != 1 ? (ship.married ? ' (ケッコン後 ×${fit.married})' : ' (ケッコン後は ×${fit.married})') : '';
          final text = day == night
              ? '命中 ${_signed(day)}×√同じ区分の個数$marriedText'
              : '命中 昼${_signed(day)}・夜${_signed(night)}×√同じ区分の個数$marriedText';
          notes.add(FitNote(gearIds: ids, kind: FitKind.accuracy, text: text, dayValue: day, nightValue: night));
        }
      }
    case _av:
      if (_avTargets.contains(ship.masterId)) {
        notes.add(const FitNote(gearIds: _av14cm, kind: FitKind.accuracy, text: '命中 −6 (1つごと)', dayValue: -6, nightValue: -6));
        notes.add(const FitNote(
            gearIds: _av203, kind: FitKind.accuracy, text: '命中 −10 (1つごと。14cm/15.2cm砲がなければ さらに−8)', dayValue: -10, nightValue: -10));
      }
  }
  if (const [_dd, _cl, _ct].contains(ship.stype)) {
    notes.add(const FitNote(gearIds: _clFpSingle, kind: FitKind.firepower, text: '火力 +√個数 (対潜以外の攻撃)', dayValue: 1, nightValue: 1));
    notes.add(const FitNote(gearIds: _clFpTwin, kind: FitKind.firepower, text: '火力 +2×√個数 (対潜以外の攻撃)', dayValue: 2, nightValue: 2));
  }
  if (ship.ctype == 64) {
    notes.add(const FitNote(gearIds: [162], kind: FitKind.firepower, text: '火力 +√個数 (対潜以外の攻撃)', dayValue: 1, nightValue: 1));
  }
  return notes;
}

/// 装備から見た、隠れた補正の対象 (艦種・艦型ごと)。戦艦の主砲は [battleshipGroups] (gunfit の艦ごと) で別に出す
List<FitNote> fitNotesForGear(int gearId) {
  final notes = <FitNote>[];
  void add(String ships, List<int> ids, double k, {FitKind kind = FitKind.accuracy, bool uncertain = false, String? text}) {
    if (!ids.contains(gearId)) return;
    notes.add(FitNote(
      gearIds: ids,
      kind: kind,
      text: text ?? _perCount(k, kind == FitKind.accuracy ? '命中' : '火力'),
      dayValue: k,
      nightValue: k,
      shipLabel: ships,
      uncertain: uncertain,
    ));
  }

  add(_classNames[28]!, [229, 293], 5);
  add('${_classNames[81]}・Верный', [282], 5);
  add(_classNames[87]!, [308, 313], 4);
  add(_classNames[91]!, [284, 308, 313], 4, text: '命中 +4×√個数 (Mk.30 を2つ以上で さらに+4)');
  add(_classNames[82]!, [260, 261, 262], 3);
  add(_classNames[82]!, [280], 3);
  add('軽巡・重雷装・練巡', _clSingle, 4);
  add('軽巡・重雷装・練巡 (${_classNames[41]} +8・${_classNames[52]} +5)', _clTwin, 3);
  add(_classNames[41]!, _clTwin2, 7, uncertain: true);
  add(_classNames[52]!, _clTriple, 7);
  add('由良改二', [229], 10);
  add('重巡・航巡', [6], 10, text: '夜戦の命中 +10 (1つでも)');
  add('重巡・航巡', [90, 50], 15, text: '夜戦の命中 +15 (1つでも。20.3cm連装砲があればそちらの+10)');
  add(_classNames[9]!, [5], 2);
  add(_classNames[9]!, [235], 5);
  add(_classNames[64]!, [162], 1);
  add('日進・Commandant Teste・神威改など', _av14cm, -6, text: '命中 −6 (1つごと)');
  add('日進・Commandant Teste・神威改など', _av203, -10, text: '命中 −10 (1つごと。14cm/15.2cm砲がなければ さらに−8)');
  add('軽巡・練巡', _clFpSingle, 1, kind: FitKind.firepower, text: '火力 +√個数 (対潜以外の攻撃)');
  add('軽巡・練巡', _clFpTwin, 2, kind: FitKind.firepower, text: '火力 +2×√個数 (対潜以外の攻撃)');
  add(_classNames[64]!, [162], 1, kind: FitKind.firepower, text: '火力 +√個数 (対潜以外の攻撃)');
  return notes;
}

/// 戦艦の主砲から見た命中の補正: gunfit に載っている艦の代表 (定義を持つ艦) → (補正, その定義を使う艦)
List<({List<int> shipIds, double day, double night, double married, bool unknown})> battleshipGunFitsForGear(Map gunfit, int gearId) {
  final groups = <String, List<int>>{};
  for (final e in gunfit.entries) {
    final id = int.tryParse('${e.key}');
    if (id == null) continue;
    final key = e.value is num ? '${(e.value as num).toInt()}' : '$id';
    (groups[key] ??= []).add(id);
  }
  final out = <({List<int> shipIds, double day, double night, double married, bool unknown})>[];
  for (final e in groups.entries) {
    final fit = battleshipGunFit(gunfit, int.parse(e.key), gearId);
    if (fit == null) continue;
    out.add((shipIds: e.value..sort(), day: fit.day, night: fit.night, married: fit.married, unknown: fit.unknown));
  }
  out.sort((a, b) => b.day.compareTo(a.day));
  return out;
}
