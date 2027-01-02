import 'dart:async';
import 'dart:io';

import 'package:conning_tower/models/net_log.dart';
import 'package:conning_tower/models/perf_monitor.dart';
import 'package:conning_tower/pages/perf_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' as intl;

Map<String, Object> _batch({
  List<List<Object>> api = const [],
  List<List<Object>> got = const [],
  List<List<Object>> slow = const [],
  int cached = 0,
}) =>
    {'type': 'net', 'api': api, 'got': got, 'slow': slow, 'cached': cached, 'cachedMs': cached * 5, 'cachedSlow': 0, 'unknown': 0, 'skipped': 1};

void main() {
  final t0 = DateTime(2027, 1, 6, 15);
  setUp(() => intl.Intl.defaultLocale = 'ja');

  test('server wait is counted by kind and by what else was loading', () {
    final log = NetLog(now: () => t0);
    log.add(_batch(api: [
      ['/api_port/port', 10, 300, 90, 400, 4000],
      ['/api_port/port', 0, 2500, 100, 2600, 3000],
    ]));
    log.add(_batch(api: [['/api_req_map/next', 0, 500, 0, 500, 1000]]), browserShown: true, appBusy: (_, __) => true);

    expect((log.wait.count, log.wait.total, log.wait.max), (3, 3300, 2500));
    expect(log.api['/api_port/port']!.whole.total, 3000);
    expect((log.alone.count, log.withBrowser.count, log.withApp.count), (2, 1, 1));
    expect(log.slow, 1);
    expect(log.slowApis.single.at, t0.subtract(const Duration(seconds: 3)));
    expect(log.longestApis.first.key, '/api_port/port');
    expect(log.skipped, 2);
    expect(netSlowApiText(log.slowApis.single), '1/6 14:59 /api_port/port 全体 2.60秒・返事待ち 2.50秒');
  });

  test('files loaded again are found, also after the app is restarted', () {
    String? saved;
    var now = t0;
    NetLog make() => NetLog(load: () => saved, save: (json) => saved = json, now: () => now);
    final log = make();
    log.add(_batch(got: [[4294967295, 1000, 50, 0], [7, 2000, 60, 0]], cached: 8));
    log.add(_batch(got: [[7, 2000, 60, 1]]));
    expect((log.got, log.bytes, log.again, log.againBytes, log.againSame), (3, 5000, 1, 2000, 1));
    expect(saved, isNull, reason: '30秒に1回までまとめて保存する');
    log.flush();

    now = now.add(const Duration(days: 1));
    final next = make();
    expect((next.got, next.cached, next.since), (3, 8, t0));
    next.add(_batch(got: [[4294967295, 1000, 50, 0]]));
    expect((next.again, next.againSame), (2, 1));
    expect(next.days.keys, ['2027-01-06', '2027-01-07']);

    // 消しても、取ったことのあるファイルは覚えている
    next.clear();
    expect(next.isEmpty, isTrue);
    final cleared = make();
    expect(cleared.isEmpty, isTrue);
    cleared.add(_batch(got: [[7, 2000, 60, 0]]));
    expect(cleared.again, 1);
  });

  test('the whole record survives saving, and it stays small', () {
    String? saved;
    var now = t0;
    final log = NetLog(save: (json) => saved = json, now: () => now);
    for (var i = 0; i < 20; i++) {
      now = t0.add(Duration(days: i));
      log.add(_batch(
        api: [for (var k = 0; k < 20; k++) ['/api_$k/x', 0, 2000 + k, 0, 2100, 100]],
        got: [for (var k = 0; k < 500; k++) [i * 500 + k, 10, 1, 0]],
        slow: [for (var k = 0; k < 5; k++) ['/kcs2/$k.png', 2048, 1500, 100]],
      ));
    }
    log.flush();
    expect(log.slowApis.length, NetLog.keepSlow);
    expect(log.slowAssets.length, NetLog.keepSlow);
    expect(log.days.length, NetLog.keepDays);
    expect(saved!.length, lessThan(60000));
    final restored = NetLog(load: () => saved, now: () => now);
    expect(netReportLines(restored), netReportLines(log));
    // 覚えておく数を超えた古いものは忘れる
    restored.add(_batch(got: [[0, 10, 1, 0], [9999, 10, 1, 0]]));
    expect(restored.again, 1);
  });

  test('broken data is ignored', () {
    final log = NetLog(load: () => '{"seen":"%"}', now: () => t0);
    log.add('x');
    log.add({'type': 'net', 'api': 'x', 'got': [[1], ['a', 'b', 'c', 'd']], 'cached': -5});
    expect(log.isEmpty, isTrue);
    expect(NetLog(load: () => 'broken').isEmpty, isTrue);
  });

  test("the app's own loading is remembered", () async {
    var now = t0;
    final traffic = AppTraffic(now: () => now);
    final gate = Completer<int>();
    final request = traffic.track(() => gate.future);
    DateTime at(int s) => t0.add(Duration(seconds: s));
    expect(traffic.during(at(1), at(2)), isTrue);
    now = at(5);
    gate.complete(3);
    expect(await request, 3);
    expect(traffic.during(at(4), at(8)), isTrue);
    expect(traffic.during(at(6), at(8)), isFalse);
    await expectLater(traffic.track<int>(() async => throw 'x'), throwsA('x'));
    expect(traffic.during(at(6), at(8)), isFalse);
  });

  testWidgets('performance page shows the game network', (tester) async {
    tester.view.physicalSize = const Size(1200, 6000);
    addTearDown(tester.view.reset);
    final m = PerfMonitor()..reset();
    final net = NetLog(now: () => t0);
    net.add(_batch(
        api: [['/api_port/port', 0, 2500, 100, 2600, 0]], got: [[7, 1048576, 60, 0], [7, 1048576, 60, 1]], cached: 8));
    await tester.pumpWidget(CupertinoApp(home: PerfPage(monitor: m, stopLog: GameStopLog(), net: net)));
    expect(find.textContaining('平均 2.50秒・最大 2.50秒 (1回)'), findsOneWidget);
    expect(find.textContaining('端末に残っていた 8個 (80%)'), findsOneWidget);
    expect(find.textContaining('うち取り直し 1個 1.0MB (同じ画面のあいだ 1個)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    final report = perfReportText(m, net: net);
    expect(report, contains('2027-01-06 返事待ち 平均 2.50秒'));
    expect(report, contains('[2秒以上かかった通信]\n1/6 15:00 /api_port/port'));
    await tester.tap(find.text('通信の記録を消す'));
    await tester.pump(const Duration(seconds: 1));
    expect(net.isEmpty, isTrue);
    expect(perfReportText(m, net: net), isNot(contains('[ゲームの通信]')));
  });

  test('the page script only reads timings and never sends the address after ?', () {
    final js = File('assets/js/kancolleNetStats.js').readAsStringSync();
    expect(js, contains("location.pathname.startsWith('/kcs2/')"));
    for (final word in ['fetch(', 'XMLHttpRequest', 'localStorage', 'cookie', 'setResourceTimingBufferSize']) {
      expect(js, isNot(contains(word)));
    }
  });
}
