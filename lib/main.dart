import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:qcf_quran/qcf_quran.dart';
import 'package:adhan_dart/adhan_dart.dart' as adhan;
import 'package:geolocator/geolocator.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ZadElakheraApp());
  // Do not block the first frame on notification setup: some Android devices
  // can delay the plugin handshake and leave the native splash screen visible.
  unawaited(PrayerAlerts.init().catchError((Object error, StackTrace stack) {
    debugPrint('Prayer notification initialization failed: $error');
    debugPrintStack(stackTrace: stack);
  }));
}

const navy = Color(0xFF081426);
const navy2 = Color(0xFF173251);
const gold = Color(0xFFD2B06B);
const paleGold = Color(0xFFF0DDAE);
const ivory = Color(0xFFF8F4EA);
const ink = Color(0xFF17243A);
const quranApi = 'https://api.alquran.cloud/v1';

class ZadElakheraApp extends StatelessWidget {
  const ZadElakheraApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'زاد الآخرة',
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: ivory,
      colorScheme: ColorScheme.fromSeed(seedColor: gold, primary: navy, secondary: gold, surface: ivory),
      appBarTheme: const AppBarTheme(backgroundColor: navy, foregroundColor: Colors.white, elevation: 0),
    ),
    builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child ?? const SizedBox()),
    home: const HomeScreen(),
  );
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override State<HomeScreen> createState() => _HomeScreenState();
}
class _HomeScreenState extends State<HomeScreen> {
  int tab = 0;
  final Set<int> visited = {0};
  final AudioPlayer player = AudioPlayer();
  @override void dispose() { player.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) {
    final pages = [
      visited.contains(0) ? HomePanel(onOpen: (v) => setState(() { tab = v; visited.add(v); })) : const SizedBox.shrink(),
      visited.contains(1) ? const QuranIndexScreen() : const SizedBox.shrink(),
      visited.contains(2) ? AudioLibraryScreen(player: player) : const SizedBox.shrink(),
      visited.contains(3) ? const PrayerScreen() : const SizedBox.shrink(),
      visited.contains(4) ? const MoreScreen() : const SizedBox.shrink(),
    ];
    return Scaffold(
      body: IndexedStack(index: tab, children: pages),
      bottomNavigationBar: NavigationBar(
        backgroundColor: Colors.white,
        indicatorColor: gold.withValues(alpha: .2),
        selectedIndex: tab,
        onDestinationSelected: (v) => setState(() { tab = v; visited.add(v); }),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'الرئيسية'),
          NavigationDestination(icon: Icon(Icons.menu_book_outlined), selectedIcon: Icon(Icons.menu_book), label: 'المصحف'),
          NavigationDestination(icon: Icon(Icons.headphones_outlined), selectedIcon: Icon(Icons.headphones), label: 'الصوتيات'),
          NavigationDestination(icon: Icon(Icons.mosque_outlined), selectedIcon: Icon(Icons.mosque), label: 'الصلاة'),
          NavigationDestination(icon: Icon(Icons.grid_view_rounded), label: 'المزيد'),
        ],
      ),
    );
  }
}

String _arabicSurahName(int number) {
  const names = <String>[
    'الفاتحة','البقرة','آل عمران','النساء','المائدة','الأنعام','الأعراف','الأنفال','التوبة','يونس',
    'هود','يوسف','الرعد','إبراهيم','الحجر','النحل','الإسراء','الكهف','مريم','طه',
    'الأنبياء','الحج','المؤمنون','النور','الفرقان','الشعراء','النمل','القصص','العنكبوت','الروم',
    'لقمان','السجدة','الأحزاب','سبأ','فاطر','يس','الصافات','ص','الزمر','غافر',
    'فصلت','الشورى','الزخرف','الدخان','الجاثية','الأحقاف','محمد','الفتح','الحجرات','ق',
    'الذاريات','الطور','النجم','القمر','الرحمن','الواقعة','الحديد','المجادلة','الحشر','الممتحنة',
    'الصف','الجمعة','المنافقون','التغابن','الطلاق','التحريم','الملك','القلم','الحاقة','المعارج',
    'نوح','الجن','المزمل','المدثر','القيامة','الإنسان','المرسلات','النبأ','النازعات','عبس',
    'التكوير','الانفطار','المطففين','الانشقاق','البروج','الطارق','الأعلى','الغاشية','الفجر','البلد',
    'الشمس','الليل','الضحى','الشرح','التين','العلق','القدر','البينة','الزلزلة','العاديات',
    'القارعة','التكاثر','العصر','الهمزة','الفيل','قريش','الماعون','الكوثر','الكافرون','النصر',
    'المسد','الإخلاص','الفلق','الناس'
  ];
  return number >= 1 && number <= names.length ? names[number - 1] : 'الفاتحة';
}

class HomePanel extends StatefulWidget {
  final ValueChanged<int> onOpen;
  const HomePanel({super.key, required this.onOpen});
  @override State<HomePanel> createState() => _HomePanelState();
}
class _HomePanelState extends State<HomePanel> {
  int lastSurah = 1;
  @override void initState() { super.initState(); _loadLast(); }
  Future<void> _loadLast() async {
    final p = await SharedPreferences.getInstance();
    if (mounted) setState(() => lastSurah = p.getInt('last_read_surah') ?? 1);
  }
  @override Widget build(BuildContext context) => CustomScrollView(slivers: [
    SliverToBoxAdapter(child: Container(
      padding: const EdgeInsets.fromLTRB(22, 27, 22, 29),
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [Color(0xFF274766), navy, Color(0xFF050C17)], begin: Alignment.topRight, end: Alignment.bottomLeft),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(34)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 53, height: 53, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: gold), color: Colors.white.withValues(alpha: .06)), child: const Icon(Icons.mosque_rounded, color: gold, size: 30)),
          const SizedBox(width: 13),
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('زَادُ الآخِرَة', style: TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w800)),
            Text('نورٌ لقلبك… وأثرٌ يبقى', style: TextStyle(color: paleGold, fontSize: 12)),
          ])),
          const Icon(Icons.wb_twilight_rounded, color: paleGold, size: 27),
        ]),
        const SizedBox(height: 27),
        const Center(child: Text('﴿ وَمَا تُقَدِّمُوا لِأَنْفُسِكُم مِّنْ خَيْرٍ تَجِدُوهُ عِندَ اللَّهِ ﴾', textAlign: TextAlign.center, style: TextStyle(color: paleGold, fontSize: 17, height: 2, fontWeight: FontWeight.w600))),
        const Center(child: Text('البقرة • ١١٠', style: TextStyle(color: Colors.white60, fontSize: 11))),
        const SizedBox(height: 22),
        InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SurahReadingScreen(surahNumber: lastSurah, surahName: _arabicSurahName(lastSurah)))),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .09), borderRadius: BorderRadius.circular(20), border: Border.all(color: gold.withValues(alpha: .6))),
            child: Row(children: [
              const Icon(Icons.auto_stories_rounded, color: gold, size: 34),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('أكمل وِردك', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
                Text('تابع من سورة ${_arabicSurahName(lastSurah)}', style: const TextStyle(color: Colors.white70, fontSize: 11)),
              ])),
              Text('سورة $lastSurah', style: const TextStyle(color: paleGold, fontWeight: FontWeight.bold)),
              const Icon(Icons.chevron_left, color: paleGold),
            ]),
          ),
        ),
      ]),
    )),
    SliverToBoxAdapter(child: Container(
      margin: const EdgeInsets.fromLTRB(18, 17, 18, 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: gold.withValues(alpha: .55)), boxShadow: [BoxShadow(color: navy.withValues(alpha: .04), blurRadius: 14, offset: const Offset(0, 5))]),
      child: Row(children: [
        const Icon(Icons.favorite_rounded, color: gold, size: 28),
        const SizedBox(width: 12),
        const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('صدقة جارية على روح', style: TextStyle(color: Colors.black54, fontSize: 11)),
          Text('الحاج عبدالحميد إبراهيم الغايش', style: TextStyle(color: navy, fontWeight: FontWeight.bold, fontSize: 15)),
          Text('رحمه الله رحمةً واسعة وأسكنه فسيح جناته', style: TextStyle(color: Colors.black45, fontSize: 10)),
        ])),
      ]),
    )),
    const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.fromLTRB(20, 12, 20, 13), child: Text('تصفّح أبواب الخير', style: TextStyle(color: navy, fontSize: 19, fontWeight: FontWeight.w800)))),
    SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 17), sliver: SliverGrid.count(
      crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 1.48,
      children: [
        _HomeTile(icon: Icons.menu_book_rounded, title: 'المصحف الشريف', subtitle: '٦٠٤ صفحة • ١١٤ سورة', onTap: () => widget.onOpen(1)),
        _HomeTile(icon: Icons.graphic_eq_rounded, title: 'روائع التلاوات', subtitle: 'أصوات كبار القراء', onTap: () => widget.onOpen(2)),
        _HomeTile(icon: Icons.radio_rounded, title: 'إذاعة القرآن', subtitle: 'بث مباشر من القاهرة', onTap: () => widget.onOpen(2)),
        _HomeTile(icon: Icons.access_time_filled_rounded, title: 'مواقيت الصلاة', subtitle: 'حسب موقعك الحالي', onTap: () => widget.onOpen(3)),
        _HomeTile(icon: Icons.auto_awesome_rounded, title: 'الأذكار والدعاء', subtitle: 'زاد يومك من الذكر', onTap: () => widget.onOpen(4)),
        _HomeTile(icon: Icons.spa_rounded, title: 'السبحة الإلكترونية', subtitle: 'رفيق الذكر اليومي', onTap: () => widget.onOpen(4)),
      ],
    )),
    const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(22), child: Center(child: Text('اللهم اجعل هذا العمل نورًا وأجرًا لا ينقطع', style: TextStyle(color: Color(0xFF8B754B), fontSize: 12))))),
  ]);
}

class _HomeTile extends StatelessWidget {
  final IconData icon; final String title, subtitle; final VoidCallback onTap;
  const _HomeTile({required this.icon, required this.title, required this.subtitle, required this.onTap});
  @override Widget build(BuildContext context) => Material(
    color: Colors.white, borderRadius: BorderRadius.circular(19),
    child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(19), child: Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(19), border: Border.all(color: const Color(0xFFE9E0CF))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Container(width: 40, height: 40, decoration: BoxDecoration(color: gold.withValues(alpha: .15), borderRadius: BorderRadius.circular(13)), child: Icon(icon, color: const Color(0xFF98763D), size: 23)),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(color: navy, fontSize: 14, fontWeight: FontWeight.w800)),
          const SizedBox(height: 2), Text(subtitle, style: const TextStyle(color: Colors.black45, fontSize: 10)),
        ]),
      ]),
    )),
  );
}

Future<Map<String, dynamic>> _getJson(String url) async {
  final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
  if (r.statusCode != 200) throw Exception('تعذر الاتصال بمصدر البيانات');
  return jsonDecode(r.body) as Map<String, dynamic>;
}

class QuranIndexScreen extends StatefulWidget {
  const QuranIndexScreen({super.key});
  @override State<QuranIndexScreen> createState() => _QuranIndexScreenState();
}
class _QuranIndexScreenState extends State<QuranIndexScreen> {
  late Future<List<dynamic>> future = _load();
  String query = '';
  Future<List<dynamic>> _load() async => (await _getJson('$quranApi/surah'))['data'] as List<dynamic>;
  @override Widget build(BuildContext context) => Column(children: [
    _sectionHeader('المصحف الشريف', 'فهرس السور • صفحات المصحف • متابعة القراءة'),
    Padding(padding: const EdgeInsets.fromLTRB(16, 13, 16, 8), child: TextField(
      onChanged: (v) => setState(() => query = v.trim()),
      decoration: InputDecoration(
        hintText: 'ابحث باسم السورة أو رقمها',
        prefixIcon: const Icon(Icons.search_rounded, color: gold),
        filled: true, fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide(color: gold.withValues(alpha: .35))),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide(color: gold.withValues(alpha: .35))),
      ),
    )),
    Expanded(child: FutureBuilder<List<dynamic>>(future: future, builder: (c, s) {
      if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator(color: gold));
      if (s.hasError) return _retryState('تعذر تحميل فهرس السور', () => setState(() => future = _load()));
      final filtered = s.data!.where((e) {
        final m = e as Map<String, dynamic>;
        return query.isEmpty || m['name'].toString().contains(query) || m['number'].toString() == query || m['englishName'].toString().toLowerCase().contains(query.toLowerCase());
      }).toList();
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(15, 5, 15, 18),        itemCount: filtered.length,
        separatorBuilder: (_, __) => const Divider(height: 1, indent: 65, color: Color(0xFFEAE2D3)),
        itemBuilder: (c, i) {
          final m = filtered[i] as Map<String, dynamic>;
          final number = m['number'] as int;
          return ListTile(
            leading: _surahMedallion(number),
            title: Text(m['name'].toString(), style: const TextStyle(color: navy, fontWeight: FontWeight.w800, fontSize: 17)),
            subtitle: Text(m['englishName'].toString() + ' • ' + m['numberOfAyahs'].toString() + ' آية • ' + (m['revelationType'] == 'Meccan' ? 'مكية' : 'مدنية'), style: const TextStyle(color: Colors.black45, fontSize: 10)),
            trailing: const Icon(Icons.chevron_left, color: gold),
            onTap: () async {
              if (context.mounted) {
                Navigator.push(context, MaterialPageRoute(
                  builder: (_) => SurahReadingScreen(surahNumber: number, surahName: m['name'].toString()),
                ));
              }
            },
          );
        },
      );
    })),
  ]);
}

Widget _surahMedallion(int n) => Container(
  width: 43, height: 43, alignment: Alignment.center,
  decoration: BoxDecoration(shape: BoxShape.circle, color: navy, border: Border.all(color: gold, width: 1.2), boxShadow: [BoxShadow(color: gold.withValues(alpha: .12), blurRadius: 8)]),
  child: Text(n.toString().padLeft(3, '0'), style: const TextStyle(color: paleGold, fontSize: 11, fontWeight: FontWeight.bold)),
);

class SurahReadingScreen extends StatefulWidget {
  final int surahNumber;
  final String surahName;
  const SurahReadingScreen({super.key, required this.surahNumber, required this.surahName});
  @override State<SurahReadingScreen> createState() => _SurahReadingScreenState();
}

class _SurahReadingScreenState extends State<SurahReadingScreen> {
  late final int startPage = getPageNumber(widget.surahNumber, 1);
  late final PageController pageController = PageController(initialPage: startPage - 1);
  int currentPage = 1;

  @override
  void initState() {
    super.initState();
    currentPage = startPage;
    SharedPreferences.getInstance().then((prefs) {
      prefs.setInt('last_read_surah', widget.surahNumber);
    });
  }

  @override
  void dispose() {
    pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cleanName = widget.surahName.replaceFirst(RegExp(r'^سورة\\s*'), '');
    final theme = QcfThemeData(
      verseTextColor: const Color(0xFF30291F),
      verseNumberColor: const Color(0xFF987743),
      basmalaColor: const Color(0xFF30291F),
      headerTextColor: const Color(0xFF30291F),
      pageBackgroundColor: const Color(0xFFF7F1E3),
      headerBackgroundColor: const Color(0xFFF0E6D3),
      horizontalPadding: 10,
      verticalPadding: 10,
      verseHeight: 2.05,
      verseNumberHeight: 1.25,
      wordSpacing: 0.1,
      showHeader: true,
      showBasmala: true,
    );

    return Scaffold(
      backgroundColor: const Color(0xFFF7F1E3),
      appBar: AppBar(
        backgroundColor: navy,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('سورة $cleanName', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: paleGold)),
            Text('المصحف الشريف • صفحة $currentPage من 604', style: const TextStyle(fontSize: 10, color: Colors.white70)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'بداية السورة',
            onPressed: () {
              pageController.animateToPage(
                startPage - 1,
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutCubic,
              );
            },
            icon: const Icon(Icons.vertical_align_top_rounded, color: Color(0xFF987743)),
          ),
        ],
      ),
      body: Container(
        margin: const EdgeInsets.fromLTRB(8, 10, 8, 12),
        decoration: BoxDecoration(
          color: const Color(0xFFF7F1E3),
          border: Border.all(color: const Color(0xFF987743), width: 1.1),
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(color: const Color(0xFF987743).withValues(alpha: .10), blurRadius: 12),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: PageviewQuran(
            key: ValueKey('mushaf-page-$startPage'),
            initialPageNumber: startPage,
            controller: pageController,
            theme: theme,
            physics: const PageScrollPhysics(),
            onPageChanged: (page) {
              if (mounted) setState(() => currentPage = page);
            },
          ),
        ),
      ),
    );
  }
}
class AudioLibraryScreen extends StatefulWidget {
  final AudioPlayer player;
  const AudioLibraryScreen({super.key, required this.player});
  @override State<AudioLibraryScreen> createState() => _AudioLibraryScreenState();
}
class _AudioLibraryScreenState extends State<AudioLibraryScreen> with SingleTickerProviderStateMixin {
  late TabController tabs;
  late Future<List<dynamic>> reciters = _loadReciters();
  late Future<List<dynamic>> radios = _loadRadios();
  String? selectedName;
  bool loading = false;
  static const curated = <String, List<String>>{
    'رواد التلاوة والمدرسة المصرية': ['عبدالباسط عبدالصمد', 'محمد صديق المنشاوي', 'محمود خليل الحصري', 'مصطفى إسماعيل', 'محمود علي البنا', 'محمد الليثي'],
    'عمالقة التلاوة والحفلات': ['محمد رفعت', 'كامل يوسف البهتيمي', 'راغب مصطفى غلوش', 'الشحات محمد أنور', 'شعبان الصياد', 'سيد متولي'],
    'أصوات قرآنية معاصرة': ['مشاري راشد العفاسي', 'ماهر المعيقلي', 'ياسر الدوسري', 'محمد أيوب', 'سعد الغامدي', 'عبدالرحمن السديس'],
  };
  @override void initState() { super.initState(); tabs = TabController(length: 4, vsync: this); }
  @override void dispose() { tabs.dispose(); super.dispose(); }
  Future<List<dynamic>> _loadReciters() async => (await _getJson('https://www.mp3quran.net/api/v3/reciters?language=ar'))['reciters'] as List<dynamic>;
  Future<List<dynamic>> _loadRadios() async => (await _getJson('https://www.mp3quran.net/api/v3/radios?language=ar'))['radios'] as List<dynamic>;
  Map<String, dynamic>? _findReciter(List<dynamic> list, String wanted) {
    for (final item in list) {
      final m = item as Map<String, dynamic>;
      final n = (m['name'] ?? '').toString();
      if (n == wanted || n.contains(wanted) || wanted.contains(n)) return m;
    }
    return null;
  }
  Map<String, dynamic>? _chooseMoshaf(Map<String, dynamic> r) {
    final list = (r['moshaf'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    if (list.isEmpty) return null;
    final preferred = list.where((m) {
      final n = (m['name'] ?? '').toString().toLowerCase();
      return n.contains('مرتل') || n.contains('mujawwad') || n.contains('مجود');
    }).toList();
    return preferred.isNotEmpty ? preferred.first : list.first;
  }
  Future<void> _play(String name, String url) async {
    setState(() => loading = true);
    try {
      await widget.player.setUrl(url);
      unawaited(widget.player.play());
      if (mounted) setState(() => selectedName = name);
    } catch (_) {
      if (mounted) _toast(context, 'تعذر فتح البث من هذا المصدر. جرّب مرة أخرى أو تحقق من الإنترنت.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }
  Future<void> _playCairoRadio() async {
    setState(() => loading = true);
    try {
      await widget.player.setUrl('https://service.webvideocore.net/CL1olYogIrDWvwqiIKK7eCxOS4PStqG9DuEjAr2ZjZQtvS3d4y9r0cvRhvS17SGN/a_7a4vuubc6mo8.m3u8');
      if (mounted) setState(() => selectedName = 'إذاعة القرآن الكريم من القاهرة');
      unawaited(widget.player.play());
    } catch (_) {
      try {
        await widget.player.setUrl('https://stream.zeno.fm/tv0x28xvyc9uv');
        if (mounted) setState(() => selectedName = 'إذاعة القرآن الكريم من القاهرة');
        unawaited(widget.player.play());
      } catch (_) {
        if (mounted) _toast(context, 'تعذر الاتصال بإذاعة القرآن الكريم. جرّب شبكة أخرى لاحقًا.');
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }
  @override Widget build(BuildContext context) => Column(children: [
    _sectionHeader('المكتبة الصوتية', 'تلاوات مختارة • إذاعات • أصوات خالدة'),
    Container(color: navy, child: TabBar(controller: tabs, indicatorColor: gold, labelColor: paleGold, unselectedLabelColor: Colors.white70, tabs: const [Tab(text: 'القراء'), Tab(text: 'الإذاعات'), Tab(text: 'التراث'), Tab(text: 'المشغّل')])),
    Expanded(child: TabBarView(controller: tabs, children: [
      FutureBuilder<List<dynamic>>(future: reciters, builder: (c, s) {
        if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator(color: gold));
        if (s.hasError) return _retryState('تعذر تحميل قائمة القراء', () => setState(() => reciters = _loadReciters()));
        return ListView(padding: const EdgeInsets.all(14), children: [
          for (final group in curated.entries) ...[
            Padding(padding: const EdgeInsets.fromLTRB(4, 10, 4, 9), child: Row(children: [const Icon(Icons.auto_awesome, color: gold, size: 18), const SizedBox(width: 8), Text(group.key, style: const TextStyle(color: navy, fontSize: 16, fontWeight: FontWeight.w800))])),
            for (final name in group.value)
              Builder(builder: (ctx) {
                final r = _findReciter(s.data!, name);
                final m = r == null ? null : _chooseMoshaf(r);
                final server = (m?['server'] ?? '').toString();
                return _audioTile(name, m?['name']?.toString() ?? 'تلاوة قرآنية', Icons.person_rounded, selectedName == name, server.isEmpty ? null : () => Navigator.push(context, MaterialPageRoute(builder: (_) => ReciterSurahsScreen(player: widget.player, reciterName: name, server: server))));
              }),
          ],
        ]);
      }),      FutureBuilder<List<dynamic>>(future: radios, builder: (c, s) {
        if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator(color: gold));
        if (s.hasError) return _retryState('تعذر تحميل الإذاعات', () => setState(() => radios = _loadRadios()));
        final all = s.data!;
        final cairo = all.where((e) => (e as Map<String, dynamic>)['name'].toString().contains('القاهرة')).toList();
        final others = all.where((e) => !(e as Map<String, dynamic>)['name'].toString().contains('القاهرة')).toList();
        return ListView(padding: const EdgeInsets.all(14), children: [
          Container(padding: const EdgeInsets.all(17), decoration: BoxDecoration(gradient: const LinearGradient(colors: [navy2, navy]), borderRadius: BorderRadius.circular(18), border: Border.all(color: gold.withValues(alpha: .6))), child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.radio, color: gold, size: 30), SizedBox(height: 10),
            Text('إذاعة القرآن الكريم من القاهرة', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
            Text('بث مباشر من مصدر الإذاعة المتاح', style: TextStyle(color: paleGold, fontSize: 11)),
          ])),
          const SizedBox(height: 12),
          _audioTile('إذاعة القرآن الكريم من القاهرة', 'بث مباشر • يعمل عبر الإنترنت', Icons.radio_rounded, selectedName == 'إذاعة القرآن الكريم من القاهرة', () => _playCairoRadio()),
          const SizedBox(height: 8),
          const Text('إذا تعذر الاتصال بالمصدر، جرّب إعادة التشغيل أو شبكة إنترنت أخرى.', style: TextStyle(color: Colors.black45, fontSize: 10)),
          const SizedBox(height: 12),
          for (final item in [...cairo, ...others].take(35))
            Builder(builder: (ctx) {
              final m = item as Map<String, dynamic>;
              final n = (m['name'] ?? 'إذاعة').toString();
              final u = (m['url'] ?? '').toString();
              return _audioTile(n, 'بث مباشر', Icons.radio_rounded, selectedName == n, u.isEmpty ? null : () => _play(n, u));
            }),
        ]);
      }),
      HeritageTab(player: widget.player),
      _NowPlaying(player: widget.player, name: selectedName ?? 'لم يتم اختيار تلاوة بعد', loading: loading),
    ])),
    if (selectedName != null) _MiniAudioBar(player: widget.player, name: selectedName!, onTap: () => tabs.animateTo(2)),
  ]);
}

class ReciterSurahsScreen extends StatefulWidget {
  final AudioPlayer player;
  final String reciterName;
  final String server;
  const ReciterSurahsScreen({super.key, required this.player, required this.reciterName, required this.server});
  @override State<ReciterSurahsScreen> createState() => _ReciterSurahsScreenState();
}
class _ReciterSurahsScreenState extends State<ReciterSurahsScreen> {
  late Future<List<dynamic>> surahs = _load();
  String? current;
  bool loading = false;
  Future<List<dynamic>> _load() async => (await _getJson('$quranApi/surah'))['data'] as List<dynamic>;
  Future<void> _play(Map<String,dynamic> surah) async {
    final n = surah['number'] as int;
    final url = widget.server + n.toString().padLeft(3,'0') + '.mp3';
    setState(() { current = surah['name'].toString(); loading = true; });
    try { await widget.player.setUrl(url); widget.player.play(); }
    catch (_) { if (mounted) _toast(context,'تعذر تشغيل هذه السورة من المصدر الحالي.'); }
    finally { if (mounted) setState(() => loading = false); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.reciterName)),
    body: Column(children: [
      Container(width: double.infinity, padding: const EdgeInsets.all(17), decoration: const BoxDecoration(gradient: LinearGradient(colors:[navy2,navy])),
        child: Row(children:[const Icon(Icons.headphones_rounded,color:gold,size:32),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(widget.reciterName,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.bold,fontSize:17)),const Text('اختر أي سورة من سور القرآن الكريم',style:TextStyle(color:paleGold,fontSize:11))]))])),
      Expanded(child:FutureBuilder<List<dynamic>>(future:surahs,builder:(c,s){
        if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator(color:gold));
        if(s.hasError)return _retryState('تعذر تحميل السور',()=>setState(()=>surahs=_load()));
        return ListView.separated(
          itemCount:s.data!.length,
          padding:const EdgeInsets.symmetric(vertical:8,horizontal:12),
          separatorBuilder:(_,__)=>const Divider(height:1,indent:60),
          itemBuilder:(c,i){
            final m=s.data![i] as Map<String,dynamic>;
            final active=current==m['name'];
            return ListTile(
              leading:_surahMedallion(m['number'] as int),
              title:Text(m['name'].toString(),style:TextStyle(color:active?const Color(0xFF98763D):navy,fontWeight:FontWeight.bold)),
              subtitle:Text(m['numberOfAyahs'].toString()+' آية'),
              trailing:loading&&active?const SizedBox(width:22,height:22,child:CircularProgressIndicator(strokeWidth:2,color:gold)):Icon(active?Icons.graphic_eq:Icons.play_circle_outline,color:gold,size:27),
              onTap:()=>_play(m),
            );
          },
        );
      })),
      if(current!=null)Container(color:navy,padding:const EdgeInsets.symmetric(horizontal:15,vertical:7),child:Row(children:[
        const Icon(Icons.equalizer,color:gold),const SizedBox(width:8),Expanded(child:Text(widget.reciterName+' • '+current!,style:const TextStyle(color:Colors.white),maxLines:1,overflow:TextOverflow.ellipsis)),
        StreamBuilder<PlayerState>(stream:widget.player.playerStateStream,builder:(c,s){final p=s.data?.playing??false;return IconButton(onPressed:()=>p?widget.player.pause():widget.player.play(),icon:Icon(p?Icons.pause:Icons.play_arrow,color:gold));})
      ]))
    ]),
  );
}

class _ArchiveCollection {
  final String name;
  final String description;
  final String identifier;
  const _ArchiveCollection(this.name, this.description, this.identifier);
}
const _archiveCollections = <_ArchiveCollection>[
  _ArchiveCollection('محمد صديق المنشاوي', 'حفلات مجودة وتسجيلات خارجية نادرة', 'Tasjilat-Mojawada_Kharijia_Mohamed-siddiq-al-minshawi_uP_bY_mUSLEm'),
  _ArchiveCollection('عبدالباسط عبدالصمد', 'تسجيلات خارجية نادرة', 'Tasjilat-Mojawada_Kharijia_Abdel_Baset_Abd-Samad_uP_bY_mUSLEm'),
  _ArchiveCollection('محمد الليثي', 'حفلات وتسجيلات خارجية مجودة', 'Tasjilat-mojawada_kharijia_mohammadAl-laythi_up_by_muslem'),
  _ArchiveCollection('محمود علي البنا', 'حفلات مجودة وتسجيلات خارجية', 'Tasjilat-Mojawada_Kharijia_Mahmud_Ali_Al_Banna_uP_bY_mUSLEm'),
  _ArchiveCollection('شعبان الصياد', 'حفلات وتسجيلات خارجية نادرة', 'Tasjilat-Mojawada_Kharijia_Chaaben_Sayad_uP_bY_mUSLEm'),
  _ArchiveCollection('سيد متولي', 'حفلات خارجية مجودة', 'Tasjilat-Mojawada_Kharijia_Saiid_Metwali_uP_bY_mUSLEm'),
  _ArchiveCollection('أحمد نعينع', 'حفلات مجودة وتسجيلات خارجية', 'Tasjilat-Mojawada_Kharijia_Ahmad_Nuina_uP_bY_mUSLEm'),
  _ArchiveCollection('الشحات محمد أنور', 'حفلات وتسجيلات خارجية نادرة', 'Tasjilat-Mojawada_Kharijia_Al-Chahhat-Mohamed-Anouar_uP_bY_mUSLEm'),
  _ArchiveCollection('راغب مصطفى غلوش', 'حفلات خارجية وتلاوات مجودة', 'Tasjilat-Mojawada_Kharijia_Ragheb-Mostafa-Ghalwash_uP_bY_mUSLEm'),
  _ArchiveCollection('مصطفى إسماعيل', 'حفلات خارجية وتسجيلات نادرة', 'Tasjilat-Mojawada_Kharijia_Mustapha_Ismail_uP_bY_mUSLEm'),
  _ArchiveCollection('أبو العينين شعيشع', 'تلاوات وحفلات إذاعية من رواد المدرسة المصرية', 'Abou_Il_Ainin_Chichaa_uP_bY_mUSLEm'),
  _ArchiveCollection('إبراهيم الشعشاعي', 'تلاوات تراثية وحفلات خارجية', 'Ibrahim-Alsheshai_uP_bY_mUSLEm'),
  _ArchiveCollection('أحمد أبو المعاطي', 'حفلات مجودة وتسجيلات نادرة', 'Ahmed-Abou-Al-Maati_uP_bY_mUSLEm'),
  _ArchiveCollection('أحمد الرزيقي', 'تلاوات وحفلات من التراث المصري', 'Ahmed-Al-Rozaiki_uP_bY_mUSLEm'),
  _ArchiveCollection('سيد النقشبندي', 'ابتهالات وتواشيح بصوت الشيخ سيد النقشبندي', 'Sayed_Al_Nakshabandi_uP_bY_mUSLEm'),
  _ArchiveCollection('محمد رفعت', 'حفلات وتسجيلات خارجية نادرة', 'Tasjilat-Mojawada_Kharijia_Mohammed_Refat_uP_bY_mUSLEm'),
  _ArchiveCollection('كامل يوسف البهتيمي', 'حفلات خارجية وتلاوات نادرة', 'Tasjilat-Mojawada_Kharijia_Kamel_Yusuf_Albahtemy_uP_bY_mUSLEm'),
  _ArchiveCollection('نصر الدين طوبار', 'ابتهالات ودعاء الفجر', '20230916_20230916_0316'),
  _ArchiveCollection('ابتهالات وتواشيح', 'مختارات من تراث الابتهالات والتواشيح', '20240220_20240220_0219'),
];

class HeritageTab extends StatelessWidget {
  final AudioPlayer player;
  const HeritageTab({super.key, required this.player});
  @override Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(14), children: [
    Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(gradient: const LinearGradient(colors: [navy2, navy]), borderRadius: BorderRadius.circular(18), border: Border.all(color: gold.withValues(alpha: .55))),
      child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.library_music_rounded, color: gold, size: 30),
        SizedBox(height: 9),
        Text('كنوز التلاوة والتراث', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
        Text('حفلات خارجية • ابتهالات • تواشيح • تسجيلات أرشيفية', style: TextStyle(color: paleGold, fontSize: 11)),
      ])),
    const Padding(padding: EdgeInsets.fromLTRB(4, 17, 4, 8), child: Text('مكتبة التراث الصوتي', style: TextStyle(color: navy, fontSize: 16, fontWeight: FontWeight.w800))),
    const Padding(padding: EdgeInsets.fromLTRB(4, 0, 4, 10), child: Text('يتم جلب الملفات من أرشيفها الأصلي عند فتح المجموعة؛ قد تختلف إتاحة بعض التسجيلات بحسب المصدر.', style: TextStyle(color: Colors.black54, fontSize: 10))),
    for (final item in _archiveCollections)
      Container(margin: const EdgeInsets.only(bottom: 8), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFFEAE2D4))),
        child: ListTile(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ArchiveTracksScreen(collection: item, player: player))),
          leading: Container(width: 42, height: 42, decoration: BoxDecoration(color: gold.withValues(alpha: .15), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.library_music, color: Color(0xFF9A783E))),
          title: Text(item.name, style: const TextStyle(color: navy, fontWeight: FontWeight.w800)),
          subtitle: Text(item.description, style: const TextStyle(color: Colors.black45, fontSize: 10)),
          trailing: const Icon(Icons.chevron_left, color: gold),
        )),
  ]);
}

class ArchiveTracksScreen extends StatefulWidget {
  final _ArchiveCollection collection;
  final AudioPlayer player;
  const ArchiveTracksScreen({super.key, required this.collection, required this.player});
  @override State<ArchiveTracksScreen> createState() => _ArchiveTracksScreenState();
}
class _ArchiveTracksScreenState extends State<ArchiveTracksScreen> {
  late Future<List<Map<String, String>>> future = _load();
  String? current;
  Future<List<Map<String, String>>> _load() async {
    final data = await _getJson('https://archive.org/metadata/' + widget.collection.identifier);
    final files = data['files'] as List<dynamic>? ?? [];
    final tracks = <Map<String, String>>[];
    for (final entry in files) {
      if (entry is! Map<String, dynamic>) continue;
      final name = (entry['name'] ?? '').toString();
      final format = (entry['format'] ?? '').toString().toLowerCase();
      if (name.toLowerCase().endsWith('.mp3') || format.contains('mp3')) {
        final encoded = name.split('/').map(Uri.encodeComponent).join('/');
        tracks.add({'title': name.split('/').last, 'url': 'https://archive.org/download/' + widget.collection.identifier + '/' + encoded});
      }
    }
    tracks.sort((a, b) => a['title']!.compareTo(b['title']!));
    return tracks;
  }
  Future<void> _play(Map<String, String> track) async {
    try {
      await widget.player.setUrl(track['url']!);
      widget.player.play();
      if (mounted) setState(() => current = track['title']);
    } catch (_) { if (mounted) _toast(context, 'تعذر تشغيل هذا الملف من الأرشيف.'); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.collection.name)),
    body: FutureBuilder<List<Map<String, String>>>(future: future, builder: (c, s) {
      if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator(color: gold));
      if (s.hasError) return _retryState('تعذر تحميل التسجيلات الأرشيفية', () => setState(() => future = _load()));
      if (s.data!.isEmpty) return const Center(child: Text('لا توجد ملفات صوتية متاحة في هذه المجموعة'));
      return ListView.separated(
        itemCount: s.data!.length,
        padding: const EdgeInsets.all(12),
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (c, i) {
          final track = s.data![i];
          final active = current == track['title'];
          return ListTile(
            leading: Icon(active ? Icons.graphic_eq : Icons.play_circle_outline, color: gold),
            title: Text(track['title']!, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: navy, fontSize: 13, fontWeight: FontWeight.w600)),
            trailing: active ? const Icon(Icons.volume_up, color: gold) : const Icon(Icons.chevron_left, color: gold),
            onTap: () => _play(track),
          );
        },
      );
    }),
  );
}

Widget _audioTile(String name, String subtitle, IconData icon, bool active, VoidCallback? onTap) => Container(
  margin: const EdgeInsets.only(bottom: 8),
  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(15), border: Border.all(color: active ? gold : const Color(0xFFEAE2D4), width: active ? 1.3 : .8)),
  child: ListTile(
    onTap: onTap,
    leading: Container(width: 42, height: 42, decoration: BoxDecoration(color: gold.withValues(alpha: .15), borderRadius: BorderRadius.circular(13)), child: Icon(icon, color: const Color(0xFF9A783E))),
    title: Text(name, style: const TextStyle(color: navy, fontWeight: FontWeight.w800)),
    subtitle: Text(subtitle, style: const TextStyle(color: Colors.black45, fontSize: 10)),
    trailing: Icon(active ? Icons.graphic_eq_rounded : Icons.play_circle_outline_rounded, color: gold, size: 27),
  ),
);

class _NowPlaying extends StatelessWidget {
  final AudioPlayer player; final String name; final bool loading;
  const _NowPlaying({required this.player, required this.name, required this.loading});
  @override Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Container(
    width: double.infinity, padding: const EdgeInsets.all(25),
    decoration: BoxDecoration(gradient: const LinearGradient(colors: [navy2, navy]), borderRadius: BorderRadius.circular(24), border: Border.all(color: gold.withValues(alpha: .5))),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.graphic_eq_rounded, color: gold, size: 60), const SizedBox(height: 18),
      Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 19), textAlign: TextAlign.center),
      const SizedBox(height: 18),
      StreamBuilder<PlayerState>(stream: player.playerStateStream, builder: (c, s) {
        final playing = s.data?.playing ?? false;
        return IconButton(onPressed: loading ? null : () => playing ? player.pause() : player.play(), icon: Icon(loading ? Icons.hourglass_top : playing ? Icons.pause_circle_filled : Icons.play_circle_fill, color: gold, size: 58));
      }),
      const Text('استمع بخشوع', style: TextStyle(color: paleGold)),
    ]),
  )));
}
class _MiniAudioBar extends StatelessWidget {
  final AudioPlayer player; final String name; final VoidCallback onTap;
  const _MiniAudioBar({required this.player, required this.name, required this.onTap});
  @override Widget build(BuildContext context) => Material(color: navy, child: InkWell(onTap: onTap, child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Row(children: [
      const Icon(Icons.graphic_eq, color: gold), const SizedBox(width: 10),
      Expanded(child: Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis)),
      StreamBuilder<PlayerState>(stream: player.playerStateStream, builder: (c, s) {
        final playing = s.data?.playing ?? false;
        return IconButton(onPressed: () => playing ? player.pause() : player.play(), icon: Icon(playing ? Icons.pause : Icons.play_arrow, color: gold));
      }),
    ]),
  )));