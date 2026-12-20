import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _guardGreen = Color(0xFF176B3A);
const _guardGold = Color(0xFFD6A52D);

/// Offline-first Harvest Guard tools. Risk entries are private to the signed-in
/// account on this device. Advisory and triage content is general guidance,
/// not a substitute for county extension advice or a laboratory diagnosis.
class TajirGuardToolsPage extends StatefulWidget {
  final String module;
  const TajirGuardToolsPage({super.key, required this.module});

  @override
  State<TajirGuardToolsPage> createState() => _TajirGuardToolsPageState();
}

class _TajirGuardToolsPageState extends State<TajirGuardToolsPage> {
  List<Map<String, dynamic>> _risks = [];
  bool _loading = true;
  bool _accountUnavailable = false;
  String? _accountId;
  StreamSubscription<AuthState>? _authSubscription;

  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  String? get _currentAccountId {
    try { return Supabase.instance.client.auth.currentUser?.id; } catch (_) { return null; }
  }

  String get _storageKey => 'tajir_harvest_guard_risks_v2_$_accountId';

  @override
  void initState() {
    super.initState();
    _authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen((_) {
      final activeAccountId = _currentAccountId;
      if (activeAccountId != _accountId && mounted) {
        setState(() {
          _risks = [];
          _accountUnavailable = true;
        });
      }
    });
    _loadRisks();
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }

  Future<void> _loadRisks() async {
    _accountId = _currentAccountId;
    if (_accountId == null) {
      if (mounted) setState(() { _accountUnavailable = true; _loading = false; });
      return;
    }
    try {
      var raw = await _secureStorage.read(key: _storageKey);
      if (_currentAccountId != _accountId) {
        if (mounted) setState(() { _risks = []; _accountUnavailable = true; _loading = false; });
        return;
      }
      // One-time migration of this account's earlier local risk register.
      // The legacy key was account-scoped but stored as unencrypted preferences.
      if (raw == null) {
        final legacyKey = 'tajir_harvest_guard_risks_v1_$_accountId';
        // Never migrate records from a shared signed-out device key.
        final prefs = await SharedPreferences.getInstance();
        final legacy = prefs.getString(legacyKey);
        if (legacy != null && legacy.isNotEmpty) {
          await _secureStorage.write(key: _storageKey, value: legacy);
          if (_currentAccountId != _accountId) {
            if (mounted) setState(() { _risks = []; _accountUnavailable = true; _loading = false; });
            return;
          }
          await prefs.remove(legacyKey);
          raw = legacy;
        }
      }
      if (_currentAccountId != _accountId) {
        if (mounted) setState(() { _risks = []; _accountUnavailable = true; _loading = false; });
        return;
      }
      if (raw != null) {
        final rows = jsonDecode(raw);
        if (rows is List) {
          _risks = rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        }
      }
    } catch (_) {
      _risks = [];
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _saveRisks() async {
    if (_accountId == null || _currentAccountId != _accountId) {
      if (mounted) setState(() => _accountUnavailable = true);
      return;
    }
    await _secureStorage.write(key: _storageKey, value: jsonEncode(_risks));
    if (mounted) setState(() {});
  }

  Future<void> _addRisk() async {
    final risk = TextEditingController();
    final action = TextEditingController();
    String category = 'Weather / drought';
    String likelihood = 'Medium';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, refresh) => AlertDialog(
        title: const Text('Record a farm risk'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: risk, decoration: const InputDecoration(labelText: 'Risk or threat')),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: category,
            decoration: const InputDecoration(labelText: 'Risk category'),
            items: const ['Weather / drought','Pest or disease','Market / price','Input / supplier','Labour / machinery','Storage / transport','Other'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
            onChanged: (v) => refresh(() => category = v ?? category),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: likelihood,
            decoration: const InputDecoration(labelText: 'Likelihood (your estimate)'),
            items: const ['Low','Medium','High'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
            onChanged: (v) => refresh(() => likelihood = v ?? likelihood),
          ),
          const SizedBox(height: 10),
          TextField(controller: action, maxLines: 3, decoration: const InputDecoration(labelText: 'Mitigation / action plan')),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save risk')),
        ],
      )),
    );
    if (ok == true && risk.text.trim().isNotEmpty) {
      _risks.insert(0, {
        'id': DateTime.now().microsecondsSinceEpoch.toString(),
        'risk': risk.text.trim(), 'category': category, 'likelihood': likelihood,
        'action': action.text.trim(), 'created_at': DateTime.now().toIso8601String(),
      });
      await _saveRisks();
    }
    risk.dispose();
    action.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.module;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              if (_accountUnavailable) _accountRequired(),\n              if (!_accountUnavailable && title == 'Risk & Insurance') _riskContent(),
              if (!_accountUnavailable && title == 'Research & Advisory') _researchContent(),
              if (!_accountUnavailable && title == 'Farm AI') _diagnosisContent(),
            ]),
    );
  }

  Widget _accountRequired() => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: const [
        Icon(Icons.lock_outline, color: _guardGreen, size: 32),
        SizedBox(height: 10),
        Text('Sign in to access private farm records', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
        SizedBox(height: 6),
        Text('Harvest Guard keeps risk records encrypted and separated by account on this device. Sign in again to unlock the correct account records. Your saved records are not moved into a shared device profile.'),
      ]),
    ),
  );

  Widget _riskContent() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    _hero('Protect the farm before losses happen', 'Record threats, assess likelihood and keep a practical mitigation plan.', Icons.shield_outlined),
    const SizedBox(height: 14),
    FilledButton.icon(onPressed: _accountUnavailable ? null : _addRisk, icon: const Icon(Icons.add), label: const Text('Add farm risk')),
    const SizedBox(height: 8),
    const Text('MY RISK REGISTER', style: TextStyle(fontWeight: FontWeight.w900, color: _guardGreen, letterSpacing: 1)),
    if (_risks.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('No risks recorded yet. Add weather, pest, market, input or operational risks for your farm.'))),
    ..._risks.map((r) => Card(child: ListTile(
      leading: const Icon(Icons.warning_amber_rounded, color: _guardGold),
      title: Text(r['risk'].toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text('${r['category']} • Likelihood: ${r['likelihood']}\nAction: ${(r['action'] ?? '').toString().isEmpty ? 'Not recorded' : r['action']}'),
      isThreeLine: true,
      trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () async {
        _risks.removeWhere((x) => x['id'] == r['id']);
        await _saveRisks();
      }),
    ))),
    const SizedBox(height: 12),
    const Text('Insurance note: this register is not an insurance policy or cover confirmation. Ask the insurer about eligible crops, insured events, exclusions, acreage verification, premiums, claim deadlines and required evidence before paying.'),
  ]);

  Widget _researchContent() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    _hero('Practical, evidence-aware farm guidance', 'Use these checks as a starting point and confirm local recommendations before acting.', Icons.science_outlined),
    const SizedBox(height: 12),
    _advice('Soil health and fertility', 'Test soil before selecting fertiliser. Match nutrient applications to the crop, soil test, growth stage and local extension recommendation. Avoid applying fertiliser blindly or near waterways.'),
    _advice('Seed and planting', 'Buy certified seed from a traceable supplier. Check crop variety, germination information, planting window, spacing and seed rate for your local agro-ecological zone. Keep the package label.'),
    _advice('Pest and disease monitoring', 'Scout fields regularly and record crop, affected area, symptoms, weather and photographs. Compare healthy and affected plants. Use integrated pest management and follow product labels and protective-equipment instructions.'),
    _advice('Water and weather', 'Check local forecasts and field moisture. Prioritise drainage where waterlogging occurs and conserve moisture where rainfall is limited. Do not rely on a single forecast for major decisions.'),
    _advice('Harvest and storage', 'Harvest at suitable maturity, dry grain safely, clean storage areas and monitor moisture and pests. Keep separate records for quantity, quality, storage losses and sales.'),
    _advice('Markets and farm economics', 'Compare buyer price, grade, collection, transport, deductions and payment timing. Calculate net return after all costs rather than choosing a buyer on headline price alone.'),
    const SizedBox(height: 10),
    const Text('For Kenya-specific and current recommendations, consult your County Agriculture Extension Officer, KALRO and the Ministry of Agriculture. Confirm publication date, crop, county and agro-ecological zone. These general notes are not a dated research bulletin.'),
  ]);

  Widget _diagnosisContent() => _GuidedCropCheck();

  Widget _hero(String heading, String detail, IconData icon) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [Color(0xFF104B2B), Color(0xFF23804B)]),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: _guardGold, size: 30),
      const SizedBox(height: 10),
      Text(heading, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 20)),
      const SizedBox(height: 6),
      Text(detail, style: const TextStyle(color: Colors.white70, height: 1.45)),
    ]),
  );

  Widget _advice(String heading, String detail) => Card(
    child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(heading, style: const TextStyle(color: _guardGreen, fontWeight: FontWeight.w900)),
      const SizedBox(height: 6),
      Text(detail, style: const TextStyle(height: 1.45)),
    ])),
  );
}

class _GuidedCropCheck extends StatefulWidget {
  @override
  State<_GuidedCropCheck> createState() => _GuidedCropCheckState();
}

class _GuidedCropCheckState extends State<_GuidedCropCheck> {
  final crop = TextEditingController();
  final stage = TextEditingController();
  final symptoms = TextEditingController();
  final location = TextEditingController();
  String spread = 'A few plants';
  bool checked = false;

  @override
  void dispose() {
    crop.dispose(); stage.dispose(); symptoms.dispose(); location.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Container(padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFFFFF5DB), borderRadius: BorderRadius.circular(14)), child: const Text('Guided crop issue checker • This first version is a structured triage aid, not a connected AI model or confirmed diagnosis. Do not apply pesticides or change fertiliser based only on this screen.', style: TextStyle(height: 1.45))),
    const SizedBox(height: 14),
    TextField(controller: crop, decoration: const InputDecoration(labelText: 'Crop (e.g. maize, beans)')),
    TextField(controller: stage, decoration: const InputDecoration(labelText: 'Growth stage')),
    TextField(controller: location, decoration: const InputDecoration(labelText: 'County / area')),
    TextField(controller: symptoms, maxLines: 4, decoration: const InputDecoration(labelText: 'Describe symptoms and when they started')),
    const SizedBox(height: 8),
    DropdownButtonFormField<String>(
      value: spread,
      decoration: const InputDecoration(labelText: 'How widely is it affected?'),
      items: const ['A few plants','One section of the field','Most of the field','Spreading rapidly'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
      onChanged: (v) => setState(() { spread = v ?? spread; checked = false; }),
    ),
    const SizedBox(height: 12),
    FilledButton.icon(onPressed: () => setState(() => checked = true), icon: const Icon(Icons.search), label: const Text('Review crop issue')),
    if (checked) Card(child: Padding(padding: const EdgeInsets.all(15), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('FIELD CHECKLIST', style: TextStyle(color: _guardGreen, fontWeight: FontWeight.w900)),
      const SizedBox(height: 8),
      Text('Crop: ${crop.text.trim().isEmpty ? 'Not provided' : crop.text.trim()} • Stage: ${stage.text.trim().isEmpty ? 'Not provided' : stage.text.trim()}'),
      Text('Area: ${location.text.trim().isEmpty ? 'Not provided' : location.text.trim()} • Spread: $spread'),
      const SizedBox(height: 8),
      Text('Reported symptoms: ${symptoms.text.trim().isEmpty ? 'Not provided' : symptoms.text.trim()}'),
      const SizedBox(height: 10),
      const Text('1. Photograph affected and healthy plants side by side.\n2. Check several points in the field and record how many plants are affected.\n3. Inspect both sides of leaves, stems, roots and nearby weeds for insects, lesions or damage.\n4. Note recent rainfall, irrigation, fertiliser, spraying and other field activities.\n5. Avoid mixing or applying chemicals until the cause is confirmed.\n6. Share these observations with a qualified county extension officer or crop specialist.'),
      if (spread == 'Most of the field' || spread == 'Spreading rapidly') const Padding(padding: EdgeInsets.only(top: 10), child: Text('Priority: seek local agronomy assistance promptly because the problem is widespread or spreading.', style: TextStyle(color: Colors.red, fontWeight: FontWeight.w800))),
    ]))),
  ]);
}
