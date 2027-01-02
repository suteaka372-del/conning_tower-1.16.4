import 'dart:async';
import 'dart:developer';
import 'dart:math' as math;

import 'package:circular_menu/circular_menu.dart';
import 'package:conning_tower/constants.dart';
import 'package:conning_tower/generated/l10n.dart';
import 'package:conning_tower/helper.dart';
import 'package:conning_tower/main.dart';
import 'package:conning_tower/models/feature/kancolle/senka.dart';
import 'package:conning_tower/models/perf_monitor.dart';
import 'package:flutter/foundation.dart';
import 'package:conning_tower/models/data/kcwiki/kcwiki_data.dart';
import 'package:conning_tower/models/feature/kancolle/data.dart';
import 'package:conning_tower/models/feature/kancolle/raw_data.dart';
import 'package:conning_tower/pages/dashboard.dart';
import 'package:conning_tower/pages/tasks_sheet.dart';
import 'package:conning_tower/pages/webview.dart';
import 'package:conning_tower/providers/net_log.dart';
import 'package:conning_tower/providers/alert_provider.dart';
import 'package:conning_tower/providers/generatable/device_provider.dart';
import 'package:conning_tower/providers/generatable/kcwiki_data_provider.dart';
import 'package:conning_tower/providers/generatable/settings_provider.dart';
import 'package:conning_tower/providers/generatable/webview_provider.dart';
import 'package:conning_tower/providers/kancolle_data_provider.dart';
import 'package:conning_tower/providers/raw_data_provider.dart';
import 'package:conning_tower/routes/functional_layer.dart';
import 'package:conning_tower/widgets/controls.dart';
import 'package:conning_tower/widgets/dialog.dart';
import 'package:conning_tower/widgets/indexed_stack.dart';
import 'package:conning_tower/widgets/mini_game.dart';
import 'package:conning_tower/widgets/modal_sheets.dart';
import 'package:conning_tower/widgets/side_browser.dart';
import 'package:conning_tower/widgets/side_resize_handle.dart';
import 'package:conning_tower/widgets/sidebar.dart';
import 'package:conning_tower/widgets/texts.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';

import '../utils/toast.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({Key? key, this.cookieManager}) : super(key: key);
  final CookieManager? cookieManager;

  @override
  HomePageState createState() => HomePageState();
}

class HomePageState extends ConsumerState<HomePage> {
  late final AppLifecycleListener _lifecycle;
  late Alignment fabAlignment;
  late bool showControls;

  /// 横画面でゲーム画面の右にダッシュボードを並べるか (左メニューのボタンで切り替え)
  bool landscapeDashboard = false;

  /// 横並びの右側に出すもの (ダッシュボード / ブラウザ)
  SidePanel sidePanel = SidePanel.dashboard;

  /// ブラウザは一度開いたら、ダッシュボードに切り替えても読んでいるページを保つ
  bool _browserCreated = false;

  /// 隠したブラウザを1分後に閉じる (電池のため)
  late final SideBrowserCloser _browserCloser = SideBrowserCloser(onClose: () {
    if (mounted && sidePanel != SidePanel.browser) setState(() => _browserCreated = false);
  });

  /// アプリが裏に回っている間はブラウザを閉じておく (画面ロックしたまま寝ても漫画の分のメモリを使わないように)。
  /// 戻ったら最後のページから読み込み直す
  bool _browserSuspended = false;

  void _closeBrowserInBackground() {
    _browserCloser.cancel();
    if (!mounted || !(_browserCreated || sidePanel == SidePanel.browser)) return;
    setState(() {
      _browserSuspended = true;
      _browserCreated = false;
    });
  }

  void _updateBrowserCloser() =>
      _browserCloser.update(showing: sidePanel == SidePanel.browser, created: _browserCreated);

  /// 横並び時のダッシュボード幅の割合 (境目のドラッグで変更、既定は半分)
  double sideRatio = SideBySideLayout.defaultRatio;

  /// 境目をドラッグ中のプレビュー位置 (null ならドラッグしていない)
  double? _dragPreviewX;
  SideBySideLayout? _sideLayout;
  final GlobalKey _mainAreaKey = GlobalKey();
  bool showNewVersion = false;
  bool setUp = true;
  PackageInfo _packageInfo = PackageInfo(
    appName: 'Unknown',
    packageName: 'Unknown',
    version: 'Unknown',
    buildNumber: 'Unknown',
    buildSignature: 'Unknown',
    installerStore: 'Unknown',
  );

  @override
  void initState() {
    super.initState();
    
    showControls = true;
    try {
      landscapeDashboard = localStorage.getBool("landscapeDashboard") ?? false;
      sidePanel = localStorage.getString("landscapeSidePanel") == "browser" ? SidePanel.browser : SidePanel.dashboard;
      _browserCreated = sidePanel == SidePanel.browser;
      sideRatio = localStorage.getDouble("landscapeDashboardRatio") ?? SideBySideLayout.defaultRatio;
    } catch (_) {}

    _initPackageInfo();
    // 動作の重さの計測 (設定の「動作の重さ」で見られる)
    // ゲーム画面が見えている = アプリが表に出ていて、ツール・設定などの画面 (selectedIndex 1 以降) に隠れていない
    PerfMonitor.instance.gameShownProbe =
        () => mounted && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed && selectedIndex == 0;
    PerfMonitor.instance.start();
    // 任務の進捗はまとめて保存しているので、アプリが裏に回るときに書き出す
    _lifecycle = AppLifecycleListener(
      onInactive: KancolleData.flushQuestProgress,
      onHide: () {
        KancolleData.flushQuestProgress();
        senkaStore.flush();
        netLog.flush();
        _closeBrowserInBackground();
      },
      onShow: () {
        if (_browserSuspended && mounted) setState(() => _browserSuspended = false);
      },
    );

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.delayed(const Duration(seconds: 1));
      await showNewVersionInfo();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _browserCloser.cancel();
    KancolleData.flushQuestProgress();
    super.dispose();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
  }

  void _tapSidePanel(SidePanel tapped) {
    HapticFeedback.mediumImpact();
    final next = SidePanelState(open: landscapeDashboard, panel: sidePanel).tap(tapped);
    setState(() {
      landscapeDashboard = next.open;
      sidePanel = next.panel;
      if (next.isShowing(SidePanel.browser)) _browserCreated = true;
    });
    _updateBrowserCloser();
    try {
      localStorage.setBool("landscapeDashboard", landscapeDashboard);
      localStorage.setString("landscapeSidePanel", sidePanel.name);
    } catch (_) {}
  }

  /// ほかの画面から「横のブラウザでこのページを開いて」と頼まれた (外部のシミュレーターなど): ブラウザを表示する
  void _showBrowserForRequest() {
    setState(() {
      landscapeDashboard = true;
      sidePanel = SidePanel.browser;
      _browserCreated = true;
      _browserSuspended = false;
    });
    _updateBrowserCloser();
    try {
      localStorage.setBool("landscapeDashboard", landscapeDashboard);
      localStorage.setString("landscapeSidePanel", sidePanel.name);
    } catch (_) {}
  }

  /// 縦画面: 上のダッシュボード欄をブラウザ ⇔ ダッシュボードで切り替える
  void _togglePortraitBrowser() {
    HapticFeedback.mediumImpact();
    setState(() {
      sidePanel = sidePanel == SidePanel.browser ? SidePanel.dashboard : SidePanel.browser;
      if (sidePanel == SidePanel.browser) _browserCreated = true;
    });
    _updateBrowserCloser();
    try {
      localStorage.setString("landscapeSidePanel", sidePanel.name);
    } catch (_) {}
  }

  void _saveSideRatio() {
    try {
      localStorage.setDouble("landscapeDashboardRatio", sideRatio);
    } catch (_) {}
  }

  double? _localX(Offset globalPosition) {
    final box = _mainAreaKey.currentContext?.findRenderObject();
    if (box is! RenderBox) return null;
    return box.globalToLocal(globalPosition).dx;
  }

  void _onSideDragUpdate(Offset globalPosition) {
    final layout = _sideLayout;
    final x = _localX(globalPosition);
    if (layout == null || x == null) return;
    final width = layout.dashboardWidthAt(x, gameFirst: true);
    setState(() => _dragPreviewX = layout.handleCenterFor(width, gameFirst: true));
  }

  void _onSideDragEnd() {
    final layout = _sideLayout;
    final x = _dragPreviewX;
    if (layout == null || x == null) {
      setState(() => _dragPreviewX = null);
      return;
    }
    final width = layout.dashboardWidthAt(x, gameFirst: true);
    setState(() {
      sideRatio = layout.ratioFor(width);
      _dragPreviewX = null;
    });
    _saveSideRatio();
  }

  void _resetSideRatio() {
    setState(() {
      sideRatio = SideBySideLayout.defaultRatio;
      _dragPreviewX = null;
    });
    _saveSideRatio();
  }

  Future<void> _initPackageInfo() async {
    final info = await PackageInfo.fromPlatform();
    setState(() {
      _packageInfo = info;
    });
    var preVersion = localStorage.getString("preVersion");
    var version = info.version;
    if (preVersion != null) {
      if (version != preVersion) {
        showNewVersion = true;
      }
    } else {
      showNewVersion = true;
    }
  }

  Future<void> showNewVersionInfo() async {
    if (showNewVersion && kReleaseChannel == ReleaseChannel.store) {
      showAdaptiveDialog(
          context: context,
          barrierDismissible: true,
          builder: (builder) {
            return AlertDialog.adaptive(
              title: Text(S.current.VersionUpdateTitle),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(S.current.VersionUpdateContent),
                  textLink(S.of(context).DocsNewUrl,
                      S.of(context).VersionUpdateLinkText),
                ],
              ),
              actions: [
                adaptiveAction(
                  context: context,
                  child: Text(S.of(context).TextYes),
                  onPressed: () {
                    var version = _packageInfo.version;
                    localStorage.setString("preVersion", version);
                    Navigator.of(context).pop();
                  },
                )
              ],
            );
          });
    }
  }


  final Map<FunctionName, String> _functionName = {
    FunctionName.portrait: S.current.SettingsPortrait,
    FunctionName.landscapeLeft: S.current.SettingsLandscapeLeft,
    FunctionName.landscapeRight: S.current.SettingsLandscapeRight,
    FunctionName.bottomPadding: S.current.AppBottomSafe,
    FunctionName.hideControls: S.current.AppControlsHide,
    FunctionName.screenShot: S.current.TakeScreenshot,
    FunctionName.showTaskPage: S.current.TaskReminders
  };

  final Map<FunctionName, IconData> _functionIcon = {
    FunctionName.portrait: CupertinoIcons.device_phone_portrait,
    FunctionName.landscapeLeft: CupertinoIcons.device_phone_landscape,
    FunctionName.landscapeRight: CupertinoIcons.device_phone_landscape,
    FunctionName.bottomPadding: CupertinoIcons.rectangle_dock,
    FunctionName.hideControls: CupertinoIcons.arrow_left_right_square,
    FunctionName.screenShot: CupertinoIcons.camera_viewfinder,
    FunctionName.showTaskPage: CupertinoIcons.square_list
  };

  void enableListener(WidgetRef ref, BuildContext context) {
    // listen the provider to make it not disposed
    ref.listen(kcWikiDataStateProvider,
        (previous, AsyncValue<KcWikiData> next) {
      log("kcwiki rebuild");
    });

    ref.listen(rawDataProvider, (previous, RawData next) {
      // 届いたデータの中身 (大きいものは数百KB) を毎回書き出すと重いので、開発中だけ
      if (kDebugMode) {
        log(next.source);
        log(next.params.toString());
        log(next.data);
      }
      PerfMonitor.instance.measureApi(next.source.split('kcsapi').last, () {
        ref
            .read(kancolleDataProvider.notifier)
            .update((state) => state.parseWith(next));
      });
    });

    ref.listen(kancolleDataProvider,
        (KancolleData? previous, KancolleData next) {
      log("listen kancolleDataProvider");
    });

    ref.listen(alertStateProvider, (previous, Alert next) {
      log(next.toString());
      if (next.title != "") {
        HapticFeedback.heavyImpact();
        List<Widget> actions = [
          adaptiveAction(
            context: context,
            child: Text(
              S.of(context).TextYes,
              style: const TextStyle(
                  color: CupertinoColors.destructiveRed),
            ),
            onPressed: () => Navigator.of(context).pop(),
          )
        ];
        if (next.title == "Error") {
          actions.add(
            adaptiveAction(
              context: context,
              child: Text(
                S.of(context).TextCopyToClipboard,
                style: const TextStyle(
                    color: CupertinoColors.activeBlue),
              ),
              onPressed: () async {
                Navigator.of(context).pop();
                await Clipboard.setData(ClipboardData(text: next.data ?? ""));
                Toast.showSuccess(title: S.current.TextCopyToClipboardSuccess);
              },
            ),
          );
        }
        if (next.title == S.current.TextLDamage) {
          actions.add(
            adaptiveAction(
              context: context,
              child: Text(
                S.of(context).AppControlsReload,
                style: const TextStyle(
                    color: CupertinoColors.activeBlue),
              ),
              onPressed: () {
                ref.read(webControllerProvider.notifier).reload();
                Navigator.of(context).pop();
              },
            ),
          );
        }

        showAdaptiveDialog(
            context: context,
            barrierDismissible: false,
            builder: (builder) {
              return PointerInterceptor(
                child: AlertDialog.adaptive(
                  title: Text(next.title),
                  content:
                  SelectableText(next.content),
                  actions: actions,
                ),
              );
            });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // final webController = ref.watch(webControllerProvider.notifier);
    final deviceManager = ref.watch(deviceManagerProvider.notifier);
    deviceManager.setPreferredDeviceOrientation();
    Size size = MediaQuery.of(context).size;
    bool useStack = size.width <= 1024;
    final settings = ref.watch(settingsProvider);
    final miniGame = ref.watch(miniGameProvider);
    // 「動作の重さ」用: 漫画のブラウザを表示している間の描き直しを数える
    ref.listen<String?>(sideBrowserRequestProvider, (_, url) {
      if (url != null) _showBrowserForRequest();
    });
    PerfMonitor.instance.browserShown =
        sidePanel == SidePanel.browser && !_browserSuspended && settings.showDashboardInHome;

    if (setUp) {
      setUp = false;
    }

    if (settings.useKancolleListener) {
      enableListener(ref, context);
    }

    final Map<FunctionName, Function> functionMap = {
      FunctionName.naviDashboard: () {
        navigatorToCupertino(context,
            Scaffold(body: DashboardPage(notifyParent: () => setState(() {}))));
      },
      FunctionName.toggleDashboard: () => _tapSidePanel(SidePanel.dashboard),
      FunctionName.toggleBrowser: () {
        if (MediaQuery.of(context).orientation == Orientation.portrait) {
          _togglePortraitBrowser();
        } else {
          _tapSidePanel(SidePanel.browser);
        }
      },
      FunctionName.showTaskPage: () async {
        showCupertinoModalBottomSheet(
          expand: true,
          context: context,
          backgroundColor: Colors.transparent,
          builder: (context) => const TasksSheet(),
        );
      },
      FunctionName.bottomPadding: () {
        ref.watch(settingsProvider.notifier).setBool('bottomPadding', !settings.bottomPadding);
      },
      FunctionName.hideControls: () {
        setState(() {
          showControls = false;
        });
      },
      FunctionName.screenShot: () {
        ref.read(webControllerProvider.notifier).saveScreenShot();
      },
      FunctionName.toolBox: () {
        List<Widget> items = [
          ListTile(
            title: Text(S.of(context).TakeScreenshot),
            leading: const Icon(CupertinoIcons.camera_viewfinder),
            onTap: () {
              Navigator.of(context).pop();
              ref.read(webControllerProvider.notifier).saveScreenShot();
            },
            trailing: const CupertinoListTileChevron(),
          ),
          ListTile(
            title: Text(S.of(context).AppBottomSafe),
            leading: const Icon(CupertinoIcons.rectangle_dock),
            onTap: () {
              Navigator.of(context).pop();
              ref.watch(settingsProvider.notifier).setBool('bottomPadding', !settings.bottomPadding);
            },
            trailing:
              settings.bottomPadding ? const Icon(CupertinoIcons.checkmark_alt) : null,
          ),
        ];
        if (deviceType != DeviceType.iPad) {
          items.addAll([
            ListTile(
              title: Text(S.of(context).SettingsLandscapeRight),
              leading: const Icon(CupertinoIcons.device_phone_landscape),
              onTap: () {
                Navigator.of(context).pop();
                deviceManager.customDeviceOrientation(
                    CustomDeviceOrientation.landscapeRight);
              },
              trailing: deviceManager.getOrientationIndex() == 0
                  ? const Icon(CupertinoIcons.checkmark_alt)
                  : null,
            ),
            ListTile(
              title: Text(S.of(context).SettingsLandscapeLeft),
              leading: Transform.flip(
                flipX: true,
                child: const Icon(CupertinoIcons.device_phone_landscape),
              ),
              onTap: () {
                Navigator.of(context).pop();
                deviceManager.customDeviceOrientation(
                    CustomDeviceOrientation.landscapeLeft);
              },
              trailing: deviceManager.getOrientationIndex() == 1
                  ? const Icon(CupertinoIcons.checkmark_alt)
                  : null,
            ),
            ListTile(
              title: Text(S.of(context).SettingsPortrait),
              leading: const Icon(CupertinoIcons.device_phone_portrait),
              onTap: () {
                Navigator.of(context).pop();
                deviceManager
                    .customDeviceOrientation(CustomDeviceOrientation.portrait);
              },
              trailing: deviceManager.getOrientationIndex() == 2
                  ? const Icon(CupertinoIcons.checkmark_alt)
                  : null,
            ),
          ]);
        }
        showCupertinoModalBottomSheet(
          expand: false,
          context: context,
          backgroundColor: Colors.transparent,
          builder: (context) => ModalFit(
            children: items,
          ),
        );
      },
      FunctionName.none: () {
        debugPrint("null function");
      }
    };

    return OrientationBuilder(builder: (context, orientation) {
      bool enableBottomPadding = settings.bottomPadding;
      double bottomPaddingHeight = MediaQuery.of(context).padding.bottom;
      if (orientation == Orientation.landscape) {
        fabAlignment = const Alignment(1.0, 0.3);
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: []);
        if (!useStack) selectedIndex = 0;
      } else {
        fabAlignment = const Alignment(1.0, 0.7);
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
            overlays: SystemUiOverlay.values);
      }
      // 横画面でダッシュボードを並べるときは、左右の安全領域 (カメラ部分) まで使って幅を確保する
      // (左メニューはカメラと重なってもよい)
      final sideBySide = orientation == Orientation.landscape && landscapeDashboard;
      // 縦画面で漫画を読むときは、ゲームを右下の小窓にして上のブラウザを広げる
      final miniPortrait = useMiniGame(
        portrait: orientation == Orientation.portrait,
        miniGame: miniGame,
        browserShowing: sidePanel == SidePanel.browser,
        dashboardInHome: settings.showDashboardInHome,
      );
      final showRail = showControls && orientation == Orientation.landscape;
      return Scaffold(
          resizeToAvoidBottomInset: orientation == Orientation.portrait,
          bottomNavigationBar: orientation == Orientation.portrait
              ? Controls(
                  widget.cookieManager,
                  notifyParent: () {
                    setState(() {});
                  },
                  orientation: orientation,
                  functionMap: functionMap,
                  browserOpen: sidePanel == SidePanel.browser,
                )
              : null,
          body: SafeArea(
            top: false,
            bottom: false,
            left: !sideBySide,
            right: !sideBySide,
            child: CircularMenu(
              toggleButtonBoxShadow: const [],
              alignment: fabAlignment,
              toggleButtonSize: 22,
              radius: 72,
              toggleButtonOnPressed: () {
                HapticFeedback.mediumImpact();
              },
              showMenu: settings.appLayout == AppLayout.bothFABJoystick ||
                  settings.appLayout == AppLayout.onlyFAB,
              animationDuration: const Duration(milliseconds: 240),
              items: [
                CircularMenuItem(
                  boxShadow: const [],
                  iconSize: 20,
                  icon: deviceType == DeviceType.iPad
                      ? CupertinoIcons.rectangle_dock
                      : CupertinoIcons.rectangle_stack,
                  onTap: () {
                    HapticFeedback.mediumImpact();
                    if (deviceType == DeviceType.iPad) {
                      functionMap[FunctionName.bottomPadding]!();
                    } else {
                      functionMap[FunctionName.toolBox]!();
                    }
                  },
                ),
                CircularMenuItem(
                  iconSize: 20,
                  boxShadow: const [],
                  icon: CupertinoIcons.camera_viewfinder,
                  onTap: () async {
                    HapticFeedback.mediumImpact();
                    ref.read(webControllerProvider.notifier).saveScreenShot();
                  },
                ),
                CircularMenuItem(
                  iconSize: 20,
                  boxShadow: const [],
                  icon: CupertinoIcons.arrow_left_right_square,
                  onTap: () async {
                    HapticFeedback.mediumImpact();
                    setState(() {
                      if (showControls) {
                        showControls = false;
                      } else {
                        showControls = true;
                      }
                    });
                  },
                ),
                CircularMenuItem(
                    iconSize: 20,
                    boxShadow: const [],
                    icon: CupertinoIcons.square_list,
                    onTap: () {
                      HapticFeedback.mediumImpact();
                      functionMap[FunctionName.showTaskPage]!();
                    }),
                CircularMenuItem(
                    iconSize: 20,
                    boxShadow: const [],
                    icon: CupertinoIcons.slider_horizontal_below_rectangle,
                    onTap: () {
                      HapticFeedback.mediumImpact();
                      functionMap[FunctionName.naviDashboard]!();
                    })
              ],
              backgroundWidget: Row(
                children: <Widget>[
                  if (showRail) ...[
                    // 左メニュー (NavigationRail) は自分でもカメラ側の余白を取るので、その余白を消して左端まで寄せる
                    MediaQuery.removePadding(
                      key: const ValueKey("rail"),
                      context: context,
                      removeLeft: true,
                      removeRight: true,
                      child: Sidebar(
                        notifyParent: () => setState(() {}),
                        cookieManager: widget.cookieManager,
                        functionMap: functionMap,
                        dashboardOpen: landscapeDashboard && sidePanel == SidePanel.dashboard,
                        browserOpen: landscapeDashboard && sidePanel == SidePanel.browser,
                      ),
                    ),
                    const VerticalDivider(key: ValueKey("railDivider"), thickness: 1, width: 1),
                  ],
                  // This is the main content.
                  Expanded(
                    key: const ValueKey("main"),
                    child: LayoutBuilder(builder: (context, box) {
                      double aspectRatio = 5 / 3; // The aspect ratio is 5:3
                      double parentAspectRatio = box.maxWidth / box.maxHeight;
                      double childWidth = box.maxWidth;
                      double childHeight = box.maxHeight;
                      if (enableBottomPadding) {
                        parentAspectRatio = box.maxWidth /
                            (box.maxHeight - bottomPaddingHeight);
                        childHeight = box.maxHeight - bottomPaddingHeight;
                      }
                      if (parentAspectRatio > aspectRatio) {
                        // If the aspect ratio of the parent element is greater than the aspect ratio of the child element, the width is calculated from the height
                        childWidth = childHeight * aspectRatio;
                      } else {
                        // If the aspect ratio of the parent element is less than or equal to the aspect ratio of the child element, the height is calculated by width
                        childHeight = childWidth / aspectRatio;
                      }
                      if (miniPortrait) {
                        final mini = miniGameSize(box.maxWidth);
                        childWidth = mini.width;
                        childHeight = mini.height;
                      }
                      // 横並び: ゲーム画面 (5:3) | 境目 | ダッシュボード
                      double sideDashboardWidth = 0;
                      // 小窓のときも、ゲームの欄は横幅いっぱい (その中で右に寄せる)
                      double gameAreaWidth = miniPortrait ? box.maxWidth : childWidth;
                      double gameAreaHeight = childHeight;
                      if (sideBySide) {
                        final layout = SideBySideLayout(
                            ratio: sideRatio, totalWidth: box.maxWidth, maxHeight: box.maxHeight);
                        _sideLayout = layout;
                        sideDashboardWidth = layout.dashboardWidth;
                        gameAreaWidth = layout.gameAreaWidth;
                        gameAreaHeight = box.maxHeight;
                        childWidth = layout.gameSize.width;
                        childHeight = layout.gameSize.height;
                      } else {
                        _sideLayout = null;
                      }
                      double dashboardHeight = box.maxHeight - childHeight;
                      if (enableBottomPadding) {
                        dashboardHeight =
                            box.maxHeight - bottomPaddingHeight - childHeight;
                      }

                    debugPrint("dashboardHeight $dashboardHeight");
                    bool enableDashboard = dashboardHeight >= 146;
                    //  10.5 inch iPad Air (3rd): 201
                    //  10.5 inch iPad Pro && 11 inch iPad Pro : 151
                    //  12.9 inch iPad Pro: 2XX
                    //  10.9 inch iPad Air (5th): 146.2

                    if (parentAspectRatio < aspectRatio &&
                        !settings.showDashboardInHome) {
                      enableBottomPadding = false;
                    }

                    double bottomPaddingHeightValue = bottomPaddingHeight;
                    if ((orientation == Orientation.portrait) && bottomPaddingHeightValue == 0.0) {
                      bottomPaddingHeightValue = 32;
                      // Padding can be added at the bottom of the vertical screen for non-All-Screen devices
                    }
                    return IndexedStackWithCupertinoPageTransition(
                      index: useStack ? selectedIndex : 0,
                      duration: const Duration(milliseconds: 300),
                      children: <Widget>[
                        Container(
                          alignment: Alignment.center,
                          width: double.infinity,
                          height: double.infinity,
                          // 縦横で同じ Stack > Flex を使い向きだけ変える (ゲーム画面を作り直さず、再読み込みさせないため)
                          child: Stack(
                            key: _mainAreaKey,
                            children: [
                              Flex(
                                direction: sideBySide ? Axis.horizontal : Axis.vertical,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (!sideBySide && enableDashboard && settings.showDashboardInHome)
                                    dashboardPanel(
                                      width: box.maxWidth,
                                      height: math.max(
                                          0,
                                          box.maxHeight -
                                              gameAreaHeight -
                                              (enableBottomPadding ? bottomPaddingHeightValue : 0)),
                                      side: false,
                                      kancolle: settings.useKancolleListener,
                                    ),
                                  Padding(
                                    key: const ValueKey("game"),
                                    padding: EdgeInsets.only(
                                        bottom: !sideBySide && enableBottomPadding ? bottomPaddingHeightValue : 0),
                                    // 小窓かどうかで変えるのは位置と大きさだけ (ゲーム画面を作り直さない)
                                    child: GameBox(
                                      areaWidth: gameAreaWidth,
                                      areaHeight: gameAreaHeight,
                                      gameSize: Size(childWidth, childHeight),
                                      mini: miniPortrait,
                                      onRestore: () => ref.read(miniGameProvider.notifier).state = false,
                                      // 小窓のときは右のボタン列の代わりに、小窓の左にブラウザのボタンを並べる
                                      leading: const SideBrowserRow(),
                                      child: const AppWebView(),
                                    ),
                                  ),
                                  if (sideBySide)
                                    ...sideDashboard(sideDashboardWidth, box.maxHeight, settings.useKancolleListener),
                                ],
                              ),
                              // 境目の上部に大きなつまみと戻すボタン (ゲーム画面の上の余白に重ねる)
                              if (sideBySide && _sideLayout != null)
                                Positioned(
                                  left: (_dragPreviewX ??
                                          _sideLayout!.handleCenterFor(_sideLayout!.dashboardWidth, gameFirst: true)) -
                                      SideResizeGrip.width / 2,
                                  top: 4,
                                  child: SideResizeGrip(
                                    dragging: _dragPreviewX != null,
                                    onDragStart: _onSideDragUpdate,
                                    onDragUpdate: _onSideDragUpdate,
                                    onDragEnd: _onSideDragEnd,
                                    onReset: _resetSideRatio,
                                  ),
                                ),
                              if (sideBySide && _dragPreviewX != null)
                                Positioned(
                                  left: _dragPreviewX! - 1.5,
                                  top: 0,
                                  bottom: 0,
                                  child: IgnorePointer(
                                    child: Container(width: 3, color: CupertinoColors.activeBlue),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (useStack)
                          FunctionalLayer(
                            cookieManager: widget.cookieManager,
                            notifyParent: () => setState(() {}),
                          ),
                      ],
                    );
                  }),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }

  /// 横並びの境目とダッシュボード
  List<Widget> sideDashboard(double width, double height, bool kancolle) {
    final handle = SideResizeHandle(
      key: const ValueKey("divider"),
      width: SideResizeHandle.defaultWidth,
      onDragStart: _onSideDragUpdate,
      onDragUpdate: _onSideDragUpdate,
      onDragEnd: _onSideDragEnd,
      onReset: _resetSideRatio,
    );
    return [handle, dashboardPanel(width: width, height: height, side: true, kancolle: kancolle)];
  }

  /// ダッシュボード欄 (縦画面の上 / 横並びの右)。縦横で同じ組み方にして、回転してもブラウザのページを保つ
  Widget dashboardPanel({
    required double width,
    required double height,
    required bool side,
    required bool kancolle,
  }) {
    return SizedBox(
      key: const ValueKey("dashboard"),
      width: width,
      height: height,
      // 横並びでは左右の安全領域を外側で使い切っているので、中では上と左右の余白を取らない (下はホームバー分を残す)
      child: MediaQuery.removePadding(
        context: context,
        removeTop: side,
        removeLeft: side,
        removeRight: side,
        // ダッシュボードとブラウザを重ねて持ち、表示だけ切り替える (ブラウザのページを保つため)
        child: IndexedStack(
          index: sidePanel == SidePanel.browser ? 1 : 0,
          children: [
            side
                ? (kancolle
                    ? Dashboard.kancolleWithBottomTab(notifyParent: () => setState(() {}))
                    : Dashboard.generalWithBottomTab(notifyParent: () => setState(() {})))
                : (kancolle
                    ? Dashboard.kancolle(notifyParent: () => setState(() {}))
                    : Dashboard.general(notifyParent: () => setState(() {}))),
            if (showSideBrowser(created: _browserCreated, showing: sidePanel == SidePanel.browser, suspended: _browserSuspended))
              const SideBrowser()
            else
              const SizedBox.shrink(),
          ],
        ),
      ),
    );
  }
}
