import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'api.dart';

/// FCM opt-in. The server inbox remains the source of truth without push.
class PushRegistrar {
  StreamSubscription<String>? _refresh;
  StreamSubscription<RemoteMessage>? _messages;
  String? _session;
  bool _initialized = false;
  Future<bool>? _preparing;
  bool _busy = false;
  static const enabled = bool.fromEnvironment('FCM_ENABLED');
  static const vapid = String.fromEnvironment('FIREBASE_VAPID_PUBLIC_KEY');
  final VoidCallback? onNotification;
  PushRegistrar({this.onNotification});

  String? get platform => kIsWeb
      ? 'web'
      : defaultTargetPlatform == TargetPlatform.iOS
      ? 'ios'
      : defaultTargetPlatform == TargetPlatform.android
      ? 'android'
      : null;

  Future<bool> prepare() =>
      _preparing ??= _prepare().whenComplete(() => _preparing = null);

  Future<bool> _prepare() async {
    if (!enabled || platform == null) return false;
    if (_initialized) return true;
    try {
      const sender = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
      const project = String.fromEnvironment('FIREBASE_PROJECT_ID');
      final appId = switch (platform) {
        'ios' => const String.fromEnvironment('FIREBASE_IOS_APP_ID'),
        'android' => const String.fromEnvironment('FIREBASE_ANDROID_APP_ID'),
        _ => const String.fromEnvironment('FIREBASE_WEB_APP_ID'),
      };
      final apiKey = switch (platform) {
        'ios' => const String.fromEnvironment('FIREBASE_IOS_API_KEY'),
        'android' => const String.fromEnvironment('FIREBASE_ANDROID_API_KEY'),
        _ => const String.fromEnvironment('FIREBASE_WEB_API_KEY'),
      };
      if ([sender, project, appId, apiKey].any((s) => s.isEmpty) ||
          (kIsWeb && vapid.isEmpty)) {
        return false;
      }
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: FirebaseOptions(
            apiKey: apiKey,
            appId: appId,
            messagingSenderId: sender,
            projectId: project,
          ),
        );
      }
      if (Firebase.app().options.projectId != project ||
          Firebase.app().options.appId != appId) {
        return false;
      }
      _initialized = true;
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> attach(ClubApi api, {bool explicit = false}) async {
    final session = api.token;
    if (!enabled || session == null || _busy) return false;
    if (_session == session) return true;
    _busy = true;
    try {
      if (!await prepare()) return false;
      final messaging = FirebaseMessaging.instance;
      final settings = explicit
          ? await messaging.requestPermission(
              alert: true,
              badge: true,
              sound: true,
            )
          : await messaging.getNotificationSettings();
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        return false;
      }
      if (api.token != session) return false;
      if (!kIsWeb) await messaging.setAutoInitEnabled(true);
      if (platform == 'ios') {
        String? apns;
        for (var i = 0; i < 5 && api.token == session; i++) {
          apns = await messaging.getAPNSToken();
          if (apns != null) break;
          await Future<void>.delayed(const Duration(seconds: 1));
        }
        if (apns == null || api.token != session) return false;
      }
      await _refresh?.cancel();
      await _messages?.cancel();
      Future<bool> register(String token) async {
        if (api.token != session) return false;
        try {
          await api.post('me/push-token', {
            'token': token,
            'platform': platform,
          });
          return api.token == session;
        } catch (_) {
          return false;
        }
      }

      // The server uses token addressing, not FID.
      // ignore: deprecated_member_use
      final token = await messaging.getToken(vapidKey: kIsWeb ? vapid : null);
      if (token == null || !await register(token)) return false;
      _session = session;
      // ignore: deprecated_member_use
      _refresh = messaging.onTokenRefresh.listen(
        (token) => unawaited(register(token)),
      );
      _messages = FirebaseMessaging.onMessage.listen((_) {
        if (api.token == session) onNotification?.call();
      });
      return true;
    } catch (_) {
      return false;
    } finally {
      _busy = false;
    }
  }

  void detach() {
    _session = null;
    unawaited(_refresh?.cancel());
    unawaited(_messages?.cancel());
    _refresh = null;
    _messages = null;
  }
}
