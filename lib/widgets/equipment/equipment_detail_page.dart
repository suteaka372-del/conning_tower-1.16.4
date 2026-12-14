import 'package:conning_tower/helper.dart';
import 'package:conning_tower/models/feature/kancolle/gear_bonus/gear_bonus_context.dart';
import 'package:conning_tower/models/feature/kancolle/gear_bonus/gear_bonus_engine.dart';
import 'package:conning_tower/models/feature/kancolle/gear_bonus/gear_fit.dart';
import 'package:conning_tower/models/feature/kancolle/gear_bonus/gear_improvement.dart';
import 'package:conning_tower/models/feature/kancolle/repair_timer.dart';
import 'package:conning_tower/providers/dashboard_tab_provider.dart';
import 'package:conning_tower/widgets/equipment/equipment_common.dart';
import 'package:conning_tower/widgets/kancolle_item_improve_viewer.dart';
import 'package:conning_tower/widgets/kancolle_quest_detail_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 装備のページ: 性能・所持・改修による効果・装備ボーナス・隠れた補正・改修工廠
class EquipmentDetailPage extends ConsumerStatefulWidget {
  const EquipmentDetailPage({super.key, required this.gearId, this.shipMasterId, this.shipLevel = 1});

  final int gearId;

  /// 艦娘から開いたときは、その艦娘の分を一番上に出す
  final int? shipMasterId;
  final int shipLevel;

  @override
  ConsumerState<EquipmentDetailPage> createState() => _EquipmentDetailPageState();
}

class _EquipmentDetailPageState extends ConsumerState<EquipmentDetailPage> {
  /// 装備ボーナスの一覧で、持っている艦娘だけを出す
  bool _ownedShips = true;

  @override
  Widget build(BuildContext context) {
    final data = watchKancolleData(ref, context);
    return GearBonusBuilder(builder: (context, bonus) {
      final ctx = gearBonusContextOf(data, bonus);
      final gear = ctx?.gearMasters[widget.gearId];
      final owned = OwnedEquipmentIndex.of(data);
      final secondary = secondaryTextStyle(context);
      final name = gear?.name ?? data.dataInfo.slotItemInfo?[widget.gearId]?.apiName ?? '#${widget.gearId}';
      return CupertinoPageScaffold(
        backgroundColor: CupertinoColors.systemGroupedBackground.resolveFrom(context),
        navigationBar: CupertinoNavigationBar(middle: Text(name, overflow: TextOverflow.ellipsis)),
        child: SafeArea(
          bottom: false,
          child: ctx == null || gear == null
              ? Center(
                  child: Text(repairText('ゲームを起動すると表示されます', 'Start the game to see this'), style: secondary))
              : ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    if (widget.shipMasterId != null) ..._forShip(ctx, gear, widget.shipMasterId!, secondary),
                    _basic(ctx, gear, data.dataInfo.equipmentTypeNameMap),
                    _owned(owned.gearsOf(gear.id), secondary),
                    _improvement(gear),
                    _bonusShips(ctx, gear, owned, secondary),
                    _fit(ctx, gear),
                    CupertinoListSection.insetGrouped(
                      children: [
                        CupertinoListTile(
                          title: Text(repairText('改修工廠 (曜日と二番艦)', 'Improvement arsenal')),
                          trailing: const CupertinoListTileChevron(),
                          onTap: () => navigatorToCupertino(context, const KancolleItemImproveViewer()),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Text(gearBonusCredit(), style: secondary),
                    ),
                  ],
                ),
        ),
      );
    });
  }

  static String _value(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  /// 艦娘から開いたとき: その艦娘に付くボーナス
  List<Widget> _forShip(GearBonusContext ctx, BonusGearMaster gear, int shipId, TextStyle secondary) {
    final lines = ctx.describeFor(shipId, gear.id);
    final rows = <Widget>[];
    String? previous;
    for (var stars = 0; stars <= 10; stars++) {
      final text = GearBonusContext.statsText(ctx.bonusWith(shipId, gear.id, stars: stars));
      if (text == previous) continue;
      previous = text;
      rows.add(CupertinoListTile(
        title: Text(stars == 0 ? repairText('★0 から', 'From ★0') : repairText('★$stars から', 'From ★$stars')),
        additionalInfo: Text(text.isEmpty ? '-' : text),
      ));
    }
    final two = GearBonusContext.statsText(ctx.bonusWith(shipId, gear.id, count: 2));
    final fit = ctx.fitShip(shipId, level: widget.shipLevel);
    final fitNotes = fit == null
        ? const <FitNote>[]
        : [for (final n in fitNotesForShip(fit, ctx.bonus.gunfit)) if (n.gearIds.contains(gear.id)) n];
    return [
      QuestDetailSection(
        title: repairText('${ctx.shipName(shipId)} に付くボーナス', 'Bonus on ${ctx.shipName(shipId)}'),
        footer: lines.isEmpty ? repairText('この艦娘には装備ボーナスはありません', 'No visible bonus on this ship') : lines.join('\n'),
        children: [
          if (lines.isNotEmpty) ...[
            ...rows,
            CupertinoListTile(title: Text(repairText('★0 を2つ', 'Two at ★0')), additionalInfo: Text(two.isEmpty ? '-' : two)),
          ],
        ],
      ),
      if (fitNotes.isNotEmpty)
        QuestDetailSection(
          title: repairText('${ctx.shipName(shipId)} の隠れた補正', 'Hidden fit on ${ctx.shipName(shipId)}'),
          children: [
            for (final n in fitNotes)
              CupertinoListTile(title: Text(n.text, maxLines: 3), subtitle: n.uncertain ? Text(repairText('確定していない', 'Unverified')) : null),
          ],
        ),
    ];
  }

  Widget _basic(GearBonusContext ctx, BonusGearMaster gear, Map<int, String>? typeNames) {
    final stats = [
      for (final key in ['houg', 'raig', 'baku', 'tyku', 'tais', 'saku', 'houm', 'houk', 'souk', 'leng'])
        if (gear.stat(key) != 0) '${kBonusStatNames[key]}${gear.stat(key) > 0 ? '+' : ''}${gear.stat(key)}',
    ];
    return QuestDetailSection(
      title: repairText('性能', 'Stats'),
      children: [
        CupertinoListTile(
          title: Text(typeNames?[gear.type2] ?? repairText('種類 ${gear.type2}', 'Type ${gear.type2}')),
          subtitle: Text(stats.isEmpty ? '-' : stats.join(' '), maxLines: 3),
        ),
      ],
    );
  }

  Widget _owned(List<OwnedGear> gears, TextStyle secondary) {
    final equipped = [for (final g in gears) if (g.ship != null) g];
    return QuestDetailSection(
      title: repairText('所持', 'Owned'),
      children: [
        CupertinoListTile(
          title: Text(ownedSummary(gears)),
          subtitle: gears.isEmpty ? null : Text(starsBreakdown(gears), maxLines: 3),
        ),
        for (final g in equipped.take(30))
          CupertinoListTile(
            title: Text('${g.ship!.name ?? ''} Lv${g.ship!.level}', style: const TextStyle(fontSize: 14)),
            additionalInfo: Text(g.stars > 0 ? '★${g.stars}' : '★0'),
          ),
        if (equipped.length > 30)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 4),
            child: Text(repairText('ほか${equipped.length - 30}隻', '${equipped.length - 30} more'), style: secondary),
          ),
      ],
    );
  }

  Widget _improvement(BonusGearMaster gear) {
    final kinds = gearImprovementKinds(gear);
    return QuestDetailSection(
      title: repairText('改修による効果', 'Improvement effects'),
      footer: kinds.isEmpty
          ? repairText('改修による効果は分かっていません (改修できない装備か、効果がない装備です)', 'No known improvement effect')
          : repairText('ステータス画面には出ず、戦闘などの計算で足されます。', 'Not shown on the status screen; added in battle formulas.'),
      children: [
        for (final k in kinds)
          CupertinoListTile(
            title: Text(k.label, style: const TextStyle(fontSize: 14)),
            subtitle: Text(
              '${[for (final s in [1, 2, 4, 6, 8, 10]) '★$s +${_value(gearImprovementBonus(gear, s, k))}'].join('  ')}\n${k.where}',
              maxLines: 3,
            ),
          ),
      ],
    );
  }

  Widget _bonusShips(GearBonusContext ctx, BonusGearMaster gear, OwnedEquipmentIndex owned, TextStyle secondary) {
    final ownedIds = owned.shipMasterIds;
    final groups = ctx.shipsWithBonus(gear.id, shipIds: _ownedShips ? ownedIds : null);
    return QuestDetailSection(
      title: repairText('装備ボーナス (付く艦娘)', 'Visible bonuses (ships)'),
      footer: repairText('ステータス画面の数値に足されるボーナスです。', 'Added to the numbers on the status screen.'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
          child: CupertinoSlidingSegmentedControl<bool>(
            groupValue: _ownedShips,
            children: {
              true: Text(repairText('持っている艦娘', 'My ships')),
              false: Text(repairText('全艦娘', 'All ships')),
            },
            onValueChanged: (v) => setState(() => _ownedShips = v ?? true),
          ),
        ),
        if (groups.isEmpty)
          CupertinoListTile(
            title: Text(repairText('ボーナスが付く艦娘はいません', 'No ship gets a bonus'), style: secondary),
          ),
        for (final g in groups)
          CupertinoListTile(
            title: Text(g.lines.join('\n'), style: const TextStyle(fontSize: 14), maxLines: 8),
            subtitle: Text(_shipNames(ctx, g.shipIds), maxLines: 6),
          ),
      ],
    );
  }

  static String _shipNames(GearBonusContext ctx, List<int> ids) {
    final names = [for (final id in ids) ctx.shipName(id)];
    if (names.length <= 40) return names.join('、');
    return '${names.take(40).join('、')} ${repairText('ほか${names.length - 40}隻', '+${names.length - 40}')}';
  }

  Widget _fit(GearBonusContext ctx, BonusGearMaster gear) {
    final notes = fitNotesForGear(gear.id);
    final battleships = battleshipGunFitsForGear(ctx.bonus.gunfit, gear.id);
    if (notes.isEmpty && battleships.isEmpty) return const SizedBox.shrink();
    String bbText(({List<int> shipIds, double day, double night, double married, bool unknown}) f) {
      if (f.unknown) return repairText('命中の補正は分かっていない', 'Unknown');
      final day = '${f.day >= 0 ? '+' : ''}${_value(f.day)}';
      final night = '${f.night >= 0 ? '+' : ''}${_value(f.night)}';
      final married = f.married != 1 ? repairText(' (ケッコン後 ×${f.married})', ' (married ×${f.married})') : '';
      return day == night ? '命中 $day×√個数$married' : '命中 昼$day・夜$night×√個数$married';
    }

    return QuestDetailSection(
      title: repairText('隠れた補正 (フィット)', 'Hidden fit'),
      footer: repairText('ステータス画面には出ない、命中や火力の補正です。', 'Accuracy and firepower corrections not shown in game.'),
      children: [
        for (final n in notes)
          CupertinoListTile(
            title: Text(n.shipLabel, style: const TextStyle(fontSize: 14)),
            subtitle: Text('${n.text}${n.uncertain ? repairText(' (確定していない)', ' (unverified)') : ''}', maxLines: 3),
          ),
        for (final f in battleships)
          CupertinoListTile(
            title: Text(bbText(f), style: const TextStyle(fontSize: 14)),
            subtitle: Text(f.shipIds.map(ctx.shipName).join('、'), maxLines: 4),
          ),
      ],
    );
  }
}
