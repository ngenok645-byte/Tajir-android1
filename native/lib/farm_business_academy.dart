import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _green = Color(0xFF176B3A);
const _gold = Color(0xFFD6A52D);

const List<Map<String, String>> _lessons = [
  {'title':'Think Like a CEO, Farm Like a Professional','stage':'Farm Business Foundations','goal':'Run the farm with clear goals, records and customer focus.','body':'A professional farmer treats the farm as a business. Set measurable targets, plan production, know your customer and record every cost and sale. Separate household and farm money. Review what was planned against what actually happened. Ask four questions each week: what did we do, what did it cost, what did we produce and what should change? Make decisions from records and reliable local information rather than guesswork.','example':'A maize farmer estimates seed, fertiliser, labour, transport and expected selling price before planting, then compares actual harvest and costs with the plan.','task':'Write one farm-business goal for the next season, a target date and how you will measure success.','quiz':'What makes farming a business?','answer':'Using goals, budgets, records and market information to guide decisions.'},
  {'title':'Building Your Farm Business Plan','stage':'Farm Business Foundations','goal':'Connect your farm resources to a paying market.','body':'A useful plan describes the enterprise, customer, location, available land or housing, production calendar, inputs, labour, budget, sales route and risks. Use realistic local figures and write down assumptions. Plan the route from input purchase to production, storage, transport and payment. Include cash flow because expenses often happen before sales. Review the plan when weather, prices or customer demand changes.','example':'A poultry plan states flock size, housing, feed needs, vaccination, expected production dates, target buyers and working capital.','task':'Draft a one-page plan showing the customer, production steps, costs, sales route and three risks.','quiz':'What must a farm plan connect?','answer':'Market and customer, production, budget and cash flow, and risk management.'},
  {'title':'Choosing the Right Farming Enterprise','stage':'Starting and Growing Profitably','goal':'Choose an enterprise suited to your resources, skills and market.','body':'Do not choose a crop or animal only because its selling price looks high. Compare local demand, climate, soil, water, land size, skills, production cycle, input costs, labour and buyer reliability. Speak to buyers and nearby farmers. Estimate gross margin before committing capital. Start at a manageable scale and test assumptions before expanding.','example':'A farmer with limited water compares drought-tolerant sorghum with irrigated vegetables, considering local buyers, water costs and labour.','task':'Compare two enterprises using demand, startup cost, production time, risk and expected margin.','quiz':'Why check the market before choosing an enterprise?','answer':'A harvest is not profitable unless a reliable customer will buy it at a price that covers costs.'},
  {'title':'Understanding Farm Finances','stage':'Starting and Growing Profitably','goal':'Understand revenue, costs, profit, cash flow and working capital.','body':'Revenue is money earned from sales. Profit is what remains after business costs. Fixed costs continue even when output changes; variable costs change with production. Cash flow tracks when money enters and leaves. A farm can show profit on paper but run out of cash when buyers pay late. Count seed, fertiliser, labour, transport, packaging, storage, repairs and finance costs. Keep working capital for the next cycle.','example':'Selling 30 bags at KSh 3,000 gives KSh 90,000 revenue. If total costs are KSh 64,000, estimated operating profit is KSh 26,000.','task':'Calculate revenue, all costs and profit for one farm activity, including transport and labour.','quiz':'How do revenue and profit differ?','answer':'Revenue is total sales income; profit is revenue minus costs.'},
  {'title':'Starting a Farm with Limited Capital','stage':'Starting and Growing Profitably','goal':'Start at a scale your capital and management can support.','body':'List essential costs and items that can wait. Compare leasing, hiring machinery, cooperative purchasing and buying equipment. Avoid expensive assets that sit idle. Keep an emergency reserve and do not spend all cash on planting materials. Check supplier quality, quantity and delivery terms. Expand after the first cycle demonstrates that the business model works.','example':'A small farmer hires tractor services and uses saved capital for quality seed, soil testing and timely weeding instead of buying a tractor.','task':'Prepare a startup budget and mark each item essential, hire, share or postpone.','quiz':'How can startup costs be reduced without lowering quality?','answer':'Hire or share costly equipment while protecting spending on essential quality inputs.'},
  {'title':'Identifying Profitable Markets','stage':'Starting and Growing Profitably','goal':'Find buyers and understand what they value before production.','body':'Identify who buys, required grade, volume, timing, collection method, deductions and payment terms. Compare farm-gate, cooperative, institutional, retail and processor channels. Include transport, packaging, handling and payment delays in your calculation. Ask buyers for specifications and record offers. Avoid relying on one buyer where alternatives exist.','example':'An aggregator offers a higher price but requires sorted dry grain and delivery; a school buyer pays less but collects at the farm.','task':'Ask two buyers about quality, price basis, volume, collection and payment terms.','quiz':'What should be compared besides the quoted price?','answer':'Quality requirements, transport, deductions, volume and payment reliability.'},
  {'title':'Planning Production for Maximum Profit','stage':'Starting and Growing Profitably','goal':'Schedule production to meet demand and use resources efficiently.','body':'Plan land preparation, planting dates, seed rate, spacing, nutrition, water, pest scouting, labour peaks and harvest. Work backwards from the delivery date. Stagger planting where it reduces price or labour risk. Estimate realistic yield using local evidence. Arrange storage and transport before harvest. Review weather and extension guidance during the season.','example':'A vegetable grower plants blocks at intervals so harvesting and sales are spread across several weeks.','task':'Create a season calendar with six activities, dates, responsible people and estimated costs.','quiz':'Why plan backwards from the market date?','answer':'To align planting, labour, harvesting, handling and delivery with buyer needs.'},
  {'title':'Managing Farm Workers and Operations','stage':'Starting and Growing Profitably','goal':'Organise responsibilities, safety and daily work.','body':'Explain the task, expected result, quality standard, deadline and supervisor. Keep attendance and task records. Train workers in safe handling of tools, chemicals, machinery and animals. Provide appropriate protective equipment and clean water. Treat workers fairly and follow applicable labour requirements. Hold short check-ins and solve problems early.','example':'A spraying record identifies the field, product label directions, weather, trained operator, protective equipment and completion time.','task':'Write a task sheet for planting or feeding with task, person, deadline and quality check.','quiz':'What belongs in a clear task assignment?','answer':'Task, quality standard, responsible person, deadline and safety instructions.'},
  {'title':'Smart Crop Farming Strategies','stage':'Professional Farm Production','goal':'Improve crop performance through timely, locally suitable practices.','body':'Check field history and soil condition. Select suitable varieties from reliable sources and follow recommended seed rates and spacing. Plant when seasonal conditions are suitable. Use integrated pest management: scout, identify problems correctly, prevent where possible and apply approved products only when justified and according to the label. Rotate crops where appropriate and harvest at the right maturity.','example':'A maize farmer scouts weekly, records pest signs and seeks extension advice before deciding on a control measure.','task':'Create a weekly crop scouting checklist for growth stage, weeds, pests, disease, moisture and action.','quiz':'Why identify a pest before applying a chemical?','answer':'To avoid unnecessary costs, crop damage, unsafe use and resistance.'},
  {'title':'Profitable Livestock and Poultry Farming','stage':'Professional Farm Production','goal':'Manage animals with planned health, feed and market systems.','body':'Profitability depends on suitable breeds, housing, stocking density, clean water, balanced feed, hygiene, vaccination and veterinary support. Record births, deaths, weight, egg production, feed use, treatments and sales. Calculate feed cost per unit of output. Buy healthy stock from reputable sources and quarantine new animals where advised. Plan markets and transport before sale.','example':'A poultry keeper tracks feed use, mortality, egg count and sales to detect problems early.','task':'List the daily, weekly and monthly records needed for one livestock enterprise.','quiz':'Which records help show poultry profitability?','answer':'Feed, bird numbers, mortality, egg or weight output, treatments and sales.'},
  {'title':'Soil Health, Irrigation, and Farm Technology','stage':'Professional Farm Production','goal':'Protect soil and water and invest in useful technology.','body':'Healthy soil supports roots, water storage and nutrient cycling. Use soil tests where available, add suitable organic matter, reduce erosion and avoid compaction. Irrigate according to crop stage and soil; avoid waterlogging. Technology may include weather information, moisture monitoring, GPS measurement, digital records and mechanisation. Compare its full cost with the time, yield or quality benefit before buying.','example':'A small farm uses mulching and drip irrigation to reduce evaporation and checks whether water savings justify the equipment cost.','task':'Inspect a field for erosion, compaction, organic matter and water management. Record two improvements.','quiz':'What should guide a technology investment?','answer':'Whether it solves a real problem and its expected benefit exceeds its full cost.'},
  {'title':'Buying Farm Inputs at the Right Price','stage':'Professional Farm Production','goal':'Buy genuine inputs at a fair total cost and at the right time.','body':'Compare suppliers using authenticity, registration where applicable, expiry date, batch number, storage condition, unit price, transport and delivery time. A low price can hide counterfeit or poor-quality products. Buy quantities that can be stored safely and used within shelf life. Keep receipts and supplier details. Follow professional advice and product labels.','example':'Two fertiliser quotes differ by KSh 150 per bag. Check bag weight, grade, supplier credibility and delivery charges before deciding.','task':'Compare three suppliers for one input using price, quality evidence, transport and delivery date.','quiz':'Why is the cheapest input not always the best?','answer':'Authenticity, grade, delivery and safe storage affect real cost and results.'},
  {'title':'Marketing, Branding, and Selling Your Produce','stage':'Financial and Market Management','goal':'Present produce consistently and negotiate sales that protect your margin.','body':'A farm brand communicates origin, reliability and quality. Use a clear name, accurate descriptions and consistent grading. Sort and package produce to buyer requirements. Know your minimum acceptable price after production, handling, transport and selling costs. Confirm quantity, grade, delivery, payment date and responsibility for losses in writing. Never make claims you cannot prove.','example':'A farmer group uses consistent 90 kg bag weights, clean packaging and delivery records to build buyer confidence.','task':'Draft a product description with crop, grade, quantity, location, harvest period and contact route.','quiz':'What should be agreed before a large delivery?','answer':'Grade, quantity, price, delivery terms, acceptance checks and payment timing.'},
  {'title':'Recordkeeping and Financial Control','stage':'Financial and Market Management','goal':'Keep complete records to measure performance and control money.','body':'Record every sale, purchase, expense, loan, stock movement and payment when it happens. Keep receipts and separate business and household transactions. Use a cashbook and stock register. Reconcile cash and mobile-money statements regularly. Record quantities and units consistently. Review records weekly and prepare a profit summary after each production cycle. Protect private financial information.','example':'Record bags sold, price, buyer, payment method, transport charge and date, then compare with the M-Pesa statement.','task':'Start a cashbook with date, description, money in, money out, payment method and balance.','quiz':'Why record transactions immediately?','answer':'It reduces forgotten transactions and improves the accuracy of balances and profit.'},
  {'title':'Managing Risks and Agricultural Losses','stage':'Financial and Market Management','goal':'Identify threats early and prepare ways to reduce their impact.','body':'Risks include drought, excess rain, pests, disease, fire, theft, price changes, supplier failure, breakdowns and delayed payment. Rate likelihood and impact. Use crop diversity, drainage, safe storage, animal health, maintenance, buyer diversification, emergency savings and suitable insurance. Understand exclusions, evidence requirements and claim deadlines before buying cover. Keep dated records.','example':'A farmer facing uncertain rainfall staggers planting, improves drainage and keeps a reserve for replanting.','task':'List five enterprise risks, rank each high, medium or low and write a prevention action.','quiz':'What two factors help prioritise risks?','answer':'Likelihood and seriousness of impact.'},
  {'title':'Building Strong Customer Relationships','stage':'Financial and Market Management','goal':'Earn repeat business through reliability and clear communication.','body':'Customers value accurate information, consistent quality, on-time delivery and clear payment terms. Confirm orders and communicate early when conditions change. Keep records of preferences and complaints. Respond respectfully and agree on practical remedies. Ask for feedback and improve. Never promise a volume or quality you cannot reasonably supply.','example':'A supplier informs a buyer early about a weather delay and proposes a new collection time, protecting trust.','task':'Write a follow-up message thanking a buyer and asking for feedback on quality and delivery.','quiz':'What builds long-term customer trust?','answer':'Honest communication, consistent quality, reliable delivery and fair problem solving.'},
  {'title':'Scaling Your Farm Business','stage':'Wealth, Sustainability and Legacy','goal':'Expand only when demand and the current operation are proven.','body':'Growth may mean more acreage, another product, value addition, storage or new buyers. Check working capital, management capacity, labour, equipment, demand and risk. Test a small expansion and measure results. Avoid borrowing on optimistic yield or price assumptions. Use conservative budgets and check whether the business can repay debt in a weaker season.','example':'A poultry unit tests a second batch and confirms feed supply, housing, buyers and cash flow before doubling flock size.','task':'Calculate capital, operating cost, expected revenue and a downside scenario for one expansion idea.','quiz':'What should be proven before expansion?','answer':'Reliable demand, sound unit economics, adequate cash and management capacity.'},
  {'title':'Reinvesting Profits and Building Wealth','stage':'Wealth, Sustainability and Legacy','goal':'Use profit deliberately to strengthen the business and household resilience.','body':'Allocate money for next-season inputs, maintenance, debt, emergency reserves and planned investment. Reinvest in improvements with measurable returns, such as storage, soil improvement or water efficiency. Do not treat all sales revenue as profit. Review investment risk, liquidity and the time before benefits arrive. Keep household drawings within an agreed plan.','example':'After a good harvest, a farmer reserves money for the next crop, repairs a store and invests in improved drying equipment.','task':'Prepare a profit-allocation plan for reinvestment, reserves, debt and household needs.','quiz':'Why reserve working capital before personal drawings?','answer':'To ensure the next production cycle and essential operating costs are funded.'},
  {'title':'Sustainable Farming and Long-Term Growth','stage':'Wealth, Sustainability and Legacy','goal':'Protect the natural resources that support long-term productivity.','body':'Sustainable farming combines economic viability, responsible resource use and social wellbeing. Protect soil cover, manage nutrients, conserve water, reduce waste and use integrated pest management. Protect workers and neighbours from hazards. Track soil condition, water use, input efficiency, yields and profit. Choose practices that fit local conditions and verify recommendations with credible sources.','example':'A farm combines crop rotation, cover crops, careful manure handling and efficient irrigation, then monitors costs and soil condition.','task':'Choose two practices to improve soil or water this season and define how results will be measured.','quiz':'What makes a farming practice sustainable?','answer':'It remains economically workable while protecting soil, water, people and future productive capacity.'},
  {'title':'Building a Farming Legacy for Future Generations','stage':'Wealth, Sustainability and Legacy','goal':'Build a farm business that can be understood and responsibly passed on.','body':'A legacy is built through skills, records, healthy land, trusted relationships and clear governance. Document farm boundaries, agreements, assets, debts, suppliers, customers, procedures and emergency contacts. Train successors in finance, production and safety. Discuss ownership and succession openly and seek qualified legal and financial advice for formal arrangements. Build a business that does not depend on one person remembering everything.','example':'A family farm maintains an asset register, field maps, seasonal plans, customer contacts and clear responsibilities so a successor can continue operations.','task':'Write a one-page continuity note with assets, seasonal activities, key contacts and decision-makers.','quiz':'What are the foundations of a farm legacy?','answer':'Healthy resources, reliable records, trained people, clear agreements and responsible succession planning.'},
];

class TajirFarmBusinessAcademyPage extends StatefulWidget {
  const TajirFarmBusinessAcademyPage({super.key});
  @override State<TajirFarmBusinessAcademyPage> createState() => _TajirFarmBusinessAcademyPageState();
}

class _TajirFarmBusinessAcademyPageState extends State<TajirFarmBusinessAcademyPage> with WidgetsBindingObserver {
  Timer? _accessRefreshTimer;
  bool _refreshingAccess = false;
  final db = Supabase.instance.client;
  final phone = TextEditingController();
  final Set<int> unlocked = {1, 2};
  final Set<int> completed = {};
  bool loading = true, paying = false;
  String? error;

  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    loadAccess();
    // Keep access in sync while the Academy remains open after a delayed M-Pesa callback.
    _accessRefreshTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted && !_refreshingAccess && !paying) loadAccess();
    });
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) loadAccess();
  }
  @override void dispose() {
    _accessRefreshTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    phone.dispose();
    super.dispose();
  }

  Future<void> loadAccess() async {
    if (_refreshingAccess || !mounted) return;
    _refreshingAccess = true;
    setState(() { loading = true; error = null; });
    try {
      final user = db.auth.currentUser;
      if (user == null) throw const FormatException('Sign in to access your learning account.');
      final rows = await db.from('tajir_academy_unlocks').select('lesson_id').eq('user_id', user.id);
      final done = await db.from('tajir_academy_progress').select('lesson_id').eq('user_id', user.id);
      unlocked..clear()..addAll([1, 2])..addAll(List<Map<String,dynamic>>.from(rows).map((r) => (r['lesson_id'] as num).toInt()));
      completed..clear()..addAll(List<Map<String,dynamic>>.from(done).map((r) => (r['lesson_id'] as num).toInt()));
    } catch (e) { error = e.toString().replaceFirst('Exception: ', ''); }
    if (mounted) setState(() => loading = false);
    _refreshingAccess = false;
  }

  Future<void> unlockLesson(int id) async {
    // Always check the server first: a previous payment may already have unlocked it.
    await loadAccess();
    if (error != null) return;
    if (id <= 2 || unlocked.contains(id)) { await openLesson(id); return; }
    if (paying) return;
    phone.text = db.auth.currentUser?.phone ?? '';
    final ok = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
      title: const Text('Unlock this lesson'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('One-time payment: KSh 30. After M-Pesa confirms payment, this lesson remains unlocked on your TAJIR account.'),
        const SizedBox(height: 12),
        TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'M-Pesa phone number', hintText: '07XXXXXXXX', border: OutlineInputBorder())),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Pay KSh 30'))],
    ));
    if (ok != true) return;
    setState(() { paying = true; error = null; });
    try {
      final digits = phone.text.replaceAll(RegExp(r'[^0-9]'), '');
      if (digits.length < 10) throw const FormatException('Enter a valid M-Pesa phone number.');
      final response = await db.functions.invoke('tajir-academy-mpesa', body: {'action':'initiate','lesson_id':id,'phone':digits});
      final data = response.data;
      if (response.status != 200 || data is! Map || data['success'] != true) {
        throw FormatException(data is Map ? (data['error']?.toString() ?? 'M-Pesa payment could not be started.') : 'M-Pesa payment could not be started.');
      }
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('M-Pesa request sent. Complete the prompt. The lesson opens after payment is verified.')));
      // Safaricom callbacks can arrive after the STK prompt is completed.
      // Keep checking this signed-in user's unlock for up to 60 seconds so
      // the lesson opens automatically for every paying client.
      final userId = db.auth.currentUser?.id;
      var accessGranted = false;
      if (userId != null) {
        for (var attempt = 0; attempt < 20; attempt++) {
          await Future.delayed(const Duration(seconds: 3));
          final rows = await db
              .from('tajir_academy_unlocks')
              .select('lesson_id')
              .eq('user_id', userId)
              .eq('lesson_id', id)
              .limit(1);
          if (rows.isNotEmpty) {
            accessGranted = true;
            break;
          }
        }
      }
      await loadAccess();
      if (mounted && accessGranted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Payment confirmed. Your lesson is now unlocked.')),
        );
        await openLesson(id);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Payment is still being confirmed. Tap refresh shortly; do not pay again.')),
        );
      }
    } catch (e) { if (mounted) setState(() => error = e.toString().replaceFirst('Exception: ', '')); }
    finally { if (mounted) setState(() => paying = false); }
  }

  Future<void> openLesson(int id) async {
    if (!unlocked.contains(id)) return unlockLesson(id);
    final row = _lessons[id - 1];
    final result = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => _AcademyLessonPage(
      lesson: row,
      done: completed.contains(id),
      onComplete: () async {
        final user = db.auth.currentUser;
        if (user == null) throw const FormatException('Sign in again to save your progress.');
        await db.from('tajir_academy_progress').upsert({'user_id':user.id,'lesson_id':id}, onConflict:'user_id,lesson_id');
      },
    )));
    if (result == true) { completed.add(id); if (mounted) setState(() {}); }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Farm Business Academy'), actions: [IconButton(onPressed: loading ? null : loadAccess, icon: const Icon(Icons.refresh), tooltip: 'Refresh access')]),
    body: RefreshIndicator(onRefresh: loadAccess, child: ListView(padding: const EdgeInsets.all(15), children: [
      Container(padding: const EdgeInsets.all(18), decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), gradient: const LinearGradient(colors:[_green,Color(0xFF0D4D2B)])), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children:[Icon(Icons.school,color:_gold,size:28),SizedBox(width:9),Text('TAJIR HARVEST GUARD',style:TextStyle(color:Colors.white,fontWeight:FontWeight.w900))]),
        const SizedBox(height:12),
        const Text('Build a profitable farm business.',style:TextStyle(color:Colors.white,fontSize:23,fontWeight:FontWeight.w900)),
        const SizedBox(height:6),
        const Text('20 practical lessons from farm planning to a lasting legacy.',style:TextStyle(color:Colors.white70,height:1.4)),
        const SizedBox(height:12),
        const Text('LESSONS 1–2 FREE  •  LESSONS 3–20 KSh 30 EACH',style:TextStyle(color:Color(0xFFFFE8A3),fontWeight:FontWeight.w900,fontSize:11)),
      ])),
      const SizedBox(height:12),
      Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('Your learning progress',style:TextStyle(fontSize:17,fontWeight:FontWeight.w800)),
        const SizedBox(height:8),
        LinearProgressIndicator(value:completed.length/20,minHeight:9,color:_green,backgroundColor:const Color(0xFFE4EDE5)),
        const SizedBox(height:7),
        Text(completed.length.toString()+' of 20 completed • '+unlocked.length.toString()+' unlocked',style:const TextStyle(fontWeight:FontWeight.w600)),
        const Text('All 18 paid lessons cost KSh 540. Each is paid once and remains linked to your account.',style:TextStyle(fontSize:12,color:Colors.black54)),
      ]))),
      if (loading) const Center(child:Padding(padding:EdgeInsets.all(18),child:CircularProgressIndicator())),
      if (error != null) Card(color:Colors.red.shade50,child:Padding(padding:const EdgeInsets.all(12),child:Text(error!,style:const TextStyle(color:Colors.red)))),
      for (int i=0;i<_lessons.length;i++) ...[
        if(i==0||_lessons[i]['stage']!=_lessons[i-1]['stage']) Padding(padding:const EdgeInsets.only(top:16,bottom:7),child:Text(_lessons[i]['stage']!.toUpperCase(),style:const TextStyle(color:_green,fontWeight:FontWeight.w900,letterSpacing:1))),
        Card(margin:const EdgeInsets.only(bottom:7),child:ListTile(
          onTap:loading?null:()=>openLesson(i+1),
          leading:CircleAvatar(backgroundColor:completed.contains(i+1)?const Color(0xFFE5F3E8):const Color(0xFFFFF4D9),child:completed.contains(i+1)?const Icon(Icons.check,color:_green):Text((i+1).toString().padLeft(2,'0'),style:const TextStyle(color:_green,fontWeight:FontWeight.w900))),
          title:Text(_lessons[i]['title']!,style:const TextStyle(fontWeight:FontWeight.w800,fontSize:14)),
          subtitle:Text(i<2?'FREE':unlocked.contains(i+1)?'UNLOCKED • REVISIT ANYTIME':'KSh 30 • ONE-TIME UNLOCK',style:const TextStyle(fontSize:10,fontWeight:FontWeight.w800)),
          trailing:Icon(completed.contains(i+1)?Icons.check_circle:unlocked.contains(i+1)?Icons.arrow_forward_ios:Icons.lock_outline,color:_green,size:18),
        )),
      ],
      const SizedBox(height:15),
      const Text('Lessons are read inside TAJIR. There is no lesson download option. Verify farm recommendations with current local extension advice and product labels.',style:TextStyle(fontSize:11,color:Colors.black54,height:1.4)),
    ])),
  );
}

class _AcademyLessonPage extends StatefulWidget {
  final Map<String,String> lesson;
  final bool done;
  final Future<void> Function() onComplete;
  const _AcademyLessonPage({required this.lesson,required this.done,required this.onComplete});
  @override State<_AcademyLessonPage> createState()=>_AcademyLessonPageState();
}
class _AcademyLessonPageState extends State<_AcademyLessonPage> {
  bool answer=false,saving=false;
  String? error;
  @override Widget build(BuildContext context) {
    final l=widget.lesson;
    return Scaffold(appBar:AppBar(title:const Text('Farm Business Academy')),body:ListView(padding:const EdgeInsets.all(18),children:[
      Text(l['stage']!.toUpperCase(),style:const TextStyle(color:_green,fontWeight:FontWeight.w900,letterSpacing:1)),
      const SizedBox(height:8),
      Text(l['title']!,style:const TextStyle(fontSize:25,fontWeight:FontWeight.w900,height:1.15)),
      const SizedBox(height:14),
      _section('WHAT YOU WILL LEARN',l['goal']!,Icons.flag_outlined),
      const SizedBox(height:12),
      _section('LESSON',l['body']!,Icons.menu_book_outlined),
      const SizedBox(height:12),
      _section('PRACTICAL EXAMPLE',l['example']!,Icons.agriculture_outlined),
      const SizedBox(height:12),
      _section('YOUR ASSIGNMENT',l['task']!,Icons.assignment_outlined),
      const SizedBox(height:12),
      Card(child:Padding(padding:const EdgeInsets.all(15),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('CHECK YOUR UNDERSTANDING',style:TextStyle(color:_green,fontWeight:FontWeight.w900)),
        const SizedBox(height:8),
        Text(l['quiz']!,style:const TextStyle(fontWeight:FontWeight.w700,fontSize:15)),
        const SizedBox(height:8),
        if(!answer)OutlinedButton.icon(onPressed:()=>setState(()=>answer=true),icon:const Icon(Icons.lightbulb_outline),label:const Text('Show model answer')),
        if(answer)Text(l['answer']!,style:const TextStyle(height:1.5)),
      ]))),
      if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
      const SizedBox(height:15),
      FilledButton.icon(onPressed:saving||widget.done?null:()async{
        setState(()=>saving=true);
        try{await widget.onComplete();if(mounted)Navigator.pop(context,true);}
        catch(e){if(mounted)setState(()=>error=e.toString());}
        if(mounted)setState(()=>saving=false);
      },icon:const Icon(Icons.check_circle_outline),label:Text(widget.done?'Lesson completed':saving?'Saving progress…':'Mark lesson complete')),
    ]));
  }
  Widget _section(String title,String body,IconData icon)=>Container(padding:const EdgeInsets.all(15),decoration:BoxDecoration(color:Colors.white,border:Border.all(color:const Color(0xFFE2EAE3)),borderRadius:BorderRadius.circular(15)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Row(children:[Icon(icon,color:_green),const SizedBox(width:8),Text(title,style:const TextStyle(fontWeight:FontWeight.w900,color:_green,fontSize:12))]),
    const SizedBox(height:8),Text(body,style:const TextStyle(fontSize:15,height:1.6)),
  ]));
}
