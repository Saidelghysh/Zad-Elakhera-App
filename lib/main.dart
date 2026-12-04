import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:audio_service/audio_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:qcf_quran/qcf_quran.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_compass/flutter_compass.dart';

const ink=Color(0xFF071321), ink2=Color(0xFF10243A), ink3=Color(0xFF18334C);
const gold=Color(0xFFD6B46A), pale=Color(0xFFF0DDAA), paper=Color(0xFFF7F0E2);
const api='https://www.mp3quran.net/api/v3';

Future<void> main() async {
 WidgetsFlutterBinding.ensureInitialized();
 // Start the interface immediately. Audio and prayer services initialize
 // asynchronously inside their owners so a plugin cannot hold the splash screen.
 runApp(const ZadApp());
}

class ZadApp extends StatefulWidget {const ZadApp({super.key});@override State<ZadApp> createState()=>_ZadAppState();}
class _ZadAppState extends State<ZadApp>{
 late final AudioPlayer player;
 late final Future<void> audioReady;
 bool audioReadyState=false;
 int tab=0;String title='';bool radio=false;
 @override void initState(){super.initState();audioReady=_initializeAudio();}
 Future<void> _initializeAudio() async {
  try {
   await JustAudioBackground.init(
    androidNotificationChannelId:'com.saidelghysh.zad.audio',
    androidNotificationChannelName:'زاد الآخرة – المشغل الصوتي',
    androidNotificationOngoing:true,
   ).timeout(const Duration(seconds:20));
  } catch(e) {
   debugPrint('Background audio service unavailable; using foreground player: $e');
  }
  player=AudioPlayer();
  await player.setVolume(1.0);
  if(mounted)setState(()=>audioReadyState=true);
 }
 @override void dispose(){audioReady.then((_)=>player.dispose());super.dispose();}
 Future<void> playCairoRadio() async {
  try {
   final response=await http.get(Uri.parse(api+'/radios?language=ar')).timeout(const Duration(seconds:20));
   if(response.statusCode!=200) throw Exception('radio source unavailable');
   final items=(jsonDecode(response.body)['radios'] as List).map((x)=>Map<String,dynamic>.from(x as Map)).toList();
   final matches=items.where((x)=>(x['name']??'').toString().contains('القاهرة')).toList();
   final url=matches.isNotEmpty?(matches.first['url']??'').toString():'';
   if(url.isEmpty) throw Exception('Cairo radio URL unavailable');
   await play(url,'إذاعة القرآن الكريم من القاهرة',album:'إذاعات القرآن',isRadio:true);
  } catch (_) {
   await play('https://stream.radiojar.com/8s5u5tpdtwzuv','إذاعة القرآن الكريم من القاهرة',album:'إذاعات القرآن',isRadio:true);
  }
 }
 Future<void> play(String url,String name,{String album='زاد الآخرة',bool isRadio=false})async{
  try{
   await audioReady;
   await player.stop();
   await player.setVolume(1.0);
   radio=isRadio;title=name;
   if(mounted)setState((){});
   await player.setAudioSource(AudioSource.uri(Uri.parse(url),tag:MediaItem(id:url,title:name,album:album,artist:'زاد الآخرة')));
   await player.play();
  }catch(e){
   debugPrint('Audio playback failed for $url: $e');
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر تشغيل الصوت: $e')));
  }
 }
 @override Widget build(BuildContext context){
  final pages=[HomeScreen(go:(i)=>setState(()=>tab=i),onRadio:playCairoRadio),MushafScreen(),AudioScreen(onPlay:play),PrayerScreen(),const AzkarScreen()];
  return MaterialApp(
   debugShowCheckedModeBanner:false,
   title:'زاد الآخرة',
   theme:ThemeData(
    useMaterial3:true,
    brightness:Brightness.dark,
    scaffoldBackgroundColor:ink,
    colorScheme:ColorScheme.fromSeed(seedColor:gold,brightness:Brightness.dark,primary:gold,surface:ink2),
    appBarTheme:const AppBarTheme(backgroundColor:ink,foregroundColor:pale,centerTitle:true),
    snackBarTheme:const SnackBarThemeData(behavior:SnackBarBehavior.floating),
   ),
   builder:(c,w)=>Directionality(textDirection:TextDirection.rtl,child:w??const SizedBox()),
   home:Scaffold(
    body:SafeArea(child:Column(children:[
     Expanded(child:IndexedStack(index:tab,children:pages)),
     if(audioReadyState)MiniPlayer(player:player,title:title,isRadio:radio),
    ])),
    bottomNavigationBar:NavigationBar(
     height:66,
     backgroundColor:const Color(0xFF091827),
     indicatorColor:gold.withValues(alpha:.18),
     selectedIndex:tab,
     onDestinationSelected:(i)=>setState(()=>tab=i),
     destinations:const[
      NavigationDestination(icon:Icon(Icons.home_outlined),selectedIcon:Icon(Icons.home),label:'الرئيسية'),
      NavigationDestination(icon:Icon(Icons.menu_book_outlined),selectedIcon:Icon(Icons.menu_book),label:'المصحف'),
      NavigationDestination(icon:Icon(Icons.library_music_outlined),selectedIcon:Icon(Icons.library_music),label:'المكتبة'),
      NavigationDestination(icon:Icon(Icons.mosque_outlined),selectedIcon:Icon(Icons.mosque),label:'الصلاة'),
      NavigationDestination(icon:Icon(Icons.auto_awesome_outlined),selectedIcon:Icon(Icons.auto_awesome),label:'الأذكار'),
     ],
    ),
   ),
  );
 }
}

class HomeScreen extends StatefulWidget{
 final ValueChanged<int> go;
 final Future<void> Function() onRadio;
 const HomeScreen({super.key,required this.go,required this.onRadio});
 @override State<HomeScreen> createState()=>_HomeScreenState();
}
class _HomeScreenState extends State<HomeScreen>{
 Future<Map<String,dynamic>>? prayerTimes;
 Timer? clock;
 DateTime now=DateTime.now();
 @override void initState(){super.initState();prayerTimes=_loadPrayerTimes();clock=Timer.periodic(const Duration(seconds:1),(_){if(mounted)setState(()=>now=DateTime.now());});}
 @override void dispose(){clock?.cancel();super.dispose();}
 Future<Map<String,dynamic>> _loadPrayerTimes()async{
  final r=await http.get(Uri.parse('https://api.aladhan.com/v1/timingsByCity?city=Ar%20Rayyan&country=Qatar&method=10')).timeout(const Duration(seconds:20));
  if(r.statusCode!=200)throw Exception('network');
  return Map<String,dynamic>.from(jsonDecode(r.body)['data']['timings']);
 }
 DateTime _parse(String value,{DateTime? date}){
  final p=value.split(' ').first.split(':');
  final d=date??now;
  return DateTime(d.year,d.month,d.day,int.parse(p[0]),int.parse(p[1]));
 }
 Widget _countdownCard(){
  return FutureBuilder<Map<String,dynamic>>(future:prayerTimes,builder:(context,s){
   if(s.connectionState!=ConnectionState.done)return const SizedBox.shrink();
   if(s.hasError)return const SizedBox.shrink();
   const keys=['Fajr','Dhuhr','Asr','Maghrib','Isha'];
   const names=['الفجر','الظهر','العصر','المغرب','العشاء'];
   final upcoming=<MapEntry<String,DateTime>>[];
   for(var i=0;i<keys.length;i++){
    final dt=_parse(s.data![keys[i]].toString());
    if(dt.isAfter(now))upcoming.add(MapEntry(names[i],dt));
   }
   final next=upcoming.isNotEmpty?upcoming.first:MapEntry('الفجر',_parse(s.data!['Fajr'].toString()).add(const Duration(days:1)));
   final d=next.value.difference(now);
   final remaining=d.isNegative?Duration.zero:d;
   final clockText=remaining.inHours.toString().padLeft(2,'0')+':'+(remaining.inMinutes%60).toString().padLeft(2,'0')+':'+(remaining.inSeconds%60).toString().padLeft(2,'0');
   return Container(
    margin:const EdgeInsets.fromLTRB(16,16,16,4),
    padding:const EdgeInsets.symmetric(horizontal:17,vertical:15),
    decoration:BoxDecoration(
     color:ink2,
     borderRadius:BorderRadius.circular(20),
     border:Border.all(color:gold.withValues(alpha:.42)),
     gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF1B394E),ink2]),
    ),
    child:Row(children:[
     Container(width:48,height:48,decoration:BoxDecoration(shape:BoxShape.circle,color:gold.withValues(alpha:.13),border:Border.all(color:gold.withValues(alpha:.4))),child:const Icon(Icons.notifications_active_outlined,color:gold,size:25)),
     const SizedBox(width:13),
     Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('الصلاة القادمة',style:TextStyle(color:Colors.white60,fontSize:11)),
      Text(next.key,style:const TextStyle(color:pale,fontSize:19,fontWeight:FontWeight.bold)),
      const Text('الريان · قطر',style:TextStyle(color:Colors.white38,fontSize:10)),
     ])),
     Column(crossAxisAlignment:CrossAxisAlignment.end,children:[
      const Text('متبقي',style:TextStyle(color:Colors.white54,fontSize:10)),
      Text(clockText,style:const TextStyle(color:Colors.white,fontSize:22,fontWeight:FontWeight.w600,letterSpacing:1)),
     ]),
    ]),
   );
  });
 }
 @override Widget build(BuildContext context)=>CustomScrollView(slivers:[
  SliverToBoxAdapter(child:Container(padding:const EdgeInsets.fromLTRB(22,24,22,28),decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF21465A),ink,Color(0xFF060E18)]),borderRadius:BorderRadius.vertical(bottom:Radius.circular(34))),child:Stack(children:[
   Positioned(left:-20,top:-22,child:Icon(Icons.mosque_rounded,size:180,color:gold.withValues(alpha:.06))),
   Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Row(children:[Container(width:48,height:48,decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:gold),color:Colors.white.withValues(alpha:.04)),child:const Icon(Icons.nightlight_round,color:gold)),const SizedBox(width:12),const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('زَادُ الآخِرَة',style:TextStyle(color:pale,fontSize:25,fontWeight:FontWeight.bold)),Text('رفيقٌ إلى الطمأنينة والنور',style:TextStyle(color:Colors.white70,fontSize:11))]),const Spacer(),const Icon(Icons.auto_awesome,color:gold,size:25)]),
    const SizedBox(height:26),const Text('وَرَتِّلِ الْقُرْآنَ تَرْتِيلًا',style:TextStyle(color:pale,fontSize:25,height:1.8,fontWeight:FontWeight.w600)),const Text('مساحةٌ للذكر، وتلاوةٌ لا تنقطع، وأثرٌ يبقى.',style:TextStyle(color:Colors.white70,fontSize:13)),
    const SizedBox(height:24),Container(height:1,decoration:const BoxDecoration(gradient:LinearGradient(colors:[Colors.transparent,gold,Colors.transparent]))),const SizedBox(height:15),
    const Row(children:[Icon(Icons.favorite,color:gold,size:18),SizedBox(width:8),Text('صدقة جارية على روح',style:TextStyle(color:pale,fontSize:12))]),const SizedBox(height:4),const Text('الحاج عبدالحميد إبراهيم الغايش',style:TextStyle(color:Colors.white,fontSize:17,fontWeight:FontWeight.bold)),const Text('اللهم اغفر له وارحمه واجعل هذا العمل نورًا في قبره',style:TextStyle(color:Colors.white60,fontSize:11))
   ])
  ]))),
  SliverToBoxAdapter(child:_countdownCard()),
  SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.fromLTRB(18,20,18,10),child:Row(children:[const Text('أبواب الخير',style:TextStyle(color:pale,fontSize:20,fontWeight:FontWeight.bold)),const Spacer(),Text('اختر ما يطمئن قلبك',style:TextStyle(color:Colors.white54,fontSize:11))]))),
  SliverPadding(padding:const EdgeInsets.symmetric(horizontal:16),sliver:SliverGrid.count(crossAxisCount:2,mainAxisSpacing:12,crossAxisSpacing:12,childAspectRatio:1.23,children:[
   HomeTile(icon:Icons.menu_book_rounded,title:'المصحف الشريف',sub:'604 صفحة بالرسم العثماني',tap:()=>widget.go(1),featured:true),
   HomeTile(icon:Icons.headphones_rounded,title:'مكتبة التلاوات',sub:'كبار القراء والسور كاملة',tap:()=>widget.go(2)),
   HomeTile(icon:Icons.radio_rounded,title:'إذاعة القرآن الكريم',sub:'اضغط للاستماع مباشرة من القاهرة',tap:widget.onRadio),
   HomeTile(icon:Icons.access_time_filled,title:'مواقيت الصلاة',sub:'الريان – قطر',tap:()=>widget.go(3)),
   HomeTile(icon:Icons.auto_awesome,title:'الأذكار والأدعية',sub:'ورد يومي وسبحة',tap:()=>widget.go(4)),
   HomeTile(icon:Icons.explore_rounded,title:'اتجاه القبلة',sub:'بوصلة مباشرة',tap:()=>widget.go(3))
  ])),
  SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.all(20),child:Container(padding:const EdgeInsets.all(17),decoration:BoxDecoration(color:ink2,borderRadius:BorderRadius.circular(20),border:Border.all(color:gold.withValues(alpha:.28))),child:const Row(children:[Icon(Icons.auto_awesome,color:gold,size:24),SizedBox(width:12),Expanded(child:Text('اللهم اجعل القرآن ربيع قلوبنا ونور صدورنا وجلاء أحزاننا',style:TextStyle(color:pale,height:1.8,fontSize:13)))]))))
 ]);
}

class HomeTile extends StatelessWidget{
 final IconData icon;final String title,sub;final VoidCallback tap;final bool featured;
 const HomeTile({super.key,required this.icon,required this.title,required this.sub,required this.tap,this.featured=false});
 @override Widget build(BuildContext context)=>Material(color:ink2,borderRadius:BorderRadius.circular(20),child:InkWell(onTap:tap,borderRadius:BorderRadius.circular(20),child:Container(padding:const EdgeInsets.all(15),decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),border:Border.all(color:featured?gold.withValues(alpha:.7):Colors.white.withValues(alpha:.08)),gradient:LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:featured?[const Color(0xFF263F50),ink2]:[const Color(0xFF142A3E),ink2])),child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Container(width:44,height:44,decoration:BoxDecoration(shape:BoxShape.circle,color:gold.withValues(alpha:.12),border:Border.all(color:gold.withValues(alpha:.4))),child:Icon(icon,color:gold,size:24)),Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:const TextStyle(color:pale,fontWeight:FontWeight.bold,fontSize:14)),const SizedBox(height:4),Text(sub,style:const TextStyle(color:Colors.white54,fontSize:10))])]))));
}

class MushafScreen extends StatefulWidget{const MushafScreen({super.key});@override State<MushafScreen> createState()=>_MushafScreenState();}
class _MushafScreenState extends State<MushafScreen>{
 int page=1; int revision=0; Future<List<dynamic>>? surahs; Map<String,dynamic>? selectedSurah; bool fullSurahMode=false;
 @override void initState(){super.initState(); surahs=loadSurahs(); SharedPreferences.getInstance().then((p){if(mounted)setState(()=>page=p.getInt('last_mushaf_page')??1);});}
 Future<List<dynamic>> loadSurahs() async { final r=await http.get(Uri.parse('https://api.alquran.cloud/v1/surah')).timeout(const Duration(seconds:20)); if(r.statusCode!=200) throw Exception('تعذر تحميل فهرس السور'); return (jsonDecode(r.body)['data'] as List); }
 Future<void> openSurah(int number) async { try { final r=await http.get(Uri.parse('https://api.alquran.cloud/v1/surah/'+number.toString()+'/quran-uthmani')).timeout(const Duration(seconds:20)); if(r.statusCode!=200) throw Exception(); final data=Map<String,dynamic>.from(jsonDecode(r.body)['data'] as Map); final ayahs=data['ayahs'] as List; final p=ayahs.first['page'] as int; if(mounted){setState((){page=p;revision++;selectedSurah=data;fullSurahMode=true;}); final prefs=await SharedPreferences.getInstance(); await prefs.setInt('last_mushaf_page',p);} } catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر تحميل السورة كاملة. تحقق من الإنترنت.')));} }
 void showIndex(){ showModalBottomSheet(context:context,isScrollControlled:true,backgroundColor:ink2,builder:(ctx)=>SizedBox(height:MediaQuery.of(ctx).size.height*.82,child:Column(children:[const Padding(padding:EdgeInsets.all(16),child:Text('فهرس سور القرآن الكريم',style:TextStyle(color:pale,fontSize:20,fontWeight:FontWeight.bold))),Expanded(child:FutureBuilder<List<dynamic>>(future:surahs,builder:(c,s){if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator(color:gold));if(s.hasError)return const Center(child:Text('تعذر تحميل السور'));return ListView.separated(itemCount:s.data!.length,separatorBuilder:(_,__)=>const Divider(height:1,color:ink3),itemBuilder:(c,i){final x=s.data![i] as Map;return ListTile(leading:CircleAvatar(backgroundColor:ink3,child:Text(x['number'].toString(),style:const TextStyle(color:gold,fontSize:12))),title:Text(x['name'].toString(),style:const TextStyle(color:pale,fontWeight:FontWeight.bold)),subtitle:Text(x['englishName'].toString()+' · '+x['numberOfAyahs'].toString()+' آية',style:const TextStyle(color:Colors.white54,fontSize:11)),onTap:(){Navigator.pop(ctx);openSurah(x['number'] as int);});});}))]))); }
 void jump(){final c=TextEditingController(text:page.toString());showDialog(context:context,builder:(ctx)=>AlertDialog(backgroundColor:ink2,title:const Text('الانتقال إلى صفحة'),content:TextField(controller:c,keyboardType:TextInputType.number,decoration:const InputDecoration(hintText:'من 1 إلى 604')),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('إلغاء')),FilledButton(onPressed:(){final v=int.tryParse(c.text);if(v!=null&&v>=1&&v<=604){setState(() { page=v; revision++; });SharedPreferences.getInstance().then((p)=>p.setInt('last_mushaf_page',v));}Navigator.pop(ctx);},child:const Text('انتقال'))]));}
 String _arabicDigits(int value)=>value.toString().replaceAllMapped(RegExp(r'\d'),(m)=>'٠١٢٣٤٥٦٧٨٩'[int.parse(m.group(0)!)]);
 Widget _fullSurahView(){
  final data=selectedSurah!;
  final ayahs=data['ayahs'] as List;
  final spans=<InlineSpan>[];
  for(final raw in ayahs){
   final a=Map<String,dynamic>.from(raw as Map);
   spans.add(TextSpan(text:a['text'].toString()+' ',style:const TextStyle(color:Color(0xFF28251F),fontSize:23,height:2.05)));
   spans.add(TextSpan(text:'﴿${_arabicDigits(int.parse(a['numberInSurah'].toString()))}﴾ ',style:const TextStyle(color:Color(0xFF9B7838),fontSize:18,fontWeight:FontWeight.bold)));
  }
  return Container(color:paper,child:SingleChildScrollView(padding:const EdgeInsets.fromLTRB(22,24,22,36),child:Column(children:[
   Text(data['name'].toString(),style:const TextStyle(color:Color(0xFF755A2B),fontSize:25,fontWeight:FontWeight.bold)),
   const SizedBox(height:5),
   Text((data['numberOfAyahs']??ayahs.length).toString()+' آية',style:const TextStyle(color:Color(0xFF8A806E),fontSize:12)),
   const SizedBox(height:18),
   if(data['number']!=1&&data['number']!=9)const Text('بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ',style:TextStyle(color:Color(0xFF755A2B),fontSize:21,height:2)),
   const SizedBox(height:10),
   RichText(textDirection:TextDirection.rtl,textAlign:TextAlign.justify,text:TextSpan(children:spans)),
  ])));
 }

 @override Widget build(BuildContext context)=>Column(children:[
  Padding(padding:const EdgeInsets.fromLTRB(18,10,18,10),child:Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('المصحف الشريف',style:TextStyle(color:pale,fontSize:20,fontWeight:FontWeight.bold)),Text(fullSurahMode&&selectedSurah!=null?'السورة كاملة · قراءة متصلة':'مصحف المدينة المنورة · 604 صفحات',style:const TextStyle(color:Colors.white54,fontSize:11))])),IconButton(onPressed:showIndex,tooltip:'فهرس السور',icon:const Icon(Icons.list_alt_rounded,color:gold)),IconButton(onPressed:jump,tooltip:'اذهب إلى صفحة',icon:const Icon(Icons.find_in_page_outlined,color:gold)),IconButton(onPressed:selectedSurah==null?null:()=>setState(()=>fullSurahMode=!fullSurahMode),tooltip:fullSurahMode?'عرض صفحات المصحف':'عرض السورة كاملة',icon:Icon(fullSurahMode?Icons.menu_book:Icons.article_outlined,color:gold)),Container(padding:const EdgeInsets.symmetric(horizontal:12,vertical:7),decoration:BoxDecoration(color:ink2,borderRadius:BorderRadius.circular(20),border:Border.all(color:gold.withValues(alpha:.35))),child:Text('صفحة '+page.toString()+' / 604',style:const TextStyle(color:pale,fontSize:12)))])),
  Expanded(child:fullSurahMode&&selectedSurah!=null?_fullSurahView():Container(margin:const EdgeInsets.fromLTRB(10,0,10,8),decoration:BoxDecoration(color:paper,borderRadius:BorderRadius.circular(16),border:Border.all(color:gold,width:1.2),boxShadow:[BoxShadow(color:Colors.black.withValues(alpha:.25),blurRadius:18)]),clipBehavior:Clip.antiAlias,child:PageviewQuran(key:ValueKey(revision),initialPageNumber:page,sp:1.08,h:1.05,physics:const PageScrollPhysics(),onPageChanged:(p){setState(()=>page=p);SharedPreferences.getInstance().then((x)=>x.setInt('last_mushaf_page',p));},theme:const QcfThemeData(pageBackgroundColor:paper,verseTextColor:Color(0xFF28251F))))),
  if(!fullSurahMode)Padding(padding:const EdgeInsets.only(bottom:4),child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[IconButton(onPressed:page>1?()=>setState(() { page--; revision++; }):null,icon:const Icon(Icons.chevron_right,color:gold)),Text('— '+page.toString()+' —',style:const TextStyle(color:pale,fontSize:12)),IconButton(onPressed:page<604?()=>setState(() { page++; revision++; }):null,icon:const Icon(Icons.chevron_left,color:gold))]))
 ]);
}

class AudioScreen extends StatefulWidget{
 final Future<void> Function(String,String,{String album,bool isRadio}) onPlay;
 const AudioScreen({super.key,required this.onPlay});
 @override State<AudioScreen> createState()=>_AudioScreenState();
}
class _AudioScreenState extends State<AudioScreen> with SingleTickerProviderStateMixin{
 late TabController tabs;Future<List<dynamic>>? reciters,radios,surahs;
 static const classic=['عبدالباسط عبدالصمد','محمد صديق المنشاوي','محمود خليل الحصري','مصطفى إسماعيل','محمود علي البنا','محمد رفعت','كامل يوسف البهتيمي','أبو العينين شعيشع'];
 static const modern=['مشاري راشد العفاسي','عبدالرحمن السديس','ماهر المعيقلي','ياسر الدوسري','سعد الغامدي','عبدالله بصفر'];
 static const haflas=[('محمد صديق المنشاوي','Tasjilat-Mojawada_Kharijia_Mohamed-siddiq-al-minshawi_uP_bY_mUSLEm'),('عبدالباسط عبدالصمد','Tasjilat-Mojawada_Kharijia_Abdel_Baset_Abd-Samad_uP_bY_mUSLEm'),('محمد الليثي','Tasjilat-mojawada_kharijia_mohammadAl-laythi_up_by_muslem'),('محمود علي البنا','Tasjilat-Mojawada_Kharijia_Mahmud_Ali_Al_Banna_uP_bY_mUSLEm'),('مصطفى إسماعيل','Tasjilat-Mojawada_Kharijia_Mustapha_Ismail_uP_bY_mUSLEm'),('سيد النقشبندي','Tasjilat-Mojawada_Kharijia_Sayed_Al_Nakshabandi_uP_bY_mUSLEm')];
 static const ibtihalat=[('نصر الدين طوبار','20230916_20230916_0316'),('ابتهالات وتواشيح دينية','20240220_20240220_0219')];
 @override void initState(){super.initState();tabs=TabController(length:4,vsync:this);reciters=load(api+'/reciters?language=ar','reciters');radios=load(api+'/radios?language=ar','radios');surahs=load('https://api.alquran.cloud/v1/surah','data');}
 @override void dispose(){tabs.dispose();super.dispose();}
 Future<List<dynamic>> load(String url,String key)async{final r=await http.get(Uri.parse(url)).timeout(const Duration(seconds:20));if(r.statusCode!=200)throw Exception('network');final j=jsonDecode(r.body);final d=j[key]??j['data'];if(d is! List)throw Exception('format');return d;}
 Future<void> playRadio(Map r)async{final u=(r['url']??'').toString();if(u.isNotEmpty)await widget.onPlay(u,(r['name']??'إذاعة القرآن').toString(),album:'إذاعات القرآن',isRadio:true);}
 Future<List<dynamic>> archive(String id)async{final r=await http.get(Uri.parse('https://archive.org/metadata/'+id)).timeout(const Duration(seconds:25));if(r.statusCode!=200)throw Exception('archive');final f=(jsonDecode(r.body)['files'] as List?)??[];final a=f.where((x)=>x is Map&&(x['name']??'').toString().toLowerCase().endsWith('.mp3')).toList();a.sort((x,y)=>(x['name'] as String).compareTo(y['name'] as String));return a;}
 @override Widget build(BuildContext context)=>Column(children:[
  const Padding(padding:EdgeInsets.fromLTRB(18,12,18,8),child:Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('المكتبة الصوتية',style:TextStyle(color:pale,fontSize:21,fontWeight:FontWeight.bold)),Text('أصوات من نور وذاكرة التلاوة',style:TextStyle(color:Colors.white54,fontSize:11))])),Icon(Icons.graphic_eq,color:gold,size:30)])),
  TabBar(controller:tabs,isScrollable:true,tabAlignment:TabAlignment.start,labelColor:pale,unselectedLabelColor:Colors.white54,indicatorColor:gold,tabs:const[Tab(text:'القراء'),Tab(text:'الإذاعات'),Tab(text:'الحفلات'),Tab(text:'الابتهالات')]),
  Expanded(child:TabBarView(controller:tabs,children:[reciterTab(),radioTab(),archiveTab(haflas,'حفلات خارجية نادرة'),archiveTab(ibtihalat,'ابتهالات وتواشيح')]))
 ]);
 Widget reciterTab()=>FutureBuilder<List<dynamic>>(future:reciters,builder:(c,s){
  if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator(color:gold));
  if(s.hasError)return retry('تعذر تحميل القراء',()=>setState(()=>reciters=load(api+'/reciters?language=ar','reciters')));
  final matches=<Map<String,dynamic>>[];final all=s.data!;
  for(final name in [...classic,...modern]){for(final raw in all){final m=Map<String,dynamic>.from(raw as Map);final n=(m['name']??'').toString();if(n.contains(name)||name.contains(n)){if(!matches.any((x)=>x['id']==m['id'])){m['_display']=name;m['_classic']=classic.contains(name);matches.add(m);}break;}}}
  return ListView(padding:const EdgeInsets.all(14),children:[
   section('كبار القراء والتراث','تلاوات خالدة بأصوات المدرسة المصرية'),
   ...matches.where((m)=>m['_classic']==true).map(reciterCard),
   const SizedBox(height:16),section('قراء معاصرون','تلاوات مرتلة ومصاحف كاملة'),
   ...matches.where((m)=>m['_classic']==false).map(reciterCard),
  ]);
 });
 Widget reciterCard(Map<String,dynamic> r){
  final ms=(r['moshaf'] as List?)??[];final m=ms.isEmpty?null:Map<String,dynamic>.from(ms.first as Map);final server=(m?['server']??'').toString();final name=(r['_display']??r['name']??'قارئ').toString();
  return Card(color:ink2,margin:const EdgeInsets.only(bottom:8),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16),side:BorderSide(color:gold.withValues(alpha:.16))),child:ExpansionTile(leading:CircleAvatar(backgroundColor:ink3,child:const Icon(Icons.headphones,color:gold)),title:Text(name,style:const TextStyle(color:pale,fontWeight:FontWeight.w600)),subtitle:Text((m?['name']??'تلاوات').toString(),style:const TextStyle(color:Colors.white54,fontSize:11)),children:[if(server.isEmpty)const Padding(padding:EdgeInsets.all(12),child:Text('لا يوجد رابط صوت متاح')),if(server.isNotEmpty)FutureBuilder<List<dynamic>>(future:surahs,builder:(c,s){if(!s.hasData)return const Padding(padding:EdgeInsets.all(12),child:LinearProgressIndicator(color:gold));return Column(children:s.data!.map((raw){final x=Map<String,dynamic>.from(raw as Map);final no=x['number'] as int;final url=server+no.toString().padLeft(3,'0')+'.mp3';return ListTile(dense:true,leading:Text(no.toString(),style:const TextStyle(color:gold)),title:Text(x['name'].toString(),style:const TextStyle(color:Colors.white,fontSize:13)),subtitle:Text(x['numberOfAyahs'].toString()+' آية',style:const TextStyle(color:Colors.white38,fontSize:10)),trailing:const Icon(Icons.play_circle_fill,color:gold),onTap:()=>widget.onPlay(url,name+' — '+x['name'].toString(),album:'تلاوات القرآن الكريم'));}).toList());})]));
 }
 Widget radioTab()=>FutureBuilder<List<dynamic>>(future:radios,builder:(c,s){
  if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator(color:gold));
  if(s.hasError)return retry('تعذر تحميل الإذاعات',()=>setState(()=>radios=load(api+'/radios?language=ar','radios')));
  final list=s.data!.map((x)=>Map<String,dynamic>.from(x as Map)).toList();final cairo=list.where((x)=>(x['name']??'').toString().contains('القاهرة')).toList();
  return ListView(padding:const EdgeInsets.all(14),children:[
   Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),gradient:const LinearGradient(colors:[Color(0xFF284A58),ink2]),border:Border.all(color:gold.withValues(alpha:.5))),child:Column(children:[const Icon(Icons.radio,color:gold,size:38),const SizedBox(height:8),const Text('إذاعة القرآن الكريم من القاهرة',style:TextStyle(color:pale,fontSize:18,fontWeight:FontWeight.bold)),const Text('بث مباشر من المصدر',style:TextStyle(color:Colors.white60,fontSize:11)),const SizedBox(height:12),FilledButton.icon(onPressed:cairo.isNotEmpty?()=>playRadio(cairo.first):()=>widget.onPlay('https://stream.radiojar.com/8s5u5tpdtwzuv','إذاعة القرآن الكريم من القاهرة',album:'إذاعات القرآن',isRadio:true),icon:const Icon(Icons.play_arrow),label:const Text('استمع الآن'))])),
   section('كل الإذاعات','اختر الإذاعة التي تفضلها'),...list.map((r)=>ListTile(leading:const Icon(Icons.podcasts,color:gold),title:Text((r['name']??'إذاعة').toString(),style:const TextStyle(color:Colors.white)),trailing:IconButton(onPressed:()=>playRadio(r),icon:const Icon(Icons.play_circle,color:gold))))
  ]);
 });
 Widget archiveTab(List<(String,String)> items,String heading){
  return ListView(
   padding:const EdgeInsets.all(14),
   children:[
    Text(heading,style:const TextStyle(color:pale,fontSize:17,fontWeight:FontWeight.bold)),
    const SizedBox(height:5),
    const Text('تُعرض الملفات المتاحة من الأرشيف وتُشغّل داخل التطبيق.',style:TextStyle(color:Colors.white54,fontSize:11)),
    const SizedBox(height:12),
    ...items.map((e){
     return Card(
      color:ink2,
      child:ExpansionTile(
       leading:const Icon(Icons.library_music,color:gold),
       title:Text(e.$1,style:const TextStyle(color:pale)),
       subtitle:const Text('تسجيلات أرشيفية',style:TextStyle(color:Colors.white54,fontSize:11)),
       children:[
        FutureBuilder<List<dynamic>>(
         future:archive(e.$2),
         builder:(c,s){
          if(s.connectionState!=ConnectionState.done)return const Padding(padding:EdgeInsets.all(12),child:LinearProgressIndicator(color:gold));
          if(s.hasError)return const Padding(padding:EdgeInsets.all(12),child:Text('الملفات غير متاحة حاليًا'));
          return Column(children:(s.data??[]).map((f){
           final name=(f as Map)['name'].toString();
           final url='https://archive.org/download/'+e.$2+'/'+Uri.encodeComponent(name);
           return ListTile(dense:true,title:Text(name,style:const TextStyle(color:Colors.white,fontSize:12)),trailing:const Icon(Icons.play_arrow,color:gold),onTap:()=>widget.onPlay(url,e.$1+' — '+name,album:heading));
          }).toList());
         },
        ),
       ],
      ),
     );
    }),
   ],
  );
 }
 Widget section(String a,String b)=>Padding(padding:const EdgeInsets.only(bottom:10),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(a,style:const TextStyle(color:pale,fontSize:17,fontWeight:FontWeight.bold)),Text(b,style:const TextStyle(color:Colors.white54,fontSize:11))]));
 Widget retry(String msg,VoidCallback fn)=>Center(child:Column(mainAxisSize:MainAxisSize.min,children:[Text(msg),TextButton(onPressed:fn,child:const Text('إعادة المحاولة'))]));
}

class PrayerScreen extends StatefulWidget{const PrayerScreen({super.key});@override State<PrayerScreen> createState()=>_PrayerScreenState();}
class _PrayerScreenState extends State<PrayerScreen>{
 Future<Map<String,dynamic>>? future;Timer? timer;DateTime now=DateTime.now();String status='';bool alertsEnabled=false;bool changing=false;String selectedMuezzin='abdulbasit';int preAlertMinutes=10;int iqamaDelayMinutes=15;
 @override void initState(){super.initState();future=loadTimes();timer=Timer.periodic(const Duration(seconds:1),(_){if(mounted)setState(()=>now=DateTime.now());});_restoreAlerts();}
 @override void dispose(){timer?.cancel();super.dispose();}
 Future<void> _restoreAlerts()async{
  try{
   await PrayerAlerts.init();
   final prefs=await SharedPreferences.getInstance();
   final saved=prefs.getBool('prayer_alerts_enabled')??false;
   if(!mounted)return;
   setState((){
    alertsEnabled=saved;
    selectedMuezzin=prefs.getString(PrayerAlerts.selectedMuezzinKey)??'abdulbasit';
    preAlertMinutes=prefs.getInt(PrayerAlerts.preAlertKey)??10;
    iqamaDelayMinutes=prefs.getInt(PrayerAlerts.iqamaDelayKey)??15;
   });
   if(saved){final t=await future!;await PrayerAlerts.schedule(t);}
  }catch(e){if(mounted)setState(()=>status='تعذر تهيئة التنبيهات: $e');}
 }
 Future<void> _saveSettings(Map<String,dynamic> times)async{
  try{
   final prefs=await SharedPreferences.getInstance();
   await prefs.setString(PrayerAlerts.selectedMuezzinKey,selectedMuezzin);
   await prefs.setInt(PrayerAlerts.preAlertKey,preAlertMinutes);
   await prefs.setInt(PrayerAlerts.iqamaDelayKey,iqamaDelayMinutes);
   if(alertsEnabled){final n=await PrayerAlerts.schedule(times);if(mounted)setState(()=>status='تم حفظ الإعدادات وتحديث $n تنبيهًا للأيام السبعة القادمة.');}
   else if(mounted)setState(()=>status='تم حفظ إعدادات المؤذن والتنبيهات. فعّل المفتاح لتشغيلها.');
  }catch(e){if(mounted)setState(()=>status='تعذر حفظ الإعدادات: $e');}
 }
 Widget _adhanSettings(Map<String,dynamic> times)=>Container(
  margin:const EdgeInsets.only(top:14),
  padding:const EdgeInsets.all(16),
  decoration:BoxDecoration(color:ink2,borderRadius:BorderRadius.circular(18),border:Border.all(color:gold.withValues(alpha:.28))),
  child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
   const Row(children:[Icon(Icons.tune,color:gold),SizedBox(width:8),Text('إعدادات الأذان والإقامة',style:TextStyle(color:pale,fontWeight:FontWeight.bold,fontSize:15))]),
   const SizedBox(height:12),
   DropdownButtonFormField<String>(
    value:selectedMuezzin,dropdownColor:ink2,decoration:const InputDecoration(labelText:'اختر المؤذن',border:OutlineInputBorder()),
    items:PrayerAlerts.muezzinOptions.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value['name']!))).toList(),
    onChanged:(v){if(v!=null)setState(()=>selectedMuezzin=v);},
   ),
   const SizedBox(height:10),
   DropdownButtonFormField<int>(
    value:preAlertMinutes,dropdownColor:ink2,decoration:const InputDecoration(labelText:'التنبيه قبل الأذان',border:OutlineInputBorder()),
    items:const [0,5,10,15,20].map((v)=>DropdownMenuItem(value:v,child:Text(v==0?'بدون تنبيه مسبق':'قبل الأذان بـ $v دقائق'))).toList(),
    onChanged:(v){if(v!=null)setState(()=>preAlertMinutes=v);},
   ),
   const SizedBox(height:10),
   DropdownButtonFormField<int>(
    value:iqamaDelayMinutes,dropdownColor:ink2,decoration:const InputDecoration(labelText:'تذكير الإقامة بعد الأذان',border:OutlineInputBorder()),
    items:const [0,5,10,15,20,30].map((v)=>DropdownMenuItem(value:v,child:Text(v==0?'بدون تذكير للإقامة':'بعد الأذان بـ $v دقيقة'))).toList(),
    onChanged:(v){if(v!=null)setState(()=>iqamaDelayMinutes=v);},
   ),
   const SizedBox(height:12),
   SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:changing?null:()=>_saveSettings(times),icon:const Icon(Icons.save_outlined),label:const Text('حفظ إعدادات الأذان'))),
  ]),
 );
 Future<Map<String,dynamic>> loadTimes()async{final r=await http.get(Uri.parse('https://api.aladhan.com/v1/timingsByCity?city=Ar%20Rayyan&country=Qatar&method=10')).timeout(const Duration(seconds:20));if(r.statusCode!=200)throw Exception('network');return Map<String,dynamic>.from(jsonDecode(r.body)['data']['timings']);}
 DateTime parse(String v){final p=v.split(' ').first.split(':');return DateTime(now.year,now.month,now.day,int.parse(p[0]),int.parse(p[1]));}
 Future<void> _toggleAlerts(Map<String,dynamic> times,bool enable)async{
  if(changing)return;
  setState(()=>changing=true);
  try{
   if(enable){
    final n=await PrayerAlerts.schedule(times);
    if(!mounted)return;
    setState(()=>alertsEnabled=true);
    setState(()=>status='تم تفعيل الأذان والتنبيهات وجدولة '+n.toString()+' موعدًا خلال الأيام السبعة القادمة.');
   }else{
    await PrayerAlerts.disable();
    if(!mounted)return;
    setState(()=>alertsEnabled=false);
    setState(()=>status='تم إيقاف تنبيهات الأذان.');
   }
  }catch(_){
   if(mounted)setState(()=>status='لم يتم التفعيل. اسمح بإشعارات التطبيق والتنبيهات الدقيقة من إعدادات الهاتف ثم حاول مرة أخرى.');
  }finally{if(mounted)setState(()=>changing=false);}
 }
 @override Widget build(BuildContext context)=>FutureBuilder<Map<String,dynamic>>(future:future,builder:(c,s){
  if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator(color:gold));
  if(s.hasError)return Center(child:TextButton(onPressed:()=>setState(()=>future=loadTimes()),child:const Text('تعذر تحميل المواقيت — إعادة المحاولة')));
  final t=s.data!;const keys=['Fajr','Sunrise','Dhuhr','Asr','Maghrib','Isha'];const names=['الفجر','الشروق','الظهر','العصر','المغرب','العشاء'];final entries=<MapEntry<String,DateTime>>[];
  for(var i=0;i<keys.length;i++){entries.add(MapEntry(names[i],parse(t[keys[i]].toString())));}
  final upcoming=entries.where((e)=>e.key!='الشروق'&&e.value.isAfter(now)).toList();final next=upcoming.isEmpty?MapEntry('الفجر',entries.first.value.add(const Duration(days:1))):upcoming.first;final d=next.value.difference(now);
  return ListView(padding:const EdgeInsets.all(16),children:[
   Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(borderRadius:BorderRadius.circular(24),gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF24465A),ink2,ink]),border:Border.all(color:gold.withValues(alpha:.4))),child:Column(children:[const Text('الصلاة القادمة',style:TextStyle(color:Colors.white60)),const SizedBox(height:6),Text(next.key,style:const TextStyle(color:pale,fontSize:30,fontWeight:FontWeight.bold)),Text(d.inHours.toString().padLeft(2,'0')+':'+(d.inMinutes%60).toString().padLeft(2,'0')+':'+(d.inSeconds%60).toString().padLeft(2,'0'),style:const TextStyle(color:Colors.white,fontSize:35,fontWeight:FontWeight.w300)),const Text('الريان · قطر',style:TextStyle(color:Colors.white54,fontSize:11))])),
   const SizedBox(height:14),...entries.map((e)=>Card(color:ink2,margin:const EdgeInsets.only(bottom:7),child:ListTile(leading:Icon(e.key=='الفجر'?Icons.nightlight_round:e.key=='المغرب'?Icons.wb_twilight:Icons.access_time,color:gold),title:Text(e.key,style:const TextStyle(color:Colors.white)),trailing:Text(e.value.hour.toString().padLeft(2,'0')+':'+e.value.minute.toString().padLeft(2,'0'),style:const TextStyle(color:pale,fontSize:18,fontWeight:FontWeight.bold))))),
   const SizedBox(height:12),
   _adhanSettings(t),
   const SizedBox(height:12),
   Container(decoration:BoxDecoration(color:ink2,borderRadius:BorderRadius.circular(18),border:Border.all(color:gold.withValues(alpha:.32))),child:SwitchListTile(
    value:alertsEnabled,
    onChanged:changing?null:(value)=>_toggleAlerts(t,value),
    activeThumbColor:gold,
    secondary:Icon(alertsEnabled?Icons.notifications_active_rounded:Icons.notifications_off_outlined,color:gold,size:27),
    title:Text(alertsEnabled?'الأذان والتنبيهات مفعّلة':'تفعيل الأذان والتنبيهات',style:const TextStyle(color:pale,fontWeight:FontWeight.bold,fontSize:14)),
    subtitle:Text(changing?'جارٍ تحديث جدول الأذان...':alertsEnabled?'سيتم تنبيهك بمواقيت الصلاة خلال الأيام السبعة القادمة':'فعّل المفتاح للسماح بجدولة الأذان تلقائيًا',style:const TextStyle(color:Colors.white54,fontSize:11)),
   )),
   if(status.isNotEmpty)Padding(padding:const EdgeInsets.all(10),child:Text(status,textAlign:TextAlign.center,style:const TextStyle(color:pale,fontSize:12))),
   const SizedBox(height:18),const QiblaCard(),
   const Padding(padding:EdgeInsets.only(top:14),child:Text('المواقيت وفق طريقة قطر عبر خدمة مواقيت الصلاة، وقد تختلف دقيقة بحسب الجهة الرسمية.',style:TextStyle(color:Colors.white38,fontSize:10),textAlign:TextAlign.center))
  ]);
 });
}

class QiblaCard extends StatelessWidget{const QiblaCard({super.key});@override Widget build(BuildContext context)=>Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:ink2,borderRadius:BorderRadius.circular(20),border:Border.all(color:gold.withValues(alpha:.25))),child:Column(children:[const Text('اتجاه القبلة',style:TextStyle(color:pale,fontWeight:FontWeight.bold)),const SizedBox(height:10),StreamBuilder<CompassEvent>(stream:FlutterCompass.events,builder:(c,s){final h=s.data?.heading;if(h==null)return const Text('البوصلة غير متاحة على هذا الجهاز',style:TextStyle(color:Colors.white54,fontSize:11));return Transform.rotate(angle:(244.5-h)*math.pi/180,child:const Icon(Icons.navigation_rounded,color:gold,size:54));}),const Text('الاتجاه التقريبي للقبلة من الدوحة',style:TextStyle(color:Colors.white54,fontSize:10))]));}

class PrayerAlerts{
 static final plugin=FlutterLocalNotificationsPlugin();
 static const _preferenceKey='prayer_alerts_enabled';
 static const selectedMuezzinKey='selected_adhan_muezzin';
 static const preAlertKey='prayer_pre_alert_minutes';
 static const iqamaDelayKey='prayer_iqama_delay_minutes';
 static Future<void>? _initialization;
 static const Map<String,Map<String,String>> muezzinOptions={
  'abdulbasit':{'name':'عبدالباسط عبدالصمد','sound':'adhan_abdulbasit'},
  'mishary':{'name':'مشاري راشد العفاسي','sound':'adhan_mishary'},
  'yasser':{'name':'ياسر الدوسري','sound':'adhan_yasser'},
 };
 static Future<void> init()=>_initialization??=_initialize();
 static Future<void> _initialize()async{
  tzdata.initializeTimeZones();
  tz.setLocalLocation(tz.getLocation('Asia/Qatar'));
  await plugin.initialize(const InitializationSettings(android:AndroidInitializationSettings('@mipmap/ic_launcher')));
 }
 static Future<bool> isEnabled()async{final p=await SharedPreferences.getInstance();return p.getBool(_preferenceKey)??false;}
 static Future<void> disable()async{
  await init();
  await plugin.cancelAll();
  final p=await SharedPreferences.getInstance();
  await p.setBool(_preferenceKey,false);
 }
 static Future<int> schedule(Map<String,dynamic> todayTimes)async{
  await init();
  final prefs=await SharedPreferences.getInstance();
  final selected=prefs.getString(selectedMuezzinKey)??'abdulbasit';
  final chosen=muezzinOptions[selected]??muezzinOptions['abdulbasit']!;
  final preMinutes=prefs.getInt(preAlertKey)??10;
  final iqamaMinutes=prefs.getInt(iqamaDelayKey)??15;
  final android=plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  final notificationsGranted=await android?.requestNotificationsPermission();
  if(notificationsGranted==false)throw StateError('Notification permission denied');
  final exactGranted=await android?.requestExactAlarmsPermission();
  if(exactGranted==false)throw StateError('Exact alarm permission denied');
  await plugin.cancelAll();
  const keys=['Fajr','Dhuhr','Asr','Maghrib','Isha'];
  const names=['الفجر','الظهر','العصر','المغرب','العشاء'];
  final adhanDetails=NotificationDetails(android:AndroidNotificationDetails(
   'adhan_${selected}_v2','الأذان — ${chosen['name']}',
   channelDescription:'تنبيه الأذان بالصوت المختار',
   importance:Importance.max,priority:Priority.max,playSound:true,
   sound:RawResourceAndroidNotificationSound(chosen['sound']!),
   enableVibration:true,
  ));
  const preDetails=NotificationDetails(android:AndroidNotificationDetails(
   'prayer_prealert_v2','التنبيه قبل الصلاة',
   channelDescription:'تنبيه صامت قبل دخول وقت الصلاة',
   importance:Importance.high,priority:Priority.high,playSound:false,
   enableVibration:true,
  ));
  const iqamaDetails=NotificationDetails(android:AndroidNotificationDetails(
   'prayer_iqama_v2','تذكير الإقامة',
   channelDescription:'تذكير بموعد الإقامة بعد الأذان',
   importance:Importance.high,priority:Priority.high,playSound:false,
   enableVibration:true,
  ));
  final now=DateTime.now();
  var count=0;
  for(var dayOffset=0;dayOffset<7;dayOffset++){
   final day=DateTime(now.year,now.month,now.day).add(Duration(days:dayOffset));
   Map<String,dynamic> timings=todayTimes;
   if(dayOffset>0){
    final date=day.day.toString().padLeft(2,'0')+'-'+day.month.toString().padLeft(2,'0')+'-'+day.year.toString();
    final response=await http.get(Uri.parse('https://api.aladhan.com/v1/timingsByCity/'+date+'?city=Ar%20Rayyan&country=Qatar&method=10')).timeout(const Duration(seconds:20));
    if(response.statusCode!=200)throw StateError('Unable to load prayer times for '+date);
    timings=Map<String,dynamic>.from(jsonDecode(response.body)['data']['timings']);
   }
   for(var i=0;i<keys.length;i++){
    final p=timings[keys[i]].toString().split(' ').first.split(':');
    final scheduled=DateTime(day.year,day.month,day.day,int.parse(p[0]),int.parse(p[1]));
    if(!scheduled.isAfter(now))continue;
    if(preMinutes>0){
     final preTime=scheduled.subtract(Duration(minutes:preMinutes));
     if(preTime.isAfter(now)){
      await plugin.zonedSchedule(1000+dayOffset*10+i,'اقترب موعد صلاة '+names[i],
       'متبقي '+preMinutes.toString()+' دقيقة على الصلاة. استعد للصلاة.',
       tz.TZDateTime.from(preTime,tz.local),preDetails,
       androidScheduleMode:AndroidScheduleMode.exactAllowWhileIdle,
       uiLocalNotificationDateInterpretation:UILocalNotificationDateInterpretation.absoluteTime);
      count++;
     }
    }
    await plugin.zonedSchedule(2000+dayOffset*10+i,'حان الآن وقت صلاة '+names[i],
     'زاد الآخرة — حي على الصلاة · المؤذن: '+chosen['name']!,
     tz.TZDateTime.from(scheduled,tz.local),adhanDetails,
     androidScheduleMode:AndroidScheduleMode.exactAllowWhileIdle,
     uiLocalNotificationDateInterpretation:UILocalNotificationDateInterpretation.absoluteTime);
    count++;
    if(iqamaMinutes>0){
     final iqamaTime=scheduled.add(Duration(minutes:iqamaMinutes));
     await plugin.zonedSchedule(3000+dayOffset*10+i,'تذكير بإقامة صلاة '+names[i],
      'مرّ '+iqamaMinutes.toString()+' دقيقة على الأذان. حان وقت الاستعداد للإقامة.',
      tz.TZDateTime.from(iqamaTime,tz.local),iqamaDetails,
      androidScheduleMode:AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:UILocalNotificationDateInterpretation.absoluteTime);
     count++;
    }
   }
  }
  if(count==0)throw StateError('No upcoming prayer alerts were scheduled');
  await prefs.setBool(_preferenceKey,true);
  return count;
 }
}
class AzkarScreen extends StatefulWidget{const AzkarScreen({super.key});@override State<AzkarScreen> createState()=>_AzkarScreenState();}
class _AzkarScreenState extends State<AzkarScreen>{
 int count=0;String phrase='سبحان الله';static const words=['سبحان الله','الحمد لله','الله أكبر','أستغفر الله','لا إله إلا الله','اللهم صل وسلم على نبينا محمد'];
 static const azkar=[('أذكار الصباح','أصبحنا وأصبح الملك لله، والحمد لله، لا إله إلا الله وحده لا شريك له، له الملك وله الحمد وهو على كل شيء قدير.'),('أذكار المساء','أمسينا وأمسى الملك لله، والحمد لله، لا إله إلا الله وحده لا شريك له، له الملك وله الحمد وهو على كل شيء قدير.'),('سيد الاستغفار','اللهم أنت ربي لا إله إلا أنت، خلقتني وأنا عبدك، وأنا على عهدك ووعدك ما استطعت.'),('دعاء للوالدين','اللهم اغفر للحاج عبدالحميد إبراهيم الغايش وارحمه، وعافه واعف عنه، وأكرم نزله، ووسع مدخله، واجعل قبره روضة من رياض الجنة.')];
 @override Widget build(BuildContext context)=>ListView(padding:const EdgeInsets.all(16),children:[
  const Text('زاد القلب',style:TextStyle(color:pale,fontSize:22,fontWeight:FontWeight.bold)),const Text('أذكار وأدعية وسبحة',style:TextStyle(color:Colors.white54,fontSize:11)),const SizedBox(height:14),
  Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(color:ink2,borderRadius:BorderRadius.circular(22),border:Border.all(color:gold.withValues(alpha:.3))),child:Column(children:[DropdownButton<String>(value:phrase,dropdownColor:ink2,items:words.map((x)=>DropdownMenuItem(value:x,child:Text(x,style:const TextStyle(color:pale)))).toList(),onChanged:(x)=>setState(()=>phrase=x!)),Text(count.toString(),style:const TextStyle(color:Colors.white,fontSize:60,fontWeight:FontWeight.w300)),InkWell(onTap:(){HapticFeedback.selectionClick();setState(()=>count++);},borderRadius:BorderRadius.circular(100),child:Container(width:150,height:150,decoration:BoxDecoration(shape:BoxShape.circle,gradient:const LinearGradient(colors:[Color(0xFF31566A),ink2]),border:Border.all(color:gold,width:3),boxShadow:[BoxShadow(color:gold.withValues(alpha:.12),blurRadius:20)]),child:const Center(child:Text('اذكر الله',style:TextStyle(color:pale,fontSize:20,fontWeight:FontWeight.bold))))),TextButton.icon(onPressed:()=>setState(()=>count=0),icon:const Icon(Icons.refresh),label:const Text('تصفير العداد'))])),
  const SizedBox(height:18),...azkar.map((e)=>Card(color:ink2,child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(e.$1,style:const TextStyle(color:pale,fontWeight:FontWeight.bold,fontSize:16)),const SizedBox(height:8),Text(e.$2,style:const TextStyle(color:Colors.white,height:1.9,fontSize:15))]))))
 ]);
}

class MiniPlayer extends StatelessWidget{
 final AudioPlayer player;final String title;final bool isRadio;const MiniPlayer({super.key,required this.player,required this.title,required this.isRadio});
 @override Widget build(BuildContext context)=>StreamBuilder<PlayerState>(stream:player.playerStateStream,builder:(c,s){if(player.audioSource==null)return const SizedBox.shrink();final playing=s.data?.playing??false;return Container(height:60,padding:const EdgeInsets.symmetric(horizontal:14),decoration:const BoxDecoration(color:Color(0xFF132B3E),border:Border(top:BorderSide(color:gold,width:.5))),child:Row(children:[Icon(isRadio?Icons.radio:Icons.graphic_eq,color:gold),const SizedBox(width:10),Expanded(child:Text(title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:pale,fontSize:12))),IconButton(onPressed:()=>playing?player.pause():player.play(),icon:Icon(playing?Icons.pause_circle_filled:Icons.play_circle_fill,color:gold,size:30)),IconButton(onPressed:()=>player.stop(),icon:const Icon(Icons.close,color:Colors.white54,size:20))]));});
}
