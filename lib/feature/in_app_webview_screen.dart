import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/services/push_notification_service.dart';

class InAppWebViewScreen extends StatefulWidget {
  const InAppWebViewScreen({super.key});

  @override
  State<InAppWebViewScreen> createState() => _InAppWebViewScreenState();
}

class _InAppWebViewScreenState extends State<InAppWebViewScreen> {
  InAppWebViewController? webViewController;
  String baseUrl = "https://ddperfume.com/ar";

  final PushNotificationService _push = PushNotificationService.instance;
  final ValueNotifier<bool> hasInternetNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> isLoadingNotifier = ValueNotifier<bool>(true);

  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  bool _firstLoadDone = false;

  static bool _isStoreHost(String host) =>
      host == PushNotificationService.storeHost ||
      host == 'www.${PushNotificationService.storeHost}';

  @override
  void initState() {
    super.initState();
    _checkInternetOnStart();
    _listenToConnectivity();

    _push.onToken = _setPushCookie;
    _push.onOpen = _openFromPush;
    if (_push.token != null) {
      unawaited(_setPushCookie(_push.token!));
    }
  }

  @override
  void dispose() {
    if (_push.onToken == _setPushCookie) _push.onToken = null;
    if (_push.onOpen == _openFromPush) _push.onOpen = null;
    _connectivitySub?.cancel();
    hasInternetNotifier.dispose();
    isLoadingNotifier.dispose();
    super.dispose();
  }

  /// فحص الاتصال أول ما التطبيق يفتح
  Future<void> _checkInternetOnStart() async {
    final connectivity = await Connectivity().checkConnectivity();
    hasInternetNotifier.value =
        connectivity.any((r) => r != ConnectivityResult.none);
  }

  /// متابعة الاتصال أثناء الاستخدام
  void _listenToConnectivity() {
    _connectivitySub = Connectivity().onConnectivityChanged.listen((result) {
      final connected = result.any((r) => r != ConnectivityResult.none);
      if (connected && !hasInternetNotifier.value) {
        webViewController?.loadUrl(
          urlRequest: URLRequest(url: WebUri(baseUrl)),
        );
      }
      hasInternetNotifier.value = connected;
    });
  }

  Future<void> _setPushCookie(String token) async {
    try {
      await CookieManager.instance().setCookie(
        url: WebUri(baseUrl),
        name: 'dd_push',
        value: token,
        domain: PushNotificationService.storeHost,
        path: '/',
        isSecure: true,
      );
    } catch (_) {}
  }

  Future<void> _handleInitialNotificationUrl() async {
    String? initial;
    try {
      initial = await _push.initialUrl().timeout(
            const Duration(milliseconds: 1500),
            onTimeout: () => null,
          );
    } catch (_) {}
    initial ??= _push.takePendingUrl();
    if (initial != null) {
      _openFromPush(initial);
    }
  }

  void _openFromPush(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    if (_isStoreHost(uri.host)) {
      hasInternetNotifier.value = true;
      webViewController?.loadUrl(
        urlRequest: URLRequest(url: WebUri(url)),
      );
    } else {
      unawaited(_tryOpenUrl(url));
    }
  }

  /// محاولة فتح الروابط الخارجية
  Future<bool> _tryOpenUrl(String url) async {
    try {
      final uri = Uri.tryParse(url);
      if (uri == null) return false;

      final success = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      return success;
    } catch (_) {
      return false;
    }
  }

  void _showSnackBar(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message, textAlign: TextAlign.center),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.redAccent,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await webViewController?.canGoBack() ?? false) {
          await webViewController?.goBack();
        } else {
          await SystemNavigator.pop();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: ValueListenableBuilder<bool>(
            valueListenable: hasInternetNotifier,
            builder: (context, hasInternet, child) {
              return hasInternet
                  ? Stack(
                      children: [
                        InAppWebView(
                          initialUrlRequest: URLRequest(url: WebUri(baseUrl)),
                          initialSettings: InAppWebViewSettings(
                            transparentBackground: true,
                            javaScriptEnabled: true,
                            mediaPlaybackRequiresUserGesture: false,
                            underPageBackgroundColor: const Color(0xffbc9d61),
                            useShouldOverrideUrlLoading: true,
                            clearCache: false,
                            allowFileAccessFromFileURLs: true,
                            allowUniversalAccessFromFileURLs: true,
                            applicationNameForUserAgent:
                                'DDPerfumesApp/${PushNotificationService.appVersion}',
                          ),
                          onWebViewCreated: (controller) {
                            webViewController = controller;
                            unawaited(_handleInitialNotificationUrl());
                          },
                          shouldOverrideUrlLoading:
                              (controller, navigationAction) async {
                            final uri = navigationAction.request.url;
                            if (uri == null) {
                              return NavigationActionPolicy.CANCEL;
                            }
                            if ((uri.scheme == 'https' ||
                                    uri.scheme == 'http') &&
                                _isStoreHost(uri.host)) {
                              return NavigationActionPolicy.ALLOW;
                            }

                            final opened = await _tryOpenUrl(uri.toString());
                            if (!opened) {
                              _showSnackBar("⚠️ الرابط غير صالح");
                            }
                            return NavigationActionPolicy.CANCEL;
                          },
                          onLoadStart: (controller, url) {
                            isLoadingNotifier.value = true;
                          },
                          onLoadStop: (controller, url) async {
                            isLoadingNotifier.value = false;
                            if (!_firstLoadDone) {
                              _firstLoadDone = true;
                              Future<void>.delayed(
                                const Duration(milliseconds: 1500),
                                _push.start,
                              );
                            }
                          },
                          onReceivedError: (controller, request, error) {
                            // تحقق من نوع الخطأ - فقط أخطاء الاتصال تؤدي إلى تغيير حالة الإنترنت
                            if (error.type ==
                                    WebResourceErrorType
                                        .NOT_CONNECTED_TO_INTERNET ||
                                error.type == WebResourceErrorType.TIMEOUT ||
                                error.type ==
                                    WebResourceErrorType.HOST_LOOKUP ||
                                error.type ==
                                    WebResourceErrorType.CONNECTION_ABORTED ||
                                error.type ==
                                    WebResourceErrorType
                                        .NETWORK_CONNECTION_LOST) {
                              hasInternetNotifier.value = false;
                            }
                          },
                          onPermissionRequest: (controller, request) async {
                            return PermissionResponse(
                              resources: request.resources,
                              action: PermissionResponseAction.GRANT,
                            );
                          },
                        ),
                      ],
                    )
                  : _noInternetWidget();
            },
          ),
        ),
      ),
    );
  }

  Widget _noInternetWidget() {
    return Center(
      child: Image.asset(
        'assets/no_internet.jpg',
        fit: BoxFit.fill,
        height: double.infinity,
        width: double.infinity,
      ),
    );
  }
}
