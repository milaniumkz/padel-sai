import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:url_launcher/url_launcher.dart';
import 'api.dart';
import 'push.dart';
import 'logout_queue.dart';

const ink = Color(0xff111923),
    lime = Color(0xffd4f34a),
    cream = Color(0xfff9f6f1),
    tile = Color(0xffeeece9),
    blue = Color(0xff346ddb);
void main() =>
    runApp(PadelApp(api: HttpClubApi(), store: SecureSessionStore()));
String grouped(dynamic v) => (v ?? 0).toString().replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+$)'),
  (match) => '${match[1]} ',
);
String money(dynamic v) => '${grouped(v)} тг';
DateTime clubTime(String input) =>
    DateTime.parse(input).toUtc().add(const Duration(hours: 5));
String two(int n) => n.toString().padLeft(2, '0');
String hm(String input) {
  final d = clubTime(input);
  return '${two(d.hour)}:${two(d.minute)}';
}

String dmy(String input) {
  final d = clubTime(input);
  return '${two(d.day)}.${two(d.month)}.${d.year}';
}

String ymd(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';
String readableError(Object e, bool kk) {
  final code = e is ApiError ? e.code : 'REQUEST_FAILED';
  final messages = <String, List<String>>{
    'NETWORK_TIMEOUT': [
      'Связь прервалась. Повторите запрос.',
      'Байланыс үзілді. Қайталаңыз.',
    ],
    'NETWORK_UNAVAILABLE': [
      'Нет связи. Проверьте интернет.',
      'Байланыс жоқ. Интернетті тексеріңіз.',
    ],
    'SLOT_TAKEN': [
      'Это время уже заняли. Выберите другой интервал.',
      'Бұл уақыт бос емес. Басқа уақытты таңдаңыз.',
    ],
    'PRICE_CHANGED': [
      'Цена изменилась. Обновите расписание.',
      'Баға өзгерді. Кестені жаңартыңыз.',
    ],
    'OTP_INVALID_OR_EXPIRED': [
      'Код неверный или истёк.',
      'Код қате немесе мерзімі өтті.',
    ],
    'OTP_DELIVERY_UNAVAILABLE': [
      'WhatsApp недоступен. Обратитесь в клуб.',
      'WhatsApp қолжетімсіз. Клубқа хабарласыңыз.',
    ],
    'RATE_LIMIT': [
      'Слишком много попыток. Попробуйте позже.',
      'Тым көп әрекет. Кейінірек қайталаңыз.',
    ],
    'CANCELLATION_DEADLINE': [
      'Срок отмены истёк. Обратитесь на ресепшен.',
      'Бас тарту мерзімі өтті. Ресепшенге хабарласыңыз.',
    ],
    'CLUB_NOT_CONFIGURED': [
      'Клуб ещё не открыл бронирование.',
      'Клуб брондауды әлі ашқан жоқ.',
    ],
    'SLOT_INVALID': [
      'Интервал уже недоступен. Обновите расписание.',
      'Уақыт қолжетімсіз. Кестені жаңартыңыз.',
    ],
    'BOOKING_WINDOW': [
      'Выберите дату в доступном периоде.',
      'Қолжетімді күнді таңдаңыз.',
    ],
    'BOOKING_NOT_CANCELLABLE': [
      'Эту запись уже нельзя отменить.',
      'Бұл жазбаны жою мүмкін емес.',
    ],
    'SERVER_NOT_CONFIGURED': [
      'Сервер ещё не настроен.',
      'Сервер орнатылмаған.',
    ],
    'PAID_BOOKING_REQUIRES_STAFF_REVIEW': [
      'Оплаченную бронь отменяет сотрудник клуба.',
      'Төленген броньды клуб қызметкері жояды.',
    ],
  };
  return (messages[code] ??
      [
        'Не удалось выполнить действие. Попробуйте ещё раз.',
        'Әрекет орындалмады. Қайталап көріңіз.',
      ])[kk ? 1 : 0];
}

Future<void> showClubLinks(
  BuildContext context,
  ClubApi api,
  bool kk, {
  bool supportOnly = false,
}) async {
  String t(String ru, String kz) => kk ? kz : ru;
  final response = api.get('public/links');
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(
        supportOnly
            ? t('Поддержка', 'Қолдау')
            : t('Условия и политика', 'Шарттар мен саясат'),
      ),
      content: FutureBuilder<dynamic>(
        future: response,
        builder: (c, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Text(
              t(
                'Не удалось загрузить ссылки. Проверьте связь.',
                'Сілтемелер жүктелмеді. Байланысты тексеріңіз.',
              ),
            );
          }
          final links = snapshot.data is Map
              ? snapshot.data as Map
              : <String, dynamic>{};
          Widget item(String label, String key) {
            final raw = links[key];
            final uri = raw is String ? Uri.tryParse(raw) : null;
            final valid =
                uri != null &&
                ((uri.scheme == 'https' &&
                        uri.host.isNotEmpty &&
                        uri.userInfo.isEmpty) ||
                    (key == 'supportUrl' &&
                        uri.scheme == 'mailto' &&
                        uri.path.contains('@')));
            return ListTile(
              title: Text(label),
              subtitle: valid
                  ? null
                  : Text(t('Пока не настроено клубом', 'Клуб әлі баптамаған')),
              enabled: valid,
              onTap: valid
                  ? () async {
                      try {
                        if (!await launchUrl(
                              uri,
                              mode: LaunchMode.externalApplication,
                            ) &&
                            c.mounted) {
                          ScaffoldMessenger.of(c).showSnackBar(
                            SnackBar(
                              content: Text(
                                t(
                                  'Не удалось открыть ссылку',
                                  'Сілтемені ашу мүмкін болмады',
                                ),
                              ),
                            ),
                          );
                        }
                      } catch (_) {
                        if (c.mounted) {
                          ScaffoldMessenger.of(c).showSnackBar(
                            SnackBar(
                              content: Text(
                                t(
                                  'Не удалось открыть ссылку',
                                  'Сілтемені ашу мүмкін болмады',
                                ),
                              ),
                            ),
                          );
                        }
                      }
                    }
                  : null,
            );
          }

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!supportOnly)
                item(t('Условия клуба', 'Клуб шарттары'), 'termsUrl'),
              if (!supportOnly)
                item(
                  t('Политика конфиденциальности', 'Құпиялылық саясаты'),
                  'privacyUrl',
                ),
              item(t('Связаться с клубом', 'Клубпен байланысу'), 'supportUrl'),
            ],
          );
        },
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK')),
      ],
    ),
  );
}

class PadelApp extends StatefulWidget {
  final ClubApi api;
  final SessionStore store;
  const PadelApp({super.key, required this.api, required this.store});
  @override
  State<PadelApp> createState() => _PadelAppState();
}

class _PadelAppState extends State<PadelApp> with WidgetsBindingObserver {
  Json? me;
  bool busy = true;
  bool kk = false;
  bool offline = false;
  late final PushRegistrar _push = PushRegistrar(
    onNotification: () {
      if (mounted) {
        _noticeKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(
              kk ? 'Клубта жаңа хабарландыру' : 'Новое уведомление клуба',
            ),
          ),
        );
      }
    },
  );
  final _noticeKey = GlobalKey<ScaffoldMessengerState>();
  late final _logoutQueue = LogoutQueue(api, widget.store);
  Timer? _logoutRetry;
  int _retrySeconds = 5;
  bool _loggingOut = false;
  bool _disposed = false;
  ClubApi get api => widget.api;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    restore();
    unawaited(_push.prepare());
  }

  Future<void> restore() async {
    try {
      kk = await widget.store.read('lang') == 'kk';
      await _logoutQueue.load();
      api.token = await widget.store.read('token');
      if (api.token != null && _logoutQueue.containsBearer(api.token!)) {
        // Crash may occur after persisting logout but before clearing bearer.
        api.token = null;
        await widget.store.write('token', null);
        await widget.store.write('pending_booking', null);
        unawaited(_push.retire());
      }
      if (api.token != null) {
        try {
          me = Map<String, dynamic>.from(await api.get('me'));
          kk = me?['user']?['language'] == 'kk';
          unawaited(_syncLogout());
        } catch (e) {
          if (e is ApiError && e.status == 401) {
            await widget.store.write('token', null);
            api.token = null;
          } else {
            offline = true;
          }
        }
      }
    } finally {
      if (mounted) setState(() => busy = false);
      unawaited(_syncLogout());
    }
  }

  Future<void> login(Json result) async {
    api.token = result['token'];
    await widget.store.write('token', api.token);
    await refresh();
    unawaited(_syncLogout());
  }

  Future<void> refresh() async {
    final session = api.token;
    if (session == null) return;
    try {
      final x = Map<String, dynamic>.from(await api.get('me'));
      if (mounted && api.token == session) {
        setState(() {
          me = x;
          offline = false;
          kk = x['user']['language'] == 'kk';
        });
      }
    } catch (e) {
      if (api.token != session) return;
      if (e is ApiError && e.status == 401) {
        await clearSession();
      } else {
        if (mounted) setState(() => offline = true);
        rethrow;
      }
    }
  }

  Future<bool> _syncLogout({bool explicit = false}) async {
    _logoutRetry?.cancel();
    final ready = await _logoutQueue.drain();
    if (_disposed) return false;
    if (!ready) {
      // This runs even on the login screen and after app resume.
      final delay = _retrySeconds;
      _retrySeconds = (_retrySeconds * 2).clamp(5, 60);
      _logoutRetry = Timer(Duration(seconds: delay), () {
        unawaited(_syncLogout());
      });
      return false;
    }
    _retrySeconds = 5;
    if (api.token == null || _loggingOut) return false;
    final attached = await _push.attach(api, explicit: explicit);
    // A token deletion can be in flight during an account switch; retry
    // without prompting once it has finished.
    if (!attached && _push.isRetiring && !_disposed) {
      _logoutRetry = Timer(const Duration(seconds: 5), () {
        unawaited(_syncLogout());
      });
    }
    return attached;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_syncLogout());
    }
  }

  Future<void> clearSession() async {
    unawaited(_push.retire());
    api.token = null;
    _noticeKey.currentState?.clearSnackBars();
    if (mounted) {
      setState(() {
        me = null;
        offline = false;
      });
    }
    await widget.store.write('token', null);
    await widget.store.write('pending_booking', null);
  }

  Future<void> logout() async {
    if (_loggingOut) return;
    _loggingOut = true;
    final session = api.token;
    _push.detach();
    try {
      if (session != null) await _logoutQueue.remember(session);
      await clearSession();
    } finally {
      _loggingOut = false;
      unawaited(_syncLogout());
    }
  }

  void language(bool value) {
    setState(() => kk = value);
    unawaited(widget.store.write('lang', value ? 'kk' : 'ru'));
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _logoutRetry?.cancel();
    _push.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PADEL SAI',
    scaffoldMessengerKey: _noticeKey,
    debugShowCheckedModeBanner: false,
    locale: Locale(kk ? 'kk' : 'ru'),
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('ru'), Locale('kk')],
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: ColorScheme.fromSeed(
        seedColor: lime,
        primary: ink,
        surface: cream,
      ),
      scaffoldBackgroundColor: cream,
      fontFamily: 'sans-serif',
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: lime,
          foregroundColor: ink,
          minimumSize: const Size.fromHeight(58),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(17),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tile,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    ),
    home: busy
        ? const Scaffold(
            backgroundColor: ink,
            body: Center(child: CircularProgressIndicator(color: lime)),
          )
        : me != null
        ? ClubShell(
            api: api,
            store: widget.store,
            me: me!,
            kk: kk,
            refresh: refresh,
            logout: logout,
            changeLanguage: language,
            onExpired: clearSession,
            enablePush: () => _syncLogout(explicit: true),
          )
        : offline && api.token != null
        ? Scaffold(
            backgroundColor: ink,
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      kk ? 'Байланыс жоқ' : 'Нет соединения',
                      style: const TextStyle(color: Colors.white, fontSize: 24),
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: () async {
                        try {
                          await refresh();
                        } catch (_) {}
                      },
                      child: Text(kk ? 'Қайталау' : 'Повторить'),
                    ),
                    TextButton(
                      onPressed: clearSession,
                      child: Text(
                        kk ? 'Шығу' : 'Выйти',
                        style: const TextStyle(color: lime),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
        : LoginScreen(
            api: api,
            kk: kk,
            onLogin: login,
            changeLanguage: language,
          ),
  );
}

class LoginScreen extends StatefulWidget {
  final ClubApi api;
  final bool kk;
  final Future<void> Function(Json) onLogin;
  final ValueChanged<bool> changeLanguage;
  const LoginScreen({
    super.key,
    required this.api,
    required this.kk,
    required this.onLogin,
    required this.changeLanguage,
  });
  @override
  State<LoginScreen> createState() => _LoginState();
}

class _LoginState extends State<LoginScreen> {
  final phone = TextEditingController(text: '+7'),
      code = TextEditingController();
  String? challenge;
  bool consent = false, busy = false;
  String? error;
  String t(String ru, String kk) => widget.kk ? kk : ru;
  Future<void> go() async {
    if (busy || !consent) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (challenge == null) {
        final r = await widget.api.post('auth/request', {'phone': phone.text});
        if (mounted) setState(() => challenge = r['challengeId']);
      } else {
        final r = await widget.api.post('auth/verify', {
          'phone': phone.text,
          'code': code.text,
          'challengeId': challenge,
          'accept': consent,
        });
        await widget.onLogin(Map<String, dynamic>.from(r));
      }
    } catch (e) {
      if (mounted) setState(() => error = readableError(e, widget.kk));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    phone.dispose();
    code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    backgroundColor: ink,
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'PADEL SAI',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 28,
                    ),
                  ),
                  TextButton(
                    onPressed: () => widget.changeLanguage(!widget.kk),
                    child: Text(
                      widget.kk ? 'RU' : 'ҚАЗ',
                      style: const TextStyle(color: lime),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                t('Клуб в твоём телефоне', 'Клуб телефоныңда'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 24),
              ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: Image.asset(
                  'assets/court.png',
                  fit: BoxFit.cover,
                  height: 175,
                ),
              ),
              const SizedBox(height: 20),
              Container(
                decoration: BoxDecoration(
                  color: cream,
                  borderRadius: BorderRadius.circular(22),
                ),
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      challenge == null
                          ? t('Войти в клуб', 'Кіру')
                          : t('Код из WhatsApp', 'WhatsApp коды'),
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: challenge == null ? phone : code,
                      keyboardType: challenge == null
                          ? TextInputType.phone
                          : TextInputType.number,
                      autofillHints: challenge == null
                          ? const [AutofillHints.telephoneNumber]
                          : const [AutofillHints.oneTimeCode],
                      maxLength: challenge == null ? 16 : 6,
                      decoration: InputDecoration(
                        labelText: challenge == null
                            ? t('Номер телефона', 'Телефон нөмірі')
                            : t('6 цифр', '6 сан'),
                      ),
                    ),
                    if (challenge == null)
                      Material(
                        color: Colors.transparent,
                        child: CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: consent,
                          onChanged: (v) =>
                              setState(() => consent = v ?? false),
                          title: Text(
                            t(
                              'Согласен с условиями и политикой обработки данных для входа и бронирования.',
                              'Кіру және брондау үшін деректерді өңдеу шарттарымен келісемін.',
                            ),
                          ),
                        ),
                      ),
                    TextButton(
                      onPressed: () => showDialog(
                        context: c,
                        builder: (c) => AlertDialog(
                          title: Text(
                            t('Данные и условия', 'Деректер мен шарттар'),
                          ),
                          content: Text(
                            t(
                              'Используем номер для кода, имя для клубного кабинета, бронирования и абонемент для обслуживания. Бонусы не являются деньгами. Оплата производится в клубе. Запрос удаления доступен в профиле.',
                              'Код үшін телефон нөмірі, қызмет көрсету үшін ат, брондау және абонемент қолданылады. Бонустар ақша емес. Төлем клубта. Жою сұранысы профильде.',
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(c),
                              child: const Text('OK'),
                            ),
                            TextButton(
                              onPressed: () =>
                                  showClubLinks(c, widget.api, widget.kk),
                              child: Text(
                                t('Документы клуба', 'Клуб құжаттары'),
                              ),
                            ),
                          ],
                        ),
                      ),
                      child: Text(
                        t('Условия и данные', 'Шарттар мен деректер'),
                      ),
                    ),
                    if (error != null)
                      Text(error!, style: const TextStyle(color: Colors.red)),
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: busy || !consent ? null : go,
                      child: Text(
                        busy
                            ? t('Подождите…', 'Күтіңіз…')
                            : challenge == null
                            ? t('Получить код в WhatsApp', 'WhatsApp кодын алу')
                            : t('Войти', 'Кіру'),
                      ),
                    ),
                    if (challenge != null)
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                challenge = null;
                                code.clear();
                                error = null;
                              }),
                        child: Text(
                          t(
                            'Изменить номер / повторить',
                            'Нөмірді ауыстыру / қайталау',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class ClubShell extends StatefulWidget {
  final ClubApi api;
  final SessionStore store;
  final Json me;
  final bool kk;
  final Future<void> Function() refresh, logout, onExpired;
  final ValueChanged<bool> changeLanguage;
  final Future<bool> Function() enablePush;
  const ClubShell({
    super.key,
    required this.api,
    required this.store,
    required this.me,
    required this.kk,
    required this.refresh,
    required this.logout,
    required this.changeLanguage,
    required this.onExpired,
    required this.enablePush,
  });
  @override
  State<ClubShell> createState() => _ClubState();
}

class _ClubState extends State<ClubShell> {
  int index = 0;
  String? err;
  bool loading = false;
  @override
  void initState() {
    super.initState();
    if ((widget.me['user']?['name'] ?? '').toString().isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(profile());
      });
    }
  }

  void selectTab(int i) {
    setState(() => index = i);
    if (i == 0 || i == 2 || i == 3) unawaited(action(widget.refresh));
  }

  String t(String a, String b) => widget.kk ? b : a;
  Json get user => Map<String, dynamic>.from(widget.me['user'] ?? {});
  Json? get member => widget.me['membership'] == null
      ? null
      : Map<String, dynamic>.from(widget.me['membership']);
  Json? get next => widget.me['upcoming'] == null
      ? null
      : Map<String, dynamic>.from(widget.me['upcoming']);
  Future<void> action(Future<void> Function() f) async {
    if (loading) return;
    final session = widget.api.token;
    setState(() => loading = true);
    try {
      await f();
    } catch (e) {
      if (!mounted || widget.api.token != session) return;
      if (e is ApiError && e.status == 401) {
        await widget.onExpired();
      } else if (mounted) {
        setState(() => err = readableError(e, widget.kk));
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final titles = [
      t(
        'Привет, ${user['name'] ?? t('игрок', 'ойыншы')}!',
        'Сәлем, ${user['name'] ?? 'ойыншы'}!',
      ),
      t('Бронирование', 'Брондау'),
      t('Мой абонемент', 'Абонементім'),
      t('Мои бонусы', 'Бонустарым'),
    ];
    return Scaffold(
      backgroundColor: ink,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'PADEL SAI',
                          style: TextStyle(
                            fontSize: 23,
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -.8,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: inbox,
                        icon: const Icon(
                          Icons.notifications_none,
                          color: Colors.white,
                        ),
                      ),
                      IconButton(
                        onPressed: profile,
                        icon: const Icon(
                          Icons.account_circle_outlined,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    titles[index],
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 29,
                      letterSpacing: -1.1,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                child: Container(
                  color: cream,
                  child: IndexedStack(
                    index: index,
                    children: [
                      home(),
                      BookingPage(
                        api: widget.api,
                        store: widget.store,
                        kk: widget.kk,
                        onBooked: widget.refresh,
                        onExpired: widget.onExpired,
                      ),
                      MembershipPage(
                        api: widget.api,
                        member: member,
                        name: user['name'] ?? '',
                        kk: widget.kk,
                        onExpired: widget.onExpired,
                      ),
                      BonusPage(
                        api: widget.api,
                        balance: widget.me['bonusBalance'] ?? 0,
                        kk: widget.kk,
                        onExpired: widget.onExpired,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (err != null)
              Material(
                color: cream,
                child: ListTile(
                  dense: true,
                  title: Text(err!, style: const TextStyle(color: Colors.red)),
                  trailing: IconButton(
                    onPressed: () => setState(() => err = null),
                    icon: const Icon(Icons.close),
                  ),
                ),
              ),
            if (loading)
              const LinearProgressIndicator(color: lime, backgroundColor: ink),
            SafeArea(
              top: false,
              child: Row(
                children: List.generate(
                  4,
                  (i) => Expanded(
                    child: InkWell(
                      onTap: () => selectTab(i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              [
                                Icons.home_outlined,
                                Icons.calendar_today_outlined,
                                Icons.credit_card,
                                Icons.card_giftcard,
                              ][i],
                              color: i == index ? lime : Colors.white,
                              size: 25,
                            ),
                            const SizedBox(height: 5),
                            Text(
                              [
                                t('Главная', 'Басты'),
                                t('Бронь', 'Бронь'),
                                t('Карта', 'Карта'),
                                t('Бонусы', 'Бонус'),
                              ][i],
                              style: TextStyle(
                                color: i == index ? lime : Colors.white,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget home() => RefreshIndicator(
    onRefresh: () => action(widget.refresh),
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(13, 0, 13, 18),
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: AspectRatio(
            aspectRatio: 1.56,
            child: Image.asset('assets/court.png', fit: BoxFit.cover),
          ),
        ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: () => setState(() => index = 1),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  t('Забронировать корт', 'Кортты брондау'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SoftTile(
          icon: Icons.event_outlined,
          title: t('Ближайшая игра', 'Келесі ойын'),
          sub: next == null
              ? t('Нет предстоящих игр', 'Алдағы ойын жоқ')
              : '${dmy(next!['starts_at'])} · ${hm(next!['starts_at'])}\n${next!['court_name']}',
          onTap: () => selectTab(1),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: SoftTile(
                icon: Icons.confirmation_number_outlined,
                title: t('Абонемент', 'Абонемент'),
                sub: member == null
                    ? t('Не активен', 'Белсенді емес')
                    : member!['remaining'] == null
                    ? t('Безлимит', 'Шектеусіз')
                    : member!['limit_type'] == 'minutes'
                    ? t(
                        '${member!['remaining']} из ${member!['allowance']} мин',
                        '${member!['remaining']} / ${member!['allowance']} мин',
                      )
                    : t(
                        '${member!['remaining']} из ${member!['allowance']} игр',
                        '${member!['remaining']} / ${member!['allowance']} ойын',
                      ),
                onTap: () => selectTab(2),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SoftTile(
                icon: Icons.card_giftcard,
                title: t('Бонусы', 'Бонус'),
                sub: grouped(widget.me['bonusBalance']),
                onTap: () => selectTab(3),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        if ((widget.me['club']?['address'] ?? '').toString().isNotEmpty)
          Text(
            '${widget.me['club']['address']}  ·  ${widget.me['club']['contact']}',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.black54),
          ),
      ],
    ),
  );
  Future<void> profile() async {
    final controller = TextEditingController(text: user['name'] ?? '');
    final needsName = controller.text.trim().isEmpty;
    bool lang = widget.kk;
    final navigator = Navigator.of(context);
    final route = ModalBottomSheetRoute<String>(
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      isScrollControlled: true,
      isDismissible: !needsName,
      enableDrag: !needsName,
      backgroundColor: cream,
      builder: (c) => StatefulBuilder(
        builder: (c, ss) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              22,
              24,
              MediaQuery.of(c).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    t('Профиль', 'Профиль'),
                    style: const TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(user['phone'] ?? ''),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    decoration: InputDecoration(labelText: t('Имя', 'Аты')),
                  ),
                  SwitchListTile(
                    title: Text(lang ? 'Қазақша' : 'Русский'),
                    value: lang,
                    onChanged: (v) => ss(() => lang = v),
                  ),
                  FilledButton(
                    onPressed: () async {
                      try {
                        await widget.api.post('me/profile', {
                          'name': controller.text,
                          'language': lang ? 'kk' : 'ru',
                        });
                        widget.changeLanguage(lang);
                        await widget.refresh();
                        if (c.mounted) Navigator.pop(c);
                      } catch (e) {
                        if (c.mounted) {
                          ScaffoldMessenger.of(c).showSnackBar(
                            SnackBar(
                              content: Text(readableError(e, widget.kk)),
                            ),
                          );
                        }
                      }
                    },
                    child: Text(t('Сохранить', 'Сақтау')),
                  ),
                  if (PushRegistrar.enabled)
                    TextButton(
                      onPressed: () async {
                        final ok = await widget.enablePush();
                        if (c.mounted) {
                          ScaffoldMessenger.of(c).showSnackBar(
                            SnackBar(
                              content: Text(
                                ok
                                    ? t(
                                        'Уведомления подключены',
                                        'Хабарландыру қосылды',
                                      )
                                    : t(
                                        'Не удалось подключить. Проверьте разрешения и повторите.',
                                        'Рұқсаттарды тексеріп, қайталаңыз.',
                                      ),
                              ),
                            ),
                          );
                        }
                      },
                      child: Text(
                        t('Включить уведомления', 'Хабарландыру қосу'),
                      ),
                    ),
                  TextButton(
                    onPressed: () => showClubLinks(c, widget.api, widget.kk),
                    child: Text(t('Условия и политика', 'Шарттар мен саясат')),
                  ),
                  TextButton(
                    onPressed: () => showClubLinks(
                      c,
                      widget.api,
                      widget.kk,
                      supportOnly: true,
                    ),
                    child: Text(t('Поддержка', 'Қолдау')),
                  ),
                  TextButton(
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: c,
                        builder: (d) => AlertDialog(
                          title: Text(
                            t(
                              'Запросить удаление аккаунта?',
                              'Аккаунтты жоюды сұрау?',
                            ),
                          ),
                          content: Text(
                            t(
                              'Запрос отправится клубу. Вы выйдете из приложения.',
                              'Сұраныс клубқа жіберіледі. Қосымшадан шығасыз.',
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(d, false),
                              child: Text(t('Нет', 'Жоқ')),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(d, true),
                              child: Text(t('Да', 'Иә')),
                            ),
                          ],
                        ),
                      );
                      if (ok == true) {
                        try {
                          await widget.api.post('me/delete', {});
                          if (c.mounted) Navigator.pop(c, 'expired');
                        } catch (e) {
                          if (c.mounted) {
                            ScaffoldMessenger.of(c).showSnackBar(
                              SnackBar(
                                content: Text(readableError(e, widget.kk)),
                              ),
                            );
                          }
                        }
                      }
                    },
                    child: Text(
                      t('Запросить удаление аккаунта', 'Аккаунтты жоюды сұрау'),
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(c, 'logout'),
                    child: Text(t('Выйти', 'Шығу')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    String? result;
    try {
      result = await navigator.push(route);
      await route.completed;
    } finally {
      controller.dispose();
    }
    if (!mounted) return;
    if (result == 'logout') await widget.logout();
    if (result == 'expired') await widget.onExpired();
  }

  Future<void> inbox() => action(() async {
    final session = widget.api.token;
    final items = List<dynamic>.from(await widget.api.get('me/inbox'));
    if (!mounted || widget.api.token != session) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: cream,
      builder: (c) => SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              t('Уведомления', 'Хабарландыру'),
              style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
            ),
            if (items.isEmpty)
              Text(t('Пока нет уведомлений', 'Хабарландыру жоқ')),
            for (final item in items)
              ListTile(
                leading: const Icon(Icons.notifications_none),
                title: Text(
                  {
                        'booking_confirmed': t(
                          'Бронь подтверждена',
                          'Бронь расталды',
                        ),
                        'booking_cancelled': t(
                          'Бронь отменена',
                          'Бронь жойылды',
                        ),
                        'booking_reminder': t('Скоро игра', 'Ойын жақында'),
                        'booking_no_show': t(
                          'Отмечена неявка',
                          'Келмегені белгіленді',
                        ),
                        'membership_expiring': t(
                          'Абонемент скоро истечёт',
                          'Абонемент мерзімі аяқталады',
                        ),
                        'bonus_earned': t('Начислены бонусы', 'Бонус берілді'),
                      }[item['kind']] ??
                      t('Новое событие', 'Жаңа оқиға'),
                ),
                subtitle: Text(dmy(item['created_at'])),
              ),
          ],
        ),
      ),
    );
    if (widget.api.token == session) await widget.api.post('me/inbox/read', {});
  });
}

class SoftTile extends StatelessWidget {
  final IconData icon;
  final String title, sub;
  final VoidCallback? onTap;
  const SoftTile({
    super.key,
    required this.icon,
    required this.title,
    required this.sub,
    this.onTap,
  });
  @override
  Widget build(BuildContext c) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(17),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      decoration: BoxDecoration(
        color: tile,
        borderRadius: BorderRadius.circular(17),
      ),
      child: Row(
        children: [
          Icon(icon, size: 28, color: ink),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(sub, style: const TextStyle(fontSize: 14)),
              ],
            ),
          ),
          if (onTap != null) const Icon(Icons.chevron_right, size: 18),
        ],
      ),
    ),
  );
}

class BookingPage extends StatefulWidget {
  final ClubApi api;
  final SessionStore store;
  final bool kk;
  final Future<void> Function() onBooked, onExpired;
  const BookingPage({
    super.key,
    required this.api,
    required this.store,
    required this.kk,
    required this.onBooked,
    required this.onExpired,
  });
  @override
  State<BookingPage> createState() => _BookingPageState();
}

class _BookingPageState extends State<BookingPage> {
  DateTime day = DateTime.now().toUtc().add(const Duration(hours: 5));
  List<dynamic> slots = [], bookings = [];
  Json? selected, pending;
  bool busy = false, submitting = false;
  String? error;
  String? court, courtType;
  int generation = 0;
  String t(String a, String b) => widget.kk ? b : a;
  @override
  void initState() {
    super.initState();
    unawaited(restore());
  }

  Future<void> restore() async {
    final p = await widget.store.read('pending_booking');
    if (p != null) {
      try {
        pending = Map<String, dynamic>.from(jsonDecode(p));
      } catch (_) {
        await widget.store.write('pending_booking', null);
      }
    }
    if (mounted) await load();
  }

  Future<void> load() async {
    final g = ++generation;
    setState(() => busy = true);
    try {
      final result = await widget.api.get('slots?date=${ymd(day)}');
      final own = await widget.api.get('bookings');
      if (!mounted || g != generation) return;
      setState(() {
        slots = List<dynamic>.from(result);
        bookings = List<dynamic>.from(own);
        error = null;
        if (selected != null &&
            !slots.any(
              (s) =>
                  s['court_id'] == selected!['court_id'] &&
                  s['starts_at'] == selected!['starts_at'],
            )) {
          selected = null;
        }
      });
      if (pending != null &&
          bookings.any((b) => b['request_key'] == pending!['requestKey'])) {
        await widget.store.write('pending_booking', null);
        if (mounted) setState(() => pending = null);
      }
    } catch (e) {
      if (e is ApiError && e.status == 401) {
        await widget.onExpired();
      } else if (mounted && g == generation) {
        setState(() => error = readableError(e, widget.kk));
      }
    } finally {
      if (mounted && g == generation) setState(() => busy = false);
    }
  }

  Future<void> submit() async {
    if (submitting || (selected == null && pending == null)) return;
    setState(() {
      submitting = true;
      error = null;
    });
    try {
      if (pending != null) {
        final own = List<dynamic>.from(await widget.api.get('bookings'));
        if (own.any((b) => b['request_key'] == pending!['requestKey'])) {
          await widget.store.write('pending_booking', null);
          if (mounted) {
            setState(() {
              pending = null;
              selected = null;
            });
          }
          await load();
          await widget.onBooked();
          return;
        }
      }
      pending ??= {
        'courtId': selected!['court_id'],
        'startsAt': selected!['starts_at'],
        'priceKzt': selected!['price_kzt'],
        'requestKey': const Uuid().v4(),
      };
      await widget.store.write('pending_booking', jsonEncode(pending));
      await widget.api.post('bookings', pending!);
      await widget.store.write('pending_booking', null);
      if (mounted) {
        setState(() {
          selected = null;
          pending = null;
        });
      }
      await load();
      await widget.onBooked();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(t('Бронь подтверждена', 'Бронь расталды'))),
        );
      }
    } catch (e) {
      if (e is ApiError && e.status == 401) {
        await widget.onExpired();
      } else {
        if (e is ApiError && (e.status == 400 || e.status == 409)) {
          await widget.store.write('pending_booking', null);
          if (mounted) setState(() => pending = null);
          await load();
        }
        if (mounted) setState(() => error = readableError(e, widget.kk));
      }
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  Future<void> cancel(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('Отменить бронь?', 'Броньды жою?')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('Нет', 'Жоқ')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('Да', 'Иә')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.api.post('bookings/$id/cancel', {});
      await load();
      await widget.onBooked();
    } catch (e) {
      if (e is ApiError && e.status == 401) {
        await widget.onExpired();
      } else if (mounted) {
        setState(() => error = readableError(e, widget.kk));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = slots.map((s) => s['court_id'] as String).toSet();
    final courts = c
        .map((id) => slots.firstWhere((s) => s['court_id'] == id))
        .toList();
    final types = courts.map((c) => c['type'].toString()).toSet().toList()
      ..sort();
    final visibleCourts = courts
        .where((c) => courtType == null || c['type'] == courtType)
        .toList();
    final now = DateTime.now().toUtc().add(const Duration(hours: 5));
    final names = widget.kk
        ? ['Дс', 'Сс', 'Ср', 'Бс', 'Жм', 'Сб', 'Жс']
        : ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(18, 26, 18, 14),
              children: [
                SizedBox(
                  height: 76,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: 31,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (ctx, i) {
                      final d = now.add(Duration(days: i)),
                          active = ymd(day) == ymd(d);
                      return SizedBox(
                        width: 95,
                        child: InkWell(
                          onTap: submitting || pending != null
                              ? null
                              : () {
                                  setState(() {
                                    day = d;
                                    selected = null;
                                    court = null;
                                    courtType = null;
                                  });
                                  unawaited(load());
                                },
                          borderRadius: BorderRadius.circular(15),
                          child: Container(
                            decoration: BoxDecoration(
                              color: active ? lime : tile,
                              borderRadius: BorderRadius.circular(15),
                            ),
                            alignment: Alignment.center,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  names[d.weekday - 1],
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '${d.day}',
                                  style: const TextStyle(
                                    fontSize: 28,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 18),
                if (types.length > 1) ...[
                  DropdownButtonFormField<String>(
                    key: ValueKey(courtType),
                    initialValue: types.contains(courtType) ? courtType : '',
                    items: [
                      DropdownMenuItem(
                        value: '',
                        child: Text(t('Все типы', 'Барлық түрлер')),
                      ),
                      for (final type in types)
                        DropdownMenuItem(value: type, child: Text(type)),
                    ],
                    onChanged: pending != null
                        ? null
                        : (v) => setState(() {
                            courtType = v == null || v.isEmpty ? null : v;
                            court = null;
                            selected = null;
                          }),
                    decoration: InputDecoration(
                      labelText: t('Тип корта', 'Корт түрі'),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Material(
                  color: tile,
                  borderRadius: BorderRadius.circular(15),
                  child: SwitchListTile(
                    value: court == null,
                    onChanged: pending != null
                        ? null
                        : (v) => setState(
                            () => court = v || visibleCourts.isEmpty
                                ? null
                                : visibleCourts.first['court_id'],
                          ),
                    title: Text(
                      t('Все корты', 'Барлық корттар'),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    activeThumbColor: lime,
                  ),
                ),
                if (court != null)
                  DropdownButtonFormField<String>(
                    initialValue: c.contains(court) ? court : null,
                    items: [
                      for (final s in visibleCourts)
                        DropdownMenuItem(
                          value: s['court_id'],
                          child: Text(s['name']),
                        ),
                    ],
                    onChanged: pending != null
                        ? null
                        : (v) => setState(() => court = v),
                    decoration: InputDecoration(labelText: t('Корт', 'Корт')),
                  ),
                const SizedBox(height: 10),
                const Divider(),
                if (busy) const LinearProgressIndicator(color: lime),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      error!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                if (!busy && slots.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      t(
                        'На выбранную дату нет свободного времени.',
                        'Таңдалған күні бос уақыт жоқ.',
                      ),
                    ),
                  ),
                for (final courtRow in visibleCourts.where(
                  (s) => court == null || s['court_id'] == court,
                )) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Text(
                      '${courtRow['name']} · ${courtRow['type']}',
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  LayoutBuilder(
                    builder: (ctx, box) {
                      final filtered = slots
                          .where((s) => s['court_id'] == courtRow['court_id'])
                          .toList();
                      return Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: filtered.map((s) {
                          final active =
                              selected?['court_id'] == s['court_id'] &&
                              selected?['starts_at'] == s['starts_at'];
                          return SizedBox(
                            width: (box.maxWidth - 8) / 2,
                            child: InkWell(
                              onTap: submitting || pending != null
                                  ? null
                                  : () => setState(
                                      () => selected =
                                          Map<String, dynamic>.from(s),
                                    ),
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: active ? lime : tile,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 13,
                                ),
                                child: Column(
                                  children: [
                                    Text(
                                      hm(s['starts_at']),
                                      style: const TextStyle(
                                        fontSize: 23,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      money(s['price_kzt']),
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),
                ],
                const SizedBox(height: 24),
                Text(
                  t('Мои записи', 'Жазбаларым'),
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (bookings.isEmpty)
                  Text(t('Пока нет записей', 'Жазбалар жоқ')),
                for (final b in bookings.take(20))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Container(
                      decoration: BoxDecoration(
                        color: tile,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      padding: const EdgeInsets.all(13),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${b['court_name']} · ${dmy(b['starts_at'])} ${hm(b['starts_at'])}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          Text(
                            '${{'confirmed': t('Подтверждена', 'Расталды'), 'visited': t('Посещена', 'Қатысты'), 'cancelled': t('Отменена', 'Жойылды'), 'no_show': t('Неявка', 'Келмеді')}[b['status']] ?? b['status']} · ${money(b['price_kzt'])}',
                          ),
                          Text(
                            b['refunded_at'] != null
                                ? t('Возврат подтверждён', 'Қайтарым расталды')
                                : b['paid_at'] != null
                                ? t('Оплачено', 'Төленген')
                                : t('Не оплачено', 'Төленбеген'),
                          ),
                          if (b['status'] == 'confirmed' &&
                              b['paid_at'] == null)
                            TextButton(
                              onPressed: () => cancel(b['id']),
                              child: Text(t('Отменить', 'Бас тарту')),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (pending != null)
                Text(
                  t(
                    'Запрос уже отправлялся. Повтор безопасен.',
                    'Сұраныс жіберілген. Қайталау қауіпсіз.',
                  ),
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              if (selected != null)
                Text(
                  '${t('Итого', 'Барлығы')}: ${money(selected!['price_kzt'])}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
              FilledButton(
                onPressed: submitting || selected == null && pending == null
                    ? null
                    : submit,
                child: Text(
                  submitting
                      ? t('Подтверждаем…', 'Расталуда…')
                      : pending != null
                      ? t(
                          'Проверить / повторить бронь',
                          'Броньды тексеру / қайталау',
                        )
                      : t('Подтвердить бронь', 'Броньды растау'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class MembershipPage extends StatefulWidget {
  final ClubApi api;
  final Json? member;
  final String name;
  final bool kk;
  final Future<void> Function() onExpired;
  const MembershipPage({
    super.key,
    required this.api,
    required this.member,
    required this.name,
    required this.kk,
    required this.onExpired,
  });
  @override
  State<MembershipPage> createState() => _MembershipPageState();
}

class _MembershipPageState extends State<MembershipPage> {
  String? code, error;
  DateTime? expiry;
  Timer? timer;
  bool busy = false;
  String t(String a, String b) => widget.kk ? b : a;
  Future<void> qr() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final r = await widget.api.post('me/qr', {});
      if (!mounted) return;
      timer?.cancel();
      setState(() {
        code = r['qr'];
        expiry = DateTime.parse(r['expiresAt']);
        error = null;
      });
      timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) return;
        if (expiry!.isBefore(DateTime.now())) {
          timer.cancel();
          setState(() => code = null);
        } else {
          setState(() {});
        }
      });
    } catch (e) {
      if (e is ApiError && e.status == 401) {
        await widget.onExpired();
      } else if (mounted) {
        setState(() => error = readableError(e, widget.kk));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.member;
    final active = m?['active'] == true;
    final remaining = m?['remaining'];
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          constraints: const BoxConstraints(minHeight: 315),
          decoration: BoxDecoration(
            color: ink,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                bottom: -20,
                left: -20,
                right: -20,
                height: 165,
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(22),
                  ),
                  child: ShaderMask(
                    shaderCallback: (bounds) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Colors.white, Colors.white],
                      stops: [0, .38, 1],
                    ).createShader(bounds),
                    blendMode: BlendMode.dstIn,
                    child: Image.asset(
                      'assets/club_card_wide.png',
                      fit: BoxFit.cover,
                      alignment: Alignment.bottomLeft,
                    ),
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'PADEL SAI',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 22,
                              ),
                            ),
                            const SizedBox(height: 9),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: active ? lime : tile,
                                borderRadius: BorderRadius.circular(24),
                              ),
                              child: Text(
                                active
                                    ? t('Активен', 'Белсенді')
                                    : t('Не активен', 'Белсенді емес'),
                                style: const TextStyle(
                                  color: ink,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 130,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (code != null)
                              Container(
                                color: Colors.white,
                                padding: const EdgeInsets.all(5),
                                child: QrImageView(
                                  data: code!,
                                  size: 118,
                                  backgroundColor: Colors.white,
                                ),
                              )
                            else
                              FilledButton(
                                onPressed: busy ? null : qr,
                                child: Text(t('Получить QR', 'QR алу')),
                              ),
                            const SizedBox(height: 7),
                            Text(
                              code == null
                                  ? t('Для входа', 'Кіру үшін')
                                  : t(
                                      'Покажите QR\nна входе',
                                      'Кіргенде QR\nкөрсетіңіз',
                                    ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (code != null)
                              Text(
                                '${expiry!.difference(DateTime.now()).inSeconds.clamp(0, 90)} с',
                                style: const TextStyle(color: lime),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 35),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SoftTile(
          icon: Icons.confirmation_number_outlined,
          title: m == null
              ? t('Нет абонемента', 'Абонемент жоқ')
              : remaining == null
              ? t('Безлимит', 'Шектеусіз')
              : m['limit_type'] == 'minutes'
              ? t(
                  'Осталось $remaining из ${m['allowance']} мин',
                  '${m['allowance']} мин ішінен $remaining қалды',
                )
              : t(
                  'Осталось $remaining из ${m['allowance']} игр',
                  '${m['allowance']} ойынның $remaining қалды',
                ),
          sub: m == null
              ? t('Обратитесь на ресепшен', 'Ресепшенге хабарласыңыз')
              : t(
                  m['valid_from'] != null
                      ? 'С ${dmy(m['valid_from'])} до ${dmy(m['valid_until'])}'
                      : 'Действует до ${dmy(m['valid_until'])}',
                  m['valid_from'] != null
                      ? '${dmy(m['valid_from'])} – ${dmy(m['valid_until'])}'
                      : '${dmy(m['valid_until'])} дейін',
                ),
        ),
        if (code != null)
          TextButton(
            onPressed: busy ? null : qr,
            child: Text(t('Обновить QR', 'QR жаңарту')),
          ),
        if (error != null)
          Text(error!, style: const TextStyle(color: Colors.red)),
        const SizedBox(height: 14),
        Text(
          t(
            'QR проверяется сотрудником онлайн. Если телефон разрядился, назовите номер на ресепшене.',
            'QR онлайн тексеріледі. Телефон өшсе, ресепшенде нөмірді айтыңыз.',
          ),
          style: const TextStyle(color: Colors.black54),
        ),
      ],
    );
  }
}

class BonusPage extends StatefulWidget {
  final ClubApi api;
  final int balance;
  final bool kk;
  final Future<void> Function() onExpired;
  const BonusPage({
    super.key,
    required this.api,
    required this.balance,
    required this.kk,
    required this.onExpired,
  });
  @override
  State<BonusPage> createState() => _BonusPageState();
}

class _BonusPageState extends State<BonusPage> {
  Json? data;
  String? error;
  String t(String a, String b) => widget.kk ? b : a;
  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  @override
  void didUpdateWidget(covariant BonusPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.balance != widget.balance) unawaited(load());
  }

  Future<void> load() async {
    try {
      final r = await widget.api.get('me/bonuses');
      if (mounted) setState(() => data = Map<String, dynamic>.from(r));
    } catch (e) {
      if (e is ApiError && e.status == 401) {
        await widget.onExpired();
      } else if (mounted) {
        setState(() => error = readableError(e, widget.kk));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = List<dynamic>.from(data?['history'] ?? []),
        bal = data?['balance'] ?? widget.balance;
    final rules = data?['settings'];
    String rulePercent(dynamic x) =>
        ((x as num) / 100).toStringAsFixed((x % 100) == 0 ? 0 : 2);
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(15),
        children: [
          Container(
            height: 177,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: ink,
              borderRadius: BorderRadius.circular(21),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  right: -20,
                  bottom: -20,
                  top: -20,
                  width: 210,
                  child: ClipRRect(
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(21),
                    ),
                    child: ShaderMask(
                      shaderCallback: (bounds) => const LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [Colors.transparent, Colors.white],
                        stops: [0, .66],
                      ).createShader(bounds),
                      blendMode: BlendMode.dstIn,
                      child: Image.asset(
                        'assets/net.png',
                        fit: BoxFit.cover,
                        alignment: Alignment.centerRight,
                      ),
                    ),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t('Доступно', 'Қолжетімді'),
                      style: const TextStyle(color: Colors.white, fontSize: 18),
                    ),
                    Text(
                      grouped(bal),
                      style: const TextStyle(
                        color: lime,
                        fontWeight: FontWeight.w900,
                        fontSize: 66,
                        height: 1.1,
                        letterSpacing: -2,
                      ),
                    ),
                    Text(
                      t('бонусов', 'бонус'),
                      style: const TextStyle(color: Colors.white, fontSize: 22),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: () => showDialog(
              context: context,
              builder: (c) => AlertDialog(
                title: Text(t('Использовать бонусы', 'Бонустарды пайдалану')),
                content: Text(
                  t(
                        'Назовите номер телефона на ресепшене. Сотрудник уточнит доступное списание по правилам клуба; бонусы не являются денежным балансом.',
                        'Ресепшенде телефон нөміріңізді айтыңыз. Қызметкер клуб ережелері бойынша бонустарды есептейді. Бонус ақша емес.',
                      ) +
                      (rules is Map && rules['configured'] == true
                          ? t(
                              '\n\nНачисление: ${rulePercent(rules['bonus_rate_bps'])}%\nЛимит списания: ${rulePercent(rules['bonus_redeem_max_bps'])}%\nСрок: ${rules['bonus_validity_days']} дней',
                              '\n\nЕсептеу: ${rulePercent(rules['bonus_rate_bps'])}%\nЕсептен шығару лимиті: ${rulePercent(rules['bonus_redeem_max_bps'])}%\nМерзімі: ${rules['bonus_validity_days']} күн',
                            )
                          : ''),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('OK'),
                  ),
                ],
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    t('Использовать бонусы', 'Бонустарды қолдану'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
          const SizedBox(height: 28),
          Text(
            t('История', 'Тарих'),
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 24),
          ),
          const SizedBox(height: 12),
          if (error != null)
            Text(error!, style: const TextStyle(color: Colors.red)),
          if (data == null && error == null)
            const LinearProgressIndicator(color: lime),
          if (data != null && list.isEmpty)
            Text(t('Операций пока нет', 'Операциялар жоқ')),
          for (final item in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: tile,
                borderRadius: BorderRadius.circular(16),
                child: ListTile(
                  leading: const Icon(Icons.event_outlined),
                  title: Text(
                    {
                          'earn': t('Посещение клуба', 'Клубқа бару'),
                          'redeem': t('Бронирование', 'Брондау'),
                          'expiry': t('Срок истёк', 'Мерзімі өтті'),
                          'reverse': t('Возврат', 'Қайтару'),
                          'adjust': t('Корректировка', 'Түзету'),
                        }[item['operation']] ??
                        t('Операция', 'Операция'),
                  ),
                  subtitle: Text(dmy(item['created_at'])),
                  trailing: Text(
                    '${item['delta'] > 0 ? '+' : ''}${grouped(item['delta'])}',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: item['delta'] > 0 ? const Color(0xff087c27) : ink,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
