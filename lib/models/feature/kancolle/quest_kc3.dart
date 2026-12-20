import 'dart:convert';

import 'quest_progress.dart';
import 'quest_tree.dart';

// KC3改 の任務データ (日本語) を読み込む。ほかの取得元 (ElectronicObserver EN・kcanotify) に
// まだ載っていない新しい任務の説明・報酬と、x/y の推定に使う。
// データ: KC3改 Translations (MIT License, Copyright (c) 2015-2021 KC3改)
// https://github.com/KC3Kai/kc3-translations  data/jp/quests.json
//
// 期間限定任務の ID は使い回されるので、ゲームの任務名と説明が KC3改 のものと一致したときだけ使う
// (KC3改 本体も同じように見分けている)。

const kKc3QuestsUrl = 'https://raw.githubusercontent.com/KC3Kai/kc3-translations/master/data/jp/quests.json';

/// 読み込んだ KC3改 の任務データ (任務ID -> 任務)
final Map<int, Kc3Quest> kKc3Quests = {};

/// 任務一覧で見た、ゲームの任務名と説明 (任務ID ごと)
final Map<int, QuestGameText> questGameTexts = {};

typedef QuestGameText = ({String title, String detail});

/// KC3改 の任務1件
class Kc3Quest {
  Kc3Quest({required this.id, required this.code, required this.name, required this.detail, required this.memo});

  final int id;
  final String code;
  final String name;
  final String detail;

  /// 条件・編成・報酬の説明 (改行区切り。[獲] から後ろが報酬)
  final String memo;

  late final List<String> _lines = memo.split('\n');

  int get _rewardIndex => _lines.indexWhere((l) => l.startsWith('[獲]'));

  /// 報酬より前の説明
  late final List<String> conditionLines = [
    for (final l in _rewardIndex < 0 ? _lines : _lines.sublist(0, _rewardIndex))
      if (l.trim().isNotEmpty) l.trim()
  ];

  /// 報酬 (kcanotify と同じ書き方: 勲章, 二回選択報酬：[A×2、B][C])
  late final String rewards = _rewardIndex < 0 ? '' : _kc3Rewards(_lines.sublist(_rewardIndex));

  /// 説明文から読み取った数え方 (読み取れなければ null)
  late final QuestDefinition? definition = parseKc3QuestDefinition(id, conditionLines);

  /// リセットの種類 (1=毎日 2=毎週。説明文から分からなければ null)
  late final int? resetType = parseKc3ResetType(conditionLines);

  /// 期間限定任務 (コードに年月が付く)
  bool get isLimited => classifyQuestCode(code).$2 == QuestTreePeriod.limited || _oldLimitedCode.hasMatch(code);

  bool matches(QuestGameText game) => sameQuestText(name, game.title) && sameQuestText(detail, game.detail);

  QuestTreeEntry get treeEntry {
    final (category, period) = classifyQuestCode(code);
    return QuestTreeEntry(
      id: id,
      code: code,
      name: name,
      detail: detail,
      memo: conditionLines.join('\n'),
      rewards: rewards,
      hasPrerequisiteData: false,
      category: category,
      period: period,
    );
  }
}

/// 古い期間限定任務のコード (L23C8 など)
final RegExp _oldLimitedCode = RegExp(r'^L\d');

/// quests.json を読む。形の違う任務は飛ばす
Map<int, Kc3Quest> parseKc3Quests(String json) {
  final decoded = jsonDecode(json.startsWith('\uFEFF') ? json.substring(1) : json);
  if (decoded is! Map) return {};
  String text(Object? v) => v is String ? v : '';
  final result = <int, Kc3Quest>{};
  for (final e in decoded.entries) {
    final id = int.tryParse('${e.key}');
    final value = e.value;
    if (id == null || value is! Map || text(value['name']).isEmpty) continue;
    result[id] = Kc3Quest(
      id: id,
      code: text(value['code']).trim(),
      name: text(value['name']),
      detail: text(value['desc']),
      memo: text(value['memo']).replaceAll('\r', ''),
    );
  }
  return result;
}

/// 読み込んだデータを使うようにする
void applyKc3Quests(Map<int, Kc3Quest> quests) {
  kKc3Quests
    ..clear()
    ..addAll(quests);
}

/// いまゲームにある任務と、名前と説明が一致する KC3改 の任務
Kc3Quest? kc3QuestOf(int id) {
  final quest = kKc3Quests[id];
  final game = questGameTexts[id];
  if (quest == null || game == null || !quest.matches(game)) return null;
  return quest;
}

// ---- 文章の比べ方 ----

final RegExp _ignoredInText = RegExp(r'<br\s*/?>|\s', caseSensitive: false);

/// 改行・空白・全角と半角の違いを無視して比べる
String _comparable(String text) {
  final buffer = StringBuffer();
  for (final c in text.replaceAll(_ignoredInText, '').runes) {
    buffer.writeCharCode(c >= 0xFF01 && c <= 0xFF5E ? c - 0xFEE0 : c);
  }
  return buffer.toString().toLowerCase();
}

bool sameQuestText(String a, String b) => _comparable(a) == _comparable(b);

// ---- 説明文の読み取り ----

/// ボスが複数ある海域の、ボスのマスの文字 -> ゲージ番号 (quest_progress.dart の _kGaugeCells と同じ数え方)
const _gaugeOfBoss = {
  '5-6-Z': 3,
  '7-2-G': 1, '7-2-M': 2, //
  '7-3-E': 1, '7-3-P': 2,
  '7-5-Q': 2, '7-5-T': 3,
};
const _multiGaugeMaps = {'5-6', '7-2', '7-3', '7-5'};

final RegExp _headPattern = RegExp(r'^※([^:：、。（(]{1,8})[:：](.*)$');
final RegExp _clauseSeparator = RegExp('、|及び');
final RegExp _bossPattern = RegExp(r'^(\d-\d(?:-[A-Z])?(?:・\d-\d(?:-[A-Z])?)*)のボスマスを各?(\d+)回(?:ずつ)?([SAB])勝利(?:以上)?$');
final RegExp _goalPattern = RegExp(r'^1-6のゴールに各?(\d+)回到達$');
final RegExp _practicePattern = RegExp(r'^(?:(当日|本日|今週)中に)?(?:演習で)?(\d+)回([SAB])?勝利(?:以上)?$');

/// 「※出撃：1-2・1-3のボスマスを4回ずつA勝利以上」のような説明から数え方を作る。
/// 一部でも読み取れない文があれば null (中途半端に数えない)。編成条件は判定しない
QuestDefinition? parseKc3QuestDefinition(int id, List<String> lines) {
  final factories = <QuestCounter Function()>[];
  for (final line in lines) {
    final head = _headPattern.firstMatch(line);
    if (head == null) continue;
    final body = head.group(2)!.trim();
    switch (head.group(1)) {
      case '編成':
        continue;
      case '出撃':
        for (final clause in body.split(_clauseSeparator)) {
          final counters = _sortieClause(clause.trim());
          if (counters == null) return null;
          factories.addAll(counters);
        }
      case '演習':
        final match = _practicePattern.firstMatch(body);
        if (match == null) return null;
        final max = int.parse(match.group(2)!);
        final rank = winRankValue(match.group(3) ?? 'B');
        if (max < 1) return null;
        factories.add(() => QuestCounter(QuestCounterKind.practice, max, minRank: rank));
      default:
        return null; // 遠征・廃棄など、ここで数えない条件がある
    }
  }
  if (factories.isEmpty) return null;
  return QuestDefinition(id, () => [for (final make in factories) make()], fromKc3: true);
}

List<QuestCounter Function()>? _sortieClause(String clause) {
  final goal = _goalPattern.firstMatch(clause);
  if (goal != null) {
    final max = int.parse(goal.group(1)!);
    if (max < 1) return null;
    // 組み込みの定義の「1-6終点」と同じ
    return [() => QuestCounter(QuestCounterKind.battle, max, areas: {16}, bossOnly: true, label: '1-6終点')];
  }
  final boss = _bossPattern.firstMatch(clause);
  if (boss == null) return null;
  final max = int.parse(boss.group(2)!);
  final rank = winRankValue(boss.group(3));
  if (max < 1) return null;
  final result = <QuestCounter Function()>[];
  for (final where in boss.group(1)!.split('・')) {
    final map = where.substring(0, 3);
    final gauge = _gaugeOfBoss[where];
    // ボスが複数ある海域は、どのボスか分かるときだけ
    if (_multiGaugeMaps.contains(map) ? gauge == null : where != map) return null;
    final area = int.parse(map[0]) * 10 + int.parse(map[2]);
    result.add(() =>
        QuestCounter(QuestCounterKind.battle, max, minRank: rank, areas: {area}, bossOnly: true, gauge: gauge, label: where));
  }
  return result;
}

/// 演習の「当日中に」「今週中に」から、進捗がリセットされる周期
int? parseKc3ResetType(List<String> lines) {
  for (final line in lines) {
    final head = _headPattern.firstMatch(line);
    if (head?.group(1) != '演習') continue;
    return switch (_practicePattern.firstMatch(head!.group(2)!.trim())?.group(1)) {
      '当日' || '本日' => 1,
      '今週' => 2,
      _ => null,
    };
  }
  return null;
}

final RegExp _countSuffix = RegExp(r'x(\d+)$');

/// [獲] から後ろを、kcanotify の rewards と同じ書き方にする
String _kc3Rewards(List<String> lines) {
  List<String> items(String text) => [
        for (final item in text.split('、'))
          if (item.trim().isNotEmpty)
            item
                .trim()
                .replaceAll(RegExp(r'[\[［]'), '(')
                .replaceAll(RegExp(r'[\]］]'), ')')
                .replaceAll(',', '，')
                .replaceFirstMapped(_countSuffix, (m) => m.group(1) == '1' ? '' : '×${m.group(1)}')
      ];
  final fixed = <String>[];
  final choices = <String>[];
  var choosing = false;
  for (final (i, raw) in lines.indexed) {
    final line = (i == 0 ? raw.replaceFirst('[獲]', '') : raw).trim();
    if (line.isEmpty) continue;
    if (line.endsWith('選択報酬：') || line.endsWith('選択報酬:')) {
      choosing = true;
      // 「勲章x1、選択報酬：」のように前に付いている分
      final before = line.substring(0, line.length - 1).split('、')..removeLast();
      fixed.addAll(items(before.join('、')));
    } else if (choosing) {
      choices.add('[${items(line).join('、')}]');
    } else {
      fixed.addAll(items(line));
    }
  }
  return [
    ...fixed,
    if (choices.isNotEmpty) '${choices.length > 1 ? '二回' : ''}選択報酬：${choices.join()}',
  ].join(', ');
}

// ---- 任務の詳細 ----

/// 任務の詳細に使うデータ。[info] (kcwiki・kcanotify) がない、または使い回された ID で別の任務のときは KC3改 のもの
({QuestTreeEntry? entry, bool fromKc3}) questInfoWithKc3(int id, QuestTreeEntry? info) {
  final kc3 = kc3QuestOf(id);
  if (kc3 == null) return (entry: info, fromKc3: false);
  final otherQuest = info != null && kc3.isLimited && !sameQuestText(info.name, kc3.name);
  if (info == null || otherQuest) return (entry: kc3.treeEntry, fromKc3: true);
  return (entry: info, fromKc3: false);
}
