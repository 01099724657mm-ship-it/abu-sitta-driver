import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'backend.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DriverBackend.initialize();
  FlutterError.onError = (details) => FlutterError.presentError(details);
  ErrorWidget.builder = (details) => const _FriendlyErrorScreen();
  await SentryFlutter.init(
    (options) {
      options.dsn = 'https://8be8078bd2c16e2edcdfd085716435e6@o4512597450227712.ingest.us.sentry.io/4512597487517696';
      options.environment = 'production';
      options.tracesSampleRate = 0.1;
    },
    appRunner: () async => runApp(DriverApp(await SharedPreferences.getInstance())),
  );
}

/// Shown instead of the grey error box when a widget fails to build.
class _FriendlyErrorScreen extends StatelessWidget {
  const _FriendlyErrorScreen();

  @override
  Widget build(BuildContext context) {
    return const Material(
      color: Color(0xFF0F0808),
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline_rounded, color: Color(0xFFD93A3F), size: 52),
              SizedBox(height: 18),
              Text('حصل خطأ غير متوقع',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: Color(0xFFF6EFE7))),
              SizedBox(height: 8),
              Text('اقفل التطبيق وافتحه من جديد.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: Color(0xFFBBAFA4))),
            ],
          ),
        ),
      ),
    );
  }
}

const brandRed = Color(0xFFD12B2B);
const brandDark = Color(0xFF7A1A1A);
const brandGold = Color(0xFFD4A03A);
const brandCream = Color(0xFFF5F1EC);

class DriverApp extends StatelessWidget {
  final SharedPreferences prefs;
  const DriverApp(this.prefs, {super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'مندوب أبو سته',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: brandRed, secondary: brandGold),
          scaffoldBackgroundColor: brandCream,
        ),
        home: SessionGate(prefs),
      );
}

class SessionGate extends StatefulWidget {
  final SharedPreferences prefs;
  const SessionGate(this.prefs, {super.key});

  @override
  State<SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<SessionGate> {
  bool loading = true;
  String state = ''; // '', 'ok', 'pending', 'rejected', 'not_driver'
  String error = '';

  @override
  void initState() {
    super.initState();
    restoreSession();
  }

  Future<void> restoreSession() async {
    setState(() {
      loading = true;
      error = '';
    });
    try {
      state = await DriverBackend.restoreSession();
    } on TimeoutException {
      error = 'الاتصال بالخادم بطيء جداً. تحقق من الإنترنت وحاول مجدداً.';
    } catch (_) {
      error = 'تعذر التحقق من جلسة الدخول. تحقق من اتصال الإنترنت وحاول مجدداً.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (error.isNotEmpty) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(error, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(onPressed: restoreSession, child: const Text('إعادة المحاولة')),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () async {
                    try {
                      await DriverBackend.signOut().timeout(const Duration(seconds: 10));
                    } catch (_) {}
                    restoreSession();
                  },
                  child: const Text('تسجيل الخروج والمحاولة من جديد'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (state == 'ok') return JobsPage(widget.prefs);
    if (state.isNotEmpty) {
      return ApplicationStatusPage(widget.prefs, state, onDone: () {
        setState(() => state = 'pending');
      });
    }
    return LoginPage(widget.prefs);
  }
}

class LoginPage extends StatefulWidget {
  final SharedPreferences prefs;
  const LoginPage(this.prefs, {super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  bool loading = false;
  String error = '';
  final email = TextEditingController();
  final password = TextEditingController();

  Future<void> login() async {
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final state = await DriverBackend.signIn(email.text.trim(), password.text);
      if (!mounted) return;
      if (state == 'ok') {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => JobsPage(widget.prefs)),
        );
      } else {
        // pending / rejected / not_driver: the account is valid, show the
        // application page instead of the login form.
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
              builder: (_) => ApplicationStatusPage(widget.prefs, state)),
        );
      }
    } on AuthException catch (e) {
      setState(() {
        loading = false;
        error = e.message == 'email_not_confirmed'
            ? 'لم يتم تأكيد البريد الإلكتروني بعد.'
            : 'البريد الإلكتروني أو كلمة السر غلط.';
      });
    } on TimeoutException {
      setState(() {
        loading = false;
        error = 'الاتصال بالخادم بطيء. حاول تاني.';
      });
    } catch (_) {
      setState(() {
        loading = false;
        error = 'تعذر تسجيل الدخول. تحقق من الإنترنت وحاول مجدداً.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.local_shipping_rounded, size: 64, color: brandRed),
              const SizedBox(height: 8),
              const Text('مندوب أبو سته',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: brandDark)),
              const Text('أسيوط - المندوب',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: brandGold, fontWeight: FontWeight.w800)),
              const SizedBox(height: 28),
              TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'البريد الإلكتروني',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: password,
                obscureText: true,
                onSubmitted: (_) => login(),
                decoration: const InputDecoration(
                  labelText: 'كلمة السر',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              if (error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(error,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: brandRed, fontWeight: FontWeight.w700)),
                ),
              FilledButton(
                onPressed: loading ? null : login,
                style: FilledButton.styleFrom(
                  backgroundColor: brandRed,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: loading
                    ? const SizedBox(
                        width: 20, height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Text('تسجيل الدخول', style: TextStyle(fontSize: 16)),
              ),
              const SizedBox(height: 4),
              TextButton(
                onPressed: () async {
                  await Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => SignUpPage()));
                },
                child: const Text('مفيش حساب؟ سجّل كمندوب جديد',
                    style: TextStyle(fontWeight: FontWeight.w800, color: brandDark)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SignUpPage extends StatefulWidget {
  const SignUpPage({super.key});

  @override
  State<SignUpPage> createState() => _SignUpPageState();
}

class _SignUpPageState extends State<SignUpPage> {
  bool loading = false;
  String error = '';
  bool done = false;
  final name = TextEditingController();
  final phone = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();

  Future<void> submit() async {
    setState(() {
      loading = true;
      error = '';
    });
    try {
      await DriverBackend.apply(
        fullName: name.text,
        phone: phone.text,
        email: email.text,
        password: password.text,
      );
      if (!mounted) return;
      setState(() => done = true);
    } catch (e) {
      final s = e.toString();
      setState(() {
        loading = false;
        error = s.contains('email_already_registered')
            ? 'البريد ده مسجل قبل كده — سجل دخول بيه وابعت طلب الانضمام من صفحة «طلب الانضمام».'
            : s.contains('phone_already_registered')
                ? 'رقم الموبايل ده مسجل قبل كده.'
                : s.contains('password_too_short')
                    ? 'كلمة السر لازم تكون 8 حروف على الأقل.'
                    : s.contains('name_required')
                        ? 'اكتب اسمك بالكامل.'
                        : s.contains('phone_required')
                            ? 'اكتب رقم موبايل صحيح.'
                            : s.contains('email_required')
                                ? 'اكتب بريد إلكتروني صحيح.'
                                : 'تعذر إرسال الطلب. تحقق من الإنترنت وحاول مجدداً.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: brandRed,
        foregroundColor: Colors.white,
        title: const Text('تسجيل مندوب جديد',
            style: TextStyle(fontWeight: FontWeight.w900)),
      ),
      body: done
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.mark_email_read_outlined,
                        size: 60, color: Colors.green),
                    const SizedBox(height: 14),
                    const Text('تم إرسال طلب الانضمام',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                            color: brandDark)),
                    const SizedBox(height: 8),
                    const Text(
                        'هيتم مراجعة الطلب من إدارة المتجر. بعد الموافقة هتقدر تسجل دخول بالبريد وكلمة السر اللي سجلتهم.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 14, height: 1.6)),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: FilledButton.styleFrom(backgroundColor: brandRed),
                      child: const Text('رجوع لتسجيل الدخول'),
                    ),
                  ],
                ),
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: name,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'الاسم بالكامل',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: phone,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'رقم الموبايل',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'البريد الإلكتروني',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: password,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'كلمة السر (8 حروف على الأقل)',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (error.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(error,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: brandRed, fontWeight: FontWeight.w700)),
                    ),
                  FilledButton(
                    onPressed: loading ? null : submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: brandRed,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: loading
                        ? const SizedBox(
                            width: 20, height: 20,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : const Text('إرسال طلب الانضمام',
                            style: TextStyle(fontSize: 16)),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'الطلب بيوصل لإدارة المتجر وهيوافق عليه أو يرفضه.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
            ),
    );
  }
}

class ApplicationStatusPage extends StatefulWidget {
  final SharedPreferences prefs;
  final String initialState; // 'pending' | 'rejected' | 'not_driver'
  final VoidCallback? onDone;
  const ApplicationStatusPage(this.prefs, this.initialState, {super.key, this.onDone});

  @override
  State<ApplicationStatusPage> createState() => _ApplicationStatusPageState();
}

class _ApplicationStatusPageState extends State<ApplicationStatusPage> {
  bool showForm = false;
  bool loading = false;
  String error = '';
  final name = TextEditingController();
  final phone = TextEditingController();

  @override
  void initState() {
    super.initState();
    showForm = widget.initialState != 'pending';
  }

  Future<void> submit() async {
    setState(() {
      loading = true;
      error = '';
    });
    try {
      await DriverBackend.applyExisting(
        fullName: name.text,
        phone: phone.text,
      );
      if (!mounted) return;
      widget.onDone?.call();
      setState(() {
        showForm = false;
        loading = false;
      });
    } catch (e) {
      final s = e.toString();
      final staleSession = s.contains('23503') ||
          s.contains('foreign key') ||
          s.contains('sub claim') ||
          s.contains('JWT') ||
          s.contains('row-level security') ||
          s.contains('42501') ||
          s.contains('unauthorized');
      if (staleSession) {
        // The stored session points to an account that no longer exists
        // (e.g. removed by the store admin): sign out instead of failing.
        try {
          await DriverBackend.signOut().timeout(const Duration(seconds: 10));
        } catch (_) {}
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => LoginPage(widget.prefs)),
        );
        return;
      }
      setState(() {
        loading = false;
        error = s.contains('name_required')
            ? 'اكتب اسمك بالكامل.'
            : s.contains('phone_required')
                ? 'اكتب رقم موبايل صحيح.'
                : s.contains('already_staff')
                    ? 'حسابك ده موظف عندنا بالفعل.'
                    : 'تعذر إرسال الطلب. تحقق من الإنترنت وحاول مجدداً.';
      });
    }
  }

  Future<void> _logout() async {
    await DriverBackend.signOut();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => LoginPage(widget.prefs)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: brandRed,
        foregroundColor: Colors.white,
        title: const Text('طلب الانضمام كمندوب',
            style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [
          IconButton(
            tooltip: 'تسجيل الخروج',
            onPressed: _logout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: showForm
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.initialState == 'rejected') ...[
                      const Text('تم رفض طلبك السابق.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                              color: brandRed)),
                      const SizedBox(height: 4),
                      const Text('تقدر تبعت طلب من جديد:',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.black54)),
                      const SizedBox(height: 14),
                    ] else ...[
                      const Text('حسابك مسجل — عشان تبقى مندوب، ابعت طلب انضمام وهيوصل لإدارة المتجر للموافقة عليه.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 15, height: 1.6)),
                      const SizedBox(height: 14),
                    ],
                    TextField(
                      controller: name,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'الاسم بالكامل',
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: phone,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'رقم الموبايل',
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (error.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(error,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                color: brandRed, fontWeight: FontWeight.w700)),
                      ),
                    FilledButton(
                      onPressed: loading ? null : submit,
                      style: FilledButton.styleFrom(
                        backgroundColor: brandRed,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: loading
                          ? const SizedBox(
                              width: 20, height: 20,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Text('إرسال طلب الانضمام',
                              style: TextStyle(fontSize: 16)),
                    ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.hourglass_top_rounded,
                        size: 60, color: brandGold),
                    const SizedBox(height: 14),
                    const Text('طلبك في انتظار موافقة إدارة المتجر',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            color: brandDark)),
                    const SizedBox(height: 8),
                    const Text(
                        'أول ما الإدارة توافق على طلبك، سجل دخول بنفس البريد وكلمة السر وهتلاقي الطلبات الجاهزة.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 14, height: 1.6)),
                  ],
                ),
        ),
      ),
    );
  }
}

class Job {
  final String id;
  final String status;
  final int total;
  final int subtotal;
  final int deliveryFee;
  final int discount;
  final String customerName;
  final String customerPhone;
  final String addressLine;
  final String city;
  final String slot;
  final String note;
  final String paymentMethod;
  final List<String> items;

  Job(Map<String, dynamic> row)
      : id = (row['id'] ?? '').toString(),
        status = (row['status'] ?? '').toString(),
        total = (row['total'] as num?)?.toInt() ?? 0,
        subtotal = (row['subtotal'] as num?)?.toInt() ?? 0,
        deliveryFee = (row['delivery_fee'] as num?)?.toInt() ?? 0,
        discount = (row['discount'] as num?)?.toInt() ?? 0,
        customerName = (row['customer_name'] ?? '').toString(),
        customerPhone = (row['customer_phone'] ?? '').toString(),
        addressLine = (row['address_line'] ?? '').toString(),
        city = (row['address_city'] ?? '').toString(),
        slot = (row['delivery_slot'] ?? '').toString(),
        note = (row['customer_note'] ?? '').toString(),
        paymentMethod = (row['payment_method'] ?? '').toString(),
        items = ((row['items'] as List<dynamic>?) ?? [])
            .whereType<Map>()
            .map((item) {
              final name = (item['name'] ?? 'منتج').toString();
              final qty = (item['qty'] as num?)?.toInt() ?? 1;
              final unit = (item['unit'] ?? '').toString();
              return '$name × $qty${unit.isEmpty ? '' : ' $unit'}';
            })
            .toList(growable: false);

  bool get active => status == 'out_for_delivery';
  bool get canAccept => status == 'ready';
  bool get incoming =>
      status == 'received' || status == 'accepted' || status == 'preparing';

  String get statusLabel {
    switch (status) {
      case 'received':
        return 'طلب جديد';
      case 'accepted':
        return 'مقبول — بالانتظار';
      case 'preparing':
        return 'جاري التجهيز';
      case 'ready':
        return 'جاهز للاستلام';
      default:
        return 'قيد التوصيل';
    }
  }

  String get fullAddress {
    final parts = [addressLine, city].where((p) => p.trim().isNotEmpty).toList();
    return parts.join('، ');
  }
}

class JobsPage extends StatefulWidget {
  final SharedPreferences prefs;
  const JobsPage(this.prefs, {super.key});

  @override
  State<JobsPage> createState() => _JobsPageState();
}

class _JobsPageState extends State<JobsPage> {
  static final _notifications = FlutterLocalNotificationsPlugin();
  bool loading = true;
  String error = '';
  List<Job> jobs = [];
  Timer? _refreshTimer;
  Timer? _locationTimer;
  final Set<String> _seenIds = {};
  bool _locationPermissionAsked = false;
  bool _sharingLocation = false;

  @override
  void initState() {
    super.initState();
    _initNotifications();
    load();
    _refreshTimer = Timer.periodic(const Duration(seconds: 20), (_) => load());
    _locationTimer = Timer.periodic(const Duration(seconds: 15), (_) => _pushLocation());
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _locationTimer?.cancel();
    super.dispose();
  }

  Future<void> _initNotifications() async {
    try {
      await _notifications.initialize(const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ));
      await _notifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    } catch (_) {}
  }

  Future<void> load() async {
    try {
      final result = await DriverBackend.jobs();
      final fresh = result.map(Job.new).toList();
      if (mounted) {
        setState(() {
          jobs = fresh;
          loading = false;
          error = '';
        });
      }
      _notifyNewJobs(fresh);
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          error = 'تعذر تحميل الطلبات: ${_friendly(e)}';
        });
      }
    }
  }

  void _notifyNewJobs(List<Job> fresh) {
    final known = fresh.map((j) => j.id).toSet();
    final newOnes = known.difference(_seenIds);
    // Skip the very first load: those are old orders, not new ones.
    if (_seenIds.isNotEmpty && newOnes.isNotEmpty) {
      _showNewOrderNotification(newOnes.length);
    }
    _seenIds.addAll(known);
  }

  Future<void> _showNewOrderNotification(int count) async {
    try {
      await _notifications.show(
        1,
        'طلب توصيل جديد!',
        'عندك $count طلب جديد — افتح التطبيق.',
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'driver_jobs',
            'طلبات جديدة',
            channelDescription: 'تنبيه عند وجود طلبات جاهزة للتوصيل',
            importance: Importance.max,
            priority: Priority.high,
            playSound: true,
            enableVibration: true,
          ),
        ),
      );
    } catch (_) {}
  }

  String _friendly(Object e) {
    final s = e.toString();
    if (s.contains('invalid_status_transition_or_role')) {
      return 'الطلب اتغير حالته من المتجر — حدّث القايمة.';
    }
    if (s.contains('order_not_found')) return 'الطلب مش موجود.';
    if (s.contains('TimeoutException') || s.contains('Timeout')) {
      return 'الاتصال بطيء، حاول تاني.';
    }
    return 'حصل خطأ، حاول تاني.';
  }

  // ------------------------------------------------------------ accept/done

  Future<void> accept(Job job) async {
    try {
      await DriverBackend.accept(job.id);
      await _ensureLocationPermission();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('قبلت الطلب — المندوب في الطريق. مشاركة الموقع شغالة.'),
          backgroundColor: Colors.green,
        ));
      }
      await load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_friendly(e)), backgroundColor: brandRed));
      }
    }
  }

  Future<void> complete(Job job) async {
    try {
      await DriverBackend.complete(job.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('تم تسليم الطلب. شكراً لك!'),
          backgroundColor: Colors.green,
        ));
      }
      await load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_friendly(e)), backgroundColor: brandRed));
      }
    }
  }

  // ---------------------------------------------------------------- location

  Future<bool> _ensureLocationPermission() async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied && !_locationPermissionAsked) {
      _locationPermissionAsked = true;
      permission = await Geolocator.requestPermission();
    }
    return permission == LocationPermission.whileInUse ||
        permission == LocationPermission.always;
  }

  Future<void> _pushLocation() async {
    if (_sharingLocation) return;
    final active = jobs.where((j) => j.active).toList();
    if (active.isEmpty) return;
    _sharingLocation = true;
    try {
      if (!await _ensureLocationPermission()) return;
      final pos = await Geolocator.getCurrentPosition(
        locationSettings:
            const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)),
      );
      for (final job in active) {
        try {
          await DriverBackend.updateLocation(job.id, pos.latitude, pos.longitude);
        } catch (_) {}
      }
      if (mounted) setState(() {});
    } catch (_) {
    } finally {
      _sharingLocation = false;
    }
  }

  void _callCustomer(Job job) async {
    final phone = job.customerPhone.trim();
    if (phone.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: phone);
    if (await canLaunchUrl(uri)) launchUrl(uri);
  }

  void _openMap(Job job) async {
    final query = job.fullAddress.trim();
    if (query.isEmpty) return;
    final uri = Uri.parse(
        'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(query)}');
    if (await canLaunchUrl(uri)) launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  // ------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    final active = jobs.where((j) => j.active).toList();
    final ready = jobs.where((j) => j.canAccept).toList();
    final incoming = jobs.where((j) => j.incoming).toList();
    return Scaffold(
      appBar: AppBar(
        backgroundColor: brandRed,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('مندوب أبو سته', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
            Text('أسيوط - المندوب',
                style: TextStyle(fontSize: 11, color: Colors.amber[200])),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: loading ? null : load,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'تسجيل الخروج',
            onPressed: () async {
              await DriverBackend.signOut();
              if (!mounted) return;
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (_) => LoginPage(widget.prefs)),
              );
            },
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: loading && jobs.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : error.isNotEmpty && jobs.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(error, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton(onPressed: load, child: const Text('إعادة المحاولة')),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: load,
                  child: ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      if (active.isNotEmpty) ...[
                        _sectionTitle('قيد التوصيل الآن', Colors.green),
                        for (final job in active) _jobCard(job),
                      ],
                      _sectionTitle('طلبات جاهزة للاستلام', brandGold),
                      if (ready.isEmpty && incoming.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(18),
                          child: Text('مفيش طلبات دلوقتي.\nأول ما العميل يطلب، الطلب هيظهر هنا فوراً ولو لسه بيتجهز هتشوف حالته.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.black54)),
                        ),
                      for (final job in ready) _jobCard(job),
                      if (incoming.isNotEmpty) ...[
                        _sectionTitle('طلبات جديدة', brandRed),
                        for (final job in incoming) _jobCard(job),
                      ],
                    ],
                  ),
                ),
    );
  }

  Widget _sectionTitle(String text, Color color) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
        child: Row(
          children: [
            Container(width: 4, height: 18, color: color),
            const SizedBox(width: 8),
            Text(text,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: color)),
          ],
        ),
      );

  Widget _jobCard(Job job) {
    final active = job.active;
    final incoming = job.incoming;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 1.5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(job.id,
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: active
                        ? Colors.green.withValues(alpha: .15)
                        : incoming
                            ? brandRed.withValues(alpha: .12)
                            : brandGold.withValues(alpha: .2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    job.statusLabel,
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: active
                            ? Colors.green[800]
                            : incoming
                                ? brandRed
                                : Colors.brown[700]),
                  ),
                ),
                const SizedBox(width: 8),
                Text('${job.total} ج.م',
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: brandRed)),
              ],
            ),
            const SizedBox(height: 6),
            Text(job.items.join(' · '),
                style: const TextStyle(fontSize: 12, color: Colors.black87)),
            if (job.slot.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('الميعاد: ${job.slot}',
                  style: const TextStyle(fontSize: 11, color: Colors.black54)),
            ],
            if (job.fullAddress.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('العنوان: ${job.fullAddress}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            ],
            if (job.note.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('ملاحظة العميل: ${job.note}',
                  style: const TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: Colors.black54)),
            ],
            if (job.paymentMethod.contains('cash')) ...[
              const SizedBox(height: 4),
              Text('تحصيل كاش عند التسليم: ${job.total} ج.م',
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w900, color: Color(0xFF1B7A3D))),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                if (job.customerPhone.trim().isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => _callCustomer(job),
                    icon: const Icon(Icons.phone, size: 16),
                    label: const Text('اتصال', style: TextStyle(fontSize: 12)),
                  ),
                const SizedBox(width: 6),
                OutlinedButton.icon(
                  onPressed: () => _openMap(job),
                  icon: const Icon(Icons.map_outlined, size: 16),
                  label: const Text('الخريطة', style: TextStyle(fontSize: 12)),
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: active
                      ? () => complete(job)
                      : incoming
                          ? null
                          : () => accept(job),
                  style: FilledButton.styleFrom(
                    backgroundColor: active ? Colors.green : brandRed,
                  ),
                  icon: Icon(
                      active
                          ? Icons.check_circle_outline
                          : Icons.local_shipping,
                      size: 17),
                  label: Text(
                      active
                          ? 'تم التسليم'
                          : incoming
                              ? 'بالانتظار…'
                              : 'قبول الطلب',
                      style: const TextStyle(fontSize: 13)),
                ),
              ],
            ),
            if (incoming) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.hourglass_top, size: 14, color: brandRed),
                  const SizedBox(width: 4),
                  const Expanded(
                    child: Text(
                      'الطلب لسه في المتجر — زر القبول يفتح أول ما الطلب يبقى «جاهز».',
                      style: TextStyle(
                          fontSize: 11,
                          color: Colors.black54,
                          fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ],
            if (active) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.location_on, size: 14, color: Colors.green[700]),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      'موقعك بيتشارك مع العميل تلقائياً كل 15 ثانية.',
                      style: TextStyle(fontSize: 11, color: Colors.green[800], fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
