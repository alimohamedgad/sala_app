import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../firebase_options.dart';

/// Handles Firebase Cloud Messaging and local foreground notifications.
class PushNotificationService {
  PushNotificationService._();
  static final PushNotificationService instance = PushNotificationService._();

  static const String storeHost = 'ddperfume.com';
  static const String appVersion = '1.0.3';
  static const Color _accentColor = Color(0xFFC9A24A);

  static const AndroidNotificationChannel _offersChannel =
      AndroidNotificationChannel(
    'dd_offers',
    'العروض والجديد',
    description: 'خصومات وعطور جديدة وعروض التطبيق',
    importance: Importance.high,
  );

  static const AndroidNotificationChannel _ordersChannel =
      AndroidNotificationChannel(
    'dd_orders',
    'حالة طلباتي',
    description: 'تأكيد الطلب والشحن والتسليم',
    importance: Importance.high,
  );

  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  final Completer<String?> _initialUrlCompleter = Completer<String?>();

  bool _firebaseReady = false;
  bool _started = false;
  bool _hasPermission = false;
  String? _token;
  String? _pendingUrl;

  void Function(String url)? onOpen;
  void Function(String token)? onToken;

  String? get token => _token;

  /// Resolves to the URL of the notification that launched the app, if any.
  Future<String?> initialUrl() => _initialUrlCompleter.future;

  /// Returns and clears any notification URL tapped before the WebView attached.
  String? takePendingUrl() {
    final pending = _pendingUrl;
    _pendingUrl = null;
    return pending;
  }

  /// Initializes Firebase, local notification channels, and tap/launch listeners.
  Future<void> init() async {
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      _firebaseReady = true;
    } catch (e) {
      debugPrint('Firebase init error: $e');
    }

    try {
      await _local.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: (response) =>
            _openPayload(response.payload),
      );

      final android = _local.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(_offersChannel);
      await android?.createNotificationChannel(_ordersChannel);
    } catch (e) {
      debugPrint('Local notifications init error: $e');
    }

    String? launchUrl;
    if (_firebaseReady) {
      final fm = FirebaseMessaging.instance;
      try {
        await fm.setForegroundNotificationPresentationOptions(
          alert: true,
          badge: true,
          sound: true,
        );
      } catch (_) {}

      FirebaseMessaging.onMessage.listen(_onForegroundMessage);
      FirebaseMessaging.onMessageOpenedApp.listen((m) => _openData(m.data));
      // Backend /api/push/register expects the FCM token rather than the FID from onRegistered.
      // ignore: deprecated_member_use
      fm.onTokenRefresh.listen(_handleToken);

      try {
        final initialMessage = await fm.getInitialMessage();
        if (initialMessage != null) {
          launchUrl = _extractValidUrl(initialMessage.data);
          _trackOpen(initialMessage.data);
        }
      } catch (_) {}
    }

    try {
      final launchDetails = await _local.getNotificationAppLaunchDetails();
      if (launchUrl == null &&
          (launchDetails?.didNotificationLaunchApp ?? false)) {
        final payload = _decodePayload(
          launchDetails!.notificationResponse?.payload,
        );
        if (payload != null) {
          launchUrl = _extractValidUrl(payload);
          _trackOpen(payload);
        }
      }
    } catch (_) {}

    if (!_initialUrlCompleter.isCompleted) {
      _initialUrlCompleter.complete(launchUrl);
    }
  }

  /// Requests notification permission, registers the FCM token, and subscribes to topics.
  Future<void> start() async {
    if (_started) return;
    _started = true;

    if (!_firebaseReady) {
      await Future<void>.delayed(const Duration(seconds: 3));
      if (!_firebaseReady) return;
    }

    final fm = FirebaseMessaging.instance;
    try {
      final settings = await fm.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      _hasPermission =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
              settings.authorizationStatus == AuthorizationStatus.provisional;
    } catch (e) {
      debugPrint('Notification permission error: $e');
    }

    String? fcmToken;
    try {
      if (Platform.isIOS) {
        // Wait briefly for Apple's APNs token before requesting the FCM token.
        for (var i = 0; i < 12 && await fm.getAPNSToken() == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 700));
        }
      }
      // Backend /api/push/register expects the FCM token rather than the FID from register().
      // ignore: deprecated_member_use
      fcmToken = await fm.getToken();
    } catch (e) {
      debugPrint('FCM token error: $e');
    }

    if (fcmToken != null) {
      await _handleToken(fcmToken);
    }

    for (final topic in ['all', Platform.isIOS ? 'ios' : 'android']) {
      try {
        await fm.subscribeToTopic(topic);
      } catch (e) {
        debugPrint('Topic subscribe error ($topic): $e');
      }
    }
  }

  Future<void> _handleToken(String newToken) async {
    final oldToken = _token;
    _token = newToken;
    onToken?.call(newToken);

    await _post('/api/push/register', {
      'token': newToken,
      if (oldToken != null && oldToken != newToken) 'old': oldToken,
      'platform': Platform.isIOS ? 'ios' : 'android',
      'app': appVersion,
      'os': Platform.isIOS ? Platform.operatingSystemVersion : 'Android',
      'lang': 'ar',
      'perm': _hasPermission,
    });
  }

  Future<void> _onForegroundMessage(RemoteMessage message) async {
    // iOS displays foreground notifications natively via presentation options.
    if (Platform.isIOS) return;

    final notification = message.notification;
    if (notification == null) return;

    final channel =
        message.data['kind'] == 'order' ? _ordersChannel : _offersChannel;
    StyleInformation style = BigTextStyleInformation(notification.body ?? '');

    final imageUrl = notification.android?.imageUrl ?? '';
    if (imageUrl.isNotEmpty) {
      final imagePath = await _downloadImage(imageUrl);
      if (imagePath != null) {
        style = BigPictureStyleInformation(
          FilePathAndroidBitmap(imagePath),
          contentTitle: notification.title,
          summaryText: notification.body,
          largeIcon: FilePathAndroidBitmap(imagePath),
          hideExpandedLargeIcon: true,
        );
      }
    }

    try {
      final fallbackId = '${DateTime.now().microsecondsSinceEpoch}';
      await _local.show(
        id: (message.messageId ?? fallbackId).hashCode & 0x7fffffff,
        title: notification.title,
        body: notification.body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            channel.id,
            channel.name,
            channelDescription: channel.description,
            importance: Importance.high,
            priority: Priority.high,
            icon: '@mipmap/ic_launcher',
            color: _accentColor,
            styleInformation: style,
          ),
        ),
        payload: jsonEncode({
          'url': message.data['url'] ?? '',
          'mid': message.data['mid'] ?? '',
          'kind': message.data['kind'] ?? '',
        }),
      );
    } catch (e) {
      debugPrint('Local notification show error: $e');
    }
  }

  Future<String?> _downloadImage(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final request = await client.getUrl(Uri.parse(url));
      final response =
          await request.close().timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;

      final bytes = await consolidateHttpClientResponseBytes(response);
      final file = File(
        '${Directory.systemTemp.path}/dd_push_${url.hashCode & 0x7fffffff}.img',
      );
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  void _openPayload(String? payload) {
    final data = _decodePayload(payload);
    if (data != null) _openData(data);
  }

  Map<String, dynamic>? _decodePayload(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    try {
      final decoded = jsonDecode(payload);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  void _openData(Map<String, dynamic> data) {
    _trackOpen(data);
    final url = _extractValidUrl(data);
    if (url == null) return;

    if (onOpen != null) {
      onOpen!(url);
    } else {
      _pendingUrl = url;
    }
  }

  String? _extractValidUrl(Map<String, dynamic> data) {
    final raw = '${data['url'] ?? ''}'.trim();
    final uri = Uri.tryParse(raw);
    if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
      return raw;
    }
    return null;
  }

  void _trackOpen(Map<String, dynamic> data) {
    final mid = int.tryParse('${data['mid'] ?? ''}') ?? 0;
    if (mid > 0) {
      unawaited(
        _post('/api/push/open', {
          'mid': mid,
          if (_token != null) 'token': _token,
        }),
      );
    }
  }

  Future<void> _post(String path, Map<String, Object?> body) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.postUrl(Uri.https(storeHost, path));
      request.headers.contentType = ContentType.json;
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'DDPerfumesApp/$appVersion (${Platform.isIOS ? 'iPhone' : 'Android'})',
      );
      request.add(utf8.encode(jsonEncode(body)));
      final response =
          await request.close().timeout(const Duration(seconds: 12));
      await response.drain<void>();
    } catch (e) {
      debugPrint('Push POST $path error: $e');
    } finally {
      client.close();
    }
  }
}
