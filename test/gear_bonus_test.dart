import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:conning_tower/models/feature/kancolle/gear_bonus/gear_bonus_context.dart';
import 'package:conning_tower/models/feature/kancolle/gear_bonus/gear_bonus_engine.dart';
import 'package:conning_tower/models/feature/kancolle/gear_bonus/gear_fit.dart';
import 'package:conning_tower/models/feature/kancolle/gear_bonus/gear_improvement.dart';
import 'package:conning_tower/models/feature/kancolle/gear_bonus/js_literal.dart';
import 'package:conning_tower/providers/gear_bonus_provider.dart';
import 'package:flutter_test/flutter_test.dart';

/// アプリに同梱した KC3Kai の表
GearBonusData bundled() =>
    GearBonusData.fromJson(jsonDecode(File('assets/kc3/gear_bonus.json').readAsStringSync()) as Map, bundled: true);

const _gun = BonusGearMaster(id: 266, name: '12.7cm連装砲C型改二', type: [1, 1, 1, 1, 0], stats: {'houg': 3});
const _radar = BonusGearMaster(id: 28, name: '22号対水上電探', type: [5, 8, 12, 11, 0], stats: {'saku': 5, 'houm': 2});
const _airRadar = BonusGearMaster(id: 27, name: '13号対空電探', type: [5, 8, 12, 11, 0], stats: {'tyku': 2, 'saku': 4});
const _plane = BonusGearMaster(id: 53, name: '試験機', type: [3, 5, 6, 6, 0], stats: {'tyku': 10});
const _aaRadar30 = BonusGearMaster(id: 30, name: '21号対空電探', type: [5, 8, 13, 11, 0], stats: {'tyku': 4, 'saku': 4});
const _seaplane = BonusGearMaster(id: 59, name: '零式水上観測機', type: [5, 7, 10, 10, 0], stats: {'saku': 6});

void main() {
  late GearBonusData data;
  setUpAll(() => data = bundled());

  group('reading KC3Kai source as data', () {
    test('object literal with comments, unquoted keys and trailing commas', () {
      const src = '''
        return {
          // comment
          "synergyGears": { surfaceRadar: 0, surfaceRadarIds: [28, 29,], },
          /* block */ "266": { count: 0, byClass: { "18": { multiple: { "houg": 1 } }, "23": "18", }, },
          'x': -1.5, y: true, z: null,
        };''';
      final (value, _) = parseJsLiteral(src, src.indexOf('return') + 6);
      final map = value as Map;
      expect((map['synergyGears'] as Map)['surfaceRadarIds'], [28, 29]);
      expect(((map['266'] as Map)['byClass'] as Map)['23'], '18');
      expect(map['x'], -1.5);
      expect(map['y'], isTrue);
      expect(map.containsKey('z'), isTrue);
    });

    test('code is refused, never run', () {
      expect(() => parseJsLiteral('{ a: foo() }'), throwsFormatException);
      expect(() => parseJsLiteral('{ a: [1, 2] + 3 }'), throwsFormatException);
      expect(() => parseJsLiteral('{ a: 1, a: 2 }'), throwsFormatException);
      expect(() => parseKc3GearBonus('nothing here'), throwsFormatException);
    });

    test('the GearBonus.js layout and the country table', () {
      const gearBonusJs = '''
        (function(){
          KC3GearBonus.explicitStatsBonusGears = function(){
            return { "1": { count: 0, byShip: { ids: [1], single: { "houg": 1 } } }, };
          };
        })();''';
      expect(parseKc3GearBonus(gearBonusJs).keys, ['1']);
      const metaJs = 'x = { countryCtypeMap: { "Japan": [1, 2], "Italy": [64], }, other: 1 }';
      expect(parseKc3CountryMap(metaJs), {'Japan': [1, 2], 'Italy': [64]});
    });

    test('the bundled snapshot has the whole table', () {
      expect(data.table.length, greaterThan(300));
      expect(data.countries['Italy'], contains(64));
      expect(data.gunfit.length, greaterThan(50));
      expect(data.fetchedAt, isNotNull);
    });
  });

  group('remodel chains (RemodelDb)', () {
    test('origin and stage, loops through ship upgrades', () {
      final forms = ShipForms.build(const [
        BonusShipMaster(id: 1, name: 'A', stype: 2, ctype: 30, afterShipId: 2),
        BonusShipMaster(id: 2, name: 'A改', stype: 2, ctype: 30, afterShipId: 3),
        BonusShipMaster(id: 3, name: 'A改二', stype: 2, ctype: 30),
        // 改装が一周する艦 (どの艦も改装先): 元の艦は shipupgrade から
        BonusShipMaster(id: 10, name: 'B', stype: 22, ctype: 1, afterShipId: 11),
        BonusShipMaster(id: 11, name: 'B改', stype: 22, ctype: 1, afterShipId: 10),
        BonusShipMaster(id: 1501, name: '深海', stype: 2, ctype: 1),
      ], const [(10, 10)]);
      expect(forms.origin(3), 1);
      expect(forms.group(2), [1, 2, 3]);
      expect(forms.remodelIndex(3), 2);
      expect(forms.origin(11), 10);
      expect(forms.group(11), [10, 11]);
      expect(forms.origin(1501), isNull);
    });
  });

  group('visible bonuses (KC3Kai GearBonus.js)', () {
    GearBonusContext ctx() => GearBonusContext.fromMasters(data, const [
          BonusShipMaster(id: 145, name: '時雨改二', stype: 2, ctype: 23),
          BonusShipMaster(id: 1, name: '陽炎', stype: 2, ctype: 30, afterShipId: 2),
          BonusShipMaster(id: 2, name: '陽炎改', stype: 2, ctype: 30, afterShipId: 3),
          BonusShipMaster(id: 3, name: '陽炎改二', stype: 2, ctype: 30),
          BonusShipMaster(id: 4, name: '赤城', stype: 11, ctype: 14),
          BonusShipMaster(id: 5, name: '秋月', stype: 2, ctype: 54),
          BonusShipMaster(id: 662, name: '試験艦', stype: 3, ctype: 99),
        ], const [
          _gun,
          _radar,
          _airRadar,
          _plane,
          _aaRadar30,
          _seaplane,
        ]);

    test('class bonus per piece, and the surface radar synergy once', () {
      final c = ctx();
      // 白露型 (艦型 23) は 18 と同じ: 1つごとに火力+1、水上電探と一緒なら火力+1 雷装+3 回避+1
      expect(c.totals(145, [(266, 0)]), {'houg': 1});
      expect(c.totals(145, [(266, 0), (266, 0)]), {'houg': 2});
      expect(c.totals(145, [(266, 0), (28, 0)]), {'houg': 2, 'raig': 3, 'houk': 1});
      // 対空電探ではつかない
      expect(c.totals(145, [(266, 0), (27, 0)]), {'houg': 1});
      expect(c.totals(145, const []), isEmpty);
    });

    test('remodel stage and count conditions', () {
      final c = ctx();
      // 陽炎型 (艦型 30): 改二 (系統の3番目) だけ さらに 1つで火力+1、2つ以上で さらに火力+2
      expect(c.totals(2, [(266, 0)]), {'houg': 1});
      expect(c.totals(3, [(266, 0)]), {'houg': 2});
      expect(c.totals(3, [(266, 0), (266, 0)]), {'houg': 5});
    });

    test('nation and stars', () {
      final c = ctx();
      // 日本の艦: ★7で回避+1、★8で対空+1、★9で火力+1、★10で命中+1 (空母はさらに★10で火力+1)
      expect(c.bonusWith(4, 53, stars: 7), {'houk': 1});
      expect(c.bonusWith(4, 53, stars: 10), {'houg': 2, 'tyku': 1, 'houm': 1, 'houk': 1});
      expect(c.bonusWith(4, 53, stars: 6), isEmpty);
      expect(nationOfClass(64, data.countries), 'Italy');
      expect(nationOfClass(9999, data.countries), 'Japan');
    });

    test('once only (distinctGears) and equipment type rules', () {
      final c = ctx();
      // 秋月型の21号対空電探: 2つ積んでも1回だけ
      expect(c.totals(5, [(30, 0)]), {'tyku': 3, 'saku': 2, 'houk': 2});
      expect(c.totals(5, [(30, 0), (30, 0)]), {'tyku': 3, 'saku': 2, 'houk': 2});
      // 水上偵察機の種類 (t2_10) の艦ごとのボーナス
      expect(c.totals(662, [(59, 0)]), {'houg': 2, 'tais': 3, 'houk': 1});
      expect(c.rules(662, 59).single.key, 't2_10');
    });

    test('descriptions in plain words', () {
      final c = ctx();
      expect(c.describeFor(145, 266), ['1つごとに 火力+1', '水上電探と一緒なら 火力+1 雷装+3 回避+1']);
      final kagero = c.describeFor(3, 266);
      expect(kagero, contains('陽炎改二から: 1つでも 火力+1'));
      expect(kagero, contains('陽炎改二から・2つ以上積んだとき: 1つでも 火力+2'));
      expect(c.describeFor(4, 53).first, '★7以上: 1つごとに 回避+1');
      expect(c.describeFor(5, 30).single, contains('1回だけ'));
      expect(GearBonusContext.statsText({'houg': 2, 'tyku': -1}), '火力+2 対空−1');
      // 装備から見た艦の一覧 (説明が同じ艦をまとめる)
      final groups = c.shipsWithBonus(266);
      expect(groups.expand((g) => g.shipIds), containsAll([145, 1, 2, 3]));
      expect(c.shipsWithBonus(266, shipIds: [4]), isEmpty);
    });
  });

  group('improvement effects (KC3Kai Gear.js)', () {
    test('formulas by equipment type', () {
      const bigGun = BonusGearMaster(id: 9, name: '46cm', type: [1, 1, 3, 3, 0], stats: {'houg': 26});
      const secondary = BonusGearMaster(id: 66, name: '8cm高角砲', type: [1, 2, 4, 16, 0], stats: {'houg': 1});
      const torpedo = BonusGearMaster(id: 15, name: '魚雷', type: [2, 3, 5, 5, 0], stats: {'raig': 12});
      expect(gearImprovementBonus(bigGun, 10, GearImprovementKind.fireDay), closeTo(1.5 * sqrt(10), 1e-9));
      expect(gearImprovementBonus(bigGun, 4, GearImprovementKind.accFire), closeTo(2, 1e-9));
      expect(gearImprovementBonus(secondary, 4, GearImprovementKind.fireDay), closeTo(0.8, 1e-9));
      expect(gearImprovementBonus(torpedo, 4, GearImprovementKind.torpedo), closeTo(2.4, 1e-9));
      expect(gearImprovementBonus(torpedo, 4, GearImprovementKind.accTorpedo), closeTo(4, 1e-9));
      expect(gearImprovementBonus(_radar, 9, GearImprovementKind.los), closeTo(1.25 * 3, 1e-9));
      expect(gearImprovementBonus(bigGun, 9, GearImprovementKind.expedFire), 3);
      expect(gearImprovementBonus(bigGun, 0, GearImprovementKind.fireDay), 0);
      expect(gearImprovementKinds(bigGun), containsAll([GearImprovementKind.fireDay, GearImprovementKind.night]));
      expect(gearImprovementKinds(bigGun), isNot(contains(GearImprovementKind.torpedo)));
    });
  });

  group('hidden fit (KC3Kai Ship.js, gunfit.json)', () {
    test('light cruisers: accuracy and firepower by the number of guns', () {
      const cl = FitShip(masterId: 100, stype: 3, ctype: 4);
      // 15.2cm連装砲 (119) 2つ + 14cm単装砲 (4) 1つ
      expect(gunFitAccuracy(cl, [119, 119, 4], data.gunfit), closeTo(4 + 3 * sqrt(2), 1e-9));
      expect(gunFitFirepower(cl, [119, 119, 4]), closeTo(1 + 2 * sqrt(2), 1e-9));
      const agano = FitShip(masterId: 137, stype: 3, ctype: 41);
      expect(gunFitAccuracy(agano, [119], data.gunfit), closeTo(8, 1e-9));
      expect(fitNotesForShip(agano, data.gunfit).map((n) => n.text), contains('命中 +8×√個数'));
    });

    test('battleships: by gun weight, married multiplier', () {
      // 78 は gunfit の最初の定義: 35.6cm連装砲 (7) は昼+7、41cm連装砲 (8) は過重量で−5 (ケッコン後 ×0.6)
      const ship = FitShip(masterId: 78, stype: 8, ctype: 6);
      expect(gunFitAccuracy(ship, [7, 7], data.gunfit), closeTo(7 * sqrt(2), 1e-9));
      expect(gunFitAccuracy(ship, [8], data.gunfit), closeTo(-5, 1e-9));
      const married = FitShip(masterId: 78, stype: 8, ctype: 6, married: true);
      expect(gunFitAccuracy(married, [8], data.gunfit), closeTo(-3, 1e-9));
      final redirected = battleshipGunFit(data.gunfit, 209, 7);
      expect(redirected?.day, 7);
      expect(battleshipGunFitsForGear(data.gunfit, 7), isNotEmpty);
      final notes = fitNotesForShip(ship, data.gunfit);
      expect(notes.any((n) => n.gearIds.contains(7) && n.text.startsWith('命中 +7')), isTrue);
    });

    test('notes from the equipment side', () {
      expect(fitNotesForGear(119).map((n) => n.kind), containsAll([FitKind.accuracy, FitKind.firepower]));
      expect(fitNotesForGear(162).map((n) => n.shipLabel), contains('Zara級'));
      expect(fitNotesForGear(99999), isEmpty);
    });
  });
}
