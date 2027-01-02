import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Khatma tracker matching Said's approved mockup (2027-01-02): emerald
// mihrab header with gold progress ring, cream current-reading card,
// 30-juz grid, daily goal + week activity, hadith banner.
// Real data only: progress derives from the Mushaf's saved page
// (last_mushaf_page); daily pages are recorded when the page advances.
const _ink = Color(0xFF04231A), _ink2 = Color(0xFF073B2A), _ink3 = Color(0xFF0B4F36);
const _gold = Color(0xFFD6B46A), _pale = Color(0xFFF0DDAA);
const _cream = Color(0xFFFFFBF2);
const juzStartPages = [1,22,42,62,82,102,121,142,162,182,201,222,242,262,282,302,322,342,362,382,402,422,442,462,482,502,522,542,562,582];
int juzForPage(int page) {
  var j = 1;
  for (var i = 0; i < juzStartPages.length; i++) {
    if (page >= juzStartPages[i]) j = i + 1;
  }
  return j;
}
String _dayKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';

/// Call whenever the Mushaf page advances so Khatma daily stats are real.
Future<void> khatmaRecordPage(int page) async {
  try {
    final p = await SharedPreferences.getInstance();
    final prev = p.getInt('khatma_last_seen_page') ?? page;
    if (page > prev) {
      final raw = p.getString('khatma_days') ?? '{}';
      final days = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final k = _dayKey(DateTime.now());
      days[k] = ((days[k] as num?)?.toInt() ?? 0) + (page - prev);
      // keep last 60 days only
      final keys = days.keys.toList()..sort();
      while (keys.length > 60) { days.remove(keys.removeAt(0)); }
      await p.setString('khatma_days', jsonEncode(days));
    }
    await p.setInt('khatma_last_seen_page', page);
  } catch (_) {}
}

class KhatmaScreen extends StatefulWidget {
  final VoidCallback onContinue; // opens Mushaf at saved page
  final String Function(int page) surahLabel; // e.g. سورة البقرة • الآية 255
  const KhatmaScreen({super.key, required this.onContinue, required this.surahLabel});
  @override State<KhatmaScreen> createState() => _KhatmaScreenState();
}
class _KhatmaScreenState extends State<KhatmaScreen> {
  int page = 1; int goal = 5; Map<String, int> days = {}; bool loading = true;
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('khatma_days') ?? '{}';
    Map<String, int> d = {};
    try { d = Map<String, dynamic>.from(jsonDecode(raw) as Map).map((k, v) => MapEntry(k, (v as num).toInt())); } catch (_) {}
    if (!mounted) return;
    setState(() {
      page = (p.getInt('last_mushaf_page') ?? 1).clamp(1, 604).toInt();
      goal = p.getInt('khatma_daily_goal') ?? 5;
      days = d; loading = false;
    });
  }
  int get todayPages => days[_dayKey(DateTime.now())] ?? 0;
  int get streak {
    var s = 0; var d = DateTime.now();
    if ((days[_dayKey(d)] ?? 0) == 0) d = d.subtract(const Duration(days: 1));
    while ((days[_dayKey(d)] ?? 0) > 0) { s++; d = d.subtract(const Duration(days: 1)); }
    return s;
  }
  Future<void> _editGoal() async {
    final v = await showDialog<int>(context: context, builder: (ctx) => AlertDialog(
      backgroundColor: _ink2, title: const Text('هدف اليوم (صفحات)', style: TextStyle(color: _pale)),
      content: Wrap(spacing: 8, children: [for (final g in [1,2,3,5,10,15,20])
        ChoiceChip(label: Text('$g'), selected: goal == g, onSelected: (_) => Navigator.pop(ctx, g))]),
    ));
    if (v == null) return;
    final p = await SharedPreferences.getInstance();
    await p.setInt('khatma_daily_goal', v);
    if (mounted) setState(() => goal = v);
  }
  Future<void> _restart() async {
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      backgroundColor: _ink2, title: const Text('بدء ختمة جديدة؟', style: TextStyle(color: _pale)),
      content: const Text('سيبدأ التتبع من الصفحة الأولى. علامة المصحف لا تُحذف.', style: TextStyle(color: Colors.white70)),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('بدء جديد'))],
    ));
    if (ok != true) return;
    final p = await SharedPreferences.getInstance();
    await p.setInt('last_mushaf_page', 1);
    await p.setInt('khatma_last_seen_page', 1);
    await p.setInt('khatma_count', (p.getInt('khatma_count') ?? 0) + 1);
    if (mounted) setState(() => page = 1);
  }
  @override Widget build(BuildContext context) {
    final pct = page / 604;
    final juz = juzForPage(page);
    final doneJuz = juz - 1;
    return Scaffold(
      backgroundColor: _cream,
      body: loading ? const Center(child: CircularProgressIndicator(color: _gold))
      : ListView(padding: EdgeInsets.zero, children: [
        // Emerald mihrab header (approved mockup)
        Container(
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF0A4A33), _ink])),
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
          child: Column(children: [
            Row(children: [
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_forward, color: _pale), tooltip: 'رجوع'),
              const Spacer(),
              IconButton(onPressed: _restart, icon: const Icon(Icons.restart_alt, color: _gold), tooltip: 'ختمة جديدة'),
            ]),
            const Text('خَتْمَة', style: TextStyle(color: _pale, fontSize: 40, fontWeight: FontWeight.bold, height: 1.2)),
            const Text('تتبع ختمتك للقرآن الكريم', style: TextStyle(color: Colors.white70, fontSize: 13)),
            const SizedBox(height: 10),
            Row(children: [Container(width: 52, height: 1, color: _gold), const Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: Icon(Icons.auto_awesome, color: _gold, size: 14)), Container(width: 52, height: 1, color: _gold)]),
            const SizedBox(height: 16),
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('تقدم الختمة', style: TextStyle(color: Colors.white70, fontSize: 12)),
                Text('${(pct * 100).round()}%', style: const TextStyle(color: Colors.white, fontSize: 44, fontWeight: FontWeight.bold, height: 1.1)),
                Text('$doneJuz من 30 جزءًا', style: const TextStyle(color: _pale, fontSize: 13)),
                const SizedBox(height: 6),
                Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: _gold.withValues(alpha: .7))),
                  child: Text('متبقي ${30 - doneJuz} أجزاء', style: const TextStyle(color: _pale, fontSize: 11))),
              ])),
              SizedBox(width: 118, height: 118, child: Stack(alignment: Alignment.center, children: [
                SizedBox(width: 118, height: 118, child: CircularProgressIndicator(value: pct, strokeWidth: 9, color: _gold, backgroundColor: Colors.white.withValues(alpha: .14))),
                const Icon(Icons.menu_book_rounded, color: _pale, size: 46),
              ])),
              const SizedBox(width: 14),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _stat(Icons.local_fire_department, '$streak', 'يوم متتالي'),
                _stat(Icons.menu_book_outlined, '$page', 'صفحة مقروءة'),
                _stat(Icons.track_changes, '$todayPages', 'صفحات اليوم'),
              ]),
            ]),
          ]),
        ),
        // Current reading card
        Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 0), child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: _gold.withValues(alpha: .5)), boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 10, offset: Offset(0, 3))]),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [Icon(Icons.menu_book_outlined, color: _ink3, size: 18), SizedBox(width: 6),
              Text('القراءة الحالية', style: TextStyle(color: _ink3, fontWeight: FontWeight.bold, fontSize: 13))]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.surahLabel(page), style: const TextStyle(color: _ink, fontSize: 22, fontWeight: FontWeight.bold)),
                Text('الجزء $juz • الصفحة $page', style: const TextStyle(color: Colors.black54, fontSize: 12)),
              ])),
              Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(color: _ink3, borderRadius: BorderRadius.circular(10)),
                child: Text('الصفحة $page\nمن 604', textAlign: TextAlign.center, style: const TextStyle(color: _pale, fontSize: 11, fontWeight: FontWeight.bold))),
            ]),
            const SizedBox(height: 14),
            SizedBox(width: double.infinity, height: 52, child: FilledButton.icon(
              onPressed: widget.onContinue,
              style: FilledButton.styleFrom(backgroundColor: _ink3, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: _gold))),
              icon: const Icon(Icons.menu_book_rounded, color: _pale),
              label: const Text('متابعة القراءة', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
            )),
          ]),
        )),
        // Juz grid
        Padding(padding: const EdgeInsets.fromLTRB(18, 20, 18, 8), child: Row(children: [
          const Icon(Icons.auto_awesome, color: _gold, size: 16), const SizedBox(width: 6),
          const Text('تقدم الأجزاء', style: TextStyle(color: _ink, fontSize: 17, fontWeight: FontWeight.bold)),
        ])),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: GridView.count(
          crossAxisCount: 10, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 6, crossAxisSpacing: 6,
          children: [for (var j = 1; j <= 30; j++)
            Container(
              decoration: BoxDecoration(
                color: j < juz ? _ink3 : (j == juz ? _gold : Colors.white),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: j == juz ? const Color(0xFF8A6A2F) : _gold.withValues(alpha: .45))),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('$j', style: TextStyle(color: j < juz ? Colors.white : _ink, fontWeight: FontWeight.bold, fontSize: 13)),
                Icon(j < juz ? Icons.check : (j == juz ? Icons.bookmark : Icons.remove), size: 10, color: j < juz ? _gold : _ink3),
              ]),
            )],
        )),
        // Daily goal + week activity
        Padding(padding: const EdgeInsets.fromLTRB(16, 18, 16, 0), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [const Icon(Icons.track_changes, color: _gold, size: 17), const SizedBox(width: 6),
              const Text('هدف اليوم', style: TextStyle(color: _ink, fontWeight: FontWeight.bold)),
              const Spacer(),
              IconButton(onPressed: _editGoal, icon: const Icon(Icons.edit_outlined, size: 17, color: _ink3), tooltip: 'تعديل الهدف', constraints: const BoxConstraints(minWidth: 36, minHeight: 36), padding: EdgeInsets.zero)]),
            LinearProgressIndicator(value: goal == 0 ? 0 : (todayPages / goal).clamp(0.0, 1.0), minHeight: 8, color: _ink3, backgroundColor: _gold.withValues(alpha: .25), borderRadius: BorderRadius.circular(99)),
            const SizedBox(height: 8),
            Text('$todayPages من $goal صفحات', style: const TextStyle(color: Colors.black54, fontSize: 12)),
          ]))),
          const SizedBox(width: 12),
          Expanded(child: _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [Icon(Icons.calendar_month_outlined, color: _gold, size: 17), SizedBox(width: 6),
              Text('نشاط الأسبوع', style: TextStyle(color: _ink, fontWeight: FontWeight.bold))]),
            const SizedBox(height: 12),
            SizedBox(height: 64, child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var i = 6; i >= 0; i--) Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                Container(height: 8 + 48 * math.min(1.0, (days[_dayKey(DateTime.now().subtract(Duration(days: i)))] ?? 0) / math.max(1, goal)),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(color: i == 0 ? _gold : _ink3.withValues(alpha: .55), borderRadius: BorderRadius.circular(4))),
                const SizedBox(height: 4),
                Text(const ['السبت','الأحد','الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة'][(DateTime.now().subtract(Duration(days: i)).weekday + 1) % 7].substring(0, 3),
                  style: const TextStyle(fontSize: 8, color: Colors.black45)),
              ])),
            ])),
          ]))),
        ])),
        // Hadith banner
        Padding(padding: const EdgeInsets.fromLTRB(16, 18, 16, 26), child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), gradient: const LinearGradient(colors: [Color(0xFF0A5233), _ink]), border: Border.all(color: _gold)),
          child: const Column(children: [
            Text('قال رسول الله ﷺ', style: TextStyle(color: _gold, fontSize: 11)),
            Text('«خَيْرُكُمْ مَنْ تَعَلَّمَ الْقُرْآنَ وَعَلَّمَهُ»', textAlign: TextAlign.center, style: TextStyle(color: _pale, fontSize: 17, height: 1.9, fontWeight: FontWeight.bold)),
          ]),
        )),
      ]),
    );
  }
  Widget _stat(IconData icon, String value, String label) => Padding(padding: const EdgeInsets.only(bottom: 10),
    child: Row(children: [Icon(icon, color: _gold, size: 19), const SizedBox(width: 7),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(value, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold, height: 1.1)),
        Text(label, style: const TextStyle(color: Colors.white60, fontSize: 10)),
      ])]));
  Widget _card(Widget child) => Container(padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: _gold.withValues(alpha: .4))),
    child: child);
}
