import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'tractor_daily_manager.dart';
import 'tractor_offline_repository.dart';

class TractorDailyLogPage extends StatefulWidget {
  const TractorDailyLogPage({super.key});
  @override State<TractorDailyLogPage> createState() => _TractorDailyLogPageState();
}

class _TractorDailyLogPageState extends State<TractorDailyLogPage> {
  final form = GlobalKey<FormState>();
  final tractor = TextEditingController(), driver = TextEditingController();
  final client = TextEditingController(), location = TextEditingController();
  final service = TextEditingController(text: 'Ploughing');
  final acres = TextEditingController(), hours = TextEditingController();
  final fuel = TextEditingController(), rate = TextEditingController();
  final fuelCost = TextEditingController(), otherIncome = TextEditingController(text: '0');
  final otherExpenses = TextEditingController(text: '0'), notes = TextEditingController();
  TractorOfflineRepository? repository;
  List<TractorDailyEntry> entries = [];
  DateTime workDate = DateTime.now();
  bool loading = true, saving = false;
  String status = 'Loading records…';

  @override void initState() { super.initState(); load(); }
  @override void dispose() {
    for (final c in [tractor,driver,client,location,service,acres,hours,fuel,rate,fuelCost,otherIncome,otherExpenses,notes]) { c.dispose(); }
    super.dispose();
  }
  double n(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  Future<void> load() async {
    try {
      final user = Supabase.instance.client.auth.currentUser;
      if (user == null) throw StateError('Please sign in to use your tractor log.');
      final prefs = await SharedPreferences.getInstance();
      repository = TractorOfflineRepository(preferences: prefs, accountId: user.id);
      entries = repository!.loadAll()..sort((a,b) => b.workDate.compareTo(a.workDate));
      status = 'Saved on this phone • ' + entries.length.toString() + ' records';
    } catch (e) { status = e.toString().replaceFirst('Bad state: ', ''); }
    if (mounted) setState(() => loading = false);
  }

  Future<void> chooseDate() async {
    final picked = await showDatePicker(context: context, initialDate: workDate,
      firstDate: DateTime(2000), lastDate: DateTime.now().add(const Duration(days: 1)));
    if (picked != null && mounted) setState(() => workDate = picked);
  }

  Future<void> save() async {
    if (saving || !form.currentState!.validate() || repository == null) return;
    if (n(hours) <= 0 || n(hours) > 24) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter working hours between 0 and 24.')));
      return;
    }
    setState(() => saving = true);
    try {
      final start = DateTime(workDate.year,workDate.month,workDate.day,6);
      final entry = TractorDailyEntry(
        id: 'tractor-work-' + DateTime.now().microsecondsSinceEpoch.toString(),
        workDate: workDate, tractorId: tractor.text.trim(), driverName: driver.text.trim(),
        clientName: client.text.trim(), location: location.text.trim(), serviceType: service.text.trim(),
        acresCompleted: n(acres), startedAt: start,
        finishedAt: start.add(Duration(seconds: (n(hours)*3600).round())),
        fuelLitres: n(fuel), ratePerAcre: n(rate), fuelCost: n(fuelCost),
        otherIncome: n(otherIncome), otherExpenses: n(otherExpenses), notes: notes.text.trim(),
      );
      await repository!.save(entry);
      entries = repository!.loadAll()..sort((a,b) => b.workDate.compareTo(a.workDate));
      status = 'Saved on this phone • ' + entries.length.toString() + ' records';
      acres.clear(); hours.clear(); fuel.clear(); rate.clear(); fuelCost.clear();
      otherIncome.text='0'; otherExpenses.text='0'; notes.clear();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tractor work saved on this phone.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save: ' + e.toString())));
    } finally { if (mounted) setState(() => saving = false); }
  }

  Future<void> copyCsv() async {
    await Clipboard.setData(ClipboardData(text: tractorEntriesToCsv(entries)));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('CSV copied. Paste it into Excel or Google Sheets.')));
  }

  Widget field(String label, TextEditingController c, {bool requiredField=false, bool numeric=false, int lines=1}) =>
    Padding(padding: const EdgeInsets.only(bottom:10), child: TextFormField(
      controller:c, maxLines:lines,
      keyboardType:numeric ? const TextInputType.numberWithOptions(decimal:true) : TextInputType.text,
      decoration:InputDecoration(labelText:label,border:const OutlineInputBorder()),
      validator:(v) {
        if (requiredField && (v==null || v.trim().isEmpty)) return label + ' is required.';
        if (numeric && v!=null && v.trim().isNotEmpty) {
          final value=double.tryParse(v.trim());
          if (value==null || !value.isFinite || value<0) return 'Enter a valid amount of zero or more.';
        }
        return null;
      },
    ));

  Widget metric(String label, String value, IconData icon) => Expanded(child:Card(child:Padding(
    padding:const EdgeInsets.all(10), child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Icon(icon,color:const Color(0xFF176B3A)), const SizedBox(height:5),
      Text(value,style:const TextStyle(fontWeight:FontWeight.w900,fontSize:16)),
      Text(label,style:const TextStyle(fontSize:11,color:Colors.black54)),
    ]),
  )));

  @override Widget build(BuildContext context) {
    final totals=TractorDailyTotals.fromEntries(entries);
    return Scaffold(
      appBar:AppBar(title:const Text('TRACTOR DAILY LOG'),actions:[
        IconButton(tooltip:'Copy CSV for spreadsheet',onPressed:entries.isEmpty?null:copyCsv,icon:const Icon(Icons.table_view_outlined)),
        IconButton(onPressed:loading?null:load,icon:const Icon(Icons.refresh)),
      ]),
      body:loading ? const Center(child:CircularProgressIndicator()) : ListView(padding:const EdgeInsets.all(14),children:[
        Card(color:const Color(0xFFEAF4EC),child:Padding(padding:const EdgeInsets.all(14),child:Row(children:[
          const Icon(Icons.offline_pin_outlined,color:Color(0xFF176B3A),size:30),const SizedBox(width:10),
          Expanded(child:Text('OFFLINE-SAFE RECORDS\n' + status + '\nRecords remain on this account’s phone. Server sync is not enabled until an authorised database mapping is verified.',style:const TextStyle(fontSize:12))),
        ]))),
        Row(children:[metric('Total acres',totals.totalAcres.toStringAsFixed(2),Icons.landscape),metric('Hours worked',totals.totalHours.toStringAsFixed(2),Icons.schedule)]),
        Row(children:[metric('Income','KES '+totals.totalIncome.toStringAsFixed(0),Icons.payments),metric('Net earnings','KES '+totals.netEarnings.toStringAsFixed(0),Icons.account_balance_wallet)]),
        const SizedBox(height:12),
        Text('Record tractor work',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.bold)),
        const SizedBox(height:10),
        Form(key:form,child:Column(children:[
          Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(onPressed:chooseDate,icon:const Icon(Icons.calendar_month),label:Text('Work date: '+workDate.toIso8601String().split('T').first))),
          field('Tractor registration / ID',tractor,requiredField:true),
          field('Driver name',driver,requiredField:true),
          field('Farmer / client name',client,requiredField:true),
          field('Work location',location,requiredField:true),
          field('Service (ploughing, harrowing, planting…)',service,requiredField:true),
          field('Acres completed',acres,requiredField:true,numeric:true),
          field('Hours worked',hours,requiredField:true,numeric:true),
          field('Fuel used (litres)',fuel,numeric:true),
          field('Rate per acre (KSh)',rate,numeric:true),
          field('Fuel cost (KSh)',fuelCost,numeric:true),
          field('Other income (KSh)',otherIncome,numeric:true),
          field('Other expenses (KSh)',otherExpenses,numeric:true),
          field('Notes',notes,lines:2),
          SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:saving?null:save,icon:const Icon(Icons.save),label:Text(saving?'Saving…':'Save daily work'))),
        ])),
        const SizedBox(height:18),
        Row(children:[Expanded(child:Text('Saved work records',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.bold))),Text(entries.length.toString())]),
        if(entries.isEmpty) const Card(child:Padding(padding:EdgeInsets.all(18),child:Text('No tractor work recorded yet. Add your first daily record above.')))
        else ...entries.map((e)=>Card(child:ListTile(
          leading:const CircleAvatar(child:Icon(Icons.agriculture)),
          title:Text(e.serviceType+' • '+e.acresCompleted.toStringAsFixed(2)+' acres'),
          subtitle:Text(e.workDate.toIso8601String().split('T').first+' • '+e.tractorId+' • '+e.hoursWorked.toStringAsFixed(1)+' hours\n'+e.clientName+' • '+e.location),
          isThreeLine:true,
          trailing:Text('KES '+e.netEarnings.toStringAsFixed(0),style:const TextStyle(fontWeight:FontWeight.bold)),
        ))),
      ]),
    );
  }
}
