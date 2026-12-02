import 'package:flutter/material.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ZadElakheraApp());
}

const Color navy = Color(0xFF101D35);
const Color navyLight = Color(0xFF1A2B49);
const Color gold = Color(0xFFC7A45B);
const Color ivory = Color(0xFFF7F3E9);
const Color ink = Color(0xFF263247);

class ZadElakheraApp extends StatelessWidget {
  const ZadElakheraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'زاد الآخرة',
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: ivory,
        colorScheme: ColorScheme.fromSeed(
          seedColor: gold,
          primary: navy,
          secondary: gold,
          surface: ivory,
        ),
      ),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int selectedIndex = 0;

  static const sections = [
    ('القرآن الكريم', 'المصحف الشريف والتلاوات والتفسير', Icons.menu_book_rounded),
    ('المكتبة الصوتية', 'أصوات ندية وابتهالات وتواشيح', Icons.headphones_rounded),
    ('إذاعة القرآن الكريم', 'استمع إلى البث المباشر', Icons.radio_rounded),
    ('الأذكار والدعاء', 'أذكار المسلم وأدعية مأثورة', Icons.auto_awesome_rounded),
    ('مواقيت الصلاة', 'الصلاة والقبلة والتنبيهات', Icons.access_time_rounded),
    ('السبحة الإلكترونية', 'اذكر الله في كل وقت', Icons.circle_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _header()),
            SliverToBoxAdapter(child: _dedication()),
            SliverToBoxAdapter(child: _sectionTitle()),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
              sliver: SliverGrid(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _sectionCard(sections[index]),
                  childCount: sections.length,
                ),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.22,
                ),
              ),
            ),
            SliverToBoxAdapter(child: _footer()),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: Colors.white,
        indicatorColor: gold.withValues(alpha: 0.18),
        selectedIndex: selectedIndex,
        onDestinationSelected: (value) => setState(() => selectedIndex = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'الرئيسية'),
          NavigationDestination(icon: Icon(Icons.menu_book_outlined), label: 'المصحف'),
          NavigationDestination(icon: Icon(Icons.library_music_outlined), label: 'الصوتيات'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'الإعدادات'),
        ],
      ),
    );
  }

  Widget _header() {
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 30),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [navyLight, navy],
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(30)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  border: Border.all(color: gold),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.mosque_rounded, color: gold, size: 25),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('زَادُ الآخِرَة', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
                    Text('رفيقك إلى الخير', style: TextStyle(color: Color(0xFFD9C99F), fontSize: 12)),
                  ],
                ),
              ),
              const Icon(Icons.notifications_none_rounded, color: Colors.white70, size: 25),
            ],
          ),
          const SizedBox(height: 30),
          const Text('بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ',
              style: TextStyle(color: Color(0xFFE8D7AE), fontSize: 19, height: 1.8)),
          const SizedBox(height: 7),
          const Text('واجعل لنا من كل خيرٍ نصيبًا',
              style: TextStyle(color: Colors.white, fontSize: 15)),
          const SizedBox(height: 18),
          Container(height: 1, width: 76, color: gold),
        ],
      ),
    );
  }

  Widget _dedication() {
    return Container(
      margin: const EdgeInsets.fromLTRB(18, 18, 18, 8),
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: gold.withValues(alpha: 0.45)),
        boxShadow: [BoxShadow(color: navy.withValues(alpha: 0.04), blurRadius: 14, offset: const Offset(0, 5))],
      ),
      child: Row(
        children: [
          const Icon(Icons.favorite_rounded, color: gold, size: 25),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('صدقة جارية على روح', style: TextStyle(color: ink, fontSize: 12)),
                SizedBox(height: 3),
                Text('الحاج عبدالحميد إبراهيم الغايش', style: TextStyle(color: navy, fontSize: 15, fontWeight: FontWeight.bold)),
                Text('رحمه الله وأسكنه فسيح جناته', style: TextStyle(color: Colors.black54, fontSize: 11)),
              ],
            ),
          ),
          const Icon(Icons.local_florist_outlined, color: gold, size: 22),
        ],
      ),
    );
  }

  Widget _sectionTitle() {
    return const Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 12),
      child: Row(
        children: [
          Text('أبواب الخير', style: TextStyle(color: navy, fontSize: 19, fontWeight: FontWeight.bold)),
          SizedBox(width: 9),
          Expanded(child: Divider(color: Color(0xFFDCCDAA))),
        ],
      ),
    );
  }

  Widget _sectionCard((String, String, IconData) item) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _showComingSoon(item.$1),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFEAE2D1)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: ivory, borderRadius: BorderRadius.circular(13)),
                child: Icon(item.$3, color: gold, size: 23),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.$1, style: const TextStyle(color: navy, fontSize: 14, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(item.$2, maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.black54, fontSize: 10, height: 1.4)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _footer() {
    return const Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Center(
        child: Text('اللهم تقبّل هذا العمل واجعله خالصًا لوجهك الكريم',
            textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF8B8069), fontSize: 11)),
      ),
    );
  }

  void _showComingSoon(String title) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$title — سيتم تفعيل هذا القسم ضمن مراحل التطوير')),
    );
  }
}
