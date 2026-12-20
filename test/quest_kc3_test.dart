import 'dart:convert';

import 'package:conning_tower/models/feature/kancolle/quest_eo_tracker.dart';
import 'package:conning_tower/models/feature/kancolle/quest_kc3.dart';
import 'package:conning_tower/models/feature/kancolle/quest_progress.dart';
import 'package:conning_tower/models/feature/kancolle/quest_tree.dart';
import 'package:conning_tower/providers/kc3_quest_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

// KC3改 Translations (MIT License, Copyright (c) 2015-2021 KC3改) data/jp/quests.json から一部
const _xmasName = '【Xmas限定】Xmas健康偵察隊、抜錨です！';
const _xmasDesc = '「萩風」「陽炎」4隻以上を含む艦隊で南西諸島沖、製油所地帯沿岸を<br>Xmas健康反復偵察！';
final _json = jsonEncode({
  '962': {
    'code': '2612B1',
    'name': _xmasName,
    'desc': _xmasDesc,
    'memo': '※出撃：1-2・1-3のボスマスを4回ずつA勝利以上\n※編成：萩風・陽炎・親潮から4隻+自由枠2\n'
        '[獲]二回選択報酬：\n　新型兵装資材x1、プレゼント箱x1\n　開発資材x15、改修資材x4',
  },
  '235': {
    'code': 'B135',
    'name': '恒常の任務',
    'desc': '説明',
    'memo': '※出撃：1-5・7-2-Mのボスマスを各2回ずつS勝利、1-6のゴールに1回到達\n[獲]戦闘詳報x1\n選択報酬：\n　開発資材x3、高速修復材x3',
  },
  '370': {'code': 'L23C8', 'name': '聖夜の演習', 'desc': '', 'memo': '※演習：今週中に演習で5回A勝利以上'},
  '331': {'code': 'C31', 'name': '今日の演習', 'desc': '', 'memo': '※演習：当日中に演習で3回A勝利以上'},
  // 使い回された ID (組み込みは「南瓜祭り2025」の 3-2・3-5・6-4)
  '1002': {'code': '2610B8', 'name': '南瓜祭り2026、北方作戦！', 'desc': '', 'memo': '※出撃：3-2・3-5・3-4のボスマスを各1回ずつS勝利'},
  '257': {'code': 'Bm3', 'name': '「水雷戦隊」南西へ！', 'desc': '', 'memo': '※出撃：1-4のボスマスを9回S勝利'},
  '999': 'broken',
});

QuestListItem _quest(int id, String title, {String detail = '', int state = 2, int type = 4, int flag = 0}) =>
    QuestListItem(id: id, state: state, type: type, title: title, detail: detail, progressFlag: flag);

void main() {
  setUp(() {
    Intl.defaultLocale = 'ja';
    questGameTexts.clear();
    applyEoQuestTrackers({}, {});
    applyKc3Quests(parseKc3Quests(_json));
  });
  tearDown(() {
    questGameTexts.clear();
    applyEoQuestTrackers({}, {});
    applyKc3Quests({});
  });

  List<String> conditions(QuestDefinition d) => [for (final c in d.counters()) questCounterConditionText(c)];
  QuestDefinition? read(String line) => parseKc3QuestDefinition(1, [line]);
  void win(QuestProgressTracker t, int map, String rank, {int cell = 1}) {
    t.onMapPoint(mapId: map, eventId: 5, isEndPoint: true, cell: cell);
    t.onBattleResult(rank: rank, sunkEnemyShipTypes: const []);
  }

  group('reading the notes', () {
    test('maps, ranks and counts', () {
      expect(conditions(read('※出撃：1-2・1-3のボスマスを4回ずつA勝利以上')!), ['1-2 ボス A勝利以上 4回', '1-3 ボス A勝利以上 4回']);
      expect(conditions(read('※出撃：4-5・5-2のボスマスを各1回ずつS勝利、6-5のボスマスを2回S勝利')!),
          ['4-5 ボス S勝利 1回', '5-2 ボス S勝利 1回', '6-5 ボス S勝利 2回']);
      expect(conditions(read('※出撃：2-4のボスマスを各1回ずつA勝利以上及び6-4のボスマスを1回S勝利')!),
          ['2-4 ボス A勝利以上 1回', '6-4 ボス S勝利 1回']);
      expect(conditions(read('※出撃：7-2-Gのボスマスを1回S勝利、1-6のゴールに2回到達')!),
          ['7-2-G (第1ゲージ) ボス S勝利 1回', '1-6終点 ボス 2回']);
      expect(conditions(read('※演習：当日中に演習で4回勝利')!), ['演習 B勝利以上 4回']);
      expect(conditions(read('※演習：本日中に4回S勝利')!), ['演習 S勝利 4回']);
    });

    test('anything unclear is not counted at all', () {
      expect(read('※出撃：E3-F・E3-Wを2回ずつS勝利'), isNull);
      expect(read('※出撃：2-1のボスマスを1回S勝利、7-4-Oマスに1回到達'), isNull);
      expect(read('※出撃：7-2のボスマスを1回S勝利'), isNull); // どちらのボスか分からない
      expect(read('※出撃：1-1のボスマスを0回S勝利'), isNull);
      expect(read('※潜水艦6隻撃沈で達成'), isNull);
      expect(parseKc3QuestDefinition(1, ['※出撃：1-1のボスマスを1回S勝利', '※廃棄：小口径主砲を2つ']), isNull);
    });

    test('rewards are written like kcanotify', () {
      final xmas = parseQuestRewards(kKc3Quests[962]!.rewards);
      expect(xmas.fixed, isEmpty);
      expect(xmas.choices, [
        ['新型兵装資材', 'プレゼント箱'],
        ['開発資材×15', '改修資材×4'],
      ]);
      final mixed = parseQuestRewards(kKc3Quests[235]!.rewards);
      expect(mixed.fixed, ['戦闘詳報']);
      expect(mixed.choices, [
        ['開発資材×3', '高速修復材×3']
      ]);
      expect(kKc3Quests.containsKey(999), isFalse);
      expect(parseKc3Quests('[]'), isEmpty);
    });
  });

  group('only the same quest', () {
    test('both the title and the text must match', () {
      expect(questDefinitionOf(962), isNull); // まだ任務一覧で見ていない
      questGameTexts[962] = (title: _xmasName, detail: _xmasDesc.replaceAll('<br>', ''));
      expect(questDefinitionOf(962)!.fromKc3, isTrue);
      questGameTexts[962] = (title: _xmasName, detail: '条件の違う別の年の任務');
      expect(questDefinitionOf(962), isNull);
      questGameTexts[962] = (title: '別の任務', detail: _xmasDesc);
      expect(questDefinitionOf(962), isNull);
      expect(sameQuestText('Ｘmas！ １', 'Xmas!1'), isTrue);
    });

    test('ElectronicObserver EN and built-in definitions come first, except for a reused ID', () {
      questGameTexts[962] = (title: _xmasName, detail: _xmasDesc);
      applyEoQuestTrackers(parseEoQuestTrackers('[[[962],[[0,[[1,2],5,4]]],[0,[]]]]'), {});
      expect(questDefinitionOf(962)!.fromEo, isTrue);

      // 恒常任務は組み込みのまま
      questGameTexts[257] = (title: '「水雷戦隊」南西へ！', detail: '');
      expect(questDefinitionOf(257), same(kQuestDefinitions[257]));
      // 期間限定で条件が違う = 前の年の定義
      expect(questDefinitionOf(1002), same(kQuestDefinitions[1002]));
      questGameTexts[1002] = (title: '南瓜祭り2026、北方作戦！', detail: '');
      expect(conditions(questDefinitionOf(1002)!), ['3-2 ボス S勝利 1回', '3-5 ボス S勝利 1回', '3-4 ボス S勝利 1回']);
      expect(questDefinitionOf(1002)!.condition, isNull);
    });

    test('details come from KC3Kai only when the other sources do not have the quest', () {
      questGameTexts[962] = (title: _xmasName, detail: _xmasDesc);
      final (:entry, :fromKc3) = questInfoWithKc3(962, null);
      expect(fromKc3, isTrue);
      expect(entry!.code, '2612B1');
      expect(entry.category, QuestTreeCategory.sortie);
      expect(entry.period, QuestTreePeriod.limited);
      expect(entry.hasPrerequisiteData, isFalse);
      expect(entry.memo, contains('※編成：萩風・陽炎・親潮から4隻+自由枠2'));
      expect(entry.memo, isNot(contains('[獲]')));

      const same = QuestTreeEntry(id: 962, code: 'L2612B1', name: _xmasName);
      expect(questInfoWithKc3(962, same), (entry: same, fromKc3: false));
      const lastYear = QuestTreeEntry(id: 962, code: 'L2511B1', name: '去年の任務', period: QuestTreePeriod.limited);
      expect(questInfoWithKc3(962, lastYear).fromKc3, isTrue);
      expect(questInfoWithKc3(123, null), (entry: null, fromKc3: false));
    });
  });

  group('counting', () {
    test('boss wins count by map and rank', () {
      final t = QuestProgressTracker()
        ..onQuestList([_quest(962, _xmasName, detail: _xmasDesc), _quest(235, '恒常の任務', detail: '説明')]);
      win(t, 12, 'A');
      win(t, 12, 'B');
      win(t, 13, 'S');
      win(t, 14, 'S');
      t.onMapPoint(mapId: 12, eventId: 4, isEndPoint: false, cell: 2);
      t.onBattleResult(rank: 'S', sunkEnemyShipTypes: const []);
      final xmas = t.progressOf(962)!;
      expect([for (final c in xmas.counters) c.progress], [1, 1]);
      expect(xmas.text, '2/8');
      expect(xmas.details, ['1-2 1/4', '1-3 1/4']);

      win(t, 72, 'S', cell: 7); // 第1ゲージ
      win(t, 72, 'S', cell: 15); // 第2ゲージ
      t.onMapPoint(mapId: 16, eventId: 8, isEndPoint: true, cell: 14);
      expect([for (final c in t.progressOf(235)!.counters) c.progress], [0, 1, 1]);
    });

    test('progress survives a restart, before and after the data is loaded', () {
      final t = QuestProgressTracker()..onQuestList([_quest(962, _xmasName, detail: _xmasDesc)]);
      win(t, 13, 'S');
      final saved = t.encode();

      questGameTexts.clear();
      applyKc3Quests({});
      final restarted = QuestProgressTracker.decode(saved);
      expect(restarted.progressOf(962), isNull);
      // KC3改 を読み込む前に保存しても消えない
      final again = QuestProgressTracker.decode(restarted.encode());
      applyKc3Quests(parseKc3Quests(_json));
      again.reloadDefinitions();
      expect([for (final c in again.progressOf(962)!.counters) c.progress], [0, 1]);
      // 任務画面を開く前でも数えられる
      win(again, 12, 'S');
      expect(again.progressOf(962)!.text, '2/8');
    });

    test('moves to ElectronicObserver EN when it gets the quest, matching the maps', () {
      final t = QuestProgressTracker()..onQuestList([_quest(962, _xmasName, detail: _xmasDesc)]);
      win(t, 13, 'S');
      // EO は 1-3 が先
      applyEoQuestTrackers(
          parseEoQuestTrackers('[[[962],[[0,[[1,3],5,4]],[0,[[1,2],5,4]]],[0,[]]]]'), {});
      t.reloadDefinitions();
      final entry = t.progressOf(962)!;
      expect(entry.definition.fromEo, isTrue);
      expect([for (final c in entry.counters) (c.areas!.single, c.progress)], [(13, 1), (12, 0)]);

      // 起動直後、EO より先に KC3改 を読んでも、EO で数えた分は置き換えない
      final saved = t.encode();
      applyEoQuestTrackers({}, {});
      final restarted = QuestProgressTracker.decode(saved)..reloadDefinitions();
      expect(restarted.progressOf(962), isNull);
      applyEoQuestTrackers(
          parseEoQuestTrackers('[[[962],[[0,[[1,3],5,4]],[0,[[1,2],5,4]]],[0,[]]]]'), {});
      restarted.reloadDefinitions();
      expect(restarted.progressOf(962)!.text, '1/8');
    });

    test('progress of other maps is not carried over to a reused ID', () {
      // 保存してあった前の年の定義 (3-2・3-5・6-4) の進捗
      final t = QuestProgressTracker.decode('{"quests":{}}')..onQuestList([_quest(1002, '')]);
      for (final (i, c) in t.progressOf(1002)!.counters.indexed) {
        c.progress = i == 1 ? 0 : 1; // 3-2 と 6-4
      }
      t.onQuestList([_quest(1002, '南瓜祭り2026、北方作戦！')]);
      t.reloadDefinitions();
      expect([for (final c in t.progressOf(1002)!.counters) (c.areas!.single, c.progress)], [(32, 1), (35, 0), (34, 0)]);
    });

    test('a different quest with the same ID starts from zero', () {
      final t = QuestProgressTracker()..onQuestList([_quest(962, _xmasName, detail: _xmasDesc)]);
      win(t, 13, 'S');
      t.onQuestList([_quest(962, '来年の任務', detail: '別の説明')]);
      expect(t.progressOf(962), isNull);
      t.onQuestList([_quest(962, _xmasName, detail: _xmasDesc)]);
      expect(t.progressOf(962)!.text, '0/8');
    });

    test('exercises reset daily or weekly', () {
      QuestProgressTracker played(int id, String title) => QuestProgressTracker()
        ..onQuestList([_quest(id, title)], now: DateTime.utc(2026, 12, 15, 3)) // 火曜
        ..onPracticeResult('A');
      final daily = played(331, '今日の演習');
      expect(daily.progressOf(331)!.text, '1/3');
      daily.onQuestList([_quest(331, '今日の演習')], now: DateTime.utc(2026, 12, 16, 3));
      expect(daily.progressOf(331)!.text, '0/3');
      final weekly = played(370, '聖夜の演習');
      weekly.onQuestList([_quest(370, '聖夜の演習')], now: DateTime.utc(2026, 12, 16, 3));
      expect(weekly.progressOf(370)!.text, '1/5');
      weekly.onQuestList([_quest(370, '聖夜の演習')], now: DateTime.utc(2026, 12, 22, 3));
      expect(weekly.progressOf(370)!.text, '0/5');
    });
  });

  test('outside data is fetched again after a day, with a pause after a failure', () {
    final now = DateTime(2026, 12, 20, 12);
    bool stale(DateTime? updated, DateTime? attempt) => questDataIsStale(updated, attempt,
        maxAge: const Duration(hours: 24), retryInterval: const Duration(minutes: 5), now: now);
    expect(stale(null, null), isTrue);
    expect(stale(now.subtract(const Duration(hours: 23)), null), isFalse);
    expect(stale(now.subtract(const Duration(hours: 25)), now.subtract(const Duration(hours: 25))), isTrue);
    expect(stale(now.subtract(const Duration(hours: 25)), now.subtract(const Duration(minutes: 2))), isFalse);
  });
}
