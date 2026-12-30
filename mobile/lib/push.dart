import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'api.dart';

/// Mobile push is opt-in; Firebase config is supplied by the club at build time.
/// The app remains functional without push through its server inbox.
class PushRegistrar {
  StreamSubscription<String>? _refresh;
  String? _session;
  bool _initialized = false;
  static const enabled = bool.fromEnvironment(
    'FCM_ENABLED',
    defaultValue: false,
  );
  Future<void> attach(ClubApi api) async {
    if (!enabled || kIsWeb || api.token == null || _session == api.token) {
      return;
    }
    final platform = defaultTargetPlatform == TargetPlatform.iOS
        ? 'ios'
        : defaultTargetPlatform == TargetPlatform.android
        ? 'android'
        : null;
    if (platform == null) return;
    final session = api.token;
    try {
      if (!_initialized) {
        const apiKey = String.fromEnvironment('FIREBASE_API_KEY');
        const sender = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
        const project = String.fromEnvironment('FIREBASE_PROJECT_ID');
        final appId = platform == 'ios'
            ? const String.fromEnvironment('FIREBASE_IOS_APP_ID')
            : const String.fromEnvironment('FIREBASE_ANDROID_APP_ID');
        if (apiKey.isEmpty ||
            sender.isEmpty ||
            project.isEmpty ||
            appId.isEmpty) {
          return;
        }
        await Firebase.initializeApp(
          options: FirebaseOptions(
            apiKey: apiKey,
            appId: appId,
            messagingSenderId: sender,
            projectId: project,
          ),
        );
        _initialized = true;
      }
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        return;
      }
      if (api.token != session) return;
      if (platform == 'ios' && await messaging.getAPNSToken() == null) return;
      _refresh?.cancel();
      Future<void> register(String token) async {
        if (api.token != session) return;
        try {
          await api.post('me/push-token', {
            'token': token,
            'platform': platform,
          });
        } catch (_) {
          /* inbox remains the source of truth */
        }
      }

      // Existing FCM token protocol: the server uses token addressing, not FID.
      // ignore: deprecated_member_use
      final token = await messaging.getToken();
      if (token != null && api.token == session) {
        await register(token);
      }
      _session = session;
      // ignore: deprecated_member_use
      _refresh = messaging.onTokenRefresh.listen(
        (token) => unawaited(register(token)),
      );
    } catch (_) {
      /* unavailable push never blocks login or booking */
    }
  }

  void detach() {
    _session = null;
    _refresh?.cancel();
    _refresh = null;
  }
}
