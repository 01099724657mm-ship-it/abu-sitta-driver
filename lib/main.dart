import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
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
          scaffoldBackgroundColor: const Color(0xFFF6F2EC),
          appBarTheme: const AppBarTheme(
            backgroundColor: brandRed,
            foregroundColor: Colors.white,
            elevation: 0,
            centerTitle: false,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(22)),
            ),
          ),
          cardTheme: CardThemeData(
            elevation: 0,
            color: Colors.white,
            margin: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: Colors.brown.withValues(alpha: .08)),
            ),
          ),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: Colors.brown.withValues(alpha: .2)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: Colors.brown.withValues(alpha: .2)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: brandRed, width: 1.6),
            ),
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              side: BorderSide(color: Colors.brown.withValues(alpha: .3)),
            ),
          ),
          snackBarTheme: SnackBarThemeData(
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          progressIndicatorTheme: const ProgressIndicatorThemeData(color: brandRed),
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
              Center(
                child: Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [brandRed, brandDark],
                    ),
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: [
                      BoxShadow(
                        color: brandRed.withValues(alpha: .35),
                        blurRadius: 22,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: const Icon(Icons.local_shipping_rounded,
                      size: 48, color: Colors.white),
                ),
              ),
              const SizedBox(height: 14),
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
  bool loading = true;
  String error = '';
  List<Job> jobs = [];
  double? avgRating;
  int ratingCount = 0;
  Timer? _refreshTimer;
  Timer? _locationTimer;
  bool _locationPermissionAsked = false;
  bool _sharingLocation = false;

  @override
  void initState() {
    super.initState();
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
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          error = 'تعذر تحميل الطلبات: ${_friendly(e)}';
        });
      }
    }
    // Best-effort: keep the header rating fresh, never block the list.
    try {
      final s = await DriverBackend.ratingSummary();
      if (mounted) {
        setState(() {
          avgRating = (s['average'] as num?)?.toDouble();
          ratingCount = (s['count'] as num?)?.toInt() ?? 0;
        });
      }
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

  void _openChat(Job job) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => OrderChatPage(
        orderId: job.id,
        title: job.customerName.trim().isEmpty ? 'شات العميل' : 'شات ${job.customerName.trim()}',
      ),
    ));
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
            if (avgRating != null)
              Row(
                children: [
                  const Icon(Icons.star, size: 13, color: Colors.amber),
                  const SizedBox(width: 3),
                  Text(
                    'تقييمك: $avgRating ★ ($ratingCount تقييم)',
                    style: const TextStyle(
                        fontSize: 11,
                        color: Colors.white,
                        fontWeight: FontWeight.w700),
                  ),
                ],
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'بروفايلي',
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const DriverProfilePage()),
              );
              load();
            },
            icon: const Icon(Icons.account_circle_outlined),
          ),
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
                      Row(
                        children: [
                          _statBox(
                            label: 'قيد التوصيل',
                            value: '${active.length}',
                            icon: Icons.local_shipping_rounded,
                            color: const Color(0xFF1B7A3D),
                          ),
                          const SizedBox(width: 10),
                          _statBox(
                            label: 'جاهزة للاستلام',
                            value: '${ready.length}',
                            icon: Icons.inventory_2_rounded,
                            color: brandGold,
                          ),
                          const SizedBox(width: 10),
                          _statBox(
                            label: 'تقييمك',
                            value: avgRating != null
                                ? avgRating!.toStringAsFixed(1)
                                : '-',
                            icon: Icons.star_rounded,
                            color: brandRed,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (active.isNotEmpty) ...[
                        _sectionTitle('قيد التوصيل الآن', Colors.green),
                        for (final job in active) _jobCard(job),
                      ],
                      _sectionTitle('طلبات جاهزة للاستلام', brandGold),
                      if (ready.isEmpty && incoming.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(22),
                          child: Column(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                      color: brandGold.withValues(alpha: .5),
                                      width: 2),
                                ),
                                child: const Icon(Icons.inbox_rounded,
                                    size: 40, color: brandGold),
                              ),
                              const SizedBox(height: 14),
                              const Text('مفيش طلبات دلوقتي',
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.black87)),
                              const SizedBox(height: 6),
                              const Text(
                                'أول ما العميل يطلب، الطلب هيظهر هنا فوراً.\nولو لسه بيتجهز هتشوف حالته.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.black54,
                                    height: 1.6),
                              ),
                            ],
                          ),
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

  Widget _statBox({
    required String label,
    required String value,
    required IconData icon,
    required Color color,
  }) =>
      Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.brown.withValues(alpha: .08)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(value,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: color,
                            height: 1.1)),
                    Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Colors.brown[400])),
                  ],
                ),
              ),
            ],
          ),
        ),
      );

  Widget _sectionTitle(String text, Color color) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 12, 2, 8),
        child: Row(
          children: [
            Container(
              width: 4,
              height: 18,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Text(text,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: color)),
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
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: active
                        ? const Color(0xFF1B7A3D).withValues(alpha: .1)
                        : incoming
                            ? brandRed.withValues(alpha: .1)
                            : brandGold.withValues(alpha: .14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    active
                        ? Icons.local_shipping_rounded
                        : incoming
                            ? Icons.notifications_active_rounded
                            : Icons.inventory_2_rounded,
                    size: 20,
                    color: active
                        ? const Color(0xFF1B7A3D)
                        : incoming
                            ? brandRed
                            : brandGold,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(job.id,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontWeight: FontWeight.w900, fontSize: 14)),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: active
                        ? const Color(0xFF1B7A3D).withValues(alpha: .12)
                        : incoming
                            ? brandRed.withValues(alpha: .1)
                            : brandGold.withValues(alpha: .18),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${job.total} ج.م',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                        color: active
                            ? const Color(0xFF1B7A3D)
                            : incoming
                                ? brandRed
                                : Colors.brown[700]),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: active
                        ? Colors.green.withValues(alpha: .12)
                        : incoming
                            ? brandRed.withValues(alpha: .1)
                            : brandGold.withValues(alpha: .16),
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
                if (active) ...[
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    onPressed: () => _openChat(job),
                    icon: const Icon(Icons.chat_bubble_outline, size: 16),
                    label: const Text('شات', style: TextStyle(fontSize: 12)),
                  ),
                ],
                const Spacer(),
                FilledButton.icon(
                  onPressed: active
                      ? () => complete(job)
                      : incoming
                          ? null
                          : () => accept(job),
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        active ? brandRed : const Color(0xFF1B7A3D),
                    disabledBackgroundColor: Colors.brown.withValues(alpha: .12),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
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

/// Full conversation between the driver and the customer about one order.
/// Supports text and photos (camera or gallery). New messages are pulled
/// every 4 seconds; incoming customer messages also arrive as FCM pushes.
class OrderChatPage extends StatefulWidget {
  const OrderChatPage({super.key, required this.orderId, required this.title});

  final String orderId;
  final String title;

  @override
  State<OrderChatPage> createState() => _OrderChatPageState();
}

class _OrderChatPageState extends State<OrderChatPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  Timer? _poll;
  List<Map<String, dynamic>> _messages = [];
  bool _loading = true;
  String _error = '';
  bool _sending = false;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _refresh();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final rows = await DriverBackend.orderChat(widget.orderId);
      if (!mounted) return;
      setState(() {
        _messages = rows;
        _loading = false;
        _error = '';
      });
      _jumpToEnd();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل الشات';
      });
    }
  }

  void _jumpToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await DriverBackend.sendChat(widget.orderId, text);
      _input.clear();
      await _refresh();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر إرسال الرسالة — حاول تاني')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendPhoto(ImageSource source) async {
    if (_uploading) return;
    setState(() => _uploading = true);
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        imageQuality: 60,
        maxWidth: 1600,
      );
      if (picked == null) return;
      final url = await DriverBackend.uploadChatImage(picked.path);
      await DriverBackend.sendChat(widget.orderId, '', imageUrl: url);
      await _refresh();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر إرسال الصورة — حاول تاني')),
        );
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  void _pickPhoto() {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('كاميرا'),
              onTap: () {
                Navigator.pop(sheetContext);
                _sendPhoto(ImageSource.camera);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_outlined),
              title: const Text('من المعرض'),
              onTap: () {
                Navigator.pop(sheetContext);
                _sendPhoto(ImageSource.gallery);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: brandRed,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title,
                style:
                    const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            Text('طلب ${widget.orderId.substring(0, 8)}',
                style: const TextStyle(fontSize: 11, color: Colors.white70)),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error.isNotEmpty && _messages.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            FilledButton(
                                onPressed: _refresh,
                                child: const Text('إعادة المحاولة')),
                          ],
                        ),
                      )
                    : _messages.isEmpty
                        ? const Center(
                            child: Text('ابدأ الشات — اكتب للعميل أي تفاصيل عن الطلب أو التوصيل.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.black54)),
                          )
                        : ListView.builder(
                            controller: _scroll,
                            padding: const EdgeInsets.all(12),
                            itemCount: _messages.length,
                            itemBuilder: (context, i) =>
                                _bubble(_messages[i]),
                          ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: _uploading ? null : _pickPhoto,
                    icon: _uploading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.photo_camera_outlined),
                    tooltip: 'صورة',
                  ),
                  Expanded(
                    child: TextField(
                      controller: _input,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: 'اكتب تفاصيل للعميل…',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(22),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  CircleAvatar(
                    backgroundColor: brandRed,
                    child: IconButton(
                      onPressed: _sending ? null : _send,
                      icon: const Icon(Icons.send, color: Colors.white, size: 19),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bubble(Map<String, dynamic> message) {
    final mine = (message['sender'] ?? '').toString() == 'driver';
    final body = (message['body'] ?? '').toString().trim();
    final imageUrl = (message['image_url'] ?? '').toString().trim();
    final time = DateTime.tryParse(
            (message['created_at'] ?? '').toString())?.toLocal();
    final timeLabel = time == null
        ? ''
        : '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    return Align(
      alignment: mine ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.78),
        decoration: BoxDecoration(
          color: mine ? Colors.green.withValues(alpha: .12) : brandGold.withValues(alpha: .16),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (imageUrl.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    imageUrl,
                    width: 220,
                    fit: BoxFit.cover,
                    loadingBuilder: (context, child, progress) =>
                        progress == null
                            ? child
                            : const SizedBox(
                                width: 220,
                                height: 140,
                                child: Center(
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2))),
                    errorBuilder: (_, __, ___) => const SizedBox(
                      width: 220,
                      height: 60,
                      child: Center(child: Text('صورة مش متاحة')),
                    ),
                  ),
                ),
              ),
            if (body.isNotEmpty)
              Text(body, style: const TextStyle(fontSize: 14, height: 1.3)),
            if (timeLabel.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(timeLabel,
                    style: const TextStyle(
                        fontSize: 10, color: Colors.black45)),
              ),
          ],
        ),
      ),
    );
  }
}

/// The driver's profile: avatar (camera/gallery), contact info and his
/// delivery stats — how many orders he delivered and his rating stars.
class DriverProfilePage extends StatefulWidget {
  const DriverProfilePage({super.key});

  @override
  State<DriverProfilePage> createState() => _DriverProfilePageState();
}

class _DriverProfilePageState extends State<DriverProfilePage> {
  bool loading = true;
  String error = '';
  Map<String, dynamic> profile = const {};
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final p = await DriverBackend.profile();
      if (mounted) {
        setState(() {
          profile = p;
          loading = false;
          error = '';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          error = 'تعذر تحميل البروفايل، حاول تاني.';
        });
      }
    }
  }

  Future<void> _changePhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('كاميرا'),
              onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_outlined),
              title: const Text('من المعرض'),
              onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || _uploading) return;
    setState(() => _uploading = true);
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1024,
        imageQuality: 85,
      );
      if (picked == null) {
        if (mounted) setState(() => _uploading = false);
        return;
      }
      final url = await DriverBackend.uploadAvatar(picked.path);
      await DriverBackend.saveAvatar(url);
      await load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('الصورة اتحدثت'),
          backgroundColor: Colors.green,
        ));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('تعذر رفع الصورة، حاول تاني'),
          backgroundColor: brandRed,
        ));
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = Theme.of(context);
    final name = (profile['name'] ?? '').toString();
    final phone = (profile['phone'] ?? '').toString();
    final avatarUrl = (profile['avatarUrl'] ?? '').toString();
    final delivered = (profile['deliveredCount'] as num?)?.toInt() ?? 0;
    final average = (profile['average'] as num?)?.toDouble();
    final ratingsCount = (profile['ratingsCount'] as num?)?.toInt() ?? 0;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: brandRed,
          foregroundColor: Colors.white,
          title: const Text('بروفايلي',
              style: TextStyle(fontWeight: FontWeight.w900)),
        ),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : error.isNotEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(error),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: load, child: const Text('إعادة المحاولة')),
                      ],
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Center(
                        child: GestureDetector(
                          onTap: _uploading ? null : _changePhoto,
                          child: Stack(
                            children: [
                              CircleAvatar(
                                radius: 52,
                                backgroundColor:
                                    pal.colorScheme.primaryContainer,
                                backgroundImage: avatarUrl.isNotEmpty
                                    ? NetworkImage(avatarUrl)
                                    : null,
                                child: avatarUrl.isEmpty
                                    ? const Icon(Icons.person, size: 52)
                                    : null,
                              ),
                              Positioned(
                                bottom: 0,
                                left: 0,
                                child: CircleAvatar(
                                  radius: 16,
                                  backgroundColor: brandRed,
                                  child: _uploading
                                      ? const SizedBox(
                                          width: 12,
                                          height: 12,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.white))
                                      : const Icon(Icons.camera_alt,
                                          size: 16, color: Colors.white),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Center(
                          child: Text('دوس على الصورة لتغييرها',
                              style: TextStyle(
                                  fontSize: 11,
                                  color: pal.colorScheme.onSurfaceVariant))),
                      const SizedBox(height: 16),
                      Center(
                        child: Text(name,
                            style: const TextStyle(
                                fontSize: 20, fontWeight: FontWeight.w900)),
                      ),
                      if (phone.isNotEmpty)
                        Center(
                          child: Text(phone,
                              style: TextStyle(
                                  fontSize: 13,
                                  color: pal.colorScheme.onSurfaceVariant)),
                        ),
                      const SizedBox(height: 20),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                  _ProfileStat(
                                    icon: Icons.local_shipping_outlined,
                                    value: '$delivered',
                                    label: 'طلب وصل',
                                  ),
                                  _ProfileStat(
                                    icon: average == null
                                        ? Icons.star_border
                                        : Icons.star,
                                    value: average == null
                                        ? '—'
                                        : average.toStringAsFixed(1),
                                    label: 'متوسط التقييم',
                                    iconColor: Colors.amber,
                                  ),
                                  _ProfileStat(
                                    icon: Icons.reviews_outlined,
                                    value: '$ratingsCount',
                                    label: 'تقييم',
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  for (var i = 1; i <= 5; i++)
                                    Icon(
                                      average != null && i <= average.round()
                                          ? Icons.star
                                          : Icons.star_border_outlined,
                                      size: 22,
                                      color: Colors.amber,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}

class _ProfileStat extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final Color? iconColor;

  const _ProfileStat({
    required this.icon,
    required this.value,
    required this.label,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 26, color: iconColor ?? brandRed),
        const SizedBox(height: 4),
        Text(value,
            style:
                const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        Text(label,
            style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ],
    );
  }
}
