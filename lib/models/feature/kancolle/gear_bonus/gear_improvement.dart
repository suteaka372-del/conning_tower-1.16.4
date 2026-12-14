// 改修 (★) による効果。KC3Kai (MIT License) の src/library/objects/Gear.js の
//   attackPowerImprovementBonus / accStatImprovementBonus / evaStatImprovementBonus /
//   losStatImprovementBonus / aaStatImprovementBonus / aswStatImprovementBonus
// を Dart に移したもの。ステータス画面の数値には出ず、戦闘や遠征の計算で足される。

import 'dart:math';

import 'gear_bonus_engine.dart';

/// 改修の効果の種類
enum GearImprovementKind {
  fireDay('砲撃の火力', '昼戦の砲撃'),
  torpedo('雷撃の火力', '昼戦の雷撃'),
  night('夜戦の火力', '夜戦'),
  asw('対潜の攻撃力', '対潜攻撃'),
  airstrike('航空攻撃の攻撃力', '開幕航空攻撃・基地航空隊'),
  accFire('砲撃の命中', '昼戦の砲撃'),
  accTorpedo('雷撃の命中', '昼戦の雷撃'),
  accNight('夜戦の命中', '夜戦'),
  accAsw('対潜の命中', '対潜攻撃'),
  evaFire('砲撃の回避', '砲撃を受けるとき'),
  evaTorpedo('雷撃の回避', '雷撃を受けるとき'),
  los('索敵', '索敵の計算 (判定式33など)'),
  aaFighter('制空の対空', '制空値'),
  expedFire('遠征の火力', '遠征の条件'),
  expedAa('遠征の対空', '遠征の条件'),
  expedAsw('遠征の対潜', '遠征の条件'),
  expedLos('遠征の索敵', '遠征の条件');

  const GearImprovementKind(this.label, this.where);

  final String label;

  /// どこで効くか
  final String where;
}

double _floor1(double v) => (v * 10).floor() / 10;

/// 改修値 [stars] のときの効果。効果がなければ 0
double gearImprovementBonus(BonusGearMaster gear, int stars, GearImprovementKind kind) {
  if (stars <= 0) return 0;
  final type2 = gear.type2;
  final s = stars.toDouble();
  final root = sqrt(s);
  final fp = gear.stat('houg');
  switch (kind) {
    case GearImprovementKind.fireDay:
      switch (type2) {
        case 1 || 2 || 3 || 18 || 19 || 21 || 24 || 29 || 42 || 34 || 35 || 36 || 37 || 39 || 46 || 52 || 54:
          return (fp > 12 ? 1.5 : 1) * root;
        case 4: // 副砲
          if (const [11, 134, 135].contains(gear.id)) return root;
          return (gear.type3 == 16 ? (fp > 4 ? 0.3 : 0.2) : 0.3) * s;
        case 7 || 57:
          return gear.isFighterBomber ? 0 : 0.2 * s;
        case 8 || 58:
          return 0.2 * s;
        case 14 || 40:
          return 0.75 * root;
        case 15:
          return const [226, 227, 488].contains(gear.id) ? 0 : 0.75 * root;
      }
      return 0;
    case GearImprovementKind.torpedo:
      if (type2 == 32) return 0.2 * s;
      if (type2 == 5 || type2 == 21) return 1.2 * root;
      return 0;
    case GearImprovementKind.night:
      if (const [1, 2, 3, 5, 19, 22, 24, 29, 34, 35, 36, 37, 38, 39, 42, 46, 52, 54].contains(type2)) return root;
      switch (type2) {
        case 4:
          if (const [11, 134, 135].contains(gear.id)) return root;
          if (gear.id == 467) return 0.3 * s;
          return (gear.type3 == 16 ? 0.2 : 0.3) * s;
        case 32:
          return 0.2 * s;
        case 7 || 57 || 8 || 58:
          return root;
      }
      return 0;
    case GearImprovementKind.asw:
      if (const [14, 15, 40].contains(type2)) return root;
      if ((type2 == 7 || type2 == 57) && (!gear.isFighterBomber || const [447, 487].contains(gear.id))) return 0.2 * s;
      if (type2 == 8 || type2 == 58) return 0.2 * s;
      if (type2 == 25) return (gear.stat('tais') > 10 ? 0.3 : 0.2) * s;
      if (type2 == 26) return (gear.stat('tais') > 7 ? 0.3 : 0.2) * s;
      return 0;
    case GearImprovementKind.airstrike:
      if ((type2 == 7 || type2 == 57) && !gear.isFighterBomber) return 0.2 * s;
      if (const [8, 58, 11].contains(type2)) return 0.2 * s;
      if (type2 == 47 || type2 == 53) return (gear.id == 484 ? 0.75 : 0.7) * root;
      return 0;
    case GearImprovementKind.accFire:
      if (const [1, 2, 3, 4, 18, 19, 24, 29, 34, 36, 39, 42, 46].contains(type2)) return root;
      if (type2 == 12 || type2 == 13) return (gear.isHighAccuracyRadar ? 1.7 : 1) * root;
      return 0;
    case GearImprovementKind.accTorpedo:
      if (type2 == 21) return root;
      if (type2 == 5 || type2 == 32) return 2 * root;
      return 0;
    case GearImprovementKind.accNight:
      if (const [1, 2, 3, 4, 5, 18, 19, 22, 24, 29, 34, 36, 39, 42, 46].contains(type2)) return 1.3 * root;
      if (type2 == 12 || type2 == 13) return (gear.isHighAccuracyRadar ? 1.6 : 1.3) * root;
      return 0;
    case GearImprovementKind.accAsw:
      if (const [14, 15, 40].contains(type2)) return 1.3 * root;
      return 0;
    case GearImprovementKind.evaFire:
      return type2 == 17 ? 1.5 * root : 0;
    case GearImprovementKind.evaTorpedo:
      return (type2 == 14 || type2 == 40) ? 1.5 * root : 0;
    case GearImprovementKind.los:
      switch (type2) {
        case 12:
          return 1.25 * root;
        case 13 || 93:
          return 1.4 * root;
        case 9 || 94 || 10 || 41 || 49 || 59:
          return 1.2 * root;
        case 11:
          return 1.15 * root;
        case 26:
          return root;
      }
      return 0;
    case GearImprovementKind.aaFighter:
      switch (type2) {
        case 6 || 45 || 48 || 49:
          return (gear.id == 486 ? 0.3 : 0.2) * s;
        case 7 || 57:
          return gear.isFighterBomber ? (gear.id == 487 ? 0.3 : 0.25) * s : 0;
        case 41:
          return 0.15 * s;
        case 47 || 53:
          return 0.5 * root;
      }
      return 0;
    case GearImprovementKind.expedFire:
      switch (type2) {
        case 1 || 12 || 19 || 21:
          return _floor1(0.5 * root);
        case 2 || 3 || 13:
          return _floor1(root);
        case 4:
          return 0.15 * s;
      }
      return 0;
    case GearImprovementKind.expedAa:
      if ((type2 == 1 || type2 == 2 || type2 == 4) && gear.type3 == 16) return _floor1(root);
      if (type2 == 21) return _floor1(root);
      return 0;
    case GearImprovementKind.expedAsw:
      return const [14, 15, 40].contains(type2) ? _floor1(root) : 0;
    case GearImprovementKind.expedLos:
      switch (type2) {
        case 12:
          return _floor1(root);
        case 13 || 93 || 10:
          return _floor1(0.95 * root);
      }
      return 0;
  }
}

/// その装備で効果のある改修の種類 (★10 で 0 でないもの)
List<GearImprovementKind> gearImprovementKinds(BonusGearMaster gear) =>
    [for (final k in GearImprovementKind.values) if (gearImprovementBonus(gear, 10, k) != 0) k];
