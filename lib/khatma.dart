import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Khatma tracker rebuilt element-by-element to Said's approved design
// (2027-01-02): emerald mihrab arch with double gold trim and arabesque
// corners, star medallion + bookmark ribbon over the title, thick gold
// progress ring with a book on a rehal, stats column with dividers,
// cream current-reading card with a hanging gold ribbon, green checked
// juz tiles with a gold current tile, daily-goal + week-activity cards
// side by side, and the hadith banner. No mockup name/photo/numbers:
// real data only, progress derives from the Mushaf's saved page
// (last_mushaf_page); daily pages are recorded when the page advances.
const _ink = Color(0xFF04231A), _ink2 = Color(0xFF073B2A), _ink3 = Color(0xFF0B4F36);
const _gold = Color(0xFFD6B46A), _goldDeep = Color(0xFFB98F3E), _pale = Color(0xFFF0DDAA);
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
    final label = widget.surahLabel(page);
    final parts = label.split('•').map((e) => e.trim()).toList();
    return Scaffold(
      backgroundColor: _cream,
      body: loading ? const Center(child: CircularProgressIndicator(color: _gold))
      : ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        // ===== Emerald mihrab header (approved design) =====
        Container(
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF0C5A3C), Color(0xFF06301F), _ink])),
          child: CustomPaint(painter: _MihrabPainter(), child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
            child: Column(children: [
              Row(children: [
                _roundBtn(Icons.arrow_forward, 'رجوع', () => Navigator.pop(context)),
                const Spacer(),
                _roundBtn(Icons.restart_alt, 'ختمة جديدة', _restart),
              ]),
              // Star medallion + bookmark ribbon at the arch apex
              SizedBox(height: 34, child: Stack(alignment: Alignment.center, children: [
                Positioned(left: MediaQuery.of(context).size.width / 2 - 52, top: 0,
                  child: CustomPaint(size: const Size(16, 30), painter: _RibbonPainter())),
                const Icon(Icons.star_border_rounded, color: _gold, size: 30),
              ])),
              const Text('خَتْمَة', style: TextStyle(color: _pale, fontSize: 42, fontWeight: FontWeight.bold, height: 1.15)),
              const Text('تتبع ختمتك للقرآن الكريم', style: TextStyle(color: Colors.white70, fontSize: 13)),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Container(width: 56, height: 1, color: _gold.withValues(alpha: .8)),
                const Padding(padding: EdgeInsets.symmetric(horizontal: 7), child: Icon(Icons.auto_awesome, color: _gold, size: 13)),
                Container(width: 56, height: 1, color: _gold.withValues(alpha: .8)),
              ]),
              const SizedBox(height: 14),
              Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                // Progress percent (start side, as in the design)
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('تقدم الختمة', style: TextStyle(color: Colors.white70, fontSize: 12)),
                  RichText(text: TextSpan(children: [
                    TextSpan(text: '${(pct * 100).round()}', style: const TextStyle(color: Colors.white, fontSize: 42, fontWeight: FontWeight.bold, height: 1.1)),
                    const TextSpan(text: '%', style: TextStyle(color: _gold, fontSize: 26, fontWeight: FontWeight.bold)),
                  ])),
                  Text('$doneJuz من 30 جزءًا', style: const TextStyle(color: _pale, fontSize: 13)),
                  const SizedBox(height: 6),
                  Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: _gold.withValues(alpha: .75))),
                    child: Text('متبقي ${30 - doneJuz} أجزاء', style: const TextStyle(color: _pale, fontSize: 11))),
                ])),
                // Thick gold ring, book on a rehal
                SizedBox(width: 116, height: 116, child: Stack(alignment: Alignment.center, children: [
                  CustomPaint(size: const Size(116, 116), painter: _RingPainter(pct)),
                  CustomPaint(size: const Size(58, 48), painter: _RehalPainter(_pale)),
                ])),
                const SizedBox(width: 12),
                // Stats column with divider (end side, as in the design)
                Container(
                  padding: const EdgeInsetsDirectional.only(start: 12),
                  decoration: BoxDecoration(border: BorderDirectional(start: BorderSide(color: _gold.withValues(alpha: .45)))),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _stat(Icons.local_fire_department, '$streak', 'يوم متتالي'),
                    _stat(Icons.menu_book_outlined, '$page', 'صفحة مقروءة'),
                    _stat(Icons.track_changes, '$todayPages', 'صفحات اليوم', last: true),
                  ]),
                ),
              ]),
            ]),
          )),
        ),
        // ===== Current reading card with hanging gold ribbon =====
        Padding(padding: const EdgeInsets.fromLTRB(16, 18, 16, 0), child: Stack(clipBehavior: Clip.none, children: [
          Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22),
              border: Border.all(color: _gold.withValues(alpha: .55)),
              boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 12, offset: Offset(0, 4))]),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Row(children: [Icon(Icons.menu_book_outlined, color: _ink3, size: 19), SizedBox(width: 6),
                Text('القراءة الحالية', style: TextStyle(color: _ink3, fontWeight: FontWeight.bold, fontSize: 14))]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  RichText(text: TextSpan(children: [
                    TextSpan(text: parts.first, style: const TextStyle(color: _ink3, fontSize: 25, fontWeight: FontWeight.bold)),
                    if (parts.length > 1) TextSpan(text: '  ${parts[1]}', style: const TextStyle(color: _goldDeep, fontSize: 18, fontWeight: FontWeight.bold)),
                  ])),
                  const SizedBox(height: 2),
                  Text('الجزء $juz • الصفحة $page', style: const TextStyle(color: Colors.black54, fontSize: 12)),
                ])),
                Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(color: _ink3, borderRadius: BorderRadius.circular(12), border: Border.all(color: _gold.withValues(alpha: .6))),
                  child: Text('الصفحة $page\nمن 604', textAlign: TextAlign.center, style: const TextStyle(color: _pale, fontSize: 11, fontWeight: FontWeight.bold, height: 1.5))),
              ]),
              const SizedBox(height: 14),
              // Gradient continue button, chevron circle at the end
              Material(color: Colors.transparent, child: InkWell(onTap: widget.onContinue, borderRadius: BorderRadius.circular(16),
                child: Container(height: 54,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(16),
                    gradient: const LinearGradient(colors: [Color(0xFF0E6B45), _ink3, Color(0xFF06301F)]),
                    border: Border.all(color: _gold)),
                  child: Row(children: [
                    const SizedBox(width: 14),
                    const Icon(Icons.menu_book_rounded, color: _pale, size: 22),
                    const Expanded(child: Text('متابعة القراءة', textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold))),
                    Container(width: 34, height: 34, margin: const EdgeInsetsDirectional.only(end: 10),
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: _gold)),
                      child: const Icon(Icons.chevron_left, color: _pale, size: 20)),
                  ]),
                ))),
            ]),
          ),
          Positioned(left: 26, top: -8, child: CustomPaint(size: const Size(30, 52), painter: _RibbonPainter())),
        ])),
        // ===== Juz progress =====
        Padding(padding: const EdgeInsets.fromLTRB(18, 22, 18, 10), child: Row(children: [
          const Icon(Icons.auto_awesome, color: _goldDeep, size: 16), const SizedBox(width: 6),
          const Text('تقدم الأجزاء', style: TextStyle(color: _ink, fontSize: 18, fontWeight: FontWeight.bold)),
        ])),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: GridView.count(
          crossAxisCount: 10, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 7, crossAxisSpacing: 7, childAspectRatio: .92,
          children: [for (var j = 1; j <= 30; j++) _juzTile(j, juz)],
        )),
        // ===== Daily goal + week activity, side by side =====
        Padding(padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
          child: SizedBox(height: 164, child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [const Icon(Icons.track_changes, color: _goldDeep, size: 18), const SizedBox(width: 6),
              const Text('هدف اليوم', style: TextStyle(color: _ink, fontWeight: FontWeight.bold, fontSize: 15)),
              const Spacer(),
              IconButton(onPressed: _editGoal, icon: const Icon(Icons.edit_outlined, size: 17, color: _ink3), tooltip: 'تعديل الهدف', constraints: const BoxConstraints(minWidth: 34, minHeight: 34), padding: EdgeInsets.zero)]),
            const SizedBox(height: 8),
            ClipRRect(borderRadius: BorderRadius.circular(99), child: LinearProgressIndicator(
              value: goal == 0 ? 0 : (todayPages / goal).clamp(0.0, 1.0), minHeight: 9,
              color: _ink3, backgroundColor: _gold.withValues(alpha: .28))),
            const SizedBox(height: 8),
            Row(children: [
              Text('$todayPages من $goal صفحات', style: const TextStyle(color: Colors.black54, fontSize: 12)),
              const Spacer(),
              Text('${goal == 0 ? 0 : (todayPages * 100 / goal).round()}%',
                style: const TextStyle(color: _goldDeep, fontSize: 13, fontWeight: FontWeight.bold)),
            ]),
            const Spacer(),
            Align(alignment: AlignmentDirectional.centerEnd,
              child: Icon(Icons.menu_book_outlined, color: _gold.withValues(alpha: .55), size: 34)),
          ]))),
          const SizedBox(width: 12),
          Expanded(child: _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [Icon(Icons.calendar_month_outlined, color: _goldDeep, size: 18), SizedBox(width: 6),
              Text('نشاط الأسبوع', style: TextStyle(color: _ink, fontWeight: FontWeight.bold, fontSize: 15))]),
            const SizedBox(height: 12),
            SizedBox(height: 72, child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var i = 6; i >= 0; i--) Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                Container(height: 10 + 44 * math.min(1.0, (days[_dayKey(DateTime.now().subtract(Duration(days: i)))] ?? 0) / math.max(1, goal)),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    gradient: i == 0 ? const LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [_goldDeep, _gold]) : null,
                    color: i == 0 ? null : const Color(0xFF8FB8A4),
                    borderRadius: BorderRadius.circular(4))),
                const SizedBox(height: 5),
                Text(const ['السبت','الأحد','الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة'][(DateTime.now().subtract(Duration(days: i)).weekday + 1) % 7].substring(0, 3),
                  style: TextStyle(fontSize: 8, color: i == 0 ? _goldDeep : Colors.black45, fontWeight: i == 0 ? FontWeight.bold : FontWeight.normal)),
                Container(width: 5, height: 5, margin: const EdgeInsets.only(top: 3),
                  decoration: BoxDecoration(shape: BoxShape.circle, color: i == 0 ? _goldDeep : Colors.transparent)),
              ])),
            ])),
          ]))),
        ]))),
        // ===== Hadith banner =====
        Padding(padding: const EdgeInsets.fromLTRB(16, 18, 16, 0), child: Container(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(colors: [Color(0xFF0A5233), _ink]), border: Border.all(color: _gold)),
          child: CustomPaint(painter: _ArabesquePainter(), child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(children: [
              CustomPaint(size: const Size(46, 40), painter: _RehalPainter(_gold)),
              const SizedBox(width: 10),
              const Expanded(child: Column(children: [
                Text('قال رسول الله ﷺ', style: TextStyle(color: _gold, fontSize: 11)),
                Text('«خَيْرُكُمْ مَنْ تَعَلَّمَ الْقُرْآنَ وَعَلَّمَهُ»', textAlign: TextAlign.center,
                  style: TextStyle(color: _pale, fontSize: 18, height: 1.9, fontWeight: FontWeight.bold)),
              ])),
            ]),
          )),
        )),
      ]),
    );
  }
  Widget _roundBtn(IconData icon, String tip, VoidCallback onTap) => Container(
    width: 42, height: 42,
    decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .07),
      border: Border.all(color: _gold.withValues(alpha: .65))),
    child: IconButton(onPressed: onTap, icon: Icon(icon, color: _pale, size: 20), tooltip: tip, padding: EdgeInsets.zero));
  Widget _stat(IconData icon, String value, String label, {bool last = false}) => Padding(
    padding: EdgeInsets.only(bottom: last ? 0 : 12),
    child: Row(children: [Icon(icon, color: _gold, size: 20), const SizedBox(width: 8),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(value, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold, height: 1.1)),
        Text(label, style: const TextStyle(color: Colors.white60, fontSize: 10)),
      ])]));
  Widget _juzTile(int j, int current) {
    final done = j < current, now = j == current;
    return Container(
      decoration: BoxDecoration(
        gradient: done ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF0E6B45), _ink3])
          : now ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFE8CD8A), _goldDeep]) : null,
        color: done || now ? null : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: now ? const Color(0xFF8A6A2F) : _gold.withValues(alpha: .5)),
        boxShadow: now ? [BoxShadow(color: _gold.withValues(alpha: .55), blurRadius: 8)] : null),
      child: Stack(alignment: Alignment.center, children: [
        Text('$j', style: TextStyle(color: done ? Colors.white : _ink, fontWeight: FontWeight.bold, fontSize: 14)),
        if (done) const Positioned(top: 2, left: 3, child: Icon(Icons.check, size: 10, color: _gold)),
        if (now) const Positioned(bottom: 2, child: Icon(Icons.bookmark, size: 11, color: _ink2)),
      ]),
    );
  }
  Widget _card(Widget child) => Container(padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18),
      border: Border.all(color: _gold.withValues(alpha: .45)),
      boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, 3))]),
    child: child);
}

/// Double gold mihrab arch with arabesque corners and faint diamonds,
/// as in the approved design header.
class _MihrabPainter extends CustomPainter {
  Path _arch(Size s, double inset) {
    final w = s.width, h = s.height;
    final left = inset, right = w - inset, top = 34 + inset, bottom = h - 6;
    final p = Path()..moveTo(left, bottom)..lineTo(left, top + 90);
    p.cubicTo(left, top + 34, w * .30, top + 16, w / 2, top);
    p.cubicTo(w * .70, top + 16, right, top + 34, right, top + 90);
    p.lineTo(right, bottom);
    return p;
  }
  @override void paint(Canvas c, Size s) {
    final outer = Paint()..style = PaintingStyle.stroke..strokeWidth = 2
      ..color = _gold.withValues(alpha: .9);
    final inner = Paint()..style = PaintingStyle.stroke..strokeWidth = 1
      ..color = _gold.withValues(alpha: .45);
    c.drawPath(_arch(s, 10), outer);
    c.drawPath(_arch(s, 17), inner);
    // Arabesque corner arcs
    final arc = Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2
      ..color = _gold.withValues(alpha: .5);
    for (final cx in [26.0, s.width - 26]) {
      for (var r = 12.0; r <= 36; r += 12) {
        c.drawArc(Rect.fromCircle(center: Offset(cx, s.height - 26), radius: r), 0, math.pi * 2, false, arc);
      }
    }
    // Faint diamond lattice
    final dia = Paint()..style = PaintingStyle.stroke..strokeWidth = .8
      ..color = Colors.white.withValues(alpha: .05);
    for (var x = 24.0; x < s.width; x += 44) {
      for (var y = 60.0; y < s.height - 10; y += 44) {
        final p = Path()..moveTo(x, y - 13)..lineTo(x + 13, y)..lineTo(x, y + 13)..lineTo(x - 13, y)..close();
        c.drawPath(p, dia);
      }
    }
  }
  @override bool shouldRepaint(covariant CustomPainter old) => false;
}

/// Thick gold progress ring with end dot, as in the approved design.
class _RingPainter extends CustomPainter {
  final double pct;
  const _RingPainter(this.pct);
  @override void paint(Canvas c, Size s) {
    final rect = Rect.fromCircle(center: Offset(s.width / 2, s.height / 2), radius: s.width / 2 - 8);
    final track = Paint()..style = PaintingStyle.stroke..strokeWidth = 11..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: .13);
    c.drawArc(rect, 0, math.pi * 2, false, track);
    final sweep = math.pi * 2 * pct.clamp(0.0, 1.0);
    final arc = Paint()..style = PaintingStyle.stroke..strokeWidth = 11..strokeCap = StrokeCap.round
      ..shader = const LinearGradient(colors: [_goldDeep, Color(0xFFF0DDAA), _gold]).createShader(rect);
    c.drawArc(rect, -math.pi / 2, sweep, false, arc);
    final a = -math.pi / 2 + sweep;
    final dot = Offset(rect.center.dx + rect.width / 2 * math.cos(a), rect.center.dy + rect.height / 2 * math.sin(a));
    c.drawCircle(dot, 6, Paint()..color = _gold);
    c.drawCircle(dot, 6, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = _ink2);
  }
  @override bool shouldRepaint(covariant _RingPainter old) => old.pct != pct;
}

/// Open book on a rehal (Quran stand), gold line art.
class _RehalPainter extends CustomPainter {
  final Color color;
  const _RehalPainter(this.color);
  @override void paint(Canvas c, Size s) {
    final p = Paint()..style = PaintingStyle.stroke..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round..color = color;
    final cx = s.width / 2;
    // Open book pages
    final book = Path()
      ..moveTo(cx, s.height * .30)
      ..cubicTo(cx - s.width * .18, s.height * .12, cx - s.width * .38, s.height * .10, s.width * .06, s.height * .16)
      ..lineTo(s.width * .06, s.height * .52)
      ..cubicTo(cx - s.width * .38, s.height * .46, cx - s.width * .18, s.height * .48, cx, s.height * .64)
      ..cubicTo(cx + s.width * .18, s.height * .48, cx + s.width * .38, s.height * .46, s.width * .94, s.height * .52)
      ..lineTo(s.width * .94, s.height * .16)
      ..cubicTo(cx + s.width * .38, s.height * .10, cx + s.width * .18, s.height * .12, cx, s.height * .30);
    c.drawPath(book, p);
    c.drawLine(Offset(cx, s.height * .30), Offset(cx, s.height * .64), p);
    // Rehal crossed legs
    c.drawLine(Offset(s.width * .16, s.height * .58), Offset(s.width * .84, s.height * .96), p);
    c.drawLine(Offset(s.width * .84, s.height * .58), Offset(s.width * .16, s.height * .96), p);
  }
  @override bool shouldRepaint(covariant _RehalPainter old) => old.color != color;
}

/// Gold bookmark ribbon with a V notch.
class _RibbonPainter extends CustomPainter {
  @override void paint(Canvas c, Size s) {
    final p = Path()..moveTo(0, 0)..lineTo(s.width, 0)..lineTo(s.width, s.height)
      ..lineTo(s.width / 2, s.height - s.width * .42)..lineTo(0, s.height)..close();
    c.drawPath(p, Paint()..shader = const LinearGradient(
      begin: Alignment.topCenter, end: Alignment.bottomCenter,
      colors: [Color(0xFFE8CD8A), _goldDeep]).createShader(Offset.zero & s));
  }
  @override bool shouldRepaint(covariant CustomPainter old) => false;
}

/// Faint arabesque arcs on the hadith banner's end side.
class _ArabesquePainter extends CustomPainter {
  @override void paint(Canvas c, Size s) {
    final arc = Paint()..style = PaintingStyle.stroke..strokeWidth = 1.1
      ..color = _gold.withValues(alpha: .35);
    for (var r = 14.0; r <= 70; r += 14) {
      c.drawArc(Rect.fromCircle(center: Offset(s.width - 8, s.height / 2), radius: r), 0, math.pi * 2, false, arc);
      c.drawArc(Rect.fromCircle(center: Offset(8, s.height / 2), radius: r), 0, math.pi * 2, false, arc);
    }
  }
  @override bool shouldRepaint(covariant CustomPainter old) => false;
}
