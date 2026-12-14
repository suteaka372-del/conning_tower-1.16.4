import 'package:conning_tower/helper.dart';
import 'package:conning_tower/models/feature/kancolle/gear_bonus/gear_bonus_context.dart';
import 'package:conning_tower/models/feature/kancolle/gear_bonus/gear_bonus_engine.dart';
import 'package:conning_tower/models/feature/kancolle/gear_bonus/gear_fit.dart';
import 'package:conning_tower/models/feature/kancolle/repair_timer.dart';
import 'package:conning_tower/models/feature/kancolle/ship.dart';
import 'package:conning_tower/providers/dashboard_tab_provider.dart';
import 'package:conning_tower/widgets/equipment/equipment_common.dart';
import 'package:conning_tower/widgets/equipment/equipment_detail_page.dart';
import 'package:conning_tower/widgets/kancolle_quest_detail_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// ある艦娘にボーナスが付く装備1つ分
class ShipGearBonusRow {
  const ShipGearBonusRow({required this.gearId, required this.atZero, required this.atMax, required this.lines, required this.weight});

  final int gearId;

  /// ★0 で1つ積んだとき / ★10 で1つ積んだとき
  final Map<String, num> atZero;
  final Map<String, num> atMax;

  /// 条件の説明
  final List<String> lines;

  /// 並べる順 (★10 で1つ積んだときの合計)
  final num weight;

  bool get hasSynergy => lines.any((l) => l.contains('一緒なら'));

  bool hasStat(String stat) =>
      atMax.containsKey(stat) || atZero.containsKey(stat) || lines.any((l) => l.contains(kBonusStatNames[stat]!));
}

/// その艦娘にボーナスが付く装備の一覧 (★10 で1つ積んだときの合計が大きい順)
List<ShipGearBonusRow> shipGearBonusRows(GearBonusContext ctx, int shipMasterId) {
  final ship = ctx.bonusShip(shipMasterId);
  if (ship == null) return const [];
  final rows = <ShipGearBonusRow>[];
  for (final gear in ctx.gearMasters.values) {
    final rules = gearBonusRules(ctx.bonus.table, ship, gear);
    if (rules.isEmpty) continue;
    final lines = [for (final r in rules) ...ctx.describe(r.def, ship)];
    if (lines.isEmpty) continue;
    final atZero = ctx.bonusWith(shipMasterId, gear.id);
    final atMax = ctx.bonusWith(shipMasterId, gear.id, stars: 10);
    num weight = 0;
    for (final v in atMax.values) {
      weight += v.abs();
    }
    rows.add(ShipGearBonusRow(gearId: gear.id, atZero: atZero, atMax: atMax, lines: lines, weight: weight));
  }
  rows.sort((a, b) {
    final w = b.weight.compareTo(a.weight);
    return w != 0 ? w : a.gearId.compareTo(b.gearId);
  });
  return rows;
}

/// 艦娘 → 装備: 今ついているボーナス、ボーナスが付く装備、隠れた補正
class ShipBonusList extends ConsumerStatefulWidget {
  const ShipBonusList({super.key, required this.shipMasterId, this.ownedShip});

  final int shipMasterId;

  /// 持っている艦娘 (今の装備とレベルを使う)
  final Ship? ownedShip;

  @override
  ConsumerState<ShipBonusList> createState() => _ShipBonusListState();
}

class _ShipBonusListState extends ConsumerState<ShipBonusList> {
  /// 絞り込む能力値 (null = すべて)
  String? _stat;

  static const _stats = ['houg', 'raig', 'tyku', 'tais', 'houk', 'houm', 'saku', 'souk', 'soku'];

  @override
  Widget build(BuildContext context) {
    final data = watchKancolleData(ref, context);
    return GearBonusBuilder(builder: (context, bonus) {
      final ctx = gearBonusContextOf(data, bonus);
      final secondary = secondaryTextStyle(context);
      if (ctx == null || ctx.shipMasters[widget.shipMasterId] == null) {
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Text(repairText('ゲームを起動すると表示されます', 'Start the game to see this'), style: secondary),
        );
      }
      final owned = OwnedEquipmentIndex.of(data);
      final ship = widget.ownedShip;
      final level = ship?.level ?? 1;
      final rows = shipGearBonusRows(ctx, widget.shipMasterId);
      final shown = [for (final r in rows) if (_stat == null || r.hasStat(_stat!)) r];
      final fit = ctx.fitShip(widget.shipMasterId, level: level);
      final fitNotes = fit == null ? const <FitNote>[] : fitNotesForShip(fit, ctx.bonus.gunfit);
      final current = ship == null
          ? null
          : ctx.totals(widget.shipMasterId, [
              for (final e in [...?ship.equipment, ...?ship.exEquipment])
                if (e.itemId != null) (e.itemId!, e.level ?? 0),
            ]);

      void open(int gearId) => navigatorToCupertino(
          context, EquipmentDetailPage(gearId: gearId, shipMasterId: widget.shipMasterId, shipLevel: level));

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (current != null)
            QuestDetailSection(
              title: repairText('今ついている装備ボーナス', 'Current bonus'),
              children: [
                CupertinoListTile(
                  title: Text(current.isEmpty ? repairText('なし', 'None') : GearBonusContext.statsText(current)),
                ),
              ],
            ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(
              children: [
                _chip(repairText('すべて', 'All'), _stat == null, () => setState(() => _stat = null)),
                for (final s in _stats) _chip(kBonusStatNames[s]!, _stat == s, () => setState(() => _stat = s)),
              ],
            ),
          ),
          QuestDetailSection(
            title: repairText('ボーナスが付く装備 (${shown.length})', 'Equipment with bonus (${shown.length})'),
            footer: repairText('右は★0で1つ積んだとき (★10で違えば →★10)。行をタップすると詳しく出ます。',
                'Right: one at ★0 (→ ★10 if different). Tap for details.'),
            children: [
              if (shown.isEmpty)
                CupertinoListTile(title: Text(repairText('ありません', 'None'), style: secondary)),
              for (final r in shown)
                CupertinoListTile(
                  title: Text(ctx.gearName(r.gearId), style: const TextStyle(fontSize: 14)),
                  subtitle: Text(
                    '${_bonusText(r)}${r.hasSynergy ? repairText('・組み合わせでさらに', '・more with other gear') : ''}\n${ownedSummary(owned.gearsOf(r.gearId))}',
                    maxLines: 3,
                  ),
                  trailing: const CupertinoListTileChevron(),
                  onTap: () => open(r.gearId),
                ),
            ],
          ),
          if (fitNotes.isNotEmpty)
            QuestDetailSection(
              title: repairText('隠れた補正 (フィット)', 'Hidden fit'),
              footer: repairText('ステータス画面には出ない、命中や火力の補正です。', 'Accuracy and firepower corrections not shown in game.'),
              children: [
                for (final n in fitNotes)
                  CupertinoListTile(
                    title: Text(_gearNames(ctx, n.gearIds), style: const TextStyle(fontSize: 14), maxLines: 2),
                    subtitle: Text('${n.text}${n.uncertain ? repairText(' (確定していない)', ' (unverified)') : ''}', maxLines: 3),
                    trailing: const CupertinoListTileChevron(),
                    onTap: () => open(n.gearIds.first),
                  ),
              ],
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(gearBonusCredit(), style: secondary),
          ),
        ],
      );
    });
  }

  static String _bonusText(ShipGearBonusRow r) {
    final zero = GearBonusContext.statsText(r.atZero);
    final max = GearBonusContext.statsText(r.atMax);
    if (zero == max) return zero.isEmpty ? repairText('条件つき', 'Conditional') : zero;
    if (zero.isEmpty) return '★10: $max';
    return '$zero →★10: $max';
  }

  static String _gearNames(GearBonusContext ctx, List<int> ids) {
    final names = [for (final id in ids) if (ctx.gearMasters[id] != null) ctx.gearName(id)];
    if (names.isEmpty) return ids.map(ctx.gearName).join('・');
    if (names.length <= 3) return names.join('・');
    return '${names.take(3).join('・')} ${repairText('など${names.length}種', '+${names.length - 3}')}';
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          minSize: 28,
          color: selected ? CupertinoColors.activeBlue : CupertinoColors.tertiarySystemFill,
          borderRadius: BorderRadius.circular(14),
          onPressed: onTap,
          child: Text(label,
              style: TextStyle(fontSize: 13, color: selected ? CupertinoColors.white : CupertinoColors.label.resolveFrom(context))),
        ),
      );
}

/// 艦娘の詳細画面から開く「この艦娘に付く装備ボーナス」
class ShipBonusPage extends StatelessWidget {
  const ShipBonusPage({super.key, required this.ship});

  final Ship ship;

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        backgroundColor: CupertinoColors.systemGroupedBackground.resolveFrom(context),
        navigationBar: CupertinoNavigationBar(middle: Text(repairText('${ship.name ?? ''} の装備ボーナス', 'Bonuses: ${ship.name ?? ''}'))),
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [ShipBonusList(shipMasterId: ship.shipId, ownedShip: ship)],
          ),
        ),
      );
}
