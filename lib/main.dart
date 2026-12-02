import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';

void main() => runApp(const ZadElakheraApp());

const navy = Color(0xFF101D35), navyLight = Color(0xFF1A2B49);
const gold = Color(0xFFC7A45B), ivory = Color(0xFFF7F3E9);
const api = 'https://api.alquran.cloud/v1';

class ZadElakheraApp extends StatelessWidget {
  const ZadElakheraApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false, title: 'زاد الآخرة',
    theme: ThemeData(useMaterial3: true, scaffoldBackgroundColor: ivory,
      colorScheme: ColorScheme.fromSeed(seedColor: gold, primary: navy, secondary: gold)),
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
  final player = AudioPlayer();
  @override void dispose() { player.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) {
    final pages = [
      HomePanel(onOpen: (i) => setState(() => tab = i), player: player),
      QuranPanel(player: player),
      AudioPanel(player: player),
      const AzkarPanel(),
      const TasbeehPanel(),
      const PrayerPanel(),
    ];
    return Scaffold(
      body: SafeArea(child: IndexedStack(index: tab, children: pages)),
      bottomNavigationBar: NavigationBar(
        backgroundColor: Colors.white, indicatorColor: gold.withValues(alpha: .18),
        selectedIndex: tab > 2 ? 0 : tab,
        onDestinationSelected: (v) => setState(() => tab = v),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'الرئيسية'),
          NavigationDestination(icon: Icon(Icons.menu_book_outlined), label: 'المصحف'),
          NavigationDestination(icon: Icon(Icons.headphones_outlined), label: 'الصوتيات'),
        ]),
    );
  }
}

class HomePanel extends StatelessWidget {
  final ValueChanged<int> onOpen; final AudioPlayer player;
  const HomePanel({super.key, required this.onOpen, required this.player});
  @override Widget build(BuildContext context) => CustomScrollView(slivers: [
    SliverToBoxAdapter(child: Container(
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 32),
      decoration: const BoxDecoration(gradient: LinearGradient(colors: [navyLight, navy], begin: Alignment.topRight, end: Alignment.bottomLeft), borderRadius: BorderRadius.vertical(bottom: Radius.circular(30))),
      child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Icon(Icons.mosque_rounded, color: gold, size: 34), SizedBox(width: 12),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('زَادُ الآخِرَة', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)), Text('رفيقك إلى الخير', style: TextStyle(color: Color(0xFFD9C99F)))] )]),
        SizedBox(height: 28), Text('بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ', style: TextStyle(color: Color(0xFFE8D7AE), fontSize: 20, height: 1.8)),
        Text('واجعل لنا من كل خيرٍ نصيبًا', style: TextStyle(color: Colors.white70, fontSize: 15)),
      ]))),
    SliverToBoxAdapter(child: Container(margin: const EdgeInsets.all(18), padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: gold.withValues(alpha: .5))),
      child: const Row(children: [Icon(Icons.favorite, color: gold, size: 25), SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('صدقة جارية على روح', style: TextStyle(color: Colors.black54, fontSize: 12)),
        Text('الحاج عبدالحميد إبراهيم الغايش', style: TextStyle(color: navy, fontSize: 15, fontWeight: FontWeight.bold)),
        Text('رحمه الله وأسكنه فسيح جناته', style: TextStyle(color: Colors.black54, fontSize: 11)),
      ]))]))),
    const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.fromLTRB(20, 8, 20, 14), child: Text('أبواب الخير', style: TextStyle(color: navy, fontSize: 20, fontWeight: FontWeight.bold)))),
    SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 18), sliver: SliverGrid.count(crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 1.35, children: [
      _tile(context, 'القرآن الكريم', Icons.menu_book, () => onOpen(1)),
      _tile(context, 'المكتبة الصوتية والإذاعة', Icons.radio, () => onOpen(2)),
      _tile(context, 'الأذكار والدعاء', Icons.auto_awesome, () => onOpen(3)),
      _tile(context, 'السبحة الإلكترونية', Icons.circle_outlined, () => onOpen(4)),
      _tile(context, 'مواقيت الصلاة', Icons.access_time, () => onOpen(5)),
    ])),
    const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(22), child: Center(child: Text('اللهم تقبّل هذا العمل واجعله خالصًا لوجهك الكريم', style: TextStyle(color: Colors.brown, fontSize: 12))))),
  ]);
  static Widget _tile(BuildContext c, String title, IconData icon, VoidCallback action) => Card(
    color: Colors.white, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Color(0xFFEAE2D1))),
    child: InkWell(borderRadius: BorderRadius.circular(18), onTap: action, child: Padding(padding: const EdgeInsets.all(15), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      Icon(icon, color: gold, size: 30), Text(title, style: const TextStyle(color: navy, fontWeight: FontWeight.bold, fontSize: 14))
    ]))));
}

Future<List<dynamic>> getJsonList(String url, String key) async {
  final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
  if (response.statusCode != 200) throw Exception('تعذر الاتصال بمصدر المحتوى');
  final body = jsonDecode(response.body) as Map<String, dynamic>;
  final data = body['data'] ?? body[key];
  if (data is List) return data;
  if (data is Map<String, dynamic> && data['ayahs'] is List) return data['ayahs'] as List<dynamic>;
  throw Exception('صيغة البيانات غير متوقعة');
}

class QuranPanel extends StatefulWidget {
  final AudioPlayer player;
  const QuranPanel({super.key, required this.player});
  @override State<QuranPanel> createState() => _QuranPanelState();
}
class _QuranPanelState extends State<QuranPanel> {
  Future<List<dynamic>>? surahs; Map<String,dynamic>? selected; Future<List<dynamic>>? ayahs; bool playing=false;
  @override void initState(){super.initState(); surahs=getJsonList('$api/surah','data');}
  Future<void> openSurah(Map<String,dynamic> s) async {
    setState(() {selected=s; ayahs=getJsonList('$api/surah/${s['number']}/quran-uthmani','data');});
  }
  @override Widget build(BuildContext context) {
    if(selected!=null) return Column(children: [
      AppBar(backgroundColor: ivory, title: Text(selected!['name'], style: const TextStyle(color: navy)), leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: ()=>setState(()=>selected=null))),
      Expanded(child: FutureBuilder<List<dynamic>>(future: ayahs, builder:(c,s){
        if(s.connectionState!=ConnectionState.done) return const Center(child:CircularProgressIndicator(color:gold));
        if(s.hasError) return _error(s.error.toString(), ()=>openSurah(selected!));
        final list=s.data!;
        return ListView.builder(itemCount:list.length, itemBuilder:(c,i){
          final a=list[i] as Map<String,dynamic>;
          return Container(margin: const EdgeInsets.symmetric(horizontal:14,vertical:5), padding: const EdgeInsets.all(15), decoration: BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(14)),
            child: Column(children:[Text(a['text'], textAlign:TextAlign.center, style: const TextStyle(fontSize:23,height:2.0,color:navy)),
              Row(mainAxisAlignment:MainAxisAlignment.spaceBetween, children:[Text('﴿ ${a['numberInSurah']} ﴾',style:const TextStyle(color:gold)), IconButton(icon:const Icon(Icons.play_circle_outline,color:gold),onPressed:()=>playAyah(a['number'] as int))])]));
        });
      }))
    ]);
    return Column(children:[
      _bar('القرآن الكريم','نص قرآني بالرسم العثماني'),
      Expanded(child:FutureBuilder<List<dynamic>>(future:surahs,builder:(c,s){
        if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator(color:gold));
        if(s.hasError)return _error(s.error.toString(),()=>setState(()=>surahs=getJsonList('$api/surah','data')));
        return ListView.separated(itemCount:s.data!.length,separatorBuilder:(_,__)=>const Divider(height:1,indent:18,endIndent:18),itemBuilder:(c,i){
          final x=s.data![i] as Map<String,dynamic>;
          return ListTile(leading:CircleAvatar(backgroundColor:navy,foregroundColor:gold,child:Text('${x['number']}')),title:Text(x['name'],style:const TextStyle(fontWeight:FontWeight.bold,color:navy)),subtitle:Text('${x['englishName']} • ${x['numberOfAyahs']} آية'),trailing:const Icon(Icons.chevron_left,color:gold),onTap:()=>openSurah(x));
        });
      }))
    ]);
  }
  Future<void> playAyah(int n) async {try{await widget.player.setUrl('https://cdn.islamic.network/quran/audio/128/ar.alafasy/$n.mp3');await widget.player.play();}catch(e){if(mounted) _message(context,'تعذر تشغيل التلاوة حاليًا');}}
}

class AudioPanel extends StatefulWidget {
 final AudioPlayer player; const AudioPanel({super.key,required this.player});
 @override State<AudioPanel> createState()=>_AudioPanelState();
}
class _AudioPanelState extends State<AudioPanel>{
 Future<List<dynamic>>? radios, reciters; String? playing;
 @override void initState(){super.initState();radios=getJsonList('https://www.mp3quran.net/api/v3/radios?language=ar','radios');reciters=getJsonList('https://www.mp3quran.net/api/v3/reciters?language=ar','reciters');}
 Future<void> start(String url,String name)async{try{await widget.player.setUrl(url);await widget.player.play();setState(()=>playing=name);}catch(e){if(mounted)_message(context,'تعذر تشغيل هذا البث أو التسجيل. جرّب مصدرًا آخر.');}}
 @override Widget build(BuildContext context)=>Column(children:[
  _bar('المكتبة الصوتية','إذاعات وتلاوات من مصادرها الأصلية'),
  Expanded(child:ListView(padding:const EdgeInsets.all(14),children:[
   const Text('إذاعات القرآن الكريم',style:TextStyle(fontWeight:FontWeight.bold,color:navy,fontSize:18)),
   FutureBuilder<List<dynamic>>(future:radios,builder:(c,s){
    if(s.connectionState!=ConnectionState.done)return const LinearProgressIndicator(color:gold);
    if(s.hasError)return _error('تعذر تحميل الإذاعات',()=>setState(()=>radios=getJsonList('https://www.mp3quran.net/api/v3/radios?language=ar','radios')));
    return Column(children:s.data!.map((e){final r=e as Map<String,dynamic>;final name=(r['name']??r['radio_name']??'إذاعة القرآن الكريم').toString();final url=(r['url']??r['radio_url']??'').toString();return ListTile(leading:const Icon(Icons.radio,color:gold),title:Text(name),trailing:Icon(playing==name?Icons.graphic_eq:Icons.play_circle,color:gold),onTap:url.isEmpty?null:()=>start(url,name));}).toList());
   }),
   const Divider(height:30),
   const Text('قراء وتلاوات',style:TextStyle(fontWeight:FontWeight.bold,color:navy,fontSize:18)),
   FutureBuilder<List<dynamic>>(future:reciters,builder:(c,s){
    if(s.connectionState!=ConnectionState.done)return const LinearProgressIndicator(color:gold);
    if(s.hasError)return _error('تعذر تحميل قائمة القراء',()=>setState(()=>reciters=getJsonList('https://www.mp3quran.net/api/v3/reciters?language=ar','reciters')));
    return Column(children:s.data!.map((e){final r=e as Map<String,dynamic>;final m=(r['moshaf'] as List?)?.firstOrNull as Map<String,dynamic>?;final name=(r['name']??'قارئ').toString();final server=(m?['server']??'').toString();final list=(m?['surah_list']??'1').toString().split(',');return ListTile(leading:const Icon(Icons.headphones,color:gold),title:Text(name),subtitle:Text((m?['name']??'تلاوة').toString()),trailing:const Icon(Icons.play_arrow,color:gold),onTap:server.isEmpty?null:()=>start('${server}${(list.first).padLeft(3,'0')}.mp3',name));}).toList());
   })
  ]))
 ]);
}

class AzkarPanel extends StatelessWidget {
 const AzkarPanel({super.key});
 static const azkar=[
 ('أذكار الصباح','أصبحنا وأصبح الملك لله، والحمد لله، لا إله إلا الله وحده لا شريك له، له الملك وله الحمد وهو على كل شيء قدير.'),
 ('أذكار المساء','أمسينا وأمسى الملك لله، والحمد لله، لا إله إلا الله وحده لا شريك له، له الملك وله الحمد وهو على كل شيء قدير.'),
 ('سيد الاستغفار','اللهم أنت ربي لا إله إلا أنت، خلقتني وأنا عبدك، وأنا على عهدك ووعدك ما استطعت.'),
 ('التسبيح','سبحان الله وبحمده، سبحان الله العظيم.'),
 ('الصلاة على النبي ﷺ','اللهم صل وسلم وبارك على سيدنا محمد.')
 ];
 @override
 Widget build(BuildContext context) => Column(children: [
   _bar('الأذكار والدعاء', 'ذكرٌ يطمئن به القلب'),
   Expanded(
     child: ListView.builder(
       padding: const EdgeInsets.all(14),
       itemCount: azkar.length,
       itemBuilder: (c, i) => Card(
         color: Colors.white,
         elevation: 0,
         child: Padding(
           padding: const EdgeInsets.all(18),
           child: Column(
             crossAxisAlignment: CrossAxisAlignment.start,
             children: [
               Text(azkar[i].$1, style: const TextStyle(color: navy, fontWeight: FontWeight.bold, fontSize: 17)),
               const SizedBox(height: 10),
               Text(azkar[i].$2, style: const TextStyle(fontSize: 18, height: 1.9)),
               Align(
                 alignment: Alignment.centerLeft,
                 child: IconButton(
                   onPressed: () => _message(context, 'بارك الله في ذكرك'),
                   icon: const Icon(Icons.check_circle_outline, color: gold),
                 ),
               ),
             ],
           ),
         ),
       ),
     ),
   ),
 ]);
}

class TasbeehPanel extends StatefulWidget {const TasbeehPanel({super.key});@override State<TasbeehPanel> createState()=>_TasbeehPanelState();}
class _TasbeehPanelState extends State<TasbeehPanel>{int count=0,target=33;String phrase='سبحان الله';@override Widget build(BuildContext context)=>Column(children:[
 _bar('السبحة الإلكترونية','اجعل لسانك رطبًا بذكر الله'),
 const SizedBox(height:25),DropdownButton<String>(value:phrase,items:const ['سبحان الله','الحمد لله','الله أكبر','أستغفر الله','لا إله إلا الله'].map((x)=>DropdownMenuItem(value:x,child:Text(x))).toList(),onChanged:(x)=>setState(()=>phrase=x!)),
 const Spacer(),Text('$count',style:const TextStyle(fontSize:76,color:navy,fontWeight:FontWeight.bold)),Text('من $target',style:const TextStyle(color:Colors.black54)),
 const SizedBox(height:24),InkWell(onTap:()=>setState(()=>count++),borderRadius:BorderRadius.circular(100),child:Container(width:190,height:190,decoration:BoxDecoration(shape:BoxShape.circle,color:navy,border:Border.all(color:gold,width:5),boxShadow:[BoxShadow(color:navy.withValues(alpha:.2),blurRadius:20)]),child:const Center(child:Text('تسبيح',style:TextStyle(color:gold,fontSize:28,fontWeight:FontWeight.bold))))),
 const SizedBox(height:20),Row(mainAxisAlignment:MainAxisAlignment.center,children:[TextButton.icon(onPressed:()=>setState(()=>count=0),icon:const Icon(Icons.refresh),label:const Text('تصفير')),const SizedBox(width:24),DropdownButton<int>(value:target,items:const [33,100,500,1000].map((x)=>DropdownMenuItem(value:x,child:Text('الهدف $x'))).toList(),onChanged:(x)=>setState(()=>target=x!))]),
 const Spacer()]);
}

class PrayerPanel extends StatefulWidget {const PrayerPanel({super.key});@override State<PrayerPanel> createState()=>_PrayerPanelState();}
class _PrayerPanelState extends State<PrayerPanel>{Future<Map<String,dynamic>>? times;@override void initState(){super.initState();times=loadTimes();}
 Future<Map<String,dynamic>> loadTimes()async{final r=await http.get(Uri.parse('https://api.aladhan.com/v1/timingsByCity?city=Doha&country=Qatar&method=10')).timeout(const Duration(seconds:20));if(r.statusCode!=200)throw Exception('تعذر جلب المواقيت');return (jsonDecode(r.body)['data']['timings'] as Map).cast<String,dynamic>();}
 @override Widget build(BuildContext context)=>Column(children:[_bar('مواقيت الصلاة','الدوحة – قطر'),Expanded(child:FutureBuilder<Map<String,dynamic>>(future:times,builder:(c,s){if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator(color:gold));if(s.hasError)return _error('تعذر تحميل مواقيت الصلاة',()=>setState(()=>times=loadTimes()));final keys=['Fajr','Sunrise','Dhuhr','Asr','Maghrib','Isha'];final names=['الفجر','الشروق','الظهر','العصر','المغرب','العشاء'];return ListView(padding:const EdgeInsets.all(18),children:[for(var i=0;i<keys.length;i++)Card(color:Colors.white,elevation:0,child:ListTile(leading:const Icon(Icons.access_time,color:gold),title:Text(names[i],style:const TextStyle(fontWeight:FontWeight.bold)),trailing:Text(s.data![keys[i]].toString(),style:const TextStyle(color:navy,fontSize:18,fontWeight:FontWeight.bold))))]);}))]);}

Widget _bar(String title,String sub)=>Container(color:navy,padding:const EdgeInsets.fromLTRB(18,18,18,20),child:Row(children:[const Icon(Icons.auto_awesome,color:gold,size:28),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:const TextStyle(color:Colors.white,fontSize:20,fontWeight:FontWeight.bold)),Text(sub,style:const TextStyle(color:Color(0xFFD9C99F),fontSize:12))]))]));
Widget _error(String msg,VoidCallback retry)=>Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.cloud_off,color:gold,size:38),const SizedBox(height:10),Text(msg,textAlign:TextAlign.center),TextButton(onPressed:retry,child:const Text('إعادة المحاولة'))])));
void _message(BuildContext context,String msg)=>ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(msg)));
