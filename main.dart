import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:convert';
import 'dart:io';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:image_picker/image_picker.dart';
import 'dart:math' as math;
import 'dart:async';


const FlutterSecureStorage _tajirSecureStorage = FlutterSecureStorage();
const String _tajirLocalUnlockPinKey = 'tajir_local_unlock_pin_v1';
const String _tajirUnlockAttemptsKey = 'tajir_unlock_failed_attempts_v1';
const String _tajirUnlockBlockedUntilKey = 'tajir_unlock_blocked_until_ms_v1';
// Release checklist: keep the local PIN lock and offline measurement sync covered by CI.
Future<void> cacheTajirLocalUnlockPin(String pin) async {
  if (!RegExp(r'^\d{4}$').hasMatch(pin)) return;
  try {
    await _tajirSecureStorage.write(key: _tajirLocalUnlockPinKey, value: pin);
    await _tajirSecureStorage.delete(key: _tajirUnlockAttemptsKey);
    await _tajirSecureStorage.delete(key: _tajirUnlockBlockedUntilKey);
  } catch (_) {}
}
Future<String?> readTajirLocalUnlockPin() async {
  try { return await _tajirSecureStorage.read(key: _tajirLocalUnlockPinKey); } catch (_) { return null; }
}

const String tajirSupabaseUrl = String.fromEnvironment('SUPABASE_URL');
const String tajirSupabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

bool get tajirBackendConfigured =>
    tajirSupabaseUrl.isNotEmpty && tajirSupabaseAnonKey.isNotEmpty;

String friendlyError(Object? error) {
  // Never expose raw database, server, SQL, or programming errors to app users.
  // Keep this function as the single translation point for user-facing errors.
  final raw = error?.toString().toLowerCase() ?? '';
  if (error is SocketException ||
      raw.contains('socketexception') ||
      raw.contains('failed host lookup') ||
      raw.contains('network is unreachable') ||
      raw.contains('connection refused')) {
    return 'Unable to connect to TAJIR. Check your internet connection and try again.';
  }
  if (error is TimeoutException || raw.contains('timed out') || raw.contains('timeout')) {
    return 'The request is taking too long. Please try again.';
  }
  if (error is AuthException ||
      raw.contains('invalid login credentials') ||
      raw.contains('invalid_credentials')) {
    return 'Your login details are incorrect. Check them and try again.';
  }
  if (raw.contains('email not confirmed') || raw.contains('email_not_confirmed')) {
    return 'Please confirm your email address before signing in.';
  }
  if (raw.contains('user already registered') || raw.contains('already registered') ||
      raw.contains('duplicate key') || raw.contains('unique constraint')) {
    return 'This record already exists. Check the details and try again.';
  }
  if (raw.contains('permission denied') || raw.contains('row-level security') ||
      raw.contains('rls') || raw.contains('not authorized') ||
      raw.contains('unauthorized') || raw.contains('forbidden') ||
      raw.contains('jwt expired') || raw.contains('token is expired')) {
    return 'You do not have permission to do this, or your session has expired. Sign in again or contact your administrator.';
  }
  if (raw.contains('foreign key') || raw.contains('violates') ||
      raw.contains('check constraint') || raw.contains('invalid input syntax')) {
    return 'Some of the information is missing or incorrect. Check the details and try again.';
  }
  if (raw.contains('not found') || raw.contains('no rows')) {
    return 'The requested information could not be found. Refresh and try again.';
  }
  if (raw.contains('insufficient') && (raw.contains('balance') || raw.contains('fund'))) {
    return 'There is not enough money in the account to complete this transaction.';
  }
  if (raw.contains('format') || raw.contains('invalid') ||
      raw.contains('must be') || raw.contains('required')) {
    return 'Some information is invalid or missing. Check the fields and try again.';
  }
  if (raw.contains('function') && (raw.contains('does not exist') || raw.contains('schema cache')) ||
      raw.contains('relation') && raw.contains('does not exist')) {
    return 'This feature is temporarily unavailable. Please contact TAJIR support.';
  }
  return 'We could not complete your request. Please try again. If the problem continues, contact your TAJIR administrator.';
}

String tajirLabelCase(String value) => value.replaceAll('_', ' ').split(' ').map((part) => part.isEmpty ? part : part[0].toUpperCase() + part.substring(1)).join(' ');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (tajirBackendConfigured) {
    await Supabase.initialize(
      url: tajirSupabaseUrl,
      anonKey: tajirSupabaseAnonKey,
    );
    runApp(const TajirApp());
  } else {
    runApp(const SetupRequiredApp());
  }
}

const double kgPerBag = 90.0;

IconData productIconFor(String value) {
  final name = value.toLowerCase();
  if (name.contains('maize') || name.contains('corn')) return Icons.grain;
  if (name.contains('bean')) return Icons.spa_outlined;
  if (name.contains('fertilizer') || name.contains('fertiliser') || name.contains('dap') || name.contains('can')) return Icons.science_outlined;
  if (name.contains('seed')) return Icons.eco_outlined;
  if (name.contains('chemical') || name.contains('pesticide')) return Icons.biotech_outlined;
  return Icons.inventory_2_outlined;
}

const brandGreen = Color(0xFF176B3A);
const brandGold = Color(0xFFD6A52D);

Future<void> showTajirReceipt(
  BuildContext context, {
  required String receiptNumber,
  required String receiptType,
  required String partyLabel,
  required String partyName,
  required String date,
  required double amount,
  double? invoiceTotal,
  double? totalPaid,
  double? balance,
  required String method,
  required String status,
  String reference = '',
  bool showSettlement = true,
  List<String> details = const [],
}) async {
  final fmt = (double value) => 'KSh ' + value.toStringAsFixed(2);
  final confirmedPaid = totalPaid ?? (status.toLowerCase() == 'verified' || status.toLowerCase() == 'paid' ? amount : 0);
  final outstanding = balance ?? ((invoiceTotal ?? amount) - confirmedPaid).clamp(0, double.infinity).toDouble();
  final lines = <String>[
    'TAJIR GROUP LIMITED',
    'Connecting Markets. Empowering Businesses.',
    receiptType.toUpperCase(),
    'Receipt: $receiptNumber',
    'Date: $date',
    '$partyLabel: $partyName',
    ...details,
    'Transaction amount: ${fmt(amount)}',
    if (invoiceTotal != null) 'Invoice / service total: ${fmt(invoiceTotal)}',
    if (showSettlement) 'Verified amount paid: ${fmt(confirmedPaid)}',
    if (showSettlement) 'Outstanding balance: ${fmt(outstanding)}',
    'Payment method: ${tajirLabelCase(method)}',
    'Payment status: ${tajirLabelCase(status)}',
    if (reference.trim().isNotEmpty) 'Reference: $reference',
    'Thank you for doing business with TAJIR.',
  ];
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              border: Border.all(color: brandGreen, width: 1.5),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.receipt_long, color: brandGreen, size: 34),
                const SizedBox(height: 6),
                const Text('TAJIR GROUP LIMITED', textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: brandGreen)),
                const Text('Connecting Markets. Empowering Businesses.',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 11)),
                const Divider(height: 22),
                Text(receiptType.toUpperCase(), textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.1)),
                const SizedBox(height: 10),
                ...[
                  'Receipt: $receiptNumber',
                  'Date: $date',
                  '$partyLabel: $partyName',
                  ...details,
                ].map((line) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(line, style: const TextStyle(fontSize: 13)),
                )),
                const Divider(height: 20),
                _TajirReceiptAmountRow(label: 'Transaction amount', value: fmt(amount)),
                if (invoiceTotal != null) _TajirReceiptAmountRow(label: 'Invoice / service total', value: fmt(invoiceTotal)),
                if (showSettlement) _TajirReceiptAmountRow(label: 'Verified amount paid', value: fmt(confirmedPaid)),
                if (showSettlement) _TajirReceiptAmountRow(label: 'Outstanding balance', value: fmt(outstanding), emphasize: true),
                const Divider(height: 20),
                Text('Payment method: ${tajirLabelCase(method)}'),
                Text('Payment status: ${tajirLabelCase(status)}',
                  style: TextStyle(fontWeight: FontWeight.bold,
                    color: status.toLowerCase() == 'pending' ? Colors.deepOrange : brandGreen)),
                if (reference.trim().isNotEmpty) Text('Reference: $reference'),
                const SizedBox(height: 14),
                const Text('Thank you for doing business with TAJIR.',
                  textAlign: TextAlign.center, style: TextStyle(fontStyle: FontStyle.italic, fontSize: 12)),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: lines.join('\n')));
            if (dialogContext.mounted) {
              ScaffoldMessenger.of(dialogContext).showSnackBar(
                const SnackBar(content: Text('Receipt copied. You can paste it into a message or document.')),
              );
            }
          },
          icon: const Icon(Icons.copy), label: const Text('Copy receipt'),
        ),
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')),
      ],
    ),
  );
}

class _TajirReceiptAmountRow extends StatelessWidget {
  final String label;
  final String value;
  final bool emphasize;
  const _TajirReceiptAmountRow({required this.label, required this.value, this.emphasize = false});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(children: [
      Expanded(child: Text(label, style: TextStyle(fontWeight: emphasize ? FontWeight.bold : FontWeight.normal))),
      Text(value, style: TextStyle(fontWeight: emphasize ? FontWeight.bold : FontWeight.w600)),
    ]),
  );
}

const tajirUpdateChannel = MethodChannel('tajir/update');
const tajirVersion = String.fromEnvironment('TAJIR_VERSION', defaultValue: '0');

String _tajirOfflineKey(String name) {
  final userId = Supabase.instance.client.auth.currentUser?.id ?? 'signed-out';
  return 'tajir_offline_${userId}_${name}';
}

Future<void> saveTajirOfflineData(String name, Map<String, dynamic> data) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_tajirOfflineKey(name), jsonEncode(data));
}

Future<Map<String, dynamic>?> readTajirOfflineData(String name) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_tajirOfflineKey(name));
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
  } catch (_) {
    return null;
  }
}

// Driver job status changes are stored on-device when connectivity is lost.
// The same job/status pair is replaced rather than duplicated in the queue.
Future<void> queueTajirDriverJobUpdate({
  required String jobId,
  required String status,
  double? hoursWorked,
}) async {
  final user = Supabase.instance.client.auth.currentUser;
  if (user == null) throw StateError('Sign in before saving an offline job update.');
  final prefs = await SharedPreferences.getInstance();
  final key = 'tajir_pending_driver_updates_${user.id}';
  final queue = (prefs.getStringList(key) ?? <String>[])
      .map((v) => Map<String, dynamic>.from(jsonDecode(v) as Map)).toList();
  queue.removeWhere((item) => item['job_id']?.toString() == jobId);
  queue.add({
    'job_id': jobId,
    'status': status,
    'hours_worked': hoursWorked,
    'queued_at': DateTime.now().toUtc().toIso8601String(),
  });
  await prefs.setStringList(key, queue.map(jsonEncode).toList());
}

Future<int> syncTajirOfflineDriverUpdates() async {
  final user = Supabase.instance.client.auth.currentUser;
  if (user == null) return 0;
  final prefs = await SharedPreferences.getInstance();
  final key = 'tajir_pending_driver_updates_${user.id}';
  final queue = (prefs.getStringList(key) ?? <String>[])
      .map((v) => Map<String, dynamic>.from(jsonDecode(v) as Map)).toList();
  final remaining = <Map<String, dynamic>>[];
  var synced = 0;
  for (final item in queue) {
    try {
      await Supabase.instance.client.rpc('update_my_assigned_tractor_job', params: {
        'p_job_id': item['job_id'],
        'p_status': item['status'],
        'p_hours_worked': item['hours_worked'],
      });
      synced++;
    } catch (_) {
      remaining.add(item);
    }
  }
  await prefs.setStringList(key, remaining.map(jsonEncode).toList());
  return synced;
}

Future<Map<String, dynamic>> checkTajirUpdate() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    // Try GitHub's release API first. If its unauthenticated rate limit is
    // reached (HTTP 403), fall back to the public latest-release redirect.
    final apiRequest = await client.getUrl(Uri.parse(
      'https://api.github.com/repos/ngenok645-byte/Tajir-android1/releases/latest',
    ));
    apiRequest.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
    apiRequest.headers.set(HttpHeaders.userAgentHeader, 'TAJIR-Android');
    final apiResponse = await apiRequest.close().timeout(const Duration(seconds: 15));

    String tag = '';
    String apkUrl = '';
    if (apiResponse.statusCode == HttpStatus.ok) {
      final payload = jsonDecode(
        await apiResponse.transform(utf8.decoder).join().timeout(const Duration(seconds: 15)),
      );
      if (payload is! Map) {
        return {'status': 'error', 'message': 'The update response was invalid.'};
      }
      tag = (payload['tag_name'] ?? '').toString();
      final assets = payload['assets'];
      if (assets is List) {
        for (final asset in assets) {
          final name = asset is Map ? (asset['name'] ?? '').toString().toLowerCase() : '';
          if (asset is Map && name.endsWith('.apk') && name.contains('signed')) {
            apkUrl = (asset['browser_download_url'] ?? '').toString();
            if (apkUrl.startsWith('https://')) break;
          }
        }
      }
    } else if (apiResponse.statusCode == HttpStatus.forbidden ||
        apiResponse.statusCode == HttpStatus.tooManyRequests ||
        apiResponse.statusCode >= 500) {
      // GitHub's public HTML release page is not subject to the REST API
      // unauthenticated request quota. HttpClient follows its latest->tag redirect.
      await apiResponse.drain();
      final pageRequest = await client.getUrl(Uri.parse(
        'https://github.com/ngenok645-byte/Tajir-android1/releases/latest',
      ));
      pageRequest.headers.set(HttpHeaders.userAgentHeader, 'TAJIR-Android');
      final pageResponse = await pageRequest.close().timeout(const Duration(seconds: 15));
      await pageResponse.drain();
      if (pageResponse.statusCode != HttpStatus.ok) {
        return {'status': 'error', 'message': 'GitHub could not provide the latest release (HTTP ${pageResponse.statusCode}).'};
      }
      final finalUri = pageResponse.redirects.isNotEmpty
          ? pageResponse.redirects.last.location
          : pageRequest.uri;
      final segments = finalUri.pathSegments;
      final tagIndex = segments.indexOf('tag');
      if (tagIndex < 0 || tagIndex + 1 >= segments.length) {
        return {'status': 'error', 'message': 'Could not identify the latest TAJIR release.'};
      }
      tag = segments[tagIndex + 1];
      final cleanTag = tag.replaceFirst(RegExp(r'^[vV]'), '');
      apkUrl = 'https://github.com/ngenok645-byte/Tajir-android1/releases/download/$tag/TAJIR-Android-v$cleanTag-signed.apk';
    } else {
      await apiResponse.drain();
      return {'status': 'error', 'message': 'The update service returned HTTP ${apiResponse.statusCode}.'};
    }

    final cleanTag = tag.replaceFirst(RegExp(r'^[vV]'), '');
    final remote = int.tryParse(cleanTag);
    final local = int.tryParse(tajirVersion);
    if (remote == null || remote <= 0 || local == null || local < 0) {
      return {'status': 'error', 'message': 'The app or release version is invalid.'};
    }
    if (remote <= local) return {'status': 'current', 'version': cleanTag};
    if (!apkUrl.startsWith('https://') || !apkUrl.toLowerCase().endsWith('.apk')) {
      return {'status': 'error', 'message': 'The latest release has no valid signed APK download.'};
    }
    return {'status': 'available', 'version': cleanTag, 'url': apkUrl};
  } on TimeoutException {
    return {'status': 'error', 'message': 'The update check timed out. Check your internet connection.'};
  } catch (_) {
    return {'status': 'error', 'message': 'Could not check for updates. Check your internet connection and try again.'};
  } finally {
    client.close(force: true);
  }
}

Future<void> openTajirUpdate(String url) async {
  await tajirUpdateChannel.invokeMethod<void>('downloadAndInstall', {'url': url});
}

Future<void> promptForTajirUpdate(BuildContext context, {bool showCurrent = false}) async {
  final found = await checkTajirUpdate();
  if (!context.mounted) return;
  if (found['status'] != 'available') {
    if (showCurrent) {
      final message = found['status'] == 'current'
          ? 'TAJIR is up to date.'
          : (found['message'] ?? 'Could not check for updates.').toString();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('TAJIR update available'),
      content: Text('A newer version (${found['version']}) is ready. TAJIR will download it and open Android\'s installer. Choose Update to replace the existing app; you should not need to uninstall or clear your data.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Later')),
        FilledButton.icon(
          onPressed: () async {
            Navigator.pop(dialogContext);
            try {
              await openTajirUpdate(found['url'].toString());
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('TAJIR update download started. Android will ask you to install it when the download finishes.')),
                );
              }
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Could not start the update. Check your internet connection and try again.')),
                );
              }
            }
          },
          icon: const Icon(Icons.download),
          label: const Text('Download and install'),
        ),
      ],
    ),
  );
}

Future<void> callTajirPhone(String phone) async {
  final digits = phone.replaceAll(RegExp(r'[^0-9+]'), '');
  if (digits.replaceAll(RegExp(r'[^0-9]'), '').length < 9) {
    throw const FormatException('This contact does not have a valid phone number.');
  }
  await tajirUpdateChannel.invokeMethod<void>('callPhone', {'phone': digits});
}

Future<void> showTajirNationalId(BuildContext context, String profileId) async {
  try {
    final value = await Supabase.instance.client.rpc(
      'get_tajir_national_id',
      params: {'p_profile_id': profileId},
    );
    if (!context.mounted) return;
    final id = value?.toString() ?? '';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('National ID (private)'),
        content: SelectableText(id.isEmpty ? 'No National ID has been registered.' : id),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close'))],
      ),
    );
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(e))),
      );
    }
  }
}

Future<void> addMyTajirNationalId(BuildContext context) async {
  final controller = TextEditingController();
  final idNameController = TextEditingController();
  try {
    final entered = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Register your National ID'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Your National ID number and the name printed on it are encrypted and stored privately.'),
          const SizedBox(height: 12),
          TextField(controller: controller, keyboardType: TextInputType.number, maxLength: 8,
            decoration: const InputDecoration(labelText: '7 or 8 digit National ID number', border: OutlineInputBorder(), counterText: '')),
          const SizedBox(height: 12),
          TextField(controller: idNameController, textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Full name exactly as printed on National ID', border: OutlineInputBorder())),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, [controller.text.trim(), idNameController.text.trim()]), child: const Text('Save securely')),
        ],
      ),
    );
    if (entered == null || !context.mounted) return;
    final id = entered[0];
    final idName = entered[1].replaceAll(RegExp(r'\s+'), ' ').trim();
    if (id.length < 7 || id.length > 8 || int.tryParse(id) == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a valid 7 or 8 digit National ID.')));
      return;
    }
    if (idName.length < 2 || idName.length > 120) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter the full name exactly as printed on your National ID.')));
      return;
    }
    await Supabase.instance.client.rpc('register_my_national_id', params: {
      'p_national_id': id, 'p_national_id_full_name': idName,
    });
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('National ID details saved securely.')));
    await showTajirNationalId(context, Supabase.instance.client.auth.currentUser!.id);
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
  } finally {
    controller.dispose();
    idNameController.dispose();
  }
}

class TajirCallButton extends StatelessWidget {
  final String profileId;
  final String label;
  final String? linkedPhone;
  const TajirCallButton({super.key, required this.profileId, this.label = 'Call', this.linkedPhone});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: profileId.trim().isEmpty ? null : () async {
        try {
          // A server-authorised task relationship may supply the registered number.
          // Otherwise only the caller's own profile is queried under normal RLS.
          var registeredPhone = linkedPhone?.trim() ?? '';
          if (registeredPhone.isEmpty) {
            final row = await Supabase.instance.client
                .from('profiles')
                .select('phone')
                .eq('id', profileId)
                .maybeSingle();
            registeredPhone = row?['phone']?.toString().trim() ?? '';
          }
          if (registeredPhone.isEmpty) {
            throw const FormatException('This account has no registered phone number.');
          }
          await callTajirPhone(registeredPhone);
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(friendlyError(e))),
            );
          }
        }
      },
      icon: const Icon(Icons.call),
      label: Text(label),
    );
  }
}



class TajirNotificationCenter extends StatelessWidget {
  const TajirNotificationCenter({super.key});

  Future<void> _markRead(String id, String userId) async {
    await Supabase.instance.client.from('notifications')
      .update({'read_at': DateTime.now().toUtc().toIso8601String()})
      .eq('id', id)
      .eq('recipient_user_id', userId);
  }

  @override
  Widget build(BuildContext context) {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return const SizedBox.shrink();
    final stream = Supabase.instance.client.from('notifications')
      .stream(primaryKey: ['id'])
      .eq('recipient_user_id', userId)
      .order('created_at', ascending: false);
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snapshot) {
        final rows = snapshot.data ?? const <Map<String, dynamic>>[];
        final unread = rows.where((r) => r['read_at'] == null).length;
        return ExpansionTile(
          initiallyExpanded: false,
          leading: Stack(clipBehavior: Clip.none, children: [
            const Icon(Icons.notifications_active_outlined, color: brandGreen),
            if (unread > 0) Positioned(right: -7, top: -7, child: CircleAvatar(
              radius: 9, backgroundColor: Colors.red,
              child: Text(unread > 9 ? '9+' : '$unread', style: const TextStyle(color: Colors.white, fontSize: 9)),
            )),
          ]),
          title: const Text('Notifications', style: TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(snapshot.hasError ? 'Notifications temporarily unavailable' : '$unread unread • ${rows.length} total'),
          children: [
            if (snapshot.connectionState == ConnectionState.waiting && rows.isEmpty)
              const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator()),
            if (snapshot.hasError)
              const Padding(padding: EdgeInsets.all(12), child: Text('Could not load notifications. Please check your connection.')),
            if (!snapshot.hasError && rows.isEmpty)
              const Padding(padding: EdgeInsets.all(12), child: Text('You have no notifications yet.')),
            ...rows.take(8).map((row) {
              final id = (row['id'] ?? '').toString();
              final isUnread = row['read_at'] == null;
              return ListTile(
                dense: true,
                leading: Icon(isUnread ? Icons.mark_email_unread_outlined : Icons.drafts_outlined,
                  color: isUnread ? brandGreen : Colors.grey),
                title: Text((row['title'] ?? 'TAJIR update').toString(),
                  style: TextStyle(fontWeight: isUnread ? FontWeight.bold : FontWeight.normal)),
                subtitle: Text((row['body'] ?? '').toString()),
                trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if ((row['sender_user_id'] ?? '').toString().isNotEmpty &&
                      (row['sender_user_id'] ?? '').toString() != userId)
                    IconButton(
                      tooltip: 'Reply to sender',
                      icon: const Icon(Icons.reply, color: brandGreen),
                      onPressed: id.isEmpty ? null : () {
                        Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => TajirNotificationConversationPage(
                            notificationId: id,
                            otherUserId: row['sender_user_id'].toString(),
                            conversationTitle: (row['title'] ?? 'TAJIR conversation').toString(),
                          ),
                        ));
                      },
                    ),
                  if (isUnread) IconButton(
                    tooltip: 'Mark as read',
                    icon: const Icon(Icons.done),
                    onPressed: id.isEmpty ? null : () async {
                      try { await _markRead(id, userId); }
                      catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e)))); }
                    },
                  ),
                ],
              ),
              );
            }),
          ],
        );
      },
    );
  }
}


class TajirNotificationConversationPage extends StatefulWidget {
  final String notificationId;
  final String otherUserId;
  final String conversationTitle;
  const TajirNotificationConversationPage({
    super.key,
    required this.notificationId,
    required this.otherUserId,
    required this.conversationTitle,
  });

  @override
  State<TajirNotificationConversationPage> createState() => _TajirNotificationConversationPageState();
}

class _TajirNotificationConversationPageState extends State<TajirNotificationConversationPage> {
  final TextEditingController replyController = TextEditingController();
  final ImagePicker picker = ImagePicker();
  final SupabaseClient db = Supabase.instance.client;
  bool sending = false;

  Future<void> sendReply() async {
    final message = replyController.text.trim();
    final userId = db.auth.currentUser?.id;
    if (message.isEmpty || userId == null || sending) return;
    setState(() => sending = true);
    try {
      await db.from('notification_replies').insert({
        'notification_id': widget.notificationId,
        'sender_user_id': userId,
        'recipient_user_id': widget.otherUserId,
        'message': message,
      });
      replyController.clear();
      if (mounted) FocusScope.of(context).unfocus();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not send reply: ${friendlyError(e)}')),
      );
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> sendPhoto() async {
    if (sending) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.camera_alt_outlined, color: brandGreen),
            title: const Text('Take Photo'),
            onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined, color: brandGreen),
            title: const Text('Choose from Gallery'),
            onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
          ),
        ]),
      ),
    );
    if (source == null || !mounted) return;
    setState(() => sending = true);
    try {
      final picked = await picker.pickImage(source: source, imageQuality: 78, maxWidth: 1600);
      if (picked == null) return;
      final lower = picked.name.toLowerCase();
      final ext = lower.endsWith('.png') ? 'png' : lower.endsWith('.webp') ? 'webp' : 'jpg';
      final mime = ext == 'png' ? 'image/png' : ext == 'webp' ? 'image/webp' : 'image/jpeg';
      final path = '${widget.notificationId}/${DateTime.now().microsecondsSinceEpoch}.$ext';
      await db.storage.from('tajir-direct-chat').uploadBinary(
        path,
        await picked.readAsBytes(),
        fileOptions: FileOptions(contentType: mime, upsert: false),
      );
      await db.from('notification_replies').insert({
        'notification_id': widget.notificationId,
        'sender_user_id': db.auth.currentUser!.id,
        'recipient_user_id': widget.otherUserId,
        'message': '',
        'image_path': path,
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not send photo: ${friendlyError(e)}')),
      );
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Widget replyImage(String path) => FutureBuilder<String>(
    future: db.storage.from('tajir-direct-chat').createSignedUrl(path, 3600),
    builder: (context, snapshot) => snapshot.hasData
      ? ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.network(
            snapshot.data!, width: 230, height: 190, fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const Text('Photo unavailable'),
          ),
        )
      : const SizedBox(
          width: 230, height: 90,
          child: Center(child: CircularProgressIndicator()),
        ),
  );

  @override
  void dispose() {
    replyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final userId = db.auth.currentUser?.id;
    if (userId == null) return const Scaffold(body: Center(child: Text('Please sign in again.')));
    final stream = db.from('notification_replies')
      .stream(primaryKey: ['id'])
      .eq('notification_id', widget.notificationId)
      .order('created_at', ascending: true);
    return Scaffold(
      appBar: AppBar(title: Text(widget.conversationTitle, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text('Private TAJIR conversation • Share photos when needed.',
            style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
        ),
        Expanded(child: StreamBuilder<List<Map<String, dynamic>>>(
          stream: stream,
          builder: (context, snapshot) {
            final rows = snapshot.data ?? const <Map<String, dynamic>>[];
            if (snapshot.hasError) return const Center(child: Text('Could not load this conversation.'));
            if (snapshot.connectionState == ConnectionState.waiting && rows.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }
            if (rows.isEmpty) return const Center(child: Text('No replies yet. Start the conversation below.'));
            return ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: rows.length,
              itemBuilder: (context, index) {
                final row = rows[index];
                final mine = row['sender_user_id']?.toString() == userId;
                final message = (row['message'] ?? '').toString();
                final imagePath = (row['image_path'] ?? '').toString();
                return Align(
                  alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 320),
                    margin: const EdgeInsets.symmetric(vertical: 5),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: mine ? brandGreen.withValues(alpha: 0.12) : Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(mine ? 'You' : 'Other participant',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                      if (imagePath.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        replyImage(imagePath),
                      ],
                      if (message.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(message),
                      ],
                      const SizedBox(height: 4),
                      Text((row['created_at'] ?? '').toString(),
                        style: const TextStyle(fontSize: 10, color: Colors.black54)),
                    ]),
                  ),
                );
              },
            );
          },
        )),
        SafeArea(top: false, child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 12, 12),
          child: Row(children: [
            IconButton(
              onPressed: sending ? null : sendPhoto,
              tooltip: 'Take or attach a photo',
              icon: const Icon(Icons.photo_camera_outlined, color: brandGreen),
            ),
            Expanded(child: TextField(
              controller: replyController,
              minLines: 1,
              maxLines: 4,
              maxLength: 3000,
              decoration: const InputDecoration(
                hintText: 'Write a reply...',
                border: OutlineInputBorder(),
                counterText: '',
              ),
              onSubmitted: (_) => sendReply(),
            )),
            const SizedBox(width: 8),
            IconButton.filled(
              onPressed: sending ? null : sendReply,
              icon: sending
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.send),
              tooltip: 'Send reply',
            ),
          ]),
        )),
      ]),
    );
  }
}

class TajirDirectorContacts extends StatelessWidget {
  const TajirDirectorContacts({super.key});
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      child: OutlinedButton.icon(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const TajirContactsPage()),
        ),
        icon: const Icon(Icons.contacts_outlined),
        label: const Text('Search contacts'),
      ),
    ),
  );
}

class TajirContactsPage extends StatefulWidget {
  const TajirContactsPage({super.key});
  static const List<Map<String, String>> directors = [
    {'name': 'Mercy', 'phone': '0713971207'},
    {'name': 'Edwin (Edu)', 'phone': '0700020140'},
  ];
  @override State<TajirContactsPage> createState() => _TajirContactsPageState();
}

class _TajirContactsPageState extends State<TajirContactsPage> {
  final searchController = TextEditingController();
  List<Map<String,dynamic>> linkedContacts = [];
  List<Map<String,dynamic>> supportContacts = [];
  bool loadingContacts = true;
  @override void initState() { super.initState(); loadLinkedContacts(); }
  @override void dispose() { searchController.dispose(); super.dispose(); }
  Future<void> loadLinkedContacts() async {
    try {
      final db = Supabase.instance.client;
      final uid = db.auth.currentUser?.id;
      if (uid == null) return;
      final roles = await db.from('user_role_assignments').select('app_roles(code)').eq('user_id', uid).eq('is_active', true);
      final isDirector = roles.any((r) => r['app_roles'] is Map && (r['app_roles'] as Map)['code'] == 'director');
      final base = await db.rpc('tajir_get_linked_contact_profiles');
      final rows = <Map<String,dynamic>>[];
      rows.addAll(List<Map<String,dynamic>>.from(base));
      try {
        final extra = await db.rpc('tajir_get_extra_linked_contacts');
        rows.addAll(List<Map<String,dynamic>>.from(extra));
      } catch (_) {}
      if (isDirector) {
        final management = await db.rpc('tajir_get_director_contact_profiles');
        rows.addAll(List<Map<String,dynamic>>.from(management));
      }
      List<Map<String,dynamic>> support = [];
      try {
        final result = await db.rpc('tajir_get_support_contacts');
        support = List<Map<String,dynamic>>.from(result);
      } catch (_) {}
      final unique = <String,Map<String,dynamic>>{};
      for (final row in rows) {
        final id = (row['profile_id'] ?? '').toString();
        if (id.isNotEmpty) unique[id] = row;
      }
      if (mounted) setState(() {
        linkedContacts = unique.values.toList();
        supportContacts = support;
      });
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not load linked contacts. Pull down to retry.')),
      );
    } finally {
      if (mounted) setState(() => loadingContacts = false);
    }
  }
  Future<void> startConversation(Map<String,dynamic> contact) async {
    final recipientId = (contact['profile_id'] ?? '').toString();
    if (recipientId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This contact is available by phone only.')),
      );
      return;
    }
    try {
      final notificationId = await Supabase.instance.client.rpc(
        'tajir_start_direct_conversation',
        params: {'p_recipient_user_id': recipientId},
      );
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => TajirNotificationConversationPage(
          notificationId: notificationId.toString(),
          otherUserId: recipientId,
          conversationTitle: (contact['display_name'] ?? 'TAJIR conversation').toString(),
        ),
      ));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open conversation: ${friendlyError(e)}')),
      );
    }
  }

  void openContact(Map<String,dynamic> contact) {
    final name = (contact['display_name'] ?? 'TAJIR account').toString();
    showDialog<void>(context: context, builder: (ctx) => AlertDialog(
      title: Text(name),
      content: Text([
        (contact['relationship'] ?? 'Linked TAJIR contact').toString(),
        if ((contact['reference'] ?? '').toString().isNotEmpty) 'Reference: ${contact['reference']}',
        if ((contact['phone'] ?? '').toString().isNotEmpty) 'Phone: ${contact['phone']}',
      ].join('\n')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        FilledButton.icon(
          onPressed: () async {
            Navigator.pop(ctx);
            try {
              await callTajirPhone((contact['phone'] ?? '').toString());
            } catch (e) {
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
            }
          },
          icon: const Icon(Icons.call), label: const Text('Call'),
        ),
      ],
    ));
  }
  @override Widget build(BuildContext context) {
    final query = searchController.text.trim().toLowerCase();
    final linked = linkedContacts.where((c) {
      final haystack = '${c['display_name'] ?? ''} ${c['relationship'] ?? ''} ${c['reference'] ?? ''} ${c['phone'] ?? ''}'.toLowerCase();
      return query.isEmpty || haystack.contains(query);
    }).toList();
    final supportRows = supportContacts.isNotEmpty
      ? supportContacts.where((d) =>
          query.isEmpty || '${d['display_name'] ?? ''} ${d['phone'] ?? ''}'.toLowerCase().contains(query)).toList()
      : TajirContactsPage.directors.map((d) => <String,dynamic>{
          'display_name': d['name'], 'phone': d['phone'], 'profile_id': '',
        }).where((d) =>
          query.isEmpty || '${d['display_name']} ${d['phone']}'.toLowerCase().contains(query)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Contacts')),
      body: RefreshIndicator(
        onRefresh: loadLinkedContacts,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Find a person connected to your work. Use the message button to open a private chat with photo sharing, or call them directly.', style: TextStyle(color: Colors.black54)),
            const SizedBox(height: 12),
            TextField(
              controller: searchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: 'Search by name, task or phone',
                suffixIcon: searchController.text.isEmpty ? null : IconButton(
                  onPressed: () { searchController.clear(); setState(() {}); },
                  icon: const Icon(Icons.clear),
                ),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            const Text('People linked to your tasks', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
            if (loadingContacts) const LinearProgressIndicator(),
            if (!loadingContacts && linked.isEmpty) Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(query.isEmpty ? 'No linked contacts yet. Contacts appear when you share a booking, delivery, order, repair or parts request.' : 'No matching linked contacts.'),
            ),
            ...linked.map((contact) => Card(
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                title: Text((contact['display_name'] ?? 'TAJIR account').toString()),
                subtitle: Text((contact['relationship'] ?? 'Linked task').toString() + ((contact['reference'] ?? '').toString().isEmpty ? '' : ' • ${contact['reference']}')),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    tooltip: 'Call '+(contact['display_name'] ?? 'contact').toString(),
                    onPressed: (contact['phone'] ?? '').toString().trim().isEmpty ? null : () async {
                      try { await callTajirPhone(contact['phone'].toString()); }
                      catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e)))); }
                    },
                    icon: const Icon(Icons.call, color: brandGreen),
                  ),
                  IconButton(
                    tooltip: 'Message '+(contact['display_name'] ?? 'contact').toString(),
                    onPressed: () => startConversation(contact),
                    icon: const Icon(Icons.chat_bubble_outline, color: brandGreen),
                  ),
                ]),
                onTap: () => openContact(contact),
              ),
            )),
            const Divider(height: 28),
            const Text('TAJIR support contacts', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
            ...supportRows.map((d) => Card(child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.support_agent)),
              title: Text((d['display_name'] ?? 'TAJIR support').toString()),
              subtitle: const Text('TAJIR support • private messages and photos'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  tooltip: 'Call ${d['display_name'] ?? 'TAJIR support'}',
                  onPressed: (d['phone'] ?? '').toString().trim().isEmpty ? null : () async {
                    try { await callTajirPhone(d['phone'].toString()); }
                    catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e)))); }
                  },
                  icon: const Icon(Icons.call, color: brandGreen),
                ),
                if ((d['profile_id'] ?? '').toString().isNotEmpty)
                  IconButton(
                    tooltip: 'Message ${d['display_name'] ?? 'TAJIR support'}',
                    onPressed: () => startConversation(d),
                    icon: const Icon(Icons.chat_bubble_outline, color: brandGreen),
                  ),
              ]),
            ))),
          ],
        ),
      ),
    );
  }
}
class SetupRequiredApp extends StatelessWidget {
  const SetupRequiredApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'TAJIR', theme: appTheme,
    home: const Scaffold(body: Center(child: Padding(
      padding: EdgeInsets.all(28),
      child: Text('TAJIR setup required\n\nBuild with SUPABASE_URL and SUPABASE_ANON_KEY. See README.md.',
        textAlign: TextAlign.center, style: TextStyle(fontSize: 18)),
    ))),
  );
}

final appTheme = ThemeData(
  useMaterial3: true,
  colorScheme: ColorScheme.fromSeed(
    seedColor: brandGreen,
    primary: brandGreen,
    secondary: brandGold,
    surface: const Color(0xFFFFFEFB),
  ),
  scaffoldBackgroundColor: const Color(0xFFF5F8F4),
  visualDensity: VisualDensity.standard,
  appBarTheme: const AppBarTheme(
    backgroundColor: brandGreen,
    foregroundColor: Colors.white,
    centerTitle: false,
    elevation: 0,
    titleTextStyle: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Colors.white),
    iconTheme: IconThemeData(color: Colors.white),
  ),
  cardTheme: CardThemeData(
    color: const Color(0xFFFFFEFB),
    elevation: 1.5,
    shadowColor: brandGreen.withOpacity(.09),
    margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: const Color(0xFFF7F9F6),
    contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFDCE5DC))),
    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFDCE5DC))),
    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: brandGreen, width: 1.8)),
    errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFB3261E))),
    labelStyle: const TextStyle(fontWeight: FontWeight.w600),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      minimumSize: const Size(48, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
    ),
  ),
  elevatedButtonTheme: ElevatedButtonThemeData(
    style: ElevatedButton.styleFrom(
      minimumSize: const Size(48, 46),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      textStyle: const TextStyle(fontWeight: FontWeight.w700),
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(44, 44),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      side: const BorderSide(color: Color(0xFFCAD8CB)),
      textStyle: const TextStyle(fontWeight: FontWeight.w700),
    ),
  ),
  chipTheme: ChipThemeData(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    side: BorderSide.none,
    labelStyle: const TextStyle(fontWeight: FontWeight.w600),
  ),
  navigationBarTheme: NavigationBarThemeData(
    height: 68,
    backgroundColor: const Color(0xFFFFFEFB),
    indicatorColor: const Color(0xFFDDEFE0),
    labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
      fontSize: 11,
      fontWeight: states.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w500,
    )),
  ),
  snackBarTheme: SnackBarThemeData(
    behavior: SnackBarBehavior.floating,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
  ),
);

class TajirApp extends StatefulWidget {
  const TajirApp({super.key});
  @override
  State<TajirApp> createState() => _TajirAppState();
}

class _TajirAppState extends State<TajirApp> {
  // Supabase securely persists the authenticated session on this device.
  // Do not sign users out merely because they switch apps or lock the screen.
  // Explicit sign-out and server-side session expiry remain in force.
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'TAJIR', debugShowCheckedModeBanner: false, theme: appTheme,
    builder: (context, child) => TajirSessionGuard(child: child ?? const SizedBox.shrink()),
    home: const AuthGate(),
  );
}


class TajirSessionGuard extends StatefulWidget {
  final Widget child;
  const TajirSessionGuard({super.key, required this.child});
  @override State<TajirSessionGuard> createState() => _TajirSessionGuardState();
}

class _TajirSessionGuardState extends State<TajirSessionGuard> with WidgetsBindingObserver {
  static const Duration _idleLimit = Duration(minutes: 15);
  Timer? _idleTimer;
  DateTime _lastActivity = DateTime.now();
  StreamSubscription<AuthState>? _authSubscription;
  final TextEditingController _unlockPin = TextEditingController();
  bool _locked = false;
  bool _securityReady = false;
  String? _unlockError;
  int _failedUnlockAttempts = 0;
  DateTime? _unlockBlockedUntil;

  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (tajirBackendConfigured) {
      _initialiseLocalLock();
      final auth = Supabase.instance.client.auth;
      if (auth.currentSession != null) _armTimer();
      _authSubscription = auth.onAuthStateChange.listen((state) {
        if (state.session == null) {
          _idleTimer?.cancel();
          if (mounted && _locked) setState(() => _locked = false);
        } else {
          _lastActivity = DateTime.now();
          _armTimer();
        }
      });
    }
  }

  Future<void> _initialiseLocalLock() async {
    await _restoreUnlockLockout();
    final auth = Supabase.instance.client.auth;
    final session = auth.currentSession;
    final savedPin = await readTajirLocalUnlockPin();
    if (!mounted) return;
    if (session != null && (savedPin == null || !RegExp(r'^\d{4}$').hasMatch(savedPin))) {
      // Fail closed: a restored server session must never bypass the local PIN.
      await auth.signOut();
      if (!mounted) return;
      setState(() { _locked = false; _securityReady = true; });
      return;
    }
    setState(() {
      _locked = session != null;
      _securityReady = true;
    });
    if (session != null) _armTimer();
  }

  Future<void> _restoreUnlockLockout() async {
    try {
      final attempts = await _tajirSecureStorage.read(key: _tajirUnlockAttemptsKey);
      final blockedUntil = await _tajirSecureStorage.read(key: _tajirUnlockBlockedUntilKey);
      _failedUnlockAttempts = int.tryParse(attempts ?? '') ?? 0;
      _unlockBlockedUntil = blockedUntil == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(int.tryParse(blockedUntil) ?? 0);
      if (_unlockBlockedUntil != null && !DateTime.now().isBefore(_unlockBlockedUntil!)) {
        _failedUnlockAttempts = 0;
        _unlockBlockedUntil = null;
        await _clearUnlockLockout();
      }
    } catch (_) {
      // Fail closed if secure storage cannot be read.
      _failedUnlockAttempts = 3;
      _unlockBlockedUntil = DateTime.now().add(const Duration(seconds: 30));
    }
  }

  Future<void> _persistUnlockLockout() async {
    await _tajirSecureStorage.write(
      key: _tajirUnlockAttemptsKey,
      value: _failedUnlockAttempts.toString(),
    );
    if (_unlockBlockedUntil == null) {
      await _tajirSecureStorage.delete(key: _tajirUnlockBlockedUntilKey);
    } else {
      await _tajirSecureStorage.write(
        key: _tajirUnlockBlockedUntilKey,
        value: _unlockBlockedUntil!.millisecondsSinceEpoch.toString(),
      );
    }
  }

  Future<void> _clearUnlockLockout() async {
    await _tajirSecureStorage.delete(key: _tajirUnlockAttemptsKey);
    await _tajirSecureStorage.delete(key: _tajirUnlockBlockedUntilKey);
  }

  Future<void> _lockIfConfigured() async {
    if (!tajirBackendConfigured || Supabase.instance.client.auth.currentSession == null) return;
    final savedPin = await readTajirLocalUnlockPin();
    if (!mounted || savedPin == null) return;
    _idleTimer?.cancel();
    setState(() { _locked = true; _unlockError = null; _unlockPin.clear(); });
  }

  Future<void> _unlockLocally() async {
    await _restoreUnlockLockout();
    if (_unlockBlockedUntil != null && DateTime.now().isBefore(_unlockBlockedUntil!)) {
      setState(() => _unlockError = 'Too many incorrect PIN attempts. Wait 30 seconds and try again.');
      return;
    }
    final savedPin = await readTajirLocalUnlockPin();
    if (savedPin == null) {
      setState(() => _unlockError = 'Offline PIN is not set. Connect to the internet and sign in once.');
      return;
    }
    if (_unlockPin.text == savedPin) {
      try {
        await _clearUnlockLockout();
      } catch (_) {
        setState(() => _unlockError = 'TAJIR security storage is unavailable. Please try again.');
        return;
      }
      setState(() {
        _locked = false; _unlockError = null; _unlockPin.clear();
        _failedUnlockAttempts = 0; _unlockBlockedUntil = null;
      });
      _lastActivity = DateTime.now();
      _armTimer();
      return;
    }
    _failedUnlockAttempts++;
    if (_failedUnlockAttempts >= 3) {
      _failedUnlockAttempts = 3;
      _unlockBlockedUntil = DateTime.now().add(const Duration(seconds: 30));
      setState(() => _unlockError = 'Too many incorrect PIN attempts. Wait 30 seconds and try again.');
    } else {
      setState(() => _unlockError = 'Incorrect PIN. ${3 - _failedUnlockAttempts} attempt(s) remaining.');
    }
    _unlockPin.clear();
    try {
      await _persistUnlockLockout();
    } catch (_) {
      // If persistence fails, keep the app locked for at least another interval.
      _failedUnlockAttempts = 3;
      _unlockBlockedUntil = DateTime.now().add(const Duration(seconds: 30));
      setState(() => _unlockError = 'Security storage unavailable. TAJIR is temporarily locked; try again in 30 seconds.');
    }
  }

  Widget _buildLockScreen() => Material(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: SafeArea(child: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: Card(child: Padding(padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const BrandMark(),
          const SizedBox(height: 20),
          const Icon(Icons.lock_outline, size: 42),
          const SizedBox(height: 10),
          Text('TAJIR is locked', style: Theme.of(context).textTheme.headlineSmall),
          const Text('Enter your four-digit PIN. Offline unlocking is available.'),
          const SizedBox(height: 16),
          TextField(controller: _unlockPin, autofocus: true, obscureText: true,
            keyboardType: TextInputType.number, maxLength: 4,
            onSubmitted: (_) => _unlockLocally(),
            decoration: const InputDecoration(labelText: 'Four-digit PIN', border: OutlineInputBorder(), counterText: '')),
          if (_unlockError != null) Text(_unlockError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, child: FilledButton(onPressed: _unlockLocally, child: const Text('Unlock TAJIR'))),
        ]),
      )),
    ))),
  );

  void _recordActivity() {
    if (!tajirBackendConfigured || Supabase.instance.client.auth.currentSession == null) return;
    _lastActivity = DateTime.now();
    _armTimer();
  }

  void _armTimer() {
    _idleTimer?.cancel();
    if (!tajirBackendConfigured || Supabase.instance.client.auth.currentSession == null) return;
    if (_locked) return;
    _idleTimer = Timer(_idleLimit, _expireSession);
  }

  Future<void> _expireSession() async {
    if (!tajirBackendConfigured || Supabase.instance.client.auth.currentSession == null) return;
    if (DateTime.now().difference(_lastActivity) < _idleLimit) {
      _armTimer();
      return;
    }
    _idleTimer?.cancel();
    await _lockIfConfigured();
  }

  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    // Lock TAJIR as soon as it is no longer in the foreground. Do not sign out:
    // retaining the persisted Supabase session allows the saved four-digit PIN
    // to unlock the same account offline when the user returns.
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _idleTimer?.cancel();
      _lockIfConfigured();
    } else if (state == AppLifecycleState.resumed) {
      // If the app was backgrounded, the lock overlay remains in place until
      // the user explicitly enters the local PIN. Never bypass it on resume.
      if (!_locked && tajirBackendConfigured &&
          Supabase.instance.client.auth.currentSession != null) {
        _lastActivity = DateTime.now();
        _armTimer();
      }
    }
  }

  @override Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (_) => _recordActivity(),
    onPointerSignal: (_) => _recordActivity(),
    child: Stack(fit: StackFit.expand, children: [widget.child, if (_locked) Positioned.fill(child: _buildLockScreen())]),
  );

  @override void dispose() {
    _idleTimer?.cancel();
    _authSubscription?.cancel();
    _unlockPin.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  static const previewMode =
      bool.fromEnvironment('TAJIR_PREVIEW');

  @override
  Widget build(BuildContext context) {
    if (previewMode) {
      return const DemoLoginPage();
    }

    return StreamBuilder<AuthState>(
      stream: Supabase.instance.client.auth.onAuthStateChange,
      builder: (context, snapshot) {
        if (Supabase.instance.client.auth.currentSession == null) {
          return const AuthChoicePage();
        }
        return const AccountRouter();
      },
    );
  }
}


class ProviderRegistrationPage extends StatefulWidget {
  final String roleCode;
  final String roleName;
  const ProviderRegistrationPage({super.key, required this.roleCode, required this.roleName});

  @override
  State<ProviderRegistrationPage> createState() => _ProviderRegistrationPageState();
}

class _ProviderRegistrationPageState extends State<ProviderRegistrationPage> {
  final name = TextEditingController();
  final nationalId = TextEditingController();
  final nationalIdFullName = TextEditingController();
  final phone = TextEditingController();
  final business = TextEditingController();
  final location = TextEditingController();
  final services = TextEditingController();
  final pin = TextEditingController();
  final confirmPin = TextEditingController();
  bool busy = false;
  String? error;

  bool get needsBusiness => widget.roleCode == 'mechanic' || widget.roleCode == 'auto_spares_owner';
  bool get needsLocation => widget.roleCode == 'mechanic' || widget.roleCode == 'auto_spares_owner';

  @override
  void dispose() {
    name.dispose(); nationalId.dispose(); nationalIdFullName.dispose(); phone.dispose(); business.dispose(); location.dispose();
    services.dispose(); pin.dispose(); confirmPin.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) return;
    setState(() { busy = true; error = null; });
    try {
      final normalized = normalizeKenyanPhone(phone.text);
      if (name.text.trim().length < 2) throw const FormatException('Enter your full name.');
      final idNumber = nationalId.text.replaceAll(RegExp(r'[^0-9]'), '');
      final idName = nationalIdFullName.text.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (!RegExp(r'^\d{7,8}$').hasMatch(idNumber)) throw const FormatException('Enter a valid Kenyan National ID number (7 or 8 digits).');
      if (idName.length < 2 || idName.length > 120) throw const FormatException('Enter the full name exactly as printed on your National ID.');
      if (name.text.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase() != idName.toLowerCase()) throw const FormatException('Your TAJIR full name must match the full name printed on your National ID.');
      if (!RegExp(r'^\d{4}$').hasMatch(pin.text)) throw const FormatException('Choose a four-digit PIN.');
      if (pin.text != confirmPin.text) throw const FormatException('The PIN entries do not match.');
      if (needsBusiness && business.text.trim().length < 2) {
        throw const FormatException('Enter your business or shop name.');
      }
      if (needsLocation && location.text.trim().length < 2) {
        throw const FormatException('Enter your business location.');
      }

      final db = Supabase.instance.client;
      final response = await db.functions.invoke('tajir-provider-register', body: {
        'role_code': widget.roleCode,
        'full_name': name.text.trim(),
        'national_id': idNumber,
        'national_id_full_name': idName,
        'phone': normalized,
        'pin': pin.text,
        'business_name': business.text.trim(),
        'location': location.text.trim(),
        'services': services.text.split(',').map((v) => v.trim()).where((v) => v.isNotEmpty).take(8).toList(),
      });
      final data = response.data;
      if (response.status != 200 || data is! Map || data['success'] != true) {
        throw FormatException(data is Map
          ? (friendlyError(data['error'] ?? 'Registration failed.') ?? 'Registration failed.')
          : 'Registration failed. Please try again.');
      }

      try {
        await db.auth.signInWithPassword(
          email: tajirLoginEmail(normalized),
          password: staffAuthPassword(pin.text),
        );
        await cacheTajirLocalUnlockPin(pin.text);
        if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
      } on AuthException {
        if (mounted) setState(() => error = 'Your account has been created. Return to Sign in and use your phone number and PIN.');
      }
    } on FunctionException catch (e) {
      final details = e.details;
      if (mounted) setState(() => error = details is Map
        ? (friendlyError(details['error'] ?? 'Registration failed.') ?? 'Registration failed.')
        : (e.reasonPhrase ?? 'Registration failed.'));
    } catch (e) {
      if (mounted) setState(() => error = friendlyError(e).replaceFirst('FormatException: ', ''));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Join as ${widget.roleName}')),
    body: SafeArea(child: Center(child: SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460),
        child: Card(child: Padding(padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const BrandMark(),
            const SizedBox(height: 12),
            Text('${widget.roleName} registration', textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            const Text('Create your account directly. TAJIR verification may still be required before assets, repair work or spare-parts stock can be activated.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.black54)),
            const SizedBox(height: 18),
            TextField(controller: name, textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Full name for your TAJIR account', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(controller: nationalId, keyboardType: TextInputType.number, maxLength: 8,
              decoration: const InputDecoration(labelText: 'Kenyan National ID number', border: OutlineInputBorder(), counterText: '')),
            const SizedBox(height: 12),
            TextField(controller: nationalIdFullName, textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Full name exactly as printed on National ID', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(controller: phone, keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone number', hintText: '07XXXXXXXX', border: OutlineInputBorder())),
            if (needsBusiness) ...[
              const SizedBox(height: 12),
              TextField(controller: business, textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: widget.roleCode == 'auto_spares_owner' ? 'Shop name' : 'Business / company name', border: const OutlineInputBorder())),
            ],
            if (needsLocation) ...[
              const SizedBox(height: 12),
              TextField(controller: location, textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Business location / town', border: OutlineInputBorder())),
            ],
            if (widget.roleCode == 'mechanic') ...[
              const SizedBox(height: 12),
              TextField(controller: services,
                decoration: const InputDecoration(labelText: 'Services offered (separate with commas)', hintText: 'Engine repair, tyres, electrical', border: OutlineInputBorder())),
            ],
            const SizedBox(height: 12),
            TextField(controller: pin, keyboardType: TextInputType.number, obscureText: true, maxLength: 4,
              decoration: const InputDecoration(labelText: 'Create four-digit PIN', border: OutlineInputBorder(), counterText: '')),
            const SizedBox(height: 8),
            TextField(controller: confirmPin, keyboardType: TextInputType.number, obscureText: true, maxLength: 4,
              decoration: const InputDecoration(labelText: 'Confirm PIN', border: OutlineInputBorder(), counterText: '')),
            if (error != null) Padding(padding: const EdgeInsets.only(top: 12),
              child: Text(error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red))),
            const SizedBox(height: 16),
            SizedBox(height: 48, child: FilledButton(
              onPressed: busy ? null : submit,
              child: Text(busy ? 'Creating account…' : 'Create account'),
            )),
            const SizedBox(height: 8),
            const Text('Your PIN is private. Do not share it with anyone.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: Colors.black54)),
          ]),
        )),
      ),
    ))),
  );
}

class AuthChoicePage extends StatelessWidget {
  const AuthChoicePage({super.key});

  void _openLogin(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const LoginPage()),
    );
  }

  void _openClient(BuildContext context, {required bool createAccount}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CustomerAuthPage(startInCreateAccount: createAccount),
      ),
    );
  }

  Future<void> _explainApproval(BuildContext context, String role) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Join as $role'),
        content: Text(
          'This account category requires TAJIR approval. '
          'Please contact the TAJIR support to have your account created '
          'or your existing account assigned to this role. '
          'Your account must not receive service permissions before approval.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              _openLogin(context);
            },
            child: const Text('I already have an account'),
          ),
        ],
      ),
    );
  }

  Widget _accountCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required Color roleColor,
    required VoidCallback onLogin,
    required VoidCallback onJoin,
  }) {
    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: 1,
      shadowColor: roleColor.withOpacity(.14),
      color: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: roleColor.withOpacity(.18)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Lightweight, locally rendered role artwork: no remote image loading
            // or network dependency on the sign-in screen.
            Container(
              height: 62,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [roleColor.withOpacity(.16), roleColor.withOpacity(.045)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned(right: 16, top: -17,
                    child: Icon(icon, size: 92, color: roleColor.withOpacity(.08))),
                  Container(
                    width: 48, height: 48,
                    decoration: BoxDecoration(
                      color: roleColor.withOpacity(.13),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 29, color: roleColor),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 7),
            Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 5),
            Expanded(
              child: Text(
                subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, height: 1.2, color: Colors.black54),
              ),
            ),
            const SizedBox(height: 7),
            SizedBox(
              height: 34,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: onLogin,
                child: const Text('Sign in', style: TextStyle(fontSize: 12)),
              ),
            ),
            SizedBox(
              height: 32,
              child: TextButton(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: onJoin,
                child: const Text('Join TAJIR', style: TextStyle(fontSize: 11)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _joinProvider(BuildContext context, String roleCode, String roleName) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ProviderRegistrationPage(roleCode: roleCode, roleName: roleName),
    ));
  }

  Widget _tractorGroupCard(BuildContext context) {
    const tractorColor = Color(0xFF8B6B35);
    Widget roleRow(IconData icon, String role, String roleCode, String description) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Icon(icon, size: 19, color: tractorColor),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(role, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  Text(description, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10, color: Colors.black54)),
                ],
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => _openLogin(context),
              child: const Text('Sign in', style: TextStyle(fontSize: 11)),
            ),
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 5),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => _joinProvider(context, roleCode, role),
              child: const Text('Join', style: TextStyle(fontSize: 11)),
            ),
          ],
        ),
      );
    }

    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: 1,
      shadowColor: tractorColor.withOpacity(.14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: tractorColor.withOpacity(.22)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(11, 10, 11, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 39, height: 39,
                  decoration: BoxDecoration(
                    color: tractorColor.withOpacity(.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.agriculture, color: tractorColor, size: 23),
                ),
                const SizedBox(width: 9),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Tractor & Auto-Spare Services', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                      Text('Register directly • Verification protects service operations', style: TextStyle(fontSize: 10, color: Colors.black54)),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 12),
            roleRow(Icons.agriculture, 'Tractor Owner', 'tractor_owner', 'Manage tractors and assign drivers'),
            roleRow(Icons.local_shipping_outlined, 'Tractor Driver', 'driver', 'View and complete assigned jobs'),
            roleRow(Icons.handyman_outlined, 'Mechanic', 'mechanic', 'Handle repairs and spare-part requests'),
            roleRow(Icons.settings_outlined, 'Auto-Spare Owner', 'auto_spares_owner', 'Manage spare-parts stock and fulfil requests'),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 22, 18, 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const BrandMark(),
                const SizedBox(height: 12),
                const Text(
                  'Welcome to TAJIR',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 27, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 5),
                const Text(
                  'Choose the account category you use to access TAJIR.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.black54),
                ),
                const SizedBox(height: 22),
                const Text(
                  'CHOOSE YOUR WORKSPACE',
                  textAlign: TextAlign.left,
                  style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w800,
                    color: brandGreen,
                  ),
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    // Keep account choices in a real responsive grid on phones
                    // as well as tablets; never collapse the sign-in choices into a list.
                    final columns = constraints.maxWidth >= 520 ? 3 : 2;
                    const spacing = 10.0;
                    final cardWidth = (constraints.maxWidth -
                        (columns - 1) * spacing) / columns;
                    final accounts = <Widget>[
                      SizedBox(
                        width: cardWidth,
                        height: 218,
                        child: _accountCard(
                          context,
                          icon: Icons.person_outline,
                          title: 'Client',
                          roleColor: const Color(0xFF168B72),
                          subtitle: 'Choose Buyer or Seller when registering. You can use either account without TAJIR approval; the TAJIR controls access to both.',
                          onLogin: () => _openClient(context, createAccount: false),
                          onJoin: () => _openClient(context, createAccount: true),
                        ),
                      ),
                      SizedBox(
                        width: cardWidth,
                        height: 218,
                        child: _accountCard(
                          context,
                          icon: Icons.badge_outlined,
                          title: 'Worker',
                          roleColor: const Color(0xFF687C42),
                          subtitle: 'Access assigned branch duties and authorised work records.',
                          onLogin: () => _openLogin(context),
                          onJoin: () => _joinProvider(context, 'worker', 'Worker'),
                        ),
                      ),
                      SizedBox(
                        width: cardWidth,
                        height: 232,
                        child: _accountCard(
                          context,
                          icon: Icons.admin_panel_settings_outlined,
                          title: 'TAJIR',
                          roleColor: brandGreen,
                          subtitle: 'Secure sign-in for authorised TAJIR administrators only.',
                          onLogin: () => _openLogin(context),
                          onJoin: () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const LoginPage(startInDirectorSetup: true)),
                          ),
                        ),
                      ),
                    ];
                    return GridView.count(
                      crossAxisCount: columns,
                      crossAxisSpacing: spacing,
                      mainAxisSpacing: spacing,
                      childAspectRatio: cardWidth / 218,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      children: accounts,
                    );
                  },
                ),
                const SizedBox(height: 14),
                // Keep tractor and auto-spares access as a full-width section.
                // The four role rows cannot fit inside a 218px grid tile on
                // small phones; clipping there made the Join/Sign in actions
                // appear missing or unresponsive.
                _tractorGroupCard(context),
                const SizedBox(height: 14),
                const Text(
                  'Buyer-only and Seller-only accounts can register freely. Only combined Buyer + Seller access requires TAJIR authorisation.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: Colors.black54),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class LoginPage extends StatefulWidget {
  final bool startInDirectorSetup;
  const LoginPage({super.key, this.startInDirectorSetup = false});
  @override State<LoginPage> createState() => _LoginPageState();
}

String staffAuthPassword(String pin) => 'TAJIR-PIN-$pin-Account#2026';
String tajirLoginEmail(String phone) => 'u${phone.replaceAll(RegExp(r'[^0-9]'), '')}@login.tajir.app';

class _LoginPageState extends State<LoginPage> {
  final phone = TextEditingController();
  final pin = TextEditingController();
  final confirmPin = TextEditingController();
  bool busy = false, setupDirector = false;
  String? error;

  @override
  void initState() {
    super.initState();
    setupDirector = widget.startInDirectorSetup;
  }

  @override
  void dispose() {
    phone.dispose();
    pin.dispose();
    confirmPin.dispose();
    super.dispose();
  }

  Future<void> showForgotPinHelp() async {
    final recoveryPhone = TextEditingController(text: phone.text.trim());
    final code = TextEditingController();
    final newPin = TextEditingController();
    final confirm = TextEditingController();
    bool codeSent = false;
    bool working = false;
    String? recoveryError;
    String? recoveryMessage;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Reset staff PIN'),
          content: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('A six-digit verification code will be sent to the registered staff phone number.'),
              const SizedBox(height: 12),
              TextField(controller: recoveryPhone, keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Registered staff phone', hintText: '07XXXXXXXX', border: OutlineInputBorder())),
              if (codeSent) ...[
                const SizedBox(height: 12),
                TextField(controller: code, keyboardType: TextInputType.number, maxLength: 6,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Six-digit SMS code', border: OutlineInputBorder(), counterText: '')),
                const SizedBox(height: 10),
                TextField(controller: newPin, keyboardType: TextInputType.number, obscureText: true, maxLength: 4,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'New four-digit PIN', border: OutlineInputBorder(), counterText: '')),
                const SizedBox(height: 10),
                TextField(controller: confirm, keyboardType: TextInputType.number, obscureText: true, maxLength: 4,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Confirm new PIN', border: OutlineInputBorder(), counterText: '')),
              ],
              if (recoveryMessage != null) Padding(padding: const EdgeInsets.only(top: 10),
                child: Text(recoveryMessage!, style: const TextStyle(color: brandGreen))),
              if (recoveryError != null) Padding(padding: const EdgeInsets.only(top: 10),
                child: Text(recoveryError!, style: const TextStyle(color: Colors.red))),
            ],
          )),
          actions: [
            TextButton(onPressed: working ? null : () => Navigator.pop(dialogContext), child: const Text('Close')),
            if (!codeSent)
              FilledButton(
                onPressed: working ? null : () async {
                  setDialogState(() { working = true; recoveryError = null; recoveryMessage = null; });
                  try {
                    final result = await Supabase.instance.client.functions.invoke(
                      'tajir-staff-pin-recovery',
                      body: {'action': 'request', 'phone': recoveryPhone.text.trim()},
                    );
                    final data = result.data;
                    if (result.status != 200 || data is! Map || data['success'] != true) {
                      throw FormatException(data is Map ? (data['error']?.toString() ?? 'Could not request a code.') : 'Could not request a code.');
                    }
                    setDialogState(() {
                      codeSent = true;
                      recoveryMessage = 'If this is an active staff account, a code will arrive by SMS. It expires in five minutes.';
                    });
                  } catch (e) {
                    setDialogState(() => recoveryError = friendlyError(e));
                  }
                  setDialogState(() => working = false);
                },
                child: Text(working ? 'Sending…' : 'Send verification code'),
              )
            else
              FilledButton(
                onPressed: working ? null : () async {
                  if (code.text.trim().length != 6 || int.tryParse(code.text.trim()) == null ||
                      newPin.text.trim().length != 4 || int.tryParse(newPin.text.trim()) == null ||
                      newPin.text.trim() != confirm.text.trim()) {
                    setDialogState(() => recoveryError = 'Enter the six-digit code and matching four-digit PINs.');
                    return;
                  }
                  setDialogState(() { working = true; recoveryError = null; recoveryMessage = null; });
                  try {
                    final result = await Supabase.instance.client.functions.invoke(
                      'tajir-staff-pin-recovery',
                      body: {
                        'action': 'verify',
                        'phone': recoveryPhone.text.trim(),
                        'code': code.text.trim(),
                        'new_pin': newPin.text.trim(),
                      },
                    );
                    final data = result.data;
                    if (result.status != 200 || data is! Map || data['success'] != true) {
                      throw FormatException(data is Map ? (data['error']?.toString() ?? 'PIN reset failed.') : 'PIN reset failed.');
                    }
                    if (mounted) setState(() => error = 'Your staff PIN has been reset. Sign in using your new PIN.');
                    if (dialogContext.mounted) Navigator.pop(dialogContext);
                  } catch (e) {
                    setDialogState(() => recoveryError = friendlyError(e));
                  }
                  if (dialogContext.mounted) setDialogState(() => working = false);
                },
                child: Text(working ? 'Verifying…' : 'Verify code and reset PIN'),
              ),
          ],
        ),
      ),
    );
    recoveryPhone.dispose();
    code.dispose();
    newPin.dispose();
    confirm.dispose();
  }

  Future<void> submit() async {
    setState(() { busy = true; error = null; });
    try {
      final db = Supabase.instance.client;
      {
        final normalized = normalizeKenyanPhone(phone.text);
        if (!RegExp(r'^\d{4}$').hasMatch(pin.text)) {
          throw const FormatException('Enter a four-digit PIN.');
        }
        if (setupDirector) {
          const allowedDirectorPhones = {'0713971207', '254713971207', '0700020140', '254700020140'};
          final directorDigits = normalized.replaceAll('+', '');
          if (!allowedDirectorPhones.contains(directorDigits)) {
            throw const FormatException('TAJIR Director registration is restricted to Mercy (0713971207) and Edwin (0700020140). Register using your own role instead.');
          }
          if (pin.text != confirmPin.text) {
            throw const FormatException('The PIN entries do not match.');
          }
          final response = await db.functions.invoke(
            'tajir-director-setup',
            body: {'phone': phone.text.trim(), 'pin': pin.text},
          );
          if (response.status != 200) {
            final data = response.data;
            throw FormatException(data is Map ? (friendlyError(data['error'] ?? 'Something went wrong.') ?? 'TAJIR setup failed.') : 'TAJIR setup failed.');
          }
        }
        await db.auth.signInWithPassword(
          email: tajirLoginEmail(normalized),
          password: staffAuthPassword(pin.text),
        );
        await cacheTajirLocalUnlockPin(pin.text);
        // AuthGate reacts to the new session. Close the pushed login route so
        // the authenticated TAJIR/Staff workspace is visible immediately.
        if (mounted) {
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => error = friendlyError(e));
    } on FunctionException catch (e) {
      final details = e.details;
      if (mounted) setState(() => error = details is Map ? (friendlyError(details['error'] ?? 'Something went wrong.') ?? e.reasonPhrase ?? 'TAJIR setup failed.') : (e.reasonPhrase ?? 'TAJIR setup failed.'));
    } catch (e) {
      if (mounted) setState(() => error = friendlyError(e).replaceFirst('FormatException: ', ''));
    }
    if (mounted) setState(() => busy = false);
  }

  @override Widget build(BuildContext context) => Scaffold(
    body: Center(child: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420),
        child: Card(child: Padding(padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const BrandMark(),
            const SizedBox(height: 24),
            Text(setupDirector ? 'Set up TAJIR access' : 'Staff sign in',
              style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 18),
            TextField(controller: phone, keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone number', hintText: '07XXXXXXXX', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              TextField(controller: pin, keyboardType: TextInputType.number, obscureText: true, maxLength: 4,
                decoration: const InputDecoration(labelText: 'Four-digit PIN', border: OutlineInputBorder(), counterText: '')),
              if (setupDirector) ...[
                const SizedBox(height: 12),
                TextField(controller: confirmPin, keyboardType: TextInputType.number, obscureText: true, maxLength: 4,
                  decoration: const InputDecoration(labelText: 'Confirm four-digit PIN', border: OutlineInputBorder(), counterText: '')),
              ],
              const SizedBox(height: 6),
              Text(setupDirector
                ? 'Director setup is restricted to the authorised TAJIR contacts. All other roles can register directly from the account selection screen.'
                : 'Enter the phone number and PIN you used when registering your TAJIR account.',
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: Colors.black54)),
            if (error != null) Padding(padding: const EdgeInsets.only(top: 12),
              child: Text(error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red))),
            const SizedBox(height: 16),
            SizedBox(width: double.infinity, child: FilledButton(
              onPressed: busy ? null : submit,
              child: Text(busy ? 'Please wait…' : setupDirector ? 'Set up and sign in' : 'Sign in'),
            )),
            TextButton(onPressed: busy ? null : showForgotPinHelp,
              child: const Text('Forgot PIN?')),
            TextButton(onPressed: busy ? null : () => setState(() { setupDirector = !setupDirector; error = null; }),
              child: Text(setupDirector ? 'I already set up my PIN — sign in' : 'First time? Set up director PIN')),
            TextButton(onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const CustomerAuthPage())),
              child: const Text('Client sign in / register')),
          ]),
        )),
      ),
    )),
  );
}

String normalizeKenyanPhone(String input) {
  var digits = input.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length == 10 && digits.startsWith('0')) digits = '254' + digits.substring(1);
  if (digits.length == 12 && digits.startsWith('254')) return '+' + digits;
  throw const FormatException('Enter a valid Kenyan phone number, e.g. 0712345678.');
}

class CustomerAuthPage extends StatefulWidget {
  final bool startInCreateAccount;
  const CustomerAuthPage({super.key, this.startInCreateAccount = true});
  @override State<CustomerAuthPage> createState() => _CustomerAuthPageState();
}
class _CustomerAuthPageState extends State<CustomerAuthPage> {
  final name = TextEditingController();
  final phone = TextEditingController();
  final nationalId = TextEditingController();
  final nationalIdFullName = TextEditingController();
  final pin = TextEditingController();
  final confirmPin = TextEditingController();
  bool createAccount = true, busy = false;
  String selectedMarketplaceAccount = 'buyer';
  String? message;
  @override void initState() {
    super.initState();
    createAccount = widget.startInCreateAccount;
  }
  @override void dispose() {
    name.dispose(); phone.dispose(); nationalId.dispose(); nationalIdFullName.dispose(); pin.dispose(); confirmPin.dispose(); super.dispose();
  }

  Future<void> showForgotPinHelp() async {
    final recoveryPhone = TextEditingController(text: phone.text.trim());
    final code = TextEditingController();
    final newPin = TextEditingController();
    final confirm = TextEditingController();
    bool codeSent = false;
    bool working = false;
    String? recoveryError;
    String? recoveryMessage;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Reset your customer PIN'),
          content: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('We will send a six-digit verification code to your registered phone number.'),
              const SizedBox(height: 12),
              TextField(controller: recoveryPhone, keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Registered phone number', hintText: '07XXXXXXXX', border: OutlineInputBorder())),
              if (codeSent) ...[
                const SizedBox(height: 12),
                TextField(controller: code, keyboardType: TextInputType.number, maxLength: 6,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Six-digit SMS code', border: OutlineInputBorder(), counterText: '')),
                const SizedBox(height: 10),
                TextField(controller: newPin, keyboardType: TextInputType.number, obscureText: true, maxLength: 4,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'New four-digit PIN', border: OutlineInputBorder(), counterText: '')),
                const SizedBox(height: 10),
                TextField(controller: confirm, keyboardType: TextInputType.number, obscureText: true, maxLength: 4,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Confirm new PIN', border: OutlineInputBorder(), counterText: '')),
              ],
              if (recoveryMessage != null) Padding(padding: const EdgeInsets.only(top: 10),
                child: Text(recoveryMessage!, style: const TextStyle(color: brandGreen))),
              if (recoveryError != null) Padding(padding: const EdgeInsets.only(top: 10),
                child: Text(recoveryError!, style: const TextStyle(color: Colors.red))),
            ],
          )),
          actions: [
            TextButton(onPressed: working ? null : () => Navigator.pop(dialogContext), child: const Text('Close')),
            if (!codeSent)
              FilledButton(
                onPressed: working ? null : () async {
                  setDialogState(() { working = true; recoveryError = null; recoveryMessage = null; });
                  try {
                    final result = await Supabase.instance.client.functions.invoke(
                      'tajir-customer-pin-recovery',
                      body: {'action': 'request', 'phone': recoveryPhone.text.trim()},
                    );
                    final data = result.data;
                    if (result.status != 200 || data is! Map || data['success'] != true) {
                      throw FormatException(data is Map ? (data['error']?.toString() ?? 'Could not request a code.') : 'Could not request a code.');
                    }
                    setDialogState(() {
                      codeSent = true;
                      recoveryMessage = 'If this is a registered active customer number, a code will arrive by SMS. The code expires in five minutes.';
                    });
                  } catch (e) {
                    setDialogState(() => recoveryError = friendlyError(e));
                  }
                  setDialogState(() => working = false);
                },
                child: Text(working ? 'Sending…' : 'Send verification code'),
              )
            else
              FilledButton(
                onPressed: working ? null : () async {
                  if (code.text.trim().length != 6 || int.tryParse(code.text.trim()) == null ||
                      newPin.text.trim().length != 4 || int.tryParse(newPin.text.trim()) == null ||
                      newPin.text.trim() != confirm.text.trim()) {
                    setDialogState(() => recoveryError = 'Enter the six-digit code and matching four-digit PINs.');
                    return;
                  }
                  setDialogState(() { working = true; recoveryError = null; recoveryMessage = null; });
                  try {
                    final result = await Supabase.instance.client.functions.invoke(
                      'tajir-customer-pin-recovery',
                      body: {
                        'action': 'verify',
                        'phone': recoveryPhone.text.trim(),
                        'code': code.text.trim(),
                        'new_pin': newPin.text.trim(),
                      },
                    );
                    final data = result.data;
                    if (result.status != 200 || data is! Map || data['success'] != true) {
                      throw FormatException(data is Map ? (data['error']?.toString() ?? 'PIN reset failed.') : 'PIN reset failed.');
                    }
                    if (mounted) setState(() => message = 'Your PIN has been reset. Sign in using your new PIN.');
                    if (dialogContext.mounted) Navigator.pop(dialogContext);
                  } catch (e) {
                    setDialogState(() => recoveryError = friendlyError(e));
                  }
                  if (dialogContext.mounted) setDialogState(() => working = false);
                },
                child: Text(working ? 'Verifying…' : 'Verify code and reset PIN'),
              ),
          ],
        ),
      ),
    );
    recoveryPhone.dispose();
    code.dispose();
    newPin.dispose();
    confirm.dispose();
  }

  Future<void> signInCustomerWithPin(SupabaseClient db, String normalizedPhone, String customerPin) async {
    final response = await db.functions.invoke(
      'tajir-customer-login',
      body: {'phone': normalizedPhone, 'pin': customerPin},
    );
    final data = response.data;
    if (response.status != 200 || data is! Map || data['success'] != true || data['token_hash'] == null) {
      throw FormatException(data is Map ? (friendlyError(data['error'] ?? 'Something went wrong.') ?? 'Customer sign-in failed.') : 'Customer sign-in failed.');
    }
    await db.auth.verifyOTP(tokenHash: data['token_hash'].toString(), type: OtpType.magiclink);
    await cacheTajirLocalUnlockPin(customerPin);
  }

  Future<void> submit() async {
    setState(() { busy = true; message = null; });
    try {
      final db = Supabase.instance.client;
      final normalized = normalizeKenyanPhone(phone.text);
      if (createAccount && (nationalId.text.trim().length < 7 ||
          nationalId.text.trim().length > 8 ||
          int.tryParse(nationalId.text.trim()) == null)) {
        throw const FormatException('Enter a valid Kenyan National ID number (7 or 8 digits).');
      }
      final idName = nationalIdFullName.text.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (createAccount && (idName.length < 2 || idName.length > 120)) {
        throw const FormatException('Enter the full name exactly as printed on your National ID.');
      }
      if (createAccount && name.text.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase() != idName.toLowerCase()) {
        throw const FormatException('Your TAJIR full name must match the full name printed on your National ID.');
      }
      if (pin.text.length != 4 || int.tryParse(pin.text) == null) {
        throw const FormatException('Enter your four-digit PIN.');
      }
      if (createAccount) {
        if (name.text.trim().length < 2) throw const FormatException('Enter your full legal name as shown on your National ID.');
        if (pin.text != confirmPin.text) throw const FormatException('The PIN entries do not match.');
        final response = await db.functions.invoke(
          'tajir-customer-register',
          body: {'full_name': name.text.trim(), 'phone': normalized, 'pin': pin.text, 'national_id': nationalId.text.trim(), 'national_id_full_name': idName, 'customer_type': selectedMarketplaceAccount},
        );
        final resultData = response.data;
        if (response.status != 200 || resultData is! Map || resultData['success'] != true) {
          final data = resultData;
          throw FormatException(data is Map ? (friendlyError(data['error'] ?? 'Something went wrong.') ?? 'Customer registration failed.') : 'Customer registration failed.');
        }
        await signInCustomerWithPin(db, normalized, pin.text);
        if (!mounted) return;
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const CustomerPortalPage()), (route) => false);
      } else {
        await signInCustomerWithPin(db, normalized, pin.text);
        final result = await db.rpc('get_my_account_status');
        final rows = List<Map<String,dynamic>>.from(result);
        if (rows.isEmpty || rows.first['is_customer'] != true) {
          throw const FormatException('No customer account is linked to this phone number. Please register first.');
        }
        if (!mounted) return;
        Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const CustomerPortalPage()), (route) => false);
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => message = friendlyError(e));
    } catch (e) {
      if (mounted) setState(() => message = friendlyError(e).replaceFirst('FormatException: ', ''));
    }
    if (mounted) setState(() => busy = false);
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('TAJIR client account')),
    body: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(20),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440),
        child: Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(
          mainAxisSize: MainAxisSize.min, children: [
            const BrandMark(), const SizedBox(height: 18),
            Text(createAccount ? 'Register as a TAJIR client' : 'Client sign in',
              style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            const Text('Choose Buyer or Seller. You can use either account immediately; the TAJIR must authorize access to both.', textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Colors.black54)),
            const SizedBox(height: 10),
            const Text('Your National ID is used to help prevent duplicate accounts. TAJIR stores a protected verification code, not the full ID number. Entering an ID does not mean it has been checked against government records.', textAlign: TextAlign.center,
              style: TextStyle(color: Colors.black54, fontSize: 12)),
            const SizedBox(height: 16),
            if (createAccount) ...[
              const Align(alignment: Alignment.centerLeft, child: Text('Choose account type', style: TextStyle(fontWeight: FontWeight.w600))),
              const SizedBox(height: 8),
              RadioListTile<String>(
                contentPadding: EdgeInsets.zero,
                value: 'buyer',
                groupValue: selectedMarketplaceAccount,
                onChanged: busy ? null : (v) => setState(() => selectedMarketplaceAccount = v!),
                title: const Text('Buyer account'),
                subtitle: const Text('Buy products and request services'),
              ),
              RadioListTile<String>(
                contentPadding: EdgeInsets.zero,
                value: 'seller',
                groupValue: selectedMarketplaceAccount,
                onChanged: busy ? null : (v) => setState(() => selectedMarketplaceAccount = v!),
                title: const Text('Seller account'),
                subtitle: const Text('List products and sell through TAJIR'),
              ),
              const Text('To use both buyer and seller accounts, request authorization from the TAJIR.', style: TextStyle(fontSize: 12, color: Colors.black54)),
              const SizedBox(height: 12),
            ],
            if (createAccount) TextField(controller: name, textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Full name', border: OutlineInputBorder())),
            if (createAccount) const SizedBox(height: 12),
            TextField(controller: phone, keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone number', hintText: '07XXXXXXXX', border: OutlineInputBorder())),
            if (createAccount) const SizedBox(height: 12),
            if (createAccount) TextField(
              controller: nationalId,
              keyboardType: TextInputType.number,
              maxLength: 8,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'National ID number',
                hintText: 'Enter 7 or 8 digits',
                helperText: 'Required for registration. Protected and used to prevent duplicate accounts.',
                border: OutlineInputBorder(),
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            TextField(controller: pin, keyboardType: TextInputType.number, obscureText: true, maxLength: 4,
              decoration: InputDecoration(labelText: createAccount ? 'Four-digit PIN' : 'PIN', border: const OutlineInputBorder(), counterText: '')),
            if (createAccount) const SizedBox(height: 12),
            if (createAccount) TextField(controller: confirmPin, keyboardType: TextInputType.number, obscureText: true, maxLength: 4,
              decoration: const InputDecoration(labelText: 'Confirm four-digit PIN', border: OutlineInputBorder(), counterText: '')),
            if (message != null) Padding(padding: const EdgeInsets.only(top: 12),
              child: Text(message!, style: const TextStyle(color: Colors.red))),
            const SizedBox(height: 16),
            SizedBox(width: double.infinity, child: FilledButton(onPressed: busy ? null : submit,
              child: Text(busy ? 'Please wait…' : createAccount ? 'Create account' : 'Sign in'))),
            if (!createAccount)
              TextButton(onPressed: busy ? null : showForgotPinHelp,
                child: const Text('Forgot PIN?')),
            TextButton(onPressed: busy ? null : () => setState(() { createAccount = !createAccount; message = null; }),
              child: Text(createAccount ? 'Already registered? Sign in' : 'New customer? Register')),
          ],
        ))),
      )),
    ),
  );
}

class CustomerPendingPage extends StatelessWidget {
  const CustomerPendingPage({super.key});
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('TAJIR account approval')),
    body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(
      mainAxisSize: MainAxisSize.min, children: const [
        Icon(Icons.hourglass_top, size: 64, color: brandGold),
        SizedBox(height: 16),
        Text('Customer account unavailable', style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
        SizedBox(height: 10),
        Text('This customer account is not active. Please contact TAJIR support for assistance.', textAlign: TextAlign.center),
      ],
    ))),
  );
}


class BranchRequestPanel extends StatefulWidget {
  const BranchRequestPanel({super.key});
  @override State<BranchRequestPanel> createState() => _BranchRequestPanelState();
}
class _BranchRequestPanelState extends State<BranchRequestPanel> {
  final db=Supabase.instance.client;
  List<Map<String,dynamic>> branches=[],requests=[];
  String? selected,error; bool loading=true,saving=false;
  @override void initState(){super.initState();load();}
  Future<void> load() async {
    if(mounted)setState(()=>loading=true);
    try {
      final r=await Future.wait<dynamic>([
        db.from('branches').select('id,code,name').eq('is_active',true).order('name'),
        db.from('branch_requests').select('id,proposed_name,address,status,rejection_reason').order('created_at',ascending:false).limit(30),
      ]);
      branches=List<Map<String,dynamic>>.from(r[0]);requests=List<Map<String,dynamic>>.from(r[1]);
      if(selected==null||!branches.any((b)=>b['id'].toString()==selected))selected=branches.isEmpty?null:branches.first['id'].toString();
      error=null;
    } catch(e){error=friendlyError(e);}
    if(mounted)setState(()=>loading=false);
  }
  Future<void> choose(String? v) async {
    if(v==null)return;setState(()=>saving=true);
    try {await db.rpc('set_my_default_branch',params:{'p_branch_id':v});selected=v;if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Branch selection saved.')));}
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not save branch: '+friendlyError(e))));}
    if(mounted)setState(()=>saving=false);
  }
  Future<void> request() async {
    final name=TextEditingController(),code=TextEditingController(),address=TextEditingController(),notes=TextEditingController();
    final ok=await showDialog<bool>(context:context,builder:(d)=>AlertDialog(title:const Text('Request a new branch'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextField(controller:name,decoration:const InputDecoration(labelText:'Branch name *')),
      TextField(controller:code,decoration:const InputDecoration(labelText:'Suggested code (optional)')),
      TextField(controller:address,decoration:const InputDecoration(labelText:'Town / area / address')),
      TextField(controller:notes,maxLines:2,decoration:const InputDecoration(labelText:'Additional details')),
      const Text('A director must approve the request before the branch becomes selectable.',style:TextStyle(fontSize:12)),
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(d,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(d,true),child:const Text('Submit'))]));
    if(ok==true){
      try{
        if(name.text.trim().length<2)throw const FormatException('Enter a branch name.');
        await db.from('branch_requests').insert({'proposed_name':name.text.trim(),'proposed_code':code.text.trim().isEmpty?null:code.text.trim().toUpperCase(),'address':address.text.trim().isEmpty?null:address.text.trim(),'notes':notes.text.trim().isEmpty?null:notes.text.trim(),'submitted_by':db.auth.currentUser!.id});
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Branch request sent to the directors.')));
        await load();
      }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Request failed: '+friendlyError(e))));}
    }
    name.dispose();code.dispose();address.dispose();notes.dispose();
  }
  @override Widget build(BuildContext context)=>RefreshIndicator(onRefresh:load,child:ListView(padding:const EdgeInsets.all(16),children:[
    const Text('Your branch',style:TextStyle(fontSize:21,fontWeight:FontWeight.bold)),
    const Text('Choose the approved branch where you operate.'),
    if(loading)const LinearProgressIndicator(),
    if(branches.isNotEmpty)DropdownButtonFormField<String>(value:selected,decoration:const InputDecoration(labelText:'Select branch',border:OutlineInputBorder()),items:branches.map((b)=>DropdownMenuItem(value:b['id'].toString(),child:Text(b['name'].toString()+' ('+b['code'].toString()+')'))).toList(),onChanged:saving?null:choose),
    OutlinedButton.icon(onPressed:request,icon:const Icon(Icons.add_location_alt),label:const Text('Request a new branch')),
    if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
    const Divider(height:28),const Text('Your branch requests',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
    if(!loading&&requests.isEmpty)const Text('No branch requests submitted.'),
    ...requests.map((r)=>Card(child:ListTile(title:Text(r['proposed_name'].toString()),subtitle:Text((r['address']??'Address not provided').toString()+(r['rejection_reason']==null?'':' • '+r['rejection_reason'].toString())),trailing:Text(r['status'].toString().toUpperCase())))),
  ]));
}

class AccountSecurityPage extends StatefulWidget {
  const AccountSecurityPage({super.key});
  @override State<AccountSecurityPage> createState() => _AccountSecurityPageState();
}
class _AccountSecurityPageState extends State<AccountSecurityPage> {
  final currentPin = TextEditingController(), newPin = TextEditingController(), confirmPin = TextEditingController();
  bool isCustomer = false, loading = true, busy = false;
  String? error;
  @override void initState() { super.initState(); loadAccount(); }
  @override void dispose() { currentPin.dispose(); newPin.dispose(); confirmPin.dispose(); super.dispose(); }
  Future<void> loadAccount() async {
    try {
      final db = Supabase.instance.client;
      final row = await db.from('customers').select('id').eq('profile_id', db.auth.currentUser!.id).maybeSingle();
      if (mounted) setState(() { isCustomer = row != null; loading = false; });
    } catch (e) { if (mounted) setState(() { error = friendlyError(e); loading = false; }); }
  }
  Future<void> savePin() async {
    final oldPin = currentPin.text.trim(), nextPin = newPin.text.trim();
    if (oldPin.length != 4 || int.tryParse(oldPin) == null || nextPin.length != 4 || int.tryParse(nextPin) == null) { setState(() => error = 'Enter your current PIN and a new four-digit PIN.'); return; }
    if (nextPin != confirmPin.text.trim()) { setState(() => error = 'The new PIN entries do not match.'); return; }
    if (oldPin == nextPin) { setState(() => error = 'Choose a different PIN from your current PIN.'); return; }
    setState(() { busy = true; error = null; });
    try {
      final db = Supabase.instance.client;
      if (isCustomer) {
        final response = await db.functions.invoke('tajir-customer-change-pin', body: {'current_pin': oldPin, 'new_pin': nextPin});
        final data = response.data;
        if (response.status != 200 || data is! Map || data['success'] != true) throw FormatException(data is Map ? (friendlyError(data['error'] ?? 'Something went wrong.') ?? 'PIN update failed.') : 'PIN update failed.');
      } else {
        await db.auth.updateUser(UserAttributes(password: staffAuthPassword(nextPin), currentPassword: staffAuthPassword(oldPin)));
      }
      if (!mounted) return;
      currentPin.clear(); newPin.clear(); confirmPin.clear();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Your PIN has been changed successfully.')));
    } on AuthException catch (e) { if (mounted) setState(() => error = friendlyError(e)); }
      catch (e) { if (mounted) setState(() => error = friendlyError(e).replaceFirst('FormatException: ', '')); }
    if (mounted) setState(() => busy = false);
  }
  Future<void> forgotPin() async {
    await showDialog<void>(context: context, builder: (d) => AlertDialog(
      title: const Text('Forgot your PIN?'),
      content: Text(isCustomer ? 'Contact the TAJIR support to verify your identity and reset your customer PIN from Customers. Never share your old PIN.' : 'Contact the TAJIR support or authorised account administrator for identity verification and a secure PIN reset. Do not share your current PIN.'),
      actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Close'))],
    ));
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Account security')),
    body: loading ? const Center(child: CircularProgressIndicator()) : ListView(padding: const EdgeInsets.all(20), children: [
      const Icon(Icons.shield_outlined, size: 52, color: brandGreen),
      const Text('Change your four-digit PIN', textAlign: TextAlign.center, style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
      const Text('Your PIN is private. Do not share it with anyone.', textAlign: TextAlign.center),
      const SizedBox(height: 20),
      TextField(controller: currentPin, obscureText: true, keyboardType: TextInputType.number, maxLength: 4, decoration: const InputDecoration(labelText: 'Current PIN', border: OutlineInputBorder(), counterText: '')),
      const SizedBox(height: 10),
      TextField(controller: newPin, obscureText: true, keyboardType: TextInputType.number, maxLength: 4, decoration: const InputDecoration(labelText: 'New four-digit PIN', border: OutlineInputBorder(), counterText: '')),
      const SizedBox(height: 10),
      TextField(controller: confirmPin, obscureText: true, keyboardType: TextInputType.number, maxLength: 4, decoration: const InputDecoration(labelText: 'Confirm new PIN', border: OutlineInputBorder(), counterText: '')),
      if (error != null) Text(error!, style: const TextStyle(color: Colors.red)),
      const SizedBox(height: 14),
      FilledButton(onPressed: busy ? null : savePin, child: Text(busy ? 'Saving…' : 'Change PIN')),
      TextButton(onPressed: busy ? null : forgotPin, child: const Text('Forgot PIN?')),
    ]),
  );
}
class CustomerPortalPage extends StatefulWidget {
 final String? profileIdOverride;
 final bool adminPreview;
 const CustomerPortalPage({super.key,this.profileIdOverride,this.adminPreview=false});
 @override State<CustomerPortalPage> createState()=>_CustomerPortalPageState();
}
class _CustomerPortalPageState extends State<CustomerPortalPage>{
 Map<String,dynamic>? c;
 bool busy=true;
 String? error;
 int? selectedSection;

 @override void initState(){super.initState();load(); WidgetsBinding.instance.addPostFrameCallback((_) => checkCustomerUpdates());}

 Future<void> checkCustomerUpdates({bool showStatus=false}) async {
  final found = await checkTajirUpdate();
  if (!mounted) return;
  if (found['status'] != 'available') {
   if(showStatus){
    final message=found['status']=='current'?'TAJIR is up to date.':(found['message']??'Could not check for updates.').toString();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message)));
   }
   return;
  }
  showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
   title:const Text('TAJIR update available'),
   content:Text('A newer version (${found['version']}) is ready. Update to get the latest improvements and fixes.'),
   actions:[
    TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Later')),
    FilledButton.icon(onPressed:()async{Navigator.pop(ctx);try{await openTajirUpdate(found['url'].toString());}catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not open the update link. Please try again.')));}},icon:const Icon(Icons.download),label:const Text('Download update')),
   ],
  ));
 }

 Future<void> load()async{
  if(mounted)setState(()=>busy=true);
  try{
   final db=Supabase.instance.client;
   final userId=widget.profileIdOverride??db.auth.currentUser!.id;
   final r=await db.from('customers').select('id,profile_id,full_name,phone,email,active,marketplace_can_buy,marketplace_can_sell').eq('profile_id',userId).maybeSingle();
   if(r==null||r['active']!=true)throw const FormatException('Customer account unavailable or inactive.');
   if(mounted)setState(()=>c=Map<String,dynamic>.from(r));
  }catch(e){if(mounted)setState(()=>error=friendlyError(e));}
  if(mounted)setState(()=>busy=false);
 }

 Future<void> openSellerDashboard() async {
  if(widget.adminPreview||busy)return;
  setState(()=>busy=true);
  try{
   await Supabase.instance.client.rpc('ensure_my_marketplace_seller_account');
   await load();
   if(!mounted)return;
   if(c==null||c!['marketplace_can_sell']!=true){
    throw const FormatException('Seller access could not be enabled. Please contact TAJIR support.');
   }
   setState(()=>selectedSection=1);
  }catch(e){
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));
  }finally{
   if(mounted)setState(()=>busy=false);
  }
 }

 Future<void> directorEditCustomerAccount() async {
  if(!widget.adminPreview||widget.profileIdOverride==null||c==null||busy)return;
  final name=TextEditingController(text:(c!['full_name']??'').toString());
  final phone=TextEditingController(text:(c!['phone']??'').toString());
  final email=TextEditingController(text:(c!['email']??'').toString());
  var active=c!['active']==true;
  var canBuy=c!['marketplace_can_buy']==true;
  var canSell=c!['marketplace_can_sell']==true;
  try{
   final patch=await showDialog<Map<String,dynamic>>(context:context,builder:(d){
    return StatefulBuilder(builder:(d,setDialogState)=>AlertDialog(
     title:const Text('Manage client account'),
     content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextField(controller:name,decoration:const InputDecoration(labelText:'Full name',border:OutlineInputBorder())),
      const SizedBox(height:10),
      TextField(controller:phone,keyboardType:TextInputType.phone,decoration:const InputDecoration(labelText:'Phone number',border:OutlineInputBorder())),
      const SizedBox(height:10),
      TextField(controller:email,keyboardType:TextInputType.emailAddress,decoration:const InputDecoration(labelText:'Email (optional)',border:OutlineInputBorder())),
      SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Active account'),value:active,onChanged:(v)=>setDialogState(()=>active=v)),
      SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Allow buying'),value:canBuy,onChanged:(v)=>setDialogState(()=>canBuy=v)),
      SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Allow selling'),value:canSell,onChanged:(v)=>setDialogState(()=>canSell=v)),
     ])),
     actions:[
      TextButton(onPressed:()=>Navigator.pop(d),child:const Text('Cancel')),
      FilledButton(onPressed:()=>Navigator.pop(d,{
       'full_name':name.text.trim(),'phone':phone.text.trim(),
       'email':email.text.trim().isEmpty?null:email.text.trim(),
       'active':active,'marketplace_can_buy':canBuy,'marketplace_can_sell':canSell
      }),child:const Text('Save changes'))
     ],
    ));
   });
   if(patch==null)return;
   if((patch['full_name'] as String).isEmpty||(patch['phone'] as String).isEmpty){
    throw const FormatException('Client name and phone number are required.');
   }
   setState(()=>busy=true);
   await Supabase.instance.client.rpc('tajir_director_update_account_record',params:{
    'p_table':'customers','p_record_id':c!['id'],'p_profile_id':widget.profileIdOverride,'p_patch':patch
   });
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Client account updated and recorded in the audit log.')));
   await load();
  }catch(e){
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));
  }finally{
   name.dispose();phone.dispose();email.dispose();
   if(mounted)setState(()=>busy=false);
  }
 }

 String sectionTitle(int section)=>const [
  'Buy Tajir Products','Sell Products','Purchase Requests',
  'Tractor & Machinery Services','My Bookings','My Branch','Buy from Farmers'
 ][section];

 Widget sectionPage(int section){
  final buy=c!['marketplace_can_buy']==true;
  final sell=c!['marketplace_can_sell']==true;
  switch(section){
   case 0:
    return buy
     ?CustomerMarketPage(customer:c!,mode:'buy',fertilizerOnly:false)
     :const CustomerLockedPage(title:'Buy TAJIR products',message:'This account is registered for selling only. Ask the TAJIR to authorize Buyer access if you also need to buy.',imageUrl:TajirPictures.buy,icon:Icons.shopping_basket_outlined);
   case 1:
    return sell
     ?CustomerMarketPage(customer:c!,mode:'sell')
     :const CustomerLockedPage(title:'Sell products',message:'Your account has buyer-only access. Ask the TAJIR to authorize both Buyer and Seller access if you need both.',imageUrl:TajirPictures.sell,icon:Icons.storefront_outlined);
   case 2:
    return CustomerMarketPage(customer:c!,mode:'requests');
   case 3:
    return CustomerTractorPage(adminPreview:widget.adminPreview);
   case 4:
    return CustomerTractorBookingsPage(customerProfileId:widget.profileIdOverride,adminPreview:widget.adminPreview);
   case 5:
    return const BranchRequestPanel();
   case 6:
    return buy
     ?CustomerMarketPage(customer:c!,mode:'marketplace_buy')
     :const CustomerLockedPage(title:'Buy from farmers',message:'This account is registered for selling only. Ask the TAJIR to authorize Buyer access if you also need to buy.',imageUrl:TajirPictures.buy,icon:Icons.storefront_outlined);
   default:
    return const SizedBox.shrink();
  }
 }

 Widget homeTile({required String title,required String subtitle,required String imageUrl,required IconData icon,required int section,bool locked=false,bool large=false}){
  return TajirImageTile(
   title:title,subtitle:subtitle,imageUrl:imageUrl,icon:icon,locked:locked,large:large,
   onTap:()=>setState(()=>selectedSection=section),
  );
 }

 @override Widget build(BuildContext context){
  if(busy)return const Scaffold(body:Center(child:CircularProgressIndicator()));
  if(c==null)return Scaffold(
   appBar:AppBar(title:const Text('TAJIR')),
   body:Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
    Text(error??'Account unavailable'),
    FilledButton(onPressed:load,child:const Text('Retry')),
    if(!widget.adminPreview)TextButton(onPressed:()=>Supabase.instance.client.auth.signOut(),child:const Text('Sign out'))
   ]))
  );

  final buy=c!['marketplace_can_buy']==true;
  final sell=c!['marketplace_can_sell']==true;
  final onSection=selectedSection!=null;
  // Only show marketplace cards granted to this account. Shared services and
  // account tools remain available to both Buyer and Seller accounts.
  final dashboardCards=<Widget>[
   if(widget.adminPreview)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const ListTile(contentPadding:EdgeInsets.zero,leading:Icon(Icons.admin_panel_settings,color:brandGreen),title:Text('TAJIR director controls'),subtitle:Text('Manage this client account and edit its linked dashboard records. No client PIN or impersonation is used.')),
    SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:busy?null:directorEditCustomerAccount,icon:const Icon(Icons.manage_accounts_outlined),label:const Text('Manage client account'))),
    const SizedBox(height:8),
    SizedBox(width:double.infinity,child:OutlinedButton.icon(onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>DirectorAccountRecordsPage(profileId:widget.profileIdOverride!,roleCode:'customer',roleName:'Client'))),icon:const Icon(Icons.edit_note),label:const Text('Edit client dashboard records')))
   ]))),
   if(buy)Row(children:[
    Expanded(child:homeTile(title:'BUY TAJIR PRODUCTS',subtitle:'Browse products available in the marketplace',imageUrl:TajirPictures.buy,icon:Icons.shopping_basket_outlined,section:0)),
    const SizedBox(width:8),
    Expanded(child:homeTile(title:'BUY FROM FARMERS',subtitle:'Browse farmer offers at TAJIR-approved prices',imageUrl:TajirPictures.buy,icon:Icons.storefront_outlined,section:6))
   ]),
   TajirImageTile(title:'SELL PRODUCTS',subtitle:sell?'List products and manage your selling activity':'Activate your seller workspace, list products and manage orders',imageUrl:TajirPictures.sell,icon:Icons.storefront_outlined,large:true,onTap:openSellerDashboard),
   const SizedBox(height:10),
   homeTile(title:'TRACTOR & MACHINERY SERVICES',subtitle:'Book ploughing, planting, harvesting and more',imageUrl:TajirPictures.tractor,icon:Icons.agriculture,section:3,large:true),
   const SizedBox(height:10),
   Row(children:[
    Expanded(child:homeTile(title:'MY BOOKINGS',subtitle:'Track farm jobs',imageUrl:TajirPictures.bookings,icon:Icons.calendar_month_outlined,section:4)),
    const SizedBox(width:8),
    Expanded(child:homeTile(title:'MY BRANCH',subtitle:'Choose your branch',imageUrl:TajirPictures.branch,icon:Icons.location_on_outlined,section:5))
   ]),
   const SizedBox(height:10),
   homeTile(title:'PURCHASE REQUESTS',subtitle:'View and follow up your product requests',imageUrl:TajirPictures.orders,icon:Icons.receipt_long_outlined,section:2),
   const SizedBox(height:12),
   if(!widget.adminPreview)OutlinedButton.icon(
    onPressed: () => showTajirNationalId(context, Supabase.instance.client.auth.currentUser!.id),
    icon: const Icon(Icons.verified_user_outlined),
    label: const Text('View my National ID'),
   ),
   if(!widget.adminPreview)OutlinedButton.icon(
    onPressed: () => addMyTajirNationalId(context),
    icon: const Icon(Icons.add_moderator_outlined),
    label: const Text('Add or retry National ID registration'),
   )
  ];
  return PopScope<Object?>(
   // Use Android's native back button/gesture to return from a section
   // to the dashboard. Pushed pages and dialogs retain normal Navigator behaviour.
   canPop: !onSection,
   onPopInvokedWithResult: (didPop, result) {
    if (!didPop && onSection && mounted) {
     setState(()=>selectedSection=null);
    }
   },
   child: Scaffold(
   appBar:AppBar(
    title:Text(onSection?sectionTitle(selectedSection!):'TAJIR - '+c!['full_name'].toString()),
    actions:[
     if(widget.adminPreview)IconButton(tooltip:'Manage client account',onPressed:busy?null:directorEditCustomerAccount,icon:const Icon(Icons.manage_accounts_outlined)),
     if(widget.adminPreview)IconButton(tooltip:'Edit linked records',onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>DirectorAccountRecordsPage(profileId:widget.profileIdOverride!,roleCode:'customer',roleName:'Client'))),icon:const Icon(Icons.edit_note)),
     IconButton(tooltip:'Check for TAJIR updates',onPressed:()=>checkCustomerUpdates(showStatus:true),icon:const Icon(Icons.system_update_alt)),
     if(!widget.adminPreview)IconButton(tooltip:'Account security',onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>const AccountSecurityPage())),icon:const Icon(Icons.lock_reset)),
     IconButton(tooltip:'Refresh',onPressed:onSection?()=>setState((){}):load,icon:const Icon(Icons.refresh)),
     if(!widget.adminPreview)IconButton(tooltip:'Sign out',onPressed:()=>Supabase.instance.client.auth.signOut(),icon:const Icon(Icons.logout))
    ],
   ),
   body:Column(children:[
    const TajirDirectorContacts(),
    Expanded(child:onSection
     ?sectionPage(selectedSection!)
     :ListView(padding:const EdgeInsets.all(12),children:dashboardCards))
   ])
  ));
 }
}

class RepairMarketplacePage extends StatefulWidget {
 const RepairMarketplacePage({super.key});
 @override State<RepairMarketplacePage> createState()=>_RepairMarketplacePageState();
}
class _RepairMarketplacePageState extends State<RepairMarketplacePage> with SingleTickerProviderStateMixin {
 late final TabController tabs=TabController(length:2,vsync:this);
 final db=Supabase.instance.client;
 List<Map<String,dynamic>> mechanics=[],parts=[];
 bool busy=true;String? error;
 @override void initState(){super.initState();load();}
 @override void dispose(){tabs.dispose();super.dispose();}
 Future<void> load() async {
  setState(()=>busy=true);
  try {
   final results=await Future.wait<dynamic>([
    db.from('mechanic_profiles').select('id,business_name,phone,location,services').eq('status','approved').order('business_name'),
    db.from('auto_spares_inventory').select('id,shop_id,part_name,part_reference,description,quantity,unit,price_kes,auto_spares_profiles(shop_name,phone,location)').eq('status','active').gt('quantity',0).order('part_name')
   ]);
   mechanics=List<Map<String,dynamic>>.from(results[0]);
   parts=List<Map<String,dynamic>>.from(results[1]);
   error=null;
  } catch(e){error=friendlyError(e);}
  if(mounted)setState(()=>busy=false);
 }
 Future<void> requestRepair(Map<String,dynamic> mechanic) async {
  final issue=TextEditingController(),place=TextEditingController();
  final ok=await showDialog<bool>(context:context,builder:(x)=>AlertDialog(
   title:Text("Request ${mechanic['business_name']}"),
   content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
    TextField(controller:issue,maxLines:3,decoration:const InputDecoration(labelText:'Describe the tractor problem')),
    TextField(controller:place,decoration:const InputDecoration(labelText:'Tractor location'))
   ])),
   actions:[TextButton(onPressed:()=>Navigator.pop(x,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(x,true),child:const Text('Send request'))]
  ));
  if(ok==true) {
   try {
    final owner=await db.from('tractor_owner_profiles').select('id').eq('profile_id',db.auth.currentUser!.id).maybeSingle();
    if(owner==null) throw const FormatException('This login is not registered as a tractor owner. Please register the tractor-owner profile first.');
    if(issue.text.trim().isEmpty||place.text.trim().isEmpty) throw const FormatException('Enter the problem and tractor location.');
    final job='TR-${DateTime.now().millisecondsSinceEpoch}';
    await db.from('tractor_repair_jobs').insert({'job_number':job,'owner_profile_id':owner['id'],'owner_user_id':db.auth.currentUser!.id,'mechanic_id':mechanic['id'],'issue_description':issue.text.trim(),'location':place.text.trim()});
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Repair request sent. Reference: $job')));
   } catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));}
  }
  issue.dispose();place.dispose();
 }
 @override Widget build(BuildContext context)=>Column(children:[
  Material(color:Colors.white,child:TabBar(controller:tabs,labelColor:brandGreen,tabs:const [Tab(icon:Icon(Icons.build),text:'Find a mechanic'),Tab(icon:Icon(Icons.store),text:'Auto spares')])),
  if(busy)const LinearProgressIndicator(),
  if(error!=null)Padding(padding:const EdgeInsets.all(12),child:Text(error!,style:const TextStyle(color:Colors.red))),
  Expanded(child:TabBarView(controller:tabs,children:[
   RefreshIndicator(onRefresh:load,child:ListView(padding:const EdgeInsets.all(12),children:[
    const Text('Choose a mechanic',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
    const Text('Browse approved mechanics and request help for your tractor.'),
    if(!busy&&mechanics.isEmpty)const Padding(padding:EdgeInsets.all(20),child:Text('No approved mechanics are listed yet.')),
    ...mechanics.map((m)=>Card(child:ListTile(isThreeLine:true,leading:const CircleAvatar(child:Icon(Icons.handyman)),title:Text(m['business_name'].toString()),subtitle:Text('${m['location']} • ${m['phone']}\n${(m['services'] as List).join(', ')}'),trailing:FilledButton(onPressed:()=>requestRepair(m),child:const Text('Choose')))))
   ])),
   RefreshIndicator(onRefresh:load,child:ListView(padding:const EdgeInsets.all(12),children:[
    const Text('Available spare parts',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
    const Text('Parts listed by approved auto-spares shops.'),
    if(!busy&&parts.isEmpty)const Padding(padding:EdgeInsets.all(20),child:Text('No spare parts are listed yet.')),
    ...parts.map((p){final shop=(p['auto_spares_profiles'] as Map?)?.cast<String,dynamic>()??{};return Card(child:ListTile(leading:const CircleAvatar(child:Icon(Icons.settings)),title:Text(p['part_name'].toString()),subtitle:Text('${shop['shop_name']??'Auto spares'} • ${shop['location']??''}\nRef: ${p['part_reference']??'Not supplied'} • Stock: ${p['quantity']} ${p['unit']}'),trailing:Text('KES ${p['price_kes']}',style:const TextStyle(fontWeight:FontWeight.bold))));})
   ]))
  ]))
 ]);
}

class TajirPictures {
 static const buy='https://images.unsplash.com/photo-1500382017468-9049fed747ef?w=900&auto=format&fit=crop&q=75';
 static const sell='https://images.unsplash.com/photo-1574323347407-f5e1ad6d020b?w=900&auto=format&fit=crop&q=75';
 static const tractor='https://images.unsplash.com/photo-1592982537447-6f2a6a0c6f6b?w=1200&auto=format&fit=crop&q=75';
 static const bookings='https://images.unsplash.com/photo-1506784983877-45594efa4cbe?w=900&auto=format&fit=crop&q=75';
 static const branch='https://images.unsplash.com/photo-1500382017468-9049fed747ef?w=900&auto=format&fit=crop&q=75';
 static const orders='https://images.unsplash.com/photo-1542838132-92c53300491e?w=900&auto=format&fit=crop&q=75';
 static const driver='https://images.unsplash.com/photo-1501706362039-c06b2d715385?w=1200&auto=format&fit=crop&q=75';
 static const fleet='https://images.unsplash.com/photo-1530267981375-f0de937f5f13?w=1200&auto=format&fit=crop&q=75';
 static const mechanic='https://images.unsplash.com/photo-1487754180451-c456f719a1fc?w=1200&auto=format&fit=crop&q=75';
 static const spares='https://images.unsplash.com/photo-1486262715619-67b85e0b08d3?w=1200&auto=format&fit=crop&q=75';
}
class TajirImageTile extends StatelessWidget {
 final String title,subtitle,imageUrl; final IconData icon; final VoidCallback onTap; final bool locked,large;
 const TajirImageTile({super.key,required this.title,required this.subtitle,required this.imageUrl,required this.icon,required this.onTap,this.locked=false,this.large=false});
 @override Widget build(BuildContext context)=>Material(
  color:Colors.white,borderRadius:BorderRadius.circular(18),clipBehavior:Clip.antiAlias,
  child:InkWell(onTap:onTap,child:Container(
   height:large?132:112,
   decoration:BoxDecoration(borderRadius:BorderRadius.circular(18),boxShadow:[BoxShadow(color:Colors.black.withOpacity(.08),blurRadius:8)]),
   child:Stack(fit:StackFit.expand,children:[
    Image.network(imageUrl,fit:BoxFit.cover,errorBuilder:(_,__,___)=>Container(color:const Color(0xFFE4EEE5),child:Icon(icon,size:42,color:brandGreen))),
    Container(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Colors.black.withOpacity(.08),Colors.black.withOpacity(.78)]))),
    Positioned(left:12,right:10,bottom:10,child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
     Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
      Text(title,style:TextStyle(color:Colors.white,fontWeight:FontWeight.w900,fontSize:large?16:14,letterSpacing:.3)),
      const SizedBox(height:3),Text(subtitle,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white,fontSize:11,fontWeight:FontWeight.w500))
     ])),
     if(locked)const Icon(Icons.lock,color:Colors.white,size:22) else const Icon(Icons.arrow_forward_rounded,color:Colors.white,size:22)
    ])),
   ])
  ))
 );
}
class CustomerLockedPage extends StatelessWidget {
 final String title,message,imageUrl; final IconData icon;
 const CustomerLockedPage({super.key,required this.title,required this.message,required this.imageUrl,required this.icon});
 @override Widget build(BuildContext context)=>Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[
  ClipRRect(borderRadius:BorderRadius.circular(22),child:Image.network(imageUrl,height:190,width:double.infinity,fit:BoxFit.cover,errorBuilder:(_,__,___)=>Container(height:190,color:const Color(0xFFEAF4EC),child:Icon(icon,size:64,color:brandGreen)))),
  const SizedBox(height:20),Text(title,style:const TextStyle(fontSize:23,fontWeight:FontWeight.bold)),
  const SizedBox(height:8),Text(message,textAlign:TextAlign.center,style:const TextStyle(fontSize:15,color:Colors.black54)),
  const SizedBox(height:14),const Row(mainAxisAlignment:MainAxisAlignment.center,children:[Icon(Icons.admin_panel_settings_outlined,color:brandGreen),SizedBox(width:7),Text('Please contact the TAJIR support to request access.',textAlign:TextAlign.center,style:TextStyle(color:brandGreen,fontWeight:FontWeight.w600))])
 ])));
}
class CustomerMarketPage extends StatefulWidget{
 final Map<String,dynamic> customer;final String mode;final bool fertilizerOnly;
 const CustomerMarketPage({super.key,required this.customer,required this.mode,this.fertilizerOnly=false});
 @override State<CustomerMarketPage> createState()=>_CustomerMarketPageState();
}
class _CustomerMarketPageState extends State<CustomerMarketPage>{
 List<Map<String,dynamic>> rows=[];
 List<Map<String,dynamic>> sellCatalogue=[];
 Map<String,Map<String,dynamic>> myOrderReviews={};
 String orderFilter='pending';
 bool busy=true;String? error;
 @override void initState(){super.initState();load();}
 Future<void> load()async{
  if(mounted)setState(()=>busy=true);
  try{
   final db=Supabase.instance.client;
   dynamic r;
   if(widget.mode=='buy'){
    // One row per branch/product variant so the customer sees the price for the selected branch.
    r=await db.rpc('customer_list_tajir_products');
   }else if(widget.mode=='sell'){
    final listings = await db.from('marketplace_listings').select('id,seller_customer_id,product_name,description,quantity,unit,price_per_unit,location,status,total_value_kes,quantity_kg,branch_id,branches(name),marketplace_listing_buying_prices(buying_price_kes)').eq('seller_customer_id',widget.customer['id']).order('created_at',ascending:false);
    final catalogue = await db.rpc('customer_list_tajir_sell_products');
    r = listings;
    sellCatalogue = List<Map<String,dynamic>>.from(catalogue);
   }else if(widget.mode=='marketplace_buy'){
    r=await db.from('marketplace_listings').select('id,seller_customer_id,product_name,description,quantity,unit,location,status,total_value_kes,branch_id,branches(name),marketplace_listing_selling_prices(selling_price_kes)').eq('status','active').neq('seller_customer_id',widget.customer['id']).order('created_at',ascending:false);
   }else{
    final marketplaceRows=await db.from('marketplace_purchase_requests').select('id,buyer_customer_id,listing_id,quantity,unit_price_kes,line_total_kes,message,status,created_at,updated_at,listing:marketplace_listings!marketplace_purchase_requests_listing_id_fkey(product_name,unit,seller_customer_id)').eq('buyer_customer_id',widget.customer['id']).order('created_at',ascending:false);
    final tajirRows=await db.from('customer_product_requests').select('id,customer_id,quantity_requested,quantity_unit,quantity_kg,unit_price_per_kg,line_total_kes,note,status,created_at,updated_at,products(name),product_variants(variant_name),branches(name)').eq('customer_id',widget.customer['id']).order('created_at',ascending:false);
    final customRows=await db.from('customer_custom_product_requests').select('id,customer_id,product_name,description,quantity,quantity_unit,proposed_unit_price_kes,agreed_unit_price_kes,director_response,request_direction,customer_confirmed_at,customer_response,customer_responded_at,status,created_at,updated_at').eq('customer_id',widget.customer['id']).order('created_at',ascending:false);
    final salesRows=await db.from('sales_orders').select('id,order_number,customer_id,status,total_amount,created_at,updated_at,delivery_address,payment_mode').eq('customer_id',widget.customer['id']).order('created_at',ascending:false);
    r=[
     ...List<Map<String,dynamic>>.from(marketplaceRows),
     ...List<Map<String,dynamic>>.from(tajirRows).map((x)=>{...x,'_is_tajir_request':true}),
     ...List<Map<String,dynamic>>.from(customRows).map((x)=>{...x,'_is_custom_request':true}),
     ...List<Map<String,dynamic>>.from(salesRows).map((x)=>{...x,'_is_sales_order':true}),
    ]..sort((a,b)=>DateTime.parse(b['created_at'].toString()).compareTo(DateTime.parse(a['created_at'].toString())));
   }
   if(widget.mode=='requests'){
    final reviewRows=await db.from('customer_order_reviews').select('order_type,order_id,rating,review_text').eq('reviewer_customer_id',widget.customer['id']);
    myOrderReviews={};
    for(final review in List<Map<String,dynamic>>.from(reviewRows)){
     myOrderReviews['${review['order_type']}|${review['order_id']}']=review;
    }
   }
   if(mounted)setState(()=>{rows=List<Map<String,dynamic>>.from(r),error=null});
  }catch(e){if(mounted)setState(()=>error=friendlyError(e));}
  if(mounted)setState(()=>busy=false);
 }


 String _displayOrderDate(dynamic value) {
  final date = DateTime.tryParse((value ?? '').toString());
  if (date == null) return 'Date not available';
  final local = date.toLocal();
  return '${local.day.toString().padLeft(2,'0')}/${local.month.toString().padLeft(2,'0')}/${local.year} ${local.hour.toString().padLeft(2,'0')}:${local.minute.toString().padLeft(2,'0')}';
 }
 String _progressUpdated(Map<String,dynamic> row) {
  final value = row['updated_at'] ?? row['created_at'];
  return 'Progress updated: ${_displayOrderDate(value)}';
 }
 bool _isClearedOrder(Map<String,dynamic> row){
  final status=(row['status']??'').toString().toLowerCase();
  return const {'delivered','completed','fulfilled'}.contains(status);
 }
 String _reviewType(Map<String,dynamic> row){
  if(row['_is_custom_request']==true)return 'customer_custom_product_request';
  if(row['_is_tajir_request']==true)return 'customer_product_request';
  return 'marketplace_purchase_request';
 }
 String _reviewKey(Map<String,dynamic> row)=>'${_reviewType(row)}|${row['id']}';

 Future<void> leaveOrderReview(Map<String,dynamic> row)async{
  if(!_isClearedOrder(row))return;
  final key=_reviewKey(row);
  if(myOrderReviews.containsKey(key))return;
  int rating=5;
  final comment=TextEditingController();
  final ok=await showDialog<bool>(context:context,builder:(dialogContext)=>StatefulBuilder(builder:(dialogContext,setDialogState)=>AlertDialog(
   title:const Text('Rate your order experience'),
   content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Text('Your order has been delivered. How was your experience?'),
    const SizedBox(height:10),
    DropdownButtonFormField<int>(
     value:rating,
     decoration:const InputDecoration(labelText:'Rating'),
     items:const [1,2,3,4,5].map((v)=>DropdownMenuItem(value:v,child:Text('${v} star${v==1?'':'s'}'))).toList(),
     onChanged:(v)=>setDialogState(()=>rating=v??5),
    ),
    const SizedBox(height:8),
    TextField(controller:comment,maxLines:3,maxLength:2000,decoration:const InputDecoration(labelText:'Write a review (optional)',border:OutlineInputBorder())),
   ]),
   actions:[
    TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
    FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Submit review')),
   ],
  )));
  if(ok==true){
   try{
    await Supabase.instance.client.from('customer_order_reviews').insert({
     'reviewer_customer_id':widget.customer['id'],
     'order_type':_reviewType(row),
     'order_id':row['id'],
     'rating':rating,
     'review_text':comment.text.trim().isEmpty?null:comment.text.trim(),
    });
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Thank you. Your order review has been saved.')));
    await load();
   }catch(e){
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not submit review: ${friendlyError(e)}')));
   }
  }
  comment.dispose();
 }

 Widget _reviewAction(Map<String,dynamic> row){
  final key=_reviewKey(row);
  final review=myOrderReviews[key];
  if(review!=null)return Chip(
   avatar:const Icon(Icons.star,color:Colors.amber,size:17),
   label:Text('Reviewed • ${review['rating']}/5'),
  );
  if(!_isClearedOrder(row))return const SizedBox.shrink();
  return TextButton.icon(
   onPressed:()=>leaveOrderReview(row),
   icon:const Icon(Icons.rate_review_outlined),
   label:const Text('Review'),
  );
 }

 Future<void> openListingChat(Map<String,dynamic> listing) async {
  try {
   final db=Supabase.instance.client;
   final buyerId=widget.customer['id'].toString();
   final sellerId=(listing['seller_customer_id']??'').toString();
   if(sellerId.isEmpty||sellerId==buyerId) {
    throw const FormatException('This listing is not available for a conversation.');
   }
   var thread=await db.from('marketplace_chat_threads')
    .select('id')
    .eq('listing_id',listing['id'])
    .eq('buyer_customer_id',buyerId)
    .maybeSingle();
   if(thread==null) {
    thread=await db.from('marketplace_chat_threads')
     .insert({'listing_id':listing['id'],'buyer_customer_id':buyerId,'seller_customer_id':sellerId})
     .select('id').single();
   }
   if(!mounted)return;
   await Navigator.push(context,MaterialPageRoute(
    builder:(_)=>MarketplaceChatPage(
     threadId:thread!['id'].toString(),
     title:'Chat • '+(listing['product_name']??'Marketplace listing').toString(),
    ),
   ));
  } catch(e) {
   if(mounted) ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content:Text(friendlyError(e))),
   );
  }
 }

 Future<void> requestTajirProduct(Map<String,dynamic> item)async{
  final quantity=TextEditingController(text:'1');
  final note=TextEditingController();
  String unit='BAG';
  final price=(item['official_buy_price_per_kg'] as num?)?.toDouble();
  final branch=(item['branch_id']??'').toString();
  final variant=(item['variant_name']??'').toString();
  final product=(item['product_name']??'Product').toString();
  final title=variant.isNotEmpty&&variant.toLowerCase()!=product.toLowerCase()?product+' • '+variant:product;
  if(price==null||price<=0){
   ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('TAJIR has not published an official price for this product at this branch yet.')));
   return;
  }
  final ok=await showDialog<bool>(context:context,builder:(x)=>StatefulBuilder(builder:(dialogContext,setDialogState)=>AlertDialog(
   title:Text('Request $title'),
   content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text('Branch: '+(item['branch_name']??'TAJIR branch').toString(),style:const TextStyle(fontWeight:FontWeight.w600)),
    Text('Official TAJIR selling price: KES '+price.toStringAsFixed(2)+' per KG'),
    const SizedBox(height:12),
    DropdownButtonFormField<String>(
     value:unit,
     decoration:const InputDecoration(labelText:'Quantity unit'),
     items:const [DropdownMenuItem(value:'KG',child:Text('Kilograms (KG)')),DropdownMenuItem(value:'BAG',child:Text('Bags (1 bag = 90 KG)'))],
     onChanged:(v)=>setDialogState(()=>unit=v??'BAG'),
    ),
    TextField(controller:quantity,keyboardType:const TextInputType.numberWithOptions(decimal:true),onChanged:(_)=>setDialogState((){}),decoration:InputDecoration(labelText:unit=='KG'?'Quantity in KG':'Quantity in bags')),
    const SizedBox(height:8),
    Builder(builder:(_){
     final q=double.tryParse(quantity.text.trim())??0;
     final kg=unit=='BAG'?q*kgPerBag:q;
     return Text('Equivalent: '+kg.toStringAsFixed(2)+' KG\nEstimated total: KES '+(kg*price).toStringAsFixed(2),style:const TextStyle(fontWeight:FontWeight.w600));
    }),
    const SizedBox(height:8),
    TextField(controller:note,maxLines:2,decoration:const InputDecoration(labelText:'Note (optional)')),
    const SizedBox(height:6),
    const Text('The TAJIR controls the official selling price. You may submit an order request even when stock is low or not currently displayed. TAJIR will confirm fulfilment and timing after receiving your request; the official price and total are checked again when saved.',style:TextStyle(fontSize:12,color:Colors.black54)),
   ])),
   actions:[TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Send request'))],
  )));
  if(ok==true){
   try{
    final amount=double.tryParse(quantity.text.trim());
    if(amount==null||amount<=0)throw const FormatException('Enter a quantity greater than zero.');
    await Supabase.instance.client.from('customer_product_requests').insert({
     'customer_id':widget.customer['id'],
     'branch_id':branch,
     'product_id':item['product_id'],
     'product_variant_id':item['product_variant_id'],
     'quantity_requested':amount,
     'quantity_unit':unit,
     'note':note.text.trim().isEmpty?null:note.text.trim(),
     'status':'approved',
    });
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Your order has been automatically approved. TAJIR has applied the official branch price and calculated the total. The branch will now process delivery.')));
    await load();
   }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));}
  }
  quantity.dispose();note.dispose();
 }

 Future<void> createCustomProductRequest(String direction)async{
  final product=TextEditingController(),description=TextEditingController(),quantity=TextEditingController(text:'1'),proposedPrice=TextEditingController();
  String unit='BAG';
  final ok=await showDialog<bool>(context:context,builder:(x)=>StatefulBuilder(builder:(dialogContext,setDialogState)=>AlertDialog(
   title:Text(direction=='SELL_TO_TAJIR'?'Offer an unlisted product to TAJIR':'Request a product not in TAJIR catalogue'),
   content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
    TextField(controller:product,decoration:const InputDecoration(labelText:'Product name')),
    TextField(controller:description,maxLines:2,decoration:const InputDecoration(labelText:'Description / specification (optional)')),
    DropdownButtonFormField<String>(value:unit,decoration:const InputDecoration(labelText:'Quantity unit'),items:const [DropdownMenuItem(value:'KG',child:Text('Kilograms (KG)')),DropdownMenuItem(value:'BAG',child:Text('Bags (1 bag = 90 KG)'))],onChanged:(v)=>setDialogState(()=>unit=v??'BAG')),
    TextField(controller:quantity,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:unit=='KG'?'Required quantity (KG)':'Required quantity (bags)')),
    TextField(controller:proposedPrice,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:unit=='KG'?'Your proposed price per KG (KES)':'Your proposed price per bag (KES)')),
    const SizedBox(height:8),
    Container(width:double.infinity,padding:const EdgeInsets.all(10),decoration:BoxDecoration(color:Colors.amber.shade50,borderRadius:BorderRadius.circular(10)),child:Text(direction=='SELL_TO_TAJIR'?'CLIENT-SUBMITTED OFFER • NOT AN OFFICIAL TAJIR BUYING PRICE. The TAJIR must review and approve or negotiate the proposed amount before it becomes an official offer.':'CLIENT-SUBMITTED REQUEST • NOT AN OFFICIAL TAJIR SELLING PRICE. The TAJIR must review and approve or negotiate the proposed amount before it becomes an official offer.',style:const TextStyle(fontSize:12,fontWeight:FontWeight.w600))),
   ])),
   actions:[TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Submit request'))],
  )));
  if(ok==true){
   try{
    final name=product.text.trim(),q=double.tryParse(quantity.text.trim()),price=double.tryParse(proposedPrice.text.trim());
    if(name.length<2)throw const FormatException('Enter the product name.');
    if(q==null||q<=0)throw const FormatException('Enter a quantity greater than zero.');
    if(price==null||price<=0)throw const FormatException('Enter a proposed price greater than zero.');
    await Supabase.instance.client.from('customer_custom_product_requests').insert({
     'customer_id':widget.customer['id'],
     'product_name':name,
     'description':description.text.trim().isEmpty?null:description.text.trim(),
     'quantity':q,
     'quantity_unit':unit,
     'proposed_unit_price_kes':price,
     'request_direction':direction,
    });
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(direction=='SELL_TO_TAJIR'?'Your product offer was submitted for TAJIR review. It is not an official TAJIR buying price.':'Your custom product request was submitted for TAJIR review. It is not an official TAJIR selling price.')));
    await load();
   }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));}
  }
  product.dispose();description.dispose();quantity.dispose();proposedPrice.dispose();
 }
 Future<void> confirmCustomRequest(Map<String,dynamic> row)async{
  try{
   await Supabase.instance.client.rpc('customer_confirm_custom_product_request',params:{'p_request_id':row['id']});
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('You confirmed the TAJIR-approved offer. TAJIR can now proceed with the request.')));
   await load();
  }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));}
 }
 Future<void> declineCustomRequest(Map<String,dynamic> row)async{
  try{
   await Supabase.instance.client.rpc('customer_decline_custom_product_counteroffer',params:{'p_request_id':row['id']});
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('You declined the TAJIR counteroffer. The TAJIR has been notified.')));
   await load();
  }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));}
 }
 Future<void> createListing()async{
  final quantity=TextEditingController(text:'1');
  final location=TextEditingController();
  final description=TextEditingController();
  try{
   final result=await Supabase.instance.client.rpc('customer_list_tajir_sell_products');
   final options=List<Map<String,dynamic>>.from(result);
   if(options.isEmpty){
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('TAJIR has not set a buying price for any sellable product yet. Please contact the TAJIR.')));
    return;
   }
   String optionKey(Map<String,dynamic> item)=>item['branch_id'].toString()+'|'+item['product_variant_id'].toString();
   String selectedKey=optionKey(options.first);
   String unit='BAG';
   final ok=await showDialog<bool>(context:context,builder:(dialogContext)=>StatefulBuilder(builder:(dialogContext,setDialogState){
    final selected=options.firstWhere((o)=>optionKey(o)==selectedKey);
    final price=(selected['official_tajir_buy_price_per_kg'] as num).toDouble();
    final q=double.tryParse(quantity.text.trim())??0;
    final kg=unit=='BAG'?q*kgPerBag:q;
    return AlertDialog(
     title:const Text('Offer produce to TAJIR'),
     content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      DropdownButtonFormField<String>(
       value:selectedKey,
       isExpanded:true,
       decoration:const InputDecoration(labelText:'TAJIR catalogue product and branch'),
       items:options.map((o)=>DropdownMenuItem<String>(value:optionKey(o),child:Text((o['product_name']??'Product').toString()+' • '+(o['variant_name']??'Standard').toString()+' — '+(o['branch_name']??'Branch').toString(),overflow:TextOverflow.ellipsis))).toList(),
       onChanged:(v)=>setDialogState(()=>selectedKey=v??selectedKey),
      ),
      const SizedBox(height:10),
      Text('TAJIR-approved TAJIR BUY price: KES '+price.toStringAsFixed(2)+' per KG',style:const TextStyle(fontWeight:FontWeight.w600)),
      DropdownButtonFormField<String>(
       value:unit,
       decoration:const InputDecoration(labelText:'Quantity unit'),
       items:const [DropdownMenuItem(value:'KG',child:Text('Kilograms (KG)')),DropdownMenuItem(value:'BAG',child:Text('Bags (1 bag = 90 KG)'))],
       onChanged:(v)=>setDialogState(()=>unit=v??'BAG'),
      ),
      TextField(controller:quantity,keyboardType:const TextInputType.numberWithOptions(decimal:true),onChanged:(_)=>setDialogState((){}),decoration:InputDecoration(labelText:unit=='BAG'?'Quantity in bags':'Quantity in KG')),
      const SizedBox(height:8),
      Text('Equivalent: '+kg.toStringAsFixed(2)+' KG\nEstimated amount TAJIR pays: KES '+(kg*price).toStringAsFixed(2),style:const TextStyle(fontWeight:FontWeight.w600)),
      TextField(controller:location,decoration:const InputDecoration(labelText:'Produce location / collection point')),
      TextField(controller:description,maxLines:2,decoration:const InputDecoration(labelText:'Quality, variety or other details (optional)')),
      const SizedBox(height:6),
      const Text('The TAJIR controls this price. The database checks it again when your offer is saved. You cannot enter or change the official amount.',style:TextStyle(fontSize:12,color:Colors.black54)),
     ])),
     actions:[TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Submit offer'))],
    );
   }));
   if(ok==true){
    final selected=options.firstWhere((o)=>optionKey(o)==selectedKey);
    final amount=double.tryParse(quantity.text.trim());
    if(amount==null||amount<=0)throw const FormatException('Enter a quantity greater than zero.');
    if(location.text.trim().length<3)throw const FormatException('Enter the produce location or collection point.');
    final price=(selected['official_tajir_buy_price_per_kg'] as num).toDouble();
    final productName=(selected['product_name']??'Product').toString();
    final variant=(selected['variant_name']??'').toString();
    await Supabase.instance.client.from('marketplace_listings').insert({
     'seller_customer_id':widget.customer['id'],
     'product_name':variant.isNotEmpty&&variant.toLowerCase()!=productName.toLowerCase()?productName+' • '+variant:productName,
     'description':description.text.trim().isEmpty?null:description.text.trim(),
     'quantity':amount,
     'unit':unit,
     'price_per_unit':unit=='BAG'?price*kgPerBag:price,
     'location':location.text.trim(),
     'status':'active',
     'product_variant_id':selected['product_variant_id'],
     'branch_id':selected['branch_id'],
    });
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Your produce offer was submitted using the official TAJIR buying price.')));
    await load();
   }
  }catch(e){
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));
  }finally{
   quantity.dispose();location.dispose();description.dispose();
  }
 }
 Future<void> requestBuy(Map<String,dynamic> item)async{
  final priceRow=(item['marketplace_listing_selling_prices'] as Map?)?.cast<String,dynamic>()??{};
  final price=(priceRow['selling_price_kes'] as num?)?.toDouble();
  if(price==null||price<=0){
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('The TAJIR has not set the official selling price for this listing yet.')));
   return;
  }
  final quantity=TextEditingController(text:'1');
  final available=(item['quantity'] as num).toDouble();
  final unit=(item['unit']??'BAG').toString();
  final product=(item['product_name']??'Produce').toString();
  final ok=await showDialog<bool>(context:context,builder:(dialogContext)=>StatefulBuilder(builder:(dialogContext,setDialogState){
   final q=double.tryParse(quantity.text.trim())??0;
   return AlertDialog(
    title:Text('Request $product'),
    content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
     Text('Official TAJIR SELL price: KES '+price.toStringAsFixed(2)+' per '+unit,style:const TextStyle(fontWeight:FontWeight.w600)),
     Text('Available: '+available.toStringAsFixed(2)+' '+unit),
     TextField(controller:quantity,keyboardType:const TextInputType.numberWithOptions(decimal:true),onChanged:(_)=>setDialogState((){}),decoration:InputDecoration(labelText:'Quantity in '+unit)),
     const SizedBox(height:8),
     Text('Estimated total: KES '+(q*price).toStringAsFixed(2),style:const TextStyle(fontWeight:FontWeight.w600)),
     const SizedBox(height:4),
     const Text('The TAJIR-approved price and total are checked and saved by TAJIR when you submit.',style:TextStyle(fontSize:12,color:Colors.black54)),
    ]),
    actions:[TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Send request'))],
   );
  }));
  if(ok==true){
   try{
    final amount=double.tryParse(quantity.text.trim());
    if(amount==null||amount<=0)throw const FormatException('Enter a quantity greater than zero.');
    if(amount>available)throw const FormatException('Quantity exceeds the available listing quantity.');
    await Supabase.instance.client.from('marketplace_purchase_requests').insert({
     'listing_id':item['id'],
     'buyer_customer_id':widget.customer['id'],
     'quantity':amount,
     'status':'accepted',
    });
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Your order has been automatically approved. TAJIR saved the official unit price and total.')));
    await load();
   }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));}
  }
  quantity.dispose();
 }
 Future<void> change(Map<String,dynamic> r,String value,bool listing)async{try{await Supabase.instance.client.from(listing?'marketplace_listings':'marketplace_purchase_requests').update({'status':value}).eq('id',r['id']);await load();}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));}}
 @override Widget build(BuildContext context)=>RefreshIndicator(
  onRefresh:load,
  child:ListView(padding:const EdgeInsets.all(16),children:[
   Row(children:[
    Expanded(child:Text(widget.mode=='buy'?'TAJIR products available':widget.mode=='sell'?'Your produce offers':widget.mode=='marketplace_buy'?'Farmer marketplace':'Purchase requests',style:const TextStyle(fontSize:20,fontWeight:FontWeight.bold))),
    if(widget.mode=='sell')FilledButton(onPressed:createListing,child:const Text('Offer produce')),
   ]),
   if(widget.mode=='sell') ...[
    const SizedBox(height:12),
    const Text('TAJIR catalogue and official buying prices',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),
    const Text('These are TAJIR-approved prices TAJIR pays for listed products. Select “Offer produce” to submit quantity and collection details.',style:TextStyle(fontSize:12,color:Colors.black54)),
    if(sellCatalogue.isEmpty&&!busy)
     const Padding(padding:EdgeInsets.symmetric(vertical:10),child:Text('No official TAJIR buying prices are available yet. Please contact the TAJIR.')),
    ...sellCatalogue.map((p){
     final product=(p['product_name']??'Product').toString();
     final variant=(p['variant_name']??'').toString();
     final branch=(p['branch_name']??'Branch').toString();
     final price=(p['official_tajir_buy_price_per_kg'] as num?)?.toDouble();
     return Card(child:ListTile(
      leading:CircleAvatar(child:Icon(productIconFor(product))),
      title:Text(variant.isEmpty||variant.toLowerCase()==product.toLowerCase()?product:'$product • $variant'),
      subtitle:Text('$branch\n'+(price==null?'Official price unavailable':'Official TAJIR BUY price: KES '+price.toStringAsFixed(2)+' / KG  •  KES '+(price*kgPerBag).toStringAsFixed(2)+' / 90 KG bag')),
      isThreeLine:true,
     ));
    }),
    const Divider(height:24),
    const Text('Your submitted produce offers',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),
   ],
   if(widget.mode=='buy')Align(alignment:Alignment.centerRight,child:OutlinedButton.icon(onPressed:()=>createCustomProductRequest('BUY_FROM_TAJIR'),icon:const Icon(Icons.add_circle_outline),label:const Text('Request unlisted product'))),
   if(widget.mode=='sell')Align(alignment:Alignment.centerRight,child:OutlinedButton.icon(onPressed:()=>createCustomProductRequest('SELL_TO_TAJIR'),icon:const Icon(Icons.add_circle_outline),label:const Text('Offer unlisted product to TAJIR'))),
   if(widget.mode=='requests') ...[
    const SizedBox(height:8),
    CheckboxListTile(value:orderFilter=='pending',onChanged:(_)=>setState(()=>orderFilter='pending'),title:const Text('Pending Orders',style:TextStyle(fontWeight:FontWeight.w600)),controlAffinity:ListTileControlAffinity.leading,contentPadding:EdgeInsets.zero),
    CheckboxListTile(value:orderFilter=='cleared',onChanged:(_)=>setState(()=>orderFilter='cleared'),title:const Text('Cleared Orders',style:TextStyle(fontWeight:FontWeight.w600)),controlAffinity:ListTileControlAffinity.leading,contentPadding:EdgeInsets.zero),
   ],
   if(busy)const LinearProgressIndicator(),
   if(error!=null)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(error!,style:const TextStyle(color:Colors.red))),
   if(!busy&&rows.isEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:20),child:Text(widget.mode=='buy'?'No products are currently listed in the TAJIR catalogue. Please contact your branch if you expected to see a product.':widget.mode=='marketplace_buy'?'No farmer offers are available at the moment.':'No marketplace records yet.')),
   ...rows.where((r)=>widget.mode!='requests'||(_isClearedOrder(r)==(orderFilter=='cleared'))).map((r){
    if(widget.mode=='buy'){
     final variant=(r['variant_name']??'').toString();
     final product=(r['product_name']??'Product').toString();
     final title=variant.isNotEmpty&&variant.toLowerCase()!=product.toLowerCase()?product+' • '+variant:product;
     final price=(r['official_buy_price_per_kg'] as num?)?.toDouble();
     final branch=(r['branch_name']??'TAJIR branch').toString();
     return Card(child:ListTile(
      leading:const CircleAvatar(child:Icon(Icons.inventory_2_outlined)),
      title:Text(title),
      subtitle:Text(branch+'\n'+(price==null?'Official selling price is awaiting TAJIR approval':'Official TAJIR selling price: KES '+price.toStringAsFixed(2)+' / KG')),
      isThreeLine:true,
      trailing:FilledButton.tonal(onPressed:price==null?null:()=>requestTajirProduct(r),child:Text(price==null?'Price pending':'Order'))
     ));
    }
    if(widget.mode=='marketplace_buy'){
     final priceRow=(r['marketplace_listing_selling_prices'] as Map?)?.cast<String,dynamic>()??{};
     final price=(priceRow['selling_price_kes'] as num?)?.toDouble();
     final quantity=(r['quantity'] as num?)?.toDouble()??0;
     final unit=(r['unit']??'BAG').toString();
     final branch=(r['branches'] as Map?)?.cast<String,dynamic>()??{};
     return Card(child:ListTile(
      leading:const CircleAvatar(child:Icon(Icons.storefront_outlined)),
      title:Text((r['product_name']??'Produce').toString()),
      subtitle:Text('Available: '+quantity.toStringAsFixed(2)+' '+unit+' • '+(branch['name']??'TAJIR branch').toString()+' • '+(r['location']??'').toString()+'\n'+(price==null?'Official TAJIR SELL price pending TAJIR approval':'Official TAJIR SELL price: KES '+price.toStringAsFixed(2)+' / '+unit+' • Total for available quantity: KES '+(quantity*price).toStringAsFixed(2))),
      isThreeLine:true,
      onTap:()=>openListingChat(r),
      trailing:Wrap(spacing:2,children:[IconButton(tooltip:'Chat with seller',onPressed:()=>openListingChat(r),icon:const Icon(Icons.chat_bubble_outline,color:brandGreen)),FilledButton.tonal(onPressed:price==null?null:()=>requestBuy(r),child:const Text('Select'))]),
     ));
    }
    if(widget.mode=='requests'){
     if(r['_is_sales_order']==true){
      return Card(child:ListTile(
       leading:const Icon(Icons.local_shipping_outlined,color:brandGreen),
       title:Text('Sales order ${(r['order_number']??r['id']).toString()}'),
       subtitle:Text('Total: KES ${(r['total_amount']??'Pending').toString()} • Status: ${(r['status']??'pending').toString().replaceAll('_',' ')}\nPlaced: ${_displayOrderDate(r['created_at'])} • ${_progressUpdated(r)}${(r['delivery_address']??'').toString().trim().isEmpty?'':'\nDelivery: ${r['delivery_address']}'}'),
       isThreeLine:true,
      ));
     }
     if(r['_is_custom_request']==true){
      final unit=(r['quantity_unit']??'KG').toString();
      final response=(r['director_response']??'').toString();
      final agreed=r['agreed_unit_price_kes'];
      return Card(child:ListTile(
       leading:const Icon(Icons.assignment_late_outlined,color:Colors.deepOrange),
       title:Text((r['product_name']??'Custom product').toString()),
       subtitle:Text('CLIENT-SUBMITTED • NOT OFFICIAL TAJIR PRICE\n'+((r['request_direction']??'BUY_FROM_TAJIR')=='SELL_TO_TAJIR'?'Offer to sell to TAJIR':'Request to buy from TAJIR')+'\nQuantity: '+r['quantity'].toString()+' '+unit+' • Proposed: KES '+r['proposed_unit_price_kes'].toString()+'/'+unit+(agreed==null?'':' • TAJIR agreed: KES '+agreed.toString()+'/'+unit)+'\nStatus: '+r['status'].toString()+'\nPlaced: '+_displayOrderDate(r['created_at'])+' • '+_progressUpdated(r)+(response.isEmpty?'':'\nDirector: '+response)),
       isThreeLine:true,
       trailing:_isClearedOrder(r)?_reviewAction(r):r['customer_response']=='declined'
        ? const Text('Declined')
        : r['customer_confirmed_at']!=null || r['customer_response']=='accepted'
         ? const Icon(Icons.verified,color:brandGreen)
         : (r['status']=='approved' || r['status']=='negotiation')
          ? PopupMenuButton<String>(tooltip:'Respond to TAJIR offer',onSelected:(v){if(v=='accept')confirmCustomRequest(r);if(v=='decline')declineCustomRequest(r);},itemBuilder:(_)=>const [
             PopupMenuItem(value:'accept',child:Text('Accept offer')),
             PopupMenuItem(value:'decline',child:Text('Decline offer')),
            ])
          : const Icon(Icons.hourglass_top),
      ));
     }
     if(r['_is_tajir_request']==true){
      final p=(r['products'] as Map?)?.cast<String,dynamic>()??{};
      final v=(r['product_variants'] as Map?)?.cast<String,dynamic>()??{};
      final name=(p['name']??'TAJIR product').toString();
      final variant=(v['variant_name']??'').toString();
      return Card(child:ListTile(
       leading:const Icon(Icons.inventory_2_outlined),
       title:Text(variant.isEmpty?name:'$name • $variant'),
       subtitle:Text('Quantity: '+r['quantity_requested'].toString()+' '+(r['quantity_unit']??'BAG').toString()+' • '+(r['branches'] is Map?(r['branches'] as Map)['name']??'TAJIR branch':'TAJIR branch').toString()+'\nOfficial total: KES '+(r['line_total_kes']??'Pending').toString()+' • '+r['status'].toString()+'\nPlaced: '+_displayOrderDate(r['created_at'])+' • '+_progressUpdated(r)),
       trailing:_reviewAction(r),
      ));
     }
     final l=(r['listing'] as Map?)?.cast<String,dynamic>()??{};
     final seller=l['seller_customer_id']==widget.customer['id'];
     return Card(child:ListTile(
      title:Text((l['product_name']??'Purchase request').toString()),
      subtitle:Text('Quantity: '+r['quantity'].toString()+' '+(l['unit']??'').toString()+' • Official price: KES '+(r['unit_price_kes']??'Pending').toString()+' / '+(l['unit']??'unit').toString()+' • Total: KES '+(r['line_total_kes']??'Pending').toString()+' • '+r['status'].toString()+'\nPlaced: '+_displayOrderDate(r['created_at'])+' • '+_progressUpdated(r)),
      trailing:seller&&!_isClearedOrder(r)&&!['declined','cancelled'].contains((r['status']??'').toString())?PopupMenuButton<String>(tooltip:'Update order progress',onSelected:(v)=>change(r,v,false),itemBuilder:(_)=>[
       if(r['status']=='pending')const PopupMenuItem(value:'accepted',child:Text('Accept order')),
       if(r['status']=='pending')const PopupMenuItem(value:'declined',child:Text('Decline order')),
       if(r['status']=='accepted')const PopupMenuItem(value:'processing',child:Text('Start processing')),
       if(r['status']=='processing')const PopupMenuItem(value:'dispatched',child:Text('Dispatch order')),
       if(r['status']=='dispatched')const PopupMenuItem(value:'in_transit',child:Text('Mark in transit')),
       if(r['status']=='in_transit')const PopupMenuItem(value:'delivered',child:Text('Mark delivered')),
      ]):_reviewAction(r)
     ));
    }
    final branch=(r['branches'] as Map?)?.cast<String,dynamic>()??{};
    final buyingRow=(r['marketplace_listing_buying_prices'] as Map?)?.cast<String,dynamic>()??{};
    final officialBuy=buyingRow['buying_price_kes']??r['price_per_unit'];
    final buyValue=double.tryParse(officialBuy.toString())??0;
    final listingQuantity=(r['quantity'] as num?)?.toDouble()??0;
    return Card(child:ListTile(
     leading:const Icon(Icons.local_florist_outlined,color:brandGreen),
     title:Text(r['product_name'].toString()),
     subtitle:Text('Quantity: '+r['quantity'].toString()+' '+r['unit'].toString()+' • TAJIR BUY price: KES '+officialBuy.toString()+' / '+r['unit'].toString()+' • Total: KES '+(buyValue*listingQuantity).toStringAsFixed(2)+' • '+(branch['name']??'TAJIR branch').toString()+' • '+r['location'].toString()),
     isThreeLine:true,
     trailing:(r['status']=='sold'||listingQuantity<=0)?null:PopupMenuButton<String>(onSelected:(v)=>change(r,v,true),itemBuilder:(_)=>const [PopupMenuItem(value:'active',child:Text('Active')),PopupMenuItem(value:'paused',child:Text('Pause')),PopupMenuItem(value:'sold',child:Text('Sold'))])
    ));
   })
  ])
 );
}

class MarketplaceChatPage extends StatefulWidget {
  final String threadId;
  final String title;
  const MarketplaceChatPage({super.key, required this.threadId, required this.title});
  @override
  State<MarketplaceChatPage> createState() => _MarketplaceChatPageState();
}

class _MarketplaceChatPageState extends State<MarketplaceChatPage> {
  final db = Supabase.instance.client;
  final textController = TextEditingController();
  final picker = ImagePicker();
  late final Stream<List<Map<String, dynamic>>> messages;
  bool sending = false;

  @override
  void initState() {
    super.initState();
    messages = db.from('marketplace_chat_messages')
        .stream(primaryKey: ['id'])
        .eq('thread_id', widget.threadId)
        .order('created_at');
  }

  @override
  void dispose() {
    textController.dispose();
    super.dispose();
  }

  bool containsPhone(String value) {
    final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    return RegExp(r'^(?:254|0)?[17][0-9]{8,10}$').hasMatch(digits) ||
        RegExp(r'(?<![0-9])(?:\\+?254|0)?[ -]?(?:7|1)[0-9 -]{7,12}(?![0-9])').hasMatch(value);
  }

  Future<void> sendText() async {
    final body = textController.text.trim();
    if (body.isEmpty || sending) return;
    if (containsPhone(body)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Phone numbers cannot be shared in marketplace chat. Keep communication inside TAJIR.')),
      );
      return;
    }
    setState(() => sending = true);
    try {
      await db.from('marketplace_chat_messages').insert({
        'thread_id': widget.threadId,
        'sender_user_id': db.auth.currentUser!.id,
        'body': body,
      });
      textController.clear();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(e))),
        );
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> sendImage() async {
    if (sending) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined, color: brandGreen),
              title: const Text('Take Photo'),
              onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: brandGreen),
              title: const Text('Choose from Gallery'),
              onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    setState(() => sending = true);
    try {
      final picked = await picker.pickImage(
        source: source, imageQuality: 78, maxWidth: 1600,
      );
      if (picked == null) return;
      final lower = picked.name.toLowerCase();
      final ext = lower.endsWith('.png') ? 'png' : lower.endsWith('.webp') ? 'webp' : 'jpg';
      final mime = ext == 'png' ? 'image/png' : ext == 'webp' ? 'image/webp' : 'image/jpeg';
      final path = '${widget.threadId}/${DateTime.now().microsecondsSinceEpoch}.$ext';
      await db.storage.from('tajir-marketplace-chat').uploadBinary(
        path, await picked.readAsBytes(),
        fileOptions: FileOptions(contentType: mime, upsert: false),
      );
      await db.from('marketplace_chat_messages').insert({
        'thread_id': widget.threadId,
        'sender_user_id': db.auth.currentUser!.id,
        'image_path': path,
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(e))),
        );
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Widget messageImage(String path) => FutureBuilder<String>(
    future: db.storage.from('tajir-marketplace-chat').createSignedUrl(path, 3600),
    builder: (context, snapshot) => snapshot.hasData
        ? ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.network(
              snapshot.data!, width: 220, height: 180, fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const Text('Image unavailable'),
            ),
          )
        : const SizedBox(
            width: 220, height: 100,
            child: Center(child: CircularProgressIndicator()),
          ),
  );

  @override
  Widget build(BuildContext context) {
    final uid = db.auth.currentUser!.id;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(children: [
        Container(
          width: double.infinity, padding: const EdgeInsets.all(10),
          color: const Color(0xFFEAF4EC),
          child: const Text(
            'TAJIR marketplace chat • Phone numbers and contact details are not allowed. Share product photos here instead.',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(
          child: StreamBuilder<List<Map<String, dynamic>>>(
            stream: messages,
            builder: (context, snapshot) {
              if (snapshot.hasError) return Center(child: Text(friendlyError(snapshot.error)));
              if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
              final rows = snapshot.data!;
              if (rows.isEmpty) return const Center(child: Text('Start the conversation about this product.'));
              return ListView.builder(
                padding: const EdgeInsets.all(12), itemCount: rows.length,
                itemBuilder: (context, index) {
                  final m = rows[index];
                  final mine = m['sender_user_id'] == uid;
                  final body = (m['body'] ?? '').toString();
                  final path = (m['image_path'] ?? '').toString();
                  return Align(
                    alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 280),
                      margin: const EdgeInsets.symmetric(vertical: 5),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: mine ? const Color(0xFFE3F2E7) : Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (path.isNotEmpty) messageImage(path),
                          if (body.isNotEmpty) Text(body),
                          Text(mine ? 'You' : 'Marketplace participant',
                            style: const TextStyle(fontSize: 10, color: Colors.black54)),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              IconButton(
                onPressed: sending ? null : sendImage,
                tooltip: 'Send product photo',
                icon: const Icon(Icons.photo_camera_outlined, color: brandGreen),
              ),
              Expanded(
                child: TextField(
                  controller: textController, minLines: 1, maxLines: 4,
                  decoration: const InputDecoration(
                    hintText: 'Write a message…',
                    border: OutlineInputBorder(), isDense: true,
                  ),
                  onSubmitted: (_) => sendText(),
                ),
              ),
              IconButton(
                onPressed: sending ? null : sendText,
                icon: sending
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send, color: brandGreen),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class DirectorMarketplaceChatsPage extends StatefulWidget{const DirectorMarketplaceChatsPage({super.key});@override State<DirectorMarketplaceChatsPage> createState()=>_DirectorMarketplaceChatsPageState();}
class _DirectorMarketplaceChatsPageState extends State<DirectorMarketplaceChatsPage>{
 List<Map<String,dynamic>> rows=[];bool busy=true;String? error;
 Future<void> load()async{try{final data=await Supabase.instance.client.from('marketplace_chat_threads').select('id,last_message_at,marketplace_listings(product_name),buyer:customers!marketplace_chat_threads_buyer_customer_id_fkey(full_name),seller:customers!marketplace_chat_threads_seller_customer_id_fkey(full_name)').order('last_message_at',ascending:false);rows=List<Map<String,dynamic>>.from(data);error=null;}catch(e){error=friendlyError(e);}if(mounted)setState(()=>busy=false);}
 @override void initState(){super.initState();load();}
 @override Widget build(BuildContext context)=>RefreshIndicator(onRefresh:load,child:ListView(padding:const EdgeInsets.all(12),children:[const Text('Marketplace conversations',style:TextStyle(fontSize:21,fontWeight:FontWeight.bold)),const Text('TAJIR access to customer conversations. You can reply and send product photos. Registered phone numbers remain hidden.'),if(busy)const LinearProgressIndicator(),if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),if(!busy&&rows.isEmpty)const Padding(padding:EdgeInsets.all(20),child:Text('No marketplace conversations yet.')),...rows.map((r){final listing=(r['marketplace_listings'] as Map?)??{};final buyer=(r['buyer'] as Map?)??{};final seller=(r['seller'] as Map?)??{};return Card(child:ListTile(leading:const CircleAvatar(child:Icon(Icons.forum_outlined)),title:Text((listing['product_name']??'Marketplace conversation').toString()),subtitle:Text('Buyer: '+(buyer['full_name']??'Customer').toString()+' • Seller: '+(seller['full_name']??'Customer').toString()),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>MarketplaceChatPage(threadId:r['id'].toString(),title:(listing['product_name']??'Marketplace chat').toString())))));})]));
}

class TajirLandMeasurePage extends StatefulWidget {
 const TajirLandMeasurePage({super.key});
 @override State<TajirLandMeasurePage> createState()=>_TajirLandMeasurePageState();
}
class _TajirLandMeasurePageState extends State<TajirLandMeasurePage>{
 final List<Position> points=[];
 StreamSubscription<Position>? tracking;
 StreamSubscription<List<ConnectivityResult>>? connectivitySub;
 bool measuring=false,saving=false;
 int rejectedGpsPoints=0;
 List<Map<String,dynamic>> savedMeasurements=[];
 String measurementType='area';
 @override void initState(){super.initState();loadLocalMeasurements();syncPending();connectivitySub=Connectivity().onConnectivityChanged.listen((states){if(states.any((v)=>v!=ConnectivityResult.none))syncPending();});}
 Future<void> loadLocalMeasurements()async{
  try{final user=Supabase.instance.client.auth.currentUser;if(user==null)return;final prefs=await SharedPreferences.getInstance();final key='tajir_land_measurements_${user.id}';final rows=(prefs.getStringList(key)??<String>[]).map((v)=>Map<String,dynamic>.from(jsonDecode(v) as Map)).toList();if(mounted)setState(()=>savedMeasurements=rows.reversed.take(10).toList());}catch(_){}
 }
 Future<void> syncPending()async{
  try{
   final user=Supabase.instance.client.auth.currentUser;if(user==null)return;
   final prefs=await SharedPreferences.getInstance();final key='tajir_land_measurements_${user.id}';
   final rows=(prefs.getStringList(key)??<String>[]).map((v)=>jsonDecode(v) as Map<String,dynamic>).toList();var changed=false;
   for(var i=0;i<rows.length;i++){if(rows[i]['sync_status']=='synced')continue;try{
    final row=rows[i];
    var rowSynced=true;
    if(row['measurement_type']=='area' && row['farm_id']==null){
     try{
      final farmResult=await Supabase.instance.client.rpc('tajir_register_or_match_farm',params:{'p_boundary':row['points'],'p_area_m2':row['area_m2'],'p_perimeter_m':row['perimeter_m'],'p_service_booking_id':row['service_booking_id']});
      if(farmResult is Map && farmResult['farm_id']!=null){row['farm_id']=farmResult['farm_id'].toString();changed=true;}else{rowSynced=false;}
     }catch(_){rowSynced=false;}
    }
    if(row['owner_profile_id']!=null){
     final shared=<String,dynamic>{'id':row['id'],'farm_id':row['farm_id'],'owner_profile_id':row['owner_profile_id'],'measured_by_user_id':row['measured_by_user_id'],'service_booking_id':row['service_booking_id'],'measurement_type':row['measurement_type'],'distance_m':row['distance_m'],'distance_km':row['distance_km'],'area_m2':row['area_m2'],'area_acres':row['area_acres'],'perimeter_m':row['perimeter_m'],'points':row['points'],'point_count':row['point_count'],'max_accuracy_m':row['max_accuracy_m'],'measured_at':row['measured_at']};
     try{await Supabase.instance.client.from('tractor_land_measurements').upsert(shared);}catch(_){rowSynced=false;}
    }
    try{
     final legacy=Map<String,dynamic>.from(row)..remove('owner_profile_id')..remove('measured_by_user_id')..remove('service_booking_id');
     await Supabase.instance.client.from('land_measurements').upsert(legacy);
    }catch(_){rowSynced=false;}
    if(rowSynced){rows[i]['sync_status']='synced';changed=true;}
   }catch(_){}}
   if(changed)await prefs.setStringList(key,rows.map((v)=>jsonEncode(v)).toList());
   if(mounted)setState(()=>savedMeasurements=rows.reversed.take(10).toList());
  }catch(_){}
 }
 String message='Choose Area to measure a farm boundary or Distance to measure a route.';
 double get perimeter{
  double v=0;for(var i=1;i<points.length;i++){v+=Geolocator.distanceBetween(points[i-1].latitude,points[i-1].longitude,points[i].latitude,points[i].longitude);}
  if(measurementType=='area'&&points.length>2)v+=Geolocator.distanceBetween(points.last.latitude,points.last.longitude,points.first.latitude,points.first.longitude);
  return v;
 }
 double get routeDistance{
  double v=0;for(var i=1;i<points.length;i++){v+=Geolocator.distanceBetween(points[i-1].latitude,points[i-1].longitude,points[i].latitude,points[i].longitude);}return v;
 }
 double get areaM2{
  if(measurementType!='area'||points.length<3)return 0;
  const r=6378137.0;final lat=points.map((p)=>p.latitude).reduce((a,b)=>a+b)/points.length*math.pi/180;
  final xy=points.map((p)=>(x:r*p.longitude*math.pi/180*math.cos(lat),y:r*p.latitude*math.pi/180)).toList();
  double sum=0;for(var i=0;i<xy.length;i++){final a=xy[i],b=xy[(i+1)%xy.length];sum+=a.x*b.y-b.x*a.y;}return sum.abs()/2;
 }
 double get acres=>areaM2/4046.8564224;
 double _landPointDistance(Map a, Map b)=>Geolocator.distanceBetween(
  (a['lat'] as num).toDouble(),(a['lng'] as num).toDouble(),
  (b['lat'] as num).toDouble(),(b['lng'] as num).toDouble());
 Future<Map<String,dynamic>?> _findSavedLandDuplicate(List<Map<String,dynamic>> boundary,double measuredArea)async{
  final user=Supabase.instance.client.auth.currentUser;if(user==null)return null;
  final prefs=await SharedPreferences.getInstance();
  final rows=(prefs.getStringList('tajir_land_measurements_${user.id}')??<String>[])
    .map((v)=>Map<String,dynamic>.from(jsonDecode(v) as Map))
    .where((r)=>r['measurement_type']=='area').toList();
  for(final row in rows){
   final oldArea=(row['area_m2'] as num?)?.toDouble()??0;
   if(oldArea<=0||measuredArea<=0)continue;
   final ratio=math.min(oldArea,measuredArea)/math.max(oldArea,measuredArea);
   if(ratio<0.80)continue;
   final oldPoints=(row['points'] as List?)?.whereType<Map>().toList()??<Map>[];
   if(oldPoints.length<3)continue;
   double directedMean(List<Map> from,List<Map> to){
    var sum=0.0;
    for(final p in from){
     var nearest=double.infinity;
     for(final q in to){final d=_landPointDistance(p,q);if(d<nearest)nearest=d;}
     sum+=nearest;
    }
    return sum/from.length;
   }
   final mean=(directedMean(boundary,oldPoints)+directedMean(oldPoints,boundary))/2;
   if(mean<=15)return row;
  }
  return null;
 }
 Future<void> start()async{
  var p=await Geolocator.checkPermission();if(p==LocationPermission.denied)p=await Geolocator.requestPermission();
  if(p==LocationPermission.deniedForever){setState(()=>message='Location permission is blocked. Open Android app settings and allow precise location.');await Geolocator.openAppSettings();return;}
  if(p==LocationPermission.denied){setState(()=>message='Allow location permission to measure your farm or route.');return;}
  if(!await Geolocator.isLocationServiceEnabled()){setState(()=>message='Turn on phone GPS/location services, then tap Start again.');await Geolocator.openLocationSettings();return;}
  setState(() { points.clear();rejectedGpsPoints=0;measuring=true;message=measurementType=='area'?'Waiting for a good GPS fix. Walk slowly around the full farm boundary.':'Waiting for a good GPS fix. Follow the route you want to measure.'; });
  tracking=Geolocator.getPositionStream(locationSettings:const LocationSettings(accuracy:LocationAccuracy.bestForNavigation,distanceFilter:2,timeLimit:Duration(minutes:30))).listen((p){
   if(!mounted||!measuring)return;
   if(!p.latitude.isFinite||!p.longitude.isFinite||p.accuracy<=0||p.accuracy>25){setState(()=>rejectedGpsPoints++);return;}
   if(points.isNotEmpty){final previous=points.last;final metres=Geolocator.distanceBetween(previous.latitude,previous.longitude,p.latitude,p.longitude);final seconds=p.timestamp.difference(previous.timestamp).inMilliseconds/1000.0;if(seconds>0&&metres/seconds>80){setState(()=>rejectedGpsPoints++);return;}}
   setState((){points.add(p);message=p.accuracy<=10?'Good GPS fix. Continue along the boundary or route.':'GPS fix accepted, but accuracy is moderate. Move to an open area for better results.';});
  },onError:(e){if(mounted)setState(()=>{measuring=false,message='GPS tracking stopped: ${friendlyError(e)}. Start again when location is available.'});});
 }
 Future<void> finish()async{
  await tracking?.cancel();tracking=null;
  final minimum=measurementType=='area'?3:2;
  if(points.length<minimum){setState(() { measuring=false;message=measurementType=='area'?'At least three GPS points are needed to calculate an area.':'At least two GPS points are needed to calculate distance.'; });return;}
  setState(() { measuring=false;saving=true; });
  try{
   final user=Supabase.instance.client.auth.currentUser;if(user==null)throw Exception('Sign in before saving.');
   final id='${user.id}_${DateTime.now().microsecondsSinceEpoch}';
   final coords=points.map((p)=>{'lat':p.latitude,'lng':p.longitude,'accuracy_m':p.accuracy,'time':p.timestamp.toUtc().toIso8601String()}).toList();
   if(measurementType=='area'){
    final duplicate=await _findSavedLandDuplicate(coords,areaM2);
    if(duplicate!=null){
     if(!mounted)return;
     setState(()=>saving=false);
     final useExisting=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
      title:const Text('This land is already saved'),
      content:Text('A matching land boundary is already recorded on this phone. Its saved size is ${((duplicate['area_m2'] as num).toDouble()/4046.8564224).toStringAsFixed(3)} acres. TAJIR will reuse that land record instead of creating a duplicate.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Close')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Use saved land'))]));
     if(useExisting==true&&mounted){Navigator.pop(context,{'acres':(duplicate['area_acres'] as num?)?.toDouble()??0.0,'farm_id':duplicate['farm_id']});}
     return;
    }
   }
   final distance=routeDistance;
   String? ownerProfileId; String? serviceBookingId;
   Map<String,dynamic>? ownProfile;
   try { ownProfile=await Supabase.instance.client.from('tractor_owner_profiles').select('id').eq('profile_id',user.id).maybeSingle(); } catch (_) {}
   if(ownProfile!=null){ownerProfileId=ownProfile['id'].toString();}
   else{
    final prefs=await SharedPreferences.getInstance();
    ownerProfileId=prefs.getString('tajir_measurement_owner_profile_${user.id}');
    if(ownerProfileId!=null && ownerProfileId!.isNotEmpty) {
      // Cached owner profile permits an owner to record measurements without data.
    } else {
    Map<String,dynamic>? assignment;
    try {
      assignment=await Supabase.instance.client.from('tractor_owner_service_bookings').select('id,owner_profile_id').eq('assigned_driver_profile_id',user.id).order('created_at',ascending:false).limit(1).maybeSingle();
    } catch (_) {}
    if(assignment==null){
      final prefs=await SharedPreferences.getInstance();
      final cached=(prefs.getStringList('tajir_driver_owner_assignments_${user.id}')??<String>[]);
      if(cached.isNotEmpty){final parsed=Map<String,dynamic>.from(jsonDecode(cached.first) as Map);assignment={'id':parsed['id'],'owner_profile_id':parsed['owner_profile_id']};}
    }
    if(assignment!=null){ownerProfileId=assignment['owner_profile_id'].toString();serviceBookingId=assignment['id'].toString();}
     }
   }
   final record={'id':id,'user_id':user.id,'farm_id':null,'owner_profile_id':ownerProfileId,'measured_by_user_id':user.id,'service_booking_id':serviceBookingId,'measurement_type':measurementType,'distance_m':distance,'distance_km':distance/1000,'area_m2':areaM2,'area_acres':acres,'perimeter_m':measurementType=='area'?perimeter:0.0,'points':coords,'point_count':points.length,'max_accuracy_m':points.map((p)=>p.accuracy).reduce((a,b)=>math.max(a,b).toDouble()),'measured_at':DateTime.now().toUtc().toIso8601String(),'sync_status':'pending'};
   if(measurementType=='area'){
    try{
     final farmResult=await Supabase.instance.client.rpc('tajir_register_or_match_farm',params:{'p_boundary':coords,'p_area_m2':areaM2,'p_perimeter_m':perimeter,'p_service_booking_id':serviceBookingId});
     if(farmResult is Map && farmResult['farm_id']!=null)record['farm_id']=farmResult['farm_id'].toString();
    }catch(_){/* Keep the GPS measurement offline/pending; sync will register or match the farm later. */}
   }
   final prefs=await SharedPreferences.getInstance(),key='tajir_land_measurements_${user.id}';
   final list=(prefs.getStringList(key)??<String>[]).map((v)=>jsonDecode(v) as Map<String,dynamic>).toList()..add(record);
   await prefs.setStringList(key,list.map((v)=>jsonEncode(v)).toList());
   var synced=false;try{
    if(record['owner_profile_id']!=null){
     final shared=<String,dynamic>{'id':record['id'],'farm_id':record['farm_id'],'owner_profile_id':record['owner_profile_id'],'measured_by_user_id':record['measured_by_user_id'],'service_booking_id':record['service_booking_id'],'measurement_type':record['measurement_type'],'distance_m':record['distance_m'],'distance_km':record['distance_km'],'area_m2':record['area_m2'],'area_acres':record['area_acres'],'perimeter_m':record['perimeter_m'],'points':record['points'],'point_count':record['point_count'],'max_accuracy_m':record['max_accuracy_m'],'measured_at':record['measured_at']};
     await Supabase.instance.client.from('tractor_land_measurements').upsert(shared);
    }
    final legacy=Map<String,dynamic>.from(record)..remove('owner_profile_id')..remove('measured_by_user_id')..remove('service_booking_id');
    await Supabase.instance.client.from('land_measurements').upsert(legacy);
   synced=measurementType!='area'||record['farm_id']!=null;
   }catch(_){}
   if(synced){record['sync_status']='synced';list[list.length-1]=record;await prefs.setStringList(key,list.map((v)=>jsonEncode(v)).toList());}
   if(!mounted)return;
   setState(()=>savedMeasurements=list.reversed.take(10).toList());
   final summary=measurementType=='area'?'Area: ${acres.toStringAsFixed(3)} acres\\n${(areaM2/10000).toStringAsFixed(4)} hectares\\n${areaM2.toStringAsFixed(1)} m²\\nBoundary perimeter: ${perimeter.toStringAsFixed(1)} m':'Route distance: ${distance.toStringAsFixed(1)} m (${(distance/1000).toStringAsFixed(3)} km)';
   final maxAccuracy=(record['max_accuracy_m'] as num).toDouble().toStringAsFixed(1);
   setState(() { saving=false;message=synced?'Saved on this phone and synced to TAJIR.':'Saved offline. It will sync when internet returns.'; });
   await showDialog<void>(context:context,builder:(c)=>AlertDialog(title:Text(measurementType=='area'?'Area measurement saved':'Distance measurement saved'),content:Text('$summary\\nGPS points: ${points.length}\\nMaximum recorded GPS error: $maxAccuracy m\\n${synced?'Synced':'Pending sync'}'),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Close')),if(measurementType=='area')FilledButton(onPressed:(){Navigator.pop(c);Navigator.pop(context,{'acres':acres,'farm_id':record['farm_id']});},child:const Text('Use this area'))]));
  }catch(e){if(mounted)setState(() { saving=false;message='Could not save: ${friendlyError(e)}'; });}
 }
 @override void dispose(){tracking?.cancel();connectivitySub?.cancel();super.dispose();}
 @override Widget build(BuildContext context)=>ListView(padding:const EdgeInsets.all(16),children:[
  const Text('TAJIR Area & Distance Measure',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
  const Text('Built into TAJIR: no separate measurement app is required. Keep GPS enabled and measure outdoors for better accuracy.'),
  SegmentedButton<String>(segments:const [ButtonSegment(value:'area',label:Text('Land area'),icon:Icon(Icons.crop_square)),ButtonSegment(value:'distance',label:Text('Route distance'),icon:Icon(Icons.route))],selected:{measurementType},onSelectionChanged:measuring||saving?null:(v)=>setState((){measurementType=v.first;points.clear();message=measurementType=='area'?'Walk around the full farm boundary.':'Start at one end and follow the route to measure.';})),
  Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
   if(measurementType=='area')...[
    Text('${acres.toStringAsFixed(3)} acres',style:const TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
    Text('${(areaM2/10000).toStringAsFixed(4)} hectares • ${areaM2.toStringAsFixed(1)} m²'),
    Text('Boundary perimeter: ${perimeter.toStringAsFixed(1)} metres'),
   ]else...[
    Text('${routeDistance.toStringAsFixed(1)} metres',style:const TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
    Text('${(routeDistance/1000).toStringAsFixed(3)} kilometres'),
   ],
   Text('GPS points: ${points.length}'),
   if(points.isNotEmpty)Text('Latest GPS accuracy: ${points.last.accuracy.toStringAsFixed(1)} m'),
  ]))),
  Container(height:170,decoration:BoxDecoration(color:brandGreen.withOpacity(.07),borderRadius:BorderRadius.circular(12)),child:CustomPaint(painter:_LandBoundaryPainter(points),child:Center(child:points.isEmpty?const Icon(Icons.landscape_outlined,size:56):Text('${points.length} recorded GPS points')))),
  Text(message,style:const TextStyle(color:brandGreen)),
  if(rejectedGpsPoints>0)Text('Ignored $rejectedGpsPoints weak or implausible GPS readings. Keep the phone outdoors with a clear view of the sky.',style:const TextStyle(fontSize:12,color:Colors.deepOrange)),
  if(!measuring)FilledButton.icon(onPressed:saving?null:start,icon:const Icon(Icons.play_arrow),label:Text(measurementType=='area'?'Start area measurement':'Start distance measurement')),
  if(measuring)...[
   FilledButton.icon(onPressed:finish,icon:const Icon(Icons.stop),label:const Text('Finish and save')),
   TextButton.icon(onPressed:()async{final discard=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Discard measurement?'),content:const Text('The current GPS points will be cleared and not saved.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Keep measuring')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Discard'))]));if(discard==true&&mounted){await tracking?.cancel();tracking=null;setState(()=>{measuring=false,points.clear(),message='Measurement discarded. You can start again.'});}},icon:const Icon(Icons.delete_outline),label:const Text('Discard measurement')),
  ],
  if(saving)const Center(child:CircularProgressIndicator()),
  if(savedMeasurements.isNotEmpty)...[
   const Divider(height:28),
   const Text('Recent saved measurements',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
   ...savedMeasurements.map((r){final area=(r['area_acres'] as num?)?.toDouble()??0.0;final distance=(r['distance_m'] as num?)?.toDouble()??0.0;final isArea=r['measurement_type']=='area';final synced=r['sync_status']=='synced';final date=DateTime.tryParse((r['measured_at']??'').toString())?.toLocal();return Card(child:ListTile(leading:Icon(isArea?Icons.crop_square:Icons.route,color:brandGreen),title:Text(isArea?'${area.toStringAsFixed(3)} acres • ${(area*4046.8564224).toStringAsFixed(0)} m²':'${distance.toStringAsFixed(1)} m • ${(distance/1000).toStringAsFixed(3)} km'),subtitle:Text('${date==null?'Date unavailable':date.toString().split('.').first} • ${r['point_count']??0} GPS points'),trailing:Icon(synced?Icons.cloud_done_outlined:Icons.cloud_upload_outlined,color:synced?brandGreen:Colors.deepOrange)));}),
  ],
  const Text('GPS measurements are operational estimates, not certified legal surveys. Tree cover, buildings and poor satellite signal can affect accuracy. The route distance follows recorded GPS points and is not a straight-line estimate.',style:TextStyle(fontSize:12,color:Colors.black54)),
 ]);
}
class _LandBoundaryPainter extends CustomPainter{
 final List<Position> points;_LandBoundaryPainter(this.points);
 @override void paint(Canvas c,Size s){
  if(points.isEmpty)return;
  final minLat=points.map((p)=>p.latitude).reduce(math.min),maxLat=points.map((p)=>p.latitude).reduce(math.max);
  final minLon=points.map((p)=>p.longitude).reduce(math.min),maxLon=points.map((p)=>p.longitude).reduce(math.max);
  final midLat=(minLat+maxLat)/2,cosLat=math.cos(midLat*math.pi/180);
  final rawW=math.max((maxLon-minLon).abs()*cosLat,1e-9).toDouble(),rawH=math.max((maxLat-minLat).abs(),1e-9).toDouble();
  const pad=22.0;final scale=math.min((s.width-2*pad)/rawW,(s.height-2*pad)/rawH).toDouble();
  final drawW=rawW*scale,drawH=rawH*scale,offX=(s.width-drawW)/2,offY=(s.height-drawH)/2;
  Offset pos(Position p)=>Offset(offX+(p.longitude-minLon)*cosLat*scale,s.height-offY-(p.latitude-minLat)*scale);
  final path=Path()..moveTo(pos(points.first).dx,pos(points.first).dy);
  for(final p in points.skip(1)){final q=pos(p);path.lineTo(q.dx,q.dy);}
  final fill=Paint()..color=brandGreen.withOpacity(.16)..style=PaintingStyle.fill;
  final outline=Paint()..color=brandGreen..strokeWidth=3..strokeJoin=StrokeJoin.round..style=PaintingStyle.stroke;
  if(points.length>=3){final closed=Path.from(path)..close();c.drawPath(closed,fill);c.drawPath(closed,outline);}
  else{c.drawPath(path,outline);}
  final dot=Paint()..color=brandGreen;
  for(var i=0;i<points.length;i++){c.drawCircle(pos(points[i]),i==0?6:3.5,dot);}
  if(points.length>=3){
   final first=pos(points.first);
   c.drawCircle(first,9,Paint()..color=Colors.white..style=PaintingStyle.stroke..strokeWidth=2);
  }
 }
 @override bool shouldRepaint(covariant _LandBoundaryPainter old)=>old.points!=points;
}

class DirectorTractorRatesPage extends StatefulWidget{const DirectorTractorRatesPage({super.key});@override State<DirectorTractorRatesPage> createState()=>_DirectorTractorRatesPageState();}
class _DirectorTractorRatesPageState extends State<DirectorTractorRatesPage>{
 final db=Supabase.instance.client;final rate=TextEditingController();final county=TextEditingController(),region=TextEditingController(),village=TextEditingController();
 String service='ploughing',unit='per_acre';bool loading=true,saving=false;List<Map<String,dynamic>> rows=[];
 @override void initState(){super.initState();load();}
 @override void dispose(){rate.dispose();county.dispose();region.dispose();village.dispose();super.dispose();}
 Future<void> load()async{try{final r=await db.from('tractor_service_rates').select().eq('is_active',true).order('service_type').order('county');if(mounted)setState(()=>rows=List<Map<String,dynamic>>.from(r));}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));}if(mounted)setState(()=>loading=false);}
 Future<void> save()async{
  final value=double.tryParse(rate.text.trim());if(value==null||value<0){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Enter a valid rate.')));return;}
  if(county.text.trim().isEmpty&&region.text.trim().isEmpty&&village.text.trim().isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Set at least a County, Region or Village for this rate.')));return;}
  if(service!='transport'&&unit!='per_acre'){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Ploughing, harrowing and planting must be priced per acre.')));return;}
  setState(()=>saving=true);
  try{
   final c=county.text.trim(),r=region.text.trim(),v=village.text.trim();
   final match=rows.where((x)=>x['service_type']==service&&x['pricing_unit']==unit&&(x['county']??'')==c&&(x['region']??'')==r&&(x['village']??'')==v).toList();
   final payload={'service_type':service,'pricing_unit':unit,'rate':value,'county':c.isEmpty?null:c,'region':r.isEmpty?null:r,'village':v.isEmpty?null:v,'is_active':true,'updated_by':db.auth.currentUser!.id,'updated_at':DateTime.now().toUtc().toIso8601String()};
   if(match.isEmpty){await db.from('tractor_service_rates').insert(payload);}else{await db.from('tractor_service_rates').update(payload).eq('id',match.first['id']);}
   rate.clear();if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Tractor service rate saved.')));await load();
  }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));}
  if(mounted)setState(()=>saving=false);
 }
 @override Widget build(BuildContext context)=>ListView(padding:const EdgeInsets.all(16),children:[
  const Text('Tractor Service Rates',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
  const Text('Set separate TAJIR-approved rates for each service and location. Village rates override Region rates, which override County rates. These are not TAJIR product prices or company branches.'),
  DropdownButtonFormField<String>(value:service,decoration:const InputDecoration(labelText:'Service'),items:const [DropdownMenuItem(value:'ploughing',child:Text('Ploughing')),DropdownMenuItem(value:'harrowing',child:Text('Harrowing')),DropdownMenuItem(value:'tilling',child:Text('Tilling')),DropdownMenuItem(value:'spraying',child:Text('Spraying')),DropdownMenuItem(value:'planting',child:Text('Planting')),DropdownMenuItem(value:'transport',child:Text('Transport')),DropdownMenuItem(value:'other',child:Text('Other'))],onChanged:(v)=>setState((){service=v??'ploughing';if(service!='transport')unit='per_acre';})),
  if(service=='transport')DropdownButtonFormField<String>(value:unit=='per_acre'?'per_trip':unit,decoration:const InputDecoration(labelText:'Transport charge basis'),items:const [DropdownMenuItem(value:'per_trip',child:Text('Per trip')),DropdownMenuItem(value:'per_km',child:Text('Per kilometre')),DropdownMenuItem(value:'per_tonne',child:Text('Per tonne'))],onChanged:(v)=>setState(()=>unit=v??'per_trip')),
  if(service!='transport'&&service!='other')const ListTile(contentPadding:EdgeInsets.zero,title:Text('Rate unit: per acre')),
  if(service=='other')DropdownButtonFormField<String>(value:unit,decoration:const InputDecoration(labelText:'Pricing unit'),items:const [DropdownMenuItem(value:'per_acre',child:Text('Per acre')),DropdownMenuItem(value:'per_trip',child:Text('Per trip')),DropdownMenuItem(value:'per_km',child:Text('Per kilometre')),DropdownMenuItem(value:'per_tonne',child:Text('Per tonne'))],onChanged:(v)=>setState(()=>unit=v??'per_acre')),
  TextField(controller:rate,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Rate (KES)')),
  const SizedBox(height:8),const Text('Location scope (at least one required)',style:TextStyle(fontWeight:FontWeight.w600)),
  TextField(controller:county,decoration:const InputDecoration(labelText:'County (optional)')),
  TextField(controller:region,decoration:const InputDecoration(labelText:'Region (optional)')),
  TextField(controller:village,decoration:const InputDecoration(labelText:'Village (optional)')),
  FilledButton(onPressed:saving?null:save,child:Text(saving?'Saving…':'Save TAJIR-approved rate')),
  const Divider(),const Text('Active rates',style:TextStyle(fontWeight:FontWeight.bold)),
  if(loading)const LinearProgressIndicator(),
  if(!loading&&rows.isEmpty)const Text('No tractor rates have been configured yet.'),
  ...rows.map((r)=>Card(child:ListTile(leading:const Icon(Icons.agriculture,color:brandGreen),title:Text('${r['service_type']} • KES ${r['rate']} / ${r['pricing_unit'].toString().replaceAll('per_','')}'),subtitle:Text([r['county'],r['region'],r['village']].where((x)=>x!=null&&x.toString().isNotEmpty).join(' › ')),trailing:TextButton(onPressed:()async{await db.from('tractor_service_rates').update({'is_active':false,'updated_at':DateTime.now().toUtc().toIso8601String()}).eq('id',r['id']);await load();},child:const Text('Deactivate'))))),
 ]);
}

class CustomerTractorPage extends StatefulWidget{final bool adminPreview;const CustomerTractorPage({this.adminPreview=false});@override State<CustomerTractorPage> createState()=>_CustomerTractorPageState();}
class _CustomerTractorPageState extends State<CustomerTractorPage>{
 List<Map<String,dynamic>> tractors=[];List<Map<String,dynamic>> farms=[];bool busy=true,saving=false,quoting=false;
 String? tractor;String? selectedFarmId;String service='ploughing',transportUnit='per_trip';
 Map<String,dynamic>? quote;String? quoteError;int quoteRequest=0;
 final location=TextEditingController(),county=TextEditingController(),region=TextEditingController(),village=TextEditingController(),quantity=TextEditingController();
 DateTime date=DateTime.now().add(const Duration(days:1));
 bool get isTransport=>service=='transport';
 bool get hasVariablePricingUnit=>service=='transport'||service=='other';
 bool get usesLandArea=>!isTransport&&(!hasVariablePricingUnit||transportUnit=='per_acre');
 String get unitLabel=>hasVariablePricingUnit?({'per_acre':'acres','per_trip':'trips','per_km':'kilometres','per_tonne':'tonnes'}[transportUnit]??'trips'):'acres';
 @override void initState(){super.initState();load();}
 @override void dispose(){location.dispose();county.dispose();region.dispose();village.dispose();quantity.dispose();super.dispose();}
 Future<void> load()async{
  if(widget.adminPreview){tractors=[];tractor=null;if(mounted)setState(()=>busy=false);return;}
  try{final r=await Supabase.instance.client.rpc('customer_list_tractor_services');tractors=List<Map<String,dynamic>>.from(r);tractor=tractors.isEmpty?null:tractors.first['tractor_id'].toString();}
  catch(_){tractors=[];tractor=null;}
  try{final f=await Supabase.instance.client.rpc('customer_list_my_farms');farms=List<Map<String,dynamic>>.from(f);if(selectedFarmId!=null&&!farms.any((x)=>x['farm_id'].toString()==selectedFarmId))selectedFarmId=null;}
  catch(_){farms=[];}
  if(mounted)setState(()=>busy=false);
 }
 Future<void> refreshQuote()async{
  if(widget.adminPreview){if(mounted)setState(()=>{quote=null,quoting=false,quoteError='Pricing and booking actions are disabled in director preview.'});return;}
  final request=++quoteRequest;final q=double.tryParse(quantity.text.trim());
  if(q==null||q<=0||location.text.trim().length<3){if(mounted)setState((){quote=null;quoting=false;quoteError=null;});return;}
  setState(()=>quoting=true);
  try{
   final r=await Supabase.instance.client.rpc('customer_quote_tractor_service',params:{
    'p_service_type':service,'p_county':county.text.trim(),'p_region':region.text.trim(),
    'p_village':village.text.trim(),'p_quantity':q,'p_pricing_unit':hasVariablePricingUnit?transportUnit:null
   });
   if(!mounted||request!=quoteRequest)return;
   final row=(r as List).first;
   setState((){quote=Map<String,dynamic>.from(row)..['quantity']=q;quoteError=null;});
  }catch(e){if(!mounted||request!=quoteRequest)return;setState((){quote=null;quoteError=friendlyError(e);});}
  if(mounted&&request==quoteRequest)setState(()=>quoting=false);
 }
 Future<void> book()async{
  if(widget.adminPreview)return;
  if(location.text.trim().length<3||county.text.trim().isEmpty||region.text.trim().isEmpty||village.text.trim().isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Enter the farm location: County, Region and Village.')));return;}
  if(usesLandArea&&selectedFarmId==null){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Measure and register this farm with GPS, or select an existing farm, before booking. This keeps all services linked to one farm record.')));return;}
  final q=double.tryParse(quantity.text.trim());
  if(q==null||q<=0){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Enter a valid quantity in $unitLabel.')));return;}
  if(quote==null){await refreshQuote();if(quote==null){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(quoteError??'A valid TAJIR-approved rate is required before booking.')));return;}}
  setState(()=>saving=true);
  try{
   final r=await Supabase.instance.client.rpc('customer_book_tractor_service_priced',params:{
    'p_tractor_id':tractor,'p_service_type':service,'p_service_location':location.text.trim(),
    'p_county':county.text.trim(),'p_region':region.text.trim(),'p_village':village.text.trim(),
    'p_quantity':q,'p_pricing_unit':hasVariablePricingUnit?transportUnit:null,
    'p_booked_for':date.toUtc().toIso8601String(),'p_notes':null,'p_farm_id':selectedFarmId
   });
   final row=(r as List).first;final job=row['job_number'].toString();
   if(mounted){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Booking submitted: $job. Total: KES ${row['total_charge']}')));location.clear();quantity.clear();setState(()=>quote=null);}
  }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));}
  if(mounted)setState(()=>saving=false);
 }
 @override Widget build(BuildContext context)=>ListView(padding:const EdgeInsets.all(18),children:[
  if(widget.adminPreview)const Card(child:ListTile(leading:Icon(Icons.visibility_outlined),title:Text('Director preview'),subtitle:Text('This is the customer booking screen. Submitting a booking is disabled while the director is viewing it.'))),
  const Text('Book tractor service',style:TextStyle(fontSize:21,fontWeight:FontWeight.bold)),
  if(busy)const LinearProgressIndicator(),
  if(tractors.isNotEmpty)DropdownButtonFormField<String>(value:tractor,items:tractors.map((t)=>DropdownMenuItem(value:t['tractor_id'].toString(),child:Text(t['selection_label'].toString()))).toList(),onChanged:(v)=>setState(()=>tractor=v),decoration:const InputDecoration(labelText:'Preferred available tractor (optional)')),
  if(!busy&&tractors.isEmpty)Container(padding:const EdgeInsets.all(12),margin:const EdgeInsets.only(bottom:8),decoration:BoxDecoration(color:brandGreen.withOpacity(.08),borderRadius:BorderRadius.circular(12)),child:const Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(Icons.support_agent,color:brandGreen),SizedBox(width:10),Expanded(child:Text('You can still place your booking. Your request will be sent to the TAJIR support, who will arrange and assign a tractor for you.'))])),
  DropdownButtonFormField<String>(value:service,items:const [DropdownMenuItem(value:'ploughing',child:Text('Ploughing')),DropdownMenuItem(value:'harrowing',child:Text('Harrowing')),DropdownMenuItem(value:'planting',child:Text('Planting')),DropdownMenuItem(value:'transport',child:Text('Transport')),DropdownMenuItem(value:'other',child:Text('Other'))],onChanged:(v){setState((){service=v??'ploughing';if(service=='transport'&&transportUnit=='per_acre')transportUnit='per_trip';});refreshQuote();},decoration:const InputDecoration(labelText:'Service')),
  if(hasVariablePricingUnit)DropdownButtonFormField<String>(value:transportUnit,items:(service=='transport'?const ['per_trip','per_km','per_tonne']:const ['per_acre','per_trip','per_km','per_tonne']).map((u)=>DropdownMenuItem(value:u,child:Text({'per_acre':'Per acre','per_trip':'Per trip','per_km':'Per kilometre','per_tonne':'Per tonne'}[u]!))).toList(),onChanged:(v){setState(()=>transportUnit=v??'per_trip');refreshQuote();},decoration:InputDecoration(labelText:service=='transport'?'Transport pricing basis':'Other service pricing basis')), 
  const Text('Farm location',style:TextStyle(fontWeight:FontWeight.w600)),
  TextField(controller:county,decoration:const InputDecoration(labelText:'County',hintText:'Select or enter county'),onChanged:(_)=>refreshQuote()),
  TextField(controller:region,decoration:const InputDecoration(labelText:'Region',hintText:'Select or enter region'),onChanged:(_)=>refreshQuote()),
  TextField(controller:village,decoration:const InputDecoration(labelText:'Village',hintText:'Select or enter village'),onChanged:(_)=>refreshQuote()),
  TextField(controller:location,decoration:const InputDecoration(labelText:'Specific farm location / directions'),onChanged:(_)=>refreshQuote()),
  TextField(controller:quantity,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:usesLandArea?'Land size (acres)':'Service quantity ($unitLabel)'),onChanged:(_)=>refreshQuote()),
  if(usesLandArea)...[
   if(farms.isNotEmpty)DropdownButtonFormField<String>(value:selectedFarmId,items:[const DropdownMenuItem<String>(value:null,child:Text('No farm selected')),...farms.map((f)=>DropdownMenuItem<String>(value:f['farm_id'].toString(),child:Text('${((f['area_m2'] as num).toDouble()/4046.8564224).toStringAsFixed(2)} acres • ${f['farm_id'].toString().substring(0,8)}')))],onChanged:(v)=>setState(()=>selectedFarmId=v),decoration:const InputDecoration(labelText:'Use an existing farm (optional)')),
   OutlinedButton.icon(onPressed:()=>Navigator.push<Map<String,dynamic>>(context,MaterialPageRoute(builder:(_)=>const TajirLandMeasurePage())).then((value){if(value!=null&&mounted){final acres=(value['acres'] as num).toDouble();quantity.text=acres.toStringAsFixed(3);selectedFarmId=value['farm_id']?.toString();load();refreshQuote();}}),icon:const Icon(Icons.gps_fixed),label:const Text('Measure or register this farm with GPS')),
   if(selectedFarmId!=null)Text('This booking will be linked to the selected farm. You can book harrowing, planting or another service against the same farm.',style:const TextStyle(fontSize:12,color:brandGreen)),
 ],
  if(quoting)const LinearProgressIndicator(),
  if(quote!=null)Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
   const Text('Automatic service calculation',style:TextStyle(fontWeight:FontWeight.bold)),
   Text('Rate: KES ${quote!['unit_rate']} per ${unitLabel.substring(0,unitLabel.length-1)}'),
   Text('Quantity: ${quote!['quantity']} $unitLabel'),
   const Divider(),
   Text('Estimated total: KES ${quote!['total_charge']}',style:const TextStyle(fontSize:20,fontWeight:FontWeight.bold,color:brandGreen)),
   const Text('Rate selected from the most specific matching location set by the TAJIR support.',style:TextStyle(fontSize:12)),
  ]))),
  if(quoteError!=null&&quantity.text.isNotEmpty)Text(quoteError!,style:const TextStyle(color:Colors.red)),
  ListTile(title:Text('Booking date: '+date.toLocal().toString().split(' ')[0]),trailing:TextButton(onPressed:()async{final d=await showDatePicker(context:context,initialDate:date,firstDate:DateTime.now(),lastDate:DateTime.now().add(const Duration(days:365)));if(d!=null)setState(()=>date=d);},child:const Text('Choose'))),
  FilledButton(onPressed:widget.adminPreview||busy||saving||quoting?null:book,child:Text(widget.adminPreview?'Booking disabled in preview':saving?'Sending request…':'Submit booking request'))
 ]);
}
class CustomerTractorBookingsPage extends StatefulWidget{final String? customerProfileId;final bool adminPreview;const CustomerTractorBookingsPage({this.customerProfileId,this.adminPreview=false});@override State<CustomerTractorBookingsPage> createState()=>_CustomerTractorBookingsPageState();}
class _CustomerTractorBookingsPageState extends State<CustomerTractorBookingsPage>{
 List<Map<String,dynamic>> rows=[];bool busy=true;
 @override void initState(){super.initState();load();}
 Future<void> load()async{
  try{
   if(widget.adminPreview){
    if(widget.customerProfileId==null)throw const FormatException('The selected client account is missing.');
    final result=await Supabase.instance.client.rpc('tajir_director_list_customer_tractor_bookings',params:{'p_profile_id':widget.customerProfileId});
    final bookingRows=List<Map<String,dynamic>>.from(result);
    for(final row in bookingRows){
     if(row['driver_profile_id']!=null)row['driver_contact']={'driver_profile_id':row['driver_profile_id'],'driver_name':row['driver_name'],'driver_phone':row['driver_phone']};
    }
    if(mounted)setState(()=>rows=bookingRows);
   }else{
    final results=await Future.wait<dynamic>([
     Supabase.instance.client.rpc('customer_list_tractor_bookings'),
     Supabase.instance.client.rpc('customer_get_tractor_driver_contacts'),
    ]);
    final contacts=<String,Map<String,dynamic>>{};
    for(final item in List<Map<String,dynamic>>.from(results[1])){contacts[item['job_id'].toString()]=Map<String,dynamic>.from(item);}
    final bookingRows=List<Map<String,dynamic>>.from(results[0]);
    for(final row in bookingRows){row['driver_contact']=contacts[row['id'].toString()];}
    if(mounted)setState(()=>rows=bookingRows);
   }
  }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));}
  if(mounted)setState(()=>busy=false);
 }
 @override Widget build(BuildContext context)=>RefreshIndicator(onRefresh:load,child:ListView(padding:const EdgeInsets.all(16),children:[
  if(widget.adminPreview)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
   const ListTile(contentPadding:EdgeInsets.zero,leading:Icon(Icons.admin_panel_settings,color:brandGreen),title:Text('TAJIR director controls'),subtitle:Text('Review these bookings and edit the client’s linked tractor-service booking records.')),
   SizedBox(width:double.infinity,child:OutlinedButton.icon(onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>DirectorAccountRecordsPage(profileId:widget.customerProfileId!,roleCode:'customer',roleName:'Client'))),icon:const Icon(Icons.edit_note),label:const Text('Edit client booking records'))),
  ]))),
  const Text('Tractor booking history',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
  const Text('Once a driver is assigned, their registered contact becomes available here.',style:TextStyle(fontSize:12,color:Colors.black54)),
  if(busy)const LinearProgressIndicator(),
  if(!busy&&rows.isEmpty)const Text('No bookings yet.'),
  ...rows.map((r){
   final status=r['status'].toString();
   final statusText=status=='awaiting_director_assignment'?'The TAJIR is arranging a tractor':status.replaceAll('_',' ');
   final driver=r['driver_contact'] is Map?Map<String,dynamic>.from(r['driver_contact'] as Map):null;
   return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.agriculture,color:brandGreen),title:Text(r['service_type'].toString()+' • '+r['job_number'].toString()),subtitle:Text(r['service_location'].toString()+' • '+statusText),trailing:Text('KES '+r['total_charge'].toString())),
    if(driver!=null)...[
     const Divider(),
     ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.person_outline),title:Text((driver['driver_name']??'Assigned driver').toString()),subtitle:Text((driver['driver_phone']??'').toString()),trailing:driver['driver_profile_id']==null?const SizedBox.shrink():TajirCallButton(profileId:driver['driver_profile_id'].toString(),linkedPhone:driver['driver_phone']?.toString(),label:'Call driver')),
    ] else if(status!='awaiting_director_assignment')
     const Padding(padding:EdgeInsets.only(left:8),child:Text('Driver contact will appear here once the driver is assigned.',style:TextStyle(fontSize:12,color:Colors.black54))),
   ])));
  })
 ]));
}

class AccountRouter extends StatelessWidget {
  const AccountRouter({super.key});

  Future<Widget> _resolveAccount() async {
    final db = Supabase.instance.client;
    final user = db.auth.currentUser;
    if (user == null) return const AuthChoicePage();

    // Resolve assigned roles before customer status. A person may be both a
    // client and a service provider; their approved provider/staff workspace
    // must take precedence without deleting their customer history.
    final assigned = await db.from('user_role_assignments')
        .select('app_roles(code,name)')
        .eq('user_id', user.id)
        .eq('is_active', true);
    final roleCodes = <String>{};
    for (final item in assigned) {
      final role = item['app_roles'];
      if (role is Map && role['code'] != null) {
        roleCodes.add(role['code'].toString());
      }
    }

    // Resolve internal management access before external service-provider
    // workspaces. Multi-role staff must never be routed away from TAJIR or
    // management controls simply because they also hold a provider role.
    if (roleCodes.contains('director') ||
        roleCodes.contains('branch_manager') ||
        roleCodes.contains('accountant')) {
      return const HomeShell();
    }
    if (roleCodes.contains('worker')) return const WorkerWorkspacePage();

    const serviceRoles = {
      'tractor_owner': 'Tractor Owner',
      'driver': 'Driver',
      'mechanic': 'Mechanic',
      'auto_spares_owner': 'Auto-spares Owner',
    };
    for (final entry in serviceRoles.entries) {
      if (roleCodes.contains(entry.key)) {
        return RoleWorkspacePage(roleCode: entry.key, roleName: entry.value);
      }
    }
    if (roleCodes.contains('supplier')) return const TajirSupplierPortalPage();

    // Accounts without an operational role may continue to the client portal.
    // This also preserves the client side of a multi-role account.
    final status = await db.rpc('get_my_account_status');
    final rows = List<Map<String,dynamic>>.from(status ?? const []);
    if (rows.isNotEmpty && rows.first['is_customer'] == true) {
      return const CustomerPortalPage();
    }
    return const AccountAccessIssuePage();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Widget>(
    future: _resolveAccount(),
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      if (snapshot.hasError) return const AccountAccessIssuePage();
      return snapshot.data ?? const AccountAccessIssuePage();
    },
  );
}


class TajirSupplierPortalPage extends StatefulWidget {
  const TajirSupplierPortalPage({super.key});
  @override State<TajirSupplierPortalPage> createState() => _TajirSupplierPortalPageState();
}

class _TajirSupplierPortalPageState extends State<TajirSupplierPortalPage> {
  final db = Supabase.instance.client;
  final business = TextEditingController(), contact = TextEditingController();
  final phone = TextEditingController(), location = TextEditingController();
  final product = TextEditingController(), quantity = TextEditingController();
  final unit = TextEditingController(text: 'kg'), price = TextEditingController(), notes = TextEditingController();
  bool loading = true, saving = false;
  String error = '';
  Map<String,dynamic>? supplier;
  List<Map<String,dynamic>> offers = [], purchases = [], supplierPayments = [];

  @override void initState() { super.initState(); load(); }
  @override void dispose() {
    business.dispose(); contact.dispose(); phone.dispose(); location.dispose();
    product.dispose(); quantity.dispose(); unit.dispose(); price.dispose(); notes.dispose();
    super.dispose();
  }

  Future<void> load() async {
    if (mounted) setState(() { loading = true; error = ''; });
    try {
      final uid = db.auth.currentUser!.id;
      supplier = await db.from('suppliers').select('id,supplier_code,business_name,contact_name,phone,location,approval_status,is_active').eq('created_by', uid).maybeSingle();
      if (supplier != null) {
        business.text = (supplier!['business_name'] ?? '').toString();
        contact.text = (supplier!['contact_name'] ?? '').toString();
        phone.text = (supplier!['phone'] ?? '').toString();
        location.text = (supplier!['location'] ?? '').toString();
        final rows = await Future.wait<dynamic>([
          db.from('supplier_product_offers').select('id,product_name,quantity,unit,proposed_price_per_unit,notes,status,created_at').eq('supplier_id', supplier!['id']).order('created_at', ascending: false),
          db.from('purchases').select('id,purchase_number,purchase_date,status,invoice_total,payment_mode').eq('supplier_id', supplier!['id']).order('purchase_date', ascending: false),
          db.from('supplier_payments').select('id,purchase_id,amount,status,method,payment_date,transaction_reference').eq('supplier_id', supplier!['id']).order('payment_date', ascending: false),
        ]);
        offers = List<Map<String,dynamic>>.from(rows[0]);
        purchases = List<Map<String,dynamic>>.from(rows[1]);
        supplierPayments = List<Map<String,dynamic>>.from(rows[2]);
      } else {
        final p = await db.from('profiles').select('display_name,phone').eq('id', uid).maybeSingle();
        business.text = (p?['display_name'] ?? '').toString();
        contact.text = business.text;
        phone.text = (p?['phone'] ?? '').toString();
        offers = []; purchases = []; supplierPayments = [];
      }
    } catch (e) { error = friendlyError(e); }
    finally { if (mounted) setState(() => loading = false); }
  }

  Future<void> registerSupplier() async {
    if (saving) return;
    if (business.text.trim().length < 2 || contact.text.trim().length < 2 || phone.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter your business name, contact name and phone number.')));
      return;
    }
    setState(() => saving = true);
    try {
      await db.rpc('tajir_register_my_supplier', params: {
        'p_business_name': business.text.trim(), 'p_contact_name': contact.text.trim(),
        'p_phone': phone.text.trim(), 'p_location': location.text.trim().isEmpty ? null : location.text.trim(),
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Supplier application submitted for TAJIR review.')));
      await load();
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e)))); }
    finally { if (mounted) setState(() => saving = false); }
  }

  Future<void> submitOffer() async {
    if (supplier == null || saving) return;
    final qty = double.tryParse(quantity.text.trim()), amount = double.tryParse(price.text.trim());
    if (product.text.trim().length < 2 || qty == null || qty <= 0 || amount == null || amount < 0 || unit.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a product, positive quantity, unit and valid proposed price.')));
      return;
    }
    setState(() => saving = true);
    try {
      await db.from('supplier_product_offers').insert({
        'supplier_id': supplier!['id'], 'product_name': product.text.trim(), 'quantity': qty,
        'unit': unit.text.trim(), 'proposed_price_per_unit': amount,
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(), 'status': 'pending',
      });
      product.clear(); quantity.clear(); price.clear(); notes.clear();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Product offer sent to TAJIR for review.')));
      await load();
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e)))); }
    finally { if (mounted) setState(() => saving = false); }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('My TAJIR Supplier Account'), actions: [IconButton(onPressed: loading ? null : load, icon: const Icon(Icons.refresh))]),
    body: RefreshIndicator(onRefresh: load, child: ListView(padding: const EdgeInsets.all(16), children: [
      const TajirDirectorContacts(),
      const Text('SUPPLY PRODUCTS TO TAJIR', style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
      const SizedBox(height: 5),
      const Text('Submit agricultural products and proposed prices directly to TAJIR. This is not the customer marketplace and does not give you Buyer access.'),
      if (loading) const LinearProgressIndicator(),
      if (error.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(error, style: const TextStyle(color: Colors.red))),
      if (!loading && supplier == null) Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Register as a TAJIR supplier', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const Text('TAJIR reviews your supplier application before accepting product offers.'),
        TextField(controller: business, decoration: const InputDecoration(labelText: 'Business / supplier name *')),
        TextField(controller: contact, decoration: const InputDecoration(labelText: 'Contact person *')),
        TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone number *')),
        TextField(controller: location, decoration: const InputDecoration(labelText: 'Location / area')),
        const SizedBox(height: 12),
        SizedBox(width: double.infinity, child: FilledButton(onPressed: saving ? null : registerSupplier, child: Text(saving ? 'Submitting…' : 'Submit supplier application'))),
      ]))),
      if (supplier != null) ...[
        Card(child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.storefront)),
          title: Text((supplier!['business_name'] ?? 'Supplier').toString()),
          subtitle: Text('Supplier code: ' + (supplier!['supplier_code'] ?? 'Pending').toString() + ' • Status: ' + (supplier!['approval_status'] ?? 'pending').toString()),
          trailing: Icon(supplier!['approval_status'] == 'active' ? Icons.verified : Icons.hourglass_top, color: supplier!['approval_status'] == 'active' ? brandGreen : brandGold),
        )),
        if (supplier!['approval_status'] == 'active' && supplier!['is_active'] == true) ...[
          const SizedBox(height: 12),
          const Text('Offer products to TAJIR', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(children: [
            TextField(controller: product, decoration: const InputDecoration(labelText: 'Product name *')),
            Row(children: [
              Expanded(child: TextField(controller: quantity, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Quantity *'))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: unit, decoration: const InputDecoration(labelText: 'Unit (kg, bags, tonnes) *'))),
            ]),
            TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Proposed price per unit (KES) *')),
            TextField(controller: notes, maxLines: 2, decoration: const InputDecoration(labelText: 'Quality, grade or additional details')),
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: saving ? null : submitOffer, icon: const Icon(Icons.send), label: Text(saving ? 'Sending…' : 'Submit offer to TAJIR'))),
          ]))),
        ] else
          const Card(child: ListTile(leading: Icon(Icons.info_outline), title: Text('Awaiting TAJIR approval'), subtitle: Text('Your supplier application must be approved before you can submit product offers.'))),
        const SizedBox(height: 16),
        Text('My product offers (' + offers.length.toString() + ')', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        if (offers.isEmpty) const Text('No product offers submitted yet.'),
        ...offers.map((o) => Card(child: ListTile(
          leading: const Icon(Icons.inventory_2_outlined),
          title: Text((o['product_name'] ?? 'Product').toString()),
          subtitle: Text(o['quantity'].toString() + ' ' + o['unit'].toString() + ' • Proposed KES ' + o['proposed_price_per_unit'].toString() + ' per unit • ' + (o['status'] ?? 'pending').toString()),
        ))),
        const SizedBox(height: 18),
        Text('TAJIR purchase and payment history (' + purchases.length.toString() + ')', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        if (purchases.isEmpty) const Text('No purchases have been recorded against your supplier account yet.'),
        ...purchases.map((purchase) {
          final purchaseId = purchase['id'].toString();
          final related = supplierPayments.where((p) => (p['purchase_id'] ?? '').toString() == purchaseId).toList();
          final paid = related.where((p) => p['status'] == 'verified').fold<double>(0, (sum, p) => sum + (double.tryParse((p['amount'] ?? 0).toString()) ?? 0));
          final pending = related.where((p) => p['status'] == 'pending').fold<double>(0, (sum, p) => sum + (double.tryParse((p['amount'] ?? 0).toString()) ?? 0));
          final total = double.tryParse((purchase['invoice_total'] ?? 0).toString()) ?? 0;
          return Card(child: ListTile(
            leading: const Icon(Icons.receipt_long_outlined),
            title: Text((purchase['purchase_number'] ?? 'TAJIR purchase').toString()),
            subtitle: Text('Date: ' + (purchase['purchase_date'] ?? '').toString() + ' • Status: ' + (purchase['status'] ?? '').toString() + '\nInvoice KES ' + total.toStringAsFixed(2) + ' • Verified paid KES ' + paid.toStringAsFixed(2) + ' • Pending KES ' + pending.toStringAsFixed(2) + ' • Balance KES ' + (total - paid).clamp(0, double.infinity).toStringAsFixed(2)),
            isThreeLine: true,
          ));
        }),
      ],
    ])),
  );
}

class RoleWorkspacePage extends StatefulWidget {
  final String roleCode;
  final String roleName;
  final String? profileIdOverride;
  final bool adminPreview;
  const RoleWorkspacePage({super.key, required this.roleCode, required this.roleName,this.profileIdOverride,this.adminPreview=false});
  @override State<RoleWorkspacePage> createState() => _RoleWorkspacePageState();
}

class _RoleWorkspacePageState extends State<RoleWorkspacePage> {
  final db = Supabase.instance.client;
  bool loading = true, busy = false;
  String error = '';
  Map<String,dynamic>? profile;
  List<Map<String,dynamic>> primary = [], secondary = [], requests = [], landMeasurements = [];

  @override void initState() { super.initState(); load(); WidgetsBinding.instance.addPostFrameCallback((_) => promptForTajirUpdate(context)); }

  String get uid => widget.profileIdOverride ?? db.auth.currentUser!.id;
  String money(dynamic value) => 'KES ${(double.tryParse((value ?? 0).toString()) ?? 0).toStringAsFixed(2)}';

  Future<void> load() async {
    if (mounted) setState(() { loading = true; error = ''; });
    try {
      profile = null; primary = []; secondary = []; requests = [];
      switch (widget.roleCode) {
        case 'tractor_owner':
          profile = await db.from('tractor_owner_profiles')
            .select('id,full_name,company_name,phone,status,operating_mode')
            .eq('profile_id', uid).maybeSingle();
          if (profile != null) {
            final profilePrefs = await SharedPreferences.getInstance();
            await profilePrefs.setString('tajir_measurement_owner_profile_${uid}', profile!['id'].toString());
            final measurementRows = await db.from('tractor_land_measurements').select('id,measured_by_user_id,service_booking_id,measurement_type,area_acres,area_m2,distance_m,perimeter_m,point_count,max_accuracy_m,measured_at')
              .eq('owner_profile_id', profile!['id']).order('measured_at', ascending: false);
            landMeasurements = List<Map<String,dynamic>>.from(measurementRows);
            final ownerId = profile!['id'].toString();
            final assets = await db.from('tractor_owner_assets')
              .select('id,tractor_id,verification_status,verified_at,created_at')
              .eq('owner_id', ownerId).order('created_at', ascending: false);
            primary = List<Map<String,dynamic>>.from(assets);
          }
          final jobs = await db.from('tractor_repair_jobs').select()
            .eq('owner_user_id', uid).order('requested_at', ascending: false);
          secondary = List<Map<String,dynamic>>.from(jobs);
          break;
        case 'driver':
          await syncTajirOfflineDriverUpdates();
          final jobs = await db.from('tractor_service_jobs')
            .select('id,job_number,service_type,service_location,booked_for,status,total_charge,tractor_id,operator_id,farmer_name,farmer_phone')
            .eq('operator_id', uid).order('booked_for', ascending: false);
          primary = List<Map<String,dynamic>>.from(jobs);
          try {
            final assignedBookings = await db.from('tractor_owner_service_bookings')
              .select('id,owner_profile_id,assigned_driver_profile_id')
              .eq('assigned_driver_profile_id', uid).order('created_at', ascending: false);
            final prefs = await SharedPreferences.getInstance();
            await prefs.setStringList('tajir_driver_owner_assignments_${uid}',
              List<Map<String,dynamic>>.from(assignedBookings).map(jsonEncode).toList());
          } catch (_) {
            // Keep the last known owner assignment for offline measurement capture.
          }
          break;
        case 'mechanic':
          profile = await db.from('mechanic_profiles')
            .select('id,business_name,phone,location,services,status')
            .eq('profile_id', uid).maybeSingle();
          if (profile != null) {
            final mechanicId = profile!['id'].toString();
            final jobs = await db.from('tractor_repair_jobs').select()
              .eq('mechanic_id', mechanicId).order('requested_at', ascending: false);
            primary = List<Map<String,dynamic>>.from(jobs);
            final parts = await db.from('repair_part_requests').select()
              .eq('mechanic_id', mechanicId).order('requested_at', ascending: false);
            requests = List<Map<String,dynamic>>.from(parts);
          }
          break;
        case 'auto_spares_owner':
          profile = await db.from('auto_spares_profiles')
            .select('id,shop_name,phone,location,status')
            .eq('profile_id', uid).maybeSingle();
          if (profile != null) {
            final shopId = profile!['id'].toString();
            final stock = await db.from('auto_spares_inventory').select()
              .eq('shop_id', shopId).order('created_at', ascending: false);
            primary = List<Map<String,dynamic>>.from(stock);
            final parts = await db.from('repair_part_requests').select()
              .eq('shop_id', shopId).order('requested_at', ascending: false);
            requests = List<Map<String,dynamic>>.from(parts);
          }
          break;
      }
      await saveTajirOfflineData('workspace_${widget.roleCode}', {
        'profile': profile,
        'primary': primary,
        'secondary': secondary,
        'requests': requests,
        'land_measurements': landMeasurements,
        'saved_at': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (e) {
      final cached = await readTajirOfflineData('workspace_${widget.roleCode}');
      if (cached != null) {
        profile = cached['profile'] is Map ? Map<String,dynamic>.from(cached['profile'] as Map) : null;
        primary = List<Map<String,dynamic>>.from(cached['primary'] as List? ?? const []);
        secondary = List<Map<String,dynamic>>.from(cached['secondary'] as List? ?? const []);
        requests = List<Map<String,dynamic>>.from(cached['requests'] as List? ?? const []);
        landMeasurements = List<Map<String,dynamic>>.from(cached['land_measurements'] as List? ?? const []);
        error = 'Offline mode: showing saved records. New changes will sync when connection returns.';
      } else {
        error = 'Could not load your workspace: ${friendlyError(e)}';
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> updatePartRequest(Map<String,dynamic> row, String nextStatus) async {
    if (busy || widget.adminPreview) return;
    setState(() => busy = true);
    try {
      await db.from('repair_part_requests').update({'status': nextStatus}).eq('id', row['id']);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Parts request updated to ${nextStatus.replaceAll('_',' ')}.')));
      await load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget sectionTitle(String title, int count) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Row(children: [
      Expanded(child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
      Chip(label: Text('$count')),
    ]),
  );

  Widget recordCard(String title, String subtitle, {String? trailing, Widget? actions}) =>
    Card(child: Padding(padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(children: [
        ListTile(title: Text(title), subtitle: Text(subtitle), trailing: trailing == null ? null : Text(trailing)),
        if (actions != null) Padding(padding: const EdgeInsets.fromLTRB(12,0,12,10),
          child: Align(alignment: Alignment.centerRight, child: actions)),
      ])));

  // Director edits are performed from the selected account's actual dashboard.
  // The database RPC re-checks director authority and account ownership for every save.
  Future<void> directorEditRecord(String table, Map<String,dynamic> row) async {
    if (!widget.adminPreview || widget.profileIdOverride == null || busy) return;
    const editable = <String, List<String>>{
      'tractor_owner_assets':['verification_status'],
      'tractor_repair_jobs':['issue_description','location','status','estimated_cost_kes','final_cost_kes'],
      'tractor_service_jobs':['farmer_name','farmer_phone','service_type','service_location','area_acres','booked_for','hours_worked','rate','total_charge','status','notes','county','region','village'],
      'repair_part_requests':['quantity','agreed_unit_price_kes','status'],
      'auto_spares_inventory':['part_name','part_reference','description','quantity','unit','price_kes','status'],
    };
    final keys = editable[table] ?? const <String>[];
    if (keys.isEmpty || row['id'] == null) return;
    final controllers = <String,TextEditingController>{};
    final switches = <String,bool>{};
    for (final key in keys) {
      final value = row[key];
      if (value is bool) switches[key] = value;
      else controllers[key] = TextEditingController(text: value?.toString() ?? '');
    }
    try {
      final patch = await showDialog<Map<String,dynamic>>(context:context,builder:(dialogContext)=>
        StatefulBuilder(builder:(dialogContext,refresh)=>AlertDialog(
          title:Text('Edit '+(row['job_number'] ?? row['part_name'] ?? row['tractor_id'] ?? 'dashboard record').toString()),
          content:ConstrainedBox(constraints:const BoxConstraints(maxWidth:520,maxHeight:520),
            child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
              ...keys.map((key)=>switches.containsKey(key)
                ?SwitchListTile(contentPadding:EdgeInsets.zero,title:Text(key.replaceAll('_',' ')),value:switches[key]!,onChanged:(value)=>refresh(()=>switches[key]=value))
                :Padding(padding:const EdgeInsets.only(bottom:8),child:TextField(controller:controllers[key],minLines:1,maxLines:3,decoration:InputDecoration(labelText:key.replaceAll('_',' '),border:const OutlineInputBorder())))),
              const Text('Changes are saved to the TAJIR audit log.',style:TextStyle(fontSize:12))
            ]))),
          actions:[
            TextButton(onPressed:()=>Navigator.pop(dialogContext),child:const Text('Cancel')),
            FilledButton(onPressed:(){
              final result=<String,dynamic>{};
              for(final key in keys){
                if(switches.containsKey(key)){result[key]=switches[key];continue;}
                final raw=controllers[key]!.text.trim();
                if(raw.isEmpty){result[key]=null;continue;}
                if(key.contains('amount')||key.contains('price')||key.contains('quantity')||key.contains('cost')||key.contains('acres')||key.contains('hours')||key.contains('rate')||key=='total_charge'){
                  final number=double.tryParse(raw);
                  if(number==null){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Enter a valid number for '+key)));return;}
                  result[key]=number;
                }else{result[key]=raw;}
              }
              Navigator.pop(dialogContext,result);
            },child:const Text('Save changes'))
          ]
        )));
      if(patch==null||patch.isEmpty)return;
      setState(()=>busy=true);
      await db.rpc('tajir_director_update_account_record',params:{
        'p_table':table,'p_record_id':row['id'],'p_profile_id':widget.profileIdOverride,'p_patch':patch
      });
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Dashboard record updated and audit log saved.')));
      await load();
    }catch(error){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(error))));
    }finally{
      for(final controller in controllers.values){controller.dispose();}
      if(mounted)setState(()=>busy=false);
    }
  }

  Widget directorRecordAction(String table, Map<String,dynamic> row) =>
    widget.adminPreview ? IconButton(tooltip:'Edit this dashboard record',icon:const Icon(Icons.edit_outlined),
      onPressed:busy?null:()=>directorEditRecord(table,row)) : const SizedBox.shrink();

  Future<void> updateDriverJob(Map<String,dynamic> row, String nextStatus) async {
    if(widget.adminPreview)return;
    double? hoursWorked;
    if (nextStatus == 'completed') {
      final hours = TextEditingController();
      try {
        final entered = await showDialog<String>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Complete tractor job'),
            content: TextField(
              controller: hours,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Actual hours worked'),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, hours.text.trim()), child: const Text('Confirm completion')),
            ],
          ),
        );
        if (entered == null) return;
        hoursWorked = double.tryParse(entered);
        if (hoursWorked == null || hoursWorked! <= 0 || hoursWorked! > 720) {
          throw const FormatException('Enter actual hours greater than zero and no more than 720.');
        }
      } finally {
        hours.dispose();
      }
    }
    if (busy) return;
    setState(() => busy = true);
    try {
      await db.rpc('update_my_assigned_tractor_job', params: {
        'p_job_id': row['id'],
        'p_status': nextStatus,
        'p_hours_worked': hoursWorked,
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Tractor job marked ' + nextStatus.replaceAll('_',' ') + '.')),
      );
      await load();
    } catch (e) {
      final raw = e.toString().toLowerCase();
      if (raw.contains('socketexception') || raw.contains('failed host lookup') ||
          raw.contains('network is unreachable') || raw.contains('connection refused') ||
          raw.contains('timed out')) {
        try {
          await queueTajirDriverJobUpdate(
            jobId: row['id'].toString(),
            status: nextStatus,
            hoursWorked: hoursWorked,
          );
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Saved on this phone. This job update is waiting to sync when internet returns.')),
          );
        } catch (queueError) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(queueError))));
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> addSparePart() async {
    if(widget.adminPreview)return;
    if (profile == null || profile!['status'] != 'approved') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Your spare-parts shop must be approved before adding stock.')));
      return;
    }
    final name = TextEditingController();
    final reference = TextEditingController();
    final description = TextEditingController();
    final quantity = TextEditingController();
    final unit = TextEditingController(text: 'pieces');
    final price = TextEditingController();
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Add spare part to inventory'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Part name')),
            TextField(controller: reference, decoration: const InputDecoration(labelText: 'Part reference / SKU')),
            TextField(controller: description, decoration: const InputDecoration(labelText: 'Description')),
            TextField(controller: quantity, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Quantity')),
            TextField(controller: unit, decoration: const InputDecoration(labelText: 'Unit (pieces, litres, etc.)')),
            TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Selling price (KES)')),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Save stock')),
          ],
        ),
      );
      if (confirmed != true) return;
      final qty = double.tryParse(quantity.text.trim());
      final amount = double.tryParse(price.text.trim());
      if (name.text.trim().length < 2 || qty == null || qty < 0 || amount == null || amount < 0 || unit.text.trim().isEmpty) {
        throw const FormatException('Enter a part name, valid quantity, unit and non-negative selling price.');
      }
      setState(() => busy = true);
      await db.from('auto_spares_inventory').insert({
        'shop_id': profile!['id'],
        'part_name': name.text.trim(),
        'part_reference': reference.text.trim().isEmpty ? null : reference.text.trim(),
        'description': description.text.trim().isEmpty ? null : description.text.trim(),
        'quantity': qty,
        'unit': unit.text.trim(),
        'price_kes': amount,
        'status': qty > 0 ? 'active' : 'out_of_stock',
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Spare part added to inventory.')));
      await load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      name.dispose(); reference.dispose(); description.dispose(); quantity.dispose(); unit.dispose(); price.dispose();
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> updateMechanicJobStatus(Map<String,dynamic> row, String nextStatus) async {
    if (busy || widget.adminPreview) return;
    setState(() => busy = true);
    try {
      await db.rpc('update_my_mechanic_job_status', params: {
        'p_job_id': row['id'],
        'p_status': nextStatus,
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Repair job status updated to ' + nextStatus.replaceAll('_',' ') + '.')),
      );
      await load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(e))),
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget partRequestCard(Map<String,dynamic> row) {
    final status = (row['status'] ?? 'requested').toString();
    final buttons = <Widget>[];
    if (!widget.adminPreview && widget.roleCode == 'auto_spares_owner' && status == 'requested') {
      buttons.add(TextButton(onPressed: busy ? null : () => updatePartRequest(row,'accepted'), child: const Text('Accept')));
      buttons.add(TextButton(onPressed: busy ? null : () => updatePartRequest(row,'declined'), child: const Text('Decline')));
    }
    if (!widget.adminPreview && widget.roleCode == 'auto_spares_owner' && status == 'accepted') {
      buttons.add(FilledButton(onPressed: busy ? null : () => updatePartRequest(row,'supplied'), child: const Text('Mark supplied')));
    }
    if (!widget.adminPreview && widget.roleCode == 'mechanic' && status == 'requested') {
      buttons.add(TextButton(onPressed: busy ? null : () => updatePartRequest(row,'cancelled'), child: const Text('Cancel request')));
    }
    if (!widget.adminPreview && widget.roleCode == 'mechanic' && status == 'supplied') {
      buttons.add(FilledButton(onPressed: busy ? null : () => updatePartRequest(row,'installed'), child: const Text('Mark installed')));
    }
    return recordCard(
      'Parts request • ${row['quantity'] ?? ''} units',
      'Status: $status • Unit price: ${money(row['agreed_unit_price_kes'])}',
      trailing: row['requested_at']?.toString().split('T').first,
      actions: buttons.isEmpty ? null : Wrap(spacing: 8, children: buttons),
    );
  }

  Future<void> openMySellerDashboard() async {
    if (busy || widget.adminPreview) return;
    setState(() => busy = true);
    try {
      await db.rpc('ensure_my_marketplace_seller_account');
      final customer = await db.from('customers')
        .select('id,profile_id,full_name,phone,email,active,marketplace_can_buy,marketplace_can_sell')
        .eq('profile_id', uid).eq('active', true).maybeSingle();
      if (customer == null || customer['marketplace_can_sell'] != true) {
        throw const FormatException('Seller access could not be enabled. Please contact TAJIR support.');
      }
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) =>
        CustomerMarketPage(customer: Map<String,dynamic>.from(customer), mode: 'sell')));
      if (mounted) await load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(e))),
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  List<Widget> workspaceContent() {
    final out = <Widget>[];
    if (profile != null) {
      final name = profile!['company_name'] ?? profile!['business_name'] ?? profile!['shop_name'] ?? profile!['full_name'] ?? widget.roleName;
      out.add(Card(child: ListTile(
        leading: const CircleAvatar(child: Icon(Icons.verified_user_outlined)),
        title: Text(name.toString()),
        subtitle: Text('${profile!['status'] ?? 'Profile'} • ${profile!['phone'] ?? ''}'),
      )));
    }
    final String heroTitle;
    final String heroSubtitle;
    final String heroImage;
    final IconData heroIcon;
    if (!widget.adminPreview) {
      out.add(TajirImageTile(
        title: 'SELL PRODUCTS',
        subtitle: 'Open your seller dashboard, list products, manage offers and respond to orders',
        imageUrl: TajirPictures.sell,
        icon: Icons.storefront,
        large: true,
        onTap: busy ? () {} : openMySellerDashboard,
      ));
      out.add(const SizedBox(height: 10));
    }
    switch (widget.roleCode) {
      case 'driver':
        heroTitle = 'YOUR DRIVER DASHBOARD';
        heroSubtitle = 'Your daily tractor jobs, farm visits and customer service in one place.';
        heroImage = TajirPictures.driver;
        heroIcon = Icons.local_shipping;
        break;
      case 'tractor_owner':
        heroTitle = 'YOUR TRACTOR BUSINESS';
        heroSubtitle = 'Manage your fleet, bookings, drivers, farm measurements and earnings.';
        heroImage = TajirPictures.fleet;
        heroIcon = Icons.agriculture;
        break;
      case 'mechanic':
        heroTitle = 'MECHANIC WORKSHOP';
        heroSubtitle = 'Manage repair assignments, service progress and spare-parts requests.';
        heroImage = TajirPictures.mechanic;
        heroIcon = Icons.handyman;
        break;
      case 'auto_spares_owner':
        heroTitle = 'AUTO-SPARES SHOP';
        heroSubtitle = 'Manage your spare-parts catalogue, stock and incoming customer requests.';
        heroImage = TajirPictures.spares;
        heroIcon = Icons.settings;
        break;
      default:
        heroTitle = widget.roleName.toUpperCase();
        heroSubtitle = 'Your TAJIR workspace.';
        heroImage = TajirPictures.branch;
        heroIcon = Icons.dashboard;
    }
    out.add(Container(
      height: 174,
      margin: const EdgeInsets.only(bottom: 14),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        color: const Color(0xFF0E5630),
        boxShadow: [BoxShadow(color: brandGreen.withOpacity(.18), blurRadius: 14, offset: const Offset(0, 6))],
      ),
      child: Stack(fit: StackFit.expand, children: [
        Image.network(heroImage, fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(color: const Color(0xFF0E5630), child: Icon(heroIcon, size: 76, color: Colors.white70))),
        Container(decoration: BoxDecoration(gradient: LinearGradient(
          begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: [Colors.black.withOpacity(.12), Colors.black.withOpacity(.82)],
        ))),
        Positioned(left: 18, right: 18, bottom: 16, child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min,
          children: [
            const Text('TAJIR AFRIQON', style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
            const SizedBox(height: 5),
            Text(heroTitle, style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(heroSubtitle, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.25)),
          ],
        )),
      ]),
    ));
    if (widget.roleCode == 'driver') {
      out.add(TajirImageTile(
        title: 'LAND MEASUREMENT',
        subtitle: 'Measure the farm before starting assigned work',
        imageUrl: TajirPictures.branch, icon: Icons.square_foot, large: true,
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('TAJIR Land Measure')),
          body: const TajirLandMeasurePage(),
        ))),
      ));
    } else if (widget.roleCode == 'tractor_owner') {
      out.add(TajirImageTile(
        title: 'TRACTOR FLEET & BOOKINGS',
        subtitle: 'Manage tractors, operators and service bookings',
        imageUrl: TajirPictures.tractor, icon: Icons.agriculture, large: true,
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) =>
          TractorOwnerServiceFleetPage(profileIdOverride: widget.profileIdOverride, adminPreview: widget.adminPreview))),
      ));
      out.add(const SizedBox(height: 10));
      out.add(TajirImageTile(
        title: 'MEASURE FARM LAND',
        subtitle: 'Record GPS farm boundaries and area',
        imageUrl: TajirPictures.branch, icon: Icons.square_foot,
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('TAJIR Land Measure')),
          body: const TajirLandMeasurePage(),
        ))),
      ));
    } else if (widget.roleCode == 'mechanic') {
      out.add(TajirImageTile(
        title: 'REPAIR JOBS',
        subtitle: 'Refresh assigned repairs and update job progress below',
        imageUrl: TajirPictures.mechanic, icon: Icons.handyman, large: true,
        onTap: load,
      ));
    } else if (widget.roleCode == 'auto_spares_owner') {
      out.add(TajirImageTile(
        title: 'ADD SPARE PARTS',
        subtitle: 'List parts and update your shop inventory',
        imageUrl: TajirPictures.spares, icon: Icons.settings, large: true,
        onTap: widget.adminPreview || profile == null || profile!['status'] != 'approved' ? load : addSparePart,
      ));
    }
    switch (widget.roleCode) {
      case 'tractor_owner':
        out.add(Padding(padding:const EdgeInsets.only(bottom:10),child:Align(alignment:Alignment.centerLeft,child:FilledButton.icon(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>Scaffold(appBar:AppBar(title:Text('TAJIR Land Measure')),body:TajirLandMeasurePage()))),icon:const Icon(Icons.square_foot),label:const Text('Measure farm land')))));
        if(!widget.adminPreview)out.add(Padding(padding: const EdgeInsets.only(bottom: 10), child: Align(alignment: Alignment.centerLeft, child: FilledButton.icon(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TajirSupplierPortalPage())),
          icon: const Icon(Icons.storefront_outlined),
          label: const Text('Open my TAJIR Supplier account'),
        ))));
        if(!widget.adminPreview)out.add(Padding(padding: const EdgeInsets.only(bottom: 10), child: Align(alignment: Alignment.centerLeft, child: FilledButton.icon(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TractorOwnerServiceFleetPage())),
          icon: const Icon(Icons.agriculture),
          label: const Text('Manage My Tractor Services'),
        ))));
        out.add(Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('TRACTOR OWNER WORKSPACE', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 1)),
              const SizedBox(height: 8),
              const Text('Manage your equipment, service bookings and repairs from one place.'),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                ActionChip(avatar: const Icon(Icons.agriculture), label: const Text('My tractor services'), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TractorOwnerServiceFleetPage(profileIdOverride:widget.profileIdOverride,adminPreview:widget.adminPreview)))),
                ActionChip(
                  avatar: const Icon(Icons.square_foot),
                  label: const Text('Measure land'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => Scaffold(
                        appBar: AppBar(title: const Text('TAJIR Land Measure')),
                        body: const TajirLandMeasurePage(),
                      ),
                    ),
                  ),
                ),
                ActionChip(
                  avatar: const Icon(Icons.build_circle_outlined),
                  label: const Text('Repairs & parts'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => Scaffold(
                        appBar: AppBar(title: const Text('Repair and spare-parts marketplace')),
                        body: const SafeArea(child: RepairMarketplacePage()),
                      ),
                    ),
                  ),
                ),
              ]),
            ]),
          ),
        ));
        out.add(sectionTitle('My tractors', primary.length));
        out.add(sectionTitle('Land measurements • owner and assigned drivers', landMeasurements.length));
        if (landMeasurements.isEmpty) out.add(const Text('No land measurements have been saved for this tractor account yet.'));
        for (final m in landMeasurements) {
          final isArea = (m['measurement_type'] ?? 'area') == 'area';
          final amount = isArea ? '${(m['area_acres'] as num? ?? 0).toStringAsFixed(3)} acres • ${((m['area_m2'] as num? ?? 0)).toStringAsFixed(1)} m²' : '${((m['distance_m'] as num? ?? 0)).toStringAsFixed(1)} metres';
          final when = DateTime.tryParse((m['measured_at'] ?? '').toString())?.toLocal().toString().split('.').first ?? 'Date unavailable';
          out.add(recordCard(isArea ? 'Farm area measurement' : 'Route distance measurement', '$amount • ${m['point_count'] ?? 0} GPS points • $when', trailing: 'By ${m['measured_by_user_id'] == uid ? 'Owner' : 'Driver'}'));
        }
        out.add(Align(alignment: Alignment.centerLeft, child: FilledButton.icon(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(
            appBar: AppBar(title: const Text('Repair and spare-parts marketplace')),
            body: const SafeArea(child: RepairMarketplacePage()),
          ))),
          icon: const Icon(Icons.build_circle_outlined),
          label: const Text('Find a mechanic or spare parts'),
        )));
        if (primary.isEmpty) out.add(const Text('No tractor ownership records are linked to this account yet.'));
        for (final r in primary) {
          out.add(recordCard('Tractor asset • ${r['tractor_id']}', 'Verification: ${r['verification_status'] ?? 'pending'}', actions:directorRecordAction('tractor_owner_assets',r)));
        }
        out.add(sectionTitle('Repair requests and history', secondary.length));
        if (secondary.isEmpty) out.add(const Text('No repair jobs have been submitted.'));
        for (final r in secondary) {
          out.add(recordCard('${r['job_number'] ?? 'Repair job'}', '${r['issue_description'] ?? ''} • ${r['status'] ?? ''}', trailing: money(r['final_cost_kes'] ?? r['estimated_cost_kes']), actions:directorRecordAction('tractor_repair_jobs',r)));
        }
        break;
      case 'driver':
        out.add(Padding(padding:const EdgeInsets.only(bottom:10),child:Align(alignment:Alignment.centerLeft,child:FilledButton.icon(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>Scaffold(appBar:AppBar(title:Text('TAJIR Land Measure')),body:TajirLandMeasurePage()))),icon:const Icon(Icons.square_foot),label:const Text('Measure farm land')))));
        out.add(Card(child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('DRIVER WORKSPACE', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 1)),
            const SizedBox(height: 8),
            const Text('Your daily steps: open an assigned job, contact the client, start work, then mark it complete.'),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: const Text('TAJIR Land Measure')), body: const TajirLandMeasurePage()))),
              icon: const Icon(Icons.square_foot), label: const Text('Measure farm land'),
            ),
          ]),
        )));
        if (!widget.adminPreview) out.add(Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Align(alignment: Alignment.centerLeft, child: FilledButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TajirSupplierPortalPage())),
            icon: const Icon(Icons.storefront_outlined),
            label: const Text('My TAJIR Supplier account'),
          )),
        ));
        out.add(sectionTitle('Assigned jobs • Start / Complete', primary.length));
        if (primary.isEmpty) out.add(const Text('No jobs are currently assigned to you.'));
        for (final r in primary) {
          final jobStatus = (r['status'] ?? '').toString();
          final jobActions = <Widget>[];
          if (!widget.adminPreview && jobStatus == 'confirmed') {
            jobActions.add(FilledButton(onPressed: busy ? null : () => updateDriverJob(r, 'in_progress'), child: const Text('Start job')));
          } else if (!widget.adminPreview && jobStatus == 'in_progress') {
            jobActions.add(FilledButton(onPressed: busy ? null : () => updateDriverJob(r, 'completed'), child: const Text('Complete job')));
          }
          final clientPhone = (r['farmer_phone'] ?? '').toString().trim();
          if (clientPhone.isNotEmpty) {
            jobActions.add(OutlinedButton.icon(
              onPressed: busy ? null : () async {
                try { await callTajirPhone(clientPhone); }
                catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e)))); }
              },
              icon: const Icon(Icons.call), label: const Text('Call client'),
            ));
          }
          out.add(recordCard('${r['job_number'] ?? 'Job'} • ${r['service_type'] ?? ''}',
            '${r['farmer_name'] ?? 'Client'} • ${r['service_location'] ?? ''} • ${r['booked_for'] ?? ''} • ' + jobStatus,
            trailing: money(r['total_charge']),
            actions: widget.adminPreview ? directorRecordAction('tractor_service_jobs',r) : (jobActions.isEmpty ? null : Wrap(spacing: 8, children: jobActions))));
        }
        break;
      case 'mechanic':
        out.add(sectionTitle('Assigned repair jobs', primary.length));
        if (primary.isEmpty) out.add(const Text('No repair jobs are currently assigned to you.'));
        for (final r in primary) {
          final jobStatus = (r['status'] ?? '').toString();
          final jobActions = <Widget>[];
          if (!widget.adminPreview && jobStatus == 'requested') {
            jobActions.add(FilledButton(onPressed: busy ? null : () => updateMechanicJobStatus(r, 'accepted'), child: const Text('Accept job')));
          } else if (!widget.adminPreview && jobStatus == 'accepted') {
            jobActions.add(FilledButton(onPressed: busy ? null : () => updateMechanicJobStatus(r, 'in_progress'), child: const Text('Start work')));
          } else if (!widget.adminPreview && jobStatus == 'in_progress') {
            jobActions.add(OutlinedButton(onPressed: busy ? null : () => updateMechanicJobStatus(r, 'waiting_parts'), child: const Text('Waiting for parts')));
            jobActions.add(FilledButton(onPressed: busy ? null : () => updateMechanicJobStatus(r, 'completed'), child: const Text('Complete job')));
          } else if (!widget.adminPreview && jobStatus == 'waiting_parts') {
            jobActions.add(FilledButton(onPressed: busy ? null : () => updateMechanicJobStatus(r, 'in_progress'), child: const Text('Resume work')));
          }
          out.add(recordCard('${r['job_number'] ?? 'Repair job'}',
            '${r['issue_description'] ?? ''} • ${r['location'] ?? ''} • ' + jobStatus,
            trailing: money(r['estimated_cost_kes'] ?? r['final_cost_kes']),
            actions: widget.adminPreview ? directorRecordAction('tractor_repair_jobs',r) : (jobActions.isEmpty ? null : Wrap(spacing: 8, children: jobActions))));
        }
        out.add(sectionTitle('Parts requests', requests.length));
        if (requests.isEmpty) out.add(const Text('No parts requests yet.'));
        out.addAll(requests.map((r)=>widget.adminPreview ? recordCard('Parts request • ${r['quantity'] ?? ''} units','Status: ${r['status'] ?? 'requested'} • Unit price: ${money(r['agreed_unit_price_kes'])}',actions:directorRecordAction('repair_part_requests',r)) : partRequestCard(r)));
        break;
      case 'auto_spares_owner':
        out.add(sectionTitle('Spare-parts inventory', primary.length));
        if(!widget.adminPreview)out.add(Align(alignment: Alignment.centerLeft, child: FilledButton.icon(
          onPressed: busy || profile == null || profile!['status'] != 'approved' ? null : addSparePart,
          icon: const Icon(Icons.add_box_outlined),
          label: const Text('Add spare part'),
        )));
        if (primary.isEmpty) out.add(const Text('No spare parts have been added to your shop yet.'));
        for (final r in primary) {
          out.add(recordCard('${r['part_name'] ?? 'Spare part'}',
            'Ref: ${r['part_reference'] ?? '-'} • Stock: ${r['quantity'] ?? 0} ${r['unit'] ?? ''} • ${r['status'] ?? ''}',
            trailing: money(r['price_kes']), actions:directorRecordAction('auto_spares_inventory',r)));
        }
        out.add(sectionTitle('Incoming parts requests', requests.length));
        if (requests.isEmpty) out.add(const Text('No incoming repair-parts requests.'));
        out.addAll(requests.map(partRequestCard));
        break;
    }
    return out;
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.roleName + (widget.adminPreview ? ' • TAJIR view' : '')), actions: [
      if(widget.adminPreview)IconButton(tooltip:'Edit linked records',onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>DirectorAccountRecordsPage(profileId:widget.profileIdOverride!,roleCode:widget.roleCode,roleName:widget.roleName))),icon:const Icon(Icons.edit_note)),
      TextButton.icon(onPressed: () => promptForTajirUpdate(context, showCurrent: true), icon: const Icon(Icons.system_update), label: const Text('Update')),
      if(!widget.adminPreview)IconButton(tooltip: 'Account security', onPressed: () => Navigator.push(context,
        MaterialPageRoute(builder: (_) => const AccountSecurityPage())), icon: const Icon(Icons.shield_outlined)),
      IconButton(tooltip: 'Refresh', onPressed: loading ? null : load, icon: const Icon(Icons.refresh)),
      if(!widget.adminPreview)IconButton(tooltip: 'Sign out', onPressed: () => db.auth.signOut(), icon: const Icon(Icons.logout)),
    ]),
    body: RefreshIndicator(onRefresh: load, child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(18),
      children: [
        const TajirDirectorContacts(),
       if(widget.adminPreview)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
         const ListTile(contentPadding:EdgeInsets.zero,leading:Icon(Icons.admin_panel_settings,color:brandGreen),title:Text('TAJIR director controls'),subtitle:Text('Edit this service-provider account’s linked records without signing in as the account holder.')),
         SizedBox(width:double.infinity,child:OutlinedButton.icon(onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>DirectorAccountRecordsPage(profileId:widget.profileIdOverride!,roleCode:widget.roleCode,roleName:widget.roleName))),icon:const Icon(Icons.edit_note),label:const Text('Edit dashboard records'))),
       ]))),
       Text('${widget.roleName} workspace', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
        Text(widget.adminPreview ? 'Records linked to the selected account.' : 'Your records are limited by your signed-in account permissions.'),
        if (loading) const LinearProgressIndicator(),
        if (error.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(error, style: const TextStyle(color: Colors.red))),
        if (!loading && error.isEmpty) ...workspaceContent(),
        if (!loading && error.isNotEmpty) OutlinedButton.icon(onPressed: load, icon: const Icon(Icons.refresh), label: const Text('Try again')),
      ],
    )),
  );
}

class TractorOwnerServiceFleetPage extends StatefulWidget {
  final String? profileIdOverride;
  final bool adminPreview;
  const TractorOwnerServiceFleetPage({super.key,this.profileIdOverride,this.adminPreview=false});
  @override State<TractorOwnerServiceFleetPage> createState() => _TractorOwnerServiceFleetPageState();
}

class _TractorOwnerServiceFleetPageState extends State<TractorOwnerServiceFleetPage> {
  final db = Supabase.instance.client;
  bool loading = true, saving = false;
  String error = '';
  Map<String,dynamic>? owner;
  List<Map<String,dynamic>> tractors = [], bookings = [];
  String get uid => widget.profileIdOverride ?? db.auth.currentUser!.id;

  @override void initState() { super.initState(); load(); }

  Future<void> load() async {
    if (mounted) setState(() { loading = true; error = ''; });
    try {
      owner = await db.from('tractor_owner_profiles')
        .select('id,full_name,phone,status')
        .eq('profile_id', uid).maybeSingle();
      if (owner == null) throw const FormatException('Your tractor-owner profile is not linked to this login. Please complete tractor-owner registration.');
      final rows = await db.from('tractor_owner_service_fleet').select()
        .eq('owner_profile_id', owner!['id']).order('created_at', ascending: false);
      tractors = List<Map<String,dynamic>>.from(rows);
      final bookingRows = await db.from('tractor_owner_service_bookings')
        .select('id,job_number,service_type,service_location,county,region,village,quantity,pricing_unit,total_charge,booked_for,status,customer_name,customer_phone,assigned_driver_profile_id')
        .eq('owner_profile_id', owner!['id']).order('created_at', ascending: false);
      bookings = List<Map<String,dynamic>>.from(bookingRows);
    } catch (e) {
      error = friendlyError(e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> openTradingAccount() async {
    if (saving || widget.adminPreview) return;
    setState(() => saving = true);
    try {
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const TajirSupplierPortalPage()));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not link your TAJIR trading account: ${friendlyError(e)}')),
      );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> takeBookingAsDriver(Map<String,dynamic> booking) async {
    if(widget.adminPreview)return;
    try {
      await db.rpc('tractor_owner_take_booking_as_driver', params: {
        'p_booking_id': booking['id'],
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('You are now assigned as the driver for this job.')),
      );
      await load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(e))),
      );
    }
  }

  Future<void> addTractor() async {
    if(widget.adminPreview)return;
    final name = TextEditingController();
    final model = TextEditingController();
    final county = TextEditingController();
    final region = TextEditingController();
    final village = TextEditingController();
    final notes = TextEditingController();
    String ownership = 'owned';
    final selectedServices = <String>{'ploughing'};
    const serviceOptions = <String>['ploughing','harrowing','tilling','spraying','transport'];
    try {
      final ok = await showDialog<bool>(context: context, builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Add tractor to my fleet'),
          content: SizedBox(width: 440, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Tractor name or fleet label *')),
            TextField(controller: model, decoration: const InputDecoration(labelText: 'Make / model (optional)')),
            DropdownButtonFormField<String>(value: ownership, decoration: const InputDecoration(labelText: 'Ownership'),
              items: const [DropdownMenuItem(value:'owned',child:Text('Owned')),DropdownMenuItem(value:'borrowed',child:Text('Borrowed')),DropdownMenuItem(value:'leased',child:Text('Leased'))],
              onChanged: (v) => setDialogState(() => ownership = v ?? 'owned')),
            const SizedBox(height: 8),
            Align(alignment: Alignment.centerLeft, child: Text('Services offered', style: Theme.of(context).textTheme.titleSmall)),
            ...serviceOptions.map((s) => CheckboxListTile(dense:true,contentPadding:EdgeInsets.zero,title:Text(s[0].toUpperCase()+s.substring(1)),value:selectedServices.contains(s),onChanged:(v)=>setDialogState((){if(v==true){selectedServices.add(s);}else{selectedServices.remove(s);}}))),
            TextField(controller: county, decoration: const InputDecoration(labelText: 'Operating county')),
            TextField(controller: region, decoration: const InputDecoration(labelText: 'Region / sub-county')),
            TextField(controller: village, decoration: const InputDecoration(labelText: 'Village / area')),
            TextField(controller: notes, maxLines:2, decoration: const InputDecoration(labelText: 'Notes (optional)')),
          ]))),
          actions: [
            TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
            FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Save tractor')),
          ],
        ),
      ));
      if (ok != true) return;
      if (name.text.trim().isEmpty) throw const FormatException('Enter a tractor name or fleet label.');
      if (selectedServices.isEmpty) throw const FormatException('Choose at least one service.');
      if (owner == null) await load();
      await db.from('tractor_owner_service_fleet').insert({
        'owner_profile_id': owner!['id'],
        'tractor_name': name.text.trim(),
        'make_model': model.text.trim().isEmpty ? null : model.text.trim(),
        'ownership_type': ownership,
        'operating_county': county.text.trim().isEmpty ? null : county.text.trim(),
        'operating_region': region.text.trim().isEmpty ? null : region.text.trim(),
        'operating_village': village.text.trim().isEmpty ? null : village.text.trim(),
        'services': selectedServices.toList(),
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Tractor added to your independent service fleet.')));
      await load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));
    } finally {
      name.dispose(); model.dispose(); county.dispose(); region.dispose(); village.dispose(); notes.dispose();
    }
  }

  Future<void> editOperatingArea(Map<String,dynamic> row) async {
    if(widget.adminPreview)return;
    final county=TextEditingController(text:(row['operating_county']??'').toString());
    final region=TextEditingController(text:(row['operating_region']??'').toString());
    final village=TextEditingController(text:(row['operating_village']??'').toString());
    try {
      final ok=await showDialog<bool>(context:context,builder:(dialogContext)=>AlertDialog(
        title:const Text('Update operating area'),
        content:Column(mainAxisSize:MainAxisSize.min,children:[
          TextField(controller:county,decoration:const InputDecoration(labelText:'County')),
          TextField(controller:region,decoration:const InputDecoration(labelText:'Region / sub-county')),
          TextField(controller:village,decoration:const InputDecoration(labelText:'Village / area')),
        ]),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Save area')),
        ],
      ));
      if(ok!=true)return;
      await db.from('tractor_owner_service_fleet').update({
        'operating_county':county.text.trim().isEmpty?null:county.text.trim(),
        'operating_region':region.text.trim().isEmpty?null:region.text.trim(),
        'operating_village':village.text.trim().isEmpty?null:village.text.trim(),
        'updated_at':DateTime.now().toUtc().toIso8601String(),
      }).eq('id',row['id']).eq('owner_profile_id',owner!['id']);
      await load();
    } catch(e) {
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));
    } finally {
      county.dispose();region.dispose();village.dispose();
    }
  }

  Future<void> updateAvailability(Map<String,dynamic> row, String status) async {
    if(widget.adminPreview)return;
    try {
      await db.from('tractor_owner_service_fleet').update({'status':status,'updated_at':DateTime.now().toUtc().toIso8601String()})
        .eq('id',row['id']).eq('owner_profile_id',owner!['id']);
      await load();
    } catch(e) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));
    }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.adminPreview ? 'Tractor services • TAJIR view' : 'My Tractor Services'), actions: [
      if(widget.adminPreview)IconButton(tooltip:'Edit linked owner records',onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>DirectorAccountRecordsPage(profileId:widget.profileIdOverride!,roleCode:'tractor_owner',roleName:'Tractor Owner'))),icon:const Icon(Icons.edit_note)),
      IconButton(onPressed:loading?null:load,icon:const Icon(Icons.refresh),tooltip:'Refresh'),
    ]),
    body: RefreshIndicator(onRefresh:load,child:ListView(padding:const EdgeInsets.all(16),children:[
      const TajirDirectorContacts(),
      const Text('My independent tractor business',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
      const Text('Manage your own fleet and operating areas here. A TAJIR company branch is not required.'),
      if(loading) const LinearProgressIndicator(),
      if(error.isNotEmpty) Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Text(error,style:const TextStyle(color:Colors.red))),
      if(!loading && error.isEmpty) ...[
        Card(child:ListTile(leading:const Icon(Icons.agriculture),title:Text((owner?['full_name']??'Tractor owner').toString()),subtitle:Text('Account: ${owner?['status']??'registered'}'))),
        if(widget.adminPreview)const Card(child:ListTile(leading:Icon(Icons.admin_panel_settings,color:brandGreen),title:Text('TAJIR director preview'),subtitle:Text('This is the selected owner’s actual service-fleet data. Use Edit linked owner records to make audited changes. Owner-only actions are disabled in this preview.'))),
        if(!widget.adminPreview)Wrap(spacing:8,runSpacing:8,children:[
          FilledButton.icon(onPressed:saving?null:addTractor,icon:const Icon(Icons.add),label:const Text('Add tractor')),
          OutlinedButton.icon(onPressed:saving?null:openTradingAccount,icon:saving?const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.storefront_outlined),label:const Text('Open my TAJIR Supplier account')),
        ]),
        if(!widget.adminPreview)const Padding(padding:EdgeInsets.only(top:6),child:Text('Use your supplier account to offer agricultural products directly to TAJIR. This is separate from the customer marketplace.',style:TextStyle(fontSize:12,color:Colors.black54))),
        const SizedBox(height:18),
        Text('Incoming service bookings (${bookings.length})',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
        if(bookings.isEmpty) const Text('No customer bookings have been assigned to your fleet yet.'),
        ...bookings.map((b) {
          final area=[b['county'],b['region'],b['village']].where((v)=>v!=null && v.toString().trim().isNotEmpty).join(' • ');
          final when=b['booked_for']==null?'Date not set':DateTime.tryParse(b['booked_for'].toString())?.toLocal().toString().substring(0,16)??'Date not set';
          final assignedDriver=(b['assigned_driver_profile_id']??'').toString();
          final ownerIsDriver=assignedDriver==uid;
          final noDriver=assignedDriver.isEmpty;
          return Card(child:Padding(padding:const EdgeInsets.all(10),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            ListTile(
              contentPadding:EdgeInsets.zero,
              isThreeLine:true,
              leading:const Icon(Icons.assignment_outlined),
              title:Text('${b['job_number']} • ${b['service_type']}'),
              subtitle:Text('${b['customer_name']??'Customer'} • ${b['customer_phone']??'No phone'}\\n${b['service_location']} • ${area.isEmpty?'Area not specified':area}\\n${b['quantity']} ${b['pricing_unit']} • ${when}'),
              trailing:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
                Text('KES ${b['total_charge']}',style:const TextStyle(fontWeight:FontWeight.bold)),
                Text((b['status']??'booked').toString().replaceAll('_',' '),style:const TextStyle(fontSize:11)),
              ]),
            ),
            if(widget.adminPreview)
              const Text('Director view: driver assignment changes are managed through the account’s linked records.',style:TextStyle(fontSize:12,color:Colors.black54))
            else if(ownerIsDriver)
              const Chip(avatar:Icon(Icons.person_pin_circle_outlined,size:18),label:Text('You are driving this job'))
            else if(noDriver)
              Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(
                onPressed:()=>takeBookingAsDriver(b),
                icon:const Icon(Icons.drive_eta_outlined),
                label:const Text('I will drive this job'),
              ))
            else
              const Text('A driver is already assigned to this job.',style:TextStyle(fontSize:12,color:Colors.black54)),
          ])));
        }),
        const SizedBox(height:18),
        Text('My fleet (${tractors.length})',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
        if(tractors.isEmpty) const Text('No tractors added yet. You can add owned, borrowed or leased equipment without a registration or serial number.'),
        ...tractors.map((t) {
          final area=[t['operating_county'],t['operating_region'],t['operating_village']].where((v)=>v!=null && v.toString().trim().isNotEmpty).join(' • ');
          final services=(t['services'] is List ? (t['services'] as List).join(', ') : '').toString();
          return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text((t['tractor_name']??'Tractor').toString(),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:17)),
            Text('${t['make_model']??'Model not specified'} • ${t['ownership_type']??'owned'}'),
            Text('Operating area: ${area.isEmpty?'Not set':area}'),
            Text('Services: ${services.isEmpty?'Not set':services}'),
            if(!widget.adminPreview)Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:()=>editOperatingArea(t),icon:const Icon(Icons.location_on_outlined),label:const Text('Edit operating area'))),
            Row(children:[
              const Text('Availability: '),
              DropdownButton<String>(value:(t['status']??'available').toString(),items:const [
                DropdownMenuItem(value:'available',child:Text('Available')),
                DropdownMenuItem(value:'busy',child:Text('Busy')),
                DropdownMenuItem(value:'maintenance',child:Text('Maintenance')),
                DropdownMenuItem(value:'inactive',child:Text('Inactive')),
              ],onChanged:widget.adminPreview?null:(v)=>v==null?null:updateAvailability(t,v)),
            ]),
          ])));
        }),
      ],
    ])),
  );
}

class WorkerWorkspacePage extends StatefulWidget {
  final String? profileIdOverride;
  final bool adminPreview;
  const WorkerWorkspacePage({super.key,this.profileIdOverride,this.adminPreview=false});
  @override State<WorkerWorkspacePage> createState() => _WorkerWorkspacePageState();
}

class _WorkerWorkspacePageState extends State<WorkerWorkspacePage> {
  final db = Supabase.instance.client;
  bool loading = true, busy = false;
  String error = '';
  String? branchId;
  List<Map<String,dynamic>> branches = [], tasks = [], attendance = [];

  String get uid => widget.profileIdOverride ?? db.auth.currentUser!.id;
  Map<String,dynamic>? get activeShift {
    for (final row in attendance) {
      if (row['check_out_at'] == null) return row;
    }
    return null;
  }

  @override void initState() { super.initState(); load(); WidgetsBinding.instance.addPostFrameCallback((_) => promptForTajirUpdate(context)); }

  Future<void> load() async {
    if (mounted) setState(() { loading = true; error = ''; });
    try {
      final assigned = await db.from('user_branch_assignments')
        .select('branch_id,branches(name)')
        .eq('user_id', uid)
        .isFilter('ended_at', null);
      branches = List<Map<String,dynamic>>.from(assigned);
      if (branchId == null || !branches.any((b) => b['branch_id'].toString() == branchId)) {
        branchId = branches.isEmpty ? null : branches.first['branch_id'].toString();
      }
      final taskRows = await db.from('staff_tasks')
        .select('id,task_number,title,description,due_at,status,branch_id')
        .eq('assigned_to', uid)
        .order('created_at', ascending: false);
      tasks = List<Map<String,dynamic>>.from(taskRows);
      final attendanceRows = await db.from('staff_attendance')
        .select('id,branch_id,check_in_at,check_out_at')
        .eq('user_id', uid)
        .order('check_in_at', ascending: false)
        .limit(20);
      attendance = List<Map<String,dynamic>>.from(attendanceRows);
    } catch (e) {
      error = 'Could not load your worker records: ' + friendlyError(e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String branchName(Map<String,dynamic> row) {
    final nested = row['branches'];
    if (nested is Map && nested['name'] != null) return nested['name'].toString();
    return 'Assigned branch';
  }

  Future<void> recordAttendance(bool checkIn) async {
    if (busy) return;
    if (checkIn && branchId == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ask the TAJIR to assign you to an active branch before checking in.')));
      return;
    }
    setState(() => busy = true);
    try {
      if (checkIn) {
        await db.rpc('staff_check_in', params: {'p_branch_id': branchId});
      } else {
        await db.rpc('staff_check_out');
      }
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(checkIn ? 'Attendance check-in recorded.' : 'Attendance check-out recorded.')));
      await load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> directorEditWorkerTask(Map<String,dynamic> row) async {
    if(!widget.adminPreview||widget.profileIdOverride==null||busy||row['id']==null)return;
    const keys=['title','description','status','review_notes'];
    final controllers=<String,TextEditingController>{};
    for(final key in keys){controllers[key]=TextEditingController(text:row[key]?.toString()??'');}
    try{
      final patch=await showDialog<Map<String,dynamic>>(context:context,builder:(d)=>AlertDialog(
        title:Text('Edit '+(row['task_number']??'worker task').toString()),
        content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:keys.map((key)=>Padding(
          padding:const EdgeInsets.only(bottom:8),child:TextField(controller:controllers[key],minLines:1,maxLines:3,
            decoration:InputDecoration(labelText:key.replaceAll('_',' '),border:const OutlineInputBorder())))).toList())),
        actions:[TextButton(onPressed:()=>Navigator.pop(d),child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(d,{for(final key in keys)key:controllers[key]!.text.trim().isEmpty?null:controllers[key]!.text.trim()}),child:const Text('Save changes'))]
      ));
      if(patch==null)return;
      setState(()=>busy=true);
      await db.rpc('tajir_director_update_account_record',params:{
        'p_table':'staff_tasks','p_record_id':row['id'],'p_profile_id':widget.profileIdOverride,'p_patch':patch
      });
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Worker task updated and audited.')));
      await load();
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));}
    finally{for(final c in controllers.values){c.dispose();}if(mounted)setState(()=>busy=false);}
  }

  Future<void> updateTask(Map<String,dynamic> task, String status) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await db.from('staff_tasks').update({'status': status})
        .eq('id', task['id']).eq('assigned_to', uid);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Task updated to ' + status.replaceAll('_',' ') + '.')));
      await load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.adminPreview ? 'Worker dashboard • TAJIR view' : 'Worker dashboard'), actions: [
      if(widget.adminPreview)IconButton(tooltip:'Edit linked records',onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>DirectorAccountRecordsPage(profileId:widget.profileIdOverride!,roleCode:'worker',roleName:'Worker'))),icon:const Icon(Icons.edit_note)),
      TextButton.icon(onPressed: () => promptForTajirUpdate(context, showCurrent: true), icon: const Icon(Icons.system_update), label: const Text('Update')),
      if(!widget.adminPreview)IconButton(tooltip: 'Account security', onPressed: () => Navigator.push(context,
        MaterialPageRoute(builder: (_) => const AccountSecurityPage())), icon: const Icon(Icons.shield_outlined)),
      IconButton(tooltip: 'Refresh', onPressed: loading ? null : load, icon: const Icon(Icons.refresh)),
      if(!widget.adminPreview)IconButton(tooltip: 'Sign out', onPressed: () => db.auth.signOut(), icon: const Icon(Icons.logout)),
    ]),
    body: RefreshIndicator(onRefresh: load, child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(18),
      children: [
        const TajirDirectorContacts(),
        if(widget.adminPreview)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const ListTile(contentPadding:EdgeInsets.zero,leading:Icon(Icons.admin_panel_settings,color:brandGreen),title:Text('TAJIR director controls'),subtitle:Text('Edit this worker’s linked tasks, attendance and reports. Worker-only attendance actions remain protected.')),
          SizedBox(width:double.infinity,child:OutlinedButton.icon(onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>DirectorAccountRecordsPage(profileId:widget.profileIdOverride!,roleCode:'worker',roleName:'Worker'))),icon:const Icon(Icons.edit_note),label:const Text('Edit worker dashboard records'))),
        ]))),
        const Text('Work and attendance', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
        Text(widget.adminPreview ? 'Records linked to the selected worker account.' : 'Only tasks and attendance linked to your signed-in account are shown.'),
        if (loading) const LinearProgressIndicator(),
        if (error.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(error, style: const TextStyle(color: Colors.red))),
        if (!loading && error.isEmpty) ...[
          const SizedBox(height: 12),
          const Text('Attendance', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          if (!widget.adminPreview && activeShift == null && branches.isNotEmpty) DropdownButtonFormField<String>(
            value: branchId,
            decoration: const InputDecoration(labelText: 'Assigned branch'),
            items: branches.map((b) => DropdownMenuItem<String>(
              value: b['branch_id'].toString(), child: Text(branchName(b)))).toList(),
            onChanged: busy ? null : (value) => setState(() => branchId = value),
          ),
          if (branches.isEmpty) const Text('No active branch assignment was found. Contact the TAJIR before recording attendance.'),
          if (!widget.adminPreview && activeShift == null)
            FilledButton.icon(onPressed: busy || branchId == null ? null : () => recordAttendance(true),
              icon: const Icon(Icons.login), label: const Text('Check in')),
          if (!widget.adminPreview && activeShift != null) Card(child: ListTile(
            leading: const Icon(Icons.timer, color: brandGreen),
            title: const Text('You are checked in'),
            subtitle: Text('Since ' + (activeShift!['check_in_at'] ?? '').toString()),
            trailing: FilledButton(onPressed: busy ? null : () => recordAttendance(false), child: const Text('Check out')),
          )),
          const SizedBox(height: 16),
          Row(children: [
            const Expanded(child: Text('Assigned tasks', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
            Chip(label: Text(tasks.length.toString())),
          ]),
          if (tasks.isEmpty) const Text('No tasks have been assigned to you yet.'),
          ...tasks.map((task) {
            final status = (task['status'] ?? 'pending').toString();
            Widget? action;
            if (!widget.adminPreview && status == 'pending') {
              action = FilledButton.tonal(onPressed: busy ? null : () => updateTask(task, 'in_progress'), child: const Text('Start task'));
            } else if (!widget.adminPreview && status == 'in_progress') {
              action = FilledButton(onPressed: busy ? null : () => updateTask(task, 'submitted'), child: const Text('Submit task'));
            }
            return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text((task['task_number'] ?? 'Task').toString() + ' • ' + (task['title'] ?? '').toString(),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
                if ((task['description'] ?? '').toString().isNotEmpty) Text(task['description'].toString()),
                Text('Status: ' + status + ' • Due: ' + (task['due_at'] ?? 'Not specified').toString()),
                if (widget.adminPreview) Align(alignment:Alignment.centerRight,child:IconButton(
                  tooltip:'Edit this worker task',icon:const Icon(Icons.edit_outlined),
                  onPressed:busy?null:()=>directorEditWorkerTask(task))),
                if (action != null) Align(alignment: Alignment.centerRight, child: action),
              ],
            )));
          }),
          const SizedBox(height: 16),
          const Text('Recent attendance history', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          if (attendance.isEmpty) const Text('No attendance records yet.'),
          ...attendance.map((row) => Card(child: ListTile(
            leading: const Icon(Icons.event_available_outlined),
            title: Text(branches.where((b) => b['branch_id'].toString() == row['branch_id'].toString()).isEmpty
              ? 'Branch attendance' : branchName(branches.firstWhere((b) => b['branch_id'].toString() == row['branch_id'].toString()))),
            subtitle: Text('In: ' + (row['check_in_at'] ?? '').toString() + '\nOut: ' + (row['check_out_at'] ?? 'Still checked in').toString()),
          ))),
        ],
        if (!loading && error.isNotEmpty) OutlinedButton.icon(onPressed: load, icon: const Icon(Icons.refresh), label: const Text('Try again')),
      ],
    )),
  );
}

class AccountAccessIssuePage extends StatelessWidget {
  const AccountAccessIssuePage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('TAJIR account access')),
    body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.lock_outline, size: 56, color: brandGreen),
        const SizedBox(height: 14),
        const Text('We could not verify your account role', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
        const SizedBox(height: 8),
        const Text('For your security, TAJIR has not opened the staff dashboard. Check your connection or ask the TAJIR to verify your active account role.', textAlign: TextAlign.center),
        const SizedBox(height: 16),
        FilledButton(onPressed: () => Supabase.instance.client.auth.signOut(), child: const Text('Return to sign in')),
      ],
    ))),
  );
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key});
  @override Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 78,
        height: 78,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF23864A), brandGreen, Color(0xFF0D4D2B)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [BoxShadow(color: brandGreen.withOpacity(.22), blurRadius: 18, offset: const Offset(0, 7))],
          border: Border.all(color: brandGold.withOpacity(.85), width: 2),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(right: 7, top: 6, child: Icon(Icons.auto_awesome, size: 17, color: brandGold.withOpacity(.95))),
            const Icon(Icons.agriculture_rounded, color: Colors.white, size: 43),
            Positioned(bottom: 5, left: 9, child: Icon(Icons.eco_rounded, size: 17, color: brandGold)),
          ],
        ),
      ),
      const SizedBox(height: 9),
      const Text('TAJIR', style: TextStyle(fontSize: 31, letterSpacing: 4.5, fontWeight: FontWeight.w900, color: brandGreen)),
      const SizedBox(height: 2),
      const Text('CONNECTING MARKETS. EMPOWERING BUSINESSES.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 9, letterSpacing: .65, fontWeight: FontWeight.w800, color: Color(0xFF56715D))),
    ],
  );
}



class DirectorAccountRecordsPage extends StatefulWidget {
  final String profileId,roleCode,roleName;
  const DirectorAccountRecordsPage({super.key,required this.profileId,required this.roleCode,required this.roleName});
  @override State<DirectorAccountRecordsPage> createState()=>_DirectorAccountRecordsPageState();
}
class _DirectorAccountRecordsPageState extends State<DirectorAccountRecordsPage>{
  final db=Supabase.instance.client;
  bool loading=true,saving=false;
  String error='';
  final List<Map<String,dynamic>> sections=[];
  static const Map<String,List<String>> fields={
    'profiles':['display_name','phone','status'],
    'customers':['full_name','phone','email','active','marketplace_can_buy','marketplace_can_sell'],
    'customer_product_requests':['quantity_requested','note','status','unit_price_per_kg','line_total_kes'],
    'customer_custom_product_requests':['product_name','description','quantity','quantity_unit','proposed_unit_price_kes','status','director_response','agreed_unit_price_kes'],
    'customer_payments':['amount','method','status','provider_reference'],
    'sales_orders':['status','delivery_address','subtotal','discount_total','delivery_fee','total_amount','customer_notes','staff_notes','payment_mode'],
    'sales':['sale_date','subtotal','discount_total','delivery_income','total_amount','payment_mode'],
    'marketplace_listings':['product_name','description','quantity','unit','price_per_unit','location','status'],
    'staff_tasks':['title','description','due_at','status','review_notes'],
    'staff_attendance':['check_in_at','check_out_at'],
    'staff_activity_reports':['report_date','activity_type','quantity','location','description','status','review_notes'],
    'worker_issue_reports':['issue_type','description','status'],
    'tractor_owner_profiles':['full_name','phone','company_name','status','operating_mode'],
    'tractor_owner_assets':['verification_status','verified_at'],
    'tractor_owner_service_fleet':['tractor_name','make_model','ownership_type','operating_county','operating_region','operating_village','services','status','notes'],
    'tractor_owner_service_bookings':['service_type','service_location','county','region','village','quantity','unit_rate','total_charge','booked_for','status','notes','customer_name','customer_phone'],
    'tractor_repair_jobs':['issue_description','location','status','estimated_cost_kes','final_cost_kes'],
    'tractor_service_jobs':['farmer_name','farmer_phone','service_type','service_location','area_acres','booked_for','hours_worked','rate','total_charge','status','notes','county','region','village'],
    'tractor_job_expenses':['expense_type','description','amount','paid_by_owner'],
    'tractor_job_payments':['amount','method','status','provider_reference'],
    'tractor_maintenance_records':['maintenance_date','maintenance_type','description','cost','engine_hours','next_service_date'],
    'mechanic_profiles':['business_name','phone','location','services','status'],
    'repair_part_requests':['quantity','agreed_unit_price_kes','status'],
    'auto_spares_profiles':['shop_name','phone','location','status'],
    'auto_spares_inventory':['part_name','part_reference','description','quantity','unit','price_kes','status'],
    'vehicles':['registration_number','make','model','active','notes'],
    'vehicle_records':['record_type','record_date','destination','purpose','distance_km','odometer_km','fuel_litres','amount','description']
  };
  Future<void> add(String table,String label,String filter,String value)async{
    if(value.isEmpty)return;
    final result=await db.from(table).select().eq(filter,value).limit(80);
    final rows=List<Map<String,dynamic>>.from(result);
    if(rows.isNotEmpty)sections.add({'table':table,'label':label,'rows':rows});
  }
  Future<String> related(String table)async{
    final r=await db.from(table).select('id').eq('profile_id',widget.profileId).maybeSingle();
    return (r?['id']??'').toString();
  }
  @override void initState(){super.initState();load();}
  Future<void> load()async{
    if(mounted)setState(()=>loading=true);sections.clear();error='';
    try{
      await add('profiles','Account profile','id',widget.profileId);
      switch(widget.roleCode){
        case 'customer':
          final c=await db.from('customers').select('id').eq('profile_id',widget.profileId).maybeSingle();
          final id=(c?['id']??'').toString();
          await add('customers','Customer account','profile_id',widget.profileId);
          for(final t in ['customer_product_requests','customer_custom_product_requests','customer_payments','sales_orders','sales','tractor_service_jobs','tractor_owner_service_bookings'])await add(t,t.replaceAll('_',' '),'customer_id',id);
          await add('marketplace_listings','Marketplace listings','seller_customer_id',id);break;
        case 'worker':
          await add('staff_tasks','Assigned tasks','assigned_to',widget.profileId);
          await add('staff_attendance','Attendance','user_id',widget.profileId);
          await add('staff_activity_reports','Activity reports','worker_id',widget.profileId);
          await add('worker_issue_reports','Issue reports','worker_profile_id',widget.profileId);break;
        case 'tractor_owner':
          final id=await related('tractor_owner_profiles');
          await add('tractor_owner_profiles','Owner profile','profile_id',widget.profileId);
          await add('tractor_owner_assets','Tractor assets','owner_id',id);
          await add('tractor_owner_service_fleet','Service fleet','owner_profile_id',id);
          await add('tractor_owner_service_bookings','Service bookings','owner_profile_id',id);
          await add('tractor_repair_jobs','Repair jobs','owner_user_id',widget.profileId);break;
        case 'driver':
          await add('tractor_service_jobs','Assigned tractor jobs','operator_id',widget.profileId);
          await add('vehicles','Assigned vehicles','driver_id',widget.profileId);
          await add('vehicle_records','Vehicle records','driver_id',widget.profileId);break;
        case 'mechanic':
          final id=await related('mechanic_profiles');
          await add('mechanic_profiles','Mechanic profile','profile_id',widget.profileId);
          await add('tractor_repair_jobs','Repair jobs','mechanic_id',id);
          await add('repair_part_requests','Parts requests','mechanic_id',id);break;
        case 'auto_spares_owner':
          final id=await related('auto_spares_profiles');
          await add('auto_spares_profiles','Shop profile','profile_id',widget.profileId);
          await add('auto_spares_inventory','Spare-parts inventory','shop_id',id);
          await add('repair_part_requests','Parts requests','shop_id',id);break;
      }
    }catch(e){error=friendlyError(e);}
    finally{if(mounted)setState(()=>loading=false);}
  }
  String title(Map<String,dynamic> r){
    for(final k in ['job_number','order_number','full_name','display_name','business_name','company_name','shop_name','title','product_name','part_name','tractor_name','task_number']){if(r[k]!=null&&r[k].toString().isNotEmpty)return r[k].toString();}
    return 'Record '+(r['id']??'').toString();
  }
  Future<void> edit(String table,Map<String,dynamic> row)async{
    final keys=fields[table]??const <String>[];
    final controllers=<String,TextEditingController>{};
    final bools=<String,bool>{};
    for(final k in keys){final v=row[k];if(v is bool)bools[k]=v;else controllers[k]=TextEditingController(text:v is List?v.join(', '):(v?.toString()??''));}
    final result=await showDialog<Map<String,dynamic>>(context:context,builder:(d)=>StatefulBuilder(builder:(ctx,refresh)=>AlertDialog(
      title:Text('Edit '+title(row)),
      content:ConstrainedBox(constraints:const BoxConstraints(maxWidth:520,maxHeight:520),child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        ...keys.map((k)=>bools.containsKey(k)?SwitchListTile(contentPadding:EdgeInsets.zero,title:Text(k.replaceAll('_',' ')),value:bools[k]!,onChanged:(v)=>refresh(()=>bools[k]=v)):Padding(padding:const EdgeInsets.only(bottom:8),child:TextField(controller:controllers[k],minLines:1,maxLines:3,decoration:InputDecoration(labelText:k.replaceAll('_',' '),border:const OutlineInputBorder())))),
        const Text('The saved change is added to the TAJIR audit log.',style:TextStyle(fontSize:12))
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(d),child:const Text('Cancel')),FilledButton(onPressed:(){
        final patch=<String,dynamic>{};
        for(final k in keys){if(bools.containsKey(k)){patch[k]=bools[k];continue;}final raw=controllers[k]!.text.trim();if(raw.isEmpty){patch[k]=null;continue;}
          if(k.contains('amount')||k.contains('price')||k.contains('quantity')||k.contains('cost')||k.contains('acres')||k.contains('hours')||k.contains('rate')||k.endsWith('_km')||k.contains('litres')||['subtotal','discount_total','delivery_fee','total_amount','unit_rate','line_total_kes'].contains(k)){
            final n=double.tryParse(raw);if(n==null){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Enter a valid number for '+k)));return;}patch[k]=n;
          }else if(k=='services'){patch[k]=raw.split(',').map((x)=>x.trim()).where((x)=>x.isNotEmpty).toList();}
          else{patch[k]=raw;}
        }Navigator.pop(d,patch);
      },child:const Text('Save changes'))]
    )));
    if(result!=null&&result.isNotEmpty){
      setState(()=>saving=true);
      try{await db.rpc('tajir_director_update_account_record',params:{'p_table':table,'p_record_id':row['id'],'p_profile_id':widget.profileId,'p_patch':result});
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Record updated and audit log saved.')));await load();
      }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));}
      finally{if(mounted)setState(()=>saving=false);}
    }
    for(final c in controllers.values)c.dispose();
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text('Edit '+widget.roleName+' records'),actions:[IconButton(onPressed:loading||saving?null:load,icon:const Icon(Icons.refresh))]),
    body:loading?const Center(child:CircularProgressIndicator()):error.isNotEmpty?Center(child:Padding(padding:const EdgeInsets.all(24),child:Text(error))):ListView(padding:const EdgeInsets.all(16),children:[
      Card(child:ListTile(leading:const Icon(Icons.admin_panel_settings,color:brandGreen),title:Text(widget.roleName+' • director access'),subtitle:const Text('Only records linked to this account are listed. PINs and National ID data are excluded.'))),
      if(saving)const LinearProgressIndicator(),
      if(sections.isEmpty)const Text('No editable records were found for this account.'),
      ...sections.map((s)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Padding(padding:const EdgeInsets.only(top:14,bottom:6),child:Text(s['label'],style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold))),
        ...(s['rows'] as List<Map<String,dynamic>>).map((r)=>Card(child:ListTile(title:Text(title(r)),subtitle:Text(['status','phone','location','quantity','amount','total_charge'].where((k)=>r[k]!=null).map((k)=>k+': '+r[k].toString()).join(' • ')),trailing:IconButton(onPressed:saving?null:()=>edit(s['table'],r),icon:const Icon(Icons.edit_outlined)))))
      ]))
    ])
  );
}

class DirectorMasterOversightPage extends StatefulWidget {
  const DirectorMasterOversightPage({super.key});
  @override State<DirectorMasterOversightPage> createState() => _DirectorMasterOversightPageState();
}
class _DirectorMasterOversightPageState extends State<DirectorMasterOversightPage> {
  final db=Supabase.instance.client;
  bool loading=true;
  String? error;
  List<Map<String,dynamic>> accounts=[], audit=[];
  final Map<String,int> activity={};
  Map<String,dynamic> summary={};
  static const roles=<Map<String,String>>[
    {'code':'director','name':'TAJIR'},{'code':'buyer','name':'Buyer'},
    {'code':'seller','name':'Seller'},{'code':'supplier','name':'TAJIR Supplier'},{'code':'worker','name':'Worker'},
    {'code':'tractor_owner','name':'Tractor Owner'},{'code':'driver','name':'Driver'},
    {'code':'mechanic','name':'Mechanic'},{'code':'auto_spares_owner','name':'Auto-spares Owner'},
  ];
  static const tables=<String,List<String>>{
    'director':['sales','purchases','customer_payments','supplier_payments','inventory_balances','stock_movements'],
    'buyer':['sales_orders','marketplace_listing_offers','marketplace_purchase_requests','customer_product_requests','customer_custom_product_requests'],
    'seller':['marketplace_listings','marketplace_purchase_requests','customer_custom_product_requests'],
    'supplier':['suppliers','supplier_product_offers','purchases','purchase_items','supplier_payments'],
    'worker':['staff_tasks','staff_activity_reports'],
    'tractor_owner':['tractor_service_jobs','tractor_repair_jobs'],
    'driver':['deliveries','tractor_service_jobs'],
    'mechanic':['tractor_repair_jobs','repair_part_requests'],
    'auto_spares_owner':['auto_spares_inventory','repair_part_requests'],
  };
  @override void initState(){super.initState();load();}
  Future<void> load() async {
    if(mounted)setState(() { loading=true; error=null; });
    List<Map<String,dynamic>> loadedAccounts=[];
    List<Map<String,dynamic>> loadedAudit=[];
    Map<String,dynamic> loadedSummary={};
    String? loadError;
    try {
      final p=await db.from('profiles')
        .select('id,display_name,phone,status,created_at,user_role_assignments!user_role_assignments_user_id_fkey(is_active,app_roles(code,name)),customers!customers_profile_id_fkey(active,marketplace_can_buy,marketplace_can_sell)')
        .order('created_at',ascending:false).limit(500);
      loadedAccounts=List<Map<String,dynamic>>.from(p);
    } catch(e) { loadError='Account directory: '+friendlyError(e); }
    try {
      final a=await db.from('audit_logs').select('id,actor_user_id,action,entity_table,entity_id,reason,created_at').order('created_at',ascending:false).limit(25);
      loadedAudit=List<Map<String,dynamic>>.from(a);
    } catch (_) { loadedAudit=[]; }
    try {
      final overview=await db.rpc('tajir_director_master_oversight_summary');
      loadedSummary=Map<String,dynamic>.from(overview as Map);
    } catch(e) { loadError ??= 'Company summary: '+friendlyError(e); }
    activity.clear();
    final rawActivity=loadedSummary['activity'];
    if(rawActivity is Map){
      for(final entry in rawActivity.entries){
        if(entry.value is num)activity[entry.key.toString()]=(entry.value as num).toInt();
      }
    }
    if(mounted)setState(() {
      accounts=loadedAccounts; audit=loadedAudit; summary=loadedSummary;
      error=loadError; loading=false;
    });
  }
  List<String> roleCodes(Map<String,dynamic> a){
    final roles=<String>[];
    final raw=a['user_role_assignments'];
    if(raw is List){
      roles.addAll(raw.where((r)=>r is Map&&r['is_active']==true)
        .map((r){final v=r['app_roles'];return v is Map?(v['code']??'').toString():'';})
        .where((v)=>v.isNotEmpty));
    }
    final customer=a['customers'];
    if(customer is Map&&customer['active']==true){
      if(customer['marketplace_can_buy']==true)roles.add('buyer');
      if(customer['marketplace_can_sell']==true)roles.add('seller');
    }else if(customer is List){
      for(final c in customer.whereType<Map>()){
        if(c['active']==true&&c['marketplace_can_buy']==true)roles.add('buyer');
        if(c['active']==true&&c['marketplace_can_sell']==true)roles.add('seller');
      }
    }
    return roles.toSet().toList();
  }
  int roleCount(String c){
    final departments=summary['department_accounts'];
    if(departments is Map)return (departments[c] as num?)?.toInt()??0;
    return 0;
  }
  int volume(String c)=>(tables[c]??[]).fold<int>(0,(n,t)=>n+(activity[t]??0));
  IconData roleIcon(String c){switch(c){case 'director':return Icons.admin_panel_settings;case 'buyer':return Icons.shopping_cart;case 'seller':return Icons.storefront;case 'supplier':return Icons.inventory_2_outlined;case 'worker':return Icons.groups;case 'tractor_owner':return Icons.agriculture;case 'driver':return Icons.local_shipping;case 'mechanic':return Icons.handyman;default:return Icons.settings;}}
  Future<void> inspectAccount(Map<String,dynamic> a) async {
    final uid=db.auth.currentUser?.id;
    if(uid==null){
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Your TAJIR session has expired. Sign in again.')));
      return;
    }
    final id=(a['id']??'').toString();
    final name=(a['display_name']??'TAJIR account').toString();
    if(id.isEmpty)return;

    // Account access must not depend on writing an audit row. Read each source
    // independently so one unavailable activity table cannot block oversight.
    List<Map<String,dynamic>> activityRows=[];
    List<Map<String,dynamic>> events=[];
    List<Map<String,dynamic>> changeEvents=[];
    final warnings=<String>[];
    try{
      final raw=await db.rpc('tajir_director_get_account_activity',params:{'p_profile_id':id});
      activityRows=List<Map<String,dynamic>>.from(raw as List);
    }catch(e){warnings.add('Operational activity: '+friendlyError(e));}
    try{
      final raw=await db.from('audit_logs')
        .select('id,actor_user_id,action,entity_table,entity_id,reason,created_at')
        .eq('actor_user_id',id).order('created_at',ascending:false).limit(20);
      events=List<Map<String,dynamic>>.from(raw);
    }catch(e){warnings.add('Account activity history: '+friendlyError(e));}
    try{
      final profileRaw=await db.from('audit_logs')
        .select('id,actor_user_id,action,entity_table,entity_id,reason,created_at')
        .eq('entity_table','profiles').eq('entity_id',id)
        .order('created_at',ascending:false).limit(15);
      final assignmentRaw=await db.from('audit_logs')
        .select('id,actor_user_id,action,entity_table,entity_id,reason,created_at,before_data,after_data')
        .inFilter('entity_table',['user_role_assignments','user_branch_assignments'])
        .order('created_at',ascending:false).limit(250);
      final assignmentLogs=List<Map<String,dynamic>>.from(assignmentRaw).where((e){
        final before=e['before_data'];final after=e['after_data'];
        return (before is Map&&before['user_id']?.toString()==id)||
          (after is Map&&after['user_id']?.toString()==id);
      });
      changeEvents=[...List<Map<String,dynamic>>.from(profileRaw),...assignmentLogs];
      changeEvents.sort((x,y)=>
        (DateTime.tryParse((y['created_at']??'').toString())??DateTime.fromMillisecondsSinceEpoch(0))
        .compareTo(DateTime.tryParse((x['created_at']??'').toString())??DateTime.fromMillisecondsSinceEpoch(0)));
    }catch(e){warnings.add('Role and profile change history: '+friendlyError(e));}

    if(!mounted)return;
    final status=(a['status']??'unknown').toString();
    final assigned=roleCodes(a);
    await Navigator.of(context).push(MaterialPageRoute<void>(builder:(pageContext)=>Scaffold(
      appBar:AppBar(title:Text(name),actions:[
        IconButton(tooltip:'Close account dashboard',icon:const Icon(Icons.close),
          onPressed:()=>Navigator.pop(pageContext)),
      ]),
      body:ListView(padding:const EdgeInsets.all(16),children:[
        Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Row(children:[Icon(Icons.admin_panel_settings,color:brandGreen),
              SizedBox(width:8),Expanded(child:Text('TAJIR MASTER ACCOUNT OVERSIGHT',
                style:TextStyle(fontWeight:FontWeight.bold,fontSize:12)))]),
            const SizedBox(height:12),
            Text(name,style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
            Row(children:[
              Expanded(child:Text('Phone: '+((a['phone']??'Not provided').toString()))),
              if((a['phone']??'').toString().trim().isNotEmpty)
                IconButton(tooltip:'Call registered number',icon:const Icon(Icons.call,color:brandGreen),
                  onPressed:()async{try{await callTajirPhone(a['phone'].toString());}
                    catch(e){if(pageContext.mounted)ScaffoldMessenger.of(pageContext).showSnackBar(
                      SnackBar(content:Text(friendlyError(e))));}}),
            ]),
            Text('Account status: '+status.replaceAll('_',' ')),
            const SizedBox(height:8),
            Wrap(spacing:6,runSpacing:6,children:assigned.isEmpty
              ?[const Chip(label:Text('No active role'))]
              :assigned.map((r)=>Chip(label:Text(r.replaceAll('_',' ')))).toList()),
          ]))),
        if(warnings.isNotEmpty)Card(child:Padding(padding:const EdgeInsets.all(12),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('Some records could not be loaded',style:TextStyle(fontWeight:FontWeight.bold)),
            ...warnings.map((w)=>Padding(padding:const EdgeInsets.only(top:5),child:Text(w,
              style:const TextStyle(fontSize:12,color:Colors.deepOrange)))),
            const Text('The account overview remains available; refresh after checking the connection or permissions.',
              style:TextStyle(fontSize:12)),
          ]))),
        const SizedBox(height:12),
        Wrap(spacing:8,runSpacing:8,children:[
          if(assigned.contains('buyer')||assigned.contains('seller')) ...[
            OutlinedButton.icon(onPressed:()=>openAccountDashboard(id,'customer'),icon:const Icon(Icons.person),label:const Text('Open Client dashboard')),
            FilledButton.tonalIcon(onPressed:()=>Navigator.of(pageContext).push(MaterialPageRoute<void>(builder:(_)=>DirectorAccountRecordsPage(profileId:id,roleCode:'customer',roleName:'Client'))),icon:const Icon(Icons.edit_note),label:const Text('Edit Client records')),
          ],
          if(assigned.contains('worker')) ...[
            OutlinedButton.icon(onPressed:()=>openAccountDashboard(id,'worker'),icon:const Icon(Icons.groups),label:const Text('Open Worker dashboard')),
            FilledButton.tonalIcon(onPressed:()=>Navigator.of(pageContext).push(MaterialPageRoute<void>(builder:(_)=>DirectorAccountRecordsPage(profileId:id,roleCode:'worker',roleName:'Worker'))),icon:const Icon(Icons.edit_note),label:const Text('Edit Worker records')),
          ],
          if(assigned.contains('tractor_owner')) ...[
            OutlinedButton.icon(onPressed:()=>openAccountDashboard(id,'tractor_owner'),icon:const Icon(Icons.agriculture),label:const Text('Open Tractor Owner dashboard')),
            FilledButton.tonalIcon(onPressed:()=>Navigator.of(pageContext).push(MaterialPageRoute<void>(builder:(_)=>DirectorAccountRecordsPage(profileId:id,roleCode:'tractor_owner',roleName:'Tractor Owner'))),icon:const Icon(Icons.edit_note),label:const Text('Edit Tractor Owner records')),
          ],
          if(assigned.contains('driver')) ...[
            OutlinedButton.icon(onPressed:()=>openAccountDashboard(id,'driver'),icon:const Icon(Icons.local_shipping),label:const Text('Open Driver dashboard')),
            FilledButton.tonalIcon(onPressed:()=>Navigator.of(pageContext).push(MaterialPageRoute<void>(builder:(_)=>DirectorAccountRecordsPage(profileId:id,roleCode:'driver',roleName:'Driver'))),icon:const Icon(Icons.edit_note),label:const Text('Edit Driver records')),
          ],
          if(assigned.contains('mechanic')) ...[
            OutlinedButton.icon(onPressed:()=>openAccountDashboard(id,'mechanic'),icon:const Icon(Icons.handyman),label:const Text('Open Mechanic dashboard')),
            FilledButton.tonalIcon(onPressed:()=>Navigator.of(pageContext).push(MaterialPageRoute<void>(builder:(_)=>DirectorAccountRecordsPage(profileId:id,roleCode:'mechanic',roleName:'Mechanic'))),icon:const Icon(Icons.edit_note),label:const Text('Edit Mechanic records')),
          ],
          if(assigned.contains('auto_spares_owner')) ...[
            OutlinedButton.icon(onPressed:()=>openAccountDashboard(id,'auto_spares_owner'),icon:const Icon(Icons.build),label:const Text('Open Auto-spares dashboard')),
            FilledButton.tonalIcon(onPressed:()=>Navigator.of(pageContext).push(MaterialPageRoute<void>(builder:(_)=>DirectorAccountRecordsPage(profileId:id,roleCode:'auto_spares_owner',roleName:'Auto-spares Owner'))),icon:const Icon(Icons.edit_note),label:const Text('Edit Auto-spares records')),
          ],
          if(!assigned.contains('director'))
            FilledButton.icon(onPressed:()=>editAccount(a),icon:const Icon(Icons.edit),label:const Text('Edit account')),
        ]),
        const SizedBox(height:12),
        const Text('Orders, payments and operational activity',
          style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
        Text(activityRows.length.toString()+' linked operational records'),
        if(activityRows.isEmpty)const Card(child:Padding(padding:EdgeInsets.all(14),
          child:Text('No linked operational records were found, or this activity source is unavailable.'))),
        ...activityRows.map((e)=>Card(child:ListTile(
          leading:const Icon(Icons.receipt_long_outlined,color:brandGreen),
          title:Text((e['activity_type']??'Activity').toString()+' • '+(e['reference']??'Record').toString()),
          subtitle:Text((e['status']??'').toString().replaceAll('_',' ')+' • '+(e['activity_at']??'').toString()+'\\n'+(e['details']??'').toString()),
          trailing:e['amount']==null?null:Text('KES '+(e['amount'] as num).toStringAsFixed(2)),
        ))),
        const SizedBox(height:12),
        const Text('Changes to this account and its access',
          style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
        if(changeEvents.isEmpty)const Text('No account or role changes are recorded, or the audit history is unavailable.'),
        ...changeEvents.take(20).map((e)=>ListTile(dense:true,
          leading:const Icon(Icons.manage_history),
          title:Text((e['action']??'Change').toString().replaceAll('_',' ')+' • '+(e['entity_table']??'account').toString()),
          subtitle:Text((e['reason']??'Account access or profile change').toString()+'\\n'+(e['created_at']??'').toString()))),
        const SizedBox(height:12),
        const Text('Activity performed by this account',
          style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
        if(events.isEmpty)const Text('No activity is recorded for this account yet.'),
        ...events.take(20).map((e)=>ListTile(dense:true,
          leading:const Icon(Icons.history),
          title:Text((e['action']??'Activity').toString().replaceAll('_',' ')),
          subtitle:Text((e['entity_table']??'Account').toString()+' • '+(e['created_at']??'').toString()))),
        const SizedBox(height:8),
        const Text('PINs and passwords remain private. Director dashboard access never signs in as the selected user.',
          style:TextStyle(fontSize:12,color:Colors.black54)),
      ]),
    )));
    // Record the inspection after the screen has opened. Audit failure must
    // never prevent TAJIR from viewing the account.
    try{
      await db.from('audit_logs').insert({
        'actor_user_id':uid,'action':'director_account_viewed',
        'entity_schema':'public','entity_table':'profiles','entity_id':id,
        'reason':'TAJIR opened the selected account dashboard with director-managed access: '+name,
        'after_data':{'view_mode':'director_managed_view'}
      });
    }catch(_){}
    await load();
  }
  Future<void> openAccountDashboard(String profileId,String role) async {
    final Widget page;
    if(role=='customer') {
      page=CustomerPortalPage(profileIdOverride:profileId,adminPreview:true);
    } else if(role=='worker') {
      page=WorkerWorkspacePage(profileIdOverride:profileId,adminPreview:true);
    } else {
      const names={'tractor_owner':'Tractor Owner','driver':'Driver','mechanic':'Mechanic','auto_spares_owner':'Auto-spares Owner'};
      page=RoleWorkspacePage(roleCode:role,roleName:names[role]??'Service Provider',profileIdOverride:profileId,adminPreview:true);
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>page));
    if(mounted)await load();
  }

  Future<void> editAccount(Map<String,dynamic> account) async {
    final id=(account['id']??'').toString();
    if(id.isEmpty)return;
    final profile=await db.from('profiles').select('id,display_name,phone,status').eq('id',id).maybeSingle();
    if(profile==null)return;
    final customer=await db.from('customers').select('id,full_name,phone,email,active,marketplace_can_buy,marketplace_can_sell').eq('profile_id',id).maybeSingle();
    final branchOptions=List<Map<String,dynamic>>.from(await db.from('branches').select('id,name,code').eq('is_active',true).order('name'));
    final currentAssignments=List<Map<String,dynamic>>.from(await db.from('user_branch_assignments').select('branch_id').eq('user_id',id).isFilter('ended_at',null).order('assigned_at',ascending:false));
    var selectedBranchId=currentAssignments.isEmpty?'':(currentAssignments.first['branch_id']??'').toString();
    if(!branchOptions.any((b)=>b['id'].toString()==selectedBranchId))selectedBranchId='';
    final name=TextEditingController(text:(customer?['full_name']??profile['display_name']??'').toString());
    final phone=TextEditingController(text:(customer?['phone']??profile['phone']??'').toString());
    final email=TextEditingController(text:(customer?['email']??'').toString());
    var status=(profile['status']??'pending').toString();
    var active=customer?['active']==true;
    var canBuy=customer?['marketplace_can_buy']==true;
    var canSell=customer?['marketplace_can_sell']==true;
    String? formError;
    final saved=await showDialog<bool>(context:context,builder:(dialogContext)=>StatefulBuilder(builder:(ctx,refresh)=>AlertDialog(
      title:const Text('Edit TAJIR account'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:name,decoration:const InputDecoration(labelText:'Full name')),
        TextField(controller:phone,keyboardType:TextInputType.phone,decoration:const InputDecoration(labelText:'Phone number')),
        if(customer!=null)TextField(controller:email,keyboardType:TextInputType.emailAddress,decoration:const InputDecoration(labelText:'Email (optional)')),
        DropdownButtonFormField<String>(value:selectedBranchId,decoration:const InputDecoration(labelText:'Assigned branch'),items:[
          const DropdownMenuItem(value:'',child:Text('No branch assigned')),
          ...branchOptions.map((b)=>DropdownMenuItem(value:b['id'].toString(),child:Text((b['name']??b['code']??'Branch').toString()))),
        ],onChanged:(v){if(v!=null)refresh(()=>selectedBranchId=v);}),
        DropdownButtonFormField<String>(value:status,decoration:const InputDecoration(labelText:'Account status'),items:const [
          DropdownMenuItem(value:'pending',child:Text('Pending')),
          DropdownMenuItem(value:'active',child:Text('Active')),
          DropdownMenuItem(value:'suspended',child:Text('Suspended')),
          DropdownMenuItem(value:'disabled',child:Text('Disabled')),
        ],onChanged:(v){if(v!=null)refresh(()=>status=v);}),
        if(customer!=null)...[
          SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Customer active'),value:active,onChanged:(v)=>refresh(()=>active=v)),
          CheckboxListTile(contentPadding:EdgeInsets.zero,title:const Text('Buyer access'),value:canBuy,onChanged:(v)=>refresh(()=>canBuy=v??false)),
          CheckboxListTile(contentPadding:EdgeInsets.zero,title:const Text('Seller access'),value:canSell,onChanged:(v)=>refresh(()=>canSell=v??false)),
        ],
        if(formError!=null)Text(formError!,style:const TextStyle(color:Colors.red)),
        const Text('PINs and passwords cannot be viewed or changed here.',style:TextStyle(fontSize:12,color:Colors.black54)),
      ])),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
        FilledButton(onPressed:(){
          if(name.text.trim().isEmpty||phone.text.trim().isEmpty){refresh(()=>formError='Full name and phone number are required.');return;}
          if(customer!=null&&!canBuy&&!canSell){refresh(()=>formError='Enable Buyer, Seller, or both before saving.');return;}
          Navigator.pop(dialogContext,true);
        },child:const Text('Save changes')),
      ],
    )));
    if(saved==true){
      try{
        await db.rpc('tajir_director_update_account_record',params:{
          'p_table':'profiles','p_record_id':id,'p_profile_id':id,
          'p_patch':{'display_name':name.text.trim(),'phone':phone.text.trim(),'status':status}
        });
        final chosenBranch=selectedBranchId.trim();
        final previousBranch=currentAssignments.isEmpty?'':(currentAssignments.first['branch_id']??'').toString();
        if(chosenBranch!=previousBranch){
          await db.from('user_branch_assignments').update({'ended_at':DateTime.now().toUtc().toIso8601String()}).eq('user_id',id).isFilter('ended_at',null);
          if(chosenBranch.isNotEmpty){
            await db.from('user_branch_assignments').insert({'user_id':id,'branch_id':chosenBranch,'assigned_by':db.auth.currentUser!.id});
          }
          try{await db.from('audit_logs').insert({'actor_user_id':db.auth.currentUser!.id,'action':'director_branch_assignment_changed','entity_schema':'public','entity_table':'user_branch_assignments','entity_id':id,'reason':'TAJIR director changed account branch assignment','before_data':{'branch_id':previousBranch.isEmpty?null:previousBranch},'after_data':{'branch_id':chosenBranch.isEmpty?null:chosenBranch}});}catch(_){}
        }
        if(customer!=null){
          await db.rpc('tajir_director_update_account_record',params:{
            'p_table':'customers','p_record_id':customer['id'],'p_profile_id':id,
            'p_patch':{
              'full_name':name.text.trim(),'phone':phone.text.trim(),'email':email.text.trim().isEmpty?null:email.text.trim(),
              'active':active,'marketplace_can_buy':canBuy,'marketplace_can_sell':canSell,
              'customer_type':canBuy&&canSell?'both':canSell?'seller':'buyer',
            }
          });
        }
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Account details updated.')));
        await load();
      }catch(e){
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));
      }
    }
    name.dispose();phone.dispose();email.dispose();
  }

  Widget metric(String label,String value,IconData icon)=>Card(child:Padding(padding:const EdgeInsets.all(12),child:Row(children:[Icon(icon,color:brandGreen,size:28),const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(value,style:const TextStyle(fontSize:21,fontWeight:FontWeight.bold)),Text(label,style:const TextStyle(fontSize:12,color:Colors.black54))]))])));
  @override Widget build(BuildContext context)=>RefreshIndicator(onRefresh:load,child:ListView(padding:const EdgeInsets.all(16),children:[
    Row(children:[const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('TAJIR Master Oversight',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),Text('Company-wide access to account dashboards, account settings and operational oversight.') ])),IconButton(onPressed:loading?null:load,icon:const Icon(Icons.refresh))]),
    if(loading)const LinearProgressIndicator(),
    if(error!=null)Text('Could not load oversight data: '+error!,style:const TextStyle(color:Colors.red)),
    if(!loading)...[
      GridView.count(crossAxisCount:MediaQuery.of(context).size.width>=700?4:2,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),childAspectRatio:2.2,children:[
        metric('Profiles',(summary['profiles_total']??0).toString(),Icons.people_alt),
        metric('Active',(summary['profiles_active']??0).toString(),Icons.verified_user),
        metric('Pending',(summary['profiles_pending']??0).toString(),Icons.pending_actions),
        metric('Suspended / disabled',(summary['profiles_suspended']??0).toString(),Icons.block),
      ]),
      const SizedBox(height:12),const Text('Department performance',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
      const Text('Exact department account totals and operational record counts from the TAJIR database.'),
      GridView.count(crossAxisCount:MediaQuery.of(context).size.width>=700?4:2,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),childAspectRatio:1.7,children:roles.map((r)=>Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,children:[
        Row(children:[Icon(roleIcon(r['code']!),color:brandGreen),const SizedBox(width:7),Expanded(child:Text(r['name']!,style:const TextStyle(fontWeight:FontWeight.bold),maxLines:1,overflow:TextOverflow.ellipsis))]),
        const SizedBox(height:8),Text(roleCount(r['code']!).toString()+' accounts',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
        Text((volume(r['code']!)<0?'Unavailable':volume(r['code']!).toString())+' recent records',style:const TextStyle(fontSize:11,color:Colors.black54)),
      ])))).toList()),
      const SizedBox(height:12),const Text('Account directory',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
      const Text('Latest 500 accounts are shown here. Open the linked department dashboard or edit account details without signing in as that user.'),
      ...accounts.map((a){
        final assigned=roleCodes(a);
        final phone=(a['phone']??'').toString().trim();
        return Card(child:ListTile(
          leading:CircleAvatar(child:Icon(assigned.isEmpty?Icons.person_outline:roleIcon(assigned.first))),
          title:Text((a['display_name']??'Unnamed account').toString()),
          subtitle:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
            Text((assigned.isEmpty?'No active role':assigned.join(', '))+' • '+(a['status']??'unknown').toString()),
            if(phone.isNotEmpty) Row(children:[
              Expanded(child:Text(phone,style:const TextStyle(fontWeight:FontWeight.w500))),
              IconButton(
                tooltip:'Call registered number',
                visualDensity:VisualDensity.compact,
                icon:const Icon(Icons.call,color:brandGreen),
                onPressed:() async {
                  try { await callTajirPhone(phone); }
                  catch(e) { if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e)))); }
                },
              ),
            ]) else const Text('No registered phone number',style:TextStyle(fontSize:12,color:Colors.black54)),
          ]),
          trailing:const Icon(Icons.visibility_outlined),
          onTap:()=>inspectAccount(a),
        ));
      }),
      const SizedBox(height:12),const Text('Recent audit trail',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
      if(audit.isEmpty)const Text('No audit events recorded yet.'),
      ...audit.map((e)=>ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.history,color:brandGreen),title:Text((e['action']??'Activity').toString().replaceAll('_',' ')),subtitle:Text((e['entity_table']??'Record').toString()+' • '+(e['entity_id']??'').toString()+'\n'+(e['reason']??'').toString()),isThreeLine:true,trailing:Text((e['created_at']??'').toString().replaceFirst('T','\n').split('.').first,style:const TextStyle(fontSize:10)))),
    ],
  ]));
}


class DirectorOrdersPage extends StatefulWidget {
  const DirectorOrdersPage({super.key});
  @override State<DirectorOrdersPage> createState() => _DirectorOrdersPageState();
}

class _DirectorOrdersPageState extends State<DirectorOrdersPage> {
  double numVal(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse((value ?? '').toString().trim()) ?? 0.0;
  }

  final db = Supabase.instance.client;
  bool loading = true, busy = false;
  String? error;
  bool showCleared = false;
  List<Map<String,dynamic>> orders = [];
  Map<String,String> customerNames = {};
  Map<String,double> paidByOrder = {};
  Map<String,String> paymentStatusByOrder = {};

  bool isCleared(Map<String,dynamic> row) {
    final status = (row['status'] ?? '').toString().toLowerCase();
    return const {'delivered','completed','fulfilled'}.contains(status);
  }

  Future<void> load() async {
    if (mounted) setState(() { loading = true; error = null; });
    try {
      final results = await Future.wait<dynamic>([
        db.from('marketplace_purchase_requests')
          .select('id,buyer_customer_id,quantity,unit_price_kes,line_total_kes,status,created_at,listing:marketplace_listings(product_name,unit)')
          .order('created_at', ascending: false),
        db.from('customer_product_requests')
          .select('id,customer_id,quantity_requested,quantity_unit,line_total_kes,status,created_at,products(name),branches(name)')
          .order('created_at', ascending: false),
        db.from('sales_orders')
          .select('id,order_number,customer_id,status,total_amount,created_at,delivery_address,payment_mode')
          .order('created_at', ascending: false),
        db.from('customers').select('id,full_name'),
        db.from('customer_payments')
          .select('order_id,amount,status,method,provider_reference')
          .not('order_id', 'is', null),
      ]);
      final names = <String,String>{};
      for (final c in List<Map<String,dynamic>>.from(results[3])) {
        names[c['id'].toString()] = (c['full_name'] ?? 'Customer').toString();
      }
      final paid = <String,double>{};
      final paymentStates = <String,String>{};
      for (final p in List<Map<String,dynamic>>.from(results[4])) {
        final id = p['order_id']?.toString();
        if (id == null) continue;
        if ((p['status'] ?? '').toString() == 'verified') {
          paid[id] = (paid[id] ?? 0) + numVal(p['amount']);
        }
        paymentStates[id] = (p['status'] ?? 'pending').toString();
      }
      final combined = <Map<String,dynamic>>[];
      for (final r in List<Map<String,dynamic>>.from(results[0])) {
        final listing = (r['listing'] as Map?)?.cast<String,dynamic>() ?? {};
        combined.add({
          ...r, '_source':'marketplace_purchase_requests',
          '_title':(listing['product_name'] ?? 'Marketplace order').toString(),
          '_quantity':'${r['quantity'] ?? ''} ${listing['unit'] ?? ''}',
          '_amount':numVal(r['line_total_kes']),
          '_customer_id':r['buyer_customer_id'],
          '_reference':'MP-${r['id'].toString().substring(0,8).toUpperCase()}',
        });
      }
      for (final r in List<Map<String,dynamic>>.from(results[1])) {
        final product = (r['products'] as Map?)?.cast<String,dynamic>() ?? {};
        final branch = (r['branches'] as Map?)?.cast<String,dynamic>() ?? {};
        combined.add({
          ...r, '_source':'customer_product_requests',
          '_title':(product['name'] ?? 'TAJIR product order').toString(),
          '_quantity':'${r['quantity_requested'] ?? ''} ${r['quantity_unit'] ?? ''}',
          '_amount':numVal(r['line_total_kes']),
          '_customer_id':r['customer_id'],
          '_reference':'TP-${r['id'].toString().substring(0,8).toUpperCase()}',
          '_extra':(branch['name'] ?? 'TAJIR branch').toString(),
        });
      }
      for (final r in List<Map<String,dynamic>>.from(results[2])) {
        combined.add({
          ...r, '_source':'sales_orders',
          '_title':'Sales order ${r['order_number'] ?? ''}',
          '_quantity':'',
          '_amount':numVal(r['total_amount']),
          '_customer_id':r['customer_id'],
          '_reference':(r['order_number'] ?? r['id']).toString(),
        });
      }
      combined.sort((a,b) => DateTime.tryParse((b['created_at'] ?? '').toString())?.compareTo(
        DateTime.tryParse((a['created_at'] ?? '').toString()) ?? DateTime.fromMillisecondsSinceEpoch(0)
      ) ?? 0);
      if (mounted) setState(() {
        orders = combined;
        customerNames = names;
        paidByOrder = paid;
        paymentStatusByOrder = paymentStates;
      });
    } catch (e) {
      if (mounted) setState(() => error = friendlyError(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> editOrder(Map<String,dynamic> row) async {
    final source = row['_source'].toString();
    final quantity = TextEditingController(text: source == 'marketplace_purchase_requests'
        ? (row['quantity'] ?? '').toString()
        : (row['quantity_requested'] ?? '').toString());
    final price = TextEditingController(text: source == 'marketplace_purchase_requests'
        ? (row['unit_price_kes'] ?? '').toString()
        : source == 'customer_product_requests'
            ? (row['unit_price_per_kg'] ?? '').toString()
            : '');
    final delivery = TextEditingController(text: (row['delivery_address'] ?? '').toString());
    final note = TextEditingController(text: (row['message'] ?? row['note'] ?? '').toString());
    final result = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Edit order'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (source != 'sales_orders') ...[
          TextField(controller: quantity, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Quantity')),
          if (source != 'customer_product_requests')
            TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Unit price (KES)')),
          TextField(controller: note, maxLines: 2, decoration: const InputDecoration(labelText: 'Order note')),
        ] else
          TextField(controller: delivery, maxLines: 2, decoration: const InputDecoration(labelText: 'Delivery address')),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save changes')),
      ],
    ));
    if (result != true) return;
    try {
      final changes = <String,dynamic>{};
      if (source == 'marketplace_purchase_requests') {
        final q = double.tryParse(quantity.text.trim());
        final p = double.tryParse(price.text.trim());
        if (q == null || q <= 0 || p == null || p < 0) throw const FormatException('Enter a valid quantity and unit price.');
        changes.addAll({'quantity': q, 'unit_price_kes': p, 'line_total_kes': q * p, 'message': note.text.trim()});
      } else if (source == 'customer_product_requests') {
        final q = double.tryParse(quantity.text.trim());
        if (q == null || q <= 0) throw const FormatException('Enter a valid quantity.');
        final unit = (row['quantity_unit'] ?? 'KG').toString().toUpperCase();
        final kg = unit == 'BAG' ? q * kgPerBag : q;
        final pricePerKg = numVal(row['unit_price_per_kg']);
        changes.addAll({'quantity_requested': q, 'quantity_kg': kg, 'line_total_kes': kg * pricePerKg, 'note': note.text.trim()});
      } else {
        changes['delivery_address'] = delivery.text.trim();
      }
      await db.from(source).update(changes).eq('id', row['id']);
      await load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Order details updated.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not edit order: ${friendlyError(e)}')));
    } finally {
      quantity.dispose(); price.dispose(); delivery.dispose(); note.dispose();
    }
  }

  Future<void> cancelOrder(Map<String,dynamic> row) async {
    if (isCleared(row) || numVal(paidByOrder[row['id'].toString()]) > 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Paid or completed orders cannot be cancelled here. Keep their financial history intact.')));
      return;
    }
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Cancel this order?'),
      content: const Text('The order will be marked cancelled. Its record and linked payment history will be retained; nothing is permanently deleted.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep order')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Cancel order')),
      ],
    ));
    if (ok != true) return;
    await updateStatus(row, 'cancelled');
  }

  Future<void> permanentlyDeleteCancelledOrder(Map<String,dynamic> row) async {
    if ((row['status'] ?? '').toString().toLowerCase() != 'cancelled') return;
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Permanently delete cancelled order?'),
      content: const Text('TAJIR will check for linked payments, sales, delivery, refund or item records first. Orders with linked financial or fulfilment records will be retained. Deletion is recorded in the audit trail.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep order')),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.red),
          onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete permanently')),
      ],
    ));
    if (ok != true || !mounted) return;
    setState(() => busy = true);
    try {
      await db.rpc('tajir_director_permanently_delete_cancelled_order', params: {
        'p_source_table': row['_source'].toString(), 'p_order_id': row['id'].toString(),
      });
      await load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cancelled order permanently deleted and audit trail updated.')));
    } catch (e) {
      final raw=e.toString().toLowerCase();
      final message=raw.contains('linked payment') || raw.contains('linked sale') || raw.contains('linked delivery') || raw.contains('linked refund') || raw.contains('linked item')
        ? 'This order has linked financial or fulfilment records and was retained to protect the audit trail.'
        : 'Could not permanently delete order: '+friendlyError(e);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> updateStatus(Map<String,dynamic> row, String status) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await db.from(row['_source'].toString()).update({'status':status}).eq('id', row['id']);
      await load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Order moved to ${status.replaceAll('_',' ')}.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update order: ${friendlyError(e)}')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  List<String> nextStatuses(Map<String,dynamic> row) {
    final status = (row['status'] ?? '').toString().toLowerCase();
    if (row['_source'] == 'sales_orders') {
      if (status == 'draft' || status == 'submitted') return ['confirmed','awaiting_payment'];
      if (status == 'awaiting_payment') return ['paid'];
      if (status == 'paid' || status == 'confirmed') return ['completed'];
      return [];
    }
    if (status == 'pending') {
      return row['_source'] == 'customer_product_requests'
        ? ['approved','cancelled']
        : ['accepted','cancelled'];
    }
    if (status == 'accepted' || status == 'approved') return ['processing','cancelled'];
    if (status == 'processing') return ['dispatched'];
    if (status == 'dispatched') return ['in_transit'];
    if (status == 'in_transit') return ['delivered'];
    return [];
  }

  @override void initState() { super.initState(); load(); }

  @override Widget build(BuildContext context) {
    final visible = orders.where((r) => isCleared(r) == showCleared).toList();
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Orders & delivery', style: TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
        const SizedBox(height:4),
        const Text('New orders are approved automatically and appear here for TAJIR to monitor. Move each order through processing, dispatch, transit and delivery. Delivered orders move to Cleared Orders.', style:TextStyle(color:Colors.black54)),
        CheckboxListTile(
          value: !showCleared,
          onChanged: (_) => setState(() => showCleared = false),
          title: const Text('Pending Orders', style:TextStyle(fontWeight:FontWeight.w600)),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
        ),
        CheckboxListTile(
          value: showCleared,
          onChanged: (_) => setState(() => showCleared = true),
          title: const Text('Cleared Orders', style:TextStyle(fontWeight:FontWeight.w600)),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
        ),
        if (loading) const LinearProgressIndicator(),
        if (error != null) Text(error!, style: const TextStyle(color:Colors.red)),
        if (!loading && visible.isEmpty) Padding(
          padding: const EdgeInsets.symmetric(vertical:24),
          child: Text(showCleared ? 'No delivered orders have been cleared yet.' : 'There are no pending orders.'),
        ),
        ...visible.map((r) {
          final customerId = (r['_customer_id'] ?? '').toString();
          final customer = customerNames[customerId] ?? 'Customer';
          final amount = numVal(r['_amount']);
          final orderId = r['id'].toString();
          final paid = paidByOrder[orderId] ?? 0;
          final paymentState = paymentStatusByOrder[orderId] ?? 'not recorded';
          final actions = nextStatuses(r);
          final source = r['_source'].toString();
          final status = (r['status'] ?? 'pending').toString();
          return Card(child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment:CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(r['_title'].toString(), style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16))),
                Chip(label:Text(status.replaceAll('_',' '))),
              ]),
              Text('Customer: $customer'),
              Text('Order: ${r['_reference']}'),
              if ((r['_quantity'] ?? '').toString().isNotEmpty) Text('Quantity: ${r['_quantity']}'),
              if ((r['_extra'] ?? '').toString().isNotEmpty) Text('Branch: ${r['_extra']}'),
              Text('Order total: KES ${amount.toStringAsFixed(2)}'),
              if (source == 'sales_orders') ...[
                Text('Verified payment: KES ${paid.toStringAsFixed(2)}'),
                Text('Payment record: ${paymentState.replaceAll('_',' ')}'),
                if ((r['payment_mode'] ?? '').toString().isNotEmpty) Text('Payment method: ${r['payment_mode']}'),
              ],
              if ((r['delivery_address'] ?? '').toString().isNotEmpty) Text('Delivery: ${r['delivery_address']}'),
              const SizedBox(height:8),
              if (!isCleared(r) && !['cancelled','declined'].contains(status.toLowerCase()))
                Wrap(alignment: WrapAlignment.end, spacing: 6, runSpacing: 4, children: [
                  OutlinedButton.icon(
                    onPressed: busy ? null : () => editOrder(r),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('Edit'),
                  ),
                  if (numVal(paidByOrder[orderId]) <= 0)
                    OutlinedButton.icon(
                      onPressed: busy ? null : () => cancelOrder(r),
                      icon: const Icon(Icons.cancel_outlined, size: 16),
                      label: const Text('Cancel order'),
                    ),
                  ...actions.map((next) => OutlinedButton(
                    onPressed:busy?null:()=>updateStatus(r,next),
                    child:Text(next.replaceAll('_',' ').toUpperCase()),
                  )),
                ]),
              if (!isCleared(r) && status.toLowerCase() == 'cancelled')
                Align(alignment: Alignment.centerRight, child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                  onPressed: busy ? null : () => permanentlyDeleteCancelledOrder(r),
                  icon: const Icon(Icons.delete_forever_outlined, size: 18),
                  label: const Text('Delete permanently'),
                )),
              if (showCleared) const Text('DELIVERED • CLEARED', style:TextStyle(color:brandGreen,fontWeight:FontWeight.bold)),
            ]),
          ));
        }),
      ]),
    );
  }
}

class ProductTraceabilityPage extends StatefulWidget {
  const ProductTraceabilityPage({super.key});
  @override
  State<ProductTraceabilityPage> createState() => _ProductTraceabilityPageState();
}

class _ProductTraceabilityPageState extends State<ProductTraceabilityPage> {
  final db = Supabase.instance.client;
  final serialController = TextEditingController();
  bool loading = false;
  String? error;
  String searchedSerial = '';
  final Map<String, List<Map<String, dynamic>>> records = {};

  @override
  void dispose() {
    serialController.dispose();
    super.dispose();
  }

  Future<void> searchSerial() async {
    final serial = serialController.text.trim();
    if (serial.isEmpty || loading) {
      if (serial.isEmpty) setState(() => error = 'Enter a product or batch serial number.');
      return;
    }
    setState(() {
      loading = true;
      error = null;
      searchedSerial = serial;
      records.clear();
    });
    try {
      final results = await Future.wait<dynamic>([
        db.from('stock_batches').select('*').eq('batch_code', serial),
        db.from('purchase_items').select('*').eq('product_serial', serial),
        db.from('purchase_costs').select('*').eq('product_serial', serial),
        db.from('sale_items').select('*').contains('product_serials', [serial]),
        db.from('customer_payments').select('*').contains('product_serials', [serial]),
        db.from('supplier_payments').select('*').contains('product_serials', [serial]),
        db.from('expenses').select('*').contains('product_serials', [serial]),
      ]);
      const keys = [
        'Stock batches',
        'Purchase records',
        'Purchase costs',
        'Sales',
        'Customer payments',
        'Supplier payments',
        'Expenses',
      ];
      for (var i = 0; i < keys.length; i++) {
        records[keys[i]] = List<Map<String, dynamic>>.from(results[i]);
      }
    } catch (e) {
      error = 'Could not retrieve the full serial history. ' + friendlyError(e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String _summary(Map<String, dynamic> row) {
    const preferred = [
      'batch_code', 'purchase_id', 'sale_id', 'quantity', 'received_quantity',
      'accepted_quantity', 'remaining_quantity', 'unit', 'amount',
      'landed_cost_total', 'buying_price_per_unit', 'unit_selling_price',
      'cost_type', 'description', 'status', 'method', 'payment_mode',
      'provider_reference', 'reference', 'purchase_date', 'payment_date',
      'received_at', 'incurred_at',
    ];
    final parts = <String>[];
    for (final key in preferred) {
      final value = row[key];
      if (value != null && value.toString().trim().isNotEmpty) {
        parts.add(key.replaceAll('_', ' ') + ': ' + value.toString());
      }
    }
    return parts.isEmpty ? 'Linked record • ' + (row['id'] ?? 'No reference').toString() : parts.join('  •  ');
  }

  Widget _section(String title, List<Map<String, dynamic>> rows) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title + ' (' + rows.length.toString() + ')', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          if (rows.isEmpty)
            const Padding(padding: EdgeInsets.only(top: 8), child: Text('No linked records found.', style: TextStyle(color: Colors.black54)))
          else
            ...rows.map((row) => ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.link, color: brandGreen),
              title: Text(_summary(row), style: const TextStyle(fontSize: 12)),
              subtitle: Text('Record ID: ' + (row['id'] ?? 'Not available').toString(), style: const TextStyle(fontSize: 10)),
            )),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      const Text('Product serial traceability', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      const SizedBox(height: 5),
      const Text('Search a stock batch serial to follow its purchase, associated costs, sale, customer receipts, supplier payments and expenses. This is a read-only Director view.'),
      const SizedBox(height: 14),
      TextField(
        controller: serialController,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => searchSerial(),
        decoration: InputDecoration(
          labelText: 'Product / batch serial number',
          hintText: 'Enter the exact serial or batch code',
          prefixIcon: const Icon(Icons.qr_code_2),
          border: const OutlineInputBorder(),
          suffixIcon: IconButton(
            tooltip: 'Search serial',
            onPressed: loading ? null : searchSerial,
            icon: const Icon(Icons.search),
          ),
        ),
      ),
      const SizedBox(height: 10),
      if (loading) const LinearProgressIndicator(),
      if (error != null) Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(error!, style: const TextStyle(color: Colors.red)),
      ),
      if (searchedSerial.isNotEmpty && !loading) ...[
        Text('History for: ' + searchedSerial, style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        ...records.entries.map((entry) => _section(entry.key, entry.value)),
        if (records.values.every((rows) => rows.isEmpty))
          const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('No records were found for this serial. Check the number and try again.'))),
      ],
    ],
  );
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override State<HomeShell> createState() => _HomeShellState();
}
class _HomeShellState extends State<HomeShell> {
  StreamSubscription<List<ConnectivityResult>>? connectivitySubscription;
  bool offlineMode = false;
  bool checkingUpdate = false;
  Map<String, dynamic>? availableUpdate;

  Future<void> checkUpdates({bool showCurrent = false}) async {
    if (checkingUpdate) return;
    if (mounted) setState(() => checkingUpdate = true);
    final found = await checkTajirUpdate();
    if (!mounted) return;
    setState(() { availableUpdate = found['status']=='available' ? found : null; checkingUpdate = false; });
    if (found['status'] == 'available') {
      showDialog<void>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('TAJIR update available'),
        content: Text('A newer version (${found['version']}) is ready. TAJIR will download it and open Android’s installer. Choose Update to replace the existing app; you should not need to uninstall or clear your data.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Later')),
          FilledButton.icon(onPressed: () async {
            Navigator.pop(ctx);
            try { await openTajirUpdate(found['url'].toString()); }
            catch (_) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open the update link. Please try again.'))); }
          }, icon: const Icon(Icons.download), label: const Text('Download and install')),
        ],
      ));
    } else if (showCurrent) {
      final message = found['status'] == 'current'
          ? 'TAJIR is up to date.'
          : (found['message'] ?? 'Could not check for updates.').toString();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  int index = 0;
  bool director = false;
  bool accountant = false;
  bool branchManager = false;
  bool accessLoaded = false;
  String? accessError;
  List<Widget> get pages {
    if (accountant && !director && !branchManager) {
      return [
        DashboardPage(onOpenItems: () => selectPage(1), onOpenFinancial: () => selectPage(2), onOpenHarvest: () => selectPage(3)),
        const StockPage(),
        const FinancialRecordsPage(),
        const TajirHarvestWorkspace(),
      ];
    }
    return [
      DashboardPage(onOpenTractor: () => selectPage(5), onOpenCustomers: () => selectPage(4), onOpenItems: () => selectPage(3), onOpenFinancial: () => selectPage(6), onOpenStaff: () => selectPage(7), onOpenPrices: () => selectPage(8), onOpenCustomRequests: () => selectPage(9), onOpenMarketplacePrices: () => selectPage(10), onOpenTractorRates: () => selectPage(11), onOpenOversight: () => selectPage(12), onOpenOrders: () => selectPage(13), onOpenHarvest: () => selectPage(pages.length - 1)),
      const PurchasePage(), const SalePage(), const StockPage(), const CustomersPage(), const TractorServicesPage(),
      if (director || accountant || branchManager) const FinancialRecordsPage(),
      if (director) const StaffAccountsPage(),
      if (director) const DirectorPriceManagementPage(),
      if (director) const DirectorCustomProductRequestsPage(),
      if (director) const DirectorMarketplacePricesPage(),
      if (director) const DirectorTractorRatesPage(),
      if (director) const DirectorMasterOversightPage(),
      if (director) const DirectorOrdersPage(),
      if (director) const ProductTraceabilityPage(),
      const TajirHarvestWorkspace(),
    ];
  }
  List<String> get labels => accountant && !director && !branchManager
    ? ['Dashboard','Stock','Financial Records']
    : ['Dashboard','Purchases','Sales','Stock','Customers','Tractor Services', if (director || accountant || branchManager) 'Financial Records', if (director) 'Staff & Accounts', if (director) 'Catalogue Prices', if (director) 'Custom Requests', if (director) 'Marketplace Prices', if (director) 'Tractor Rates', if (director) 'TAJIR Oversight', if (director) 'Orders', if (director) 'Product Traceability'];
  List<IconData> get icons => accountant && !director && !branchManager
    ? [Icons.dashboard,Icons.inventory_2,Icons.account_balance]
    : [Icons.dashboard,Icons.add_shopping_cart,Icons.point_of_sale,Icons.inventory_2,Icons.people,Icons.agriculture, if (director || accountant || branchManager) Icons.account_balance, if (director) Icons.manage_accounts, if (director) Icons.price_change_outlined, if (director) Icons.fact_check_outlined, if (director) Icons.storefront_outlined, if (director) Icons.agriculture, if (director) Icons.admin_panel_settings, if (director) Icons.receipt_long, if (director) Icons.qr_code_2];
  @override void initState() {
    super.initState();
    loadAccess();
    _refreshConnectivity();
    connectivitySubscription = Connectivity().onConnectivityChanged.listen((states) {
      if (mounted) setState(() => offlineMode = !states.any((v) => v != ConnectivityResult.none));
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => checkUpdates());
  }
  Future<void> _refreshConnectivity() async {
    try {
      final states = await Connectivity().checkConnectivity();
      if (mounted) setState(() => offlineMode = !states.any((v) => v != ConnectivityResult.none));
    } catch (_) {}
  }
  @override void dispose() {
    connectivitySubscription?.cancel();
    super.dispose();
  }
  Future<void> loadAccess() async {
    try {
      final client = Supabase.instance.client;
      final user = client.auth.currentUser;
      if (user == null) throw StateError('Your session has expired. Please sign in again.');
      // Read role assignments and role catalogue separately. This avoids a
      // fragile nested PostgREST relationship lookup blocking the main TAJIR
      // dashboard when the embedded relationship cannot be resolved.
      final assignments = await client.from('user_role_assignments')
        .select('role_id,is_active')
        .eq('user_id', user.id)
        .eq('is_active', true);
      final roleIds = assignments.map((r) => r['role_id'].toString()).toSet().toList();
      final roles = roleIds.isEmpty
        ? <Map<String,dynamic>>[]
        : List<Map<String,dynamic>>.from(await client.from('app_roles')
            .select('id,code').inFilter('id', roleIds));
      final codes = roles.map((r) => (r['code'] ?? '').toString()).toSet();
      final allowed = codes.contains('director');
      final finance = codes.contains('accountant');
      final manager = codes.contains('branch_manager');
      if (mounted) setState(() {
        director = allowed; accountant = finance; branchManager = manager;
        accessError = null; accessLoaded = true; index = 0;
      });
    } catch (e) {
      if (mounted) setState(() {
        director = false; accountant = false; branchManager = false;
        accessError = friendlyError(e);
        accessLoaded = true; index = 0;
      });
    }
  }
  void selectPage(int value) { if (value >= 0 && value < pages.length) setState(() => index = value); }
  void openMoreMenu() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.8,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Text('MORE', style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.1)),
              ),
              const Divider(),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 4),
                child: Text('HARVEST GUARD', style: TextStyle(fontWeight: FontWeight.w700, color: brandGreen, letterSpacing: 1.0)),
              ),
              ListTile(
                leading: const Icon(Icons.agriculture_rounded, color: brandGreen),
                title: const Text('Farm Management & Harvest'),
                subtitle: const Text('Farm profiles, field records and harvest workspace'),
                selected: index == pages.length - 1,
                onTap: () { Navigator.pop(sheetContext); selectPage(pages.length - 1); },
              ),
              if (!director && branchManager) ...[
                ListTile(
                  leading: const Icon(Icons.people),
                  title: const Text('Customers'),
                  selected: index == 4,
                  onTap: () { Navigator.pop(sheetContext); selectPage(4); },
                ),
                ListTile(
                  leading: const Icon(Icons.agriculture),
                  title: const Text('Tractor Services'),
                  selected: index == 5,
                  onTap: () { Navigator.pop(sheetContext); selectPage(5); },
                ),
              ],
              if (director || accountant || branchManager) ListTile(
                leading: const Icon(Icons.account_balance),
                title: const Text('Financial Records'),
                selected: index == 6,
                onTap: () { Navigator.pop(sheetContext); selectPage(6); },
              ),
              if (director) ...[
                const Divider(),
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, 4),
                  child: Text('ADMINISTRATION', style: TextStyle(fontWeight: FontWeight.w600, color: Colors.black54)),
                ),
                ListTile(leading: const Icon(Icons.agriculture), title: const Text('Tractor Services'), selected: index == 5, onTap: () { Navigator.pop(sheetContext); selectPage(5); }),
                ListTile(leading: const Icon(Icons.manage_accounts), title: const Text('Staff & Accounts'), selected: index == 7, onTap: () { Navigator.pop(sheetContext); selectPage(7); }),
                ListTile(leading: const Icon(Icons.price_change_outlined), title: const Text('Catalogue Prices'), selected: index == 8, onTap: () { Navigator.pop(sheetContext); selectPage(8); }),
                ListTile(leading: const Icon(Icons.fact_check_outlined), title: const Text('Custom Requests'), selected: index == 9, onTap: () { Navigator.pop(sheetContext); selectPage(9); }),
                ListTile(leading: const Icon(Icons.storefront_outlined), title: const Text('Marketplace Prices'), selected: index == 10, onTap: () { Navigator.pop(sheetContext); selectPage(10); }),
                ListTile(leading: const Icon(Icons.agriculture_outlined), title: const Text('Tractor Service Rates'), selected: index == 11, onTap: () { Navigator.pop(sheetContext); selectPage(11); }),
                ListTile(leading: const Icon(Icons.admin_panel_settings), title: const Text('TAJIR Oversight'), selected: index == 12, onTap: () { Navigator.pop(sheetContext); selectPage(12); }),
                ListTile(leading: const Icon(Icons.receipt_long), title: const Text('Orders'), selected: index == 13, onTap: () { Navigator.pop(sheetContext); selectPage(13); }),
                ListTile(leading: const Icon(Icons.qr_code_2), title: const Text('Product Traceability'), selected: index == 14, onTap: () { Navigator.pop(sheetContext); selectPage(14); }),
              ],
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
  @override Widget build(BuildContext context) {
    if (!accessLoaded) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (accessError != null) return const AccountAccessIssuePage();
    final wide = MediaQuery.of(context).size.width >= 600;
    return Scaffold(
      appBar: AppBar(
        title: const Text('TAJIR AFRIQON'),
        actions: [
          // Keep update access visible on the main dashboard instead of hiding
          // it inside the overflow menu. Users can check and install without
          // navigating through More.
          TextButton.icon(
            onPressed: checkingUpdate ? null : () => checkUpdates(showCurrent: true),
            icon: checkingUpdate
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.system_update_alt),
            label: Text(checkingUpdate ? 'Checking…' : 'Update'),
          ),
          PopupMenuButton<String>(
            tooltip: 'More options',
            icon: const Icon(Icons.more_vert),
            onSelected: (value) {
              if (value == 'update') {
                checkUpdates(showCurrent: true);
              } else if (value == 'security') {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const AccountSecurityPage()),
                );
              } else if (value == 'signout') {
                showDialog<void>(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    title: const Text('Sign out of TAJIR?'),
                    content: const Text('You can sign in again using your registered phone number and PIN.'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('Cancel'),
                      ),
                      FilledButton.icon(
                        onPressed: () {
                          Navigator.pop(dialogContext);
                          Supabase.instance.client.auth.signOut();
                        },
                        icon: const Icon(Icons.logout),
                        label: const Text('Sign out'),
                      ),
                    ],
                  ),
                );
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem<String>(
                value: 'update',
                enabled: !checkingUpdate,
                child: Row(
                  children: [
                    Icon(checkingUpdate ? Icons.hourglass_top : Icons.system_update_outlined),
                    const SizedBox(width: 12),
                    Text(checkingUpdate ? 'Checking for updates…' : 'Check for updates'),
                  ],
                ),
              ),
              const PopupMenuItem<String>(
                value: 'security',
                child: Row(
                  children: [
                    Icon(Icons.lock_reset_outlined),
                    SizedBox(width: 12),
                    Text('Account security'),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem<String>(
                value: 'signout',
                child: Row(
                  children: [
                    Icon(Icons.logout),
                    SizedBox(width: 12),
                    Text('Sign out'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(children: [
        if (offlineMode)
          Container(
            width: double.infinity,
            color: Colors.orange.shade100,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: const Row(children: [
              Icon(Icons.wifi_off, size: 18, color: Colors.deepOrange),
              SizedBox(width: 8),
              Expanded(child: Text('Offline mode: saved catalogue and approved prices may be viewed. New transactions and server updates need internet.', style: TextStyle(fontSize: 12))),
            ]),
          ),
        const TajirDirectorContacts(),
        Expanded(child: Row(children: [
          if (wide) Container(
            width: 104,
            color: const Color(0xFF123F2D),
            child: NavigationRail(
              backgroundColor: const Color(0xFF123F2D),
              minWidth: 76,
              minExtendedWidth: 104,
              groupAlignment: -0.88,
              selectedIndex: index,
              onDestinationSelected: selectPage,
              labelType: NavigationRailLabelType.none,
              unselectedIconTheme: const IconThemeData(color: Color(0xFFD8E7DC), size: 27),
              selectedIconTheme: const IconThemeData(color: Colors.white, size: 27),
              leading: Padding(
                padding: const EdgeInsets.fromLTRB(8, 18, 8, 22),
                child: Container(
                  width: 76, height: 76,
                  decoration: BoxDecoration(color: const Color(0xFF1E5A40), borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFF47785C))),
                  child: const Icon(Icons.agriculture_rounded, color: Color(0xFFFFD66B), size: 39),
                ),
              ),
              destinations: List.generate(labels.length, (i) => NavigationRailDestination(
                icon: Tooltip(message: labels[i], child: Icon(icons[i])),
                selectedIcon: Tooltip(message: labels[i], child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFF286B49), borderRadius: BorderRadius.circular(15)),
                  child: Icon(icons[i], color: Colors.white),
                )),
                label: Text(labels[i]),
              )),
            ),
          ),
          Expanded(child: IndexedStack(index: index, children: pages)),
        ])),
      ]),
      bottomNavigationBar: wide ? null : NavigationBar(
        // Tractor Services is a primary destination, not buried in More.
        selectedIndex: accountant && !director && !branchManager
            ? index
            : director
                ? (index == 0 ? 0 : index == 1 ? 1 : index == 4 ? 2 : index == 2 ? 3 : index == 3 ? 4 : index == 5 ? 5 : 6)
                : (index == 5 ? 4 : index < 4 ? index : 5),
        onDestinationSelected: accountant && !director && !branchManager
            ? selectPage
            : director
                ? (v) {
                    if (v == 5) {
                      selectPage(5);
                    } else if (v == 6) {
                      openMoreMenu();
                    } else {
                      selectPage(const [0, 1, 4, 2, 3][v]);
                    }
                  }
                : (v) {
                    if (v == 4) {
                      selectPage(5);
                    } else if (v == 5) {
                      openMoreMenu();
                    } else {
                      selectPage(v);
                    }
                  },
        destinations: accountant && !director && !branchManager ? const [
          NavigationDestination(icon: Icon(Icons.dashboard), label: 'Dashboard'),
          NavigationDestination(icon: Icon(Icons.inventory_2), label: 'Stock'),
          NavigationDestination(icon: Icon(Icons.account_balance), label: 'Financials'),
        ] : director ? const [
          NavigationDestination(icon: Icon(Icons.dashboard), label: 'Dashboard'),
          NavigationDestination(icon: Icon(Icons.add_shopping_cart), label: 'Purchases'),
          NavigationDestination(icon: Icon(Icons.people), label: 'Customers'),
          NavigationDestination(icon: Icon(Icons.point_of_sale), label: 'Sales'),
          NavigationDestination(icon: Icon(Icons.inventory_2), label: 'Stock'),
          NavigationDestination(icon: Icon(Icons.agriculture), label: 'Tractor'),
          NavigationDestination(icon: Icon(Icons.more_horiz), label: 'More'),
        ] : const [
          NavigationDestination(icon: Icon(Icons.dashboard), label: 'Dashboard'),
          NavigationDestination(icon: Icon(Icons.add_shopping_cart), label: 'Purchases'),
          NavigationDestination(icon: Icon(Icons.point_of_sale), label: 'Sales'),
          NavigationDestination(icon: Icon(Icons.inventory_2), label: 'Stock'),
          NavigationDestination(icon: Icon(Icons.agriculture), label: 'Tractor'),
          NavigationDestination(icon: Icon(Icons.more_horiz), label: 'More'),
        ],
      ),
    );
  }
}

void _noDashboardAction() {}

class DashboardPage extends StatefulWidget {
  final VoidCallback? onOpenTractor;
  final VoidCallback? onOpenCustomers;
  final VoidCallback? onOpenItems;
  final VoidCallback? onOpenFinancial;
  final VoidCallback? onOpenStaff;
  final VoidCallback? onOpenPrices;
  final VoidCallback? onOpenCustomRequests;
  final VoidCallback? onOpenMarketplacePrices;
  final VoidCallback? onOpenTractorRates;
  final VoidCallback? onOpenOversight;
  final VoidCallback? onOpenOrders;
  final VoidCallback? onOpenHarvest;
  const DashboardPage({super.key, this.onOpenTractor, this.onOpenCustomers, this.onOpenItems, this.onOpenFinancial, this.onOpenStaff, this.onOpenPrices, this.onOpenCustomRequests, this.onOpenMarketplacePrices, this.onOpenTractorRates, this.onOpenOversight, this.onOpenOrders, this.onOpenHarvest});
  @override State<DashboardPage> createState() => _DashboardPageState();
}
class _DashboardPageState extends State<DashboardPage> {
  String role = 'Loading role…';
  List<Map<String,dynamic>> stock = [], branches = [], pendingRequests = [];
  String? error, selectedBranch;
  bool director = false, accountant = false, branchManager = false;
  @override void initState() { super.initState(); load(); }

  Future<void> load() async {
    try {
      final db = Supabase.instance.client;
      final userId = db.auth.currentUser!.id;
      final p = await db.from('profiles').select('display_name').eq('id', userId).single();
      final assigned = await db.from('user_role_assignments').select('app_roles(name,code)').eq('user_id', userId).eq('is_active', true);
      final roleData = assigned.isNotEmpty ? assigned.first['app_roles'] : null;
      final roleName = roleData is Map ? (roleData['name'] ?? roleData['code'] ?? 'User').toString() : 'User';
      director = assigned.any((r) => r['app_roles'] is Map && (r['app_roles'] as Map)['code']=='director');
      accountant = assigned.any((r) => r['app_roles'] is Map && (r['app_roles'] as Map)['code']=='accountant');
      branchManager = assigned.any((r) => r['app_roles'] is Map && (r['app_roles'] as Map)['code']=='branch_manager');
      final s = await db.rpc('get_stock_balances');
      final branchRows = await db.from('branches').select('id,code,name').eq('is_active',true).order('name');
      branches=List<Map<String,dynamic>>.from(branchRows);
      if(selectedBranch==null||!branches.any((b)=>b['id'].toString()==selectedBranch))selectedBranch=branches.isEmpty?null:branches.first['id'].toString();
      if(director){final q=await db.from('branch_requests').select('id,proposed_name,proposed_code,address,notes').eq('status','pending').order('created_at');pendingRequests=List<Map<String,dynamic>>.from(q);}
      if(mounted)setState(() { role = '${p['display_name'] ?? 'User'} • $roleName'; stock = List<Map<String,dynamic>>.from(s); });
    } catch(e) { if(mounted)setState(() => error = friendlyError(e)); }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: load,
    child: LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 520;
      final metricCards = <Widget>[
        _dashboardMetric('Marketplace listings', stock.length.toString(), 'Across trade categories', Icons.inventory_2_rounded),
        _dashboardMetric('Tractor requests', 'View', 'Service bookings and jobs', Icons.agriculture_rounded),
        _dashboardMetric('Farm records', 'Open', 'Activities, costs and harvest', Icons.eco_rounded),
        _dashboardMetric('Business tools', 'Ready', 'Track sales and costs', Icons.account_balance_wallet_outlined),
      ];
      final actions = <Widget>[
        _dashboardAction('Buy or sell produce', 'Cereals, inputs and farm supplies', Icons.storefront_rounded, const Color(0xFFFFF4DE), const Color(0xFF9A6A22), widget.onOpenItems),
        _dashboardAction('Book a tractor', 'Plough, harrow, spray and transport', Icons.agriculture_rounded, const Color(0xFFEAF4EC), brandGreen, widget.onOpenTractor),
        _dashboardAction('Manage a farm', 'Activities, costs and crop progress', Icons.assignment_rounded, const Color(0xFFEAF4EC), brandGreen, widget.onOpenHarvest),
        _dashboardAction('Explore harvest', 'Yield, sales and seasonal planning', Icons.grass_rounded, const Color(0xFFFFF4DE), const Color(0xFF9A6A22), widget.onOpenHarvest),
        _dashboardAction('Business tools', 'Sales, expenses and financial records', Icons.account_balance_wallet_outlined, const Color(0xFFEAF4EC), brandGreen, widget.onOpenFinancial),
        _dashboardAction('TAJIR support', 'Accounts, help and contact options', Icons.support_agent_rounded, const Color(0xFFFFF4DE), const Color(0xFF9A6A22), widget.onOpenOversight),
      ];
      return ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
        children: [
          GridView.count(
            crossAxisCount: wide ? 2 : 1,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 12, mainAxisSpacing: 12,
            childAspectRatio: wide ? 2.05 : 3.15,
            children: metricCards,
          ),
          const SizedBox(height: 30),
          const Text('YOUR DAILY FIELD DESK', style: TextStyle(fontSize: 11, color: Color(0xFF9AA69C), fontWeight: FontWeight.w900, letterSpacing: 2.0)),
          const SizedBox(height: 10),
          const Text('What would you like to do?', style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900, color: Color(0xFF203D2D))),
          const SizedBox(height: 16),
          GridView.count(
            crossAxisCount: wide ? 2 : 1,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 12, mainAxisSpacing: 12,
            childAspectRatio: wide ? 2.0 : 3.0,
            children: actions,
          ),
          const SizedBox(height: 20),
          _dashboardSectionCard(
            title: 'Recent tractor requests',
            actionLabel: 'View all',
            onAction: widget.onOpenTractor,
            child: Column(children: [
              _dashboardPreviewRow(Icons.agriculture_rounded, 'Tractor service bookings', 'View requests, locations and job status', 'Open', widget.onOpenTractor),
              const Divider(height: 1, indent: 64),
              _dashboardPreviewRow(Icons.map_outlined, 'Land measurement', 'Measure and register farm boundaries', 'Open', widget.onOpenHarvest),
            ]),
          ),
          const SizedBox(height: 18),
          _dashboardSectionCard(
            title: 'Marketplace highlights',
            actionLabel: 'Open market',
            onAction: widget.onOpenItems,
            child: Column(children: [
              if (stock.isEmpty)
                const Padding(padding: EdgeInsets.all(14), child: Text('Your marketplace listings will appear here when available.', style: TextStyle(color: Colors.black54))),
              ...stock.take(3).map((item) => _dashboardPreviewRow(
                Icons.grain_rounded,
                (item['product_name'] ?? item['name'] ?? item['item_name'] ?? 'Farm product').toString(),
                (item['branch_name'] ?? item['branch'] ?? 'TAJIR marketplace').toString(),
                (item['selling_price'] ?? item['price'] ?? '').toString().isEmpty ? 'Ask seller' : 'KSh ${item['selling_price'] ?? item['price']}',
                widget.onOpenItems,
              )),
            ]),
          ),
          if (director && pendingRequests.isNotEmpty) ...[
            const SizedBox(height: 12),
            Card(child: ListTile(
              leading: const CircleAvatar(backgroundColor: Color(0xFFFFF4DE), child: Icon(Icons.pending_actions_rounded, color: Color(0xFF9A6A22))),
              title: const Text('Branch requests awaiting review'),
              subtitle: Text('${pendingRequests.length} request(s) need director attention.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: widget.onOpenStaff,
            )),
          ],
          if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Colors.red))),
          const SizedBox(height: 16),
          Text(role, style: const TextStyle(color: Colors.black38, fontSize: 11)),
        ],
      );
    }),
  );

  Widget _dashboardSectionCard({required String title, required String actionLabel, required VoidCallback? onAction, required Widget child}) => Card(
    elevation: 0, color: Colors.white,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: Color(0xFFE7EAE4))),
    child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFF30483A)))),
        TextButton.icon(onPressed: onAction, icon: const Icon(Icons.north_east_rounded, size: 16), label: Text(actionLabel)),
      ]),
      const Divider(height: 18),
      child,
    ])),
  );

  Widget _dashboardPreviewRow(IconData icon, String title, String subtitle, String trailing, VoidCallback? onTap) => ListTile(
    contentPadding: EdgeInsets.zero,
    onTap: onTap,
    leading: Container(width: 48, height: 48, decoration: BoxDecoration(color: const Color(0xFFEAF2EB), borderRadius: BorderRadius.circular(14)), child: Icon(icon, color: const Color(0xFF47785C), size: 24)),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF34483B)), maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(subtitle, style: const TextStyle(fontSize: 12, color: Colors.black54), maxLines: 2, overflow: TextOverflow.ellipsis),
    trailing: Text(trailing, style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF42684F), fontSize: 12)),
  );

  Widget _dashboardMetric(String title, String value, String subtitle, IconData icon) => Card(
    elevation: 0, color: Colors.white,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(19), side: const BorderSide(color: Color(0xFFE7EAE4))),
    child: Padding(padding: const EdgeInsets.all(15), child: Row(children: [
      Container(width: 52, height: 52, decoration: BoxDecoration(color: const Color(0xFFEDF3EE), borderRadius: BorderRadius.circular(17)), child: Icon(icon, color: const Color(0xFF47785C), size: 26)),
      const SizedBox(width: 13),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
        Text(title, style: const TextStyle(fontSize: 12, color: Colors.black54), maxLines: 1, overflow: TextOverflow.ellipsis),
        Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Color(0xFF244B36))),
        Text(subtitle, style: const TextStyle(fontSize: 11, color: Colors.black45), maxLines: 2, overflow: TextOverflow.ellipsis),
      ])),
    ])),
  );

  Widget _dashboardAction(String title, String subtitle, IconData icon, Color tint, Color iconColor, VoidCallback? onTap) => Card(
    elevation: 0, color: Colors.white,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(19), side: const BorderSide(color: Color(0xFFE7EAE4))),
    child: InkWell(borderRadius: BorderRadius.circular(19), onTap: onTap ?? _noDashboardAction,
      child: Padding(padding: const EdgeInsets.all(15), child: Row(children: [
        Container(width: 52, height: 52, decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(16)), child: Icon(icon, color: iconColor, size: 27)),
        const SizedBox(width: 13),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Color(0xFF34483B)), maxLines: 2, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 4),
          Text(subtitle, style: const TextStyle(fontSize: 11, color: Colors.black54, height: 1.25), maxLines: 2, overflow: TextOverflow.ellipsis),
        ])),
      ])),
    ),
  );
}

class StaffAccountsPage extends StatefulWidget {
  const StaffAccountsPage({super.key});
  @override State<StaffAccountsPage> createState() => _StaffAccountsPageState();
}

class _StaffAccountsPageState extends State<StaffAccountsPage> {
  bool loading = true;
  String error = '';
  List<Map<String, dynamic>> accounts = [];

  @override void initState() { super.initState(); load(); }

  Future<void> load() async {
    if (mounted) setState(() { loading = true; error = ''; });
    try {
      final db = Supabase.instance.client;
      final roles = await db.from('user_role_assignments')
        .select('user_id,is_active,app_roles(name,code)')
        .eq('is_active', true);
      final profiles = await db.from('profiles').select('id,display_name,phone,status,created_at').order('display_name');
      // Customer records are a separate directory from staff role assignments.
      // Include active customer profiles here so director account oversight does
      // not depend on a customer having a separate active app-role assignment.
      final customerRows = await db.from('customers')
        .select('profile_id,full_name,phone,customer_type,active,deleted_at')
        .isFilter('deleted_at', null);
      final names = <String, String>{
        for (final p in List<Map<String, dynamic>>.from(profiles))
          p['id'].toString(): (p['display_name'] ?? 'Unnamed account').toString()
      };
      final grouped = <String, List<String>>{};
      final groupedCodes = <String, List<String>>{};
      for (final row in List<Map<String, dynamic>>.from(roles)) {
        final id = row['user_id']?.toString() ?? '';
        if (id.isEmpty) continue;
        final role = row['app_roles'];
        final label = role is Map ? (role['name'] ?? role['code'] ?? 'Assigned role').toString() : 'Assigned role';
        grouped.putIfAbsent(id, () => <String>[]).add(label);
        final code = role is Map ? (role['code'] ?? '').toString() : '';
        if (code.isNotEmpty) groupedCodes.putIfAbsent(id, () => <String>[]).add(code);
      }
      for (final customer in List<Map<String,dynamic>>.from(customerRows)) {
        final id = customer['profile_id']?.toString() ?? '';
        if (id.isEmpty) continue;
        grouped.putIfAbsent(id, () => <String>[]).add('Customer');
        groupedCodes.putIfAbsent(id, () => <String>[]).add('customer');
      }
      final result = grouped.entries.map((entry) => <String, dynamic>{
        'user_id': entry.key,
        'name': names[entry.key] ?? 'Profile name unavailable',
        'roles': entry.value.toSet().toList()..sort(),
        'role_codes': (groupedCodes[entry.key] ?? <String>[]).toSet().toList()..sort(),
        'phone': List<Map<String,dynamic>>.from(profiles).firstWhere((p)=>p['id'].toString()==entry.key,orElse:()=>{})['phone'],
        'status': List<Map<String,dynamic>>.from(profiles).firstWhere((p)=>p['id'].toString()==entry.key,orElse:()=>{})['status'],
        'created_at': List<Map<String,dynamic>>.from(profiles).firstWhere((p)=>p['id'].toString()==entry.key,orElse:()=>{})['created_at'],
      }).toList()..sort((a,b) => a['name'].toString().compareTo(b['name'].toString()));
      if (mounted) setState(() => accounts = result);
    } catch (e) {
      if (mounted) setState(() => error = 'Could not load the staff directory: ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> openStaffRoleDashboard(BuildContext pageContext,String profileId,String roleCode) async {
    final roleNames=<String,String>{'customer':'Client','worker':'Worker','tractor_owner':'Tractor Owner','driver':'Driver','mechanic':'Mechanic','auto_spares_owner':'Auto-spares Owner'};
    final roleName=roleNames[roleCode];
    if(roleName==null)return;
    final Widget page;
    if(roleCode=='customer'){
      page=CustomerPortalPage(profileIdOverride:profileId,adminPreview:true);
    }else if(roleCode=='worker'){
      page=WorkerWorkspacePage(profileIdOverride:profileId,adminPreview:true);
    }else{
      page=RoleWorkspacePage(roleCode:roleCode,roleName:roleName,profileIdOverride:profileId,adminPreview:true);
    }
    await Navigator.of(pageContext).push(MaterialPageRoute<void>(builder:(_)=>page));
    if(mounted)await load();
  }

  Future<void> inspectStaffAccount(Map<String,dynamic> account) async {
    final db=Supabase.instance.client;
    final id=account['user_id'].toString();
    try {
      // Load each oversight section independently so one optional query cannot
      // prevent the director from opening the selected account.
      final unavailableSections=<String>[];
      Future<dynamic> safeSection(String label, Future<dynamic> Function() request) async {
        try { return await request(); }
        catch(e) {
          unavailableSections.add(label);
          debugPrint('TAJIR account section "$label" unavailable: $e');
          return <dynamic>[];
        }
      }
      final results=await Future.wait<dynamic>([
        safeSection('Linked activity',()=>db.rpc('tajir_director_get_account_activity',params:{'p_profile_id':id})),
        safeSection('Account activity log',()=>db.from('audit_logs').select('id,action,entity_table,reason,created_at')
          .eq('actor_user_id',id).order('created_at',ascending:false).limit(50)),
        safeSection('Profile change history',()=>db.from('audit_logs').select('id,action,entity_table,reason,created_at')
          .eq('entity_table','profiles').eq('entity_id',id)
          .order('created_at',ascending:false).limit(30)),
        safeSection('Branch assignments',()=>db.from('user_branch_assignments').select('branch_id,assigned_at,ended_at,branches(name)')
          .eq('user_id',id).order('assigned_at',ascending:false)),
      ]);
      final activity=List<Map<String,dynamic>>.from(results[0]);
      final events=List<Map<String,dynamic>>.from(results[1]);
      final changes=List<Map<String,dynamic>>.from(results[2]);
      final branches=List<Map<String,dynamic>>.from(results[3]);
      Future<void> manageBranchAssignment(BuildContext pageContext) async {
        try {
          final available=await db.from('branches').select('id,code,name').eq('is_active',true).order('name');
          final options=List<Map<String,dynamic>>.from(available);
          final current=await db.from('user_branch_assignments').select('id,branch_id')
            .eq('user_id',id).isFilter('ended_at',null).maybeSingle();
          String? selected=current?['branch_id']?.toString();
          final result=await showDialog<Map<String,dynamic>>(context:pageContext,builder:(dialogContext)=>
            StatefulBuilder(builder:(dialogContext,setDialogState)=>AlertDialog(
              title:const Text('Manage branch assignment'),
              content:DropdownButtonFormField<String>(
                value:selected,
                isExpanded:true,
                decoration:const InputDecoration(labelText:'Assigned branch',border:OutlineInputBorder()),
                items:[
                  const DropdownMenuItem<String>(value:null,child:Text('No branch assigned')),
                  ...options.map((b)=>DropdownMenuItem<String>(value:b['id'].toString(),child:Text((b['name']??'Branch').toString()+' ('+(b['code']??'').toString()+')')))
                ],
                onChanged:(value)=>setDialogState(()=>selected=value),
              ),
              actions:[
                TextButton(onPressed:()=>Navigator.pop(dialogContext),child:const Text('Cancel')),
                FilledButton(onPressed:()=>Navigator.pop(dialogContext,{'branch_id':selected}),child:const Text('Save assignment'))
              ],
            )));
          if(result==null)return;
          final nextBranch=result['branch_id']?.toString();
          final previousBranch=current?['branch_id']?.toString();
          if(nextBranch==previousBranch)return;
          if(current!=null){
            await db.from('user_branch_assignments').update({'ended_at':DateTime.now().toUtc().toIso8601String()}).eq('id',current['id']);
          }
          if(nextBranch!=null){
            await db.from('user_branch_assignments').insert({
              'user_id':id,'branch_id':nextBranch,'assigned_by':db.auth.currentUser!.id
            });
          }
          if(pageContext.mounted)ScaffoldMessenger.of(pageContext).showSnackBar(
            const SnackBar(content:Text('Branch assignment saved.')));
          if(mounted)await load();
        }catch(e){
          if(pageContext.mounted)ScaffoldMessenger.of(pageContext).showSnackBar(
            SnackBar(content:Text('Could not save branch assignment: '+friendlyError(e))));
        }
      }
      if(!mounted)return;
      await Navigator.of(context).push(MaterialPageRoute<void>(builder:(pageContext)=>Scaffold(
        appBar:AppBar(title:Text((account['name']??'Account').toString()),actions:[
          if((account['phone']??'').toString().trim().isNotEmpty)
            IconButton(tooltip:'Call account',icon:const Icon(Icons.call),onPressed:()async{
              try{await callTajirPhone(account['phone'].toString());}
              catch(e){if(pageContext.mounted)ScaffoldMessenger.of(pageContext).showSnackBar(SnackBar(content:Text(friendlyError(e))));}
            }),
        ]),
        body:ListView(padding:const EdgeInsets.all(16),children:[
          Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('TAJIR ACCOUNT DASHBOARD • '+(account['roles'] as List<String>).join(' / ').toUpperCase(),style:const TextStyle(fontWeight:FontWeight.bold,color:brandGreen)),
            const SizedBox(height:10),
            Text((account['name']??'Worker').toString(),style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
            Text('Phone: '+((account['phone']??'Not provided').toString())),
            Text('Account status: '+((account['status']??'unknown').toString())),
            Text('Created: '+((account['created_at']??'Not available').toString())),
            const SizedBox(height:8),
            Wrap(spacing:6,runSpacing:6,children:(account['roles'] as List<String>).map((r)=>Chip(label:Text(r))).toList()),
            if((account['phone']??'').toString().trim().isNotEmpty)
              Align(alignment:Alignment.centerLeft,child:FilledButton.icon(
                onPressed:()async{try{await callTajirPhone(account['phone'].toString());}catch(e){if(pageContext.mounted)ScaffoldMessenger.of(pageContext).showSnackBar(SnackBar(content:Text(friendlyError(e))));}},
                icon:const Icon(Icons.call),label:const Text('Call account'))),
            const SizedBox(height:12),
            const Text('Open and manage a role dashboard',style:TextStyle(fontWeight:FontWeight.bold)),
            const SizedBox(height:6),
            Wrap(spacing:8,runSpacing:8,children:(account['role_codes'] as List<String>).where((code)=>const ['customer','worker','tractor_owner','driver','mechanic','auto_spares_owner'].contains(code)).map((code)=>OutlinedButton.icon(
              onPressed:()=>openStaffRoleDashboard(pageContext,id,code),
              icon:const Icon(Icons.dashboard_customize_outlined),
              label:Text('Open '+({'customer':'Client','worker':'Worker','tractor_owner':'Tractor Owner','driver':'Driver','mechanic':'Mechanic','auto_spares_owner':'Auto-spares Owner'}[code]??code)+' dashboard'),
            )).toList()),
          ]))),
          if(unavailableSections.isNotEmpty) Card(color:Colors.amber.shade50,child:Padding(padding:const EdgeInsets.all(12),child:Text('Some optional records could not be loaded: '+unavailableSections.join(', ')+'. The account overview is still available.'))),
          const SizedBox(height:12),
          Text('All linked work, orders, deliveries and payments (${activity.length})',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
          if(activity.isEmpty)const Card(child:Padding(padding:EdgeInsets.all(14),child:Text('No operational activity has been recorded for this account.'))),
          ...activity.map((r)=>Card(child:ListTile(
            leading:const Icon(Icons.receipt_long_outlined,color:brandGreen),
            title:Text((r['activity_type']??'Activity').toString()+' • '+(r['reference']??'Record').toString()),
            subtitle:Text((r['status']??'').toString().replaceAll('_',' ')+' • '+(r['activity_at']??'').toString()+'\\n'+(r['details']??'').toString()),
            trailing:r['amount']==null?null:Text('KES '+(r['amount'] as num).toStringAsFixed(2)),
          ))),
          const SizedBox(height:12),
          Row(children:[
            Expanded(child:Text('Branch assignments (${branches.length})',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold))),
            TextButton.icon(onPressed:()=>manageBranchAssignment(pageContext),icon:const Icon(Icons.edit_location_alt_outlined),label:const Text('Manage'))
          ]),
          if(branches.isEmpty)const Text('No branch assignments recorded.'),
          ...branches.map((r)=>ListTile(leading:const Icon(Icons.business_outlined),title:Text(((r['branches'] as Map?)?['name']??'Branch').toString()),subtitle:Text('Started: ${r['assigned_at']??'—'} • Ended: ${r['ended_at']??'Active'}'))),
          const SizedBox(height:12),
          const Text('Account activity and audit history',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
          if(events.isEmpty&&changes.isEmpty)const Text('No audit events have been recorded.'),
          ...[...changes,...events].map((r)=>ListTile(dense:true,leading:const Icon(Icons.history),title:Text((r['action']??'Activity').toString().replaceAll('_',' ')),subtitle:Text((r['entity_table']??'account').toString()+' • '+(r['created_at']??'').toString()+'\\n'+(r['reason']??'').toString()))),
          const SizedBox(height:8),
          const Text('Read-only oversight. Passwords, PINs and authentication tokens are never shown.',style:TextStyle(fontSize:12,color:Colors.black54)),
        ]),
      )));
      await load();
    } catch(e) {
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not open full worker dashboard: '+friendlyError(e))));
    }
  }

  @override Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: load,
    child: ListView(padding: const EdgeInsets.all(18), children: [
      const Text('Staff & Accounts', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
      const Text('TAJIR account management • PINs and passwords are never displayed'),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: Text('${accounts.length} accounts with active role assignments')),
        IconButton(tooltip: 'Refresh', onPressed: loading ? null : load, icon: const Icon(Icons.refresh)),
      ]),
      Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AttendanceRecordsPage())),
        icon: const Icon(Icons.event_note),
        label: const Text('View worker attendance'),
      )),
      if (loading) const LinearProgressIndicator(),
      if (error.isNotEmpty) Text(error, style: const TextStyle(color: Colors.red)),
      if (!loading && accounts.isEmpty && error.isEmpty) const Text('No active staff or customer accounts were found.'),
      ...accounts.map((account) => Card(child: ListTile(
        leading: const CircleAvatar(child: Icon(Icons.person_outline)),
        title: Text(account['name'].toString()),
        subtitle: Text((account['roles'] as List<String>).join(' • ')+' • '+((account['status']??'unknown').toString())+((account['phone']??'').toString().trim().isEmpty?'':' • '+account['phone'].toString())),
        onTap:()=>inspectStaffAccount(account),
        trailing:Row(mainAxisSize:MainAxisSize.min,children:[
          IconButton(tooltip:(account['phone']??'').toString().trim().isEmpty?'No registered phone number':'Call ${account['name']}',icon:const Icon(Icons.call,color:brandGreen),
            onPressed:(account['phone']??'').toString().trim().isEmpty?null:()async{try{await callTajirPhone(account['phone'].toString());}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));}}),
          const Icon(Icons.visibility_outlined),
        ]),
      ))),
      const Padding(padding: EdgeInsets.only(top: 12), child: Text(
        'Use each account’s dashboard action to inspect and edit linked operational records. PINs, passwords, authentication tokens and private login credentials remain protected.',
        style: TextStyle(fontSize: 12, color: Colors.black54),
      )),
    ]),
  );
}

class AttendanceRecordsPage extends StatefulWidget {
  const AttendanceRecordsPage({super.key});
  @override State<AttendanceRecordsPage> createState() => _AttendanceRecordsPageState();
}

class _AttendanceRecordsPageState extends State<AttendanceRecordsPage> {
  bool loading = true;
  String error = '';
  List<Map<String,dynamic>> rows = [];
  Map<String,String> names = {}, branches = {};

  @override void initState() { super.initState(); load(); }

  Future<void> load() async {
    if (mounted) setState(() { loading = true; error = ''; });
    try {
      final db = Supabase.instance.client;
      final result = await db.from('staff_attendance')
        .select('id,user_id,branch_id,check_in_at,check_out_at')
        .order('check_in_at', ascending: false).limit(200);
      rows = List<Map<String,dynamic>>.from(result);
      final userIds = rows.map((r) => r['user_id'].toString()).toSet().toList();
      final branchIds = rows.map((r) => r['branch_id'].toString()).toSet().toList();
      names = {};
      branches = {};
      if (userIds.isNotEmpty) {
        final profiles = await db.from('profiles').select('id,display_name').inFilter('id', userIds);
        for (final p in List<Map<String,dynamic>>.from(profiles)) {
          names[p['id'].toString()] = (p['display_name'] ?? 'Unnamed worker').toString();
        }
      }
      if (branchIds.isNotEmpty) {
        final locations = await db.from('branches').select('id,name').inFilter('id', branchIds);
        for (final b in List<Map<String,dynamic>>.from(locations)) {
          branches[b['id'].toString()] = (b['name'] ?? 'Branch').toString();
        }
      }
    } catch (e) {
      error = 'Could not load attendance records: ' + friendlyError(e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Worker attendance')),
    body: RefreshIndicator(onRefresh: load, child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(18),
      children: [
        const Text('Attendance records', style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
        const Text('TAJIR-only view • Server-recorded check-in and check-out times'),
        if (loading) const LinearProgressIndicator(),
        if (error.isNotEmpty) Text(error, style: const TextStyle(color: Colors.red)),
        if (!loading && rows.isEmpty && error.isEmpty) const Text('No worker attendance has been recorded yet.'),
        ...rows.map((r) {
          final user = r['user_id'].toString();
          final branch = r['branch_id'].toString();
          final checkedOut = r['check_out_at'] != null;
          return Card(child: ListTile(
            leading: CircleAvatar(child: Icon(checkedOut ? Icons.event_available : Icons.timer)),
            title: Text(names[user] ?? 'Worker account'),
            subtitle: Text((branches[branch] ?? 'Branch') +
              '\nIn: ' + (r['check_in_at'] ?? '').toString() +
              '\nOut: ' + (r['check_out_at'] ?? 'Still checked in').toString()),
            isThreeLine: true,
            trailing: Text(checkedOut ? 'Closed' : 'Active'),
          ));
        }),
      ],
    )),
  );
}

class MetricCard extends StatelessWidget {
  final String title, value; final IconData icon;
  const MetricCard({super.key, required this.title, required this.value, required this.icon});
  @override Widget build(BuildContext context) => SizedBox(width: 250, child: Card(child: Padding(padding: const EdgeInsets.all(16), child: Row(children: [
    Icon(icon, color: brandGreen, size: 30), const SizedBox(width: 12),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(color: Colors.black54)), Text(value, style: const TextStyle(fontWeight: FontWeight.bold))])),
  ]))));
}

class PurchasePage extends StatefulWidget {
  const PurchasePage({super.key});
  @override
  State<PurchasePage> createState() => _PurchasePageState();
}

class _PurchasePageState extends State<PurchasePage> {
  final qty = TextEditingController();
  final cost = TextEditingController();
  final supplier = TextEditingController();
  final notes = TextEditingController();
  final transportCost = TextEditingController();
  final loadingCost = TextEditingController();
  final labourCost = TextEditingController();
  final dryingCost = TextEditingController();
  final List<Map<String, TextEditingController>> otherExpenses = [];

  String product = 'Maize';
  String quantityUnit = 'BAGS';
  String payer = 'Mercy';
  String? productId;
  String? selectedVariantId;
  List<Map<String, dynamic>> variants = [];
  bool busy = false;
  bool loadingVariants = false;
  String message = '';

  @override
  void initState() {
    super.initState();
    addOtherExpense();
    loadProductVariants();
  }

  void addOtherExpense() {
    otherExpenses.add({'name': TextEditingController(), 'amount': TextEditingController()});
  }

  void removeOtherExpense(int index) {
    final item = otherExpenses.removeAt(index);
    item['name']!.dispose();
    item['amount']!.dispose();
    setState(() {});
  }

  @override
  void dispose() {
    qty.dispose();
    cost.dispose();
    supplier.dispose();
    notes.dispose();
    transportCost.dispose(); loadingCost.dispose(); labourCost.dispose(); dryingCost.dispose();
    for (final item in otherExpenses) {
      item['name']!.dispose();
      item['amount']!.dispose();
    }
    super.dispose();
  }

  Future<void> loadProductVariants() async {
    setState(() {
      loadingVariants = true;
      variants = [];
      selectedVariantId = null;
      productId = null;
      message = '';
    });
    try {
      final db = Supabase.instance.client;
      final category = await db
          .from('product_categories')
          .select('id')
          .eq('code', product.toLowerCase())
          .single();
      final products = await db
          .from('products')
          .select('id,name')
          .eq('category_id', category['id'])
          .eq('is_active', true);
      final productRows = List<Map<String, dynamic>>.from(products);
      if (productRows.isEmpty) throw Exception('No active product is configured for ' + product + '.');
      final row = productRows.firstWhere(
        (item) => item['name'] == product,
        orElse: () => productRows.first,
      );
      final loaded = await db
          .from('product_variants')
          .select('id,variant_name,base_unit,sku')
          .eq('product_id', row['id'])
          .eq('is_active', true)
          .order('variant_name');
      final loadedRows = List<Map<String, dynamic>>.from(loaded);
      await saveTajirOfflineData('product_options_${product.toLowerCase()}', {
        'product_id': row['id'].toString(),
        'variants': loadedRows,
        'saved_at': DateTime.now().toUtc().toIso8601String(),
      });
      if (!mounted) return;
      setState(() {
        productId = row['id'] as String;
        variants = loadedRows;
        selectedVariantId = loadedRows.isNotEmpty ? loadedRows.first['id'] as String : null;
        if (loadedRows.isEmpty) message = 'No active stock option is configured for ' + product + '.';
      });
    } catch (e) {
      final cached = await readTajirOfflineData('product_options_${product.toLowerCase()}');
      if (mounted && cached != null && cached['product_id'] != null && cached['variants'] is List) {
        final cachedRows = List<Map<String, dynamic>>.from((cached['variants'] as List).map((v) => Map<String, dynamic>.from(v as Map)));
        setState(() {
          productId = cached['product_id'].toString();
          variants = cachedRows;
          selectedVariantId = cachedRows.isNotEmpty ? cachedRows.first['id']?.toString() : null;
          message = 'Offline mode: showing the last saved ${product} options. Recording a purchase requires internet.';
        });
      } else if (mounted) {
        setState(() => message = 'Could not load ' + product + ' options: ' + friendlyError(e));
      }
    } finally {
      if (mounted) setState(() => loadingVariants = false);
    }
  }

  Future<void> addVariant() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(product == 'Beans' ? 'Add bean variety' : 'Add fertilizer type'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            labelText: product == 'Beans' ? 'Variety name' : 'Fertilizer type',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('Add')),
        ],
      ),
    );
    controller.dispose();
    final cleanName = name?.trim() ?? '';
    if (cleanName.isEmpty || productId == null) return;
    try {
      final inserted = await Supabase.instance.client
          .from('product_variants')
          .insert({
            'product_id': productId,
            'variant_name': cleanName,
            'grade_or_formulation': product == 'Fertilizer' ? cleanName : null,
            'base_unit': 'bag',
            'is_active': true,
          })
          .select('id,variant_name,base_unit,sku')
          .single();
      if (!mounted) return;
      setState(() {
        variants.add(Map<String, dynamic>.from(inserted));
        variants.sort((a, b) => (a['variant_name'] as String).compareTo(b['variant_name'] as String));
        selectedVariantId = inserted['id'] as String;
        message = 'Added ' + cleanName + '.';
      });
    } catch (e) {
      if (mounted) setState(() => message = 'Could not add this option. Only an authorised director can add product varieties/types. ' + friendlyError(e));
    }
  }

  Future<void> save() async {
    final enteredQuantity = double.tryParse(qty.text);
    final enteredCost = double.tryParse(cost.text);
    final q = enteredQuantity == null ? null : (quantityUnit == 'KG' ? enteredQuantity / kgPerBag : enteredQuantity);
    final c = enteredCost == null ? null : (quantityUnit == 'KG' ? enteredCost * kgPerBag : enteredCost);
    final transport = double.tryParse(transportCost.text.trim().isEmpty ? '0' : transportCost.text.trim());
    final loading = double.tryParse(loadingCost.text.trim().isEmpty ? '0' : loadingCost.text.trim());
    final labour = double.tryParse(labourCost.text.trim().isEmpty ? '0' : labourCost.text.trim());
    final drying = double.tryParse(dryingCost.text.trim().isEmpty ? '0' : dryingCost.text.trim());
    final customExpenses = <Map<String, dynamic>>[];
    var invalidCustomExpense = false;
    for (final item in otherExpenses) {
      final name = item['name']!.text.trim();
      final rawAmount = item['amount']!.text.trim();
      if (name.isEmpty && rawAmount.isEmpty) continue;
      final amount = double.tryParse(rawAmount);
      if (name.isEmpty || amount == null || amount < 0) {
        invalidCustomExpense = true;
        break;
      }
      if (amount > 0) customExpenses.add({'cost_type': 'other', 'description': name, 'amount': amount});
    }
    if (q == null || c == null || q <= 0 || c < 0 || selectedVariantId == null || supplier.text.trim().isEmpty || transport == null || loading == null || labour == null || drying == null || [transport,loading,labour,drying].any((v)=>v<0) || invalidCustomExpense) {
      setState(() => message = 'Enter the supplier name, choose a product option, and provide a valid quantity and buying price.');
      return;
    }
    setState(() { busy = true; message = ''; });
    try {
      final db = Supabase.instance.client;
      final branch = await db.from('branches').select('id').eq('code', 'NTULELE').single();
      await db.rpc('record_purchase', params: {
        'p_payload': {
          'branch_id': branch['id'],
          'purchase_date': DateTime.now().toIso8601String().substring(0, 10),
          'payer': payer,
          'supplier_name': supplier.text.trim(),
          'notes': notes.text,
          'items': [
            {
              'product_variant_id': selectedVariantId,
              'quantity': q,
              'unit_cost': c,
              'expenses': [
                {'cost_type':'transport','amount':transport},
                {'cost_type':'loading','amount':loading},
                {'cost_type':'labour','amount':labour},
                {'cost_type':'drying','amount':drying},
                ...customExpenses,
              ].where((x)=>(x['amount'] as num)>0).toList(),
            }
          ],
        }
      });
      setState(() => message = 'Purchase saved. Stock is awaiting quality approval.');
      qty.clear();
      cost.clear();
      supplier.clear();
      notes.clear(); transportCost.clear(); loadingCost.clear(); labourCost.clear(); dryingCost.clear();
      for (final item in otherExpenses) {
        item['name']!.clear();
        item['amount']!.clear();
      }
    } catch (e) {
      setState(() => message = 'Could not save purchase: ' + friendlyError(e));
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: 'Record purchase',
    children: [
      DropdownButtonFormField<String>(
        value: product,
        items: const ['Maize', 'Beans', 'Fertilizer']
            .map((x) => DropdownMenuItem(value: x, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(productIconFor(x), size: 20, color: brandGreen), const SizedBox(width: 10), Text(x)])))
            .toList(),
        onChanged: (v) {
          if (v == null) return;
          setState(() => product = v);
          loadProductVariants();
        },
        decoration: const InputDecoration(labelText: 'Product'),
      ),
      if (loadingVariants) const LinearProgressIndicator(),
      DropdownButtonFormField<String>(
        value: variants.any((v) => v['id'] == selectedVariantId) ? selectedVariantId : null,
        items: variants.map((v) => DropdownMenuItem<String>(
          value: v['id'] as String,
          child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(productIconFor(product), size: 20, color: brandGreen), const SizedBox(width: 10), Flexible(child: Text('${v['sku'] ?? 'NO-ID'} • ${v['variant_name']}'))]),
        )).toList(),
        onChanged: (v) => setState(() => selectedVariantId = v),
        decoration: InputDecoration(
          labelText: product == 'Maize' ? 'Maize product ID' : (product == 'Beans' ? 'Bean variety and ID' : 'Fertilizer type and ID'),
        ),
      ),
      if (product != 'Maize')
        TextButton.icon(
          onPressed: loadingVariants ? null : addVariant,
          icon: const Icon(Icons.add),
          label: Text(product == 'Beans' ? 'Add bean variety' : 'Add fertilizer type'),
        ),
      DropdownButtonFormField<String>(
        value: quantityUnit,
        items: const [DropdownMenuItem(value: 'BAGS', child: Text('Bags (1 bag = 90 KG)')), DropdownMenuItem(value: 'KG', child: Text('Kilograms (KG)'))],
        onChanged: (v) => setState(() => quantityUnit = v ?? 'BAGS'),
        decoration: const InputDecoration(labelText: 'Quantity and price unit'),
      ),
      field(qty, 'Quantity (${quantityUnit == 'KG' ? 'KG' : 'bags'})', number: true, onChanged: () => setState(() {})),
      field(cost, 'Buying price per ${quantityUnit == 'KG' ? 'KG' : 'bag'} (KES)', number: true, onChanged: () => setState(() {})),
      if (qty.text.trim().isNotEmpty && cost.text.trim().isNotEmpty) Text('Stored as: ${(double.tryParse(qty.text.trim()) == null ? 0 : (quantityUnit == 'KG' ? double.parse(qty.text.trim()) / kgPerBag : double.parse(qty.text.trim()))).toStringAsFixed(3)} bags • ${(double.tryParse(cost.text.trim()) == null ? 0 : (quantityUnit == 'KG' ? double.parse(cost.text.trim()) * kgPerBag : double.parse(cost.text.trim()))).toStringAsFixed(2)} KES per bag'),
      liveKgPriceSummary(quantityText: qty.text, unitPriceText: cost.text, quantityUnit: quantityUnit),
      const Text('Additional costs for this purchase (KES)',style:TextStyle(fontWeight:FontWeight.bold)),
      field(transportCost, 'Transport', number: true),
      field(loadingCost, 'Loading / offloading', number: true),
      field(labourCost, 'Labour', number: true),
      if (product == 'Maize') field(dryingCost, 'Drying', number: true),
      const SizedBox(height: 8),
      Row(children: [
        const Expanded(child: Text('Other costs (add as many as needed)', style: TextStyle(fontWeight: FontWeight.bold))),
        IconButton(onPressed: () => setState(addOtherExpense), icon: const Icon(Icons.add_circle, color: brandGreen), tooltip: 'Add another cost'),
      ]),
      ...List.generate(otherExpenses.length, (i) {
        final item = otherExpenses[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Expanded(flex: 3, child: TextField(controller: item['name'], textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(labelText: 'Expense ${i + 1} (e.g. packaging)', border: const OutlineInputBorder()))),
            const SizedBox(width: 8),
            Expanded(flex: 2, child: TextField(controller: item['amount'], keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Price (KES)', border: OutlineInputBorder()))),
            IconButton(onPressed: () => removeOtherExpense(i), icon: const Icon(Icons.delete_outline, color: Colors.red), tooltip: 'Remove cost'),
          ]),
        );
      }),
      field(supplier, 'Supplier name'),
      DropdownButtonFormField<String>(
        value: payer,
        items: const ['Mercy', 'Edu']
            .map((x) => DropdownMenuItem(value: x, child: Text(x)))
            .toList(),
        onChanged: (v) => setState(() => payer = v ?? 'Mercy'),
        decoration: const InputDecoration(labelText: 'Paid by'),
      ),
      field(notes, 'Notes / extra details'),
      actionButton('Save purchase', busy || loadingVariants, save),
      if (message.isNotEmpty) Text(message),
      const Text(
        'Maize has no variety. Beans and fertilizer use their own saved variety/type options.',
        style: TextStyle(fontSize: 12, color: Colors.black54),
      ),
    ],
  );
}

class _SaleSplitPaymentEntry {
  String method;
  final amount = TextEditingController();
  final reference = TextEditingController();
  _SaleSplitPaymentEntry({this.method = 'cash'});
  void dispose() { amount.dispose(); reference.dispose(); }
}

class SalePage extends StatefulWidget {
  const SalePage({super.key});
  @override State<SalePage> createState() => _SalePageState();
}

class _SalePageState extends State<SalePage> {
  final qty = TextEditingController();
  final price = TextEditingController();
  final address = TextEditingController();
  final fee = TextEditingController();
  final customer = TextEditingController();
  final customerPhone = TextEditingController();
  final paid = TextEditingController();
  final reference = TextEditingController();

  String product = 'Maize';
  String quantityUnit = 'BAGS';
  String mode = 'collection';
  String paymentMode = 'cash';
  String? productId;
  String? selectedVariantId;
  String? branchId;
  double? officialPricePerKg;
  List<Map<String, dynamic>> variants = [];
  final List<_SaleSplitPaymentEntry> splitPayments = [
    _SaleSplitPaymentEntry(method: 'cash'),
    _SaleSplitPaymentEntry(method: 'mpesa'),
  ];
  bool busy = false;
  bool loadingVariants = false;
  bool loadingOfficialPrice = false;
  String message = '';

  @override void initState() {
    super.initState();
    loadProductVariants();
  }

  @override void dispose() {
    qty.dispose(); price.dispose(); address.dispose(); fee.dispose();
    customer.dispose(); customerPhone.dispose(); paid.dispose(); reference.dispose();
    for (final entry in splitPayments) { entry.dispose(); }
    super.dispose();
  }

  void updateDisplayedOfficialPrice() {
    final value = officialPricePerKg;
    if (value == null || value <= 0) { price.clear(); return; }
    final displayed = quantityUnit == 'KG' ? value : value * kgPerBag;
    price.text = displayed.toStringAsFixed(2);
  }

  Future<void> loadDirectorSellingPrice() async {
    final variantId = selectedVariantId;
    if (variantId == null) return;
    if (mounted) setState(() { loadingOfficialPrice = true; officialPricePerKg = null; price.clear(); });
    try {
      final db = Supabase.instance.client;
      final branch = await db.from('branches').select('id').eq('code', 'NTULELE').single();
      branchId = branch['id'] as String;
      final row = await db.rpc('staff_get_branch_sale_price', params: {
        'p_branch_id': branchId,
        'p_product_variant_id': variantId,
      });
      final value = (row as num?)?.toDouble();
      if (value != null && value > 0) {
        await saveTajirOfflineData('selling_price_${variantId}', {
          'branch_id': branchId,
          'price_per_kg': value,
          'saved_at': DateTime.now().toUtc().toIso8601String(),
        });
      }
      if (!mounted) return;
      setState(() {
        officialPricePerKg = value;
        updateDisplayedOfficialPrice();
        message = value == null || value <= 0
          ? 'The TAJIR has not set a selling price for this product at Ntulele. Sale entry is blocked until the price is approved.'
          : '';
      });
    } catch (e) {
      final cached = await readTajirOfflineData('selling_price_${variantId}');
      final cachedPrice = double.tryParse((cached?['price_per_kg'] ?? '').toString());
      if (mounted && cachedPrice != null && cachedPrice > 0) {
        setState(() {
          officialPricePerKg = cachedPrice;
          branchId = cached?['branch_id']?.toString();
          updateDisplayedOfficialPrice();
          message = 'Offline mode: showing the last saved TAJIR-approved price. A sale cannot be submitted until internet returns.';
        });
      } else if (mounted) {
        setState(() { officialPricePerKg = null; price.clear(); message = 'Could not load the TAJIR-approved price: ' + friendlyError(e); });
      }
    } finally {
      if (mounted) setState(() { loadingOfficialPrice = false; });
    }
  }

  Future<void> loadProductVariants() async {
    setState(() {
      loadingVariants = true;
      variants = [];
      selectedVariantId = null;
      productId = null;
      officialPricePerKg = null;
      price.clear();
      message = '';
    });
    try {
      final db = Supabase.instance.client;
      final category = await db.from('product_categories').select('id').eq('code', product.toLowerCase()).single();
      final products = await db.from('products').select('id,name').eq('category_id', category['id']).eq('is_active', true);
      final productRows = List<Map<String, dynamic>>.from(products);
      if (productRows.isEmpty) throw Exception('No active product is configured for ' + product + '.');
      final row = productRows.firstWhere((item) => item['name'] == product, orElse: () => productRows.first);
      final loaded = await db.from('product_variants').select('id,variant_name,base_unit,sku')
        .eq('product_id', row['id']).eq('is_active', true).order('variant_name');
      final loadedRows = List<Map<String, dynamic>>.from(loaded);
      await saveTajirOfflineData('product_options_${product.toLowerCase()}', {
        'product_id': row['id'].toString(),
        'variants': loadedRows,
        'saved_at': DateTime.now().toUtc().toIso8601String(),
      });
      if (!mounted) return;
      setState(() {
        productId = row['id'] as String;
        variants = loadedRows;
        selectedVariantId = loadedRows.isNotEmpty ? loadedRows.first['id'] as String : null;
        if (loadedRows.isEmpty) message = 'No active stock option is configured for ' + product + '.';
      });
      if (loadedRows.isNotEmpty) await loadDirectorSellingPrice();
    } catch (e) {
      final cached = await readTajirOfflineData('product_options_${product.toLowerCase()}');
      if (mounted && cached != null && cached['product_id'] != null && cached['variants'] is List) {
        final cachedRows = List<Map<String, dynamic>>.from((cached['variants'] as List).map((v) => Map<String, dynamic>.from(v as Map)));
        setState(() {
          productId = cached['product_id'].toString();
          variants = cachedRows;
          selectedVariantId = cachedRows.isNotEmpty ? cachedRows.first['id']?.toString() : null;
          message = 'Offline mode: showing the last saved ${product} options. Transactions require internet.';
        });
        if (selectedVariantId != null) await loadDirectorSellingPrice();
      } else if (mounted) {
        setState(() => message = 'Could not load ' + product + ' options: ' + friendlyError(e));
      }
    } finally {
      if (mounted) setState(() => loadingVariants = false);
    }
  }

  Future<void> addVariant() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(product == 'Beans' ? 'Add bean variety' : 'Add fertilizer type'),
        content: TextField(controller: controller, autofocus: true, textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(labelText: product == 'Beans' ? 'Variety name' : 'Fertilizer type')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('Add')),
        ],
      ),
    );
    controller.dispose();
    final cleanName = name?.trim() ?? '';
    if (cleanName.isEmpty || productId == null) return;
    try {
      final inserted = await Supabase.instance.client.from('product_variants').insert({
        'product_id': productId,
        'variant_name': cleanName,
        'grade_or_formulation': product == 'Fertilizer' ? cleanName : null,
        'base_unit': 'bag',
        'is_active': true,
      }).select('id,variant_name,base_unit,sku').single();
      if (!mounted) return;
      setState(() {
        variants.add(Map<String, dynamic>.from(inserted));
        variants.sort((a, b) => (a['variant_name'] as String).compareTo(b['variant_name'] as String));
        selectedVariantId = inserted['id'] as String;
        message = 'Added ' + cleanName + '.';
      });
      await loadDirectorSellingPrice();
    } catch (e) {
      if (mounted) setState(() => message = 'Could not add this option. Only an authorised director can add product varieties/types. ' + friendlyError(e));
    }
  }

  void addSplitPayment() => setState(() => splitPayments.add(_SaleSplitPaymentEntry(method: 'other')));
  void removeSplitPayment(int index) {
    if (splitPayments.length <= 2) return;
    final removed = splitPayments.removeAt(index);
    removed.dispose();
    setState(() {});
  }

  Future<void> save() async {
    final enteredQuantity = double.tryParse(qty.text.trim());
    final enteredPrice = double.tryParse(price.text.trim());
    final selectedRows = variants.where((v) => v['id'] == selectedVariantId).toList();
    final selected = selectedRows.isNotEmpty ? selectedRows.first : <String, dynamic>{};
    final stockUnit = (selected['base_unit'] ?? 'bag').toString().toLowerCase();
    double? q;
    double? p;
    if (enteredQuantity != null && enteredPrice != null) {
      if (stockUnit == 'bag') {
        q = quantityUnit == 'KG' ? enteredQuantity / kgPerBag : enteredQuantity;
        p = quantityUnit == 'KG' ? enteredPrice * kgPerBag : enteredPrice;
      } else if (stockUnit == 'kg') {
        q = quantityUnit == 'BAGS' ? enteredQuantity * kgPerBag : enteredQuantity;
        p = quantityUnit == 'BAGS' ? enteredPrice / kgPerBag : enteredPrice;
      }
    }
    final deliveryFee = double.tryParse(fee.text) ?? 0;
    if (q == null || p == null || q <= 0 || p <= 0 || selectedVariantId == null ||
        officialPricePerKg == null || officialPricePerKg! <= 0 ||
        customer.text.trim().isEmpty ||
        (mode == 'delivery' && address.text.trim().isEmpty)) {
      setState(() => message = 'Choose a product with a TAJIR-approved price, then check the customer, quantity and delivery details.');
      return;
    }
    final saleTotal = q * p + deliveryFee;
    Map<String, dynamic>? payment;
    List<Map<String, dynamic>>? payments;
    if (paymentMode == 'split') {
      final rows = <Map<String, dynamic>>[];
      final methods = <String>{};
      var splitTotal = 0.0;
      for (final entry in splitPayments) {
        final amount = double.tryParse(entry.amount.text.trim());
        if (amount == null || amount <= 0) {
          setState(() => message = 'Enter a positive amount for every split payment row.');
          return;
        }
        final ref = entry.reference.text.trim();
        if ((entry.method == 'mpesa' || entry.method == 'bank_transfer' || entry.method == 'other') && ref.isEmpty) {
          setState(() => message = 'Add a transaction reference or manual receipt note for every non-cash split payment.');
          return;
        }
        methods.add(entry.method);
        splitTotal += amount;
        rows.add({'amount': amount, 'method': entry.method, 'reference': ref});
      }
      if (rows.length < 2 || methods.length < 2) {
        setState(() => message = 'Split payment must contain at least two different payment methods.');
        return;
      }
      if (splitTotal > saleTotal) {
        setState(() => message = 'Split payments cannot exceed the sale total of KES ' + saleTotal.toStringAsFixed(2) + '.');
        return;
      }
      payments = rows;
    } else if (paymentMode != 'credit') {
      final amount = double.tryParse(paid.text.trim()) ?? 0;
      if (amount <= 0 || amount > saleTotal) {
        setState(() => message = 'Enter a payment amount greater than zero and not exceeding KES ' + saleTotal.toStringAsFixed(2) + '.');
        return;
      }
      final ref = reference.text.trim();
      if ((paymentMode == 'mpesa' || paymentMode == 'bank_transfer' || paymentMode == 'other') && ref.isEmpty) {
        setState(() => message = 'Enter the transaction reference or manual receipt note.');
        return;
      }
      payment = {'amount': amount, 'method': paymentMode, 'reference': ref};
    }

    setState(() { busy = true; message = ''; });
    try {
      final db = Supabase.instance.client;
      final branch = branchId == null
        ? await db.from('branches').select('id').eq('code', 'NTULELE').single()
        : {'id': branchId};
      String? customerId;
      final matches = await db.from('customers').select('id').ilike('full_name', customer.text.trim()).limit(1);
      if (matches.isNotEmpty) customerId = matches.first['id'] as String;
      if (customerId == null && customerPhone.text.trim().isEmpty) {
        throw Exception('Enter the customer phone number for a new customer.');
      }
      final payload = <String, dynamic>{
        'branch_id': branch['id'],
        'customer_id': customerId,
        'customer_name': customer.text.trim(),
        'customer_phone': customerPhone.text.trim(),
        'sale_date': DateTime.now().toIso8601String().substring(0, 10),
        'fulfilment_mode': mode,
        'delivery_address': address.text,
        'delivery_fee': deliveryFee,
        'payment_mode': paymentMode,
        'items': [{'product_variant_id': selectedVariantId, 'quantity': q, 'unit_price': p}],
      };
      if (payment != null) payload['payment'] = payment;
      if (payments != null) payload['payments'] = payments;
      final result = await db.rpc('record_sale', params: {'p_payload': payload});
      if (!mounted) return;
      setState(() => message = 'Sale saved. Reference: ' + result['sale_id'].toString() +
        '. Payment: ' + paymentMode.replaceAll('_', ' ') +
        '. Sale total: KES ' + saleTotal.toStringAsFixed(2) +
        '. Verified balance due: KES ' + (result['balance'] ?? 0).toString() +
        '. Pending verification: KES ' + (result['pending_payment_amount'] ?? 0).toString());
      qty.clear();
      paid.clear();
      reference.clear();
      for (final entry in splitPayments) { entry.dispose(); }
      splitPayments
        ..clear()
        ..add(_SaleSplitPaymentEntry(method: 'cash'))
        ..add(_SaleSplitPaymentEntry(method: 'mpesa'));
    } catch (e) {
      if (mounted) setState(() => message = 'Could not save sale: ' + friendlyError(e));
    }
    if (mounted) setState(() => busy = false);
  }

  @override Widget build(BuildContext context) {
    final splitTotal = splitPayments.fold<double>(0, (sum, entry) => sum + (double.tryParse(entry.amount.text.trim()) ?? 0));
    return FormPage(
      title: 'Record sale / customer order',
      children: [
        DropdownButtonFormField<String>(
          value: product,
          items: const ['Maize', 'Beans', 'Fertilizer'].map((x) => DropdownMenuItem(value: x,
            child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(productIconFor(x), size: 20, color: brandGreen), const SizedBox(width: 10), Text(x)]))).toList(),
          onChanged: (v) { if (v == null) return; setState(() => product = v); loadProductVariants(); },
          decoration: const InputDecoration(labelText: 'Product'),
        ),
        if (loadingVariants) const LinearProgressIndicator(),
        DropdownButtonFormField<String>(
          value: variants.any((v) => v['id'] == selectedVariantId) ? selectedVariantId : null,
          items: variants.map((v) => DropdownMenuItem<String>(value: v['id'] as String,
            child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(productIconFor(product), size: 20, color: brandGreen), const SizedBox(width: 10), Flexible(child: Text('${v['sku'] ?? 'NO-ID'} • ${v['variant_name']}'))]))).toList(),
          onChanged: (v) { setState(() => selectedVariantId = v); loadDirectorSellingPrice(); },
          decoration: InputDecoration(labelText: product == 'Maize' ? 'Maize product ID' : (product == 'Beans' ? 'Bean variety and ID' : 'Fertilizer type and ID')),
        ),
        if (product != 'Maize')
          TextButton.icon(onPressed: loadingVariants ? null : addVariant, icon: const Icon(Icons.add),
            label: Text(product == 'Beans' ? 'Add bean variety' : 'Add fertilizer type')),
        DropdownButtonFormField<String>(
          value: quantityUnit,
          items: const [
            DropdownMenuItem(value: 'BAGS', child: Text('Bags (1 bag = 90 KG)')),
            DropdownMenuItem(value: 'KG', child: Text('Kilograms (KG)')),
          ],
          onChanged: (v) => setState(() { quantityUnit = v ?? 'BAGS'; updateDisplayedOfficialPrice(); }),
          decoration: const InputDecoration(labelText: 'Quantity and price unit'),
        ),
        field(qty, 'Quantity (${quantityUnit == 'KG' ? 'KG' : 'bags'})', number: true, onChanged: () => setState(() {})),
        TextField(
          controller: price,
          readOnly: true,
          decoration: InputDecoration(
            labelText: 'TAJIR-approved selling price per ${quantityUnit == 'KG' ? 'KG' : 'bag'} (KES)',
            border: const OutlineInputBorder(),
            suffixIcon: loadingOfficialPrice ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))) : const Icon(Icons.lock_outline),
          ),
        ),
        if (officialPricePerKg == null && !loadingOfficialPrice)
          const Text('A TAJIR must approve the selling price before this sale can be recorded.', style: TextStyle(color: Colors.red, fontSize: 12)),
        if (qty.text.trim().isNotEmpty && price.text.trim().isNotEmpty)
          Text('TAJIR price • Stored unit price: KES ' + (double.tryParse(price.text.trim()) ?? 0).toStringAsFixed(2)),
        liveKgPriceSummary(quantityText: qty.text, unitPriceText: price.text, quantityUnit: quantityUnit),
        field(customer, 'Customer name'),
        field(customerPhone, 'Customer phone (required for a new customer)'),
        DropdownButtonFormField<String>(
          value: mode,
          items: const [
            DropdownMenuItem(value: 'collection', child: Text('Collect at Ntulele')),
            DropdownMenuItem(value: 'delivery', child: Text('Deliver to customer')),
          ],
          onChanged: (v) => setState(() => mode = v ?? 'collection'),
          decoration: const InputDecoration(labelText: 'Fulfilment'),
        ),
        if (mode == 'delivery') field(address, 'Delivery address'),
        if (mode == 'delivery') field(fee, 'Delivery fee (KES)', number: true),
        const Divider(),
        const Text('Payment option', style: TextStyle(fontWeight: FontWeight.bold)),
        DropdownButtonFormField<String>(
          value: paymentMode,
          items: const [
            DropdownMenuItem(value: 'cash', child: Text('Cash')),
            DropdownMenuItem(value: 'mpesa', child: Text('M-Pesa')),
            DropdownMenuItem(value: 'bank_transfer', child: Text('Bank transfer')),
            DropdownMenuItem(value: 'credit', child: Text('Credit • Pay later')),
            DropdownMenuItem(value: 'split', child: Text('Split payment • Two or more methods')),
            DropdownMenuItem(value: 'other', child: Text('Other / manual payment')),
          ],
          onChanged: (v) => setState(() => paymentMode = v ?? 'cash'),
          decoration: const InputDecoration(labelText: 'Choose how the customer is paying'),
        ),
        if (paymentMode == 'credit')
          const Card(child: Padding(padding: EdgeInsets.all(12), child: Text('Credit sale: no payment is collected now. The full amount remains outstanding in the customer account.'))),
        if (paymentMode == 'split') ...[
          const Text('Enter at least two different payment methods. Cash is verified immediately; M-Pesa, bank and other/manual entries remain pending verification.'),
          ...splitPayments.asMap().entries.map((entry) {
            final index = entry.key;
            final row = entry.value;
            return Card(child: Padding(padding: const EdgeInsets.all(10), child: Column(children: [
              Row(children: [
                Expanded(child: DropdownButtonFormField<String>(
                  value: row.method,
                  items: const [
                    DropdownMenuItem(value: 'cash', child: Text('Cash')),
                    DropdownMenuItem(value: 'mpesa', child: Text('M-Pesa')),
                    DropdownMenuItem(value: 'bank_transfer', child: Text('Bank transfer')),
                    DropdownMenuItem(value: 'other', child: Text('Other / manual')),
                  ],
                  onChanged: (v) => setState(() => row.method = v ?? 'cash'),
                  decoration: InputDecoration(labelText: 'Payment method ${index + 1}'),
                )),
                IconButton(onPressed: splitPayments.length <= 2 ? null : () => removeSplitPayment(index),
                  icon: const Icon(Icons.delete_outline, color: Colors.red), tooltip: 'Remove payment method'),
              ]),
              TextField(controller: row.amount, keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Amount (KES)', border: OutlineInputBorder())),
              if (row.method != 'cash') TextField(controller: row.reference,
                decoration: const InputDecoration(labelText: 'Reference / manual receipt note', border: OutlineInputBorder())),
            ])));
          }),
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: addSplitPayment,
            icon: const Icon(Icons.add), label: const Text('Add another payment method'))),
          Text('Split payment total: KES ' + splitTotal.toStringAsFixed(2), style: const TextStyle(fontWeight: FontWeight.bold)),
        ],
        if (paymentMode != 'credit' && paymentMode != 'split') ...[
          field(paid, 'Amount received (KES)', number: true),
          if (paymentMode != 'cash') field(reference, paymentMode == 'other' ? 'Receipt / manual payment note' : 'Payment reference'),
        ],
        actionButton('Save sale', busy || loadingVariants || loadingOfficialPrice, save),
        if (message.isNotEmpty) Text(message),
        const Text('Maize has no variety. Beans and fertilizer use their own saved variety/type options.',
          style: TextStyle(fontSize: 12, color: Colors.black54)),
      ],
    );
  }
}

class DirectorPriceManagementPage extends StatefulWidget {
  const DirectorPriceManagementPage({super.key});
  @override State<DirectorPriceManagementPage> createState() => _DirectorPriceManagementPageState();
}

class _DirectorPriceManagementPageState extends State<DirectorPriceManagementPage> {
  final db = Supabase.instance.client;
  List<Map<String, dynamic>> branches = [];
  List<Map<String, dynamic>> variants = [];
  final Map<String, TextEditingController> customerBuy = {};
  final Map<String, TextEditingController> tajirBuy = {};
  String? branchId;
  String message = '';
  bool loading = true;
  String? savingVariant;

  @override void initState() {
    super.initState();
    load();
  }

  @override void dispose() {
    for (final c in customerBuy.values) { c.dispose(); }
    for (final c in tajirBuy.values) { c.dispose(); }
    super.dispose();
  }

  Future<void> load() async {
    if (mounted) setState(() { loading = true; message = ''; });
    try {
      final results = await Future.wait<dynamic>([
        db.from('branches').select('id,code,name').eq('is_active', true).order('name'),
        db.from('product_variants').select('id,variant_name,base_unit,sku,products(name)').eq('is_active', true).order('variant_name'),
      ]);
      branches = List<Map<String, dynamic>>.from(results[0]);
      variants = List<Map<String, dynamic>>.from(results[1]);
      if (branchId == null || !branches.any((b) => b['id'].toString() == branchId)) {
        branchId = branches.isEmpty ? null : branches.first['id'].toString();
      }
      await loadBranchPrices();
    } catch (e) {
      if (mounted) setState(() { message = 'Could not load catalogue prices: ' + friendlyError(e); loading = false; });
    }
  }

  Future<void> loadBranchPrices() async {
    if (branchId == null) {
      if (mounted) setState(() { loading = false; });
      return;
    }
    try {
      final rows = await db.from('branch_product_selling_prices')
        .select('product_variant_id,selling_price_per_kg,buying_price_per_kg')
        .eq('branch_id', branchId!);
      final prices = <String, Map<String, dynamic>>{
        for (final row in List<Map<String, dynamic>>.from(rows))
          row['product_variant_id'].toString(): row,
      };
      for (final c in customerBuy.values) { c.dispose(); }
      for (final c in tajirBuy.values) { c.dispose(); }
      customerBuy.clear();
      tajirBuy.clear();
      for (final variant in variants) {
        final id = variant['id'].toString();
        final row = prices[id] ?? const <String, dynamic>{};
        customerBuy[id] = TextEditingController(text: row['selling_price_per_kg']?.toString() ?? '');
        tajirBuy[id] = TextEditingController(text: row['buying_price_per_kg']?.toString() ?? '');
      }
      if (mounted) setState(() { loading = false; message = ''; });
    } catch (e) {
      if (mounted) setState(() { loading = false; message = 'Could not load prices for this branch: ' + friendlyError(e); });
    }
  }

  Future<void> savePrice(Map<String, dynamic> variant) async {
    final id = variant['id'].toString();
    final customerPrice = double.tryParse(customerBuy[id]?.text.trim() ?? '');
    final tajirPriceText = tajirBuy[id]?.text.trim() ?? '';
    final tajirPrice = tajirPriceText.isEmpty ? null : double.tryParse(tajirPriceText);
    if (branchId == null || customerPrice == null || customerPrice <= 0 ||
        (tajirPriceText.isNotEmpty && (tajirPrice == null || tajirPrice <= 0))) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a positive TAJIR selling price per KG. The TAJIR buying price may be left blank until needed.')));
      return;
    }
    setState(() { savingVariant = id; message = ''; });
    try {
      await db.from('branch_product_selling_prices').upsert({
        'branch_id': branchId,
        'product_variant_id': id,
        'selling_price_per_kg': customerPrice,
        'buying_price_per_kg': tajirPrice,
        'updated_by': db.auth.currentUser!.id,
      }, onConflict: 'branch_id,product_variant_id');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Official branch prices saved. Customer BUY and TAJIR BUY prices remain separate.')));
        setState(() { savingVariant = null; });
      }
    } catch (e) {
      if (mounted) {
        setState(() { savingVariant = null; message = 'Price save failed: ' + friendlyError(e); });
      }
    }
  }

  @override Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: load,
    child: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('TAJIR catalogue prices', style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
      const SizedBox(height: 5),
      const Text('Only an authorised TAJIR can change these official prices. All prices are stored per KG; 1 bag = 90 KG.'),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        value: branchId,
        decoration: const InputDecoration(labelText: 'Branch', border: OutlineInputBorder()),
        items: branches.map((b) => DropdownMenuItem<String>(value: b['id'].toString(), child: Text('${b['name']} (${b['code']})'))).toList(),
        onChanged: loading ? null : (v) async {
          setState(() { branchId = v; loading = true; });
          await loadBranchPrices();
        },
      ),
      const SizedBox(height: 12),
      const Card(child: Padding(padding: EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Customer BUY price', style: TextStyle(fontWeight: FontWeight.bold)),
        Text('TAJIR sells to the customer. This is the official price shown in the customer catalogue.'),
        SizedBox(height: 8),
        Text('TAJIR BUY price', style: TextStyle(fontWeight: FontWeight.bold)),
        Text('TAJIR buys produce from the customer. This is a separate price and is never substituted for the customer BUY price.'),
      ]))),
      if (loading) const LinearProgressIndicator(),
      if (message.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(message, style: const TextStyle(color: Colors.red))),
      if (!loading && branches.isEmpty) const Text('No active branches are configured.'),
      if (!loading && variants.isEmpty) const Text('No active product variants are configured.'),
      ...variants.map((variant) {
        final id = variant['id'].toString();
        final product = (variant['products'] as Map?)?.cast<String, dynamic>() ?? {};
        final name = (product['name'] ?? 'Product').toString() + ' • ' + (variant['variant_name'] ?? 'Standard').toString();
        final customer = double.tryParse(customerBuy[id]?.text.trim() ?? '');
        final supplier = double.tryParse(tajirBuy[id]?.text.trim() ?? '');
        return Card(margin: const EdgeInsets.symmetric(vertical: 7), child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(productIconFor(name), color: brandGreen),
              const SizedBox(width: 8),
              Expanded(child: Text(name, style: const TextStyle(fontWeight: FontWeight.bold))),
            ]),
            const SizedBox(height: 10),
            TextField(
              controller: customerBuy[id],
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Customer BUY price • KES per KG', border: OutlineInputBorder()),
            ),
            if (customer != null && customer > 0) Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Customer pays KES ${(customer * kgPerBag).toStringAsFixed(2)} per 90 KG bag'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: tajirBuy[id],
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'TAJIR BUY price • KES per KG (optional)', border: OutlineInputBorder()),
            ),
            if (supplier != null && supplier > 0) Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('TAJIR pays KES ${(supplier * kgPerBag).toStringAsFixed(2)} per 90 KG bag'),
            ),
            const SizedBox(height: 10),
            Align(alignment: Alignment.centerRight, child: FilledButton.icon(
              onPressed: savingVariant == id || loading ? null : () => savePrice(variant),
              icon: Icon(savingVariant == id ? Icons.hourglass_top : Icons.save),
              label: Text(savingVariant == id ? 'Saving…' : 'Save official prices'),
            )),
          ]),
        ));
      }),
    ]),
  );
}

class DirectorCustomProductRequestsPage extends StatefulWidget {
  const DirectorCustomProductRequestsPage({super.key});
  @override State<DirectorCustomProductRequestsPage> createState() => _DirectorCustomProductRequestsPageState();
}

class _DirectorCustomProductRequestsPageState extends State<DirectorCustomProductRequestsPage> {
  final db = Supabase.instance.client;
  List<Map<String, dynamic>> rows = [];
  bool loading = true;
  String? busyId;
  String message = '';

  @override void initState() { super.initState(); load(); }

  Future<void> load() async {
    if (mounted) setState(() { loading = true; message = ''; });
    try {
      final result = await db.from('customer_custom_product_requests')
        .select('id,product_name,description,quantity,quantity_unit,proposed_unit_price_kes,agreed_unit_price_kes,request_direction,status,director_response,customer_confirmed_at,customer_response,customer_responded_at,created_at,customers(full_name,phone)')
        .order('created_at', ascending: false);
      if (mounted) setState(() {
        rows = List<Map<String, dynamic>>.from(result);
        loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { loading = false; message = 'Could not load customer requests: ' + friendlyError(e); });
    }
  }

  Future<void> review(Map<String, dynamic> row) async {
    final price = TextEditingController(text: row['agreed_unit_price_kes']?.toString() ?? '');
    final response = TextEditingController(text: (row['director_response'] ?? '').toString());
    String status = (row['status'] == 'pending' ? 'under_review' : row['status']).toString();
    final result = await showDialog<bool>(context: context, builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        title: const Text('Review customer-submitted request'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text((row['product_name'] ?? 'Product').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
          Text('Proposed by customer: KES ${row['proposed_unit_price_kes']} per ${row['quantity_unit']}'),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: status,
            decoration: const InputDecoration(labelText: 'Decision'),
            items: const [
              DropdownMenuItem(value: 'under_review', child: Text('Under review')),
              DropdownMenuItem(value: 'approved', child: Text('Approve')),
              DropdownMenuItem(value: 'negotiation', child: Text('Negotiate')),
              DropdownMenuItem(value: 'rejected', child: Text('Reject')),
            ],
            onChanged: (v) => setDialogState(() => status = v ?? 'under_review'),
          ),
          TextField(
            controller: price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: row['request_direction'] == 'SELL_TO_TAJIR' ? 'Agreed TAJIR buying price (KES)' : 'Agreed official price (KES) per ${row['quantity_unit']}'),
          ),
          TextField(controller: response, maxLines: 3, decoration: const InputDecoration(labelText: 'TAJIR response / conditions')),
          const SizedBox(height: 6),
          const Text('For BUY_FROM_TAJIR, this is TAJIR’s selling price. For SELL_TO_TAJIR, this is the price TAJIR agrees to pay the customer.', style: TextStyle(fontSize: 12, color: Colors.black54)),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Save decision')),
        ],
      ),
    ));
    if (result == true) {
      final agreed = double.tryParse(price.text.trim());
      if ((status == 'approved' || status == 'negotiation') && (agreed == null || agreed <= 0)) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a positive agreed price before approving or negotiating.')));
      } else {
        setState(() { busyId = row['id'].toString(); });
        try {
          await db.from('customer_custom_product_requests').update({
            'status': status,
            'agreed_unit_price_kes': (status == 'approved' || status == 'negotiation') ? agreed : null,
            'director_response': response.text.trim().isEmpty ? null : response.text.trim(),
          }).eq('id', row['id']);
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('TAJIR decision saved and recorded.')));
          await load();
        } catch (e) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
        } finally {
          if (mounted) setState(() { busyId = null; });
        }
      }
    }
    price.dispose();
    response.dispose();
  }

  @override Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: load,
    child: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Customer custom product requests', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text('These are customer-submitted requests/offers, not official TAJIR catalogue prices. Review the proposed price and enter the agreed TAJIR price separately.'),
      if (loading) const LinearProgressIndicator(),
      if (message.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(message, style: const TextStyle(color: Colors.red))),
      if (!loading && rows.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 18), child: Text('No customer custom requests have been submitted.')),
      ...rows.map((row) {
        final customer = (row['customers'] as Map?)?.cast<String, dynamic>() ?? {};
        final direction = (row['request_direction'] ?? 'BUY_FROM_TAJIR').toString();
        final status = (row['status'] ?? 'pending').toString();
        final confirmed = row['customer_confirmed_at'] != null;
        final canReview = !confirmed && status != 'rejected' && status != 'approved';
        final title = direction == 'SELL_TO_TAJIR' ? 'Customer offers to sell to TAJIR' : 'Customer requests to buy from TAJIR';
        return Card(margin: const EdgeInsets.symmetric(vertical: 7), child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.assignment_outlined, color: Colors.deepOrange),
              const SizedBox(width: 8),
              Expanded(child: Text((row['product_name'] ?? 'Product').toString(), style: const TextStyle(fontWeight: FontWeight.bold))),
              Chip(label: Text(status.replaceAll('_', ' '))),
            ]),
            Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            Text('Customer: ${customer['full_name'] ?? 'Customer'} • ${customer['phone'] ?? 'No phone'}'),
            Text('Quantity: ${row['quantity']} ${row['quantity_unit']} • Proposed: KES ${row['proposed_unit_price_kes']} / ${row['quantity_unit']}'),
            if (row['agreed_unit_price_kes'] != null) Text('Agreed official price: KES ${row['agreed_unit_price_kes']} / ${row['quantity_unit']}', style: const TextStyle(fontWeight: FontWeight.bold)),
            if ((row['description'] ?? '').toString().isNotEmpty) Text('Details: ${row['description']}'),
            if ((row['director_response'] ?? '').toString().isNotEmpty) Text('TAJIR response: ${row['director_response']}'),
            if (confirmed || row['customer_response'] == 'accepted') const Text('Customer accepted the agreed offer.', style: TextStyle(color: brandGreen, fontWeight: FontWeight.bold)),
            if (row['customer_response'] == 'declined') const Text('Customer declined the offer.', style: TextStyle(color: Colors.deepOrange, fontWeight: FontWeight.bold)),
            if (canReview) Align(alignment: Alignment.centerRight, child: FilledButton.icon(
              onPressed: busyId == row['id'].toString() ? null : () => review(row),
              icon: Icon(busyId == row['id'].toString() ? Icons.hourglass_top : Icons.rate_review_outlined),
              label: const Text('Review request'),
            )),
          ]),
        ));
      }),
    ]),
  );
}

class DirectorMarketplacePricesPage extends StatefulWidget {
  const DirectorMarketplacePricesPage({super.key});
  @override State<DirectorMarketplacePricesPage> createState() => _DirectorMarketplacePricesPageState();
}

class _DirectorMarketplacePricesPageState extends State<DirectorMarketplacePricesPage> {
  final db = Supabase.instance.client;
  List<Map<String, dynamic>> listings = [];
  final Map<String, TextEditingController> buying = {};
  final Map<String, TextEditingController> selling = {};
  bool loading = true;
  String? savingId;
  String message = '';

  @override void initState() { super.initState(); load(); }

  @override void dispose() {
    for (final c in buying.values) { c.dispose(); }
    for (final c in selling.values) { c.dispose(); }
    super.dispose();
  }

  Future<void> load() async {
    if (mounted) setState(() { loading = true; message = ''; });
    try {
      final result = await db.from('marketplace_listings')
        .select('id,product_name,quantity,unit,price_per_unit,total_value_kes,location,marketplace_listing_buying_prices(buying_price_kes),marketplace_listing_selling_prices(selling_price_kes),customers(full_name),branches(name)')
        .eq('status', 'active')
        .order('created_at', ascending: false);
      listings = List<Map<String, dynamic>>.from(result);
      for (final c in buying.values) { c.dispose(); }
      for (final c in selling.values) { c.dispose(); }
      buying.clear();
      selling.clear();
      for (final row in listings) {
        final id = row['id'].toString();
        final buyRow = (row['marketplace_listing_buying_prices'] as Map?)?.cast<String, dynamic>() ?? {};
        final sellRow = (row['marketplace_listing_selling_prices'] as Map?)?.cast<String, dynamic>() ?? {};
        buying[id] = TextEditingController(text: (buyRow['buying_price_kes'] ?? row['price_per_unit'] ?? '').toString());
        selling[id] = TextEditingController(text: (sellRow['selling_price_kes'] ?? '').toString());
      }
      if (mounted) setState(() { loading = false; });
    } catch (e) {
      if (mounted) setState(() { loading = false; message = 'Could not load marketplace prices: ' + friendlyError(e); });
    }
  }

  Future<void> save(Map<String, dynamic> listing) async {
    final id = listing['id'].toString();
    final buy = double.tryParse(buying[id]?.text.trim() ?? '');
    final sell = double.tryParse(selling[id]?.text.trim() ?? '');
    if (buy == null || buy <= 0 || sell == null || sell <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter both positive TAJIR-approved prices before publishing this listing to buyers.')));
      return;
    }
    setState(() { savingId = id; message = ''; });
    try {
      final now = DateTime.now().toUtc().toIso8601String();
      await db.from('marketplace_listing_buying_prices').upsert({
        'listing_id': id,
        'buying_price_kes': buy,
        'updated_by': db.auth.currentUser!.id,
        'updated_at': now,
      }, onConflict: 'listing_id');
      await db.from('marketplace_listing_selling_prices').upsert({
        'listing_id': id,
        'selling_price_kes': sell,
        'updated_by': db.auth.currentUser!.id,
        'updated_at': now,
      }, onConflict: 'listing_id');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Marketplace BUY and SELL prices saved separately.')));
        setState(() { savingId = null; });
      }
    } catch (e) {
      if (mounted) setState(() { savingId = null; message = 'Could not save marketplace prices: ' + friendlyError(e); });
    }
  }

  @override Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: load,
    child: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Marketplace listing prices', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text('Set two separate prices for each farmer offer. TAJIR BUY is what the seller receives; TAJIR SELL is what the customer pays. Both are per listing unit.'),
      if (loading) const LinearProgressIndicator(),
      if (message.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(message, style: const TextStyle(color: Colors.red))),
      if (!loading && listings.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 18), child: Text('No active farmer offers are waiting for TAJIR pricing.')),
      ...listings.map((row) {
        final id = row['id'].toString();
        final seller = (row['customers'] as Map?)?.cast<String, dynamic>() ?? {};
        final branch = (row['branches'] as Map?)?.cast<String, dynamic>() ?? {};
        final unit = (row['unit'] ?? 'BAG').toString();
        final buy = double.tryParse(buying[id]?.text.trim() ?? '');
        final sell = double.tryParse(selling[id]?.text.trim() ?? '');
        final quantity = (row['quantity'] as num?)?.toDouble() ?? 0;
        return Card(margin: const EdgeInsets.symmetric(vertical: 7), child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text((row['product_name'] ?? 'Produce').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
            Text('Seller: ${seller['full_name'] ?? 'Customer'} • Branch: ${branch['name'] ?? 'TAJIR branch'}'),
            Text('Available: ${row['quantity']} ${unit} • ${row['location']}'),
            const SizedBox(height: 10),
            TextField(controller: buying[id], keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: 'TAJIR BUY price • KES per ${unit}', border: const OutlineInputBorder())),
            if (buy != null && buy > 0) Text('Seller receives KES ${(buy * quantity).toStringAsFixed(2)} for all available quantity'),
            const SizedBox(height: 10),
            TextField(controller: selling[id], keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: 'TAJIR SELL price • KES per ${unit}', border: const OutlineInputBorder())),
            if (sell != null && sell > 0) Text('Customer pays KES ${(sell * quantity).toStringAsFixed(2)} for all available quantity'),
            const SizedBox(height: 10),
            Align(alignment: Alignment.centerRight, child: FilledButton.icon(
              onPressed: savingId == id || loading ? null : () => save(row),
              icon: Icon(savingId == id ? Icons.hourglass_top : Icons.save),
              label: Text(savingId == id ? 'Saving…' : 'Save both prices'),
            )),
          ]),
        ));
      }),
    ]),
  );
}

class StockPage extends StatefulWidget {const StockPage({super.key});@override State<StockPage> createState()=>_StockPageState();}
class _StockPageState extends State<StockPage>{
  List<dynamic> products=[];
  List<dynamic> pending=[];
  final Map<String,TextEditingController> acceptedControllers={};
  String message='';
  bool loading=false;
  bool reviewing=false;

  Future<void> load()async{
    if(mounted)setState(()=>loading=true);
    try{
      final db=Supabase.instance.client;
      final results=await Future.wait<dynamic>([
        db.rpc('get_stock_balances'),
        db.rpc('get_pending_purchase_quality'),
      ]);
      if(!mounted)return;
      final pendingRows=List<dynamic>.from(results[1] as List);
      final validIds=<String>{};
      for(final purchase in pendingRows){
        if(purchase is! Map)continue;
        final items=List<dynamic>.from(purchase['items']??const []);
        for(final item in items){
          if(item is! Map)continue;
          final id=item['purchase_item_id']?.toString();
          if(id==null)continue;
          validIds.add(id);
          acceptedControllers.putIfAbsent(id,()=>TextEditingController());
        }
      }
      for(final id in acceptedControllers.keys.toList()){
        if(!validIds.contains(id)){
          acceptedControllers.remove(id)?.dispose();
        }
      }
      final stockRows = List<dynamic>.from(results[0] as List);
      await saveTajirOfflineData('stock_snapshot', {
        'products': stockRows,
        'pending': pendingRows,
        'saved_at': DateTime.now().toUtc().toIso8601String(),
      });
      setState((){
        products=stockRows;
        pending=pendingRows;
        message='';
      });
    }catch(e){
      final cached = await readTajirOfflineData('stock_snapshot');
      if (mounted && cached != null && cached['products'] is List) {
        setState(() {
          products = List<dynamic>.from(cached['products'] as List);
          pending = List<dynamic>.from(cached['pending'] as List? ?? const []);
          message = 'Offline mode: showing the last saved stock snapshot. Stock approvals and changes require internet.';
        });
      } else if(mounted) {
        setState(()=>message='Could not load stock or pending approvals. Sign in with an active TAJIR or Branch Manager account. Please try again or contact your administrator.');
      }
    }finally{
      if(mounted)setState(()=>loading=false);
    }
  }

  Future<void> approvePurchase(Map purchase)async{
    if(reviewing)return;
    final items=List<dynamic>.from(purchase['items']??const []);
    final accepted=<Map<String,dynamic>>[];
    for(final item in items){
      final id=item['purchase_item_id']?.toString();
      final raw=id==null?null:acceptedControllers[id]?.text.trim();
      final qty=raw==null?null:double.tryParse(raw);
      final received=(item['quantity'] as num?)?.toDouble();
      if(qty==null||qty<0||received==null||qty>received){
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Enter a valid accepted quantity for every item. Use 0 for a fully rejected item.')));
        return;
      }
      accepted.add({'purchase_item_id':id,'accepted_quantity':qty});
    }
    final confirm=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Confirm stock approval'),
      content:const Text('Only the quantities you entered will be added to available stock. Remaining quantities will be rejected. Continue?'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Approve stock')),
      ],
    ));
    if(confirm!=true)return;
    setState(()=>reviewing=true);
    try{
      await Supabase.instance.client.rpc('approve_purchase_quality',params:{
        'p_purchase_id':purchase['purchase_id'],
        'p_accepted':accepted,
      });
      if(!mounted)return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Stock review completed. Approved quantities are now in stock.')));
      for(final item in items){
        final id=item['purchase_item_id']?.toString();
        if(id!=null)acceptedControllers[id]?.clear();
      }
      await load();
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Stock approval failed: ${friendlyError(e)}')));
    }finally{
      if(mounted)setState(()=>reviewing=false);
    }
  }

  @override void initState(){super.initState();load();}
  @override void dispose(){for(final c in acceptedControllers.values){c.dispose();}super.dispose();}

  @override Widget build(BuildContext context)=>RefreshIndicator(
    onRefresh:load,
    child:ListView(padding:const EdgeInsets.all(18),children:[
      const Text('Stock balances',style:TextStyle(fontSize:24,fontWeight:FontWeight.bold)),
      Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(onPressed:loading?null:load,icon:const Icon(Icons.refresh),label:const Text('Refresh'))),
      if(message.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(message,style:const TextStyle(color:Colors.red))),
      if(loading)const LinearProgressIndicator(),
      const SizedBox(height:12),
      const Text('Stock awaiting approval',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
      const Text('Review received quantities below. Enter the quantity accepted for each item, then approve. Enter 0 if the whole item is rejected.'),
      if(pending.isEmpty&&!loading)const Card(child:Padding(padding:EdgeInsets.all(14),child:Text('No stock is waiting for approval.'))),
      ...pending.whereType<Map>().map((purchase){
        final items=List<dynamic>.from(purchase['items']??const []);
        final total=items.fold<double>(0,(sum,item)=>sum+((item['quantity'] as num?)?.toDouble()??0));
        return Card(margin:const EdgeInsets.symmetric(vertical:7),child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('Purchase ${purchase['purchase_number']??'—'}',style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16)),
          Text('Received quantity: ${total.toStringAsFixed(2)}'),
          const Divider(),
          ...items.whereType<Map>().map((item){
            final id=item['purchase_item_id']?.toString()??'';
            final qty=(item['quantity'] as num?)?.toDouble()??0;
            return Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Row(children:[
              Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text('Received: ${qty.toStringAsFixed(2)} ${item['unit']??''}'),
                Text('Item ID: ${id.length>8?id.substring(0,8):id}',style:const TextStyle(fontSize:11,color:Colors.black54)),
              ])),
              SizedBox(width:118,child:TextField(
                controller:acceptedControllers[id],
                keyboardType:const TextInputType.numberWithOptions(decimal:true),
                decoration:const InputDecoration(labelText:'Accepted qty',border:OutlineInputBorder(),isDense:true),
              )),
            ]));
          }),
          const SizedBox(height:8),
          SizedBox(width:double.infinity,child:FilledButton.icon(
            onPressed:reviewing?null:()=>approvePurchase(purchase),
            icon:const Icon(Icons.verified),
            label:Text(reviewing?'Please wait…':'Approve stock'),
          )),
        ])));
      }),
      const Divider(height:28),
      const Text('Available stock',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
      if(products.isEmpty&&!loading)const Card(child:Padding(padding:EdgeInsets.all(14),child:Text('No approved stock balances yet.'))),
      ...products.map((p)=>Card(child:ListTile(
        leading:CircleAvatar(backgroundColor:brandGreen.withOpacity(.10),child:Icon(productIconFor((p['product_name']??p['name']??'').toString()),color:brandGreen)),
        title:Text('${p['product_name']??p['name']??'Product'}'),
        subtitle:Text('Branch: ${p['branch_name']??'Ntulele'}'),
        trailing:Text('${p['quantity_available']??''} ${p['unit']??''}'),
      ))),
    ]),
  );
}
class CustomersPage extends StatefulWidget { const CustomersPage({super.key}); @override State<CustomersPage> createState()=>_CustomersPageState(); }
class _CustomersPageState extends State<CustomersPage> {
  List<Map<String,dynamic>> rows=[];
  String message='';
  bool busy=false;
  bool showDeleted=false;
  bool directorAccess=false;
  final search=TextEditingController();

  @override void initState(){ super.initState(); load(); }
  @override void dispose(){ search.dispose(); super.dispose(); }

  Future<void> load() async {
    setState(() { busy=true; message=''; });
    try {
      final db=Supabase.instance.client;
      final roleRows=await db.from('user_role_assignments').select('app_roles(code)').eq('user_id',db.auth.currentUser!.id).eq('is_active',true);
      directorAccess=roleRows.any((r)=>r['app_roles'] is Map && (r['app_roles'] as Map)['code']=='director');
      final r=await db.from('customers')
        .select('id,profile_id,customer_type,full_name,phone,email,default_branch_id,active,marketplace_can_buy,marketplace_can_sell,approved_at,approved_by,created_at,deleted_at,permanently_deleted_at')
        .order('full_name');
      final customerRows = List<Map<String,dynamic>>.from(r);
      await saveTajirOfflineData('customer_directory', {
        'rows': customerRows,
        'saved_at': DateTime.now().toUtc().toIso8601String(),
      });
      if(!mounted)return;
      setState(()=>rows=customerRows);
    } catch(e) {
      final cached = await readTajirOfflineData('customer_directory');
      if(!mounted)return;
      if (cached != null && cached['rows'] is List) {
        setState(() {
          rows = List<Map<String,dynamic>>.from((cached['rows'] as List).map((v) => Map<String,dynamic>.from(v as Map)));
          message = 'Offline mode: showing the last saved customer directory. Customer changes require internet.';
        });
      } else {
        setState(()=>message='Could not load customers. Customer access is limited to authorized director accounts. Details: ${friendlyError(e)}');
      }
    }
    if(mounted)setState(()=>busy=false);
  }

  Future<void> editCustomer([Map<String,dynamic>? row]) async {
    final name=TextEditingController(text:row?['full_name']?.toString()??'');
    final phone=TextEditingController(text:row?['phone']?.toString()??'');
    final email=TextEditingController(text:row?['email']?.toString()??'');
    bool canBuy=row==null?true:row['marketplace_can_buy']==true;
    bool canSell=row==null?false:row['marketplace_can_sell']==true;
    String? error;
    final result=await showDialog<bool>(context:context,builder:(dialogContext)=>StatefulBuilder(builder:(context,refresh)=>AlertDialog(
      title:Text(row==null?'Add customer':'Edit customer'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:name,decoration:const InputDecoration(labelText:'Customer name')),
        TextField(controller:phone,keyboardType:TextInputType.phone,decoration:const InputDecoration(labelText:'Phone number')),
        TextField(controller:email,keyboardType:TextInputType.emailAddress,decoration:const InputDecoration(labelText:'Email (optional)')),
        const Align(alignment:Alignment.centerLeft,child:Text('Marketplace access',style:TextStyle(fontWeight:FontWeight.bold))),
        CheckboxListTile(contentPadding:EdgeInsets.zero,title:const Text('Buyer access'),subtitle:const Text('Allow this customer to buy products.'),value:canBuy,onChanged:(v){
          final next=v??false;
          if(next&&canSell&&!directorAccess){refresh(()=>error='Only a TAJIR Director can grant both Buyer and Seller access.');return;}
          refresh(() { canBuy = next; error = null; });
        }),
        CheckboxListTile(contentPadding:EdgeInsets.zero,title:const Text('Seller access'),subtitle:Text(directorAccess?'Allow this customer to list and sell products.':'Only a TAJIR Director can enable both Buyer and Seller access.'),value:canSell,onChanged:(v){
          final next=v??false;
          if(next&&canBuy&&!directorAccess){refresh(()=>error='Only a TAJIR Director can grant both Buyer and Seller access.');return;}
          refresh(() { canSell = next; error = null; });
        }),
        if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
      ])),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
        FilledButton(onPressed:()async{
          if(name.text.trim().isEmpty||phone.text.trim().isEmpty){refresh(()=>error='Name and phone number are required.');return;}
          if(!canBuy&&!canSell){refresh(()=>error='Select buyer access, seller access, or both.');return;}
          if(canBuy&&canSell&&!directorAccess){refresh(()=>error='Only a TAJIR Director can grant both Buyer and Seller access.');return;}
          Navigator.pop(dialogContext,true);
        },child:const Text('Save')),
      ],
    )));
    if(result==true){
      try {
        final db=Supabase.instance.client;
        final values=<String,dynamic>{'customer_type':canBuy&&canSell?'both':canSell?'seller':'buyer','marketplace_can_buy':canBuy,'marketplace_can_sell':canSell,'full_name':name.text.trim(),'phone':phone.text.trim(),
          'email':email.text.trim().isEmpty?null:email.text.trim()};
        if(row==null){
          final branch=await db.from('branches').select('id').eq('code','NTULELE').maybeSingle();
          if(branch!=null)values['default_branch_id']=branch['id'];
          await db.from('customers').insert(values);
        } else {
          await db.from('customers').update(values).eq('id',row['id']);
        }
        await load();
      } catch(e) { if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Customer could not be saved: ${friendlyError(e)}'))); }
    }
    name.dispose();phone.dispose();email.dispose();
  }

  Future<void> setCustomerPin(Map<String,dynamic> customer) async {
    final pin=TextEditingController();
    final confirm=TextEditingController();
    String? error;
    final accepted=await showDialog<bool>(context:context,builder:(dialogContext)=>StatefulBuilder(
      builder:(context,refresh)=>AlertDialog(
        title:Text('Set PIN for '+(customer['full_name']?.toString()??'customer')),
        content:Column(mainAxisSize:MainAxisSize.min,children:[
          const Text('Create a four-digit customer sign-in PIN. Share it privately with the customer.'),
          const SizedBox(height:12),
          TextField(controller:pin,keyboardType:TextInputType.number,obscureText:true,maxLength:4,
            decoration:const InputDecoration(labelText:'New 4-digit PIN')),
          TextField(controller:confirm,keyboardType:TextInputType.number,obscureText:true,maxLength:4,
            decoration:const InputDecoration(labelText:'Confirm PIN')),
          if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
        ]),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
          FilledButton(onPressed:(){
            if(!RegExp(r'^[0-9]{4}$').hasMatch(pin.text)){refresh(()=>error='PIN must contain exactly four digits.');return;}
            if(pin.text!=confirm.text){refresh(()=>error='The PIN entries do not match.');return;}
            Navigator.pop(dialogContext,true);
          },child:const Text('Save PIN')),
        ],
      )));
    if(accepted==true){
      try{
        final response=await Supabase.instance.client.functions.invoke(
          'tajir-director-set-customer-pin',
          body:{'customer_id':customer['id'],'pin':pin.text},
        );
        final data=response.data;
        if(response.status!=200||data is! Map||data['success']!=true){
          throw FormatException(data is Map?(friendlyError(data['error'] ?? 'Something went wrong.')??'Could not set PIN.'):'Could not set PIN.');
        }
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Customer PIN updated successfully.')));
      }catch(e){
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not set customer PIN: ${friendlyError(e)}')));
      }
    }
    pin.dispose();confirm.dispose();
  }

  Future<void> recordCustomerPayment(
    Map<String,dynamic> customer,
    List<Map<String,dynamic>> sales,
    List<Map<String,dynamic>> payments,
  ) async {
    final paidBySale = <String,double>{};
    for (final payment in payments) {
      final saleId = payment['sale_id']?.toString();
      if (saleId == null || !['pending','verified'].contains(payment['status'])) continue;
      paidBySale[saleId] = (paidBySale[saleId] ?? 0) + ((payment['amount'] as num?)?.toDouble() ?? 0);
    }
    double dueFor(Map<String,dynamic> sale) {
      final total = (sale['total_amount'] as num?)?.toDouble() ?? 0;
      return (total - (paidBySale[sale['id'].toString()] ?? 0)).clamp(0, double.infinity).toDouble();
    }
    final openSales = sales.where((sale) => dueFor(sale) > 0.009).toList();
    if (openSales.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('This customer has no unallocated sale balance to pay.')));
      return;
    }

    String selectedSaleId = openSales.first['id'].toString();
    String method = 'cash';
    final amountController = TextEditingController();
    final referenceController = TextEditingController();
    final accepted = await showDialog<bool>(context:context,builder:(dialogContext)=>StatefulBuilder(builder:(dialogContext,setDialogState)=>AlertDialog(
      title:Text('Record customer payment'),
      content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(customer['full_name']?.toString() ?? 'Customer',style:const TextStyle(fontWeight:FontWeight.bold)),
        const SizedBox(height:8),
        DropdownButtonFormField<String>(
          value:selectedSaleId,
          isExpanded:true,
          items:openSales.map((sale)=>DropdownMenuItem<String>(
            value:sale['id'].toString(),
            child:Text((sale['sale_number']??'Sale').toString()+' • Due KES '+dueFor(sale).toStringAsFixed(2),overflow:TextOverflow.ellipsis),
          )).toList(),
          onChanged:(value)=>setDialogState(()=>selectedSaleId=value??selectedSaleId),
          decoration:const InputDecoration(labelText:'Sale / outstanding balance'),
        ),
        TextField(controller:amountController,keyboardType:const TextInputType.numberWithOptions(decimal:true),
          decoration:const InputDecoration(labelText:'Payment amount (KES)')),
        DropdownButtonFormField<String>(
          value:method,
          items:const [
            DropdownMenuItem(value:'cash',child:Text('Cash')),
            DropdownMenuItem(value:'mpesa',child:Text('M-Pesa')),
            DropdownMenuItem(value:'bank_transfer',child:Text('Bank transfer')),
            DropdownMenuItem(value:'other',child:Text('Other / manual payment')),
          ],
          onChanged:(value)=>setDialogState(()=>method=value??'cash'),
          decoration:const InputDecoration(labelText:'Payment method'),
        ),
        if(method!='cash') TextField(controller:referenceController,
          decoration:InputDecoration(labelText:method=='other'?'Receipt / manual note':'Payment reference')),
        const SizedBox(height:6),
        const Text('Cash is verified immediately. M-Pesa, bank transfers and other/manual payments remain pending until the reference or receipt is checked.',style:TextStyle(fontSize:12,color:Colors.black54)),
      ]),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Record payment')),
      ],
    )));
    if(accepted==true){
      try{
        final amount=double.tryParse(amountController.text.trim());
        if(amount==null||amount<=0)throw const FormatException('Enter a payment amount greater than zero.');
        final selected=openSales.firstWhere((sale)=>sale['id'].toString()==selectedSaleId);
        if(amount>dueFor(selected)+0.009)throw const FormatException('Payment exceeds the remaining sale balance.');
        if(method!='cash'&&referenceController.text.trim().isEmpty)throw const FormatException('Enter the transaction reference or manual receipt note.');
        final result=await Supabase.instance.client.rpc('record_customer_sale_payment',params:{
          'p_sale_id':selectedSaleId,
          'p_amount':amount,
          'p_method':method,
          'p_reference':referenceController.text.trim(),
        });
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(
          'Payment recorded: '+result['payment_number'].toString()+
          '. Remaining unallocated balance: KES '+(result['unallocated_balance']??0).toString(),
        )));
        if(mounted)await showCustomer(customer);
      }catch(e){
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not record payment: '+friendlyError(e))));
      }
    }
    amountController.dispose();
    referenceController.dispose();
  }

  Future<void> verifyCustomerPayment(String paymentId, Map<String,dynamic> customer) async {
    try {
      await Supabase.instance.client.rpc('verify_customer_sale_payment',params:{'p_payment_id':paymentId});
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Customer payment verified successfully.')));
      if(mounted)await showCustomer(customer);
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not verify payment: '+friendlyError(e))));
    }
  }

  Future<void> showCustomer(Map<String,dynamic> customer) async {
    final db=Supabase.instance.client;
    try {
      final id=customer['id'];
      // Optional history failures should not block the client overview.
      final unavailableSections=<String>[];
      Future<dynamic> safeSection(String label, Future<dynamic> Function() request) async {
        try { return await request(); }
        catch(e) {
          unavailableSections.add(label);
          debugPrint('TAJIR client section "$label" unavailable: $e');
          return <dynamic>[];
        }
      }
      final results=await Future.wait<dynamic>([
        safeSection('Sales history',()=>db.from('sales').select('id,sale_number,sale_date,total_amount,payment_mode').eq('customer_id',id).order('sale_date',ascending:false)),
        safeSection('Payments',()=>db.from('customer_payments').select('id,payment_number,sale_id,order_id,amount,method,status,provider_reference,provider_transaction_id,received_at,verified_at,created_at').eq('customer_id',id).order('created_at',ascending:false)),
        safeSection('Orders',()=>db.from('sales_orders').select('id,order_number,status,total_amount,fulfilment_method,delivery_address,requested_delivery_at,confirmed_delivery_at,created_at,payment_mode').eq('customer_id',id).order('created_at',ascending:false)),
        safeSection('Reviews',()=>db.from('customer_order_reviews').select('id,order_type,order_id,rating,review_text,created_at').eq('reviewer_customer_id',id).order('created_at',ascending:false)),
        safeSection('Viewer permissions',()=>db.from('user_role_assignments').select('app_roles(code)').eq('user_id',db.auth.currentUser!.id).eq('is_active',true)),
      ]);
      final sales=List<Map<String,dynamic>>.from(results[0]);
      final payments=List<Map<String,dynamic>>.from(results[1]);
      final orders=List<Map<String,dynamic>>.from(results[2]);
      final reviews=List<Map<String,dynamic>>.from(results[3]);
      final roleRows=List<Map<String,dynamic>>.from(results[4]);
      final canVerifyPayments=roleRows.any((r)=>r['app_roles'] is Map && ['director','accountant'].contains((r['app_roles'] as Map)['code']));
      final isDirector=roleRows.any((r)=>r['app_roles'] is Map && (r['app_roles'] as Map)['code']=='director');
      List<Map<String,dynamic>> activity=[];
      final profileId=(customer['profile_id']??'').toString();
      if(isDirector&&profileId.isNotEmpty){
        try{
          final raw=await db.rpc('tajir_director_get_account_activity',params:{'p_profile_id':profileId});
          activity=List<Map<String,dynamic>>.from(raw);
        }catch(_){activity=[];}
      }
      final totalSales=sales.fold<double>(0,(sum,r)=>sum+((r['total_amount'] as num?)?.toDouble()??0));
      final verified=payments.where((p)=>p['status']=='verified').fold<double>(0,(sum,r)=>sum+((r['amount'] as num?)?.toDouble()??0));
      final pending=payments.where((p)=>p['status']=='pending').fold<double>(0,(sum,r)=>sum+((r['amount'] as num?)?.toDouble()??0));
      final balance=totalSales-verified;
      final unallocatedBalance=totalSales-verified-pending;
      if(!mounted)return;
      await Navigator.of(context).push(MaterialPageRoute<void>(builder:(pageContext)=>Scaffold(
        appBar:AppBar(
          title:Text(customer['full_name']?.toString()??'Client dashboard'),
          actions:[
            if((customer['phone']??'').toString().trim().isNotEmpty)
              IconButton(tooltip:'Call client',icon:const Icon(Icons.call),onPressed:()async{
                try{await callTajirPhone(customer['phone'].toString());}
                catch(e){if(pageContext.mounted)ScaffoldMessenger.of(pageContext).showSnackBar(SnackBar(content:Text(friendlyError(e))));}
              }),
            IconButton(tooltip:'Refresh client records',icon:const Icon(Icons.refresh),onPressed:()=>Navigator.pop(pageContext)),
          ],
        ),
        body:ListView(padding:const EdgeInsets.all(16),children:[
          Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Row(children:[Icon(Icons.person_outline,color:brandGreen),SizedBox(width:8),Text('FULL CLIENT ACCOUNT DASHBOARD',style:TextStyle(fontWeight:FontWeight.bold,color:brandGreen))]),
            const SizedBox(height:10),
            Text(customer['full_name']?.toString()??'Client',style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
            Text('Phone: ${customer['phone']??'—'}'),
            Text('Email: ${customer['email']??'—'}'),
            Text('Customer type: ${customer['customer_type']??'—'}'),
            Text('Account status: ${customer['active']==true?'Active':'Inactive'}'),
            Text('Marketplace access: Buy ${customer['marketplace_can_buy']==true?'Yes':'No'} • Sell ${customer['marketplace_can_sell']==true?'Yes':'No'}'),
            Text('Customer record ID: ${customer['id']??'—'}'),
            Text('Login profile ID: ${customer['profile_id']??'Not linked'}'),
            Text('Default branch ID: ${customer['default_branch_id']??'Not assigned'}'),
            Text('Registered: ${customer['created_at']??'—'}'),
            Text('Approved at: ${customer['approved_at']??'Not approved'}'),
            if(profileId.isNotEmpty)...[
              const SizedBox(height:8),
              Wrap(spacing:8,runSpacing:8,children:[
                OutlinedButton.icon(onPressed:()=>showTajirNationalId(pageContext,profileId),icon:const Icon(Icons.verified_user_outlined),label:const Text('View National ID')),
                if((customer['phone']??'').toString().trim().isNotEmpty)
                  FilledButton.icon(onPressed:()async{try{await callTajirPhone(customer['phone'].toString());}catch(e){if(pageContext.mounted)ScaffoldMessenger.of(pageContext).showSnackBar(SnackBar(content:Text(friendlyError(e))));}},icon:const Icon(Icons.call),label:const Text('Call client')),
              ]),
            ],
          ]))),
          if(unavailableSections.isNotEmpty) Card(color:Colors.amber.shade50,child:Padding(padding:const EdgeInsets.all(12),child:Text('Some optional client records could not be loaded: '+unavailableSections.join(', ')+'. Available records are shown below.'))),
          const SizedBox(height:12),
          GridView.count(crossAxisCount:MediaQuery.of(pageContext).size.width>=700?4:2,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),childAspectRatio:2.15,children:[
            _customerMetric('Total sales','KES ${totalSales.toStringAsFixed(2)}',Icons.shopping_bag_outlined),
            _customerMetric('Verified payments','KES ${verified.toStringAsFixed(2)}',Icons.verified_outlined),
            _customerMetric('Pending payments','KES ${pending.toStringAsFixed(2)}',Icons.pending_actions),
            _customerMetric('Outstanding balance','KES ${balance.toStringAsFixed(2)}',Icons.account_balance_wallet_outlined),
          ]),
          const SizedBox(height:14),
          Text('Orders and delivery tracking (${orders.length})',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
          if(orders.isEmpty)const Text('No direct sales orders recorded for this client.'),
          ...orders.map((o)=>Card(child:ListTile(
            leading:const Icon(Icons.local_shipping_outlined,color:brandGreen),
            title:Text((o['order_number']??'Order').toString()),
            subtitle:Text('${(o['status']??'').toString().replaceAll('_',' ')} • ${o['fulfilment_method']??'—'}\\n${o['delivery_address']??'Pickup / no delivery address'}\\nPlaced: ${o['created_at']??'—'} • Delivered: ${o['confirmed_delivery_at']??'Pending'}'),
            isThreeLine:true,
            trailing:Text('KES ${((o['total_amount'] as num?)?.toDouble()??0).toStringAsFixed(2)}'),
          ))),
          const SizedBox(height:12),
          Text('Purchase history (${sales.length})',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
          if(sales.isEmpty)const Text('No sales recorded for this customer.'),
          ...sales.map((sale)=>Card(child:ListTile(
            title:Text((sale['sale_number']??'Sale').toString()),
            subtitle:Text('${sale['sale_date']??'—'} • Payment: ${sale['payment_mode']??'credit'}'),
            trailing:Text('KES ${((sale['total_amount'] as num?)?.toDouble()??0).toStringAsFixed(2)}'),
          ))),
          const SizedBox(height:12),
          Text('Payments and transaction references (${payments.length})',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
          if(payments.isEmpty)const Text('No payments recorded.'),
          ...payments.map((p){
            final saleRows=sales.where((sale)=>sale['id'].toString()==(p['sale_id']??'').toString()).toList();
            final sale=saleRows.isEmpty?<String,dynamic>{}:saleRows.first;
            final related=payments.where((x)=>x['sale_id'].toString()==(p['sale_id']??'').toString()&&x['status']=='verified').fold<double>(0,(sum,x)=>sum+((x['amount'] as num?)?.toDouble()??0));
            final invoice=(sale['total_amount'] as num?)?.toDouble()??0;
            return Card(child:ListTile(
              title:Text('KES ${((p['amount'] as num?)?.toDouble()??0).toStringAsFixed(2)} • ${p['method']}'),
              subtitle:Text('${p['status']} • ${p['payment_number']}\\nReference: ${p['provider_reference']??p['provider_transaction_id']??'Not supplied'} • Received: ${p['received_at']??'—'} • Verified: ${p['verified_at']??'Pending'}'),
              isThreeLine:true,
              onTap:()=>showTajirReceipt(pageContext,receiptNumber:(p['payment_number']??'—').toString(),receiptType:'Customer payment receipt',partyLabel:'Customer',partyName:(customer['full_name']??'Customer').toString(),date:(p['received_at']??p['created_at']??'').toString(),amount:((p['amount'] as num?)?.toDouble()??0),invoiceTotal:invoice>0?invoice:null,totalPaid:related,balance:invoice>0?(invoice-related).clamp(0,double.infinity).toDouble():null,method:(p['method']??'—').toString(),status:(p['status']??'pending').toString(),details:['Sale: ${sale['sale_number']??'—'}','Order: ${p['order_id']??'—'}','Provider reference: ${p['provider_reference']??'—'}']),
              trailing:p['status']=='pending'&&canVerifyPayments?TextButton(onPressed:(){Navigator.pop(pageContext);verifyCustomerPayment(p['id'].toString(),customer);},child:const Text('Verify')):null,
            ));
          }),
          if(unallocatedBalance>0.009)
            Align(alignment:Alignment.centerLeft,child:Padding(padding:const EdgeInsets.only(top:8),child:FilledButton.icon(onPressed:(){Navigator.pop(pageContext);recordCustomerPayment(customer,sales,payments);},icon:const Icon(Icons.payments_outlined),label:const Text('Record payment')))),
          const SizedBox(height:12),
          Text('Client reviews (${reviews.length})',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
          if(reviews.isEmpty)const Text('No client reviews have been submitted.'),
          ...reviews.map((r)=>Card(child:ListTile(
            leading:Row(mainAxisSize:MainAxisSize.min,children:List.generate(5,(i)=>Icon(i<(r['rating'] as num? ??0).toInt()?Icons.star:Icons.star_border,color:Colors.amber,size:16))),
            title:Text('${r['order_type']??'Order'} • ${r['rating']??0}/5'),
            subtitle:Text('${r['review_text']??'No written comment'}\\n${r['created_at']??''}'),
            isThreeLine:true,
          ))),
          if(isDirector)...[
            const SizedBox(height:12),
            Text('All linked TAJIR activity (${activity.length})',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
            if(activity.isEmpty)const Text('No additional linked activity was found.'),
            ...activity.map((e)=>Card(child:ListTile(
              leading:const Icon(Icons.receipt_long_outlined,color:brandGreen),
              title:Text('${e['activity_type']??'Activity'} • ${e['reference']??'Record'}'),
              subtitle:Text('${(e['status']??'').toString().replaceAll('_',' ')} • ${e['activity_at']??''}\\n${e['details']??''}'),
              isThreeLine:true,
              trailing:e['amount']==null?null:Text('KES ${(e['amount'] as num).toStringAsFixed(2)}'),
            ))),
          ],
          const SizedBox(height:8),
          const Text('Read-only client oversight. Authentication PINs, passwords and tokens remain private.',style:TextStyle(fontSize:12,color:Colors.black54)),
        ]),
      )));
      await load();
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Client dashboard could not be opened: ${friendlyError(e)}')));
    }
  }

  Widget _customerMetric(String label,String value,IconData icon)=>Card(child:Padding(padding:const EdgeInsets.all(12),child:Row(children:[Icon(icon,color:brandGreen,size:24),const SizedBox(width:8),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(value,style:const TextStyle(fontSize:16,fontWeight:FontWeight.bold)),Text(label,style:const TextStyle(fontSize:11,color:Colors.black54))]))])));

  Future<void> deleteCustomerAccount(Map<String,dynamic> customer) async {
    final name=customer['full_name']?.toString()??'this customer';
    final confirmed=await showDialog<bool>(context:context,builder:(dialogContext)=>AlertDialog(
      title:const Text('Delete customer account?'),
      content:Text('Disable the login account for $name? The customer record, sales, payments and financial history will be retained. The customer will no longer be able to sign in.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
        FilledButton(
          style:FilledButton.styleFrom(backgroundColor:Colors.red),
          onPressed:()=>Navigator.pop(dialogContext,true),
          child:const Text('Delete account'),
        ),
      ],
    ));
    if(confirmed!=true)return;
    try{
      final response=await Supabase.instance.client.functions.invoke(
        'tajir-director-delete-customer-account',
        body:{'customer_id':customer['id']},
      );
      final data=response.data;
      if(response.status!=200||data is! Map||data['success']!=true){
        throw FormatException(data is Map?(friendlyError(data['error'] ?? 'Something went wrong.')??'Could not delete customer account.'):'Could not delete customer account.');
      }
      if(!mounted)return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Customer account moved to Deleted Accounts. Financial history retained.')));
      setState(()=>showDeleted=true);
      await load();
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not delete customer account: ${friendlyError(e)}')));
    }
  }

  Future<void> restoreCustomerAccount(Map<String,dynamic> customer) async {
    final name=customer['full_name']?.toString()??'this customer';
    final confirmed=await showDialog<bool>(context:context,builder:(dialogContext)=>AlertDialog(
      title:const Text('Restore customer account?'),
      content:Text('Restore $name to the active customer list? This re-enables the linked login and keeps all previous sales, orders, payments and audit history.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Restore account')),
      ],
    ));
    if(confirmed!=true)return;
    try{
      final response=await Supabase.instance.client.functions.invoke(
        'tajir-director-restore-customer-account',
        body:{'customer_id':customer['id']},
      );
      final data=response.data;
      if(response.status!=200||data is! Map||data['success']!=true){
        throw FormatException(data is Map?(friendlyError(data['error'] ?? 'Something went wrong.')??'Could not restore customer account.'):'Could not restore customer account.');
      }
      if(!mounted)return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Customer account restored. Login access is re-enabled.')));
      setState(()=>showDeleted=false);
      await load();
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not restore customer account: ${friendlyError(e)}')));
    }
  }


  Future<void> setActive(Map<String,dynamic> row,bool active) async {
    try {
      final db = Supabase.instance.client;
      await db.from('customers').update({
        'active': active,
        if (active) 'approved_at': DateTime.now().toUtc().toIso8601String(),
        if (active) 'approved_by': db.auth.currentUser!.id,
      }).eq('id',row['id']);
      final profileId = row['profile_id'];
      if (profileId != null) {
        await db.from('profiles').update({'status': active ? 'active' : 'suspended'}).eq('id',profileId);
      }
      await load();
    } catch(e){ if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not update customer: ${friendlyError(e)}'))); }
  }

  @override Widget build(BuildContext context) {
    final query=search.text.trim().toLowerCase();
    // Permanently deleted customers are removed from this list; anonymized transaction history remains in the database.
    final deletedCount=rows.where((r)=>r['deleted_at']!=null&&r['permanently_deleted_at']==null).length;
    final filtered=rows.where((r)=>(showDeleted?(r['deleted_at']!=null&&r['permanently_deleted_at']==null):r['deleted_at']==null)&&((r['full_name']??'').toString().toLowerCase().contains(query)||(r['phone']??'').toString().toLowerCase().contains(query))).toList();
    return ListView(padding:const EdgeInsets.all(18),children:[
      Row(children:[const Expanded(child:Text('Customers',style:TextStyle(fontSize:24,fontWeight:FontWeight.bold))),
        IconButton(onPressed:busy?null:load,icon:const Icon(Icons.refresh),tooltip:'Refresh'),
        FilledButton.icon(onPressed:()=>editCustomer(),icon:const Icon(Icons.person_add),label:const Text('Add'))]),
      Row(children:[Expanded(child:ChoiceChip(label:Text('Active customers (${rows.where((r)=>r['deleted_at']==null).length})'),selected:!showDeleted,onSelected:(_)=>setState(()=>showDeleted=false))),const SizedBox(width:8),Expanded(child:ChoiceChip(label:Text('Deleted accounts ($deletedCount)'),selected:showDeleted,onSelected:(_)=>setState(()=>showDeleted=true)))]),
      const SizedBox(height:8),
      TextField(controller:search,onChanged:(_)=>setState((){}),decoration:InputDecoration(prefixIcon:const Icon(Icons.search),labelText:showDeleted?'Search deleted accounts':'Search by name or phone',border:const OutlineInputBorder())),
      const SizedBox(height:10),
      if(message.isNotEmpty)Padding(padding:const EdgeInsets.all(12),child:Text(message,style:const TextStyle(color:Colors.red))),
      if(busy)const Center(child:Padding(padding:EdgeInsets.all(20),child:CircularProgressIndicator())),
      if(!busy&&message.isEmpty&&filtered.isEmpty)Padding(padding:const EdgeInsets.all(20),child:Text(showDeleted?'No deleted accounts.':'No customers found. Add your first customer.')),
      ...filtered.map((r)=>Card(child:ListTile(
        leading:CircleAvatar(child:Icon(r['customer_type']=='seller'?Icons.store:Icons.person)),
        title:Text(r['full_name']?.toString()??''),
        subtitle:Text('${r['phone']??''} • ${r['customer_type']??''}${r['permanently_deleted_at']!=null?' • Permanently deleted (anonymized)':r['deleted_at']!=null?' • Archived':r['active']==false?' • Inactive':''}'),
        onTap:()=>showCustomer(r),
        trailing:Row(mainAxisSize:MainAxisSize.min,children:[
          IconButton(tooltip:(r['phone']??'').toString().trim().isEmpty?'No registered phone number':'Call ${r['full_name']??'customer'}',icon:const Icon(Icons.call,color:brandGreen),
            onPressed:(r['phone']??'').toString().trim().isEmpty?null:()async{try{await callTajirPhone(r['phone'].toString());}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(friendlyError(e))));}}),
          PopupMenuButton<String>(onSelected:(v){
          if(v=='edit')editCustomer(r);
          if(v=='deactivate')setActive(r,false);
          if(v=='activate')setActive(r,true);
          if(v=='delete')deleteCustomerAccount(r);
          if(v=='restore')restoreCustomerAccount(r);
        },
          itemBuilder:(context)=>[
            if(!showDeleted)const PopupMenuItem(value:'edit',child:Text('Edit details')),
            if(!showDeleted&&r['active']==true)const PopupMenuItem(value:'deactivate',child:Text('Deactivate')),
            if(!showDeleted&&r['active']==false)const PopupMenuItem(value:'activate',child:Text('Reactivate suspended account')),
            if(!showDeleted)const PopupMenuItem(value:'delete',child:Text('Move to Deleted Accounts',style:TextStyle(color:Colors.red))),
            if(showDeleted)const PopupMenuItem(value:'restore',child:Text('Restore account')),
          ]),
          ]),
      ))),
      const Padding(padding:EdgeInsets.only(top:8),child:Text('Customer balances count verified payments only. Pending, rejected and reversed payments are not treated as money received.',style:TextStyle(fontSize:12,color:Colors.black54))),
    ]);
  }
}


class TractorServicesPage extends StatefulWidget {
  const TractorServicesPage({super.key});
  @override State<TractorServicesPage> createState() => _TractorServicesPageState();
}

class _TractorServicesPageState extends State<TractorServicesPage> with SingleTickerProviderStateMixin {
  late final TabController tabs = TabController(length: 5, vsync: this);
  final db = Supabase.instance.client;
  List<Map<String,dynamic>> branches = [], tractors = [], jobs = [], customers = [], operators = [], payments = [], expenses = [], maintenanceRecords = [];
  String? branchId, selectedTractor, selectedJob, selectedCustomerId, selectedOperatorId;
  bool loading = true, saving = false;
  String message = '', financeMessage = '';
  String ownership = 'company', service = 'ploughing', paymentMethod = 'cash', payer = 'Edu';
  String expenseType = 'fuel', maintenanceType = 'routine_service', reportPeriod = 'daily', tractorStatus = 'available';
  DateTime bookedFor = DateTime.now().add(const Duration(days: 1));
  DateTime? nextServiceDate;
  final code=TextEditingController(), reg=TextEditingController(), model=TextEditingController(), owner=TextEditingController();
  final assetHours=TextEditingController(), assetNotes=TextEditingController();
  final farmer=TextEditingController(), phone=TextEditingController(), location=TextEditingController(), acres=TextEditingController(), rate=TextEditingController(), notes=TextEditingController();
  final pay=TextEditingController(), reference=TextEditingController(), expense=TextEditingController(), expenseNote=TextEditingController(), estimatedHours=TextEditingController(text:'1');
  final maintenance=TextEditingController(), maintenanceCost=TextEditingController(), maintenanceHours=TextEditingController(), finishHours=TextEditingController();

  @override void initState(){super.initState();load();}
  @override void dispose(){
    tabs.dispose();
    for(final c in [code,reg,model,owner,assetHours,assetNotes,farmer,phone,location,acres,rate,notes,pay,reference,expense,expenseNote,estimatedHours,maintenance,maintenanceCost,maintenanceHours,finishHours]){c.dispose();}
    super.dispose();
  }

  String dateText(DateTime d)=>d.year.toString()+'-'+d.month.toString().padLeft(2,'0')+'-'+d.day.toString().padLeft(2,'0');
  String dateTimeText(DateTime d)=>dateText(d)+' '+d.hour.toString().padLeft(2,'0')+':'+d.minute.toString().padLeft(2,'0');
  double numberOf(Map<String,dynamic> row,String key)=>double.tryParse((row[key]??0).toString())??0;
  String money(double value)=>'KES '+value.toStringAsFixed(2);
  String operatorName(dynamic id){final found=operators.where((o)=>o['id'].toString()==(id??'').toString()).toList();return found.isEmpty?'Not assigned':found.first['display_name'].toString();}
  String labelCase(String value)=>value.replaceAll('_',' ').split(' ').map((s)=>s.isEmpty?s:s[0].toUpperCase()+s.substring(1)).join(' ');

  Future<void> load() async {
    if(mounted)setState((){loading=true;message='';});
    try{
      final b=await db.from('branches').select('id,code,name').eq('is_active',true).order('name');
      branches=List<Map<String,dynamic>>.from(b);
      if(branches.isEmpty)throw Exception('No branch is available to this account. Check its branch assignment.');
      if(branchId==null||!branches.any((x)=>x['id'].toString()==branchId)){branchId=branches.first['id'].toString();}
      await loadBranchData();
    }catch(e){if(mounted)setState((){loading=false;message='Could not load tractor services: '+friendlyError(e);});}
  }

  Future<void> loadBranchData() async {
    if(branchId==null)return;
    if(mounted)setState(()=>loading=true);
    try{
      final a=await db.from('tractor_assets').select().eq('branch_id',branchId!).order('created_at',ascending:false);
      final j=await db.from('tractor_service_jobs').select().eq('branch_id',branchId!).order('created_at',ascending:false);
      tractors=List<Map<String,dynamic>>.from(a);
      jobs=List<Map<String,dynamic>>.from(j);
      if(selectedTractor==null||!tractors.any((x)=>x['id'].toString()==selectedTractor)){selectedTractor=tractors.isEmpty?null:tractors.first['id'].toString();}
      if(selectedJob==null||!jobs.any((x)=>x['id'].toString()==selectedJob)){selectedJob=jobs.isEmpty?null:jobs.first['id'].toString();}
      if(selectedTractor!=null){
        final selected=tractors.firstWhere((x)=>x['id'].toString()==selectedTractor);
        assetHours.text=(selected['engine_hours']??0).toString();
      }
      financeMessage='';
      try{
        final p=await db.from('tractor_job_payments').select().eq('branch_id',branchId!).order('created_at',ascending:false);
        payments=List<Map<String,dynamic>>.from(p);
      }catch(e){payments=[];financeMessage='Payment history is restricted for this account.';}
      try{
        final x=await db.from('tractor_job_expenses').select().eq('branch_id',branchId!).order('created_at',ascending:false);
        expenses=List<Map<String,dynamic>>.from(x);
      }catch(e){expenses=[];financeMessage='Financial history is restricted for this account.';}
      try{
        final m=await db.from('tractor_maintenance_records').select().eq('branch_id',branchId!).order('created_at',ascending:false);
        maintenanceRecords=List<Map<String,dynamic>>.from(m);
      }catch(e){maintenanceRecords=[];}
      try{
        final c=await db.from('customers').select('id,full_name,phone').eq('active',true).order('full_name');
        customers=List<Map<String,dynamic>>.from(c);
      }catch(e){customers=[];}
      try{
        final assignments=await db.from('user_branch_assignments').select('user_id,ended_at').eq('branch_id',branchId!);
        final assignedIds=List<Map<String,dynamic>>.from(assignments).where((x)=>x['ended_at']==null).map((x)=>x['user_id'].toString()).toSet();
        final roles=await db.from('user_role_assignments').select('user_id,role_id').eq('is_active',true);
        final workerIds=List<Map<String,dynamic>>.from(roles).where((x)=>x['role_id'].toString()=='4'&&assignedIds.contains(x['user_id'].toString())).map((x)=>x['user_id'].toString()).toSet().toList();
        if(workerIds.isNotEmpty){
          final staff=await db.from('profiles').select('id,display_name,phone').inFilter('id',workerIds).order('display_name');
          operators=List<Map<String,dynamic>>.from(staff);
        }else{operators=[];}
      }catch(e){operators=[];}
      if(selectedOperatorId!=null&&!operators.any((x)=>x['id'].toString()==selectedOperatorId)){selectedOperatorId=null;}
      if(selectedCustomerId!=null&&!customers.any((x)=>x['id'].toString()==selectedCustomerId)){selectedCustomerId=null;}
      if(mounted)setState(()=>loading=false);
    }catch(e){if(mounted)setState((){loading=false;message='Could not load this branch tractor records: '+friendlyError(e);});}
  }

  Future<void> changeBranch(String? value) async {
    if(value==null||value==branchId)return;
    setState((){branchId=value;selectedTractor=null;selectedJob=null;selectedCustomerId=null;selectedOperatorId=null;message='';});
    await loadBranchData();
  }

  Future<void> registerTractor() async {
    final hours=double.tryParse(assetHours.text.trim())??0;
    if(branchId==null||code.text.trim().isEmpty||model.text.trim().isEmpty||hours<0){setState(()=>message='Enter a tractor code, make/model and a valid engine-hour reading.');return;}
    setState(()=>saving=true);
    try{
      await db.from('tractor_assets').insert({
        'branch_id':branchId,'tractor_code':code.text.trim(),'registration_number':reg.text.trim().isEmpty?null:reg.text.trim(),
        'make_model':model.text.trim(),'ownership_type':ownership,'owner_name':owner.text.trim().isEmpty?null:owner.text.trim(),
        'engine_hours':hours,'notes':assetNotes.text.trim().isEmpty?null:assetNotes.text.trim(),'created_by':db.auth.currentUser!.id
      });
      code.clear();reg.clear();model.clear();owner.clear();assetHours.text='0';assetNotes.clear();
      setState(()=>message='Tractor registered successfully.');await loadBranchData();
    }catch(e){setState(()=>message='Could not register tractor: '+friendlyError(e));}
    if(mounted)setState(()=>saving=false);
  }

  Future<void> saveTractorDetails() async {
    if(selectedTractor==null){setState(()=>message='Select a tractor first.');return;}
    final hours=double.tryParse(assetHours.text.trim());
    if(hours==null||hours<0){setState(()=>message='Enter a valid engine-hour reading.');return;}
    setState(()=>saving=true);
    try{
      await db.from('tractor_assets').update({'engine_hours':hours,'notes':assetNotes.text.trim().isEmpty?null:assetNotes.text.trim(),'status':tractorStatus}).eq('id',selectedTractor!);
      setState(()=>message='Tractor details updated.');await loadBranchData();
    }catch(e){setState(()=>message='Could not update tractor: '+friendlyError(e));}
    if(mounted)setState(()=>saving=false);
  }

  Future<void> chooseBookingDate() async {
    final picked=await showDatePicker(context:context,initialDate:bookedFor,firstDate:DateTime.now().subtract(const Duration(days:1)),lastDate:DateTime(2100));
    if(picked==null||!mounted)return;
    setState(()=>bookedFor=DateTime(picked.year,picked.month,picked.day,bookedFor.hour,bookedFor.minute));
  }
  Future<void> chooseBookingTime() async {
    final picked=await showTimePicker(context:context,initialTime:TimeOfDay.fromDateTime(bookedFor));
    if(picked==null||!mounted)return;
    setState(()=>bookedFor=DateTime(bookedFor.year,bookedFor.month,bookedFor.day,picked.hour,picked.minute));
  }
  Future<void> chooseNextServiceDate() async {
    final picked=await showDatePicker(context:context,initialDate:nextServiceDate??DateTime.now().add(const Duration(days:30)),firstDate:DateTime.now(),lastDate:DateTime(2100));
    if(picked!=null&&mounted)setState(()=>nextServiceDate=picked);
  }

  Future<void> bookJob() async {
    final area=acres.text.trim().isEmpty?null:double.tryParse(acres.text.trim());
    final unitRate=double.tryParse(rate.text.trim());
    final duration=double.tryParse(estimatedHours.text.trim());
    final selectedCustomer=customers.where((x)=>x['id'].toString()==selectedCustomerId).toList();
    final customerName=selectedCustomer.isNotEmpty?selectedCustomer.first['full_name'].toString():farmer.text.trim();
    final customerPhone=selectedCustomer.isNotEmpty?(selectedCustomer.first['phone']??'').toString():phone.text.trim();
    if(branchId==null||selectedTractor==null||customerName.isEmpty||location.text.trim().isEmpty||unitRate==null||unitRate<0||duration==null||duration<=0||(acres.text.trim().isNotEmpty&&(area==null||area<=0))){
      setState(()=>message='Choose a tractor and enter farmer, farm location, valid area (if applicable), estimated duration and rate.');return;
    }
    final tractor=tractors.where((x)=>x['id'].toString()==selectedTractor).toList();
    if(tractor.isEmpty||['maintenance','inactive'].contains(tractor.first['status'])){setState(()=>message='This tractor is not available for booking.');return;}
    setState(()=>saving=true);
    try{
      await db.from('tractor_service_jobs').insert({
        'job_number':'TRJ-'+DateTime.now().millisecondsSinceEpoch.toString(),'branch_id':branchId,'tractor_id':selectedTractor,
        'customer_id':selectedCustomerId,'farmer_name':customerName,'farmer_phone':customerPhone.isEmpty?null:customerPhone,
        'service_type':service,'service_location':location.text.trim(),'area_acres':area,'booked_for':bookedFor.toUtc().toIso8601String(),'estimated_hours':duration,
        'operator_id':selectedOperatorId,'rate':unitRate,'total_charge':(area??1)*unitRate,'status':'booked',
        'notes':notes.text.trim().isEmpty?null:notes.text.trim(),'recorded_by':db.auth.currentUser!.id
      });
      farmer.clear();phone.clear();location.clear();acres.clear();rate.clear();notes.clear();estimatedHours.text='1';selectedCustomerId=null;selectedOperatorId=null;
      setState(()=>message='Booking saved. The job has been added to the schedule.');await loadBranchData();
    }catch(e){setState(()=>message='Could not save booking: '+friendlyError(e));}
    if(mounted)setState(()=>saving=false);
  }

  Future<void> refreshTractorStatus(String tractorId) async {
    try{
      final asset=await db.from('tractor_assets').select('status').eq('id',tractorId).single();
      if(asset['status']=='maintenance'||asset['status']=='inactive')return;
      final active=await db.from('tractor_service_jobs').select('status').eq('tractor_id',tractorId).inFilter('status',['booked','confirmed','in_progress']);
      final rows=List<Map<String,dynamic>>.from(active);
      final next=rows.any((x)=>x['status']=='in_progress')?'working':rows.isNotEmpty?'booked':'available';
      await db.from('tractor_assets').update({'status':next}).eq('id',tractorId);
    }catch(_){}
  }

  Future<void> assignTractorToSelectedJob() async {
    if (selectedJob == null || selectedTractor == null) {
      setState(() => message = 'Select a pending booking and an available tractor.');
      return;
    }
    final selected = jobs.where((j) => j['id'].toString() == selectedJob).toList();
    final asset = tractors.where((t) => t['id'].toString() == selectedTractor).toList();
    if (selected.isEmpty || selected.first['status'] != 'awaiting_director_assignment') {
      setState(() => message = 'This booking is not waiting for tractor assignment.');
      return;
    }
    if (asset.isEmpty || asset.first['status'] != 'available') {
      setState(() => message = 'Choose a tractor that is currently available.');
      return;
    }
    setState(() => saving = true);
    try {
      await db.rpc('director_assign_tractor_to_service_job', params: {
        'p_job_id': selectedJob,
        'p_tractor_id': selectedTractor,
      });
      setState(() => message = 'Tractor assigned. The booking is now in the job schedule.');
      await loadBranchData();
    } catch (e) {
      setState(() => message = 'Could not assign tractor: ' + friendlyError(e));
    }
    if (mounted) setState(() => saving = false);
  }

  Future<void> updateJobStatus(String nextStatus) async {
    if(selectedJob==null){setState(()=>message='Select a service job first.');return;}
    final selected=jobs.where((x)=>x['id'].toString()==selectedJob).toList();
    if(selected.isEmpty)return;
    final job=selected.first;
    final update=<String,dynamic>{'status':nextStatus};
    if(nextStatus=='in_progress')update['started_at']=DateTime.now().toUtc().toIso8601String();
    if(nextStatus=='completed'){
      final hours=double.tryParse(finishHours.text.trim());
      if(hours==null||hours<=0){setState(()=>message='Enter the actual hours worked before completing the job.');return;}
      update['hours_worked']=hours;update['completed_at']=DateTime.now().toUtc().toIso8601String();
    }
    setState(()=>saving=true);
    try{
      await db.from('tractor_service_jobs').update(update).eq('id',selectedJob!);
      if(nextStatus=='completed'){
        // A database trigger updates fleet engine hours atomically when the job is completed.
        finishHours.clear();
      }
      await refreshTractorStatus(job['tractor_id'].toString());
      setState(()=>message='Job status updated to '+labelCase(nextStatus)+'.');await loadBranchData();
    }catch(e){setState(()=>message='Could not update job: '+friendlyError(e));}
    if(mounted)setState(()=>saving=false);
  }

  Future<void> recordPayment() async {
    final amount=double.tryParse(pay.text.trim());
    if(selectedJob==null||amount==null||amount<=0){setState(()=>message='Select a job and enter a valid payment amount.');return;}
    if(paymentMethod!='cash'&&reference.text.trim().isEmpty){setState(()=>message='Enter the transaction reference or manual receipt note.');return;}
    setState(()=>saving=true);
    try{
      final result=await db.rpc('record_tractor_job_payment',params:{'p_job_id':selectedJob,'p_amount':amount,'p_method':paymentMethod,'p_reference':reference.text.trim().isEmpty?null:reference.text.trim()});
      pay.clear();reference.clear();
      setState(()=>message='Payment recorded: '+result['payment_number'].toString()+' • '+result['status'].toString()+'.');
      await loadBranchData();
    }catch(e){setState(()=>message='Could not record payment: '+friendlyError(e));}
    if(mounted)setState(()=>saving=false);
  }

  Future<void> verifyPayment(Map<String,dynamic> payment) async {
    final referenceController=TextEditingController(text:(payment['provider_reference']??'').toString());
    final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Verify payment'),
      content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Payment '+payment['payment_number'].toString()+' • '+money(numberOf(payment,'amount'))),
        Text('Method: '+labelCase(payment['method'].toString())),
        const SizedBox(height:12),
        const Text('Only verify after checking the actual cash, M-Pesa or bank transaction, or the manual payment receipt.'),
        const SizedBox(height:8),
        TextField(controller:referenceController,decoration:const InputDecoration(labelText:'Transaction reference',border:OutlineInputBorder()))
      ]),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirm verification'))
      ]
    ));
    if(confirmed!=true){referenceController.dispose();return;}
    setState(()=>saving=true);
    try{
      final result=await db.rpc('verify_tractor_job_payment',params:{
        'p_payment_id':payment['id'].toString(),
        'p_transaction_reference':referenceController.text.trim()
      });
      setState(()=>message='Payment '+result['payment_number'].toString()+' verified.');
      await loadBranchData();
    }catch(e){setState(()=>message='Could not verify payment: '+friendlyError(e));}
    referenceController.dispose();
    if(mounted)setState(()=>saving=false);
  }

  Future<void> recordExpense() async {
    final amount=double.tryParse(expense.text.trim());
    if(selectedJob==null||amount==null||amount<=0){setState(()=>message='Select a job and enter a valid expense amount.');return;}
    setState(()=>saving=true);
    try{
      await db.from('tractor_job_expenses').insert({
        'job_id':selectedJob,'branch_id':branchId,'expense_type':expenseType,'description':expenseNote.text.trim().isEmpty?null:expenseNote.text.trim(),
        'amount':amount,'paid_by_owner':payer,'recorded_by':db.auth.currentUser!.id
      });
      expense.clear();expenseNote.clear();setState(()=>message='Expense saved to this job.');await loadBranchData();
    }catch(e){setState(()=>message='Could not save expense: '+friendlyError(e));}
    if(mounted)setState(()=>saving=false);
  }

  Future<void> saveMaintenance() async {
    final cost=double.tryParse(maintenanceCost.text.trim())??0;
    final hours=maintenanceHours.text.trim().isEmpty?null:double.tryParse(maintenanceHours.text.trim());
    if(selectedTractor==null||maintenance.text.trim().isEmpty||cost<0||(maintenanceHours.text.trim().isNotEmpty&&(hours==null||hours<0))){
      setState(()=>message='Select a tractor, describe the work and enter valid cost/hour readings.');return;
    }
    setState(()=>saving=true);
    try{
      await db.from('tractor_maintenance_records').insert({
        'tractor_id':selectedTractor,'branch_id':branchId,'maintenance_type':maintenanceType,
        'description':maintenance.text.trim(),'cost':cost,'engine_hours':hours,
        'next_service_date':nextServiceDate==null?null:dateText(nextServiceDate!),
        'recorded_by':db.auth.currentUser!.id
      });
      await db.from('tractor_assets').update({'status':'maintenance',if(hours!=null)'engine_hours':hours}).eq('id',selectedTractor!);
      maintenance.clear();maintenanceCost.clear();maintenanceHours.clear();nextServiceDate=null;
      setState(()=>message='Maintenance record saved. Tractor status set to maintenance until it is released.');await loadBranchData();
    }catch(e){setState(()=>message='Could not save maintenance: '+friendlyError(e));}
    if(mounted)setState(()=>saving=false);
  }

  Future<void> releaseTractor() async {
    if(selectedTractor==null){setState(()=>message='Select a tractor first.');return;}
    setState(()=>saving=true);
    try{
      await db.from('tractor_assets').update({'status':'available'}).eq('id',selectedTractor!).eq('status','maintenance');
      await refreshTractorStatus(selectedTractor!);
      setState(()=>message='Tractor released from maintenance.');await loadBranchData();
    }catch(e){setState(()=>message='Could not release tractor: '+friendlyError(e));}
    if(mounted)setState(()=>saving=false);
  }

  DateTime reportStart(){
    final now=DateTime.now();
    if(reportPeriod=='daily')return DateTime(now.year,now.month,now.day);
    if(reportPeriod=='weekly')return DateTime(now.year,now.month,now.day-(now.weekday-1));
    if(reportPeriod=='monthly')return DateTime(now.year,now.month,1);
    return DateTime(2000,1,1);
  }
  List<Map<String,dynamic>> inPeriod(List<Map<String,dynamic>> rows){
    final start=reportStart();
    return rows.where((x){final d=DateTime.tryParse((x['created_at']??'').toString());return d!=null&&!d.isBefore(start);}).toList();
  }
  void showReceipt(Map<String,dynamic> p) {
    final found=jobs.where((x)=>x['id'].toString()==p['job_id'].toString()).toList();
    final job=found.isEmpty?<String,dynamic>{}:found.first;
    final jobPayments=payments.where((x)=>x['job_id'].toString()==p['job_id'].toString()).toList();
    final verified=jobPayments.where((x)=>x['status']=='verified').fold<double>(0,(sum,x)=>sum+numberOf(x,'amount'));
    final total=numberOf(job,'total_charge');
    showTajirReceipt(context,
      receiptNumber:(p['payment_number']??'—').toString(),
      receiptType:'Tractor service payment receipt',
      partyLabel:'Customer',
      partyName:(job['farmer_name']??'Service customer').toString(),
      date:(p['created_at']??'').toString(),
      amount:numberOf(p,'amount'),
      invoiceTotal:total,
      totalPaid:verified,
      balance:(total-verified).clamp(0,double.infinity).toDouble(),
      method:(p['method']??'—').toString(),
      status:(p['status']??'pending').toString(),
      reference:(p['provider_reference']??'').toString(),
      details:['Job: ${job['job_number']??'—'}','Service: ${job['service_type']??'Tractor service'}'],
    );
  }

  Widget field(TextEditingController c,String label,{bool number=false,int lines=1})=>Padding(
    padding:const EdgeInsets.only(bottom:10),
    child:TextField(controller:c,maxLines:lines,keyboardType:number?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,
      decoration:InputDecoration(labelText:label,border:const OutlineInputBorder()))
  );
  Widget dropdown(String label,String? value,List<String> values,ValueChanged<String?> change)=>Padding(
    padding:const EdgeInsets.only(bottom:10),
    child:DropdownButtonFormField<String>(value:value,decoration:InputDecoration(labelText:label,border:const OutlineInputBorder()),
      items:values.map((v)=>DropdownMenuItem(value:v,child:Text(labelCase(v)))).toList(),onChanged:change)
  );
  Widget button(String label,VoidCallback fn)=>SizedBox(width:double.infinity,child:FilledButton(onPressed:saving?null:fn,child:Text(saving?'Saving…':label)));
  Widget branchPicker()=>Padding(padding:const EdgeInsets.fromLTRB(14,8,14,4),child:DropdownButtonFormField<String>(
    value:branchId,decoration:const InputDecoration(labelText:'Branch',border:OutlineInputBorder(),isDense:true),
    items:branches.map((b)=>DropdownMenuItem(value:b['id'].toString(),child:Text(b['name'].toString()+' ('+b['code'].toString()+')'))).toList(),
    onChanged:branches.length>1?changeBranch:null
  ));
  Widget tractorPicker()=>Padding(padding:const EdgeInsets.only(bottom:10),child:DropdownButtonFormField<String>(
    value:selectedTractor,decoration:const InputDecoration(labelText:'Tractor',border:OutlineInputBorder()),
    items:tractors.map((t)=>DropdownMenuItem(value:t['id'].toString(),child:Text(t['tractor_code'].toString()+' • '+t['make_model'].toString()))).toList(),
    onChanged:(v)=>setState((){
      selectedTractor=v;
      final found=tractors.where((x)=>x['id'].toString()==v).toList();
      if(found.isNotEmpty){assetHours.text=(found.first['engine_hours']??0).toString();tractorStatus=(found.first['status']??'available').toString();assetNotes.text=(found.first['notes']??'').toString();}
    })
  ));
  Widget jobPicker()=>Padding(padding:const EdgeInsets.only(bottom:10),child:DropdownButtonFormField<String>(
    value:selectedJob,decoration:const InputDecoration(labelText:'Service job',border:OutlineInputBorder()),
    items:jobs.map((j)=>DropdownMenuItem(value:j['id'].toString(),child:Text(j['job_number'].toString()+' • '+j['farmer_name'].toString()))).toList(),
    onChanged:(v)=>setState(()=>selectedJob=v)
  ));

  Widget fleetTab()=>ListView(padding:const EdgeInsets.all(14),children:[
    const Text('Register tractor',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold)),
    field(code,'Tractor code / fleet number'),field(reg,'Registration number'),field(model,'Make and model'),
    dropdown('Ownership type',ownership,['company','leased','third_party'],(v)=>setState(()=>ownership=v??'company')),
    field(owner,'Owner name (if leased or third-party)'),field(assetHours,'Current engine hours',number:true),field(assetNotes,'Tractor notes',lines:2),
    button('Register tractor',registerTractor),
    const Divider(height:30),Text('Fleet records ('+tractors.length.toString()+')',style:const TextStyle(fontWeight:FontWeight.bold)),
    if(tractors.isEmpty)const Padding(padding:EdgeInsets.all(12),child:Text('No tractors registered for this branch yet.')),
    ...tractors.map((t)=>Card(child:ListTile(
      leading:const Icon(Icons.agriculture,color:brandGreen),
      title:Text(t['tractor_code'].toString()+' • '+t['make_model'].toString()),
      subtitle:Text((t['registration_number']??'No registration').toString()+' • '+labelCase(t['ownership_type'].toString())+' • '+numberOf(t,'engine_hours').toStringAsFixed(1)+' engine hours'),
      trailing:Text(labelCase((t['status']??'available').toString())),
      onTap:()=>setState((){
        selectedTractor=t['id'].toString();assetHours.text=(t['engine_hours']??0).toString();
        assetNotes.text=(t['notes']??'').toString();tractorStatus=(t['status']??'available').toString();
      })
    ))),
    const Divider(height:30),const Text('Update selected tractor',style:TextStyle(fontWeight:FontWeight.bold)),
    tractorPicker(),field(assetHours,'Engine-hour reading',number:true),field(assetNotes,'Notes',lines:2),
    dropdown('Fleet status',tractorStatus,['available','booked','working','maintenance','inactive'],(v)=>setState(()=>tractorStatus=v??'available')),
    button('Save tractor details',saveTractorDetails),
    const Divider(height:30),const Text('Maintenance and repairs',style:TextStyle(fontWeight:FontWeight.bold)),
    tractorPicker(),dropdown('Maintenance type',maintenanceType,['routine_service','repair','oil_change','tyre','other'],(v)=>setState(()=>maintenanceType=v??'routine_service')),
    field(maintenance,'Work done / repair details',lines:2),field(maintenanceCost,'Maintenance cost (KES)',number:true),
    field(maintenanceHours,'Engine hours at service (optional)',number:true),
    TextButton.icon(onPressed:chooseNextServiceDate,icon:const Icon(Icons.calendar_month),label:Text(nextServiceDate==null?'Set next service date':'Next service: '+dateText(nextServiceDate!))),
    button('Save maintenance record',saveMaintenance),
    OutlinedButton.icon(onPressed:saving?null:releaseTractor,icon:const Icon(Icons.check_circle_outline),label:const Text('Release selected tractor from maintenance'))
  ]);

  Widget bookingTab()=>ListView(padding:const EdgeInsets.all(14),children:[
    const Text('Book tractor service',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold)),
    tractorPicker(),
    if(customers.isNotEmpty)Padding(padding:const EdgeInsets.only(bottom:10),child:DropdownButtonFormField<String>(
      value:selectedCustomerId,decoration:const InputDecoration(labelText:'Link an existing customer (optional)',border:OutlineInputBorder()),
      items:customers.map((c)=>DropdownMenuItem(value:c['id'].toString(),child:Text(c['full_name'].toString()+' • '+c['phone'].toString()))).toList(),
      onChanged:(v)=>setState((){
        selectedCustomerId=v;
        final found=customers.where((x)=>x['id'].toString()==v).toList();
        if(found.isNotEmpty){farmer.text=found.first['full_name'].toString();phone.text=(found.first['phone']??'').toString();}
      })
    )),
    field(farmer,'Farmer / customer name'),field(phone,'Customer phone number'),
    dropdown('Service type',service,['ploughing','planting','harrowing','transport','other'],(v)=>setState(()=>service=v??'ploughing')),
    field(location,'Farm location / village'),field(acres,'Area in acres (leave blank for flat-rate job)',number:true),
    field(estimatedHours,'Estimated job duration (hours)',number:true),field(rate,'Rate per acre or flat rate (KES)',number:true),
    if(operators.isNotEmpty)Padding(padding:const EdgeInsets.only(bottom:10),child:DropdownButtonFormField<String>(
      value:selectedOperatorId,decoration:const InputDecoration(labelText:'Assign operator / driver',border:OutlineInputBorder()),
      items:operators.map((o)=>DropdownMenuItem(value:o['id'].toString(),child:Text(o['display_name'].toString()+' • '+(o['phone']??'').toString()))).toList(),
      onChanged:(v)=>setState(()=>selectedOperatorId=v)
    )),
    Row(children:[
      Expanded(child:TextButton.icon(onPressed:chooseBookingDate,icon:const Icon(Icons.calendar_month),label:Text(dateText(bookedFor)))),
      Expanded(child:TextButton.icon(onPressed:chooseBookingTime,icon:const Icon(Icons.access_time),label:Text(bookedFor.hour.toString().padLeft(2,'0')+':'+bookedFor.minute.toString().padLeft(2,'0'))))
    ]),
    field(notes,'Booking notes / instructions',lines:2),
    if(double.tryParse(rate.text.trim())!=null)Padding(padding:const EdgeInsets.only(bottom:12),child:Text(
      'Quotation total: '+money((double.tryParse(rate.text.trim())??0)*(double.tryParse(acres.text.trim())??1)),
      style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16)
    )),
    button('Save booking and quotation',bookJob),
    const Divider(height:30),Text('Bookings ('+jobs.length.toString()+')',style:const TextStyle(fontWeight:FontWeight.bold)),
    ...jobs.map((j)=>Card(child:ListTile(
      leading:const Icon(Icons.event_available,color:brandGreen),
      title:Text(j['job_number'].toString()+' • '+j['farmer_name'].toString()),
      subtitle:Text(labelCase(j['service_type'].toString())+' • '+j['service_location'].toString()+' • '+dateTimeText((DateTime.tryParse((j['booked_for']??j['created_at']).toString())??DateTime.now()).toLocal())+' • '+numberOf(j,'estimated_hours').toStringAsFixed(1)+' hrs'),
      trailing:Text(money(numberOf(j,'total_charge'))+'\n'+labelCase(j['status'].toString()),textAlign:TextAlign.end),
      onTap:()=>setState(()=>selectedJob=j['id'].toString())
    )))
  ]);

  Widget jobControlTab()=>ListView(padding:const EdgeInsets.all(14),children:[
    const Text('Job scheduling and progress',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold)),
    jobPicker(),
    if(selectedJob!=null)...[
      ...jobs.where((j)=>j['id'].toString()==selectedJob).map((j)=>Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(j['job_number'].toString(),style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
        Text('Customer: '+j['farmer_name'].toString()+' • '+(j['farmer_phone']??'').toString()),
        Text('Service: '+labelCase(j['service_type'].toString())+' at '+j['service_location'].toString()),
        Text('Area: '+(j['area_acres']??'Flat rate').toString()+' acres • Estimated duration: '+numberOf(j,'estimated_hours').toStringAsFixed(1)+' hours • Rate: '+money(numberOf(j,'rate'))),
        Text('Quotation: '+money(numberOf(j,'total_charge'))+' • Status: '+labelCase(j['status'].toString())),
        Text('Tractor: '+(j['tractor_id']==null?'Awaiting TAJIR assignment':'Assigned fleet tractor')),
        Text('Operator: '+operatorName(j['operator_id'])),
        Text('Hours worked: '+numberOf(j,'hours_worked').toStringAsFixed(1)),
      ])))),
      const SizedBox(height:8),
      if(jobs.firstWhere((x)=>x['id'].toString()==selectedJob)['status']=='awaiting_director_assignment')...[
        const Text('This client booking needs a tractor. Select an available tractor below to assign it.',style:TextStyle(fontWeight:FontWeight.w600)),
        Padding(padding:const EdgeInsets.only(top:8,bottom:8),child:DropdownButtonFormField<String>(
          value:tractors.any((t)=>t['id'].toString()==selectedTractor&&t['status']=='available')?selectedTractor:null,
          decoration:const InputDecoration(labelText:'Available tractor for this booking',border:OutlineInputBorder()),
          items:tractors.where((t)=>t['status']=='available').map((t)=>DropdownMenuItem<String>(value:t['id'].toString(),child:Text(t['tractor_code'].toString()+' • '+t['make_model'].toString()))).toList(),
          onChanged:(v)=>setState(()=>selectedTractor=v),
        )),
        FilledButton.icon(onPressed:saving?null:assignTractorToSelectedJob,icon:const Icon(Icons.assignment_turned_in_outlined),label:const Text('Assign tractor to booking')),
      ],
      Wrap(spacing:8,runSpacing:8,children:[
        if(['booked'].contains(jobs.firstWhere((x)=>x['id'].toString()==selectedJob)['status']))OutlinedButton(onPressed:saving?null:()=>updateJobStatus('confirmed'),child:const Text('Confirm job')),
        if(['booked','confirmed'].contains(jobs.firstWhere((x)=>x['id'].toString()==selectedJob)['status']))FilledButton.tonal(onPressed:saving?null:()=>updateJobStatus('in_progress'),child:const Text('Start job')),
        if(jobs.firstWhere((x)=>x['id'].toString()==selectedJob)['status']=='in_progress')SizedBox(width:180,child:field(finishHours,'Actual hours worked',number:true)),
        if(jobs.firstWhere((x)=>x['id'].toString()==selectedJob)['status']=='in_progress')FilledButton(onPressed:saving?null:()=>updateJobStatus('completed'),child:const Text('Complete job')),
        if(!['completed','cancelled'].contains(jobs.firstWhere((x)=>x['id'].toString()==selectedJob)['status']))TextButton(onPressed:saving?null:()=>updateJobStatus('cancelled'),child:const Text('Cancel job'))
      ])
    ],
    const Divider(height:30),const Text('All service jobs',style:TextStyle(fontWeight:FontWeight.bold)),
    ...jobs.map((j)=>Card(child:ListTile(
      title:Text(j['job_number'].toString()+' • '+j['farmer_name'].toString()),
      subtitle:Text(labelCase(j['service_type'].toString())+' • '+labelCase(j['status'].toString())),
      trailing:Text(money(numberOf(j,'total_charge'))),
      onTap:()=>setState(()=>selectedJob=j['id'].toString())
    )))
  ]);

  Widget financeTab()=>ListView(padding:const EdgeInsets.all(14),children:[
    const Text('Payments, balances and costs',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold)),
    if(financeMessage.isNotEmpty)Padding(padding:const EdgeInsets.only(bottom:8),child:Text(financeMessage,style:const TextStyle(color:Colors.deepOrange))),
    jobPicker(),
    if(selectedJob!=null)...jobs.where((j)=>j['id'].toString()==selectedJob).map((j){
      final paid=payments.where((p)=>p['job_id'].toString()==selectedJob&&p['status']=='verified').fold<double>(0,(s,p)=>s+numberOf(p,'amount'));
      final due=numberOf(j,'total_charge')-paid;
      return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Job value: '+money(numberOf(j,'total_charge'))),
        Text('Verified payments: '+money(paid)),
        Text('Outstanding balance: '+money(due<0?0:due),style:const TextStyle(fontWeight:FontWeight.bold))
      ])));
    }),
    field(pay,'Payment amount (KES)',number:true),
    dropdown('Payment method',paymentMethod,['cash','mpesa','bank_transfer','other'],(v)=>setState(()=>paymentMethod=v??'cash')),
    if(paymentMethod!='cash')field(reference,paymentMethod=='other'?'Receipt / manual payment note':'Transaction reference'),button('Record payment',recordPayment),
    const Divider(height:30),const Text('Payment receipts',style:TextStyle(fontWeight:FontWeight.bold)),
    if(payments.isEmpty)const Text('No payment records visible for this branch or role.'),
    ...payments.map((p)=>Card(child:ListTile(
      leading:const Icon(Icons.receipt_long,color:brandGreen),title:Text(p['payment_number'].toString()+' • '+money(numberOf(p,'amount'))),
      subtitle:Text(labelCase(p['method'].toString())+' • '+labelCase(p['status'].toString())),
      trailing:Row(mainAxisSize:MainAxisSize.min,children:[
        if(p['status']=='pending')IconButton(tooltip:'Verify payment',onPressed:saving?null:()=>verifyPayment(p),icon:const Icon(Icons.verified,color:brandGreen)),
        IconButton(tooltip:'View receipt',onPressed:()=>showReceipt(p),icon:const Icon(Icons.visibility))
      ]),onTap:()=>showReceipt(p)
    ))),
    const Divider(height:30),const Text('Operating expenses',style:TextStyle(fontWeight:FontWeight.bold)),
    dropdown('Expense type',expenseType,['fuel','labour','transport','repair','other'],(v)=>setState(()=>expenseType=v??'fuel')),
    field(expenseNote,'Expense description'),field(expense,'Expense amount (KES)',number:true),
    dropdown('Paid by',payer,['Edu','Mercy'],(v)=>setState(()=>payer=v??'Edu')),button('Save job expense',recordExpense),
    ...expenses.take(20).map((x)=>Card(child:ListTile(
      leading:const Icon(Icons.money_off),title:Text(labelCase(x['expense_type'].toString())+' • '+money(numberOf(x,'amount'))),
      subtitle:Text((x['description']??'No description').toString()+' • Paid by '+(x['paid_by_owner']??'—').toString())
    ))),
    const Divider(height:30),const Text('Maintenance and repair history',style:TextStyle(fontWeight:FontWeight.bold)),
    ...maintenanceRecords.take(20).map((m)=>Card(child:ListTile(
      leading:const Icon(Icons.build_circle_outlined),title:Text(labelCase(m['maintenance_type'].toString())+' • '+money(numberOf(m,'cost'))),
      subtitle:Text((m['description']??'').toString()+' • '+(m['maintenance_date']??'').toString()+' • '+(m['next_service_date']??'No next service date').toString())
    )))
  ]);

  Widget reportCard(String title,double value,{bool highlight=false})=>Card(child:Padding(
    padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(title,style:const TextStyle(color:Colors.black54)),const SizedBox(height:5),
      Text(money(value),style:TextStyle(fontSize:20,fontWeight:FontWeight.bold,color:highlight?(value>=0?brandGreen:Colors.red):null))
    ])
  ));

  Widget reportsTab(){
    final p=inPeriod(payments);
    final x=inPeriod(expenses);
    final m=inPeriod(maintenanceRecords);
    final j=inPeriod(jobs);
    final received=p.where((r)=>r['status']=='verified').fold<double>(0,(s,r)=>s+numberOf(r,'amount'));
    final pending=p.where((r)=>r['status']=='pending').fold<double>(0,(s,r)=>s+numberOf(r,'amount'));
    final costs=x.fold<double>(0,(s,r)=>s+numberOf(r,'amount'))+m.fold<double>(0,(s,r)=>s+numberOf(r,'cost'));
    final invoiced=j.fold<double>(0,(s,r)=>s+numberOf(r,'total_charge'));
    final profit=received-costs;
    return ListView(padding:const EdgeInsets.all(14),children:[
      const Text('Tractor service reports',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
      dropdown('Reporting period',reportPeriod,['daily','weekly','monthly','overall'],(v)=>setState(()=>reportPeriod=v??'daily')),
      Text('From '+dateText(reportStart())+' • '+j.length.toString()+' jobs'),
      reportCard('Invoiced service charges',invoiced),
      reportCard('Payments received and verified',received),
      reportCard('Pending payments',pending),
      reportCard('Operating and maintenance expenses',costs),
      reportCard(profit>=0?'Net operating profit':'Net operating loss',profit,highlight:true),
      reportCard('Outstanding customer balances',invoiced-received),
      const Divider(height:24),const Text('Job status summary',style:TextStyle(fontWeight:FontWeight.bold)),
      ...['booked','confirmed','in_progress','completed','cancelled'].map((status){
        final count=j.where((r)=>r['status']==status).length;
        return ListTile(dense:true,title:Text(labelCase(status)),trailing:Text(count.toString(),style:const TextStyle(fontWeight:FontWeight.bold)));
      }),
      const Text('Profit is calculated from verified receipts less recorded expenses for the selected period. Pending M-Pesa/bank payments are not counted as received income.',style:TextStyle(fontSize:12,color:Colors.black54))
    ]);
  }

  @override Widget build(BuildContext context)=>Column(children:[
    const Padding(padding:EdgeInsets.fromLTRB(16,10,16,0),child:Align(alignment:Alignment.centerLeft,child:Text('Tractor Services',style:TextStyle(fontSize:24,fontWeight:FontWeight.bold)))),
    if(branches.isNotEmpty)branchPicker(),
    if(message.isNotEmpty)Padding(padding:const EdgeInsets.all(8),child:Text(message,style:TextStyle(color:message.startsWith('Could not')?Colors.red:brandGreen))),
    if(loading)const Expanded(child:Center(child:CircularProgressIndicator()))
    else Expanded(child:Column(children:[
      TabBar(controller:tabs,isScrollable:true,labelColor:brandGreen,tabs:const[
        Tab(icon:Icon(Icons.agriculture),text:'Fleet'),Tab(icon:Icon(Icons.event),text:'Bookings'),
        Tab(icon:Icon(Icons.assignment_turned_in),text:'Job control'),Tab(icon:Icon(Icons.payments),text:'Payments & costs'),
        Tab(icon:Icon(Icons.analytics),text:'Reports')
      ]),
      Expanded(child:TabBarView(controller:tabs,children:[fleetTab(),bookingTab(),jobControlTab(),financeTab(),reportsTab()]))
    ])),
    Align(alignment:Alignment.centerRight,child:TextButton.icon(onPressed:loading?null:load,icon:const Icon(Icons.refresh),label:const Text('Refresh')))
  ]);
}



class FinancialRecordsPage extends StatefulWidget {
  const FinancialRecordsPage({super.key});
  @override State<FinancialRecordsPage> createState() => _FinancialRecordsPageState();
}
class _FinancialRecordsPageState extends State<FinancialRecordsPage> {
  bool loading = false;
  String error = '';
  String period = 'This month';
  double revenue = 0, costOfGoods = 0, purchaseCostsTotal = 0, purchaseTotal = 0, customerReceipts = 0, pendingCustomerReceipts = 0, supplierPayments = 0, pendingSupplierPayments = 0, outstandingSupplierBalance = 0, outstandingBalance = 0;
  bool isDirector = false, isAccountant = false;
  Map<String,double> salesByPaymentMode = {}, verifiedReceiptsByMethod = {}, pendingReceiptsByMethod = {};
  List<Map<String,dynamic>> salesRows = [], purchaseCostRows = [], purchaseRows = [], customerPaymentRows = [], pendingCustomerPaymentRows = [], supplierPaymentRows = [], pendingSupplierPaymentRows = [], supplierPurchaseRows = [], supplierRows = [], supplierOffers = [];
  double numVal(dynamic v) => v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '') ?? 0;
  DateTime? get startDate {
    final now = DateTime.now();
    if (period == 'Today') return DateTime(now.year,now.month,now.day);
    if (period == 'This week') return DateTime(now.year,now.month,now.day).subtract(Duration(days:now.weekday-1));
    if (period == 'This month') return DateTime(now.year,now.month,1);
    if (period == 'This year') return DateTime(now.year,1,1);
    return null;
  }
  bool within(dynamic raw) {
    if (startDate == null || raw == null) return true;
    final date = DateTime.tryParse(raw.toString());
    return date != null && !date.isBefore(startDate!);
  }
  @override void initState() { super.initState(); load(); }
  Future<void> load() async {
    setState(() { loading = true; error = ''; });
    try {
      final db = Supabase.instance.client;
      final roles = await db.from('user_role_assignments').select('app_roles(code)').eq('user_id', db.auth.currentUser!.id).eq('is_active', true);
      final hasFinanceAccess = roles.any((r) => r['app_roles'] is Map && ['director','accountant','branch_manager'].contains((r['app_roles'] as Map)['code']));
      final directorAccess = roles.any((r) => r['app_roles'] is Map && (r['app_roles'] as Map)['code']=='director');
      final accountantAccess = roles.any((r) => r['app_roles'] is Map && (r['app_roles'] as Map)['code']=='accountant');
      if (!hasFinanceAccess) throw Exception('This financial workspace is available to TAJIR, Accountant and authorised Branch Manager accounts.');
      final data = await Future.wait<dynamic>([
        db.from('sales').select('id,sale_number,sale_date,total_amount,payment_mode,customer_id,customer:customers(full_name),sale_items(line_cost)').order('sale_date',ascending:false),
        db.from('purchase_costs').select('id,purchase_id,purchase_item_id,cost_type,amount,description,incurred_at').order('incurred_at',ascending:false),
        db.from('purchases').select('id,purchase_number,purchase_date,status,supplier_id,supplier_name,invoice_total,payment_mode,purchase_items(quantity,quantity_accepted,buying_price_per_unit)').order('purchase_date',ascending:false),
        db.from('customer_payments').select('id,payment_number,sale_id,amount,status,method,provider_reference,received_at,recorded_by,verified_by,recorder:profiles!customer_payments_recorded_by_fkey(display_name),verifier:profiles!customer_payments_verified_by_fkey(display_name)').order('received_at',ascending:false),
        db.from('supplier_payments').select('id,purchase_id,supplier_id,amount,status,method,payment_date,transaction_reference,notes,recorded_by,verified_by,recorder:profiles!supplier_payments_recorded_by_fkey(display_name),verifier:profiles!supplier_payments_verified_by_fkey(display_name),supplier:suppliers(business_name),purchase:purchases(purchase_number)').order('payment_date',ascending:false),
        db.from('supplier_purchase_payment_summary').select('*').order('purchase_date',ascending:false),
        db.from('suppliers').select('id,business_name,approval_status,is_active,contact_name,phone,created_at').order('created_at',ascending:false),
        if (directorAccess) db.from('supplier_product_offers').select('id,supplier_id,product_name,quantity,unit,proposed_price_per_unit,notes,status,created_at,supplier:suppliers(business_name,contact_name,phone)').order('created_at',ascending:false) else Future.value(const <Map<String,dynamic>>[]),
      ]);
      final sr = List<Map<String,dynamic>>.from(data[0]).where((r)=>within(r['sale_date'])).toList();
      final pcr = List<Map<String,dynamic>>.from(data[1]).where((r)=>within(r['incurred_at'])).toList();
      final pr = List<Map<String,dynamic>>.from(data[2]).where((r)=>within(r['purchase_date']) && r['status']=='accepted').toList();
      final allPaymentRows = List<Map<String,dynamic>>.from(data[3]);
      final allCustomerRows = allPaymentRows.where((r)=>within(r['received_at'])).toList();
      final cr = allCustomerRows.where((r)=>r['status']=='verified').toList();
      final pendingCr = allCustomerRows.where((r)=>r['status']=='pending').toList();
      final verifiedBySale=<String,double>{};
      for(final payment in allPaymentRows){
        if(payment['status']!='verified')continue;
        final saleId=payment['sale_id']?.toString();
        if(saleId!=null)verifiedBySale[saleId]=(verifiedBySale[saleId]??0)+numVal(payment['amount']);
      }
      final outstanding=sr.fold<double>(0,(sum,sale)=>sum+(numVal(sale['total_amount'])-(verifiedBySale[sale['id'].toString()]??0)).clamp(0,double.infinity).toDouble());
      final modeTotals=<String,double>{};
      for(final sale in sr){final mode=(sale['payment_mode']??'credit').toString();modeTotals[mode]=(modeTotals[mode]??0)+numVal(sale['total_amount']);}
      final verifiedMethods=<String,double>{};
      for(final payment in cr){final method=(payment['method']??'other').toString();verifiedMethods[method]=(verifiedMethods[method]??0)+numVal(payment['amount']);}
      final pendingMethods=<String,double>{};
      for(final payment in pendingCr){final method=(payment['method']??'other').toString();pendingMethods[method]=(pendingMethods[method]??0)+numVal(payment['amount']);}
      final allSupplierPayments = List<Map<String,dynamic>>.from(data[4]);
      final spr = allSupplierPayments.where((r)=>within(r['payment_date'])&&r['status']=='verified').toList();
      final pendingSpr = allSupplierPayments.where((r)=>r['status']=='pending').toList();
      final supplierPurchases = List<Map<String,dynamic>>.from(data[5]);
      final supplierRecords = List<Map<String,dynamic>>.from(data[6]);
      final supplierOfferRecords = List<Map<String,dynamic>>.from(data[7]);
      double rev=0,cogs=0,buy=0;
      for(final row in sr) {
        rev += numVal(row['total_amount']);
        for(final item in List<dynamic>.from(row['sale_items'] ?? const [])) { if(item is Map) cogs += numVal(item['line_cost']); }
      }
      for(final row in pr) {
        for(final item in List<dynamic>.from(row['purchase_items'] ?? const [])) {
          if(item is Map) buy += numVal(item['quantity_accepted'] ?? item['quantity']) * numVal(item['buying_price_per_unit']);
        }
      }
      if(!mounted)return;
      setState(() {
        salesRows=sr; purchaseCostRows=pcr; purchaseRows=pr; customerPaymentRows=cr; pendingCustomerPaymentRows=pendingCr; supplierPaymentRows=spr; pendingSupplierPaymentRows=pendingSpr; supplierPurchaseRows=supplierPurchases; supplierRows=supplierRecords; supplierOffers=supplierOfferRecords; isDirector=directorAccess; isAccountant=accountantAccess;
        revenue=rev; costOfGoods=cogs; purchaseCostsTotal=pcr.fold(0.0,(v,r)=>v+numVal(r['amount']));
        purchaseTotal=buy; customerReceipts=cr.fold(0.0,(v,r)=>v+numVal(r['amount']));
        pendingCustomerReceipts=pendingCr.fold(0.0,(v,r)=>v+numVal(r['amount']));
        supplierPayments=spr.fold(0.0,(v,r)=>v+numVal(r['amount']));
        pendingSupplierPayments=pendingSpr.fold(0.0,(v,r)=>v+numVal(r['amount']));
        outstandingSupplierBalance=supplierPurchases.fold(0.0,(v,r)=>v+numVal(r['outstanding_balance']));
        outstandingBalance=outstanding; salesByPaymentMode=modeTotals; verifiedReceiptsByMethod=verifiedMethods; pendingReceiptsByMethod=pendingMethods;
      });
    } catch(e) { if(mounted)setState(()=>error=friendlyError(e)); }
    finally { if(mounted)setState(()=>loading=false); }
  }
  Future<void> recordCustomerPayment() async {
    try {
      final db=Supabase.instance.client;
      final allResults=await Future.wait<dynamic>([
        db.from('sales').select('id,sale_number,sale_date,total_amount,customer:customers(full_name)').order('sale_date',ascending:false),
        db.from('customer_payments').select('sale_id,amount,status').inFilter('status',['pending','verified']),
      ]);
      final allSales=List<Map<String,dynamic>>.from(allResults[0]);
      final allPayments=List<Map<String,dynamic>>.from(allResults[1]);
      final paidBySale=<String,double>{};
      for(final p in allPayments){
        final id=p['sale_id']?.toString();
        if(id==null)continue;
        paidBySale[id]=(paidBySale[id]??0)+numVal(p['amount']);
      }
      double dueFor(Map<String,dynamic> sale)=>(numVal(sale['total_amount'])-(paidBySale[sale['id'].toString()]??0)).clamp(0,double.infinity).toDouble();
      final openSales=allSales.where((sale)=>dueFor(sale)>0.009).toList();
      if(openSales.isEmpty){
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('There are no customer sale balances waiting for payment.')));
        return;
      }
      String selectedSaleId=openSales.first['id'].toString();
      String method='cash';
      final amountController=TextEditingController();
      final referenceController=TextEditingController();
      final accepted=await showDialog<bool>(context:context,builder:(dialogContext)=>StatefulBuilder(builder:(dialogContext,setDialogState)=>AlertDialog(
        title:const Text('Record customer payment'),
        content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          DropdownButtonFormField<String>(
            value:selectedSaleId,
            isExpanded:true,
            items:openSales.map((sale){
              final customer=(sale['customer'] as Map?)?.cast<String,dynamic>()??{};
              return DropdownMenuItem<String>(value:sale['id'].toString(),
                child:Text((sale['sale_number']??'Sale').toString()+' • '+(customer['full_name']??'Customer').toString()+' • Due KES '+dueFor(sale).toStringAsFixed(2),overflow:TextOverflow.ellipsis));
            }).toList(),
            onChanged:(v)=>setDialogState(()=>selectedSaleId=v??selectedSaleId),
            decoration:const InputDecoration(labelText:'Sale / customer balance'),
          ),
          TextField(controller:amountController,keyboardType:const TextInputType.numberWithOptions(decimal:true),
            decoration:const InputDecoration(labelText:'Payment amount (KES)')),
          DropdownButtonFormField<String>(
            value:method,
            items:const [
              DropdownMenuItem(value:'cash',child:Text('Cash')),
              DropdownMenuItem(value:'mpesa',child:Text('M-Pesa')),
              DropdownMenuItem(value:'bank_transfer',child:Text('Bank transfer')),
              DropdownMenuItem(value:'other',child:Text('Other / manual payment')),
            ],
            onChanged:(v)=>setDialogState(()=>method=v??'cash'),
            decoration:const InputDecoration(labelText:'Payment method'),
          ),
          if(method!='cash')TextField(controller:referenceController,
            decoration:InputDecoration(labelText:method=='other'?'Receipt / manual note':'Payment reference')),
          const SizedBox(height:6),
          const Text('M-Pesa, bank transfers and other/manual payments remain pending until verified. Cash is recorded as received.',style:TextStyle(fontSize:12,color:Colors.black54)),
        ]),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Record payment')),
        ],
      )));
      if(accepted==true){
        final amount=double.tryParse(amountController.text.trim());
        if(amount==null||amount<=0)throw const FormatException('Enter a payment amount greater than zero.');
        final selected=allSales.firstWhere((sale)=>sale['id'].toString()==selectedSaleId);
        if(amount>dueFor(selected)+0.009)throw const FormatException('Payment exceeds the remaining sale balance.');
        if(method!='cash'&&referenceController.text.trim().isEmpty)throw const FormatException('Enter the transaction reference or manual receipt note.');
        final result=await db.rpc('record_customer_sale_payment',params:{
          'p_sale_id':selectedSaleId,'p_amount':amount,'p_method':method,'p_reference':referenceController.text.trim(),
        });
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(
          'Payment recorded: '+result['payment_number'].toString()+'. Unallocated balance: KES '+(result['unallocated_balance']??0).toString(),
        )));
        await load();
      }
      amountController.dispose();
      referenceController.dispose();
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not record customer payment: '+friendlyError(e))));
    }
  }

  Future<void> verifyCustomerPayment(Map<String,dynamic> payment) async {
    try{
      await Supabase.instance.client.rpc('verify_customer_sale_payment',params:{'p_payment_id':payment['id']});
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Customer payment verified.')));
      await load();
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not verify customer payment: '+friendlyError(e))));
    }
  }


  Future<void> approveSupplier(Map<String,dynamic> supplier) async {
    final uid=Supabase.instance.client.auth.currentUser?.id;
    if(!isDirector||uid==null)return;
    try{
      await Supabase.instance.client.from('suppliers').update({
        'approval_status':'active','is_active':true,'approved_by':uid,
        'approved_at':DateTime.now().toUtc().toIso8601String(),
      }).eq('id',supplier['id'].toString()).eq('approval_status','pending');
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text((supplier['business_name']??'Supplier').toString()+' approved.')));
      await load();
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not approve supplier: '+friendlyError(e))));
    }
  }

  Future<void> verifySupplierPayment(Map<String,dynamic> payment) async {
    final referenceController=TextEditingController(text:(payment['transaction_reference']??'').toString());
    final supplier=(payment['supplier'] as Map?)?.cast<String,dynamic>()??{};
    final accepted=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Verify supplier payment'),
      content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text((supplier['business_name']??'Supplier').toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
        Text('KES '+numVal(payment['amount']).toStringAsFixed(2)+' • '+(payment['method']??'').toString()),
        const SizedBox(height:8),
        const Text('Verify against the actual cash receipt, M-Pesa/bank transaction or manual receipt evidence.'),
        const SizedBox(height:8),
        TextField(controller:referenceController,decoration:const InputDecoration(labelText:'Transaction reference / receipt note',border:OutlineInputBorder())),
      ]),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirm verification')),
      ],
    ));
    if(accepted!=true){referenceController.dispose();return;}
    try{
      await Supabase.instance.client.rpc('verify_supplier_purchase_payment',params:{
        'p_payment_id':payment['id'].toString(),
        'p_transaction_reference':referenceController.text.trim(),
      });
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Supplier payment verified.')));
      await load();
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not verify supplier payment: '+friendlyError(e))));
    }finally{referenceController.dispose();}
  }

  Future<void> recordSupplierPayment([String? requestedPurchaseId]) async {
    final eligible=supplierPurchaseRows.where((purchase){
      final supplierId=(purchase['supplier_id']??'').toString();
      final supplier=supplierRows.where((r)=>r['id'].toString()==supplierId).toList();
      return numVal(purchase['uncommitted_balance'])>0.009 &&
        supplier.isNotEmpty && supplier.first['approval_status']=='active' && supplier.first['is_active']==true;
    }).toList();
    if(eligible.isEmpty){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('No supplier invoice is ready for payment. Approve its supplier first, or record a purchase.')));
      return;
    }
    String selectedPurchaseId=eligible.any((r)=>r['purchase_id'].toString()==requestedPurchaseId)
      ?requestedPurchaseId!:eligible.first['purchase_id'].toString();
    String mode='cash';
    final amountController=TextEditingController();
    final referenceController=TextEditingController();
    final splitEntries=<_SaleSplitPaymentEntry>[_SaleSplitPaymentEntry(),_SaleSplitPaymentEntry(method:'mpesa')];
    final accepted=await showDialog<bool>(context:context,builder:(dialogContext)=>StatefulBuilder(builder:(dialogContext,setDialogState)=>AlertDialog(
      title:const Text('Record supplier payment'),
      content:SizedBox(width:520,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        DropdownButtonFormField<String>(
          value:selectedPurchaseId,isExpanded:true,
          items:eligible.map((purchase)=>DropdownMenuItem<String>(
            value:purchase['purchase_id'].toString(),
            child:Text((purchase['purchase_number']??'Purchase').toString()+' • '+(purchase['supplier_name']??'Supplier').toString()+' • Due KES '+numVal(purchase['uncommitted_balance']).toStringAsFixed(2),overflow:TextOverflow.ellipsis),
          )).toList(),
          onChanged:(v)=>setDialogState(()=>selectedPurchaseId=v??selectedPurchaseId),
          decoration:const InputDecoration(labelText:'Supplier invoice'),
        ),
        DropdownButtonFormField<String>(
          value:mode,
          items:const [
            DropdownMenuItem(value:'cash',child:Text('Cash')),
            DropdownMenuItem(value:'mpesa',child:Text('M-Pesa')),
            DropdownMenuItem(value:'bank_transfer',child:Text('Bank transfer')),
            DropdownMenuItem(value:'credit',child:Text('Credit / pay later')),
            DropdownMenuItem(value:'split',child:Text('Split / multiple methods')),
            DropdownMenuItem(value:'other',child:Text('Other / manual payment')),
          ],
          onChanged:(v)=>setDialogState(()=>mode=v??'cash'),
          decoration:const InputDecoration(labelText:'Payment mode'),
        ),
        if(mode=='credit')
          const Padding(padding:EdgeInsets.only(top:8),child:Text('No payment is recorded now. The full supplier invoice remains outstanding until payments are entered.',style:TextStyle(fontSize:12,color:Colors.black54))),
        if(mode=='split')...[
          const Padding(padding:EdgeInsets.only(top:8,bottom:4),child:Text('Add at least two different payment methods. Each entry is linked to this same supplier invoice.',style:TextStyle(fontSize:12,color:Colors.black54))),
          ...List.generate(splitEntries.length,(index){
            final entry=splitEntries[index];
            return Card(child:Padding(padding:const EdgeInsets.all(8),child:Column(children:[
              Row(children:[
                Expanded(child:DropdownButtonFormField<String>(
                  value:entry.method,
                  items:const [
                    DropdownMenuItem(value:'cash',child:Text('Cash')),
                    DropdownMenuItem(value:'mpesa',child:Text('M-Pesa')),
                    DropdownMenuItem(value:'bank_transfer',child:Text('Bank transfer')),
                    DropdownMenuItem(value:'other',child:Text('Other / manual')),
                  ],
                  onChanged:(v)=>setDialogState(()=>entry.method=v??'cash'),
                  decoration:InputDecoration(labelText:'Payment '+(index+1).toString()+' method'),
                )),
                IconButton(onPressed:splitEntries.length<=2?null:()=>setDialogState(()=>splitEntries.removeAt(index)),icon:const Icon(Icons.delete_outline)),
              ]),
              TextField(controller:entry.amount,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Amount (KES)')),
              if(entry.method!='cash')TextField(controller:entry.reference,decoration:InputDecoration(labelText:entry.method=='other'?'Manual receipt note':'Transaction reference')),
            ])));
          }),
          Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:()=>setDialogState(()=>splitEntries.add(_SaleSplitPaymentEntry())),icon:const Icon(Icons.add),label:const Text('Add payment entry'))),
        ],
        if(mode!='credit'&&mode!='split')...[
          TextField(controller:amountController,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Payment amount (KES)')),
          if(mode!='cash')TextField(controller:referenceController,decoration:InputDecoration(labelText:mode=='other'?'Manual receipt note':'Transaction reference')),
        ],
      ]))),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Save supplier payment')),
      ],
    )));
    if(accepted!=true){
      amountController.dispose();referenceController.dispose();for(final e in splitEntries)e.dispose();return;
    }
    try{
      final selected=eligible.firstWhere((r)=>r['purchase_id'].toString()==selectedPurchaseId);
      final payments=<Map<String,dynamic>>[];
      if(mode=='split'){
        final methods=<String>{};double total=0;
        if(splitEntries.length<2)throw const FormatException('Split payment needs at least two entries.');
        for(final entry in splitEntries){
          final amount=double.tryParse(entry.amount.text.trim());
          final reference=entry.reference.text.trim();
          if(amount==null||amount<=0)throw const FormatException('Enter a positive amount for every split payment entry.');
          if(entry.method!='cash'&&reference.isEmpty)throw const FormatException('Add a reference or manual receipt note for every non-cash split entry.');
          methods.add(entry.method);total+=amount;
          payments.add({'method':entry.method,'amount':amount,'reference':reference,'notes':entry.method=='other'?reference:null});
        }
        if(methods.length<2)throw const FormatException('Split payment must use at least two different methods.');
        if(total>numVal(selected['uncommitted_balance'])+0.009)throw const FormatException('Supplier payments exceed the remaining invoice balance.');
      }else if(mode!='credit'){
        final amount=double.tryParse(amountController.text.trim());
        final reference=referenceController.text.trim();
        if(amount==null||amount<=0)throw const FormatException('Enter a positive supplier payment amount.');
        if(mode!='cash'&&reference.isEmpty)throw const FormatException('Enter the transaction reference or manual receipt note.');
        if(amount>numVal(selected['uncommitted_balance'])+0.009)throw const FormatException('Supplier payment exceeds the remaining invoice balance.');
        payments.add({'method':mode,'amount':amount,'reference':reference,'notes':mode=='other'?reference:null});
      }else if(numVal(selected['verified_paid'])+numVal(selected['pending_paid'])>0.009){
        throw const FormatException('This invoice already has payment entries. Add another payment instead of changing it to credit.');
      }
      final result=await Supabase.instance.client.rpc('record_supplier_purchase_payments',params:{
        'p_purchase_id':selectedPurchaseId,'p_payment_mode':mode,'p_payments':payments,
      });
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(
        'Supplier payment saved. Verified: KES '+numVal(result['verified_paid']).toStringAsFixed(2)+
        ' • Pending: KES '+numVal(result['pending_paid']).toStringAsFixed(2)+
        ' • Balance due: KES '+numVal(result['outstanding_balance']).toStringAsFixed(2),
      )));
      await load();
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not record supplier payment: '+friendlyError(e))));
    }finally{
      amountController.dispose();referenceController.dispose();for(final e in splitEntries)e.dispose();
    }
  }

  Widget pendingPaymentsSection() => Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Divider(height:24),
    const Text('Pending customer payments',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
    if(pendingCustomerPaymentRows.isEmpty)const Padding(padding:EdgeInsets.symmetric(vertical:8),child:Text('No customer payments are waiting for verification.')),
    ...pendingCustomerPaymentRows.take(40).map((p)=>ListTile(
      dense:true,
      title:Text((p['payment_number']??'Payment').toString()+' • '+(p['method']??'').toString()),
      subtitle:Text('KES '+numVal(p['amount']).toStringAsFixed(2)+' • '+(p['received_at']??'Awaiting confirmation').toString()+'\nRecorded by: '+(((p['recorder'] as Map?)?['display_name'])??'Account not identified').toString()+' • Reference: '+(p['provider_reference']??'Not supplied').toString()),
      trailing:(isDirector||isAccountant)?FilledButton.tonal(onPressed:loading?null:()=>verifyCustomerPayment(p),child:const Text('Verify')):const Text('Awaiting TAJIR / Accountant'),
    )),
  ]);

  Widget pendingSupplierPaymentsSection() => Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Divider(height:24),
    const Text('Pending supplier payments',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
    if(pendingSupplierPaymentRows.isEmpty)const Padding(padding:EdgeInsets.symmetric(vertical:8),child:Text('No supplier payments are waiting for verification.')),
    ...pendingSupplierPaymentRows.take(40).map((p){
      final supplier=(p['supplier'] as Map?)?.cast<String,dynamic>()??{};
      final purchase=(p['purchase'] as Map?)?.cast<String,dynamic>()??{};
      return ListTile(
        dense:true,
        title:Text((supplier['business_name']??'Supplier').toString()+' • '+(purchase['purchase_number']??'Purchase').toString()),
        subtitle:Text('KES '+numVal(p['amount']).toStringAsFixed(2)+' • '+(p['method']??'').toString()+' • Reference: '+(p['transaction_reference']??'Not supplied').toString()+'\nRecorded by: '+_paymentPerson(p['recorder'])),
        trailing:FilledButton.tonal(onPressed:loading?null:()=>verifySupplierPayment(p),child:const Text('Verify')),
      );
    }),
  ]);

  Widget supplierPurchaseSection() => Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Divider(height:24),
    const Text('Supplier invoices and balances',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
    if(supplierPurchaseRows.isEmpty)const Padding(padding:EdgeInsets.symmetric(vertical:8),child:Text('No supplier invoices are recorded yet.')),
    ...supplierPurchaseRows.take(40).map((r){
      final supplier=supplierRows.where((x)=>x['id'].toString()==(r['supplier_id']??'').toString()).toList();
      final approved=supplier.isNotEmpty&&supplier.first['approval_status']=='active'&&supplier.first['is_active']==true;
      final balance=numVal(r['outstanding_balance']);
      final canPay=approved&&numVal(r['uncommitted_balance'])>0.009;
      return Card(child:ListTile(
        title:Text((r['purchase_number']??'Purchase').toString()+' • '+(r['supplier_name']??'Supplier').toString()),
        subtitle:Text('Invoice: '+cash(numVal(r['invoice_total']))+' • Verified: '+cash(numVal(r['verified_paid']))+' • Pending: '+cash(numVal(r['pending_paid']))+'\nBalance due: '+cash(balance)+' • '+(r['payment_status']??'unpaid').toString().replaceAll('_',' ')),
        isThreeLine:true,
        trailing:canPay?IconButton(tooltip:'Record supplier payment',onPressed:loading?null:()=>recordSupplierPayment(r['purchase_id'].toString()),icon:const Icon(Icons.payments_outlined,color:brandGreen))
          :Text(approved?'Settled / pending':'Awaiting supplier approval',style:const TextStyle(fontSize:10,color:Colors.black54),textAlign:TextAlign.center),
      ));
    }),
  ]);

  Widget pendingSupplierApprovalsSection() {
    if(!isDirector)return const SizedBox.shrink();
    final pending=supplierRows.where((r)=>r['approval_status']=='pending').toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Divider(height:24),
      const Text('Suppliers awaiting TAJIR approval',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
      if(pending.isEmpty)const Padding(padding:EdgeInsets.symmetric(vertical:8),child:Text('No suppliers are waiting for approval.')),
      ...pending.map((supplier)=>Card(child:ListTile(
        leading:const Icon(Icons.store_outlined),
        title:Text((supplier['business_name']??'Supplier').toString()),
        subtitle:Text((supplier['contact_name']??'Contact not provided').toString()+' • '+(supplier['phone']??'No phone').toString()),
        trailing:FilledButton.tonal(onPressed:loading?null:()=>approveSupplier(supplier),child:const Text('Approve')),
      ))),
    ]);
  }


  Future<void> reviewSupplierOffer(Map<String,dynamic> offer, String nextStatus) async {
    if (!isDirector || loading) return;
    try {
      await Supabase.instance.client.from('supplier_product_offers').update({
        'status': nextStatus,
        'reviewed_by': Supabase.instance.client.auth.currentUser!.id,
        'reviewed_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', offer['id']);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Supplier offer ' + nextStatus + '.')));
      await load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
  }

  Widget supplierProductOffersSection() {
    if (!isDirector) return const SizedBox.shrink();
    final pending = supplierOffers.where((r) => r['status'] == 'pending').toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Divider(height: 24),
      const Text('Product offers from TAJIR suppliers', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      if (pending.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No supplier product offers are awaiting review.')),
      ...pending.map((offer) {
        final supplier = (offer['supplier'] as Map?)?.cast<String,dynamic>() ?? {};
        final notes = (offer['notes'] ?? '').toString();
        return Card(child: Padding(padding: const EdgeInsets.all(10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.inventory_2_outlined),
            title: Text((offer['product_name'] ?? 'Product').toString()),
            subtitle: Text((supplier['business_name'] ?? 'Supplier').toString() + ' • ' + (supplier['contact_name'] ?? '').toString() + ' • ' + (supplier['phone'] ?? '').toString())),
          Text(offer['quantity'].toString() + ' ' + offer['unit'].toString() + ' • Proposed price KES ' + numVal(offer['proposed_price_per_unit']).toStringAsFixed(2) + ' per unit'),
          if (notes.isNotEmpty) Text('Details: ' + notes),
          Wrap(spacing: 8, children: [
            FilledButton.tonal(onPressed: loading ? null : () => reviewSupplierOffer(offer, 'accepted'), child: const Text('Accept offer')),
            TextButton(onPressed: loading ? null : () => reviewSupplierOffer(offer, 'declined'), child: const Text('Decline')),
          ]),
        ])));
      }),
    ]);
  }

  String _paymentPerson(dynamic value) {
    if (value is Map && value['display_name'] != null) return value['display_name'].toString();
    return 'Not recorded';
  }
  Widget paymentAuditSection(String title, List<Map<String,dynamic>> rows, {required String dateField, required String nameField, required String referenceField}) => Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Divider(height:24),Text(title,style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
    if(rows.isEmpty) const Padding(padding:EdgeInsets.symmetric(vertical:8),child:Text('No records for this period.')),
    ...rows.take(40).map((r){
      final supplier=(r['supplier'] as Map?)?.cast<String,dynamic>()??{};
      final customer=(r['customer'] as Map?)?.cast<String,dynamic>()??{};
      final isSupplier=title.toLowerCase().contains('supplier');
      final amount=numVal(r['amount']);
      return ListTile(dense:true,title:Text((r[nameField]??title).toString()),
        subtitle:Text((r[dateField]??'').toString()+' • '+(r['method']??'').toString()+' • '+(r['status']??'').toString()+'\nRecorded by: '+_paymentPerson(r['recorder'])+' • Verified by: '+_paymentPerson(r['verifier'])+'\nReference: '+(r[referenceField]??'Not supplied').toString()),
        trailing:Text(cash(amount)),
        onTap:()=>showTajirReceipt(context,
          receiptNumber:(r[nameField]??'Payment').toString(),receiptType:isSupplier?'Supplier payment receipt':'Customer payment receipt',
          partyLabel:isSupplier?'Supplier':'Customer',
          partyName:(isSupplier?supplier['business_name']:customer['full_name'])?.toString()??(isSupplier?'Supplier':'Customer'),
          date:(r[dateField]??'').toString(),amount:amount,totalPaid:r['status']=='verified'?amount:0,
          balance:r['status']=='verified'?0:amount,method:(r['method']??'—').toString(),
          status:(r['status']??'pending').toString(),reference:(r[referenceField]??'').toString(),
          details:['Invoice: '+((r['purchase'] as Map?)?['purchase_number']??'—').toString()],
        ),
      );
    }),
  ]);

  Widget paymentBreakdowns() => Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Divider(height:24),const Text('Sales by payment option',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
    ...const ['cash','mpesa','bank_transfer','credit','split','other'].map((mode)=>ListTile(dense:true,title:Text(mode=='mpesa'?'M-Pesa':mode.replaceAll('_',' ')),trailing:Text(cash(salesByPaymentMode[mode]??0)))),
    const SizedBox(height:8),const Text('Verified and pending receipts by actual payment method',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
    ...const ['cash','mpesa','bank_transfer','other'].map((method)=>ListTile(dense:true,title:Text(method=='mpesa'?'M-Pesa':method.replaceAll('_',' ')),subtitle:Text('Pending: '+cash(pendingReceiptsByMethod[method]??0)),trailing:Text('Verified: '+cash(verifiedReceiptsByMethod[method]??0)))),
    const Text('Split sales are included under Split; receipts are itemised under the methods used. Credit sales remain in outstanding balances until payments are verified.',style:TextStyle(fontSize:12,color:Colors.black54)),
  ]);

  String cash(double v) => 'KSh ' + v.toStringAsFixed(2);
  Widget metric(String title,double value,{bool highlight=false}) => Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(title,style:const TextStyle(fontSize:13,color:Colors.black54)),const SizedBox(height:5),
    Text(cash(value),style:TextStyle(fontSize:19,fontWeight:FontWeight.bold,color:highlight?Colors.green: null)),
  ])));
  Widget section(String title,List<Map<String,dynamic>> rows,String dateField,String amountField,String nameField,{String? extraField}) => Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Divider(height:24),Text(title,style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
    if(rows.isEmpty) const Padding(padding:EdgeInsets.symmetric(vertical:8),child:Text('No records for this period.')),
    ...rows.take(40).map((r){
      final isSale=title.toLowerCase().contains('sales');
      final isPurchase=title.toLowerCase().contains('purchase');
      final customer=(r['customer'] as Map?)?.cast<String,dynamic>()??{};
      final amount=numVal(r[amountField]);
      final items=(r[isPurchase?'purchase_items':'sale_items'] as List?)??const [];
      final itemDetails=items.take(8).map((item){
        final row=(item as Map).cast<String,dynamic>();
        final hasQuantity=row.containsKey('quantity_accepted')||row.containsKey('quantity');
        final quantity=numVal(row['quantity_accepted']??row['quantity']);
        final unitPrice=numVal(row['buying_price_per_unit']??row['line_cost']);
        return hasQuantity
          ? 'Item: Qty '+quantity.toStringAsFixed(2)+' • Unit price KSh '+unitPrice.toStringAsFixed(2)
          : 'Item line amount: KSh '+unitPrice.toStringAsFixed(2);
      }).toList();
      return ListTile(dense:true,title:Text((r[nameField]??title).toString()),
        subtitle:Text((r[dateField]??'').toString()+(extraField==null?'':' • '+(r[extraField]??'').toString())),
        trailing:Text(cash(amount)),
        onTap:()=>showTajirReceipt(context,
          receiptNumber:(r[nameField]??'Transaction').toString(),
          receiptType:isSale?'Sales receipt':isPurchase?'Purchase receipt':'Expense voucher',
          partyLabel:isSale?'Customer':isPurchase?'Supplier':'Record',
          partyName:isSale?(customer['full_name']??'Customer').toString():isPurchase?(r['supplier_name']??'Supplier').toString():(r[nameField]??title).toString(),
          date:(r[dateField]??'').toString(),amount:amount,method:(r['payment_mode']??'—').toString(),
          status:(r['status']??'recorded').toString(),showSettlement:false,
          details:[...itemDetails,if(extraField!=null)'Type: '+(r[extraField]??'—').toString()],
        ),
      );
    }),
  ]);
  @override Widget build(BuildContext context) {
    final gross = revenue-costOfGoods;
    final net = gross;
    return RefreshIndicator(onRefresh:load,child:ListView(padding:const EdgeInsets.all(16),children:[
      const Text('Financial Records & Profit',style:TextStyle(fontSize:23,fontWeight:FontWeight.bold)),
      Wrap(spacing:8,runSpacing:8,children:[
        OutlinedButton.icon(onPressed:loading?null:recordCustomerPayment,icon:const Icon(Icons.payments_outlined),label:const Text('Record customer payment')),
        OutlinedButton.icon(onPressed:loading?null:recordSupplierPayment,icon:const Icon(Icons.store_mall_directory_outlined),label:const Text('Record supplier payment')),
      ]),
      const Text('TAJIR and Accountant reports • amounts in Kenya shillings'),
      const SizedBox(height:12),
      DropdownButtonFormField<String>(value:period,decoration:const InputDecoration(labelText:'Reporting period',border:OutlineInputBorder()),
        items:const ['Today','This week','This month','This year','All time'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),
        onChanged:(v){if(v!=null){setState(()=>period=v);load();}}),
      if(loading) const LinearProgressIndicator(),
      if(error.isNotEmpty) Padding(padding:const EdgeInsets.all(10),child:Text('Unable to load records: '+error,style:const TextStyle(color:Colors.red))),
      const SizedBox(height:8),
      GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:MediaQuery.of(context).size.width>600?2:1,childAspectRatio:3.8,children:[
        metric('Sales revenue',revenue),metric('Cost of goods sold',costOfGoods),
        metric('Trading profit (including landed stock cost)',gross,highlight:true),metric('Purchase-related expenses',purchaseCostsTotal),
        metric('Net trading result before other overheads',net,highlight:true),metric('Accepted purchases / stock cost',purchaseTotal),
        metric('Verified customer receipts',customerReceipts),metric('Pending customer payments',pendingCustomerReceipts),metric('Outstanding customer balances',outstandingBalance),metric('Verified supplier payments',supplierPayments),metric('Pending supplier payments',pendingSupplierPayments),metric('Outstanding supplier balances',outstandingSupplierBalance),
      ]),
      paymentBreakdowns(),
      section('Sales records',salesRows,'sale_date','total_amount','sale_number',extraField:'payment_mode'),
      section('Expenses attached to purchases',purchaseCostRows,'incurred_at','amount','cost_type'),
      section('Accepted purchases',purchaseRows,'purchase_date','invoice_total','purchase_number',extraField:'supplier_name'),
      paymentAuditSection('Verified customer payments',customerPaymentRows,dateField:'received_at',nameField:'payment_number',referenceField:'provider_reference'),
      pendingPaymentsSection(),
      pendingSupplierApprovalsSection(),
      supplierProductOffersSection(),
      supplierPurchaseSection(),
      pendingSupplierPaymentsSection(),
      paymentAuditSection('Verified supplier payments',supplierPaymentRows,dateField:'payment_date',nameField:'transaction_reference',referenceField:'transaction_reference'),
      const Padding(padding:EdgeInsets.only(top:14),child:Text('Profit method: trading profit = recorded sales revenue less the cost of goods sold. Purchase-related costs such as transport, loading, labour and drying are attached to each purchase and included in landed stock cost, so they are not deducted a second time. This is trading profit before any separate business overheads. Figures depend on complete and correctly approved records.',style:TextStyle(fontSize:12,color:Colors.black54))),
      Align(alignment:Alignment.centerRight,child:TextButton.icon(onPressed:loading?null:load,icon:const Icon(Icons.refresh),label:const Text('Refresh'))),
    ]));
  }
}

class FormPage extends StatelessWidget {
  final String title; final List<Widget> children;
  const FormPage({super.key,required this.title,required this.children});
  @override Widget build(BuildContext context)=>ListView(padding:const EdgeInsets.all(18),children:[
    Text(title,style:const TextStyle(fontSize:24,fontWeight:FontWeight.bold)),const SizedBox(height:12),
    Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(children:[...children.map((w)=>Padding(padding:const EdgeInsets.only(bottom:12),child:w))]))),
  ]);
}

Widget liveKgPriceSummary({required String quantityText, required String unitPriceText, required String quantityUnit}) {
  final enteredQuantity = double.tryParse(quantityText.trim());
  final enteredPrice = double.tryParse(unitPriceText.trim());
  if (enteredQuantity == null || enteredPrice == null || enteredQuantity <= 0 || enteredPrice < 0) return const SizedBox.shrink();
  final quantityKg = quantityUnit == 'KG' ? enteredQuantity : enteredQuantity * kgPerBag;
  final pricePerKg = quantityUnit == 'KG' ? enteredPrice : enteredPrice / kgPerBag;
  final total = quantityKg * pricePerKg;
  return Card(color: brandGreen.withOpacity(.07), child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    const Text('LIVE KG PRICE CALCULATION', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
    const SizedBox(height: 5),
    Text('${quantityKg.toStringAsFixed(2)} KG  •  ${(quantityKg / kgPerBag).toStringAsFixed(3)} bags'),
    Text('Price: KES ${pricePerKg.toStringAsFixed(2)} per KG'),
    Text('Total: KES ${total.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
  ])));
}

Widget field(TextEditingController c,String label,{bool number=false,VoidCallback? onChanged})=>TextField(controller:c,onChanged:onChanged==null?null:(_)=>onChanged(),keyboardType:number?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,decoration:InputDecoration(labelText:label,border:const OutlineInputBorder()));
Widget actionButton(String label,bool busy,VoidCallback fn)=>SizedBox(width:double.infinity,child:FilledButton(onPressed:busy?null:fn,child:Text(busy?'Saving…':label)));

class DemoLoginPage extends StatefulWidget {
  const DemoLoginPage({super.key});
  @override
  State<DemoLoginPage> createState() => _DemoLoginPageState();
}

class _DemoLoginPageState extends State<DemoLoginPage> {
  final phone = TextEditingController();
  final pin = TextEditingController();
  String? error;

  @override
  void dispose() {
    phone.dispose();
    pin.dispose();
    super.dispose();
  }

  void signIn() {
    final digits = phone.text.replaceAll(RegExp(r'[^0-9]'), '');
    final validPhone = (digits.length == 10 && digits.startsWith('0')) ||
        (digits.length == 12 && digits.startsWith('254'));
    if (!validPhone) {
      setState(() => error = 'Enter a valid Kenyan phone number, e.g. 07XXXXXXXX.');
      return;
    }
    if (pin.text.trim().length != 6 || int.tryParse(pin.text.trim()) == null) {
      setState(() => error = 'Enter a six-digit demo PIN.');
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const PreviewHome()),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const BrandMark(),
                  const SizedBox(height: 22),
                  Text('TAJIR demo sign in', style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 8),
                  const Text('Use a phone number and any six-digit PIN to explore the demo.', textAlign: TextAlign.center),
                  const SizedBox(height: 18),
                  TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone number', hintText: '07XXXXXXXX', border: OutlineInputBorder())),
                  const SizedBox(height: 12),
                  TextField(controller: pin, keyboardType: TextInputType.number, obscureText: true, maxLength: 6, decoration: const InputDecoration(labelText: 'Six-digit demo PIN', border: OutlineInputBorder(), counterText: '')),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(error!, style: const TextStyle(color: Colors.red)),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(width: double.infinity, child: FilledButton(onPressed: signIn, child: const Text('Enter demo'))),
                  const SizedBox(height: 8),
                  if (tajirBackendConfigured)
                    TextButton(
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CustomerAuthPage())),
                      child: const Text('New customer? Create an account with phone number'),
                    ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: Colors.orange.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                    child: const Text('DEMO ONLY: This screen does not send an SMS, verify ownership of the phone number, create an account, or save a PIN. Demo entries stay on this device screen and are not sent to the live database.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class PreviewHome extends StatefulWidget {
  const PreviewHome({super.key});
  @override
  State<PreviewHome> createState() => _PreviewHomeState();
}

class _PreviewHomeState extends State<PreviewHome> {
  int index = 0;
  DateTime selectedDate = DateTime.now();
  String product = 'Maize';
  String entryUnit = 'BAGS';
  String beanVariety = 'Rosecoco';
  String fertilizerType = 'DAP';
  final beanVarieties = <String>['Rosecoco', 'Wairimu', 'Canadian Wonder', 'Mwitemania', 'Mwezi Moja', 'Nyayo'];
  final fertilizerTypes = <String>['DAP', 'CAN', 'NPK', 'Urea', 'Planting fertilizer', 'Top-dressing fertilizer'];
  final quantity = TextEditingController();
  final price = TextEditingController();
  final purchases = <Map<String, String>>[];
  final sales = <Map<String, String>>[];
  final openingStocks = <Map<String, String>>[];
  String message = '';

  @override
  void dispose() {
    quantity.dispose();
    price.dispose();
    super.dispose();
  }

  Future<void> addChoice(List<String> choices, bool isBean) async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isBean ? 'Add bean variety' : 'Add fertilizer type'),
        content: TextField(controller: controller, autofocus: true, decoration: const InputDecoration(labelText: 'Name')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            final text = controller.text.trim();
            if (text.isNotEmpty) Navigator.pop(context, text);
          }, child: const Text('Add')),
        ],
      ),
    );
    controller.dispose();
    if (value != null && value.trim().isNotEmpty && !choices.contains(value.trim())) {
      setState(() {
        choices.add(value.trim());
        if (isBean) { beanVariety = value.trim(); } else { fertilizerType = value.trim(); }
      });
    }
  }

  Future<void> chooseDate() async {
    final picked = await showDatePicker(context: context, initialDate: selectedDate,
        firstDate: DateTime(2020), lastDate: DateTime(2100));
    if (picked != null) setState(() => selectedDate = picked);
  }

  void saveEntry(bool isSale) {
    final enteredQ = double.tryParse(quantity.text.trim());
    final enteredP = double.tryParse(price.text.trim());
    final q = enteredQ == null ? null : (entryUnit == 'KG' ? enteredQ / kgPerBag : enteredQ);
    final p = enteredP == null ? null : (entryUnit == 'KG' ? enteredP * kgPerBag : enteredP);
    if (q == null || q <= 0 || p == null || p < 0) {
      setState(() => message = 'Enter a valid quantity and price.');
      return;
    }
    final item = <String, String>{
      'date': '${selectedDate.year}-${selectedDate.month.toString().padLeft(2, '0')}-${selectedDate.day.toString().padLeft(2, '0')}',
      'product': product,
      'variety': product == 'Beans' ? beanVariety : product == 'Fertilizer' ? fertilizerType : '—',
      'quantity': q.toString(),
      'price': p.toStringAsFixed(2),
      'entered_unit': entryUnit,
    };
    setState(() {
      (isSale ? sales : purchases).insert(0, item);
      message = isSale ? 'Sale added to this preview.' : 'Purchase added to this preview.';
      quantity.clear();
      price.clear();
    });
  }

  Widget entryPage(bool isSale) {
    final records = isSale ? sales : purchases;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(isSale ? 'Record a sale' : 'Record a purchase',
            style: const TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text('Preview mode: entries stay on this screen and are not saved to the live database.',
            style: TextStyle(color: Colors.deepOrange, fontSize: 12)),
        const SizedBox(height: 16),
        Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
          SizedBox(width: double.infinity, child: OutlinedButton.icon(
            onPressed: chooseDate, icon: const Icon(Icons.calendar_month),
            label: Text('Date: ${selectedDate.year}-${selectedDate.month.toString().padLeft(2, '0')}-${selectedDate.day.toString().padLeft(2, '0')}'),
          )),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: product,
            decoration: const InputDecoration(labelText: 'Product', border: OutlineInputBorder()),
            items: const ['Maize', 'Beans', 'Fertilizer'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
            onChanged: (v) => setState(() { product = v ?? 'Maize'; message = ''; }),
          ),
          if (product == 'Beans') ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: beanVariety,
              decoration: const InputDecoration(labelText: 'Bean variety', border: OutlineInputBorder()),
              items: beanVarieties.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
              onChanged: (v) => setState(() => beanVariety = v ?? beanVarieties.first),
            ),
            TextButton.icon(onPressed: () => addChoice(beanVarieties, true),
                icon: const Icon(Icons.add), label: const Text('Add another bean variety')),
          ],
          if (product == 'Fertilizer') ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: fertilizerType,
              decoration: const InputDecoration(labelText: 'Fertilizer type', border: OutlineInputBorder()),
              items: fertilizerTypes.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
              onChanged: (v) => setState(() => fertilizerType = v ?? fertilizerTypes.first),
            ),
            TextButton.icon(onPressed: () => addChoice(fertilizerTypes, false),
                icon: const Icon(Icons.add), label: const Text('Add another fertilizer type')),
          ],
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: entryUnit,
            decoration: const InputDecoration(labelText: 'Quantity and price unit', border: OutlineInputBorder()),
            items: const [DropdownMenuItem(value: 'BAGS', child: Text('Bags (1 bag = 90 KG)')), DropdownMenuItem(value: 'KG', child: Text('Kilograms (KG)'))],
            onChanged: (v) => setState(() => entryUnit = v ?? 'BAGS'),
          ),
          const SizedBox(height: 12),
          TextField(controller: quantity, keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'Quantity (${entryUnit == 'KG' ? 'KG' : 'bags'})', border: const OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: isSale ? 'Selling price per ${entryUnit == 'KG' ? 'KG' : 'bag'} (KES)' : 'Buying price per ${entryUnit == 'KG' ? 'KG' : 'bag'} (KES)',
                  border: const OutlineInputBorder())),
          if (quantity.text.trim().isNotEmpty && price.text.trim().isNotEmpty) Text('Equivalent: ${(double.tryParse(quantity.text.trim()) == null ? 0 : (entryUnit == 'KG' ? double.parse(quantity.text.trim()) / kgPerBag : double.parse(quantity.text.trim()))).toStringAsFixed(3)} bags • ${(double.tryParse(price.text.trim()) == null ? 0 : (entryUnit == 'KG' ? double.parse(price.text.trim()) * kgPerBag : double.parse(price.text.trim()))).toStringAsFixed(2)} KES per bag'),
          const SizedBox(height: 16),
          SizedBox(width: double.infinity, child: FilledButton.icon(
              onPressed: () => saveEntry(isSale), icon: const Icon(Icons.save),
              label: Text(isSale ? 'Add sale' : 'Add purchase'))),
          if (message.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10),
              child: Text(message, style: const TextStyle(color: Colors.green))),
        ]))),
        const SizedBox(height: 16),
        Text(isSale ? 'Preview sales (${records.length})' : 'Preview purchases (${records.length})',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        if (records.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No entries added yet.')),
        ...records.map((r) => Card(child: ListTile(
          title: Text('${r['product']} • ${r['variety']}'),
          subtitle: Text('${r['date']}  |  ${r['quantity']} bags (${((double.tryParse(r['quantity'] ?? '0') ?? 0) * kgPerBag).toStringAsFixed(1)} KG)'),
          trailing: Text('KES ${r['price']}'),
        ))),
      ],
    );
  }

  Future<void> addOpeningStock() async {
    final qtyController = TextEditingController();
    final costController = TextEditingController();
    String selectedProduct = 'Maize';
    String selectedBean = beanVarieties.first;
    String selectedFertilizer = fertilizerTypes.first;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, refreshDialog) => AlertDialog(
        title: const Text('Enter opening stock'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(
            value: selectedProduct,
            decoration: const InputDecoration(labelText: 'Product'),
            items: const ['Maize', 'Beans', 'Fertilizer'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
            onChanged: (v) => refreshDialog(() => selectedProduct = v ?? 'Maize'),
          ),
          if (selectedProduct == 'Beans') DropdownButtonFormField<String>(
            value: selectedBean, decoration: const InputDecoration(labelText: 'Bean variety'),
            items: beanVarieties.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
            onChanged: (v) => refreshDialog(() => selectedBean = v ?? beanVarieties.first),
          ),
          if (selectedProduct == 'Fertilizer') DropdownButtonFormField<String>(
            value: selectedFertilizer, decoration: const InputDecoration(labelText: 'Fertilizer type'),
            items: fertilizerTypes.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
            onChanged: (v) => refreshDialog(() => selectedFertilizer = v ?? fertilizerTypes.first),
          ),
          TextField(controller: qtyController, keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Quantity already in store (bags)')),
          TextField(controller: costController, keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Original buying cost per bag (KES)')),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            final q = double.tryParse(qtyController.text.trim());
            final cost = double.tryParse(costController.text.trim());
            if (q == null || q <= 0 || cost == null || cost < 0) return;
            Navigator.pop(dialogContext, true);
          }, child: const Text('Save opening stock')),
        ],
      )),
    );
    final q = double.tryParse(qtyController.text.trim());
    final cost = double.tryParse(costController.text.trim());
    qtyController.dispose();
    costController.dispose();
    if (saved == true && q != null && q > 0 && cost != null && cost >= 0) {
      final variety = selectedProduct == 'Beans' ? selectedBean : selectedProduct == 'Fertilizer' ? selectedFertilizer : '—';
      final now = DateTime.now();
      setState(() {
        openingStocks.insert(0, {
          'date': '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
          'product': selectedProduct, 'variety': variety, 'quantity': q.toString(), 'price': cost.toStringAsFixed(2)
        });
        message = 'Opening stock added to this preview.';
      });
    }
  }

  Widget stockPage() {
    final balances = <String, Map<String, dynamic>>{};
    for (final entry in openingStocks) {
      final key = '${entry['product']} • ${entry['variety']}';
      final row = balances.putIfAbsent(key, () => {'product': entry['product'], 'variety': entry['variety'], 'quantity': 0.0});
      row['quantity'] = (row['quantity'] as double) + (double.tryParse(entry['quantity'] ?? '0') ?? 0);
    }
    for (final entry in purchases) {
      final key = '${entry['product']} • ${entry['variety']}';
      final row = balances.putIfAbsent(key, () => {'product': entry['product'], 'variety': entry['variety'], 'quantity': 0.0});
      row['quantity'] = (row['quantity'] as double) + (double.tryParse(entry['quantity'] ?? '0') ?? 0);
    }
    for (final entry in sales) {
      final key = '${entry['product']} • ${entry['variety']}';
      final row = balances.putIfAbsent(key, () => {'product': entry['product'], 'variety': entry['variety'], 'quantity': 0.0});
      row['quantity'] = (row['quantity'] as double) - (double.tryParse(entry['quantity'] ?? '0') ?? 0);
    }
    final rows = balances.values.toList()
      ..sort((a, b) => (a['product'] as String).compareTo(b['product'] as String));
    final total = rows.fold<double>(0, (sum, row) => sum + (row['quantity'] as double));

    // Preview valuation uses weighted-average purchase cost for each product/variety.
    final boughtQty = <String, double>{};
    final boughtCost = <String, double>{};
    final soldQty = <String, double>{};
    final salesRevenue = <String, double>{};
    for (final e in [...openingStocks, ...purchases]) {
      final key = '${e['product']} • ${e['variety']}';
      final q = double.tryParse(e['quantity'] ?? '0') ?? 0;
      final p = double.tryParse(e['price'] ?? '0') ?? 0;
      boughtQty[key] = (boughtQty[key] ?? 0) + q;
      boughtCost[key] = (boughtCost[key] ?? 0) + q * p;
    }
    for (final e in sales) {
      final key = '${e['product']} • ${e['variety']}';
      final q = double.tryParse(e['quantity'] ?? '0') ?? 0;
      final p = double.tryParse(e['price'] ?? '0') ?? 0;
      soldQty[key] = (soldQty[key] ?? 0) + q;
      salesRevenue[key] = (salesRevenue[key] ?? 0) + q * p;
    }
    final totalPurchaseValue = boughtCost.values.fold<double>(0, (a, b) => a + b);
    final totalSalesRevenue = salesRevenue.values.fold<double>(0, (a, b) => a + b);
    double costOfGoodsSold = 0;
    double grossProfit = 0;
    final financialRows = <Map<String, dynamic>>[];
    for (final key in {...boughtQty.keys, ...soldQty.keys}) {
      final qtyBought = boughtQty[key] ?? 0;
      final costBought = boughtCost[key] ?? 0;
      final averageCost = qtyBought > 0 ? costBought / qtyBought : 0.0;
      final qtySold = soldQty[key] ?? 0;
      final revenue = salesRevenue[key] ?? 0;
      final costSold = qtySold * averageCost;
      final profit = revenue - costSold;
      costOfGoodsSold += costSold;
      grossProfit += profit;
      financialRows.add({'key': key, 'revenue': revenue, 'cost': costSold, 'profit': profit});
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Stock overview', style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text('Preview stock is calculated from the purchases and sales entered in this demo. It is not yet saved to the live database.',
          style: TextStyle(color: Colors.deepOrange, fontSize: 12)),
      const SizedBox(height: 14),
      const Text('Business financial summary', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(children: [
        _moneyLine('Total stock bought (including opening stock)', totalPurchaseValue),
        _moneyLine('Total sales revenue', totalSalesRevenue),
        _moneyLine('Cost of stock sold', costOfGoodsSold),
        const Divider(),
        _moneyLine(grossProfit >= 0 ? 'Gross profit' : 'Gross loss', grossProfit, emphasize: true),
      ]))),
      const SizedBox(height: 8),
      const Text('Profit / loss by product', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      if (financialRows.isEmpty) const Text('Add purchases and sales to see profit or loss.'),
      ...financialRows.map((r) => Card(child: ListTile(
        title: Text(r['key'] as String),
        subtitle: Text('Sales: KES ${(r['revenue'] as double).toStringAsFixed(2)} • Cost sold: KES ${(r['cost'] as double).toStringAsFixed(2)}'),
        trailing: Text('KES ${(r['profit'] as double).toStringAsFixed(2)}',
          style: TextStyle(fontWeight: FontWeight.bold, color: (r['profit'] as double) >= 0 ? brandGreen : Colors.red)),
      ))),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(child: Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Items tracked'), Text('${rows.length}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
        ])))),
        Expanded(child: Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Net stock (bags / KG)'), Text('${total.toStringAsFixed(2)} bags\n${(total * kgPerBag).toStringAsFixed(1)} KG', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        ])))),
      ]),
      const SizedBox(height: 8),
      FilledButton.icon(onPressed: addOpeningStock, icon: const Icon(Icons.add_box), label: const Text('Add opening stock')),
      const SizedBox(height: 8),
      const Text('Available stock by product', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      if (rows.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(18), child: Text('No stock yet. Add a purchase from the Buy screen to see stock here.'))),
      ...rows.map((row) {
        final quantity = row['quantity'] as double;
        final isLow = quantity <= 5;
        return Card(child: ListTile(
          leading: Icon(Icons.inventory_2, color: quantity <= 0 ? Colors.red : isLow ? Colors.orange : brandGreen),
          title: Text('${row['product']} • ${row['variety']}'),
          subtitle: Text(quantity <= 0 ? 'Out of stock' : isLow ? 'Low stock' : 'Available'),
          trailing: Text('${quantity.toStringAsFixed(2)} bags\n${(quantity * kgPerBag).toStringAsFixed(1)} KG', textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.bold)),
        ));
      }),
      const SizedBox(height: 14),
      const Text('Recent stock movements', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      ...[...openingStocks.map((e) => {...e, 'movement': 'Opening stock'}), ...purchases.map((e) => {...e, 'movement': 'Stock in'}), ...sales.map((e) => {...e, 'movement': 'Stock out'})]
        .take(12).map((e) => Card(child: ListTile(
          leading: Icon(e['movement'] == 'Stock out' ? Icons.arrow_upward : Icons.arrow_downward,
              color: e['movement'] == 'Stock out' ? Colors.deepOrange : brandGreen),
          title: Text('${e['movement']} • ${e['product']} • ${e['variety']}'),
          subtitle: Text('${e['date']}'),
          trailing: Text('${e['quantity']} bags\n${((double.tryParse(e['quantity'] ?? '0') ?? 0) * kgPerBag).toStringAsFixed(1)} KG', textAlign: TextAlign.end),
        ))),
    ]);
  }

  Widget _moneyLine(String label, double value, {bool emphasize = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(children: [
      Expanded(child: Text(label, style: TextStyle(fontWeight: emphasize ? FontWeight.bold : FontWeight.normal))),
      Text('KES ${value.toStringAsFixed(2)}', style: TextStyle(
        fontWeight: emphasize ? FontWeight.bold : FontWeight.w600,
        color: emphasize ? (value >= 0 ? brandGreen : Colors.red) : null,
      )),
    ]),
  );

  Widget homePage() => ListView(padding: EdgeInsets.all(20), children: [
    BrandMark(), SizedBox(height: 24),
    Text('Welcome to TAJIR', textAlign: TextAlign.center,
        style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
    SizedBox(height: 12),
    Text('Use Purchases and Sales to try the entry forms. This is a demonstration preview; records are temporary and are not sent to the live database.',
        textAlign: TextAlign.center),
  ]);

  @override
  Widget build(BuildContext context) {
    final pages = [
      homePage(), entryPage(false), entryPage(true),
      stockPage(),
      const Center(child: Text('Customer preview — live customer records are not connected in preview mode.')),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('TAJIR - INTERACTIVE PREVIEW')),
      body: IndexedStack(index: index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (value) => setState(() { index = value; message = ''; }),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.shopping_cart), label: 'Buy'),
          NavigationDestination(icon: Icon(Icons.point_of_sale), label: 'Sell'),
          NavigationDestination(icon: Icon(Icons.inventory), label: 'Stock'),
          NavigationDestination(icon: Icon(Icons.people), label: 'Customers'),
        ],
      ),
    );
  }
}


class TajirFarmAiPage extends StatefulWidget {
  final List<Map<String, dynamic>> expenses, harvests;
  final String? initialTool;
  const TajirFarmAiPage({super.key, required this.expenses, required this.harvests, this.initialTool});
  @override
  State<TajirFarmAiPage> createState() => _TajirFarmAiPageState();
}

class _TajirFarmAiPageState extends State<TajirFarmAiPage> with SingleTickerProviderStateMixin {
  static const String base = 'https://api-v2.appdeploy.ai/app/tajir-afriqon-one-n7w5tv';
  late final TabController tabs;
  final question = TextEditingController(), crop = TextEditingController(), symptoms = TextEditingController(), location = TextEditingController();
  final picker = ImagePicker();
  final chat = <Map<String,String>>[];
  XFile? cropPhoto, receiptPhoto;
  String cropResult = '', receiptResult = '', reportResult = '';
  bool chatBusy = false, cropBusy = false, receiptBusy = false, reportBusy = false;

  @override
  void initState() {
    super.initState();
    final i = widget.initialTool == 'crop' ? 1 : widget.initialTool == 'receipt' ? 2 : widget.initialTool == 'performance' ? 3 : 0;
    tabs = TabController(length: 4, vsync: this, initialIndex: i);
  }
  @override
  void dispose() { tabs.dispose(); question.dispose(); crop.dispose(); symptoms.dispose(); location.dispose(); super.dispose(); }

  Future<Map<String,dynamic>> post(String route, Map<String,dynamic> body) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.postUrl(Uri.parse(base + '/api/farm-ai/' + route)).timeout(const Duration(seconds: 20));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
      final res = await req.close().timeout(const Duration(seconds: 90));
      final raw = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 30));
      dynamic decoded;
      try { decoded = jsonDecode(raw); } catch (_) { decoded = <String,dynamic>{}; }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final m = decoded is Map ? decoded : <String,dynamic>{};
        throw Exception((m['error'] ?? m['message'] ?? 'AI service error ' + res.statusCode.toString()).toString());
      }
      return decoded is Map<String,dynamic> ? decoded : <String,dynamic>{};
    } finally { client.close(force: true); }
  }
  String friendly(Object e) {
    final m = e.toString().replaceFirst('Exception: ', '');
    if (m.toLowerCase().contains('socketexception') || m.toLowerCase().contains('failed host lookup')) return 'Internet is required for AI. Connect and try again. Your farm records remain saved offline.';
    if (m.toLowerCase().contains('timeout')) return 'The AI service took too long. Please try again.';
    return m;
  }
  Future<void> ask() async {
    final q = question.text.trim();
    if (q.length < 5 || chatBusy) return;
    setState(() { chat.add({'role':'user','content':q}); question.clear(); chatBusy=true; });
    try {
      final hist = chat.length > 1 ? chat.sublist(0,chat.length-1).take(8).toList() : <Map<String,String>>[];
      final r = await post('ask', {'question':q,'history':hist});
      if (mounted) setState(() => chat.add({'role':'assistant','content':(r['answer'] ?? 'No answer returned.').toString()}));
    } catch(e) { if(mounted) setState(() => chat.add({'role':'assistant','content':friendly(e)})); }
    finally { if(mounted) setState(() => chatBusy=false); }
  }
  Future<XFile?> pick() async {
    return await picker.pickImage(source:ImageSource.camera,imageQuality:80,maxWidth:1600)
      ?? await picker.pickImage(source:ImageSource.gallery,imageQuality:80,maxWidth:1600);
  }
  String mime(XFile f) {
    final n=f.name.toLowerCase();
    return n.endsWith('.png')?'image/png':n.endsWith('.webp')?'image/webp':'image/jpeg';
  }
  Future<void> diagnose() async {
    if(cropPhoto==null || cropBusy) { setState(()=>cropResult='Take or select a crop photo first.'); return; }
    setState(()=>cropBusy=true);
    try {
      final r=await post('diagnose-crop', {'imageData':base64Encode(await cropPhoto!.readAsBytes()),'mimeType':mime(cropPhoto!),'crop':crop.text,'symptoms':symptoms.text,'location':location.text});
      if(mounted) setState(()=>cropResult=(r['diagnosis']??'No assessment returned.').toString());
    } catch(e) { if(mounted) setState(()=>cropResult=friendly(e)); }
    finally { if(mounted) setState(()=>cropBusy=false); }
  }
  Future<void> readReceipt() async {
    if(receiptPhoto==null || receiptBusy) { setState(()=>receiptResult='Take or select a receipt photo first.'); return; }
    setState(()=>receiptBusy=true);
    try {
      final r=await post('read-receipt', {'imageData':base64Encode(await receiptPhoto!.readAsBytes()),'mimeType':mime(receiptPhoto!)});
      if(mounted) setState(()=>receiptResult=(r['result']??'No readable details returned.').toString());
    } catch(e) { if(mounted) setState(()=>receiptResult=friendly(e)); }
    finally { if(mounted) setState(()=>receiptBusy=false); }
  }
  Future<void> performance() async {
    if(reportBusy) return;
    setState(()=>reportBusy=true);
    final ex=widget.expenses.map((r)=>{'item':(r['description']??r['item']??'Farm expense').toString(),'category':(r['category']??'Farm expense').toString(),'amount':r['amount_kes']??r['amount']??0,'date':(r['recorded_at']??r['date']??'').toString()}).toList();
    final ha=widget.harvests.map((r)=>{'crop':(r['description']??r['crop']??'Unspecified crop').toString(),'bags':r['bags']??0,'pricePerBag':r['price_per_bag']??r['pricePerBag']??0,'date':(r['recorded_at']??r['date']??'').toString()}).toList();
    final cost=ex.fold<double>(0,(v,r)=>v+((r['amount'] as num?)?.toDouble()??0));
    final sales=ha.fold<double>(0,(v,r)=>v+(((r['bags'] as num?)?.toDouble()??0)*((r['pricePerBag'] as num?)?.toDouble()??0)));
    try {
      final r=await post('performance-report',{'expenses':ex,'harvests':ha,'totals':{'expenses':cost,'revenue':sales,'balance':sales-cost}});
      if(mounted) setState(()=>reportResult=(r['report']??'No report returned.').toString());
    } catch(e) { if(mounted) setState(()=>reportResult=friendly(e)); }
    finally { if(mounted) setState(()=>reportBusy=false); }
  }
  Widget result(String s)=>Container(width:double.infinity,margin:const EdgeInsets.only(top:12),padding:const EdgeInsets.all(13),decoration:BoxDecoration(color:const Color(0xFFEAF4EC),borderRadius:BorderRadius.circular(12)),child:SelectableText(s,style:const TextStyle(height:1.4)));
  Widget page(Widget child)=>SingleChildScrollView(padding:const EdgeInsets.all(16),child:child);
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('TAJIR FARM AI'),bottom:TabBar(controller:tabs,isScrollable:true,tabs:const [Tab(text:'Ask AI'),Tab(text:'Crop photo'),Tab(text:'Receipt'),Tab(text:'Performance')])),
    body:Column(children:[
      Container(width:double.infinity,color:const Color(0xFFEAF4EC),padding:const EdgeInsets.all(9),child:const Text('AI needs internet. Farm records can still be saved offline.',style:TextStyle(color:brandGreen,fontSize:12))),
      Expanded(child:TabBarView(controller:tabs,children:[
        page(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('Ask TAJIR Farm AI',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
          const Text('Ask about crops, livestock, soil, pests, disease, fertilizer, planting, rainfall and farm costs.'),
          Container(height:300,margin:const EdgeInsets.symmetric(vertical:12),padding:const EdgeInsets.all(10),decoration:BoxDecoration(color:Colors.grey.shade100,borderRadius:BorderRadius.circular(12)),child:chat.isEmpty?const Center(child:Text('What is happening on your farm?')):ListView(children:chat.map((m)=>Align(alignment:m['role']=='user'?Alignment.centerRight:Alignment.centerLeft,child:Container(margin:const EdgeInsets.all(5),padding:const EdgeInsets.all(10),constraints:const BoxConstraints(maxWidth:300),decoration:BoxDecoration(color:m['role']=='user'?const Color(0xFFDCEFE0):Colors.white,borderRadius:BorderRadius.circular(10)),child:Text(m['content']??'')))).toList())),
          TextField(controller:question,minLines:2,maxLines:4,decoration:const InputDecoration(border:OutlineInputBorder(),hintText:'Describe your farm question')),
          const SizedBox(height:8),FilledButton(onPressed:chatBusy?null:ask,child:Text(chatBusy?'Thinking…':'Ask farm AI')),
        ])),
        page(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('AI crop photo diagnosis',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
          TextField(controller:crop,decoration:const InputDecoration(labelText:'Crop / variety')),
          TextField(controller:location,decoration:const InputDecoration(labelText:'Village / county')),
          TextField(controller:symptoms,minLines:2,maxLines:4,decoration:const InputDecoration(labelText:'Symptoms noticed')),
          OutlinedButton.icon(onPressed:cropBusy?null:()async{final f=await pick();if(mounted&&f!=null)setState(()=>cropPhoto=f);},icon:const Icon(Icons.camera_alt),label:Text(cropPhoto?.name??'Take or choose crop photo')),
          if(cropBusy)const LinearProgressIndicator(),
          FilledButton(onPressed:cropBusy?null:diagnose,child:Text(cropBusy?'Assessing photo…':'Diagnose crop photo')),
          if(cropResult.isNotEmpty)result(cropResult),
        ])),
        page(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('AI receipt and invoice reader',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
          const Text('Check extracted amounts against the original receipt before recording an expense.'),
          OutlinedButton.icon(onPressed:receiptBusy?null:()async{final f=await pick();if(mounted&&f!=null)setState(()=>receiptPhoto=f);},icon:const Icon(Icons.document_scanner),label:Text(receiptPhoto?.name??'Take or choose receipt photo')),
          if(receiptBusy)const LinearProgressIndicator(),
          FilledButton(onPressed:receiptBusy?null:readReceipt,child:Text(receiptBusy?'Reading…':'Read receipt')),
          if(receiptResult.isNotEmpty)result(receiptResult),
        ])),
        page(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('AI farm performance report',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
          Text('Uses '+widget.expenses.length.toString()+' expense records and '+widget.harvests.length.toString()+' harvest records.'),
          FilledButton(onPressed:reportBusy||(widget.expenses.isEmpty&&widget.harvests.isEmpty)?null:performance,child:Text(reportBusy?'Preparing…':'Generate performance report')),
          if(reportBusy)const LinearProgressIndicator(),
          if(reportResult.isNotEmpty)result(reportResult),
          const Text('Harvest sale values are estimates unless prices and payments are recorded. Incomplete records are not a verified profit-and-loss statement.'),
        ])),
      ])),
    ]),
  );
}

/// Native TAJIR HARVEST field-record workspace.
/// Records are saved locally on this device; server sync is intentionally not
/// claimed until the production table mapping and sync policy are verified.
class TajirHarvestWorkspace extends StatefulWidget {
  const TajirHarvestWorkspace({super.key});
  @override
  State<TajirHarvestWorkspace> createState() => _TajirHarvestWorkspaceState();
}

class _TajirHarvestWorkspaceState extends State<TajirHarvestWorkspace> {
  static const String _keyPrefix = 'tajir_harvest_local_v1_';
  bool _loading = true;
  bool _saving = false;
  String? _error;
  List<Map<String, dynamic>> _farms = [];
  List<Map<String, dynamic>> _activities = [];
  List<Map<String, dynamic>> _expenses = [];
  List<Map<String, dynamic>> _harvests = [];

  String get _storageKey {
    final userId = tajirBackendConfigured
        ? (Supabase.instance.client.auth.currentUser?.id ?? 'signed-out')
        : 'device';
    return '$_keyPrefix$userId';
  }

  @override
  void initState() {
    super.initState();
    _loadLocal();
  }

  Future<void> _loadLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          _farms = _asRows(decoded['farms']);
          _activities = _asRows(decoded['activities']);
          _expenses = _asRows(decoded['expenses']);
          _harvests = _asRows(decoded['harvests']);
        }
      }
    } catch (_) {
      _error = 'Some saved farm records could not be read on this phone.';
    }
    if (mounted) setState(() => _loading = false);
  }

  List<Map<String, dynamic>> _asRows(dynamic value) {
    if (value is! List) return [];
    return value.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<void> _persist() async {
    setState(() => _saving = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKey, jsonEncode({
        'farms': _farms,
        'activities': _activities,
        'expenses': _expenses,
        'harvests': _harvests,
      }));
      _error = null;
    } catch (_) {
      _error = 'Could not save this record on the phone. Check available storage.';
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _addFarm({double? measuredAcres, String? measuredFarmId}) async {
    final name = TextEditingController(), location = TextEditingController();
    final crop = TextEditingController();
    final acres = TextEditingController(text: measuredAcres?.toStringAsFixed(3) ?? '');
    final owner = TextEditingController(), ownerPhone = TextEditingController();
    final registrant = TextEditingController(text: tajirBackendConfigured
      ? (Supabase.instance.client.auth.currentUser?.userMetadata?['full_name'] ?? Supabase.instance.client.auth.currentUser?.phone ?? 'TAJIR account').toString()
      : 'Device registration');
    final lessee = TextEditingController(), lesseePhone = TextEditingController();
    final leaseStart = TextEditingController(), leaseEnd = TextEditingController();
    final result = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
      title: const Text('Register farm in TAJIR HARVEST GUARD'),
      content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'Farm name')),
        TextField(controller: location, decoration: const InputDecoration(labelText: 'County / village / location')),
        TextField(controller: crop, decoration: const InputDecoration(labelText: 'Main crop (optional)')),
        TextField(controller: acres, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Measured area (acres)')),
        const Divider(height: 24),
        const Align(alignment: Alignment.centerLeft, child: Text('LANDOWNER', style: TextStyle(fontWeight: FontWeight.bold))),
        TextField(controller: owner, decoration: const InputDecoration(labelText: 'Landowner full name')),
        TextField(controller: ownerPhone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Landowner phone')),
        const Divider(height: 24),
        const Align(alignment: Alignment.centerLeft, child: Text('REGISTRATION & LEASE', style: TextStyle(fontWeight: FontWeight.bold))),
        TextField(controller: registrant, decoration: const InputDecoration(labelText: 'Registered / listed by')),
        TextField(controller: lessee, decoration: const InputDecoration(labelText: 'Current lessee (if leased)')),
        TextField(controller: lesseePhone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Lessee contact')),
        TextField(controller: leaseStart, decoration: const InputDecoration(labelText: 'Lease start (YYYY-MM-DD)')),
        TextField(controller: leaseEnd, decoration: const InputDecoration(labelText: 'Lease expiry (YYYY-MM-DD)')),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Save farm register'))],
    ));
    if (result == true) {
      final area = double.tryParse(acres.text.trim());
      if (name.text.trim().isEmpty || area == null || area <= 0) {
        _notice('Enter a farm name and a valid acreage.');
      } else if (measuredFarmId != null && _farms.any((farm) => farm['measured_farm_id']?.toString() == measuredFarmId)) {
        _notice('This measured farm is already registered. Use the existing farm record.');
      } else {
        final auth = tajirBackendConfigured ? Supabase.instance.client.auth.currentUser : null;
        _farms.insert(0, {
          'id': DateTime.now().microsecondsSinceEpoch.toString(), 'measured_farm_id': measuredFarmId,
          'name': name.text.trim(), 'location': location.text.trim(), 'crop': crop.text.trim(), 'acres': area,
          'landowner_name': owner.text.trim(), 'landowner_phone': ownerPhone.text.trim(),
          'registered_by': registrant.text.trim(), 'registered_by_user_id': auth?.id,
          'lessee_name': lessee.text.trim(), 'lessee_phone': lesseePhone.text.trim(),
          'lease_start': leaseStart.text.trim(), 'lease_end': leaseEnd.text.trim(),
          'lease_status': lessee.text.trim().isEmpty ? 'not_leased' : 'leased',
          'created_at': DateTime.now().toIso8601String(), 'sync_status': 'pending_local',
        });
        await _persist();
      }
    }
    for (final c in [name, location, crop, acres, owner, ownerPhone, registrant, lessee, lesseePhone, leaseStart, leaseEnd]) { c.dispose(); }
  }

  Future<void> _measureAndRegisterFarm() async {
    final measured = await Navigator.push<Map<String, dynamic>>(context, MaterialPageRoute(builder: (_) => Scaffold(
      appBar: AppBar(title: const Text('TAJIR Land Measure')), body: const TajirLandMeasurePage())));
    if (!mounted || measured == null) return;
    final acres = (measured['acres'] as num?)?.toDouble();
    if (acres == null || acres <= 0) return;
    final farmId = measured['farm_id']?.toString();
    if (farmId != null && _farms.any((farm) => farm['measured_farm_id']?.toString() == farmId)) {
      _notice('This land is already registered. Add additional jobs to its existing farm record.'); return;
    }
    await _addFarm(measuredAcres: acres, measuredFarmId: farmId);
  }

  Future<void> _addEntry(String kind) async {
    _selectedFarmId = _farms.isEmpty ? null : _farms.first['id'].toString();
    final description = TextEditingController();
    final quantity = TextEditingController();
    final amount = TextEditingController();
    String unit = kind == 'harvest' ? 'bags (90 kg each)' : 'KES';
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(kind == 'activity' ? 'Record field activity' : kind == 'expense' ? 'Record farm expense' : 'Record harvest'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(
            value: _farms.isEmpty ? null : _farms.first['id'].toString(),
            decoration: const InputDecoration(labelText: 'Farm'),
            items: _farms.map((farm) => DropdownMenuItem<String>(
              value: farm['id'].toString(),
              child: Text(farm['name'].toString(), overflow: TextOverflow.ellipsis),
            )).toList(),
            onChanged: (value) { _selectedFarmId = value; },
          ),
          TextField(controller: description, textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: kind == 'activity' ? 'Activity (e.g. planting, weeding)' : kind == 'expense' ? 'Expense (e.g. seed, fertilizer, labour)' : 'Crop / variety')),
          if (kind == 'harvest')
            TextField(controller: quantity, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Bags harvested')),
          if (kind == 'expense')
            TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Amount (KSh)')),
          if (kind == 'activity')
            TextField(controller: amount, keyboardType: TextInputType.text, decoration: const InputDecoration(labelText: 'Notes (optional)')),
          if (kind == 'harvest')
            TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Average bag weight in kg', hintText: '90')),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Save record')),
        ],
      ),
    );
    if (result == true) {
      if (_farms.isEmpty) {
        _notice('Add a farm first, then record activities, expenses or harvest.');
      } else if ((_selectedFarmId ?? '').isEmpty || description.text.trim().isEmpty) {
        _notice('Choose a farm and complete the description.');
      } else {
        final row = <String, dynamic>{
          'id': DateTime.now().microsecondsSinceEpoch.toString(),
          'farm_id': _selectedFarmId,
          'description': description.text.trim(),
          'recorded_at': DateTime.now().toIso8601String(),
          'sync_status': 'pending_local',
        };
        if (kind == 'expense') {
          final value = double.tryParse(amount.text.trim());
          if (value == null || value <= 0) {
            _notice('Enter a valid expense amount.');
          } else {
            row['amount_kes'] = value;
            _expenses.insert(0, row);
            await _persist();
          }
        } else if (kind == 'harvest') {
          final bags = double.tryParse(quantity.text.trim());
          final kg = double.tryParse(amount.text.trim().isEmpty ? '90' : amount.text.trim());
          if (bags == null || bags <= 0 || kg == null || kg <= 0) {
            _notice('Enter valid harvested bags and bag weight.');
          } else {
            row['bags'] = bags;
            row['bag_weight_kg'] = kg;
            row['total_kg'] = bags * kg;
            _harvests.insert(0, row);
            await _persist();
          }
        } else {
          row['notes'] = amount.text.trim();
          _activities.insert(0, row);
          await _persist();
        }
      }
    }
    description.dispose(); quantity.dispose(); amount.dispose();
  }

  String? _selectedFarmId;

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  String _farmName(dynamic id) {
    final found = _farms.where((farm) => farm['id'].toString() == id.toString());
    return found.isEmpty ? 'Farm' : found.first['name'].toString();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final totalExpenses = _expenses.fold<double>(0, (sum, row) => sum + ((row['amount_kes'] as num?)?.toDouble() ?? 0));
    final totalBags = _harvests.fold<double>(0, (sum, row) => sum + ((row['bags'] as num?)?.toDouble() ?? 0));
    return Scaffold(
      appBar: AppBar(
        title: const Text('TAJIR HARVEST GUARD', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: .2)),
        actions: [IconButton(tooltip: 'Refresh farm records', onPressed: _loadLocal, icon: const Icon(Icons.sync_rounded)), const SizedBox(width: 4)],
      ),
      body: RefreshIndicator(
        onRefresh: _loadLocal,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 28), children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF104B2B), Color(0xFF176B3A), Color(0xFF2E8B57)]),
              borderRadius: BorderRadius.circular(22),
              boxShadow: [BoxShadow(color: brandGreen.withOpacity(.20), blurRadius: 18, offset: const Offset(0, 8))],
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(width: 48, height: 48, decoration: BoxDecoration(color: Colors.white.withOpacity(.14), borderRadius: BorderRadius.circular(15)), child: const Icon(Icons.agriculture_rounded, color: Color(0xFFFFD66B), size: 29)),
                const SizedBox(width: 12),
                const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('TAJIR AFRIQON', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.1)),
                  Text('HARVEST GUARD', style: TextStyle(color: Color(0xFFFFD66B), fontSize: 19, fontWeight: FontWeight.w900, letterSpacing: .5)),
                ])),
                Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: Colors.white.withOpacity(.13), borderRadius: BorderRadius.circular(20)), child: const Text('FIELD WORKSPACE', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800))),
              ]),
              const SizedBox(height: 20),
              const Text('Your farm. Your records. Your growth.', style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900)),
              const SizedBox(height: 7),
              const Text('Manage farm details, field activities, expenses and harvest records. Save field records on this phone when you are offline.', style: TextStyle(color: Colors.white70, height: 1.4, fontSize: 13)),
              const SizedBox(height: 15),
              Row(children: [
                const Icon(Icons.cloud_off_rounded, color: Color(0xFFFFD66B), size: 17),
                const SizedBox(width: 7),
                Text('Offline records • ${_farms.length} registered farms', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
              ]),
            ]),
          ),
          const SizedBox(height: 18),
          const Text('HARVEST GUARD SERVICES', style: TextStyle(fontSize: 11, color: brandGreen, fontWeight: FontWeight.w900, letterSpacing: 1.1)),
          const SizedBox(height: 10),
          GridView.count(crossAxisCount: 2, crossAxisSpacing: 10, mainAxisSpacing: 10, childAspectRatio: 1.48, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), children: [
            _serviceTile('Farm Management', 'Farm profiles & field work', Icons.agriculture_rounded, true, () => _notice('Farm Management is available below. Register a farm to begin.')),
            _serviceTile('Harvest', 'Record bags & bag weight', Icons.grass_rounded, true, () => _farms.isEmpty ? _notice('Register a farm first.') : _addEntry('harvest')),
            _serviceTile('Research & Advisory', 'Evidence-based farm guidance', Icons.science_rounded, false, () => _moduleNotice('Research & Advisory')),
            _serviceTile('Risk & Insurance', 'Farm risk & cover records', Icons.shield_outlined, false, () => _moduleNotice('Risk & Insurance')),
            _serviceTile('Farm AI', 'Ask farming questions online', Icons.psychology_alt_rounded, true, () => Navigator.push(context, MaterialPageRoute(builder: (_) => TajirFarmAiPage(expenses: _expenses, harvests: _harvests)))),
            _serviceTile('Crop Photo Diagnosis', 'AI assessment of crop photos', Icons.camera_alt_rounded, true, () => Navigator.push(context, MaterialPageRoute(builder: (_) => TajirFarmAiPage(expenses: _expenses, harvests: _harvests, initialTool: 'crop')))),
            _serviceTile('Receipt Reader', 'AI reads farm receipts & invoices', Icons.document_scanner_rounded, true, () => Navigator.push(context, MaterialPageRoute(builder: (_) => TajirFarmAiPage(expenses: _expenses, harvests: _harvests, initialTool: 'receipt')))),
            _serviceTile('AI Farm Performance', 'Analyse recorded costs & harvest', Icons.query_stats_rounded, true, () => Navigator.push(context, MaterialPageRoute(builder: (_) => TajirFarmAiPage(expenses: _expenses, harvests: _harvests, initialTool: 'performance')))),
          ]),
          const SizedBox(height: 16),
          if (_error != null) Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: Colors.red)))),
          if (_saving) const LinearProgressIndicator(),
          Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Farm overview', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Wrap(spacing: 10, runSpacing: 10, children: [
              _metric('Farms', _farms.length.toString(), Icons.landscape),
              _metric('Activities', _activities.length.toString(), Icons.agriculture),
              _metric('Expenses', 'KSh ${totalExpenses.toStringAsFixed(0)}', Icons.payments),
              _metric('Harvest', '${totalBags.toStringAsFixed(1)} bags', Icons.grass),
            ]),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [FilledButton.icon(onPressed: _addFarm, icon: const Icon(Icons.add_location_alt), label: const Text('Register farm')), OutlinedButton.icon(onPressed: _measureAndRegisterFarm, icon: const Icon(Icons.gps_fixed), label: const Text('Measure & register with GPS'))]),
          ]))),
          const SizedBox(height: 10),
          const Text('Field records', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.tonalIcon(onPressed: _farms.isEmpty ? null : () => _addEntry('activity'), icon: const Icon(Icons.agriculture), label: const Text('Activity')),
            FilledButton.tonalIcon(onPressed: _farms.isEmpty ? null : () => _addEntry('expense'), icon: const Icon(Icons.payments), label: const Text('Expense')),
            FilledButton.tonalIcon(onPressed: _farms.isEmpty ? null : () => _addEntry('harvest'), icon: const Icon(Icons.grass), label: const Text('Harvest')),
          ]),
          const SizedBox(height: 14),
          const Text('My farms', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          if (_farms.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('No farms saved yet. Add your first farm to begin.'))),
          ..._farms.map((farm) => Card(child: ExpansionTile(
            leading: const CircleAvatar(backgroundColor: Color(0xFFEAF4EC), child: Icon(Icons.landscape, color: brandGreen)),
            title: Text(farm['name'].toString()),
            subtitle: Text('${farm['location'] ?? 'Location not set'} • ${farm['acres']} acres • ${farm['lease_status'] == 'leased' ? 'Leased' : 'Not marked as leased'}'),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            children: [
              _registryLine('Landowner', farm['landowner_name']),
              _registryLine('Landowner contact', farm['landowner_phone']),
              _registryLine('Registered / listed by', farm['registered_by']),
              _registryLine('TAJIR account ID', farm['registered_by_user_id']),
              _registryLine('Lessee', farm['lessee_name']),
              _registryLine('Lessee contact', farm['lessee_phone']),
              _registryLine('Lease period', '${farm['lease_start'] ?? ''} – ${farm['lease_end'] ?? ''}'),
              _registryLine('Matched measurement ID', farm['measured_farm_id']),
              _registryLine('Record status', 'Saved on this phone • pending sync'),
            ],
          ))),
          const SizedBox(height: 12),
          const Text('Recent records', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ...[
            ..._activities.map((row) => {...row, '_kind': 'Field activity'}),
            ..._expenses.map((row) => {...row, '_kind': 'Farm expense'}),
            ..._harvests.map((row) => {...row, '_kind': 'Harvest'}),
          ].take(30).map((row) => Card(child: ListTile(
            leading: Icon(row['_kind'] == 'Farm expense' ? Icons.payments : row['_kind'] == 'Harvest' ? Icons.grass : Icons.agriculture, color: brandGreen),
            title: Text('${row['_kind']}: ${row['description']}'),
            subtitle: Text('${_farmName(row['farm_id'])} • Saved locally • Pending sync'),
            trailing: row['amount_kes'] != null
                ? Text('KSh ${(row['amount_kes'] as num).toStringAsFixed(0)}')
                : row['bags'] != null
                    ? Text('${row['bags']} bags')
                    : const Icon(Icons.cloud_upload_outlined),
          ))),
          const SizedBox(height: 12),
          Card(child: ListTile(
            leading: const Icon(Icons.cloud_off, color: Colors.deepOrange),
            title: const Text('Offline storage status'),
            subtitle: const Text('These records are stored on this device. Automatic cloud sync is not enabled for this new workspace yet; keep this phone until sync is added and verified.'),
          )),
          Card(child: ListTile(
            leading: const Icon(Icons.psychology_alt_outlined, color: brandGreen),
            title: const Text('Farm AI adviser'),
            subtitle: const Text('AI advice requires an internet connection and a verified native AI service connection.'),
            trailing: const Icon(Icons.lock_clock_outlined),
            onTap: () => showDialog<void>(context: context, builder: (ctx) => AlertDialog(
              title: const Text('Farm AI adviser'),
              content: const Text('The native AI service is not connected in this build yet. Farm records can still be captured offline.'),
              actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
            )),
          )),
          const SizedBox(height: 24),
        ]),
      ),
    );
  }


  void _moduleNotice(String module) {
    showDialog<void>(context: context, builder: (ctx) => AlertDialog(
      title: Text(module),
      content: Text('$module is included in the native app plan but is not connected in this build yet. Existing farm records remain available on this phone.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
    ));
  }

  Widget _serviceTile(String title, String subtitle, IconData icon, bool available, VoidCallback onTap) => Material(
    color: Colors.white, borderRadius: BorderRadius.circular(17),
    child: InkWell(
      borderRadius: BorderRadius.circular(17), onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(17), border: Border.all(color: const Color(0xFFE3EDE5)), boxShadow: [BoxShadow(color: Colors.black.withOpacity(.035), blurRadius: 9, offset: const Offset(0, 3))]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Row(children: [
            Container(width: 35, height: 35, decoration: BoxDecoration(color: const Color(0xFFEAF4EC), borderRadius: BorderRadius.circular(11)), child: Icon(icon, color: brandGreen, size: 20)),
            const Spacer(), Icon(available ? Icons.arrow_forward_rounded : Icons.lock_clock_outlined, color: available ? brandGreen : Colors.black38, size: 17),
          ]),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            const SizedBox(height: 3),
            Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: Colors.black54, height: 1.25)),
          ]),
        ]),
      ),
    ),
  );

  Widget _registryLine(String label, dynamic value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(width: 138, child: Text(label, style: const TextStyle(color: Colors.black54, fontSize: 12))),
      Expanded(child: Text(value == null || value.toString().trim().isEmpty ? 'Not provided' : value.toString(), style: const TextStyle(fontWeight: FontWeight.w500))),
    ]),
  );

  Widget _metric(String label, String value, IconData icon) => Container(
    constraints: const BoxConstraints(minWidth: 125),
    padding: const EdgeInsets.all(11),
    decoration: BoxDecoration(color: const Color(0xFFEAF4EC), borderRadius: BorderRadius.circular(12)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, color: brandGreen, size: 20),
      const SizedBox(width: 7),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontSize: 11, color: Colors.black54)),
        Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
      ]),
    ]),
  );
}
