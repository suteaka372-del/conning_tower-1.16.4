import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// 回数と合計と最大 (ミリ秒)
class NetTimes {
  NetTimes([this.count = 0, this.total = 0, this.max = 0]);

  int count;
  int total;
  int max;

  double get average => count == 0 ? 0 : total / count;

  void add(int ms) {
    count++;
    total += ms;
    if (ms > max) max = ms;
  }

  List<int> toJson() => [count, total, max];

  static NetTimes fromJson(dynamic json) =>
      json is List && json.length == 3 ? NetTimes(json[0] as int, json[1] as int, json[2] as int) : NetTimes();
}

/// 通信の種類ごとの時間
class NetApiStat {
  NetApiStat({NetTimes? wait, NetTimes? whole})
      : wait = wait ?? NetTimes(),
        whole = whole ?? NetTimes();

  /// サーバーの返事を待った時間
  final NetTimes wait;

  /// 送る前の待ちと、受け取りも入れた全体の時間
  final NetTimes whole;
}

/// 返事が遅かった通信1回
class NetSlowApi {
  const NetSlowApi({
    required this.at,
    required this.path,
    required this.wait,
    required this.whole,
    this.browser = false,
    this.app = false,
  });

  final DateTime at;
  final String path;
  final int wait;
  final int whole;

  /// 漫画のブラウザを表示していた
  final bool browser;

  /// アプリ自身も通信していた
  final bool app;

  List<Object> toJson() => [at.millisecondsSinceEpoch, path, wait, whole, browser, app];

  static NetSlowApi fromJson(dynamic j) => NetSlowApi(
      at: DateTime.fromMillisecondsSinceEpoch(j[0] as int),
      path: j[1] as String,
      wait: j[2] as int,
      whole: j[3] as int,
      browser: j[4] as bool,
      app: j[5] as bool);
}

/// 読み込みに時間がかかった画像など
class NetSlowAsset {
  const NetSlowAsset({required this.at, required this.path, required this.bytes, required this.ms});

  final DateTime at;
  final String path;
  final int bytes;
  final int ms;

  List<Object> toJson() => [at.millisecondsSinceEpoch, path, bytes, ms];

  static NetSlowAsset fromJson(dynamic j) => NetSlowAsset(
      at: DateTime.fromMillisecondsSinceEpoch(j[0] as int), path: j[1] as String, bytes: j[2] as int, ms: j[3] as int);
}

/// 1日分
class NetDay {
  NetDay({NetTimes? wait, this.slow = 0, this.cached = 0, this.got = 0, this.bytes = 0}) : wait = wait ?? NetTimes();

  final NetTimes wait;
  int slow;
  int cached;
  int got;
  int bytes;

  List<Object> toJson() => [wait.toJson(), slow, cached, got, bytes];

  static NetDay fromJson(dynamic j) => NetDay(
      wait: NetTimes.fromJson(j[0]), slow: j[1] as int, cached: j[2] as int, got: j[3] as int, bytes: j[4] as int);
}

/// アプリ自身の通信 (任務や装備のデータの取得など) がいつ動いていたか
class AppTraffic {
  AppTraffic({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static final AppTraffic instance = AppTraffic();

  final DateTime Function() _now;
  int _running = 0;
  DateTime? _since;
  final List<(DateTime, DateTime)> _done = [];

  Future<T> track<T>(Future<T> Function() request) async {
    if (_running++ == 0) _since = _now();
    try {
      return await request();
    } finally {
      if (--_running == 0) {
        _done.add((_since!, _now()));
        if (_done.length > 50) _done.removeAt(0);
      }
    }
  }

  /// [from] 〜 [to] の間に動いていたか
  bool during(DateTime from, DateTime to) =>
      (_running > 0 && !_since!.isAfter(to)) || _done.any((d) => !d.$1.isAfter(to) && !d.$2.isBefore(from));
}

/// ゲームの通信の記録 (端末に保存)。ゲームのページの中の kancolleNetStats.js が5秒分ずつ送ってくる
class NetLog {
  NetLog({this.load, this.save, DateTime Function()? now}) : _now = now ?? DateTime.now;

  /// これ以上待ったら「遅い」
  static const slowMs = 2000;
  static const keepSlow = 30;
  static const keepDays = 14;

  /// 取ったことのあるファイルを覚えておく数
  static const keepSeen = 8000;
  static const _maxPaths = 200;
  static const _saveInterval = Duration(seconds: 30);

  final String? Function()? load;
  final void Function(String json)? save;
  final DateTime Function() _now;

  final ValueNotifier<int> revision = ValueNotifier(0);

  DateTime? _since;
  final Map<String, NetApiStat> _api = {};
  final NetTimes _wait = NetTimes(), _withBrowser = NetTimes(), _alone = NetTimes(), _withApp = NetTimes();
  final List<NetSlowApi> _slowApis = [];
  final List<NetSlowAsset> _slowAssets = [];
  final Map<String, NetDay> _days = {};

  /// 取ったことのあるファイル (見分ける数字。古い順)
  final Set<int> _seen = {};
  int _slow = 0, _cached = 0, _cachedMs = 0, _cachedSlow = 0, _got = 0, _bytes = 0, _gotMs = 0;
  int _again = 0, _againBytes = 0, _againSame = 0, _unknown = 0, _skipped = 0;

  bool _loaded = false, _dirty = false;
  DateTime? _savedAt;

  /// 保存してある記録を読んでから返す
  T _get<T>(T Function() value) {
    _ensureLoaded();
    return value();
  }

  DateTime? get since => _get(() => _since);
  Map<String, NetApiStat> get api => _get(() => _api);
  NetTimes get wait => _get(() => _wait);

  /// 返事待ち: 漫画のブラウザを表示中・漫画もアプリの通信もなし・アプリの通信と同時
  NetTimes get withBrowser => _get(() => _withBrowser);
  NetTimes get alone => _get(() => _alone);
  NetTimes get withApp => _get(() => _withApp);

  /// [slowMs] 以上待った回数
  int get slow => _get(() => _slow);

  /// 遅かった通信と画像など (古い順)
  List<NetSlowApi> get slowApis => _get(() => _slowApis);
  List<NetSlowAsset> get slowAssets => _get(() => _slowAssets);

  /// 日ごと (2027-01-06 の形。古い順)
  Map<String, NetDay> get days => _get(() => _days);

  /// 端末に残っていたもので済んだ画像など: 数・かかった時間の合計・1秒以上かかった数
  int get cached => _get(() => _cached);
  int get cachedMs => _get(() => _cachedMs);
  int get cachedSlow => _get(() => _cachedSlow);

  /// 新しく読み込んだ画像など: 数・大きさ・時間の合計
  int get got => _get(() => _got);
  int get bytes => _get(() => _bytes);
  int get gotMs => _get(() => _gotMs);

  /// そのうち、前にも読み込んだことがあるのに取り直したもの: 数・大きさ・同じ画面のあいだの数
  int get again => _get(() => _again);
  int get againBytes => _get(() => _againBytes);
  int get againSame => _get(() => _againSame);

  /// 大きさが分からなかった数・アプリが裏にあって数えなかった数
  int get unknown => _get(() => _unknown);
  int get skipped => _get(() => _skipped);

  bool get isEmpty => wait.count == 0 && cached == 0 && got == 0 && unknown == 0 && skipped == 0;

  /// 返事待ちの平均が長い順ではなく、合計が長い順 (遊んでいて待たされた順)
  List<MapEntry<String, NetApiStat>> get longestApis =>
      api.entries.toList()..sort((a, b) => b.value.wait.total.compareTo(a.value.wait.total));

  /// ページから届いた1回分を足す。おかしな形なら何もしない
  void add(dynamic json, {bool browserShown = false, bool Function(DateTime from, DateTime to)? appBusy}) {
    if (json is! Map) return;
    _ensureLoaded();
    final now = _now();
    _since ??= now;
    final day = _day(now);

    for (final row in _rows(json['api'], 6)) {
      final path = row[0], wait = row[2], whole = row[4], ago = row[5];
      if (path is! String || wait is! int || whole is! int || ago is! int) continue;
      final name = _short(path);
      if (_api.length < _maxPaths || _api.containsKey(name)) {
        final stat = _api.putIfAbsent(name, NetApiStat.new);
        stat.wait.add(wait);
        stat.whole.add(whole);
      }
      final at = now.subtract(Duration(milliseconds: ago));
      final app = appBusy?.call(at, at.add(Duration(milliseconds: whole))) ?? false;
      _wait.add(wait);
      day.wait.add(wait);
      if (browserShown) _withBrowser.add(wait);
      if (app) _withApp.add(wait);
      if (!browserShown && !app) _alone.add(wait);
      if (whole >= slowMs) {
        _slow++;
        day.slow++;
        _slowApis.add(NetSlowApi(at: at, path: name, wait: wait, whole: whole, browser: browserShown, app: app));
      }
    }

    for (final row in _rows(json['got'], 4)) {
      final id = row[0], size = row[1], ms = row[2];
      if (id is! int || size is! int || ms is! int) continue;
      _got++;
      _bytes += size;
      _gotMs += ms;
      day.got++;
      day.bytes += size;
      // 覚え直して、最近のものとして残す
      if (_seen.remove(id)) {
        _again++;
        _againBytes += size;
        if (row[3] == 1) _againSame++;
      }
      _seen.add(id);
    }

    for (final row in _rows(json['slow'], 4)) {
      final path = row[0], size = row[1], ms = row[2], ago = row[3];
      if (path is! String || size is! int || ms is! int || ago is! int) continue;
      _slowAssets.add(
          NetSlowAsset(at: now.subtract(Duration(milliseconds: ago)), path: _short(path), bytes: size, ms: ms));
    }

    final cached = _int(json['cached']);
    _cached += cached;
    day.cached += cached;
    _cachedMs += _int(json['cachedMs']);
    _cachedSlow += _int(json['cachedSlow']);
    _unknown += _int(json['unknown']);
    _skipped += _int(json['skipped']);

    if (_slowApis.length > keepSlow) _slowApis.removeRange(0, _slowApis.length - keepSlow);
    if (_slowAssets.length > keepSlow) _slowAssets.removeRange(0, _slowAssets.length - keepSlow);
    while (_days.length > keepDays) {
      _days.remove(_days.keys.first);
    }
    if (_seen.length > keepSeen) _seen.removeAll(_seen.take(_seen.length - keepSeen).toList());

    _dirty = true;
    _savedAt ??= now;
    if (now.difference(_savedAt!) >= _saveInterval) flush();
    revision.value++;
  }

  /// まだ保存していない分を保存する (アプリが裏に回るときにも呼ぶ)
  void flush() {
    if (!_dirty) return;
    _dirty = false;
    _savedAt = _now();
    try {
      save?.call(jsonEncode(toJson()));
    } catch (_) {}
  }

  /// 記録を消す。取ったことのあるファイルは覚えたままにする (忘れると取り直しを数えられない)
  void clear() {
    _ensureLoaded();
    _reset();
    _dirty = true;
    flush();
    revision.value++;
  }

  void _reset() {
    _since = null;
    _api.clear();
    for (final t in [_wait, _withBrowser, _alone, _withApp]) {
      t.count = t.total = t.max = 0;
    }
    _slowApis.clear();
    _slowAssets.clear();
    _days.clear();
    _slow = _cached = _cachedMs = _cachedSlow = _got = _bytes = _gotMs = 0;
    _again = _againBytes = _againSame = _unknown = _skipped = 0;
  }

  Map<String, dynamic> toJson() => {
        'since': _since?.millisecondsSinceEpoch,
        'api': {
          for (final e in _api.entries) e.key: [e.value.wait.toJson(), e.value.whole.toJson()]
        },
        'times': [for (final t in [_wait, _withBrowser, _alone, _withApp]) t.toJson()],
        'slowApis': [for (final s in _slowApis) s.toJson()],
        'slowAssets': [for (final s in _slowAssets) s.toJson()],
        'days': {for (final e in _days.entries) e.key: e.value.toJson()},
        'n': [
          _slow, _cached, _cachedMs, _cachedSlow, _got, _bytes, _gotMs, //
          _again, _againBytes, _againSame, _unknown, _skipped,
        ],
        'seen': base64Encode(Uint8List.sublistView(Uint32List.fromList(_seen.toList()))),
      };

  void _ensureLoaded() {
    if (_loaded) return;
    _loaded = true;
    try {
      final text = load?.call();
      if (text != null && text.isNotEmpty) _read(jsonDecode(text) as Map);
    } catch (_) {
      // 読めない記録は捨てて、最初から数える
      _reset();
      _seen.clear();
    }
  }

  void _read(Map json) {
    _seen.addAll(Uint32List.sublistView(base64Decode(json['seen'] as String)));
    final since = json['since'] as int?;
    _since = since == null ? null : DateTime.fromMillisecondsSinceEpoch(since);
    for (final e in (json['api'] as Map).entries) {
      _api[e.key as String] = NetApiStat(wait: NetTimes.fromJson(e.value[0]), whole: NetTimes.fromJson(e.value[1]));
    }
    final times = json['times'] as List;
    for (final (i, t) in [_wait, _withBrowser, _alone, _withApp].indexed) {
      final saved = NetTimes.fromJson(times[i]);
      t.count = saved.count;
      t.total = saved.total;
      t.max = saved.max;
    }
    _slowApis.addAll((json['slowApis'] as List).map(NetSlowApi.fromJson));
    _slowAssets.addAll((json['slowAssets'] as List).map(NetSlowAsset.fromJson));
    for (final e in (json['days'] as Map).entries) {
      _days[e.key as String] = NetDay.fromJson(e.value);
    }
    final n = (json['n'] as List).cast<int>();
    _slow = n[0];
    _cached = n[1];
    _cachedMs = n[2];
    _cachedSlow = n[3];
    _got = n[4];
    _bytes = n[5];
    _gotMs = n[6];
    _again = n[7];
    _againBytes = n[8];
    _againSame = n[9];
    _unknown = n[10];
    _skipped = n[11];
  }

  NetDay _day(DateTime t) {
    final key = '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
    return _days.putIfAbsent(key, NetDay.new);
  }

  static Iterable<List> _rows(dynamic json, int length) =>
      json is List ? json.whereType<List>().where((row) => row.length == length) : const [];

  static int _int(dynamic value) => value is int && value > 0 ? value : 0;

  static String _short(String path) => path.length > 100 ? path.substring(0, 100) : path;
}
