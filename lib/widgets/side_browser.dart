import 'dart:async';
import 'dart:developer';

import 'package:conning_tower/main.dart';
import 'package:conning_tower/models/feature/kancolle/deck_builder.dart';
import 'package:conning_tower/models/feature/kancolle/repair_timer.dart';
import 'package:conning_tower/models/perf_monitor.dart';
import 'package:conning_tower/widgets/mini_game.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// ブラウザのボタンの動き。小窓モードでは右のボタン列を消して、小窓の左に横一列で出すので、
/// ブラウザの外 (ゲームの欄) からも押せるようにここで共有する
class SideBrowserNav {
  const SideBrowserNav({this.onBack, this.onForward, this.onReload, this.onShelf});

  final VoidCallback? onBack;
  final VoidCallback? onForward;
  final VoidCallback? onReload;
  final VoidCallback? onShelf;
}

final sideBrowserNavProvider = StateProvider<SideBrowserNav>((ref) => const SideBrowserNav());

/// 横のブラウザで開いてほしいページ (外部のシミュレーターなど)。入れると、ホーム画面がブラウザを表示し、ブラウザが読み込んで空に戻す
final sideBrowserRequestProvider = StateProvider<String?>((ref) => null);

/// ブラウザを置いておくか。作ってあるか表示中で、アプリが裏に回っていないとき
bool showSideBrowser({required bool created, required bool showing, required bool suspended}) =>
    (created || showing) && !suspended;

/// 漫画のブラウザを、隠してから [delay] たったら閉じる。
/// 一度開いたブラウザは隠しても裏で動き続け (ビューアの先読みなど)、電池を使うため。
/// 見ていたページは [SideBrowser.saveLastUrl] で覚えてあるので、次に開くとそこから読み込み直す
class SideBrowserCloser {
  SideBrowserCloser({required this.onClose, this.delay = const Duration(minutes: 1)});

  final VoidCallback onClose;
  final Duration delay;
  Timer? _timer;

  bool get pending => _timer != null;

  /// [showing] ブラウザを表示しているか、[created] ブラウザを作ってあるか
  void update({required bool showing, required bool created}) {
    if (showing || !created) {
      cancel();
      return;
    }
    _timer ??= Timer(delay, () {
      _timer = null;
      onClose();
    });
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
  }
}

/// 横並びモードの右側に出すブラウザ (DMMブックスの本棚など)。
/// ゲームの WebView とは別物で、ゲーム用の設定やスクリプトは入れない。
class SideBrowser extends ConsumerStatefulWidget {
  const SideBrowser({super.key});

  static const String homeUrl = 'https://book.dmm.com/shelf/';
  static const String _lastUrlKey = 'sideBrowserLastUrl';

  /// スマホ向けページで単ページ表示しやすいように iPhone の Safari を名乗る
  static const String mobileUserAgent =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';

  /// 前回開いていたページ (なければ本棚)
  static String initialUrl() {
    try {
      final url = localStorage.getString(_lastUrlKey);
      if (url != null && url.startsWith('https://')) return url;
    } catch (_) {}
    return homeUrl;
  }

  /// 次に開くときのために覚えるページか (外部のシミュレーターは覚えない。漫画のページに戻れるように)
  static bool shouldSaveUrl(String url) => url.startsWith('https://') && !url.startsWith(kKcWebUrl);

  static void saveLastUrl(String url) {
    if (!shouldSaveUrl(url)) return;
    try {
      localStorage.setString(_lastUrlKey, url);
    } catch (_) {}
  }

  @override
  ConsumerState<SideBrowser> createState() => _SideBrowserState();
}

class _SideBrowserState extends ConsumerState<SideBrowser> {
  InAppWebViewController? _controller;
  double _progress = 0;
  bool _canGoBack = false;
  bool _canGoForward = false;

  Future<void> _updateNavigationState() async {
    final controller = _controller;
    if (controller == null) return;
    final back = await controller.canGoBack();
    final forward = await controller.canGoForward();
    if (mounted) {
      setState(() {
        _canGoBack = back;
        _canGoForward = forward;
      });
      _publishNav();
    }
  }

  SideBrowserNav get _nav => SideBrowserNav(
        onBack: _canGoBack ? () => _controller?.goBack() : null,
        onForward: _canGoForward ? () => _controller?.goForward() : null,
        onReload: () => _controller?.reload(),
        onShelf: () => _controller?.loadUrl(urlRequest: URLRequest(url: WebUri(SideBrowser.homeUrl))),
      );

  void _publishNav() {
    if (mounted) ref.read(sideBrowserNavProvider.notifier).state = _nav;
  }

  late final StateController<SideBrowserNav> _navController = ref.read(sideBrowserNavProvider.notifier);

  @override
  void initState() {
    super.initState();
    _navController; // 閉じるとき (dispose) には ref を使えないので先に取っておく
    // 開いてほしいページがあればそれ、なければ前回のページ
    _initialUrl = ref.read(sideBrowserRequestProvider) ?? SideBrowser.initialUrl();
  }

  /// 最初に読み込むページ
  late final String _initialUrl;

  @override
  void dispose() {
    // 閉じたブラウザのボタンが押せないように (小窓の左のボタン列)。画面を作り直している最中には変えられないので後で
    final nav = _navController;
    Future.microtask(() => nav.state = const SideBrowserNav());
    super.dispose();
  }

  void _clearRequest() {
    Future.microtask(() {
      if (mounted) ref.read(sideBrowserRequestProvider.notifier).state = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    // 開いているときに、ほかの画面から「このページを開いて」と頼まれた
    ref.listen<String?>(sideBrowserRequestProvider, (_, url) {
      final controller = _controller;
      if (url == null || controller == null) return;
      controller.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
      _clearRequest();
    });
    // ゲームを小さくするボタンは縦画面だけ (横画面は境目のつまみで幅を変えられる)
    final portrait = MediaQuery.of(context).orientation == Orientation.portrait;
    final miniGame = ref.watch(miniGameProvider);
    final nav = _nav;
    return SideBrowserLayout(
      // 縦画面の小窓モードでは右のボタン列を消して、漫画を横幅いっぱいにする (ボタンは小窓の左)
      showBar: !(portrait && miniGame),
      content: Stack(
        children: [
          InAppWebView(
            initialUrlRequest: URLRequest(url: WebUri(_initialUrl)),
            initialSettings: InAppWebViewSettings(
              javaScriptEnabled: true,
              userAgent: SideBrowser.mobileUserAgent,
              preferredContentMode: UserPreferredContentMode.MOBILE,
              javaScriptCanOpenWindowsAutomatically: true,
              supportZoom: true,
              allowsInlineMediaPlayback: true,
              isElementFullscreenEnabled: false,
              allowsBackForwardNavigationGestures: true,
            ),
            onWebViewCreated: (controller) {
              _controller = controller;
              _publishNav();
              // 作っている間に頼まれたページがあれば開く。最初の読み込みで使った分も含めて空に戻す
              final pending = ref.read(sideBrowserRequestProvider);
              if (pending != null && pending != _initialUrl) controller.loadUrl(urlRequest: URLRequest(url: WebUri(pending)));
              _clearRequest();
            },
            onProgressChanged: (controller, progress) {
              PerfMonitor.instance.countBrowserEvent('progress');
              if (mounted) setState(() => _progress = progress / 100);
            },
            onLoadStop: (controller, url) {
              PerfMonitor.instance.countBrowserEvent('loadStop');
              if (url != null) SideBrowser.saveLastUrl(url.toString());
              _updateNavigationState();
            },
            onUpdateVisitedHistory: (controller, url, isReload) {
              PerfMonitor.instance.countBrowserEvent('history');
              if (url != null) SideBrowser.saveLastUrl(url.toString());
              _updateNavigationState();
            },
            // 新しいウインドウ (ビューアなど) は同じ画面で開く
            onCreateWindow: (controller, action) async {
              final url = action.request.url;
              if (url != null) {
                await controller.loadUrl(urlRequest: URLRequest(url: url));
              }
              return false;
            },
            onReceivedError: (controller, request, error) {
              log('side browser error: ${error.description}');
            },
          ),
          if (_progress < 1.0)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: SizedBox(
                height: 2,
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: _progress.clamp(0.0, 1.0),
                  child: const ColoredBox(color: CupertinoColors.activeBlue),
                ),
              ),
            ),
        ],
      ),
      bar: SideBrowserBar(
        onBack: nav.onBack,
        onForward: nav.onForward,
        onReload: nav.onReload,
        onShelf: nav.onShelf,
        miniGame: miniGame,
        onMiniGame: portrait ? () => ref.read(miniGameProvider.notifier).state = !miniGame : null,
      ),
    );
  }
}

/// ページを縦いっぱいに表示し、ボタンは右側に縦に並べる (縦長の漫画1ページのため上下に枠を取らない)
class SideBrowserLayout extends StatelessWidget {
  const SideBrowserLayout({super.key, required this.content, required this.bar, this.showBar = true});

  final Widget content;
  final Widget bar;

  /// false なら右のボタン列を出さない。ページ ([content]) は最初の子のままなので作り直されない
  final bool showBar;

  @override
  Widget build(BuildContext context) {
    // 縦画面では上のステータスバー (時計など) の下から表示する。横並びでは上の余白は 0
    return SafeArea(
      left: false,
      right: false,
      bottom: false,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: content),
          if (showBar) bar,
        ],
      ),
    );
  }
}

/// 右側の縦のボタン列。上に「戻る・進む」、下に「再読み込み・本棚」。
/// 真ん中は空けておく (向きによってはカメラ (Dynamic Island) がここに来るため)
class SideBrowserBar extends StatelessWidget {
  const SideBrowserBar({
    super.key,
    required this.onBack,
    required this.onForward,
    required this.onReload,
    required this.onShelf,
    this.miniGame = false,
    this.onMiniGame,
  });

  static const double width = 44;

  final VoidCallback? onBack;
  final VoidCallback? onForward;
  final VoidCallback? onReload;
  final VoidCallback? onShelf;

  /// ゲームを小窓にしているか (ボタンの絵を切り替える)
  final bool miniGame;

  /// ゲームを小さく / 元に戻す。null ならボタンを出さない (横画面)
  final VoidCallback? onMiniGame;

  @override
  Widget build(BuildContext context) {
    // 下の端はホームバーのスワイプと重ならないように少し上げる
    final bottomInset = MediaQuery.of(context).padding.bottom;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: CupertinoColors.systemGroupedBackground.resolveFrom(context),
        border: Border(left: BorderSide(color: CupertinoColors.separator.resolveFrom(context), width: 0.5)),
      ),
      child: SizedBox(
        width: width,
        child: Column(
          children: [
            const SizedBox(height: 4),
            _BarButton(icon: CupertinoIcons.back, label: repairText('戻る', 'Back'), onPressed: onBack),
            _BarButton(icon: CupertinoIcons.forward, label: repairText('進む', 'Forward'), onPressed: onForward),
            const Spacer(),
            if (onMiniGame != null)
              _BarButton(
                icon: miniGame ? CupertinoIcons.arrow_up_left_arrow_down_right : CupertinoIcons.arrow_down_right_arrow_up_left,
                label: miniGame
                    ? repairText('ゲームを元の大きさに戻す', 'Restore the game size')
                    : repairText('ゲームを小さくする', 'Shrink the game'),
                onPressed: onMiniGame,
              ),
            _BarButton(icon: CupertinoIcons.refresh, label: repairText('再読み込み', 'Reload'), onPressed: onReload),
            _BarButton(icon: CupertinoIcons.book, label: repairText('本棚', 'Shelf'), onPressed: onShelf),
            SizedBox(height: bottomInset > 0 ? bottomInset : 4),
          ],
        ),
      ),
    );
  }
}

/// 小窓モードで小窓の左の空き地に出す、ブラウザのボタンの横一列 (左寄せ)
class SideBrowserRow extends ConsumerWidget {
  const SideBrowserRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nav = ref.watch(sideBrowserNavProvider);
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _BarButton(icon: CupertinoIcons.back, label: repairText('戻る', 'Back'), onPressed: nav.onBack),
            _BarButton(icon: CupertinoIcons.forward, label: repairText('進む', 'Forward'), onPressed: nav.onForward),
            _BarButton(icon: CupertinoIcons.refresh, label: repairText('再読み込み', 'Reload'), onPressed: nav.onReload),
            _BarButton(icon: CupertinoIcons.book, label: repairText('本棚', 'Shelf'), onPressed: nav.onShelf),
            _BarButton(
              icon: CupertinoIcons.arrow_up_left_arrow_down_right,
              label: repairText('ゲームを元の大きさに戻す', 'Restore the game size'),
              onPressed: () => ref.read(miniGameProvider.notifier).state = false,
            ),
          ],
        ),
      ),
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton({required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      button: true,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        minSize: 44,
        onPressed: onPressed == null
            ? null
            : () {
                HapticFeedback.lightImpact();
                onPressed!();
              },
        child: Icon(icon, size: 24),
      ),
    );
  }
}
