import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:adhan_dart/adhan_dart.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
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
  // Create the player immediately; do not block playback on the optional
  // background-media service starting successfully.
  player=AudioPlayer();
  player.playbackEventStream.listen((event) {}, onError:(Object e, StackTrace st) {
   debugPrint('Audio stream error: $e');
  });
  await player.setVolume(1.0);
  if(mounted)setState(()=>audioReadyState=true);
 }
 @override void dispose(){if(audioReadyState)player.dispose();else audioReady.then((_)=>player.dispose());super.dispose();}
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
   // setUrl is the simplest ExoPlayer path for both MP3 files and live streams.
   await player.setUrl(url,headers:const {'User-Agent':'Mozilla/5.0 ZadAlAkhera/2.2'});
   await player.play();
  }catch(e,st){
   debugPrint('Audio playback failed for $url: $e\n$st');
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر تشغيل الصوت. التفاصيل: $e')));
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

class PrayerTimeService{
 static const double latitude=25.2919;
 static const double longitude=51.4244;
 static String _dateKey(DateTime d)=>'prayer_times_${d.year.toString().padLeft(4,'0')}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
 static String _format(DateTime value){
  final local=value.toLocal();
  return local.hour.toString().padLeft(2,'0')+':'+local.minute.toString().padLeft(2,'0');
 }
 static Map<String,dynamic> calculate(DateTime date){
  final parameters=CalculationMethodParameters.qatar();
  final times=PrayerTimes(
   coordinates:const Coordinates(latitude,longitude),
   date:DateTime(date.year,date.month,date.day),
   calculationParameters:parameters,
  );
  return {
   'Fajr':_format(times.fajr),
   'Sunrise':_format(times.sunrise),
   'Dhuhr':_format(times.dhuhr),
   'Asr':_format(times.asr),
   'Maghrib':_format(times.maghrib),
   'Isha':_format(times.isha),
  };
 }
 static Future<Map<String,dynamic>> loadToday()async{
  final today=DateTime.now();
  final prefs=await SharedPreferences.getInstance();
  final key=_dateKey(today);
  final cached=prefs.getString(key);
  // Return cached or locally calculated timings immediately. Network refresh
  // is deliberately detached so offline startup and prayer scheduling never wait.
  unawaited(_refresh(today));
  if(cached!=null){
   try{return Map<String,dynamic>.from(jsonDecode(cached) as Map);}catch(_){}
  }
  return calculate(today);
 }
 static Future<Map<String,dynamic>> forDate(DateTime date,{required Map<String,dynamic> todayTimes})async{
  final today=DateTime.now();
  if(date.year==today.year&&date.month==today.month&&date.day==today.day)return todayTimes;
  final prefs=await SharedPreferences.getInstance();
  final cached=prefs.getString(_dateKey(date));
  if(cached!=null){try{return Map<String,dynamic>.from(jsonDecode(cached) as Map);}catch(_){}}
  return calculate(date);
 }
 static Future<void> _refresh(DateTime date)async{
  try{
   final d=date.day.toString().padLeft(2,'0')+'-'+date.month.toString().padLeft(2,'0')+'-'+date.year.toString();
   final response=await http.get(Uri.parse('https://api.aladhan.com/v1/timingsByCity/'+d+'?city=Ar%20Rayyan&country=Qatar&method=10')).timeout(const Duration(seconds:5));
   if(response.statusCode!=200)return;
   final timings=Map<String,dynamic>.from(jsonDecode(response.body)['data']['timings'] as Map);
   final prefs=await SharedPreferences.getInstance();
   await prefs.setString(_dateKey(date),jsonEncode(timings));
  }catch(_){}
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
 Future<void> _shareApp() async {
  await SharePlus.instance.share(ShareParams(
   title:'زاد الآخرة',
   subject:'تطبيق زاد الآخرة — صدقة جارية',
   text:'تطبيق زاد الآخرة 🌙\nرفيقٌ إلى الطمأنينة والنور، يضم المصحف الشريف والأذكار ومواقيت الصلاة ومكتبة التلاوات.\nصدقة جارية على روح الحاج عبدالحميد إبراهيم الغايش رحمه الله.\n\nلتحميل التطبيق وآخر إصدار:\nhttps://github.com/Saidelghysh/Zad-Elakhera-Releases/releases/latest',
  ));
 }
 bool _isNewerVersion(String latest,String current){
  List<int> parts(String v)=>v.replaceFirst(RegExp(r'^[vV]'),'').split('+').first.split('.').map((x)=>int.tryParse(x.replaceAll(RegExp(r'[^0-9].*=>PrayerTimeService.loadToday();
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
    Row(children:[Container(width:48,height:48,decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:gold),color:Colors.white.withValues(alpha:.04)),child:const Icon(Icons.nightlight_round,color:gold)),const SizedBox(width:12),const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('زَادُ الآخِرَة',style:TextStyle(color:pale,fontSize:25,fontWeight:FontWeight.bold)),Text('رفيقٌ إلى الطمأنينة والنور',style:TextStyle(color:Colors.white70,fontSize:11))]),const Spacer(),IconButton(tooltip:'مشاركة التطبيق',onPressed:_shareApp,icon:const Icon(Icons.share_rounded,color:gold)),IconButton(tooltip:'التحقق من التحديث',onPressed:_checkForUpdate,icon:const Icon(Icons.system_update_alt_rounded,color:gold)),const Icon(Icons.auto_awesome,color:gold,size:25)]),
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

class MushafScreen extends StatefulWidget{
 const MushafScreen({super.key});
 @override State<MushafScreen> createState()=>_MushafScreenState();
}
class _MushafScreenState extends State<MushafScreen>{
 int page=1;
 int revision=0;
 Future<List<dynamic>>? surahs;

 @override void initState(){
  super.initState();
  surahs=loadSurahs();
  SharedPreferences.getInstance().then((p){
   if(mounted)setState(()=>page=(p.getInt('last_mushaf_page')??1).clamp(1,604).toInt());
  });
 }

 Future<List<dynamic>> loadSurahs() async {
  final r=await http.get(Uri.parse('https://api.alquran.cloud/v1/surah')).timeout(const Duration(seconds:20));
  if(r.statusCode!=200)throw Exception('تعذر تحميل فهرس السور');
  return (jsonDecode(r.body)['data'] as List);
 }

 Future<void> setPage(int value) async {
  final next=value.clamp(1,604).toInt();
  setState(()=>page=next);
  final prefs=await SharedPreferences.getInstance();
  await prefs.setInt('last_mushaf_page',next);
 }

 Future<void> openSurah(int number) async {
  final targetPage=getPageNumber(number,1);
  setState((){page=targetPage;revision++;});
  final prefs=await SharedPreferences.getInstance();
  await prefs.setInt('last_mushaf_page',targetPage);
 }

 void showIndex(){
  final search=TextEditingController();
  showModalBottomSheet(
   context:context,
   isScrollControlled:true,
   backgroundColor:ink2,
   shape:const RoundedRectangleBorder(borderRadius:BorderRadius.vertical(top:Radius.circular(28))),
   builder:(ctx)=>StatefulBuilder(
    builder:(ctx,update)=>SizedBox(
     height:MediaQuery.of(ctx).size.height*.88,
     child:Column(children:[
      const SizedBox(height:12),
      Container(width:42,height:4,decoration:BoxDecoration(color:gold.withValues(alpha:.55),borderRadius:BorderRadius.circular(8))),
      Padding(
       padding:const EdgeInsets.fromLTRB(18,18,18,12),
       child:Column(children:[
        Row(mainAxisAlignment:MainAxisAlignment.center,children:[
         const Icon(Icons.auto_awesome,color:gold,size:19),
         const SizedBox(width:8),
         const Text('فهرس سور القرآن الكريم',style:TextStyle(color:pale,fontSize:20,fontWeight:FontWeight.bold)),
        ]),
        const SizedBox(height:5),
        const Text('114 سورة · اختر السورة للانتقال إلى بدايتها',style:TextStyle(color:Colors.white54,fontSize:11)),
        const SizedBox(height:14),
        TextField(
         controller:search,
         onChanged:(_)=>update((){}),
         style:const TextStyle(color:pale),
         decoration:InputDecoration(
          hintText:'ابحث باسم السورة أو رقمها',
          hintStyle:const TextStyle(color:Colors.white38,fontSize:12),
          prefixIcon:const Icon(Icons.search,color:gold),
          filled:true,fillColor:ink,
          contentPadding:const EdgeInsets.symmetric(vertical:12),
          enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(16),borderSide:BorderSide(color:gold.withValues(alpha:.22))),
          focusedBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(16),borderSide:const BorderSide(color:gold)),
         ),
        ),
       ]),
      ),
      Expanded(
       child:FutureBuilder<List<dynamic>>(
        future:surahs,
        builder:(c,s){
         if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator(color:gold));
         if(s.hasError||!s.hasData)return const Center(child:Text('تعذر تحميل الفهرس. تحقق من الاتصال بالإنترنت.',style:TextStyle(color:pale)));
         final q=search.text.trim().toLowerCase();
         final items=s.data!.where((item){
          final x=item as Map;
          return q.isEmpty||x['name'].toString().contains(q)||x['englishName'].toString().toLowerCase().contains(q)||x['number'].toString()==q;
         }).toList();
         if(items.isEmpty)return const Center(child:Text('لا توجد سورة بهذا الاسم',style:TextStyle(color:pale)));
         return ListView.separated(
          padding:const EdgeInsets.fromLTRB(14,0,14,18),
          itemCount:items.length,
          separatorBuilder:(_,__)=>Divider(height:1,color:gold.withValues(alpha:.10),indent:58),
          itemBuilder:(c,i){
           final x=items[i] as Map;
           final number=x['number'] as int;
           final isMeccan=x['revelationType']=='Meccan';
           return ListTile(
            contentPadding:const EdgeInsets.symmetric(horizontal:8,vertical:2),
            leading:Container(
             width:42,height:42,
             decoration:BoxDecoration(color:ink,borderRadius:BorderRadius.circular(13),border:Border.all(color:gold.withValues(alpha:.45))),
             alignment:Alignment.center,
             child:Text(number.toString(),style:const TextStyle(color:gold,fontSize:13,fontWeight:FontWeight.bold)),
            ),
            title:Text(x['name'].toString(),style:const TextStyle(color:pale,fontWeight:FontWeight.bold,fontSize:16)),
            subtitle:Text('${isMeccan?'مكية':'مدنية'} · ${x['numberOfAyahs']} آية',style:const TextStyle(color:Colors.white54,fontSize:11)),
            trailing:const Icon(Icons.chevron_left,color:gold,size:20),
            onTap:(){Navigator.pop(ctx);openSurah(number);},
           );
          },
         );
        },
       ),
      ),
     ]),
    ),
   ),
  ).whenComplete(search.dispose);
 }

 void jump(){
  final c=TextEditingController(text:page.toString());
  showDialog(
   context:context,
   builder:(ctx)=>AlertDialog(
    backgroundColor:ink2,
    title:const Text('الانتقال إلى صفحة'),
    content:TextField(controller:c,keyboardType:TextInputType.number,decoration:const InputDecoration(hintText:'من 1 إلى 604')),
    actions:[
     TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('إلغاء')),
     FilledButton(
      onPressed:(){
       final v=int.tryParse(c.text);
       if(v!=null&&v>=1&&v<=604){setPage(v).then((_){if(mounted)setState(()=>revision++);});}
       Navigator.pop(ctx);
      },
      child:const Text('انتقال'),
     ),
    ],
   ),
  ).whenComplete(c.dispose);
 }

 @override Widget build(BuildContext context)=>Column(children:[
  Container(
   margin:const EdgeInsets.fromLTRB(14,8,14,10),
   padding:const EdgeInsets.symmetric(horizontal:14,vertical:11),
   decoration:BoxDecoration(
    gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF1B3B50),ink2]),
    borderRadius:BorderRadius.circular(18),
    border:Border.all(color:gold.withValues(alpha:.42)),
    boxShadow:[BoxShadow(color:Colors.black.withValues(alpha:.16),blurRadius:12,offset:const Offset(0,4))],
   ),
   child:Row(children:[
    Container(width:38,height:38,decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:gold.withValues(alpha:.6)),color:gold.withValues(alpha:.10)),child:const Icon(Icons.menu_book_rounded,color:gold,size:21)),
    const SizedBox(width:10),
    const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Text('المصحف الشريف',style:TextStyle(color:pale,fontSize:18,fontWeight:FontWeight.bold)),
     Text('مصحف المدينة المنورة · 604 صفحات',style:TextStyle(color:Colors.white60,fontSize:10)),
    ])),
    IconButton(onPressed:showIndex,tooltip:'فهرس السور',icon:const Icon(Icons.list_alt_rounded,color:gold)),
    IconButton(onPressed:jump,tooltip:'الانتقال إلى صفحة',icon:const Icon(Icons.find_in_page_outlined,color:gold)),
   ]),
  ),
  Expanded(
   child:Container(
    margin:const EdgeInsets.fromLTRB(9,0,9,5),
    padding:const EdgeInsets.all(4),
    decoration:BoxDecoration(
     color:const Color(0xFF102A3A),
     borderRadius:BorderRadius.circular(15),
     border:Border.all(color:gold.withValues(alpha:.72),width:1.2),
     boxShadow:[BoxShadow(color:Colors.black.withValues(alpha:.22),blurRadius:14,offset:const Offset(0,4))],
    ),
    child:Container(
     decoration:BoxDecoration(
      color:paper,
      borderRadius:BorderRadius.circular(10),
      border:Border.all(color:const Color(0xFFB99A58).withValues(alpha:.65)),
     ),
     clipBehavior:Clip.antiAlias,
     child:LayoutBuilder(builder:(pageContext,constraints){
     final media=MediaQuery.of(pageContext);
     return MediaQuery(
      data:media.copyWith(size:Size(constraints.maxWidth,constraints.maxHeight)),
      child:PageviewQuran(
       key:ValueKey(revision),
       initialPageNumber:page,
       onPageChanged:(p){
        setState(()=>page=p);
        SharedPreferences.getInstance().then((x)=>x.setInt('last_mushaf_page',p));
       },
       theme:const QcfThemeData(
        pageBackgroundColor:paper,
        verseTextColor:Color(0xFF28251F),
       ),
      ),
     );
    }),
    ),
   ),
  ),
  Padding(
   padding:const EdgeInsets.fromLTRB(12,3,12,6),
   child:Row(
    mainAxisAlignment:MainAxisAlignment.center,
    children:[
     IconButton(onPressed:page>1?()=>setPage(page-1).then((_){if(mounted)setState(()=>revision++);}):null,icon:const Icon(Icons.chevron_right_rounded,color:gold,size:28)),
     Container(
      padding:const EdgeInsets.symmetric(horizontal:20,vertical:7),
      decoration:BoxDecoration(color:ink2,borderRadius:BorderRadius.circular(20),border:Border.all(color:gold.withValues(alpha:.35))),
      child:Text('صفحة $page من 604',style:const TextStyle(color:pale,fontSize:12,fontWeight:FontWeight.w600)),
     ),
     IconButton(onPressed:page<604?()=>setPage(page+1).then((_){if(mounted)setState(()=>revision++);}):null,icon:const Icon(Icons.chevron_left_rounded,color:gold,size:28)),
    ],
   ),
  ),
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
   const SizedBox(height:8),
   SizedBox(width:double.infinity,child:OutlinedButton.icon(onPressed:changing?null:_testAdhan,icon:const Icon(Icons.volume_up,color:gold),label:const Text('اختبار صوت الأذان'))),
  ]),
 );
 Future<void> _testAdhan()async{
  setState(()=>changing=true);
  try{
   await PrayerAlerts.testAdhan(selectedMuezzin);
   if(mounted)setState(()=>status='تم إرسال إشعار اختبار. تحقق من صوت الإشعار وإعدادات صوت التطبيق في الهاتف.');
  }catch(e){
   if(mounted)setState(()=>status='فشل اختبار صوت الأذان: $e');
  }finally{if(mounted)setState(()=>changing=false);}
 }
 Future<Map<String,dynamic>> loadTimes()=>PrayerTimeService.loadToday();
 DateTime parse(String v){final p=v.split(' ').first.split(':');return DateTime(now.year,now.month,now.day,int.parse(p[0]),int.parse(p[1]));}
 Future<void> _toggleAlerts(Map<String,dynamic> times,bool enable)async{
  if(changing)return;
  setState(()=>changing=true);
  try{
   if(enable){
    // Persist the visible selections before scheduling; otherwise the switch
    // can silently schedule using stale/default preferences.
    final prefs=await SharedPreferences.getInstance();
    await prefs.setString(PrayerAlerts.selectedMuezzinKey,selectedMuezzin);
    await prefs.setInt(PrayerAlerts.preAlertKey,preAlertMinutes);
    await prefs.setInt(PrayerAlerts.iqamaDelayKey,iqamaDelayMinutes);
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
  }catch(e){
   debugPrint('Prayer alert activation failed: $e');
   if(mounted)setState(()=>status='تعذر التفعيل: '+e.toString()+' — راجع أذونات الإشعارات والتنبيهات الدقيقة في إعدادات الهاتف.');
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
 static Future<void> testAdhan(String selected)async{
  await init();
  final chosen=muezzinOptions[selected]??muezzinOptions['abdulbasit']!;
  final android=plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  final granted=await android?.requestNotificationsPermission();
  if(granted==false)throw StateError('إذن الإشعارات غير مسموح به من إعدادات الهاتف');
  final details=NotificationDetails(android:AndroidNotificationDetails(
   'adhan_${selected}_v4','الأذان — ${chosen['name']}',
   channelDescription:'اختبار صوت الأذان المختار',
   importance:Importance.max,priority:Priority.max,playSound:true,
   sound:RawResourceAndroidNotificationSound(chosen['sound']!),
   enableVibration:true,
  ));
  await plugin.show(9901,'اختبار الأذان','المؤذن المختار: ${chosen['name']}',details);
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
  // Android may return null while the exact-alarm settings screen is opening
  // or on devices where the permission is unavailable. Never interpret null
  // as permission granted: verify the actual capability after requesting it.
  var exactGranted=await android?.canScheduleExactNotifications();
  if(exactGranted!=true){
   await android?.requestExactAlarmsPermission();
   exactGranted=await android?.canScheduleExactNotifications();
  }
  // Notifications must still be scheduled when exact-alarm access is denied.
  // Inexact alarms may be delayed by Android, but must not make activation fail.
  final scheduleMode=exactGranted==true
      ?AndroidScheduleMode.exactAllowWhileIdle
      :AndroidScheduleMode.inexactAllowWhileIdle;
  await plugin.cancelAll();
  const keys=['Fajr','Dhuhr','Asr','Maghrib','Isha'];
  const names=['الفجر','الظهر','العصر','المغرب','العشاء'];
  final adhanDetails=NotificationDetails(android:AndroidNotificationDetails(
   'adhan_${selected}_v4','الأذان — ${chosen['name']}',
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
    timings=await PrayerTimeService.forDate(day,todayTimes:todayTimes);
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
       androidScheduleMode:scheduleMode,
       uiLocalNotificationDateInterpretation:UILocalNotificationDateInterpretation.absoluteTime);
      count++;
     }
    }
    await plugin.zonedSchedule(2000+dayOffset*10+i,'حان الآن وقت صلاة '+names[i],
     'زاد الآخرة — حي على الصلاة · المؤذن: '+chosen['name']!,
     tz.TZDateTime.from(scheduled,tz.local),adhanDetails,
     androidScheduleMode:scheduleMode,
     uiLocalNotificationDateInterpretation:UILocalNotificationDateInterpretation.absoluteTime);
    count++;
    if(iqamaMinutes>0){
     final iqamaTime=scheduled.add(Duration(minutes:iqamaMinutes));
     await plugin.zonedSchedule(3000+dayOffset*10+i,'تذكير بإقامة صلاة '+names[i],
      'مرّ '+iqamaMinutes.toString()+' دقيقة على الأذان. حان وقت الاستعداد للإقامة.',
      tz.TZDateTime.from(iqamaTime,tz.local),iqamaDetails,
      androidScheduleMode:scheduleMode,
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
),'').trim())??0).toList();
  final a=parts(latest),b=parts(current);
  for(var i=0;i<3;i++){final x=i<a.length?a[i]:0,y=i<b.length?b[i]:0;if(x!=y)return x>y;}
  return false;
 }
 Future<void> _checkForUpdate() async {
  try{
   final response=await http.get(Uri.parse('https://api.github.com/repos/Saidelghysh/Zad-Elakhera-Releases/releases/latest'),headers:const {'Accept':'application/vnd.github+json'}).timeout(const Duration(seconds:8));
   if(response.statusCode!=200)throw Exception('تعذر الوصول إلى صفحة الإصدارات');
   final release=Map<String,dynamic>.from(jsonDecode(response.body) as Map);
   final latest=(release['tag_name']??'').toString();
   if(latest.isEmpty)throw Exception('لا يوجد إصدار منشور بعد');
   if(!_isNewerVersion(latest,'2.3.0')){
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('أنت تستخدم أحدث إصدار من زاد الآخرة.')));
    return;
   }
   final assets=(release['assets'] as List? ?? const []).whereType<Map>();
   final apk=assets.cast<Map>().where((x)=>(x['name']??'').toString().toLowerCase().endsWith('.apk')).toList();
   final download=(apk.isNotEmpty?apk.first['browser_download_url']:release['html_url'])?.toString()??'';
   if(!mounted)return;
   showDialog(context:context,builder:(ctx)=>AlertDialog(
    backgroundColor:ink2,
    title:const Text('يتوفر تحديث جديد',style:TextStyle(color:pale)),
    content:Text('الإصدار المتاح: $latest\nيمكنك تنزيله وتثبيته مع الاحتفاظ ببياناتك إذا كان التوقيع متوافقًا.',style:const TextStyle(color:Colors.white70,height:1.6)),
    actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('لاحقًا')),FilledButton.icon(onPressed:(){Navigator.pop(ctx);if(download.isNotEmpty)launchUrl(Uri.parse(download),mode:LaunchMode.externalApplication);},icon:const Icon(Icons.download),label:const Text('تنزيل التحديث'))],
   ));
  }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر التحقق من التحديث الآن. حاول عند توفر الإنترنت.')));}
 }
 Future<Map<String,dynamic>> _loadPrayerTimes()=>PrayerTimeService.loadToday();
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
    Row(children:[Container(width:48,height:48,decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:gold),color:Colors.white.withValues(alpha:.04)),child:const Icon(Icons.nightlight_round,color:gold)),const SizedBox(width:12),const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('زَادُ الآخِرَة',style:TextStyle(color:pale,fontSize:25,fontWeight:FontWeight.bold)),Text('رفيقٌ إلى الطمأنينة والنور',style:TextStyle(color:Colors.white70,fontSize:11))]),const Spacer(),IconButton(tooltip:'مشاركة التطبيق',onPressed:_shareApp,icon:const Icon(Icons.share_rounded,color:gold)),IconButton(tooltip:'التحقق من التحديث',onPressed:_checkForUpdate,icon:const Icon(Icons.system_update_alt_rounded,color:gold)),const Icon(Icons.auto_awesome,color:gold,size:25)]),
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

class MushafScreen extends StatefulWidget{
 const MushafScreen({super.key});
 @override State<MushafScreen> createState()=>_MushafScreenState();
}
class _MushafScreenState extends State<MushafScreen>{
 int page=1;
 int revision=0;
 Future<List<dynamic>>? surahs;

 @override void initState(){
  super.initState();
  surahs=loadSurahs();
  SharedPreferences.getInstance().then((p){
   if(mounted)setState(()=>page=(p.getInt('last_mushaf_page')??1).clamp(1,604).toInt());
  });
 }

 Future<List<dynamic>> loadSurahs() async {
  final r=await http.get(Uri.parse('https://api.alquran.cloud/v1/surah')).timeout(const Duration(seconds:20));
  if(r.statusCode!=200)throw Exception('تعذر تحميل فهرس السور');
  return (jsonDecode(r.body)['data'] as List);
 }

 Future<void> setPage(int value) async {
  final next=value.clamp(1,604).toInt();
  setState(()=>page=next);
  final prefs=await SharedPreferences.getInstance();
  await prefs.setInt('last_mushaf_page',next);
 }

 Future<void> openSurah(int number) async {
  final targetPage=getPageNumber(number,1);
  setState((){page=targetPage;revision++;});
  final prefs=await SharedPreferences.getInstance();
  await prefs.setInt('last_mushaf_page',targetPage);
 }

 void showIndex(){
  final search=TextEditingController();
  showModalBottomSheet(
   context:context,
   isScrollControlled:true,
   backgroundColor:ink2,
   shape:const RoundedRectangleBorder(borderRadius:BorderRadius.vertical(top:Radius.circular(28))),
   builder:(ctx)=>StatefulBuilder(
    builder:(ctx,update)=>SizedBox(
     height:MediaQuery.of(ctx).size.height*.88,
     child:Column(children:[
      const SizedBox(height:12),
      Container(width:42,height:4,decoration:BoxDecoration(color:gold.withValues(alpha:.55),borderRadius:BorderRadius.circular(8))),
      Padding(
       padding:const EdgeInsets.fromLTRB(18,18,18,12),
       child:Column(children:[
        Row(mainAxisAlignment:MainAxisAlignment.center,children:[
         const Icon(Icons.auto_awesome,color:gold,size:19),
         const SizedBox(width:8),
         const Text('فهرس سور القرآن الكريم',style:TextStyle(color:pale,fontSize:20,fontWeight:FontWeight.bold)),
        ]),
        const SizedBox(height:5),
        const Text('114 سورة · اختر السورة للانتقال إلى بدايتها',style:TextStyle(color:Colors.white54,fontSize:11)),
        const SizedBox(height:14),
        TextField(
         controller:search,
         onChanged:(_)=>update((){}),
         style:const TextStyle(color:pale),
         decoration:InputDecoration(
          hintText:'ابحث باسم السورة أو رقمها',
          hintStyle:const TextStyle(color:Colors.white38,fontSize:12),
          prefixIcon:const Icon(Icons.search,color:gold),
          filled:true,fillColor:ink,
          contentPadding:const EdgeInsets.symmetric(vertical:12),
          enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(16),borderSide:BorderSide(color:gold.withValues(alpha:.22))),
          focusedBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(16),borderSide:const BorderSide(color:gold)),
         ),
        ),
       ]),
      ),
      Expanded(
       child:FutureBuilder<List<dynamic>>(
        future:surahs,
        builder:(c,s){
         if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator(color:gold));
         if(s.hasError||!s.hasData)return const Center(child:Text('تعذر تحميل الفهرس. تحقق من الاتصال بالإنترنت.',style:TextStyle(color:pale)));
         final q=search.text.trim().toLowerCase();
         final items=s.data!.where((item){
          final x=item as Map;
          return q.isEmpty||x['name'].toString().contains(q)||x['englishName'].toString().toLowerCase().contains(q)||x['number'].toString()==q;
         }).toList();
         if(items.isEmpty)return const Center(child:Text('لا توجد سورة بهذا الاسم',style:TextStyle(color:pale)));
         return ListView.separated(
          padding:const EdgeInsets.fromLTRB(14,0,14,18),
          itemCount:items.length,
          separatorBuilder:(_,__)=>Divider(height:1,color:gold.withValues(alpha:.10),indent:58),
          itemBuilder:(c,i){
           final x=items[i] as Map;
           final number=x['number'] as int;
           final isMeccan=x['revelationType']=='Meccan';
           return ListTile(
            contentPadding:const EdgeInsets.symmetric(horizontal:8,vertical:2),
            leading:Container(
             width:42,height:42,
             decoration:BoxDecoration(color:ink,borderRadius:BorderRadius.circular(13),border:Border.all(color:gold.withValues(alpha:.45))),
             alignment:Alignment.center,
             child:Text(number.toString(),style:const TextStyle(color:gold,fontSize:13,fontWeight:FontWeight.bold)),
            ),
            title:Text(x['name'].toString(),style:const TextStyle(color:pale,fontWeight:FontWeight.bold,fontSize:16)),
            subtitle:Text('${isMeccan?'مكية':'مدنية'} · ${x['numberOfAyahs']} آية',style:const TextStyle(color:Colors.white54,fontSize:11)),
            trailing:const Icon(Icons.chevron_left,color:gold,size:20),
            onTap:(){Navigator.pop(ctx);openSurah(number);},
           );
          },
         );
        },
       ),
      ),
     ]),
    ),
   ),
  ).whenComplete(search.dispose);
 }

 void jump(){
  final c=TextEditingController(text:page.toString());
  showDialog(
   context:context,
   builder:(ctx)=>AlertDialog(
    backgroundColor:ink2,
    title:const Text('الانتقال إلى صفحة'),
    content:TextField(controller:c,keyboardType:TextInputType.number,decoration:const InputDecoration(hintText:'من 1 إلى 604')),
    actions:[
     TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('إلغاء')),
     FilledButton(
      onPressed:(){
       final v=int.tryParse(c.text);
       if(v!=null&&v>=1&&v<=604){setPage(v).then((_){if(mounted)setState(()=>revision++);});}
       Navigator.pop(ctx);
      },
      child:const Text('انتقال'),
     ),
    ],
   ),
  ).whenComplete(c.dispose);
 }

 @override Widget build(BuildContext context)=>Column(children:[
  Container(
   margin:const EdgeInsets.fromLTRB(14,8,14,10),
   padding:const EdgeInsets.symmetric(horizontal:14,vertical:11),
   decoration:BoxDecoration(
    gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF1B3B50),ink2]),
    borderRadius:BorderRadius.circular(18),
    border:Border.all(color:gold.withValues(alpha:.42)),
    boxShadow:[BoxShadow(color:Colors.black.withValues(alpha:.16),blurRadius:12,offset:const Offset(0,4))],
   ),
   child:Row(children:[
    Container(width:38,height:38,decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:gold.withValues(alpha:.6)),color:gold.withValues(alpha:.10)),child:const Icon(Icons.menu_book_rounded,color:gold,size:21)),
    const SizedBox(width:10),
    const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Text('المصحف الشريف',style:TextStyle(color:pale,fontSize:18,fontWeight:FontWeight.bold)),
     Text('مصحف المدينة المنورة · 604 صفحات',style:TextStyle(color:Colors.white60,fontSize:10)),
    ])),
    IconButton(onPressed:showIndex,tooltip:'فهرس السور',icon:const Icon(Icons.list_alt_rounded,color:gold)),
    IconButton(onPressed:jump,tooltip:'الانتقال إلى صفحة',icon:const Icon(Icons.find_in_page_outlined,color:gold)),
   ]),
  ),
  Expanded(
   child:Container(
    margin:const EdgeInsets.fromLTRB(9,0,9,5),
    padding:const EdgeInsets.all(4),
    decoration:BoxDecoration(
     color:const Color(0xFF102A3A),
     borderRadius:BorderRadius.circular(15),
     border:Border.all(color:gold.withValues(alpha:.72),width:1.2),
     boxShadow:[BoxShadow(color:Colors.black.withValues(alpha:.22),blurRadius:14,offset:const Offset(0,4))],
    ),
    child:Container(
     decoration:BoxDecoration(
      color:paper,
      borderRadius:BorderRadius.circular(10),
      border:Border.all(color:const Color(0xFFB99A58).withValues(alpha:.65)),
     ),
     clipBehavior:Clip.antiAlias,
     child:LayoutBuilder(builder:(pageContext,constraints){
     final media=MediaQuery.of(pageContext);
     return MediaQuery(
      data:media.copyWith(size:Size(constraints.maxWidth,constraints.maxHeight)),
      child:PageviewQuran(
       key:ValueKey(revision),
       initialPageNumber:page,
       onPageChanged:(p){
        setState(()=>page=p);
        SharedPreferences.getInstance().then((x)=>x.setInt('last_mushaf_page',p));
       },
       theme:const QcfThemeData(
        pageBackgroundColor:paper,
        verseTextColor:Color(0xFF28251F),
       ),
      ),
     );
    }),
    ),
   ),
  ),
  Padding(
   padding:const EdgeInsets.fromLTRB(12,3,12,6),
   child:Row(
    mainAxisAlignment:MainAxisAlignment.center,
    children:[
     IconButton(onPressed:page>1?()=>setPage(page-1).then((_){if(mounted)setState(()=>revision++);}):null,icon:const Icon(Icons.chevron_right_rounded,color:gold,size:28)),
     Container(
      padding:const EdgeInsets.symmetric(horizontal:20,vertical:7),
      decoration:BoxDecoration(color:ink2,borderRadius:BorderRadius.circular(20),border:Border.all(color:gold.withValues(alpha:.35))),
      child:Text('صفحة $page من 604',style:const TextStyle(color:pale,fontSize:12,fontWeight:FontWeight.w600)),
     ),
     IconButton(onPressed:page<604?()=>setPage(page+1).then((_){if(mounted)setState(()=>revision++);}):null,icon:const Icon(Icons.chevron_left_rounded,color:gold,size:28)),
    ],
   ),
  ),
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
   const SizedBox(height:8),
   SizedBox(width:double.infinity,child:OutlinedButton.icon(onPressed:changing?null:_testAdhan,icon:const Icon(Icons.volume_up,color:gold),label:const Text('اختبار صوت الأذان'))),
  ]),
 );
 Future<void> _testAdhan()async{
  setState(()=>changing=true);
  try{
   await PrayerAlerts.testAdhan(selectedMuezzin);
   if(mounted)setState(()=>status='تم إرسال إشعار اختبار. تحقق من صوت الإشعار وإعدادات صوت التطبيق في الهاتف.');
  }catch(e){
   if(mounted)setState(()=>status='فشل اختبار صوت الأذان: $e');
  }finally{if(mounted)setState(()=>changing=false);}
 }
 Future<Map<String,dynamic>> loadTimes()async{final r=await http.get(Uri.parse('https://api.aladhan.com/v1/timingsByCity?city=Ar%20Rayyan&country=Qatar&method=10')).timeout(const Duration(seconds:20));if(r.statusCode!=200)throw Exception('network');return Map<String,dynamic>.from(jsonDecode(r.body)['data']['timings']);}
 DateTime parse(String v){final p=v.split(' ').first.split(':');return DateTime(now.year,now.month,now.day,int.parse(p[0]),int.parse(p[1]));}
 Future<void> _toggleAlerts(Map<String,dynamic> times,bool enable)async{
  if(changing)return;
  setState(()=>changing=true);
  try{
   if(enable){
    // Persist the visible selections before scheduling; otherwise the switch
    // can silently schedule using stale/default preferences.
    final prefs=await SharedPreferences.getInstance();
    await prefs.setString(PrayerAlerts.selectedMuezzinKey,selectedMuezzin);
    await prefs.setInt(PrayerAlerts.preAlertKey,preAlertMinutes);
    await prefs.setInt(PrayerAlerts.iqamaDelayKey,iqamaDelayMinutes);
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
  }catch(e){
   debugPrint('Prayer alert activation failed: $e');
   if(mounted)setState(()=>status='تعذر التفعيل: '+e.toString()+' — راجع أذونات الإشعارات والتنبيهات الدقيقة في إعدادات الهاتف.');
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
 static Future<void> testAdhan(String selected)async{
  await init();
  final chosen=muezzinOptions[selected]??muezzinOptions['abdulbasit']!;
  final android=plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  final granted=await android?.requestNotificationsPermission();
  if(granted==false)throw StateError('إذن الإشعارات غير مسموح به من إعدادات الهاتف');
  final details=NotificationDetails(android:AndroidNotificationDetails(
   'adhan_${selected}_v4','الأذان — ${chosen['name']}',
   channelDescription:'اختبار صوت الأذان المختار',
   importance:Importance.max,priority:Priority.max,playSound:true,
   sound:RawResourceAndroidNotificationSound(chosen['sound']!),
   enableVibration:true,
  ));
  await plugin.show(9901,'اختبار الأذان','المؤذن المختار: ${chosen['name']}',details);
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
  // Android may return null while the exact-alarm settings screen is opening
  // or on devices where the permission is unavailable. Never interpret null
  // as permission granted: verify the actual capability after requesting it.
  var exactGranted=await android?.canScheduleExactNotifications();
  if(exactGranted!=true){
   await android?.requestExactAlarmsPermission();
   exactGranted=await android?.canScheduleExactNotifications();
  }
  // Notifications must still be scheduled when exact-alarm access is denied.
  // Inexact alarms may be delayed by Android, but must not make activation fail.
  final scheduleMode=exactGranted==true
      ?AndroidScheduleMode.exactAllowWhileIdle
      :AndroidScheduleMode.inexactAllowWhileIdle;
  await plugin.cancelAll();
  const keys=['Fajr','Dhuhr','Asr','Maghrib','Isha'];
  const names=['الفجر','الظهر','العصر','المغرب','العشاء'];
  final adhanDetails=NotificationDetails(android:AndroidNotificationDetails(
   'adhan_${selected}_v4','الأذان — ${chosen['name']}',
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
       androidScheduleMode:scheduleMode,
       uiLocalNotificationDateInterpretation:UILocalNotificationDateInterpretation.absoluteTime);
      count++;
     }
    }
    await plugin.zonedSchedule(2000+dayOffset*10+i,'حان الآن وقت صلاة '+names[i],
     'زاد الآخرة — حي على الصلاة · المؤذن: '+chosen['name']!,
     tz.TZDateTime.from(scheduled,tz.local),adhanDetails,
     androidScheduleMode:scheduleMode,
     uiLocalNotificationDateInterpretation:UILocalNotificationDateInterpretation.absoluteTime);
    count++;
    if(iqamaMinutes>0){
     final iqamaTime=scheduled.add(Duration(minutes:iqamaMinutes));
     await plugin.zonedSchedule(3000+dayOffset*10+i,'تذكير بإقامة صلاة '+names[i],
      'مرّ '+iqamaMinutes.toString()+' دقيقة على الأذان. حان وقت الاستعداد للإقامة.',
      tz.TZDateTime.from(iqamaTime,tz.local),iqamaDetails,
      androidScheduleMode:scheduleMode,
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
