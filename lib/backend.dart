import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'fcm.dart';

/// Backend for the Abu Sitta driver app.
///
/// The driver signs in with a staff account whose `staff_members.role`
/// includes 'delivery'. Orders and their transitions reuse the live server
/// functions: driver_orders() lists the jobs, set_order_status() accepts
/// ('out_for_delivery') and completes ('delivered'), and
/// driver_update_location() publishes the driver's GPS position to the
/// customer.
class DriverBackend {
  static const _url = String.fromEnvironment('SUPABASE_URL');
  static const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  static bool get isConfigured =>
      _url.startsWith('https://') && _anonKey.isNotEmpty;

  static Future<void> initialize() async {
    if (!isConfigured) return;
    await Supabase.initialize(
      url: _url,
      anonKey: _anonKey,
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
      ),
    );
    // FCM push notifications (app id filled after Firebase registration).
    unawaited(PushNotifications.initialize(
      role: 'driver',
      apiKey: 'AIzaSyAnhLvUAO9MoErZFHvYKuqTKNZ3A9BZ3cs',
      appId: '1:483919556951:android:67bc318be8e1bc90610e12',
    ));
  }

  static SupabaseClient get client => Supabase.instance.client;

  /// Sends a new driver application: creates the account (email + password)
  /// and a pending application the store admin approves or rejects.
  static Future<void> apply({
    required String fullName,
    required String phone,
    required String email,
    required String password,
  }) async {
    if (!isConfigured) throw StateError('backend_not_configured');
    await client.rpc(
      'driver_apply',
      params: {
        'p_full_name': fullName.trim(),
        'p_phone': phone.trim(),
        'p_email': email.trim(),
        'p_password': password,
      },
    ).timeout(const Duration(seconds: 20));
  }

  /// The signed-in user's latest application status, or '' when none.
  static Future<String> applicationStatus() async {
    final user = client.auth.currentUser;
    if (user == null) return '';
    final rows = await client
        .from('driver_applications')
        .select('status')
        .eq('user_id', user.id)
        .order('created_at', ascending: false)
        .limit(1)
        .timeout(const Duration(seconds: 15));
    if (rows.isEmpty) return '';
    return ((rows.first as Map)['status'] ?? '').toString();
  }

  /// Signs in and reports what the account can do:
  /// 'ok'          -> active delivery driver, go to the jobs page
  /// 'pending'     -> application waiting for admin approval
  /// 'rejected'    -> previous application was rejected (may re-apply)
  /// 'not_driver'  -> valid account without a driver application
  static Future<String> signIn(String email, String password) async {
    if (!isConfigured) throw StateError('backend_not_configured');
    await client.auth.signInWithPassword(email: email, password: password);
    return accessState();
  }

  /// The signed-in user's driver access state (see [signIn]).
  static Future<String> accessState() async {
    final user = client.auth.currentUser;
    if (user == null) return '';
    final status = await applicationStatus();
    if (status == 'pending' || status == 'rejected') return status;
    final roles = await _staffRoles();
    return roles.contains('delivery') ? 'ok' : 'not_driver';
  }

  /// Sends a join request for the already signed-in account; re-sending
  /// after a rejection resets the application to pending.
  static Future<void> applyExisting({
    required String fullName,
    required String phone,
  }) async {
    if (!isConfigured) throw StateError('backend_not_configured');
    await client.rpc(
      'driver_apply_existing',
      params: {
        'p_full_name': fullName.trim(),
        'p_phone': phone.trim(),
      },
    ).timeout(const Duration(seconds: 20));
  }

  /// True when the restored session still has an active delivery role.
  static Future<String> restoreSession() async {
    if (!isConfigured || client.auth.currentUser == null) return '';
    try {
      return await accessState().timeout(const Duration(seconds: 20));
    } on AuthException {
      rethrow;
    }
  }

  static Future<Set<String>> _staffRoles() async {
    final user = client.auth.currentUser;
    if (user == null) throw const AuthException('authentication_required');
    final rows = await client
        .from('staff_members')
        .select('role')
        .eq('user_id', user.id)
        .eq('is_active', true)
        .timeout(const Duration(seconds: 15));
    return rows
        .map((row) => (row as Map)['role']?.toString())
        .whereType<String>()
        .toSet();
  }

  /// The driver's open jobs: orders that are ready for pickup or already
  /// out for delivery, newest activity first.
  static Future<List<Map<String, dynamic>>> jobs() async {
    if (!isConfigured) throw StateError('backend_not_configured');
    final result =
        await client.rpc('driver_orders').timeout(const Duration(seconds: 15));
    return (result as List<dynamic>)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList(growable: false);
  }

  /// The driver's rating summary (average + count) over delivered orders.
  static Future<Map<String, dynamic>> ratingSummary() async {
    if (!isConfigured) throw StateError('backend_not_configured');
    final result = await client
        .rpc('driver_rating_summary')
        .timeout(const Duration(seconds: 15));
    return Map<String, dynamic>.from(result as Map);
  }

  /// The signed-in driver's profile: name, phone, avatar and stats
  /// (delivered orders count + rating average/count).
  static Future<Map<String, dynamic>> profile() async {
    if (!isConfigured) throw StateError('backend_not_configured');
    final result = await client
        .rpc('driver_profile')
        .timeout(const Duration(seconds: 15));
    return Map<String, dynamic>.from(result as Map);
  }

  /// Persists the driver's avatar URL on his staff row.
  static Future<void> saveAvatar(String url) async {
    if (!isConfigured) throw StateError('backend_not_configured');
    await client
        .rpc('save_driver_avatar', params: {'p_url': url})
        .timeout(const Duration(seconds: 15));
  }

  /// Uploads a local image file as the driver's avatar and returns its URL.
  static Future<String> uploadAvatar(String filePath) async {
    final file = File(filePath);
    final ext = filePath.contains('.')
        ? filePath.split('.').last.toLowerCase()
        : 'jpg';
    final name =
        'avatars/${client.auth.currentUser!.id}-${DateTime.now().millisecondsSinceEpoch}.$ext';
    await client.storage
        .from('support-images')
        .uploadBinary(
          name,
          await file.readAsBytes(),
          fileOptions: const FileOptions(
            contentType: 'image/jpeg',
            upsert: false,
          ),
        )
        .timeout(const Duration(seconds: 30));
    return client.storage.from('support-images').getPublicUrl(name);
  }

  /// Accepts a ready order: status -> out_for_delivery.
  static Future<void> accept(String orderId) =>
      _transition(orderId, 'out_for_delivery');

  /// Marks the order delivered.
  static Future<void> complete(String orderId) =>
      _transition(orderId, 'delivered');

  static Future<void> _transition(String orderId, String status) async {
    await client.rpc(
      'set_order_status',
      params: {
        'p_order_id': orderId,
        'p_new_status': status,
        'p_note': '',
      },
    ).timeout(const Duration(seconds: 15));
  }

  /// Publishes the driver's current position for one active delivery so the
  /// customer can follow it. Only allowed while the order is
  /// out_for_delivery (enforced server-side too).
  static Future<void> updateLocation(
    String orderId,
    double lat,
    double lng,
  ) async {
    await client.rpc(
      'driver_update_location',
      params: {
        'p_order_id': orderId,
        'p_lat': lat,
        'p_lng': lng,
      },
    ).timeout(const Duration(seconds: 15));
  }

  static Future<void> signOut() => client.auth.signOut();

  /// Customer-driver conversation for one order (oldest first).
  static Future<List<Map<String, dynamic>>> orderChat(String orderId) async {
    final rows = await client
        .from('order_chat_messages')
        .select('id, sender, body, image_url, created_at')
        .eq('order_id', orderId)
        .order('created_at', ascending: true)
        .limit(200)
        .timeout(const Duration(seconds: 15));
    return (rows as List<dynamic>)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList(growable: false);
  }

  /// Sends one message as the driver (text and/or a photo URL).
  static Future<void> sendChat(
    String orderId,
    String body, {
    String? imageUrl,
  }) async {
    await client.from('order_chat_messages').insert({
      'order_id': orderId,
      'sender': 'driver',
      'body': body,
      if (imageUrl != null) 'image_url': imageUrl,
    }).timeout(const Duration(seconds: 15));
  }

  /// Uploads a photo for the chat and returns its public URL.
  static Future<String> uploadChatImage(String filePath) async {
    final file = File(filePath);
    final ext = filePath.contains('.')
        ? filePath.split('.').last.toLowerCase()
        : 'jpg';
    final name =
        'chat/${client.auth.currentUser!.id}-${DateTime.now().millisecondsSinceEpoch}.$ext';
    await client.storage
        .from('support-images')
        .uploadBinary(
          name,
          await file.readAsBytes(),
          fileOptions: const FileOptions(
            contentType: 'image/jpeg',
            upsert: false,
          ),
        )
        .timeout(const Duration(seconds: 30));
    return client.storage.from('support-images').getPublicUrl(name);
  }
}
