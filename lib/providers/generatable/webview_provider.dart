import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:conning_tower/constants.dart';
import 'package:conning_tower/generated/l10n.dart';
import 'package:conning_tower/helper.dart';
import 'package:conning_tower/main.dart';
import 'package:conning_tower/models/net_log.dart';
import 'package:conning_tower/models/perf_monitor.dart';
import 'package:conning_tower/providers/net_log.dart';
import 'package:conning_tower/models/feature/kancolle/raw_data.dart';
import 'package:conning_tower/models/feature/web_message_data.dart';
import 'package:conning_tower/pages/webview.dart';
import 'package:conning_tower/providers/generatable/settings_provider.dart';
import 'package:conning_tower/providers/raw_data_provider.dart';
import 'package:conning_tower/providers/web_info_provider.dart';
import 'package:conning_tower/utils/kancolle_origin.dart';
import 'package:conning_tower/utils/poll.dart';
import 'package:conning_tower/utils/toast.dart';
import 'package:conning_tower/widgets/webview_tab.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:http/http.dart' as http;
import 'package:image_gallery_saver/image_gallery_saver.dart';
import 'package:intl/intl.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../utils/asset_loader.dart';

part 'webview_provider.freezed.dart';
part 'webview_provider.g.dart';

final gameUrlPath = Uri.parse(kGameUrl).path;
final gameAppUrlPath = Uri.parse(kGameUrlApp).path;

UserScript get kancolleUserScript => UserScript(
    source: AssetLoader.kcInjectJS,
    injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
    forMainFrameOnly: false,
    groupName: "KC");

/// ゲームの通信の待ち時間などを測る (ゲームのページの中だけで動く)
UserScript get kancolleNetStatsUserScript => UserScript(
    source: AssetLoader.kcNetStatsJS,
    injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
    forMainFrameOnly: false,
    groupName: "KC");

UserScript get alignUserScript => UserScript(
    source: AssetLoader.kcAlignJS, injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START);

UserScript get kancolleFitUserScript => UserScript(
    source: AssetLoader.kcFitIOSJS, injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START);

UserScript get screenshotUserScript => UserScript(
    source: AssetLoader.kcScreenshotJS, injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START);

UserScript get dmmCookieScript => UserScript(
    source: getDMMCookieString(),
    injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
    forMainFrameOnly: false,
    groupName: "DMM");

String getDMMCookieString() {
  var now = DateTime.now();
  var nextYearDate = now.add(Duration(days: 365));
  // Convert to JavaScript Date.toUTCString()
  String expires = "${DateFormat('E, dd MMM yyyy HH:mm:ss').format(nextYearDate)} GMT";
  String script = '''
document.cookie='cklg=welcome;expires=$expires;domain=.dmm.com;path=/'
document.cookie='cklg=welcome;expires=$expires;domain=.dmm.com;path=/netgame/'
document.cookie='cklg=welcome;expires=$expires;domain=.dmm.com;path=/netgame_s/'
document.cookie='ckcy=1;expires=$expires;domain=osapi.dmm.com;path=/'
document.cookie='ckcy=1;expires=$expires;domain=203.104.209.7;path=/'
document.cookie='ckcy=1;expires=$expires;domain=www.dmm.com;path=/netgame/'
document.cookie='ckcy=1;expires=$expires;domain=log-netgame.dmm.com;path=/'
document.cookie='ckcy=1;expires=$expires;domain=.dmm.com;path=/'
document.cookie='ckcy=1;expires=$expires;domain=.dmm.com;path=/netgame/'
document.cookie='ckcy=1;expires=$expires;domain=.dmm.com;path=/netgame_s/'
''';
  return script;
}
@freezed
class WebControllerState with _$WebControllerState {
  factory WebControllerState(
      {required InAppWebViewController? controller,
      required bool isInit,
      required WebUri currUrl,
      required List<WebUri> currPageUrls,
      required bool isScreenResize}) = _WebControllerState;
}

// controller provider by riverpod code generation, develop with run 'flutter pub run build_runner watch'
@riverpod
class WebController extends _$WebController {
  late InAppWebViewController controller;
  bool newLoad = false;
  bool isInit = false;
  WebUri currUrl = WebUri('');
  List<WebUri> currPageUrls = [];
  bool isScreenResize = false;
  late CookieManager cookieManager = CookieManager.instance();

  bool inKancolleWindow = false;

  bool inKancolleOsapiWindow = false;

  bool autoAdjusted = false;

  /// ページを読み込み始めるたびに増やす (前のページの「ゲームの枠待ち」を止めるため)
  int _loadGeneration = 0;

  /// 自動の全画面処理の途中か (二重に呼ばれて全画面が解除されないように)
  bool _autoFitting = false;

  bool needScale = false;

  bool dmmCookieModified = false;

  get customHomeUrl => ref.watch(settingsProvider).customHomeUrl;

  get enableAutoProcess => ref.watch(settingsProvider).enableAutoProcess;

  bool get loadedDMM => ref.watch(settingsProvider).loadedDMM;

  bool get useKancolleListener =>
      ref.watch(settingsProvider).useKancolleListener;

  /// disable dmm cookie modify, need more test
  bool get useDMMCookieModify => false;

  bool get kancolleAutoScrollDownOnLoad => ref.watch(settingsProvider).kancolleAutoScrollDownOnLoad;

  bool get inKancolle => inKancolleWindow || inKancolleOsapiWindow;

  @override
  WebController build() {
    return this;
  }

  void setController(InAppWebViewController _) {
    state.controller = _;
    state.isInit = true;
  }

  void setNeedScale(bool needScale) {
    log('LargeScreen:$needScale');
    state.needScale = needScale;
  }

  void setCurrUrl(WebUri _) {
    state.currUrl = _;
  }

  void setCurrUrlWithUri(Uri _) {
    state.currUrl = WebUri.uri(_);
  }

  void updateCurrPageUrls(WebUri _) {
    state.currPageUrls.add(_);
    navigateToResponseUrlIfNeeded();
  }

  void updateCurrPageUrlsWithUri(Uri _) {
    state.currPageUrls.add(WebUri.uri(_));
    navigateToResponseUrlIfNeeded();
  }

  void clearCurrPageUrls() {
    state.currPageUrls.clear();
  }

  Future<void> onNavigationResponse(NavigationResponse response) async {
    WebUri? currentUrl = await state.controller.getUrl();
    state.setCurrUrl(currentUrl!);
    final url = response.response?.url;
    if (url != null) {
      state.updateCurrPageUrls(url);
    }
    debugPrint(currentUrl.toString());
    debugPrint(response.response.toString());
    ref.read(webInfoProvider.notifier).update((state) => state.copyWith(
        url: currentUrl.rawValue,
        statusCode: response.response?.statusCode ?? 100));
  }

  Future<void> startLocalServer() async {
    if (!localhostServer.isRunning()) {
      await localhostServer.start();
    }
  }

  Future<void> closeLocalServer() async {
    if (localhostServer.isRunning()) {
      await localhostServer.close();
    }
  }

  Future<void> onLoadStart(WebUri uri, {bool useHttpForKancolle = false}) async {
    newLoad = true;
    _loadGeneration++;
    state.setCurrUrl(uri);
    state.clearCurrPageUrls();
    if (uri.rawValue.startsWith(kLocalHomeUrl)) {
      await startLocalServer();
    } else {
      await closeLocalServer();
    }
    if (useDMMCookieModify && uri.path.contains("/foreign/") && uri.host.endsWith(kDMMDomain)) {
      state.controller.loadUrl(urlRequest: URLRequest(url: WebUri(kGameUrlApp)));
    }

    if (!loadedDMM && uri.host.endsWith(kDMMDomain)) {
      ref.watch(settingsProvider.notifier).setBool('loadedDMM', true);
    }
    inKancolleWindow = false;
    autoAdjusted = false;
    if (uri.path.startsWith(gameUrlPath) || uri.path.startsWith(gameAppUrlPath)) {
      log("game load start");
      ref.watch(settingsProvider.notifier).setBool('loadedKancolle', true);
    } else if (uri.host == kDMMOSAPIDomain) {
      inKancolleOsapiWindow = true;
    }

    // make kancolle url always use http
    if (uri.path.startsWith(gameUrlPath) || uri.path.startsWith(gameAppUrlPath)) {
      log("useHttpForKancolle:$useHttpForKancolle");
      if (uri.scheme == 'https' && useHttpForKancolle) {
        var httpUri = uri.replace(scheme: 'http');
        state.controller.loadUrl(urlRequest: URLRequest(url: WebUri.uri(httpUri)));
      }
    }

  }

  Future<void> manageUserScriptOnDMM(bool enable) async {
    if (useDMMCookieModify && enable && !dmmCookieModified) {
      await controller.addUserScript(userScript: dmmCookieScript);
      dmmCookieModified = true;
    }
    if (!enable) {
      await controller.removeUserScriptsByGroupName(groupName: "DMM");
      dmmCookieModified = false;
    }
  }

  Future<void> onLoadStop(WebUri uri) async {
    // var cookies = await cookieManager.getCookies(url: uri);
    // ref
    //     .read(webInfoProvider.notifier)
    //     .update((state) => state.copyWith(url: uri.rawValue, cookies: cookies));

    final favicons = await controller.getFavicons();
    if (favicons.isNotEmpty) {
      for (final favicon in favicons) {
        if (favicon.width != null) {
          ref.watch(webInfoProvider.notifier).update((state) => state.copyWith(url: uri.rawValue, favicon: favicon));
        }
      }
    }
    if (safeNavi) {
      safeNavi = false;
    }
    if (uri.rawValue.startsWith(kLocalHomeUrl)) {
      await controller.evaluateJavascript(
        source:
            // 文字列は JSON で埋め込む (URL に ' などが入っていてもスクリプトとして解釈されないように)
            "input.value=${jsonEncode(customHomeUrl)};input.placeholder=${jsonEncode('🔍 ${S.current.AssetsHtmlSearchBarText}')};goButton.textContent=${jsonEncode(S.current.AssetsHtmlSearchBarGo)};",
      );
    }

    await autoFitWhenGameAppears(uri);
  }

  static const String _hasGameFrameJS =
      "!!(document.getElementById('game_frame') || document.getElementById('htmlWrap') || document.getElementById('flashWrap'))";

  /// ゲームの枠が現れたら自動で全画面にする (起動時・再読み込み・ログインし直し)。
  /// DMM はゲームのページを play.games.dmm.com に転送するので、URL ではなくページの中身で判断する。
  /// 枠はページの読み込みが終わってから作られることがあるので、少しの間待つ
  Future<void> autoFitWhenGameAppears(WebUri uri) async {
    if (!useIOSFit || !enableAutoProcess || autoAdjusted) return;
    if (!isDmmHost(uri.host)) return;
    final generation = _loadGeneration;
    final found = await pollUntil(
      () async => await controller.evaluateJavascript(source: _hasGameFrameJS) == true,
      cancelled: () => generation != _loadGeneration || autoAdjusted,
    );
    if (found && generation == _loadGeneration) await autoFitGame();
  }

  /// 全画面にする (すでに全画面なら何もしない。adjustWindow と違って解除はしない)
  Future<void> autoFitGame() async {
    if (autoAdjusted || _autoFitting) return;
    _autoFitting = true;
    try {
      await adjustWindow();
    } finally {
      _autoFitting = false;
    }
  }

  Future<void> onProgressChanged(int progress) async {
    log("onProgressChanged: $progress");
    if (!newLoad) {
      return;
    }
    if (progress >= 80) {
      newLoad = false;
      final uri = await state.controller.getUrl();

      if (uri!.path.startsWith(gameUrlPath) || uri.path.startsWith(gameAppUrlPath)) {
        // available align on url is app_id=854854 (Android) or  osapi.dmm.com (Android & iOS)
        inKancolleWindow = true;
        Toast.showSuccess(title: S.current.KCViewFuncMsgNaviGameLoadCompleted);
        HapticFeedback.mediumImpact();
        // iOS はゲームの枠が現れるのを待ってから全画面にする (autoFitWhenGameAppears)。
        // ここで先に呼ぶと、枠がまだ無いのに全画面にした扱いになり、そのあと全画面にならない
        if (enableAutoProcess && !useIOSFit) await autoFitGame();
      }
    }
  }

  Future<void> navigateToResponseUrlIfNeeded() async {
    debugPrint("UrlController change: ");
    debugPrint("currentUrl: ${state.currUrl}");
    debugPrint("responseUrls: ${state.currPageUrls}");
    if (Platform.isAndroid) return;
    if (!(currUrl.path.startsWith(Uri.parse(kGameUrl).path) ||
        currUrl.host.startsWith(kDMMOSAPIDomain))) {
      debugPrint(
          "currUrl.path: ${currUrl.path} home.path: ${Uri.parse(kGameUrl).path}");
      return;
    }
    debugPrint(
        "safeNavi:$safeNavi enableAutoProcess:$enableAutoProcess state.currPageUrls.isNotEmpty:${state.currPageUrls.isNotEmpty}");
    // if (!safeNavi && enableAutoProcess && state.currPageUrls.isNotEmpty) {
    //   debugPrint("latest responseUrl: ${state.currPageUrls.last}");
    //   var url = state.currPageUrls.last;
    //   if (url.host == kDMMOSAPIDomain &&
    //       currUrl.path.startsWith(Uri.parse(kGameUrl).path)) {
    //     await Future.delayed(const Duration(seconds: 1));
    //     // Delay to allow time for Webview to load previous page
    //     if (url.scheme == 'https') {
    //       debugPrint("replace scheme ${url.replace(scheme: 'http')}");
    //       state.controller.loadUrl(
    //           urlRequest:
    //               URLRequest(url: WebUri.uri(url.replace(scheme: 'http'))));
    //     } else {
    //       state.controller.loadUrl(urlRequest: URLRequest(url: url));
    //     }
    //     Toast.show(title: S.current.KCViewFuncMsgAutoGameRedirect);
    //   }
    // }
  }

  late final RefitDebouncer _refit = RefitDebouncer(onRefit: (from, to) async {
    PerfMonitor.instance.recordRefit(from, to);
    await onScreenResize();
    if (inKancolleWindow || inKancolleOsapiWindow) {
      await controller.zoomBy(zoomFactor: 0.1, animated: true);
    }
  });

  /// ゲーム画面の大きさが変わった。
  /// iOS で全画面にしたあとは、ページの中のスクリプト (kancolleFitIOS.js) が自分で合わせ直すので、
  /// 大きく変わったとき (画面の回転・横並びの幅の変更など) だけ、少し待ってから1回合わせ直す。
  /// 以前は小さな変化でも毎回合わせ直しとズームをしていて、そのたびにゲームが一瞬止まっていた
  Future<void> onContentSizeChanged(Size oldSize, Size newSize) async {
    if (iosFitted) {
      _refit.sizeChanged(oldSize, newSize);
      return;
    }
    log('onContentSizeChanged');
    await onScreenResize();
    if (inKancolleWindow || inKancolleOsapiWindow) {
      await controller.zoomBy(zoomFactor: 0.1, animated: true);
    }

    if (inKancolleWindow && kancolleAutoScrollDownOnLoad && !iosFitted) {
      await tryHideSpacingTop();
    }
  }

  /// iOS fits the game frame with kancolleFitIOS.js (same as the Safari bookmarklet)
  bool get useIOSFit => Platform.isIOS;

  bool get iosFitted => useIOSFit && autoAdjusted;

  Future<void> onScreenResize() async {
    if (iosFitted) {
      await controller.evaluateJavascript(source: "window.kancolleFit && window.kancolleFit()");
      return;
    }
    if ((inKancolleWindow || inKancolleOsapiWindow) && needScale && autoAdjusted) {
      await controller.evaluateJavascript(source: "window.resizeOnLargeScreen()");
    }
  }

  Future<void> windowAlign({bool needToast = false}) async {
    if (useIOSFit) {
      await controller.evaluateJavascript(source: "window.kancolleFit && window.kancolleFit()");
      // Reset WKWebView zoom, then fit again with the settled viewport size
      await resetZoom();
      await Future.delayed(const Duration(milliseconds: 300));
      await controller.evaluateJavascript(source: "window.kancolleFit && window.kancolleFit()");
    } else {
      await controller.evaluateJavascript(source: "window.align()");
    }
    log("windowAlign");
    if (needToast) {
      Toast.showSuccess(title: S.current.FutureAutoAdjustWindowSuccess);
    }
  }

  Future<void> windowUnAlign() async {
    log("windowUnAlign");
    if (useIOSFit) {
      await controller.evaluateJavascript(source: "window.kancolleUnfit && window.kancolleUnfit()");
      return;
    }
    await controller.evaluateJavascript(source: "window.unAlign()");
  }

  Future<void> saveScreenShot() async {
    if (!state.isInit) return;
    Uint8List? imageBytes = await state.controller.takeScreenshot();
    if (imageBytes != null) {
      final result =
          await ImageGallerySaver.saveImage(imageBytes, quality: 100);
      if (result['isSuccess']) {
        Toast.showSuccess(title: S.current.ScreenshotSuccessDialog);
      } else {
        Toast.showError(title: S.current.ScreenshotFailDialogTitle, description: S.current.ScreenshotFailDialogDesc);
      }
      debugPrint('Image saved to gallery: $result');
    }
  }

  void reload() {
    state.controller.reload();
  }

  Future<void> httpRedirect() async {
    await controller.injectJavascriptFileFromAsset(assetFilePath: httpRedirectJS);
    inKancolleOsapiWindow = true;
    Toast.show(title: S.current.KCViewFuncMsgAutoGameRedirect);
    log("HTTP Redirect success");
  }

  Future<void> adjustWindow() async {
    if (!autoAdjusted) {
      await windowAlign(needToast: true);
      autoAdjusted = true;
      await onScreenResize();
      if (inKancolleWindow && kancolleAutoScrollDownOnLoad && !iosFitted) {
        await tryHideSpacingTop();
      }
    } else {
      await windowUnAlign();
      autoAdjusted = false;
    }
  }

  Future<void> resetZoom() async {
    await controller.zoomBy(zoomFactor: 0.1, animated: true);
  }

  /// Reset zoom button: on iOS with a game frame, always fit it (never toggles it off)
  Future<void> resetZoomAndFit() async {
    // Check the page itself, the URL check misses play.games.dmm.com
    final hasGameFrame = useIOSFit &&
        await controller.evaluateJavascript(source:
            "!!(document.getElementById('game_frame') || document.getElementById('htmlWrap') || document.getElementById('flashWrap'))") == true;
    if (!hasGameFrame) {
      await resetZoom();
      return;
    }
    if (autoAdjusted) {
      await windowAlign(needToast: true);
    } else {
      await adjustWindow();
    }
  }

  // zoomIn is not implemented on iOS
  Future<void> zoomIn() async {
    await controller.zoomIn();
  }

  // zoomOut is not implemented on iOS
  Future<void> zoomOut() async {
    await controller.zoomOut();
  }

  Future<void> scrollToTop() async {
    await controller.scrollTo(x: 0, y: 0, animated: true);
  }

  Future<void> scrollUp() async {
    await controller.scrollBy(x: 0, y: -1, animated: true);
  }

  Future<void> scrollDown() async {
    await controller.scrollBy(x: 0, y: 1, animated: true);
  }

  Future<void> scrollByY(int y) async {
    await controller.scrollBy(x: 0, y: y, animated: true);
  }

  Future<void> tryHideSpacingTop() async {
    final gameFrameTop = await controller.evaluateJavascript(source: "document.getElementById('game_frame').getBoundingClientRect().top");
    if (gameFrameTop is num && gameFrameTop == 0) {
      await controller.evaluateJavascript(source: "window.scrollTo(0, 16)");
    }
  }

  Future<void> muteGame() async {
    await controller.injectJavascriptFileFromAsset(
        assetFilePath: muteKancolleJS);
    Toast.show(title: S.current.MsgMuteGame);
  }

  Future<void> unmuteGame() async {
    await controller.injectJavascriptFileFromAsset(
        assetFilePath: unMuteKancolleJS);
    Toast.show(title: S.current.MsgUnmuteGame);
  }

  /// 受け取らなかった送り元 (同じ送り元のお知らせは1回だけ)
  final Set<String> _rejectedOrigins = {};

  void _kancolleMessageHandle(WebMessage message, String? sourceOrigin) {
    var json = jsonDecode(message.data);
    if (json is Map && json['type'] == 'net') {
      // 通信の記録 (kancolleNetStats.js)。ゲームサーバーのページから届いたものだけ
      if (isKancolleGameHost(Uri.tryParse(sourceOrigin ?? '')?.host ?? '')) {
        netLog.add(json, browserShown: PerfMonitor.instance.browserShown, appBusy: AppTraffic.instance.during);
      }
      return;
    }
    PerfMonitor.instance.countEvent('kcMessage');
    var messageData = WebMessageData.fromJson(json);

    // ゲームサーバー以外 (別のページや広告) から届いたデータは使わない
    if (!isTrustedKancolleMessage(sourceOrigin: sourceOrigin, responseUrl: messageData.responseUrl)) {
      final origin = sourceOrigin ?? '';
      log("kcsapi message ignored: origin=$origin url=${messageData.responseUrl}");
      // DMM のページ (ゲームの外枠) からの呼び出しはアプリで使わないので、黙って無視する
      final fromDmm = Uri.tryParse(origin)?.host.toLowerCase().endsWith('dmm.com') ?? false;
      if (!fromDmm && _rejectedOrigins.add(origin)) {
        Toast.show(
          title: Intl.getCurrentLocale().startsWith('ja')
              ? 'ゲームサーバー以外からのデータを無視しました'
              : 'Ignored game data from outside the game server',
          description: origin.isEmpty ? '(origin unknown)' : origin,
        );
      }
      return;
    }

    // log("type: ${messageData.type}");
    // log("request: ${messageData.requestUrl}");
    // log("body: ${messageData.request}");
    // log("response: ${messageData.responseUrl}");
    // log("response_type: ${messageData.responseType}");
    // log("data: ${messageData.response}");

    if (messageData.responseUrl.contains("/kcsapi/") && messageData.type == "load") {
      final result = messageData.response?.replaceAll('svdata=', '');
      Map<String, dynamic> params = {};
      // make sure request body is a valid HTTP parameter string foo=bar&lorem=ipsum
      if (messageData.request != null && messageData.request!.contains('=')) {
        // load parameters as parameters
        params = parseRequestBody(messageData.request!);
      }
      ref.watch(rawDataProvider.notifier).update((state) => RawData.response(
          source: messageData.responseUrl, data: result ?? "", params: params, status: messageData.status ?? 200));
    }

    if (messageData.type == "error") {
      log("XHR Error: $messageData");
    }
  }

  /// ゲーム画面の描画の回数 (1秒あたり) を、ページの requestAnimationFrame で1秒数える
  static const _frameRateJS = '''
return await new Promise((resolve) => {
  let n = 0, start = 0;
  const step = (t) => {
    if (!start) start = t;
    n++;
    if (t - start < 1000) requestAnimationFrame(step);
    else resolve(Math.round((n - 1) * 1000 / (t - start)));
  };
  requestAnimationFrame(step);
  setTimeout(() => resolve(-1), 3000);
});
''';

  Future<int?> measureGameFrameRate() async {
    final result = await controller.callAsyncJavaScript(functionBody: _frameRateJS);
    final value = result?.value;
    return value is num && value >= 0 ? value.round() : null;
  }

  /// 全画面に合わせるスクリプト (kancolleFitIOS.js) が数えている回数を読む
  static const _fitStatsJS = '''
const s = window.kancolleFitStats;
if (!s) return null;
return {minutes: (Date.now() - s.since) / 60000, mutations: s.mutations, applies: s.applies};
''';

  Future<GameFitStats?> measureFitStats() async {
    try {
      final result = await controller.callAsyncJavaScript(functionBody: _fitStatsJS);
      return GameFitStats.fromJs(result?.value);
    } catch (_) {
      return null;
    }
  }

  /// ゲームの音量 (cookie の kcs_options)。分からなければ null
  Future<({int bgm, int se, int voice})?> kancolleVolumes() async {
    try {
      final cookie = await CookieManager.instance().getCookie(url: WebUri('https://www.dmm.com/'), name: 'kcs_options');
      return parseKancolleVolumes(cookie?.value?.toString());
    } catch (_) {
      return null;
    }
  }

  Future<void> onWebviewCreate() async {
    PerfMonitor.instance.gameFrameProbe = measureGameFrameRate;
    if (useIOSFit) PerfMonitor.instance.gameFitProbe = measureFitStats;
    if (useKancolleListener) {
      //Listen Kancolle API
      WebMessageListener kcListener = WebMessageListener(
        jsObjectName: "kcMessage",
        onPostMessage: (message, sourceOrigin, isMainFrame, replyProxy) {
          _kancolleMessageHandle(message!, sourceOrigin?.toString());
        },
      );
      // WebMessageListener kcCaptureListener = WebMessageListener(
      //   jsObjectName: "kcCapture",
      //   onPostMessage: (message, sourceOrigin, isMainFrame, replyProxy) {
      //     log("kcCapture: $message");
      //   },
      // );
      await controller.addWebMessageListener(kcListener);
      // await controller.addWebMessageListener(kcCaptureListener);
    }
  }

  Future<void> addKCUserScript() async {
    await controller.addUserScript(userScript: kancolleUserScript);
    await controller.addUserScript(userScript: kancolleNetStatsUserScript);
    await controller.addUserScript(userScript: alignUserScript);
    if (Platform.isIOS) {
      await controller.addUserScript(userScript: kancolleFitUserScript);
    }
  }

  Future<void> removeKCUserScript() async {
    await controller.removeUserScriptsByGroupName(groupName: "KC");
  }

  Future<void> manageKCUserScript(bool _) async {
    if (_) {
      await addKCUserScript();
    } else {
      await removeKCUserScript();
    }
    log("isUseUserScript:${controller.hasUserScript(userScript: kancolleUserScript)}");
  }

  Future<void> kancolleCookieModify() async {
    String script = getDMMCookieString();
    await controller.evaluateJavascript(source: script);
  }

  @Deprecated("use UserScript to Intercept")
  Future<WebResourceResponse?>? onShouldInterceptRequest(
      WebResourceRequest request) {
    // ゲームサーバーの main.js だけに差し込む
    if (useKancolleListener && request.url.path.contains("/kcs2/js/main.js") && isKancolleGameHost(request.url.host)) {
      Future<WebResourceResponse?> customResponse = _interceptRequest(request);
      return customResponse;
    }
    return null;
  }

  @Deprecated("use UserScript to Intercept")
  Future<WebResourceResponse?> _interceptRequest(
      WebResourceRequest orgRequest) async {
    var kcResponse =
        await http.get(orgRequest.url, headers: orgRequest.headers);
    return WebResourceResponse(
        contentEncoding: 'gzip',
        contentType: 'application/javascript',
        data: convertStringToUint8List(kcResponse.body + AssetLoader.kcInjectJS),
        headers: kcResponse.headers,
        reasonPhrase: kcResponse.reasonPhrase,
        statusCode: kcResponse.statusCode);
  }
}

@freezed
class WebViewsState with _$WebViewsState {
  const factory WebViewsState({
    required Widget mainWebView,
    required List<WebViewTab> tabs,
  }) = _WebViewsState;
}

@riverpod
class WebViews extends _$WebViews {
  @override
  WebViewsState build() {
    return WebViewsState(mainWebView: AppWebView(key: GlobalKey()), tabs: []);
  }
}

@Deprecated("""
controller provider by ChangeNotifier, suggest use riverpod code generation [WebController]
""")
final urlProvider =
    ChangeNotifierProvider.autoDispose((ref) => UrlController());

@Deprecated("""
controller provider by ChangeNotifier, suggest use riverpod code generation [WebController]
""")
class UrlController with ChangeNotifier {
  String currentUrl = '';
  List<String> responseUrls = [];
  InAppWebViewController? _webViewController;

  void setWebViewController(InAppWebViewController controller) {
    _webViewController = controller;
  }

  Future<void> navigateToResponseUrlIfNeeded() async {
    debugPrint("UrlController change: ");
    debugPrint("currentUrl: $currentUrl");
    if (!safeNavi && responseUrls.isNotEmpty) {
      debugPrint("latest responseUrl: $responseUrls");
      if (currentUrl == kLocalHomeUrl) {
        final urlToLoad = "https://www.google.com";
        notifyListeners();
        await Future.delayed(Duration(
            seconds:
                1)); // Delay to allow time for Webview to load previous page
        _webViewController?.loadUrl(
            urlRequest: URLRequest(url: WebUri(urlToLoad)));
      }
    }
  }

  void setCurrentUrl(String url) {
    currentUrl = url;
    notifyListeners();
    navigateToResponseUrlIfNeeded();
  }

  void resetResponseUrls() {
    responseUrls.clear();
    notifyListeners();
  }

  void addResponseUrl(String url) {
    responseUrls.add(url);
    notifyListeners();
    navigateToResponseUrlIfNeeded();
  }
}

@Deprecated("""
controller provider by StateNotifierProvider, suggest use riverpod code generation [WebController]
""")
final webViewControllerProvider =
    StateNotifierProvider((ref) => InAppWebViewControllerNotifier());

@Deprecated("""
controller provider by StateNotifierProvider, suggest use riverpod code generation [WebController]
""")
class InAppWebViewControllerNotifier
    extends StateNotifier<InAppWebViewControllerState> {
  InAppWebViewControllerNotifier() : super(InAppWebViewControllerState());

  void setController(InAppWebViewController controller) {
    state.controller = controller;
  }

  void saveScreenShot() async {
    Uint8List? imageBytes = await state.controller?.takeScreenshot();
    if (imageBytes != null) {
      final result = await ImageGallerySaver.saveImage(imageBytes);
      debugPrint('Image saved to gallery: $result');
    }
  }
}

class InAppWebViewControllerState {
  InAppWebViewController? controller;
}

/// ゲーム画面の大きさが、幅か高さで1割以上変わったか (それより小さい変化では合わせ直さない)
bool contentSizeChangedMuch(Size oldSize, Size newSize) {
  bool much(double a, double b) => a <= 0 ? b > 0 : (a - b).abs() > a * 0.1;
  return much(oldSize.width, newSize.width) || much(oldSize.height, newSize.height);
}

/// ゲーム画面の大きさが大きく変わったら、[delay] 待ってから1回だけ [onRefit] を呼ぶ。
/// 続けて変わったら最後の変化から待ち直す。[onRefit] には最初の大きさと最後の大きさを渡す
class RefitDebouncer {
  RefitDebouncer({required this.onRefit, this.delay = const Duration(milliseconds: 300)});

  final void Function(Size from, Size to) onRefit;
  final Duration delay;

  Timer? _timer;
  Size? _from;
  Size? _to;

  bool get pending => _timer?.isActive ?? false;

  void sizeChanged(Size oldSize, Size newSize) {
    // 待っている間の小さな変化も、最後の大きさとして覚えておく
    if (pending) _to = newSize;
    if (!contentSizeChangedMuch(oldSize, newSize)) return;
    if (!pending) _from = oldSize;
    _to = newSize;
    _timer?.cancel();
    _timer = Timer(delay, () {
      final from = _from ?? oldSize;
      final to = _to ?? newSize;
      _from = null;
      _to = null;
      onRefit(from, to);
    });
  }

  void cancel() {
    _timer?.cancel();
    _from = null;
    _to = null;
  }
}
