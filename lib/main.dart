import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:background_downloader/background_downloader.dart';
import 'package:adhan_dart/adhan_dart.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:qcf_quran/qcf_quran.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_compass/flutter_compass.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:workmanager/workmanager.dart';
import 'logo_data.dart';

const ink=Color(0xFF04231A), ink2=Color(0xFF073B2A), ink3=Color(0xFF0B4F36);
const gold=Color(0xFFD6B46A), pale=Color(0xFFF0DDAA), paper=Color(0xFFF7F0E2);
const api='https://www.mp3quran.net/api/v3';
final zadLogoBytes=base64Decode(zadLogoPngBase64);
Widget zadLogo(double size)=>ClipRRect(borderRadius:BorderRadius.circular(size*0.22),child:Image.memory(zadLogoBytes,width:size,height:size,fit:BoxFit.cover));

const zadUpdateTask='zad_update_check';
bool zadIsNewerVersion(String latest,String current){
 List<int> parts(String v)=>v.replaceFirst(RegExp(r'^[vV]'),'').split('+').first.split('.').map((x)=>int.tryParse(x.replaceAll(RegExp(r'[^0-9].*$'),'').trim())??0).toList();
 final a=parts(latest),b=parts(current);
 for(var i=0;i<3;i++){final x=i<a.length?a[i]:0,y=i<b.length?b[i]:0;if(x!=y)return x>y;}
 return false;
}
// Background/periodic update check: no server needed, GitHub latest release is
// the source of truth. Silent on errors, one notification per new version.
Future<void> zadCheckUpdateAndNotify({bool throttle=false})async{
 try{
  final prefs=await SharedPreferences.getInstance();
  final nowMs=DateTime.now().millisecondsSinceEpoch;
  if(throttle){
   final last=prefs.getInt('update_last_check_ms')??0;
   if(nowMs-last<6*60*60*1000)return;
  }
  await prefs.setInt('update_last_check_ms',nowMs);
  final response=await http.get(Uri.parse('https://api.github.com/repos/Saidelghysh/Zad-Elakhera-Releases/releases/latest'),headers:const {'Accept':'application/vnd.github+json'}).timeout(const Duration(seconds:15));
  if(response.statusCode!=200)return;
  final release=Map<String,dynamic>.from(jsonDecode(response.body) as Map);
  final latest=(release['tag_name']??'').toString();
  if(latest.isEmpty)return;
  final installed=await PackageInfo.fromPlatform();
  if(!zadIsNewerVersion(latest,installed.version))return;
  if(prefs.getString('update_last_notified_version')==latest)return;
  final plugin=FlutterLocalNotificationsPlugin();
  await plugin.initialize(const InitializationSettings(android:AndroidInitializationSettings('@mipmap/ic_launcher_zad')));
  const details=NotificationDetails(android:AndroidNotificationDetails(
   'app_updates','تحديثات التطبيق',
   channelDescription:'إشعار عند توفر إصدار جديد من زاد الآخرة',
   importance:Importance.high,priority:Priority.high,playSound:true,
   styleInformation:BigTextStyleInformation('صدر إصدار جديد من تطبيق زاد الآخرة. اضغط هنا لتنزيل التحديث وتثبيته.'),
  ));
  await plugin.show(8801,'تحديث جديد لزاد الآخرة','الإصدار $latest متاح الآن — اضغط للتنزيل والتثبيت',details,payload:'zad_update');
  await prefs.setString('update_last_notified_version',latest);
 }catch(e){
  debugPrint('Update check failed silently: $e');
 }
}
@pragma('vm:entry-point')
void zadUpdateCallbackDispatcher(){
 Workmanager().executeTask((task,inputData)async{
  if(task==zadUpdateTask)await zadCheckUpdateAndNotify();
  return true;
 });
}

Future<void> main() async {
 WidgetsFlutterBinding.ensureInitialized();
 // Background audio: foreground media service + notification so live radio
 // and recitations keep playing when the app is minimized.
 try {
  await JustAudioBackground.init(
   androidNotificationChannelId:'com.saidelghysh.zad_elakhera.audio',
   androidNotificationChannelName:'زاد الآخرة — الصوت',
   androidNotificationOngoing:true,
   androidNotificationIcon:'mipmap/ic_launcher_zad',
   androidStopForegroundOnPause:true,
  ).timeout(const Duration(seconds:5));
 } catch (e) {
  debugPrint('Background audio init failed: $e');
 }
 try {
  await Workmanager().initialize(zadUpdateCallbackDispatcher);
  await Workmanager().registerPeriodicTask(
   'zad-update-check-periodic',zadUpdateTask,
   frequency:const Duration(hours:12),
   initialDelay:const Duration(minutes:15),
   constraints:Constraints(networkType:NetworkType.connected),
   existingWorkPolicy:ExistingPeriodicWorkPolicy.keep,
   backoffPolicy:BackoffPolicy.linear,
   backoffPolicyDelay:const Duration(minutes:30),
  );
 } catch (e) {
  debugPrint('Update background check registration failed: $e');
 }
 runApp(const ZadApp());
}

class ZadApp extends StatefulWidget {const ZadApp({super.key});@override State<ZadApp> createState()=>_ZadAppState();}
class _ZadAppState extends State<ZadApp>{
 late final AudioPlayer player;
 late final Future<void> audioReady;
 bool audioReadyState=false;
 int tab=0;String title='';String subtitle='';bool radio=false;
 String _curUrl='';bool _wantPlay=false;bool _wasPlaying=false;int _retryCount=0;Timer? _retryTimer;Timer? _stallTimer;
 @override void initState(){super.initState();audioReady=_initializeAudio();_playStartupVerse();}
 Future<void> _playStartupVerse()async{
  try{
   final prefs=await SharedPreferences.getInstance();
   if(!(prefs.getBool('startup_verse_enabled')??true))return;
   await Future.delayed(const Duration(seconds:1));
   if(!mounted||_curUrl.isNotEmpty)return;
   // Al-Ahzab 56 complete, Saad Al-Ghamdi (everyayah exact-verse file, verified).
   await play('https://everyayah.com/data/Ghamadi_40kbps/033056.mp3','إِنَّ اللَّهَ وَمَلَائِكَتَهُ يُصَلُّونَ عَلَى النَّبِيِّ ۚ يَا أَيُّهَا الَّذِينَ آمَنُوا صَلُّوا عَلَيْهِ وَسَلِّمُوا تَسْلِيمًا',album:'الأحزاب 56 — سعد الغامدي',silentFail:true);
  }catch(e){debugPrint('Startup verse skipped: $e');}
 }
 Future<void> _initializeAudio() async {
  // Create the player immediately; do not block playback on the optional
  // background-media service starting successfully.
  player=AudioPlayer(audioLoadConfiguration:const AudioLoadConfiguration(
   androidLoadControl:AndroidLoadControl(
    minBufferDuration:Duration(seconds:60),
    maxBufferDuration:Duration(seconds:120),
    bufferForPlaybackDuration:Duration(seconds:5),
    bufferForPlaybackAfterRebufferDuration:Duration(seconds:10),
    prioritizeTimeOverSizeThresholds:true,
   ),
   darwinLoadControl:DarwinLoadControl(preferredForwardBufferDuration:Duration(seconds:60)),
  ));
  player.playbackEventStream.listen((event) {}, onError:(Object e, StackTrace st) {
   debugPrint('Audio stream error: $e');
   _scheduleReconnect();
  });
  player.playerStateStream.listen((state){
   final wasPlaying=_wasPlaying;_wasPlaying=state.playing;
   if(state.processingState==ProcessingState.ready){
    _retryCount=0;_stallTimer?.cancel();
    if(!state.playing&&wasPlaying){_wantPlay=false;_retryTimer?.cancel();}
   } else if(state.playing&&state.processingState==ProcessingState.buffering){
    // Stall watchdog: a live stream stuck buffering is reconnected fresh
    // (new redirect token) instead of cutting forever.
    _stallTimer?.cancel();
    _stallTimer=Timer(const Duration(seconds:25),_scheduleReconnect);
   } else if(state.processingState==ProcessingState.completed&&radio&&_wantPlay){
    _scheduleReconnect();
   } else if(state.processingState==ProcessingState.idle&&!state.playing){
    _stallTimer?.cancel();
   }
  });
  await player.setVolume(1.0);
  if(mounted)setState(()=>audioReadyState=true);
 }
 @override void dispose(){_retryTimer?.cancel();_stallTimer?.cancel();if(audioReadyState)player.dispose();else audioReady.then((_)=>player.dispose());super.dispose();}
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
 Future<void> play(String url,String name,{String album='زاد الآخرة',bool isRadio=false,bool silentFail=false})async{
  _retryTimer?.cancel();_stallTimer?.cancel();_retryCount=0;
  _curUrl=url;radio=isRadio;title=name;subtitle=album;_wantPlay=true;
  if(mounted)setState((){});
  await _loadAndPlay(first:true,silentFail:silentFail);
 }
 Future<void> _loadAndPlay({bool first=false,bool silentFail=false})async{
  try{
   await audioReady;
   await player.stop();
   await player.setVolume(1.0);
   await player.setAudioSource(AudioSource.uri(Uri.parse(_curUrl),
    headers:const {'User-Agent':'Mozilla/5.0 ZadAlAkhera/2.3','Icy-MetaData':'1'},
    tag:MediaItem(id:_curUrl,title:title,album:subtitle,artist:'زاد الآخرة',displayTitle:title,displaySubtitle:subtitle)));
   await player.play();
  }catch(e,st){
   debugPrint('Audio playback failed for $_curUrl: $e\n$st');
   if(radio&&_wantPlay){_scheduleReconnect();}
   else if(first&&!silentFail&&mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر تشغيل الصوت. التفاصيل: $e')));
  }
 }
 void _scheduleReconnect(){
  if(!radio||!_wantPlay||_curUrl.isEmpty)return;
  if(_retryTimer?.isActive??false)return;
  _retryCount++;
  final delay=Duration(seconds:math.min(30,2<<math.min(_retryCount,4)));
  debugPrint('Radio reconnect #$_retryCount in ${delay.inSeconds}s');
  _retryTimer=Timer(delay,(){if(_wantPlay&&radio)_loadAndPlay();});
 }
 @override Widget build(BuildContext context){
  final pages=[HomeScreen(go:(i)=>setState(()=>tab=i),onRadio:playCairoRadio),MushafScreen(onHome:()=>setState(()=>tab=0)),AudioScreen(onPlay:play),PrayerScreen(),const AzkarScreen()];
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
     if(audioReadyState)MiniPlayer(player:player,title:title,subtitle:subtitle,isRadio:radio),
    ])),
    bottomNavigationBar:tab==1?null:NavigationBar(
     height:66,
     backgroundColor:const Color(0xFF052A1F),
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
 static const double fallbackLatitude=25.2919;
 static const double fallbackLongitude=51.4244;
 static double latitude=fallbackLatitude;
 static double longitude=fallbackLongitude;
 static String locationLabel='قطر (موقع افتراضي)';
 static bool usingDeviceLocation=false;
 static bool _checkedLocationThisSession=false;
 static String _dateKey(DateTime d)=>'prayer_times_${latitude.toStringAsFixed(3)}_${longitude.toStringAsFixed(3)}_${d.year.toString().padLeft(4,'0')}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
 static String _format(DateTime value){
  final local=value.toLocal();
  return local.hour.toString().padLeft(2,'0')+':'+local.minute.toString().padLeft(2,'0');
 }
 static Future<void> _loadSavedLocation()async{
  final prefs=await SharedPreferences.getInstance();
  latitude=prefs.getDouble('prayer_latitude')??fallbackLatitude;
  longitude=prefs.getDouble('prayer_longitude')??fallbackLongitude;
  locationLabel=prefs.getString('prayer_location_label')??'قطر (موقع افتراضي)';
  usingDeviceLocation=prefs.getBool('prayer_device_location')??false;
 }
 static Future<void> ensureLocation({bool force=false})async{
  await _loadSavedLocation();
  if(!force && _checkedLocationThisSession)return;
  try{
   if(!await Geolocator.isLocationServiceEnabled())return;
   var permission=await Geolocator.checkPermission();
   if(permission==LocationPermission.denied)permission=await Geolocator.requestPermission();
   if(permission==LocationPermission.denied || permission==LocationPermission.deniedForever || permission==LocationPermission.unableToDetermine)return;
   final position=await Geolocator.getCurrentPosition(
    locationSettings:const LocationSettings(accuracy:LocationAccuracy.medium,timeLimit:Duration(seconds:12)),
   );
   latitude=position.latitude;
   longitude=position.longitude;
   usingDeviceLocation=true;
   if(latitude>=24.4 && latitude<=26.3 && longitude>=50.5 && longitude<=51.8){
    locationLabel='قطر · موقعك الحالي';
   }else if(latitude>=22.0 && latitude<=32.0 && longitude>=24.0 && longitude<=37.0){
    locationLabel='مصر · موقعك الحالي';
   }else if(latitude>=16.0 && latitude<=33.0 && longitude>=34.0 && longitude<=56.0){
    locationLabel='السعودية/الخليج · موقعك الحالي';
   }else{
    locationLabel='موقعك الحالي';
   }
   final prefs=await SharedPreferences.getInstance();
   await prefs.setDouble('prayer_latitude',latitude);
   await prefs.setDouble('prayer_longitude',longitude);
   await prefs.setString('prayer_location_label',locationLabel);
   await prefs.setBool('prayer_device_location',true);
  }catch(e){
   debugPrint('Location lookup failed; using saved coordinates: $e');
  }finally{
   _checkedLocationThisSession=true;
  }
 }
 static Map<String,dynamic> calculate(DateTime date){
  final parameters=(latitude>=24.4 && latitude<=26.3 && longitude>=50.5 && longitude<=51.8)
      ?CalculationMethodParameters.qatar()
      :(latitude>=22.0 && latitude<=32.0 && longitude>=24.0 && longitude<=37.0)
       ?CalculationMethodParameters.egyptian()
       :(latitude>=16.0 && latitude<=33.0 && longitude>=34.0 && longitude<=56.0)
        ?CalculationMethodParameters.ummAlQura()
        :CalculationMethodParameters.muslimWorldLeague();
  final times=PrayerTimes(
   coordinates:Coordinates(latitude,longitude),
   date:DateTime(date.year,date.month,date.day),
   calculationParameters:parameters,
  );
  return {'Fajr':_format(times.fajr),'Sunrise':_format(times.sunrise),'Dhuhr':_format(times.dhuhr),'Asr':_format(times.asr),'Maghrib':_format(times.maghrib),'Isha':_format(times.isha)};
 }
 static Future<Map<String,dynamic>> loadToday()async{
  await ensureLocation();
  final today=DateTime.now();
  final prefs=await SharedPreferences.getInstance();
  final cached=prefs.getString(_dateKey(today));
  if(cached!=null){try{return Map<String,dynamic>.from(jsonDecode(cached) as Map);}catch(_){}}
  final timings=calculate(today);
  await prefs.setString(_dateKey(today),jsonEncode(timings));
  return timings;
 }
 static Future<Map<String,dynamic>> forDate(DateTime date,{required Map<String,dynamic> todayTimes})async{
  await ensureLocation();
  final today=DateTime.now();
  if(date.year==today.year&&date.month==today.month&&date.day==today.day)return todayTimes;
  final prefs=await SharedPreferences.getInstance();
  final cached=prefs.getString(_dateKey(date));
  if(cached!=null){try{return Map<String,dynamic>.from(jsonDecode(cached) as Map);}catch(_){}}
  final timings=calculate(date);
  await prefs.setString(_dateKey(date),jsonEncode(timings));
  return timings;
 }
 static Future<Map<String,dynamic>> refreshForCurrentLocation()async{
  await ensureLocation(force:true);
  final prefs=await SharedPreferences.getInstance();
  final keys=prefs.getKeys().where((k)=>k.startsWith('prayer_times_')).toList();
  for(final key in keys){await prefs.remove(key);}
  return loadToday();
 }
}
class HomeScreen extends StatefulWidget{
 final ValueChanged<int> go;
 final Future<void> Function() onRadio;
 const HomeScreen({super.key,required this.go,required this.onRadio});
 @override State<HomeScreen> createState()=>_HomeScreenState();
}
class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver{
 Future<Map<String,dynamic>>? prayerTimes;
 Timer? clock;
 DateTime now=DateTime.now();
 @override void initState(){super.initState();prayerTimes=_loadPrayerTimes();clock=Timer.periodic(const Duration(seconds:1),(_){if(mounted)setState(()=>now=DateTime.now());});WidgetsBinding.instance.addObserver(this);
  if(!kDebugMode)Future.delayed(const Duration(seconds:3),()async{
   if(!mounted)return;
   // Ask once for notification permission so update alerts can reach the user.
   try{
    await PrayerAlerts.init();
    final android=PrayerAlerts.plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
    final launch=await PrayerAlerts.plugin.getNotificationAppLaunchDetails();
    if(launch?.didNotificationLaunchApp==true&&launch?.notificationResponse?.payload=='zad_update'){
     if(mounted)_checkForUpdate();
     return;
    }
   }catch(e){debugPrint('Notification permission request failed: $e');}
   if(mounted)_checkForUpdate(silent:true);
  });}
 @override void didChangeAppLifecycleState(AppLifecycleState state){
  if(state==AppLifecycleState.resumed&&!kDebugMode){
   zadCheckUpdateAndNotify(throttle:true);
  }
 }
 @override void dispose(){WidgetsBinding.instance.removeObserver(this);clock?.cancel();super.dispose();}
 Future<void> _shareApp() async {
  await SharePlus.instance.share(ShareParams(
   title:'زاد الآخرة',
   subject:'تطبيق زاد الآخرة — صدقة جارية',
   text:'تطبيق زاد الآخرة 🌙\nرفيقٌ إلى الطمأنينة والنور، يضم المصحف الشريف والأذكار ومواقيت الصلاة ومكتبة التلاوات.\nصدقة جارية على روح الحاج عبدالحميد إبراهيم الغايش رحمه الله.\n\nلتحميل التطبيق مباشرة (آخر إصدار):\nhttps://github.com/Saidelghysh/Zad-Elakhera-Releases/releases/latest/download/app-release.apk',
  ));
 }
 bool _isNewerVersion(String latest,String current)=>zadIsNewerVersion(latest,current);
 Future<void> _checkForUpdate({bool silent=false}) async {
  try{
   final response=await http.get(Uri.parse('https://api.github.com/repos/Saidelghysh/Zad-Elakhera-Releases/releases/latest'),headers:const {'Accept':'application/vnd.github+json'}).timeout(const Duration(seconds:12));
   if(response.statusCode!=200)throw Exception('تعذر الوصول إلى صفحة الإصدارات');
   final release=Map<String,dynamic>.from(jsonDecode(response.body) as Map);
   final latest=(release['tag_name']??'').toString();
   if(latest.isEmpty)throw Exception('لا يوجد إصدار منشور بعد');
   final installed=await PackageInfo.fromPlatform();
   if(!_isNewerVersion(latest,installed.version)){
    if(mounted&&!silent)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('أنت تستخدم أحدث إصدار من زاد الآخرة.')));
    return;
   }
   final assets=(release['assets'] as List? ?? const []).whereType<Map>().toList();
   final apk=assets.where((x)=>(x['name']??'').toString()=='app-release.apk').toList();
   if(apk.isEmpty)apk.addAll(assets.where((x)=>(x['name']??'').toString().toLowerCase().endsWith('.apk')));
   if(apk.isEmpty)throw Exception('ملف التحديث غير موجود في الإصدار المنشور');
   final download=(apk.first['browser_download_url']??'').toString();
   if(download.isEmpty)throw Exception('رابط ملف التحديث غير صالح');
   if(!mounted)return;
   showDialog(context:context,builder:(ctx)=>AlertDialog(
    backgroundColor:ink2,
    title:const Text('يتوفر تحديث جديد',style:TextStyle(color:pale)),
    content:Text('الإصدار المتاح: $latest\nاضغط «تحديث الآن» وسيتم التنزيل داخل التطبيق مباشرة مع شريط تقدم، ثم تظهر شاشة تثبيت أندرويد — بدون متصفح وبدون البحث عن ملفات. بياناتك وإعداداتك ستظل محفوظة.\n\nملحوظة: لو حصلت مشكلة في التحديث، رجاءً حذف التطبيق وتنزيله مرة أخرى.',style:const TextStyle(color:Colors.white70,height:1.6)),
    actions:[
     TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('لاحقًا')),
     FilledButton.icon(onPressed:(){Navigator.pop(ctx);_downloadAndInstallUpdate(download,latest);},icon:const Icon(Icons.system_update_alt),label:const Text('تحديث الآن')),
    ],
   ));
  }catch(e){
   if(mounted&&!silent)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر التحقق من التحديث: $e')));
  }
 }
 Future<void> _installDownloadedApk(String path,String version)async{
  final result=await OpenFilex.open(path,type:'application/vnd.android.package-archive');
  if(!mounted||result.type==ResultType.done)return;
  showDialog(context:context,builder:(ctx)=>AlertDialog(
   backgroundColor:ink2,
   title:const Text('السماح بالتثبيت',style:TextStyle(color:pale)),
   content:Text('اكتمل تنزيل التحديث $version داخل التطبيق، لكن أندرويد يحتاج إذنك للتثبيت.\n\nإذا ظهرت شاشة «تثبيت تطبيقات غير معروفة» فعّل السماح لتطبيق زاد الآخرة، ثم ارجع واضغط «تثبيت الآن» — لن يتم التنزيل مرة أخرى.\n\nملحوظة: لو حصلت مشكلة في التحديث، رجاءً حذف التطبيق وتنزيله مرة أخرى.',style:const TextStyle(color:Colors.white70,height:1.6)),
   actions:[
    TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('لاحقًا')),
    TextButton.icon(onPressed:(){launchUrl(Uri.parse('https://github.com/Saidelghysh/Zad-Elakhera-Releases/releases/latest/download/app-release.apk'),mode:LaunchMode.externalApplication);},icon:const Icon(Icons.download_rounded),label:const Text('تنزيل من الرابط الثابت')),
    FilledButton.icon(onPressed:(){Navigator.pop(ctx);_installDownloadedApk(path,version);},icon:const Icon(Icons.system_update_alt),label:const Text('تثبيت الآن')),
   ],
  ));
 }
 Future<void> _downloadAndInstallUpdate(String url,String version) async {
  // Reuse an already-downloaded APK for this version: no re-download, no browser.
  try{
   final prefs=await SharedPreferences.getInstance();
   final savedPath=prefs.getString('update_downloaded_path');
   if(prefs.getString('update_downloaded_version')==version&&savedPath!=null){
    final saved=File(savedPath);
    if(await saved.exists()&&await saved.length()>1024*1024){
     await _installDownloadedApk(savedPath,version);
     return;
    }
   }
  }catch(e){debugPrint('Saved update check failed: $e');}
  Transfer? activeTransfer;
  var dialogOpen=true;
  try{
   await FileDownloader().start(autoCleanDatabase:true);
   FileDownloader().configureNotification(
    running:const TaskNotification('زاد الآخرة','جارٍ تنزيل التحديث: {filename}'),
    complete:const TaskNotification('زاد الآخرة','اكتمل تنزيل {filename} — افتح التطبيق للتثبيت'),
    error:const TaskNotification('زاد الآخرة','تعذر تنزيل التحديث'),
    progressBar:true,
   );
   final safeVersion=version.replaceAll(RegExp(r'[^0-9.]'),'');
   final task=DownloadTask(
    url:url,
    filename:'zad-elakhera-$safeVersion.apk',
    directory:'updates',
    baseDirectory:BaseDirectory.applicationSupport,
    displayName:'تحديث زاد الآخرة $version',
    retries:3,
    allowPause:true,
    updates:Updates.statusAndProgress,
    transferHints:{TransferHint.userInitiated,TransferHint.largeFile},
   );
   activeTransfer=await FileDownloader().transfers.start(task);
   final transfer=activeTransfer;
   if(!mounted)return;
   showDialog(context:context,barrierDismissible:false,builder:(ctx)=>PopScope(
    canPop:false,
    child:AlertDialog(
     backgroundColor:ink2,
     title:const Text('تنزيل تحديث زاد الآخرة',style:TextStyle(color:pale)),
     content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('جارٍ التنزيل داخل التطبيق مباشرة، ويستمر حتى لو انتقلت إلى تطبيق آخر. عند الاكتمال ستظهر شاشة التثبيت تلقائيًا.',style:TextStyle(color:Colors.white70,height:1.5)),
      const SizedBox(height:14),
      ValueListenableBuilder<double?>(valueListenable:transfer.progressNotifier,builder:(c,v,_)=>Column(children:[
       LinearProgressIndicator(value:(v??0)==0?null:v,color:gold,backgroundColor:ink3),
       const SizedBox(height:8),
       Align(alignment:Alignment.centerLeft,child:Text('${((v??0)*100).toStringAsFixed(0)}%',style:const TextStyle(color:pale,fontSize:12))),
      ])),
      const SizedBox(height:8),
      const Text('ستصلك أيضًا رسالة عند اكتمال التنزيل.',style:TextStyle(color:Colors.white54,fontSize:11)),
     ]),
    ),
   ));
   final file=await transfer.file;
   if(!await file.exists()||await file.length()<1024*1024)throw Exception('ملف التحديث غير مكتمل');
   if(dialogOpen&&mounted){Navigator.of(context,rootNavigator:true).pop();dialogOpen=false;}
   final prefs=await SharedPreferences.getInstance();
   await prefs.setString('update_downloaded_path',file.path);
   await prefs.setString('update_downloaded_version',version);
   await _installDownloadedApk(file.path,version);
  }catch(e){
   if(dialogOpen&&mounted){Navigator.of(context,rootNavigator:true).pop();dialogOpen=false;}
   if(mounted)showDialog(context:context,builder:(ctx)=>AlertDialog(
     backgroundColor:ink2,
     title:const Text('تعذر إتمام التحديث',style:TextStyle(color:pale)),
     content:const Text('حدثت مشكلة أثناء تنزيل التحديث داخل التطبيق.\n\nملحوظة: لو حصلت مشكلة في التحديث، رجاءً حذف التطبيق وتنزيله مرة أخرى.',style:TextStyle(color:Colors.white70,height:1.6)),
     actions:[
      TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('إغلاق')),
      FilledButton.icon(onPressed:(){Navigator.pop(ctx);launchUrl(Uri.parse('https://github.com/Saidelghysh/Zad-Elakhera-Releases/releases/latest/download/app-release.apk'),mode:LaunchMode.externalApplication);},icon:const Icon(Icons.download_rounded),label:const Text('تنزيل من الرابط الثابت')),
     ],
    ));
  }
 }
 void _showSettings()async{
  final prefs=await SharedPreferences.getInstance();
  var startupVerse=prefs.getBool('startup_verse_enabled')??true;
  if(!mounted)return;
  showModalBottomSheet(context:context,backgroundColor:ink2,shape:const RoundedRectangleBorder(borderRadius:BorderRadius.vertical(top:Radius.circular(28))),builder:(ctx)=>Padding(padding:const EdgeInsets.fromLTRB(18,18,18,28),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
   const Row(children:[Icon(Icons.settings,color:gold),SizedBox(width:8),Text('إعدادات التطبيق',style:TextStyle(color:pale,fontSize:19,fontWeight:FontWeight.bold))]),
   const SizedBox(height:14),
   ListTile(leading:const Icon(Icons.system_update_alt_rounded,color:gold),title:const Text('التحقق من التحديث',style:TextStyle(color:pale)),subtitle:const Text('تنزيل أحدث إصدار داخل التطبيق',style:TextStyle(color:Colors.white54,fontSize:11)),onTap:(){Navigator.pop(ctx);_checkForUpdate();}),
   ListTile(leading:const Icon(Icons.share_rounded,color:gold),title:const Text('نشر التطبيق ومشاركته',style:TextStyle(color:pale)),subtitle:const Text('شارك رابط التحميل صدقة جارية',style:TextStyle(color:Colors.white54,fontSize:11)),onTap:(){Navigator.pop(ctx);_shareApp();}),
   ListTile(leading:const Icon(Icons.my_location,color:gold),title:const Text('تحديد الموقع',style:TextStyle(color:pale)),subtitle:Text(PrayerTimeService.locationLabel,style:const TextStyle(color:Colors.white54,fontSize:11)),onTap:()async{Navigator.pop(ctx);await PrayerTimeService.ensureLocation(force:true);if(mounted){setState((){});ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('الموقع الحالي: ${PrayerTimeService.locationLabel}')));}}),
   StatefulBuilder(builder:(ctx,setSheetState)=>SwitchListTile(
    secondary:const Icon(Icons.play_circle_outline,color:gold),
    title:const Text('آية بدء التشغيل',style:TextStyle(color:pale)),
    subtitle:const Text('تشغيل آية الصلاة على النبي ﷺ بصوت سعد الغامدي عند فتح التطبيق',style:TextStyle(color:Colors.white54,fontSize:11)),
    value:startupVerse,activeThumbColor:gold,
    onChanged:(v)async{startupVerse=v;setSheetState((){});await prefs.setBool('startup_verse_enabled',v);},
   )),
   ListTile(leading:const Icon(Icons.info_outline_rounded,color:gold),title:const Text('حول التطبيق',style:TextStyle(color:pale)),subtitle:const Text('الإصدار والصدقة الجارية',style:TextStyle(color:Colors.white54,fontSize:11)),onTap:(){Navigator.pop(ctx);_showAbout();}),
  ])));
 }
 void _showAbout(){
  showAboutDialog(
   context:context,
   applicationName:'زاد الآخرة',
   applicationVersion:'2.3.20',
   applicationIcon:zadLogo(52),
   applicationLegalese:'صدقة جارية على روح الحاج عبدالحميد إبراهيم الغايش رحمه الله.',
   children:const [
    SizedBox(height:12),
    Text('تطبيق إيماني يضم المصحف الشريف ومواقيت الصلاة والأذكار والمكتبة الصوتية.'),
    SizedBox(height:12),
    Text('إعداد وتطوير: Said Elghysh',style:TextStyle(fontWeight:FontWeight.bold)),
    SizedBox(height:6),
    Text('نسأل الله القبول والنفع والأجر لكل من ساهم في نشره.'),
   ],
  );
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
     gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF0A4A33),ink2]),
    ),
    child:Row(children:[
     Container(width:48,height:48,decoration:BoxDecoration(shape:BoxShape.circle,color:gold.withValues(alpha:.13),border:Border.all(color:gold.withValues(alpha:.4))),child:const Icon(Icons.notifications_active_outlined,color:gold,size:25)),
     const SizedBox(width:13),
     Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('الصلاة القادمة',style:TextStyle(color:Colors.white60,fontSize:11)),
      Text(next.key,style:const TextStyle(color:pale,fontSize:19,fontWeight:FontWeight.bold)),
      Text(PrayerTimeService.locationLabel,style:const TextStyle(color:Colors.white38,fontSize:10)),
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
  SliverToBoxAdapter(child:Container(padding:const EdgeInsets.fromLTRB(22,24,22,28),decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF0D5C3F),ink,Color(0xFF031A12)]),borderRadius:BorderRadius.vertical(bottom:Radius.circular(34))),child:Stack(children:[
   Positioned(left:-20,top:-22,child:Icon(Icons.mosque_rounded,size:180,color:gold.withValues(alpha:.06))),
   Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Row(children:[Container(padding:const EdgeInsets.all(2),decoration:BoxDecoration(borderRadius:BorderRadius.circular(13),border:Border.all(color:gold)),child:zadLogo(44)),const SizedBox(width:10),const Expanded(child:FittedBox(fit:BoxFit.scaleDown,alignment:AlignmentDirectional.centerStart,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('زَادُ الآخِرَة',style:TextStyle(color:pale,fontSize:25,fontWeight:FontWeight.bold)),Text('رفيقٌ إلى الطمأنينة والنور',style:TextStyle(color:Colors.white70,fontSize:11))]))),IconButton(tooltip:'مشاركة التطبيق',onPressed:_shareApp,padding:const EdgeInsets.all(4),constraints:const BoxConstraints(minWidth:36,minHeight:36),icon:const Icon(Icons.share_rounded,color:gold)),IconButton(tooltip:'التحقق من التحديث',onPressed:_checkForUpdate,padding:const EdgeInsets.all(4),constraints:const BoxConstraints(minWidth:36,minHeight:36),icon:const Icon(Icons.system_update_alt_rounded,color:gold)),IconButton(tooltip:'حول التطبيق',onPressed:_showAbout,padding:const EdgeInsets.all(4),constraints:const BoxConstraints(minWidth:36,minHeight:36),icon:const Icon(Icons.info_outline_rounded,color:gold)),IconButton(tooltip:'إعدادات التطبيق',onPressed:_showSettings,padding:const EdgeInsets.all(4),constraints:const BoxConstraints(minWidth:36,minHeight:36),icon:const Icon(Icons.settings,color:gold))]),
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
   HomeTile(icon:Icons.access_time_filled,title:'مواقيت الصلاة',sub:'حسب موقعك الجغرافي',tap:()=>widget.go(3)),
   HomeTile(icon:Icons.auto_awesome,title:'الأذكار والأدعية',sub:'ورد يومي وسبحة',tap:()=>widget.go(4)),
   HomeTile(icon:Icons.explore_rounded,title:'اتجاه القبلة',sub:'بوصلة مباشرة',tap:()=>widget.go(3))
  ])),
  SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.all(20),child:Container(padding:const EdgeInsets.all(17),decoration:BoxDecoration(color:ink2,borderRadius:BorderRadius.circular(20),border:Border.all(color:gold.withValues(alpha:.28))),child:const Row(children:[Icon(Icons.auto_awesome,color:gold,size:24),SizedBox(width:12),Expanded(child:Text('اللهم اجعل القرآن ربيع قلوبنا ونور صدورنا وجلاء أحزاننا',style:TextStyle(color:pale,height:1.8,fontSize:13)))]))))
 ]);
}

class HomeTile extends StatelessWidget{
 final IconData icon;final String title,sub;final VoidCallback tap;final bool featured;
 const HomeTile({super.key,required this.icon,required this.title,required this.sub,required this.tap,this.featured=false});
 @override Widget build(BuildContext context)=>Material(color:ink2,borderRadius:BorderRadius.circular(20),child:InkWell(onTap:tap,borderRadius:BorderRadius.circular(20),child:Container(padding:const EdgeInsets.all(15),decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),border:Border.all(color:featured?gold.withValues(alpha:.7):Colors.white.withValues(alpha:.08)),gradient:LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:featured?[const Color(0xFF0E5A3E),ink2]:[const Color(0xFF083E2C),ink2])),child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Container(width:44,height:44,decoration:BoxDecoration(shape:BoxShape.circle,color:gold.withValues(alpha:.12),border:Border.all(color:gold.withValues(alpha:.4))),child:Icon(icon,color:gold,size:24)),Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:const TextStyle(color:pale,fontWeight:FontWeight.bold,fontSize:14)),const SizedBox(height:4),Text(sub,style:const TextStyle(color:Colors.white54,fontSize:10))])]))));
}

class MushafScreen extends StatefulWidget{
 final VoidCallback? onHome;
 const MushafScreen({super.key,this.onHome});
 @override State<MushafScreen> createState()=>_MushafScreenState();
}
class _MushafScreenState extends State<MushafScreen>{
 int page=1;
 int revision=0;
 int surahNumber=1;
 String surahName='سورة الفاتحة';
 int surahStart=1;
 int surahEnd=1;
 bool full=false;
 int? bookmark;
 String? reminderTime;
 PageController? _pageCtl;
 int _ctlRevision=-1;
 Future<List<dynamic>>? surahs;
 static const surahNames=['سورة الفاتحة','سورة البقرة','سورة آل عمران','سورة النساء','سورة المائدة','سورة الأنعام','سورة الأعراف','سورة الأنفال','سورة التوبة','سورة يونس','سورة هود','سورة يوسف','سورة الرعد','سورة إبراهيم','سورة الحجر','سورة النحل','سورة الإسراء','سورة الكهف','سورة مريم','سورة طه','سورة الأنبياء','سورة الحج','سورة المؤمنون','سورة النور','سورة الفرقان','سورة الشعراء','سورة النمل','سورة القصص','سورة العنكبوت','سورة الروم','سورة لقمان','سورة السجدة','سورة الأحزاب','سورة سبأ','سورة فاطر','سورة يس','سورة الصافات','سورة ص','سورة الزمر','سورة غافر','سورة فصلت','سورة الشورى','سورة الزخرف','سورة الدخان','سورة الجاثية','سورة الأحقاف','سورة محمد','سورة الفتح','سورة الحجرات','سورة ق','سورة الذاريات','سورة الطور','سورة النجم','سورة القمر','سورة الرحمن','سورة الواقعة','سورة الحديد','سورة المجادلة','سورة الحشر','سورة الممتحنة','سورة الصف','سورة الجمعة','سورة المنافقون','سورة التغابن','سورة الطلاق','سورة التحريم','سورة الملك','سورة القلم','سورة الحاقة','سورة المعارج','سورة نوح','سورة الجن','سورة المزمل','سورة المدثر','سورة القيامة','سورة الإنسان','سورة المرسلات','سورة النبأ','سورة النازعات','سورة عبس','سورة التكوير','سورة الانفطار','سورة المطففين','سورة الانشقاق','سورة البروج','سورة الطارق','سورة الأعلى','سورة الغاشية','سورة الفجر','سورة البلد','سورة الشمس','سورة الليل','سورة الضحى','سورة الشرح','سورة التين','سورة العلق','سورة القدر','سورة البينة','سورة الزلزلة','سورة العاديات','سورة القارعة','سورة التكاثر','سورة العصر','سورة الهمزة','سورة الفيل','سورة قريش','سورة الماعون','سورة الكوثر','سورة الكافرون','سورة النصر','سورة المسد','سورة الإخلاص','سورة الفلق','سورة الناس'];

 @override void initState(){
  super.initState();
  surahs=loadSurahs();
  SharedPreferences.getInstance().then((p){
   if(!mounted)return;
   setState((){
    page=(p.getInt('last_mushaf_page')??1).clamp(1,604).toInt();
    bookmark=p.getInt('mushaf_bookmark_page');
    reminderTime=p.getString('mushaf_reminder_time');
    syncSurahFromPage(page);
    revision++;
   });
  });
 }
 @override void dispose(){_pageCtl?.dispose();super.dispose();}

 Future<List<dynamic>> loadSurahs() async {
  final r=await http.get(Uri.parse('https://api.alquran.cloud/v1/surah')).timeout(const Duration(seconds:20));
  if(r.statusCode!=200)throw Exception('تعذر تحميل فهرس السور');
  return (jsonDecode(r.body)['data'] as List);
 }

 void setSurahRange(int number){
  surahNumber=number.clamp(1,114).toInt();
  surahStart=getPageNumber(surahNumber,1);
  if(surahNumber>=114){surahEnd=604;}
  else{
   final nextStart=getPageNumber(surahNumber+1,1);
   // If the next surah starts at the top of its first page, this surah
   // ended on the previous page; otherwise they share that page.
   var firstOnNext=surahNumber+1;
   try{firstOnNext=int.parse(getPageData(nextStart).first['surah'].toString());}catch(_){}
   surahEnd=firstOnNext==surahNumber+1?nextStart-1:nextStart;
  }
  if(surahEnd<surahStart)surahEnd=surahStart;
  surahName=surahNames[surahNumber-1];
 }
 void syncSurahFromPage(int p){
  try{setSurahRange(int.parse(getPageData(p).first['surah'].toString()));}catch(_){}
 }
 Future<void> savePage(int v) async {
  final prefs=await SharedPreferences.getInstance();
  await prefs.setInt('last_mushaf_page',v);
 }
 void goToPage(int value){
  final next=value.clamp(1,604).toInt();
  setState((){page=next;syncSurahFromPage(next);revision++;});
  savePage(next);
 }
 void onPageSwiped(int index){
  final next=index+1;
  if(next==page)return;
  setState((){page=next;syncSurahFromPage(next);});
  savePage(next);
 }
 Future<void> openSurah(int number,[String? name]) async {
  final targetPage=getPageNumber(number,1);
  setState((){setSurahRange(number);if(name!=null)surahName=name;page=targetPage;revision++;});
  savePage(targetPage);
 }
 Future<void> saveBookmark() async {
  final prefs=await SharedPreferences.getInstance();
  await prefs.setInt('mushaf_bookmark_page',page);
  if(mounted){setState(()=>bookmark=page);ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تم حفظ مرجعك عند صفحة $page')));}
 }
 void goBookmark(){final b=bookmark;if(b!=null)goToPage(b);}
 Future<void> setReminder() async {
  final picked=await showTimePicker(context:context,initialTime:const TimeOfDay(hour:20,minute:0),helpText:'تذكير يومي بالتلاوة');
  if(picked==null)return;
  await PrayerAlerts.init();
  final android=PrayerAlerts.plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  final granted=await android?.requestNotificationsPermission();
  if(granted==false){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('إذن الإشعارات غير مسموح به')));return;}
  final now=tz.TZDateTime.now(tz.local);
  var when=tz.TZDateTime(tz.local,now.year,now.month,now.day,picked.hour,picked.minute);
  if(when.isBefore(now))when=when.add(const Duration(days:1));
  const details=NotificationDetails(android:AndroidNotificationDetails('reading_reminder','تذكير التلاوة',channelDescription:'تذكير يومي بمواصلة قراءة المصحف',importance:Importance.high,priority:Priority.high));
  await PrayerAlerts.plugin.zonedSchedule(7777,'زاد الآخرة','حان وقت وردك من القرآن، مرجعك محفوظ في التطبيق',when,details,androidScheduleMode:AndroidScheduleMode.inexactAllowWhileIdle,matchDateTimeComponents:DateTimeComponents.time,uiLocalNotificationDateInterpretation:UILocalNotificationDateInterpretation.absoluteTime);
  final label=picked.format(context);
  final prefs=await SharedPreferences.getInstance();
  await prefs.setString('mushaf_reminder_time',label);
  if(mounted){setState(()=>reminderTime=label);ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('سيصلك تذكير يومي بالتلاوة الساعة $label')));}
 }
 static const hizbStarts=[[1,1],[2,75],[2,142],[2,203],[2,253],[3,15],[3,93],[3,171],[4,24],[4,88],[4,148],[5,27],[5,82],[6,36],[6,111],[7,1],[7,88],[7,171],[8,41],[9,34],[9,93],[10,26],[11,6],[11,84],[12,53],[13,19],[15,1],[16,51],[17,1],[17,99],[18,75],[20,1],[21,1],[22,1],[23,1],[24,21],[25,21],[26,111],[27,56],[28,51],[29,46],[31,22],[33,31],[34,24],[36,28],[37,145],[39,32],[40,41],[41,47],[43,24],[46,1],[48,18],[51,31],[55,1],[58,1],[62,1],[67,1],[72,1],[78,1],[87,1]];
 int get juzNumber{
  try{final r=getPageData(page).first;return getJuzNumber(int.parse(r['surah'].toString()),int.parse(r['start'].toString()));}catch(_){return 1;}
 }
 int get hizbNumber{
  var h=1;
  try{
   final r=getPageData(page).first;
   final surah=int.parse(r['surah'].toString()),verse=int.parse(r['start'].toString());
   for(var i=0;i<hizbStarts.length;i++){
    final st=hizbStarts[i];
    if(surah>st[0]||(surah==st[0]&&verse>=st[1]))h=i+1;
   }
  }catch(_){}
  return h;
 }
 // Fill-screen fix: QcfPage multiplies verseHeight by h, so the old
 // h:0.83 silently tightened lines to 1.51 and left ~25% empty cream
 // below the last line. Now line spacing is computed from the actual
 // available height: the 15 printed lines are distributed over the
 // full page area (like the printed mushaf), font fills the width,
 // and nothing clips. Canvas height = available height / width scale,
 // so FittedBox scaling is uniform (no glyph distortion).
 // Said phone ~412x730 page area: scale 1.02, canvas 404x716,
 // verseHeight ~2.0, content ~700 design units = full height.
 // Widths 360-430 / heights 640-800 give verseHeight 1.9-2.2.
 Widget qcfPage(int p,BuildContext c){
  return Container(
   color:paper,
   child:LayoutBuilder(builder:(ctx,constraints){
    final availW=constraints.maxWidth;
    final availH=constraints.maxHeight;
    const designW=404.0;
    final scale=availW/designW;
    final designH=availH/scale;
    var starts=0;
    try{for(final r in getPageData(p)){if(int.parse(r['start'].toString())==1)starts++;}}catch(_){}
    double verseHeight;
    double h=1.0;
    double topPad=0;
    if(p<=2){
     // Opening pages: fewer lines, package adds a 17.5% top spacer and
     // fixes line height at 2.2*h. Loosen spacing and centre the block.
     h=1.18;
     final est=designH*0.175+starts*42+8*25*2.2*h;
     topPad=((designH-est)/2).clamp(0.0,120.0).toDouble();
     verseHeight=2.2;
    }else{
     // 15 lines at up to ~23.4 font; each surah header banner adds ~42.
     verseHeight=((designH-starts*42-6)/(15*23.4)).clamp(1.78,2.35).toDouble();
    }
    final contentH=p<=2?designH:15*23.7*verseHeight+starts*42;
    final canvasH=contentH>designH?contentH:designH;
    return Center(child:FittedBox(
     fit:BoxFit.contain,
     child:SizedBox(
      width:designW,height:canvasH,
      child:Padding(
       padding:EdgeInsets.only(top:topPad),
       child:IgnorePointer(child:MediaQuery(
        data:MediaQuery.of(c).copyWith(size:Size(designW,canvasH),textScaler:TextScaler.linear(1)),
        child:QcfPage(pageNumber:p,h:h,theme:QcfThemeData(pageBackgroundColor:paper,verseTextColor:const Color(0xFF28251F),verseNumberColor:const Color(0xFF9A7B2D),basmalaColor:ink,headerTextColor:ink,verseHeight:verseHeight)),
       )),
      ),
     ),
    ));
   }),
  );
 }
 Widget mushafBody(){
  if(_ctlRevision!=revision){
   _pageCtl?.dispose();
   _pageCtl=PageController(initialPage:page-1);
   _ctlRevision=revision;
  }
  return PageView.builder(
   key:ValueKey('pages$revision'),
   controller:_pageCtl,
   itemCount:604,
   onPageChanged:onPageSwiped,
   itemBuilder:(c,i)=>qcfPage(i+1,c),
  );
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
            onTap:(){Navigator.pop(ctx);openSurah(number,x['name'].toString());},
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
       if(v!=null&&v>=1&&v<=604)goToPage(v);
       Navigator.pop(ctx);
      },
      child:const Text('انتقال'),
     ),
    ],
   ),
  ).whenComplete(c.dispose);
 }

 @override Widget build(BuildContext context){
  if(full){
   return Stack(children:[
    Positioned.fill(child:Container(color:paper,child:mushafBody())),
    Positioned(top:10,right:10,child:Material(color:ink.withValues(alpha:.72),shape:const CircleBorder(),child:IconButton(onPressed:()=>setState(()=>full=false),tooltip:'خروج من ملء الشاشة',icon:const Icon(Icons.fullscreen_exit,color:pale)))),
    Positioned(top:10,left:10,child:Material(color:ink.withValues(alpha:.72),shape:const CircleBorder(),child:IconButton(onPressed:saveBookmark,tooltip:'حفظ مرجع',icon:Icon(bookmark==page?Icons.bookmark:Icons.bookmark_border,color:gold)))),
    Positioned(bottom:12,left:0,right:0,child:Center(child:Container(padding:const EdgeInsets.symmetric(horizontal:16,vertical:6),decoration:BoxDecoration(color:ink.withValues(alpha:.72),borderRadius:BorderRadius.circular(20)),child:Text('صفحة $page من 604',style:const TextStyle(color:pale,fontSize:12,fontWeight:FontWeight.w600))))),
   ]);
  }
  return Column(children:[
  Container(
   padding:const EdgeInsets.symmetric(horizontal:10,vertical:2),
   decoration:BoxDecoration(
    gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[ink3,ink2]),
    border:Border(bottom:BorderSide(color:gold.withValues(alpha:.55),width:1.2)),
   ),
   child:Row(children:[
    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Text(surahName,style:const TextStyle(color:pale,fontSize:17,fontWeight:FontWeight.bold)),
     Text('الجزء $juzNumber · الحزب $hizbNumber · صفحة $page من 604',style:const TextStyle(color:Colors.white70,fontSize:11)),
    ])),
    IconButton(onPressed:widget.onHome,tooltip:'الرئيسية',icon:const Icon(Icons.home_outlined,color:gold)),
    IconButton(onPressed:saveBookmark,tooltip:'حفظ مرجع هنا',icon:Icon(bookmark==page?Icons.bookmark:Icons.bookmark_border,color:gold)),
    IconButton(onPressed:setReminder,tooltip:'تذكير يومي بالتلاوة',icon:Icon(reminderTime==null?Icons.notifications_none:Icons.notifications_active,color:gold)),
    IconButton(onPressed:()=>setState(()=>full=true),tooltip:'ملء الشاشة',icon:const Icon(Icons.fullscreen,color:gold)),
    IconButton(onPressed:showIndex,tooltip:'فهرس السور',icon:const Icon(Icons.list_alt_rounded,color:gold)),
    IconButton(onPressed:jump,tooltip:'الانتقال إلى صفحة',icon:const Icon(Icons.find_in_page_outlined,color:gold)),
   ]),
  ),
  if(bookmark!=null)Padding(padding:const EdgeInsets.fromLTRB(14,0,14,8),child:Row(children:[
   Expanded(child:OutlinedButton.icon(onPressed:goBookmark,icon:const Icon(Icons.bookmark,color:gold,size:18),label:Text('مرجعك: صفحة $bookmark — أكمل من حيث وقفت',style:const TextStyle(color:pale,fontSize:12)),style:OutlinedButton.styleFrom(side:BorderSide(color:gold.withValues(alpha:.5)),backgroundColor:ink2))),
  ])),
  Expanded(child:Container(color:paper,child:mushafBody())),
  Container(
   padding:const EdgeInsets.fromLTRB(10,0,10,0),
   decoration:BoxDecoration(
    gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[ink3,ink2]),
    border:Border(top:BorderSide(color:gold.withValues(alpha:.55),width:1.2)),
   ),
   child:Row(children:[
    TextButton(onPressed:page>1?()=>goToPage(page-1):null,child:const Text('السابق',style:TextStyle(color:pale,fontWeight:FontWeight.bold))),
    Expanded(child:SliderTheme(
     data:SliderTheme.of(context).copyWith(activeTrackColor:gold,inactiveTrackColor:Colors.white24,thumbColor:gold,overlayColor:gold.withValues(alpha:.2),trackHeight:3),
     child:Slider(min:1,max:604,divisions:603,value:page.toDouble(),label:'صفحة $page',onChanged:(_){},onChangeEnd:(v)=>goToPage(v.round())),
    )),
    TextButton(onPressed:page<604?()=>goToPage(page+1):null,child:const Text('التالي',style:TextStyle(color:pale,fontWeight:FontWeight.bold))),
   ]),
  ),
  ]);
 }
}

class AudioScreen extends StatefulWidget{
 final Future<void> Function(String,String,{String album,bool isRadio}) onPlay;
 const AudioScreen({super.key,required this.onPlay});
 @override State<AudioScreen> createState()=>_AudioScreenState();
}
class _AudioScreenState extends State<AudioScreen>{
 int? librarySection;Future<List<dynamic>>? reciters,radios,surahs;
 final Map<int,Future<List<Map<String,String>>>> sharawyCache={};
 static const classic=['عبدالباسط عبدالصمد','محمد صديق المنشاوي','محمود خليل الحصري','مصطفى إسماعيل','محمود علي البنا','محمد رفعت','كامل يوسف البهتيمي','أبو العينين شعيشع'];
 static const modern=['مشاري راشد العفاسي','عبدالرحمن السديس','ماهر المعيقلي','ياسر الدوسري','سعد الغامدي','عبدالله بصفر'];
 static const haflas=[('محمد صديق المنشاوي','Tasjilat-Mojawada_Kharijia_Mohamed-siddiq-al-minshawi_uP_bY_mUSLEm'),('عبدالباسط عبدالصمد','Tasjilat-Mojawada_Kharijia_Abdel-Baset_Abd-samed_uP_bY_mUSLEm'),('محمد الليثي','Tasjilat-mojawada_kharijia_mohammadAl-laythi_up_by_muslem'),('محمود علي البنا','Tasjilat-Mojawada_Kharijia_Mahmud_Ali_Al_Banna_uP_bY_mUSLEm'),('مصطفى إسماعيل','Tasjilat-Mojawada_Kharijia_Mustapha_Ismail_uP_bY_mUSLEm'),('سيد النقشبندي','Tasjilat-Mojawada_Kharijia_Sayed_Al_Nakshabandi_uP_bY_mUSLEm'),('سيد متولي','Tasjilat-Mojawada_Kharijia_Saiid_Metwali_uP_bY_mUSLEm')];
 static const ibtihalat=[('نصر الدين طوبار','20230916_20230916_0316'),('ابتهالات وتواشيح دينية','20240220_20240220_0219')];
 @override void initState(){super.initState();reciters=load(api+'/reciters?language=ar','reciters');radios=load(api+'/radios?language=ar','radios');surahs=load('https://api.alquran.cloud/v1/surah','data');}
  Future<List<dynamic>> load(String url,String key)async{final r=await http.get(Uri.parse(url)).timeout(const Duration(seconds:20));if(r.statusCode!=200)throw Exception('network');final j=jsonDecode(r.body);final d=j[key]??j['data'];if(d is! List)throw Exception('format');return d;}
 Future<void> playRadio(Map r)async{final u=(r['url']??'').toString();if(u.isNotEmpty)await widget.onPlay(u,(r['name']??'إذاعة القرآن').toString(),album:'إذاعات القرآن',isRadio:true);}
 String archiveTitle(Map f){var t=(f['title']??'').toString().trim();t=t.replaceFirst(RegExp(r'^\d+\s*-\s*'),'');if(t.isEmpty||t=='المنشاوي')t=(f['name']??'').toString().replaceAll(RegExp(r'\.mp3$',caseSensitive:false),'');return t;}
 Future<List<dynamic>> archive(String id)async{final r=await http.get(Uri.parse('https://archive.org/metadata/'+id)).timeout(const Duration(seconds:25));if(r.statusCode!=200)throw Exception('archive');final f=(jsonDecode(r.body)['files'] as List?)??[];final a=f.where((x)=>x is Map&&(x['name']??'').toString().toLowerCase().endsWith('.mp3')&&(x['name']??'').toString().toLowerCase()!='muslem.mp3').toList();a.sort((x,y)=>(x['name'] as String).compareTo(y['name'] as String));return a;}
 static const adhkarAudio=<(String,String,String)>[
  ('أذكار الصباح — مشاري راشد العفاسي','adkar_sabah_masae_safar','adkar_affassi_assaba7.mp3'),
  ('أذكار المساء — مشاري راشد العفاسي','adkar_sabah_masae_safar','adkar_affassi_lmasae.mp3'),
  ('أذكار الصباح — رامي محمد','azkar-alsaba7-Ramy-mohamed-qurancloud','azkar-alsaba7-Ramy-mohamed-qurancloud.mp3'),
  ('أذكار الصباح — ماهر المعيقلي','adkar-sabah-maher-moaiqly','أذكار الصباح بصوت الشيخ ماهر المعيقلي Adkar sabah Maher Moaiqly.mp3'),
  ('أذكار الصباح — فارس عباد','adhkar-alsabah-walmasa-faris-abaad','أذكار الصباح.mp3'),
  ('أذكار المساء — فارس عباد','adhkar-alsabah-walmasa-faris-abaad','أذكار المساء.mp3'),
  ('أذكار الصباح والمساء — إدريس أبكر','Athka2472472472422dreesAbkar','Athkar Idrees Abkar.mp3'),
  ('أذكار الصباح والمساء — هاني الرفاعي','AthkarHani247247247247245242aei','Athkar Hani Alrefaei.mp3'),
 ];
 static const ruqyahAudio=<(String,String,String)>[
  ('الرقية الشرعية (آيات السحر) — مشاري راشد العفاسي','e3fasi-Rokia','e3fasi-seher.mp3'),
  ('الرقية الشرعية (آيات السحر) — ماهر المعيقلي','Maher-Al-Meaqli-Roqia2','maher-seher.mp3'),
  ('الرقية الشرعية — أحمد بن علي العجمي','014-alroqyah-al-3gmy_202208','014-Alroqyah_Al3gmy.mp3'),
  ('الرقية الشرعية — سعود الفايز','alrqa_hh','alrqa_hh.mp3'),
  ('الرقية الشرعية — خالد الجريسي','rogia-Khalid','الرقية الشرعية.mp3'),
 ];
 int get umayyadCount=>umayyad.values.fold(0,(a,e)=>a+e.length);
 Widget libraryCard(IconData icon,String title,String subtitle,int index)=>Material(
  color:const Color(0xFF063F27),borderRadius:BorderRadius.circular(18),
  child:InkWell(onTap:()=>setState(()=>librarySection=index),borderRadius:BorderRadius.circular(18),
   child:Container(decoration:BoxDecoration(borderRadius:BorderRadius.circular(18),border:Border.all(color:gold,width:1.2),gradient:const LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Color(0xFF0A5233),Color(0xFF04301F)])),
    child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
     Icon(icon,color:gold,size:54),
     const SizedBox(height:14),
     Padding(padding:const EdgeInsets.symmetric(horizontal:6),child:Text(title,textAlign:TextAlign.center,style:const TextStyle(color:Colors.white,fontSize:17,fontWeight:FontWeight.bold,height:1.3))),
     const SizedBox(height:6),
     Text(subtitle,style:const TextStyle(color:gold,fontSize:13,fontWeight:FontWeight.w600)),
    ]))));
 @override Widget build(BuildContext context){
  final titles=['المسجد الأموي','تلاوات نادرة','بث الإذاعة','خواطر الشيخ الشعراوي','أذكار الصباح والمساء','المصحف المرتل','الرقية الشرعية'];
  if(librarySection!=null){
   final bodies=[umayyadTab(),rareHaflasTab(),radioTab(),sharawyTab(),staticAudioTab(adhkarAudio,'أذكار الصباح والمساء'),reciterTab(),staticAudioTab(ruqyahAudio,'الرقية الشرعية')];
   return Column(children:[
    Padding(padding:const EdgeInsets.fromLTRB(10,10,10,4),child:Row(children:[
     IconButton(onPressed:()=>setState(()=>librarySection=null),icon:const Icon(Icons.arrow_forward,color:gold,size:28)),
     Expanded(child:Text(titles[librarySection!],textAlign:TextAlign.center,style:const TextStyle(color:gold,fontSize:22,fontWeight:FontWeight.bold))),
     const SizedBox(width:48),
    ])),
    Expanded(child:bodies[librarySection!]),
   ]);
  }
  return Container(color:const Color(0xFF075233),child:ListView(padding:const EdgeInsets.fromLTRB(16,14,16,18),children:[
   const Row(children:[
    Icon(Icons.search,color:gold,size:28),
    Expanded(child:Text('المكتبة الصوتية',textAlign:TextAlign.center,style:TextStyle(color:gold,fontSize:26,fontWeight:FontWeight.bold))),
    SizedBox(width:28),
   ]),
   const SizedBox(height:14),
   Container(padding:const EdgeInsets.symmetric(horizontal:16,vertical:10),decoration:BoxDecoration(color:const Color(0xFF063F27),borderRadius:BorderRadius.circular(14),border:Border.all(color:gold,width:1.2)),
    child:Row(children:[
     zadLogo(42),const SizedBox(width:12),
     const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('زاد الآخرة',style:TextStyle(color:gold,fontSize:19,fontWeight:FontWeight.bold)),
      Text('المكتبة الصوتية — محتوى صوتي إسلامي',style:TextStyle(color:pale,fontSize:11)),
     ]),
    ])),
   const SizedBox(height:26),
   GridView.count(crossAxisCount:2,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),mainAxisSpacing:16,crossAxisSpacing:16,childAspectRatio:1.02,children:[
    libraryCard(Icons.mosque,'المسجد الأموي','$umayyadCount مقطع',0),
    libraryCard(Icons.mic,'تلاوات نادرة','${haflas.length+ibtihalat.length} مجموعات أرشيفية',1),
    libraryCard(Icons.radio,'بث الإذاعة','مباشر الآن',2),
    libraryCard(Icons.lightbulb_outline,'خواطر الشيخ الشعراوي','114 سورة',3),
    libraryCard(Icons.volunteer_activism,'أذكار الصباح والمساء','${adhkarAudio.length} ذكر',4),
    libraryCard(Icons.menu_book,'المصحف المرتل','114 سورة',5),
   ]),
   const SizedBox(height:16),
   Center(child:SizedBox(width:MediaQuery.of(context).size.width*0.46,height:MediaQuery.of(context).size.width*0.45,child:libraryCard(Icons.shield,'الرقية الشرعية','${ruqyahAudio.length} مقاطع',6))),
  ]));
 }
 Widget staticAudioTab(List<(String,String,String)> items,String heading)=>ListView(padding:const EdgeInsets.all(14),children:[
  Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),gradient:const LinearGradient(colors:[Color(0xFF0E5A3E),ink2]),border:Border.all(color:gold.withValues(alpha:.5))),child:Column(children:[const Icon(Icons.volunteer_activism,color:gold,size:38),const SizedBox(height:8),Text(heading,textAlign:TextAlign.center,style:const TextStyle(color:pale,fontSize:18,fontWeight:FontWeight.bold)),const Text('تسجيلات موثقة المصدر من الأرشيف',style:TextStyle(color:Colors.white60,fontSize:11))])),
  const SizedBox(height:12),
  ...items.map((t){
   final url='https://archive.org/download/'+t.$2+'/'+Uri.encodeComponent(t.$3);
   return Card(color:ink2,child:ListTile(leading:const Icon(Icons.play_circle_fill,color:gold,size:32),title:Text(t.$1,style:const TextStyle(color:Colors.white,fontSize:14,fontWeight:FontWeight.w600)),onTap:()=>widget.onPlay(url,t.$1,album:heading)));
  }),
 ]);
 Widget reciterTab Widget reciterTab()=>FutureBuilder<List<dynamic>>(future:reciters,builder:(c,s){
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
   Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),gradient:const LinearGradient(colors:[Color(0xFF0E5A3E),ink2]),border:Border.all(color:gold.withValues(alpha:.5))),child:Column(children:[const Icon(Icons.radio,color:gold,size:38),const SizedBox(height:8),const Text('إذاعة القرآن الكريم من القاهرة',style:TextStyle(color:pale,fontSize:18,fontWeight:FontWeight.bold)),const Text('بث مباشر من المصدر',style:TextStyle(color:Colors.white60,fontSize:11)),const SizedBox(height:12),FilledButton.icon(onPressed:cairo.isNotEmpty?()=>playRadio(cairo.first):()=>widget.onPlay('https://stream.radiojar.com/8s5u5tpdtwzuv','إذاعة القرآن الكريم من القاهرة',album:'إذاعات القرآن',isRadio:true),icon:const Icon(Icons.play_arrow),label:const Text('استمع الآن'))])),
   section('كل الإذاعات','اختر الإذاعة التي تفضلها'),...list.map((r)=>ListTile(leading:const Icon(Icons.podcasts,color:gold),title:Text((r['name']??'إذاعة').toString(),style:const TextStyle(color:Colors.white)),trailing:IconButton(onPressed:()=>playRadio(r),icon:const Icon(Icons.play_circle,color:gold))))
  ]);
 });

 // تلاوات موثقة من المسجد الأموي بدمشق (مصدرها archive.org، تم التحقق من كل ملف)
 static const umayyad=<String,List<(String,String,String)>>{
  'محمد صديق المنشاوي':[
   ('الصف والقصار — الأموي','433-mp-3_202203','433 نادرة المسجد الأموي بدمشق ♦ الصف والقصار ♦ لقارئ القلوب ♥ محمد صديق المنشاوي   صوتي mp3.mp3'),
   ('الإسراء 70-87 — الأموي 1958','khaled_alridwany_20170723','الاسراء من الاية 70 الى الاية 87 من المسجد الاموى سنة 1958 وهى تلاوة نادرة مع المقدمة.mp3'),
   ('الروم 17-40 — الأموي 1960','khaled_alridwany_20170723','الروم من الاية 17 الى الاية 40 الجامع الأموي دمشق1960 تلاوة 1.mp3'),
   ('الصف كاملة والعلق والقارعة والنصر — الأموي','khaled_alridwany_20170723','الصف كاملة والعلق أولها والقارعة والنصر بجودة عالية الاموى بدمشق.mp3'),
   ('الطور 17-49 والحديد 1-6 — الأموي','khaled_alridwany_20170723','الطور من الاية 17 الى الاية 49 والحديد من أولها الى الاية 6 الجامع الأموي دمشق.mp3'),
   ('الحشر 18-آخرها والعلق والتكاثر — الأموي','khaled_alridwany_20170723','الحشر من الاية 18 الى آخرها  والعلق والتكاثر الجامع الأموي دمشق.mp3'),
   ('الشعراء 72-89 والفجر والعلق والقارعة — الأموي','khaled_alridwany_20170723','الشعراء من الاية 72 الى الاية 89 والفجر والعلق والقارعة والهمزة والاخلاص الجامع الأموي دمشق نسخة الاخ.mp3'),
   ('الانفطار والفاتحة وأول البقرة — الأموي','khaled_alridwany_20170723','الأنفطار من الاية 6 الى آخرها والفاتحة وأول البقرة الجامع الأموي دمشق.mp3'),
   ('العلق والقارعة والنصر — الأموي 1958','khaled_alridwany_20170723','العلق و القارعة و النصر نادر من المسجد الاموى سنة 1958.mp3'),
   ('أذان المنشاوي من المسجد الأموي','Athanlelmenshawy','أذان الشيخ محمد صديق المنشاوي.mp3'),
  ],
  'عبد الباسط عبد الصمد':[
   ('مريم والتكوير — الأموي 1958','QamerRahmanQesarHalabhighQualityAbdulbasset.com','مريم والتكوير - المسجد الاموي 1958(افضل نسخة) maryam takwier -syria 1958 - abdulbaset.mp4'),
   ('الكهف وقصار السور — الأموي 1952/58','QamerRahmanQesarHalabhighQualityAbdulbasset.com','الكهف وقصار السور -المسجد الاموي 1952  58(نسخة1 طويل) kahf qesar -syria copy1 abdulbasset.com.mp3'),
   ('التوبة والطارق والبلد والقدر — الأموي 1957','QamerRahmanQesarHalabhighQualityAbdulbasset.com','التوبة والطارق والبلد والقدر -المسجد الاموي1957(نسخة3 -الشاملة) topa tariq balad qadr -syria copy3.mp4'),
   ('الحج والبلد — الأموي 1958','1958_20240228','النسخه الاصليه للشيخ عبدالباسط عبدالصمد من الحج والبلد من مسجد الأموي 1958.mp3'),
   ('الفتح وقصار السور — الأموي','20240227_20240227_0522','الشيخ عبدالباسط عبدالصمد سورة الفتح  وقصار السور من رحاب المسجد الأموي بسوريا .mp3'),
   ('الفرقان وعبس والطارق — الأموي 1955','QamerRahmanQesarHalabhighQualityAbdulbasset.com','الفرقان وعبس والطارق -المسجد الاموي 1955(2 -ابوهيمو) forkan abas tairq -syria copy2 abdulbasset.com.mp3'),
   ('المدثر والقيامة — الأموي 1958','QamerRahmanQesarHalabhighQualityAbdulbasset.com','المدثر والقيامة -المسجد الاموي 1958(نسخة 5) عبدالباسط moddather qiama -syria -copy5 abdulbasset.com.mp3'),
   ('آل عمران والحاقة — الأموي','QamerRahmanQesarHalabhighQualityAbdulbasset.com','ال عمران والحاقة -المسجد الاموي(نسخة2-كاملة -طويل) al imran haqa -syria copy2 abdulbasset.com.mp4'),
  ],
  'عبد الفتاح الشعشاعي':[
   ('الفتح والحجرات وقريش — الأموي 1956','1955_20250611','الفتح 27-29 الحجرات 1-8 وقريش (مبتورة الحجرات والبينة) من المسجد الأموي 1956م.mp3'),
   ('الفتح والبينة وقريش — الأموي 1956','1955_20250611','الفتح 27-29 والبينة وقريش من المسجد الاموي عام 1956م.mp3'),
  ],
  'مصطفى إسماعيل':[
   ('آل عمران — الأموي بدمشق','20240105_20240105_0501','سورة آل عمران من المسجد الأموي بدمشق.mp3'),
   ('الكهف — الأموي 1958','1958_20240122','سورة الكهف المسجد الاموي 1958.mp3'),
   ('الصلاة على النبي والأذان — الأموي 1957','1957_20231227','الصلاة علي النبي والاذان بالمسجد الاموي 1957 ذكري الشيخ مصطفي اسماعيل.mp3'),
  ],
  'محمود علي البنا':[
   ('آل عمران 185-200 — من تلاوات سوريا','5-185-200-mp-3','5  ال عمران 185-200 من تلاوات سوريا mp3 محمود علي البنا تلاوة خاشعة.mp3'),
  ],
 };
 Widget umayyadTab(){
  return ListView(padding:const EdgeInsets.all(14),children:[
   Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),gradient:const LinearGradient(colors:[Color(0xFF0E5A3E),ink2]),border:Border.all(color:gold.withValues(alpha:.5))),child:Column(children:[const Icon(Icons.mosque,color:gold,size:38),const SizedBox(height:8),const Text('من المسجد الأموي بدمشق',style:TextStyle(color:pale,fontSize:18,fontWeight:FontWeight.bold)),const Text('تلاوات العظماء من رحاب الجامع الأموي، موثقة المصدر',style:TextStyle(color:Colors.white60,fontSize:11))])),
   const SizedBox(height:12),
   ...umayyad.entries.map((e)=>Card(color:ink2,child:ExpansionTile(
    leading:const Icon(Icons.library_music,color:gold),
    title:Text(e.key,style:const TextStyle(color:pale)),
    subtitle:Text(e.value.length.toString()+' تلاوة من الأموي',style:const TextStyle(color:Colors.white54,fontSize:11)),
    children:e.value.map((t){
     final url='https://archive.org/download/'+t.$2+'/'+Uri.encodeComponent(t.$3);
     return ListTile(dense:true,title:Text(t.$1,style:const TextStyle(color:Colors.white,fontSize:12)),trailing:const Icon(Icons.play_arrow,color:gold),onTap:()=>widget.onPlay(url,e.key+' — '+t.$1,album:'من المسجد الأموي بدمشق'));
    }).toList(),
   ))),
  ]);
 }
 Widget rareHaflasTab(){
  return ListView(padding:const EdgeInsets.all(14),children:[
   section('حفلات وتسجيلات خارجية نادرة','تسجيلات أرشيفية لكبار القراء'),
   ...[...haflas,...ibtihalat].map((e)=>Card(color:ink2,child:ExpansionTile(
    leading:const Icon(Icons.library_music,color:gold),
    title:Text(e.$1,style:const TextStyle(color:pale)),
    subtitle:const Text('تسجيلات أرشيفية',style:TextStyle(color:Colors.white54,fontSize:11)),
    children:[FutureBuilder<List<dynamic>>(future:archive(e.$2),builder:(c,s){
     if(s.connectionState!=ConnectionState.done)return const Padding(padding:EdgeInsets.all(12),child:LinearProgressIndicator(color:gold));
     if(s.hasError)return const Padding(padding:EdgeInsets.all(12),child:Text('الملفات غير متاحة حاليًا'));
     return Column(children:(s.data??[]).map((f){
      final name=(f as Map)['name'].toString();final title=archiveTitle(f);
      final url='https://archive.org/download/'+e.$2+'/'+Uri.encodeComponent(name);
      return ListTile(dense:true,title:Text(title,style:const TextStyle(color:Colors.white,fontSize:12)),trailing:const Icon(Icons.play_arrow,color:gold),onTap:()=>widget.onPlay(url,e.$1+' — '+title,album:'حفلات وتسجيلات خارجية نادرة'));
     }).toList());
    })],
   ))),
  ]);
 }
 Widget ibtihalatSection()=>archiveTab(ibtihalat,'ابتهالات وتواشيح');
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
 Future<List<Map<String,String>>> loadSharawyEpisodes(int surahNumber) async {
  // elsharawy.com now blocks automated access, so use the complete
  // archive.org collection of the Shaykh's Khawatir recordings.
  const collection='Khwater.El-Sharawy.Fi.Tafsir.EL-Quran-Karim-Up-By-mUSLEm';
  final files=await archive(collection);
  final prefix=surahNumber<=50?surahNumber.toString().padLeft(3,'0')+'_':(surahNumber<=60?'051_':'061_');
  final found=<Map<String,String>>[];
  for(final raw in files){
   final f=raw as Map;
   final name=f['name'].toString();
   if(!name.startsWith(prefix))continue;
   found.add({'title':archiveTitle(f),'url':'https://archive.org/download/'+collection+'/'+Uri.encodeComponent(name)});
  }
  if(found.isEmpty)throw StateError('لا توجد تسجيلات متاحة لهذه السورة');
  return found;
 }
 Widget sharawyTab()=>FutureBuilder<List<dynamic>>(
  future:surahs,
  builder:(context,s){
   if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator(color:gold));
   if(s.hasError||!s.hasData)return retry('تعذر تحميل فهرس السور',()=>setState(()=>surahs=load('https://api.alquran.cloud/v1/surah','data')));
   final items=s.data!.take(114).toList();
   return ListView(
    padding:const EdgeInsets.all(14),
    children:[
     Container(
      padding:const EdgeInsets.all(18),
      decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),gradient:const LinearGradient(colors:[Color(0xFF0E5A3E),ink2]),border:Border.all(color:gold.withValues(alpha:.42))),
      child:Column(children:[
       const Icon(Icons.menu_book_rounded,color:gold,size:38),
       const SizedBox(height:9),
       const Text('خواطر الإمام محمد متولي الشعراوي',textAlign:TextAlign.center,style:TextStyle(color:pale,fontSize:17,fontWeight:FontWeight.bold)),
       const SizedBox(height:7),
       const Text('اختر السورة لعرض التسجيلات الصوتية وتشغيلها من داخل التطبيق. تُحمّل روابط MP3 مباشرة من المكتبة الأصلية مع حفظ نسبة المحتوى لمصدره.',textAlign:TextAlign.center,style:TextStyle(color:Colors.white70,fontSize:11,height:1.7)),
       const SizedBox(height:8),
       const Text('المصدر: أرشيف خواطر الشيخ الشعراوي',style:TextStyle(color:gold,fontSize:10)),
      ]),
     ),
     const SizedBox(height:14),
     section('خواطر القرآن الكريم','افتح السورة لعرض الحلقات الصوتية المتاحة'),
     ...items.map((raw){
      final surah=Map<String,dynamic>.from(raw as Map);
      final number=surah['number'] as int;
      final name=surah['name'].toString();
      return Card(
       color:ink2,
       margin:const EdgeInsets.only(bottom:7),
       child:ExpansionTile(
        leading:CircleAvatar(backgroundColor:ink3,child:Text(number.toString(),style:const TextStyle(color:gold,fontSize:12))),
        title:Text(name,style:const TextStyle(color:pale,fontWeight:FontWeight.w600)),
        subtitle:Text('خواطر سورة '+name,style:const TextStyle(color:Colors.white54,fontSize:10)),
        children:[
         FutureBuilder<List<Map<String,String>>>(
          future:sharawyCache.putIfAbsent(number,()=>loadSharawyEpisodes(number)),
          builder:(c,episodes){
           if(episodes.connectionState!=ConnectionState.done)return const Padding(padding:EdgeInsets.all(14),child:LinearProgressIndicator(color:gold));
           if(episodes.hasError)return const Padding(padding:EdgeInsets.all(14),child:Text('لا توجد تسجيلات متاحة لهذه السورة في فهرس المصدر أو تعذر تحميلها. يمكنك تجربة سورة أخرى.',style:TextStyle(color:Colors.white54,fontSize:11)));
           return Column(children:episodes.data!.map((item)=>ListTile(
            dense:true,
            leading:const Icon(Icons.play_circle_fill,color:gold),
            title:Text(item['title']!,style:const TextStyle(color:Colors.white,fontSize:12)),
            subtitle:const Text('تشغيل داخل زاد الآخرة',style:TextStyle(color:Colors.white38,fontSize:10)),
            onTap:()=>widget.onPlay(item['url']!,item['title']!,album:'خواطر الشيخ الشعراوي — '+name),
           )).toList());
          },
         ),
        ],
       ),
      );
     }),
     const SizedBox(height:8),
     Card(color:ink2,child:ListTile(
      leading:const Icon(Icons.radio,color:gold),
      title:const Text('البرنامج التراثي — إذاعة القرآن الكريم',style:TextStyle(color:pale)),
      subtitle:const Text('فتح صفحة البرنامج من المصدر الرسمي',style:TextStyle(color:Colors.white54,fontSize:10)),
      trailing:const Icon(Icons.open_in_new,color:gold),
      onTap:()=>launchUrl(Uri.parse('https://misrquran.gov.eg/programmes/details/b0bcd502-20c1-4b53-a342-3d3f2f99b3c8'),mode:LaunchMode.externalApplication),
     )),
    ],
   );
  },
 );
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
   if(alertsEnabled){final n=await PrayerAlerts.schedule(times);if(mounted)setState(()=>status='تم حفظ الإعدادات وتحديث $n تنبيهًا للثلاثين يومًا القادمة.');}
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
 Future<void> _refreshLocation()async{
  if(changing)return;
  setState(()=>changing=true);
  try{
   final t=await PrayerTimeService.refreshForCurrentLocation();
   if(alertsEnabled)await PrayerAlerts.schedule(t);
   if(mounted){setState(()=>future=Future.value(t));setState(()=>status='تم تحديث المواقيت حسب: ${PrayerTimeService.locationLabel}');}
  }catch(e){if(mounted)setState(()=>status='تعذر تحديث الموقع: $e');}
  finally{if(mounted)setState(()=>changing=false);}
 }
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
    setState(()=>status='تم تفعيل الأذان والتنبيهات وجدولة '+n.toString()+' موعدًا خلال الثلاثين يومًا القادمة.');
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
   Container(padding:const EdgeInsets.symmetric(horizontal:14,vertical:10),decoration:BoxDecoration(color:ink2,borderRadius:BorderRadius.circular(14),border:Border.all(color:gold.withValues(alpha:.25))),child:Row(children:[const Icon(Icons.location_on_outlined,color:gold),const SizedBox(width:8),Expanded(child:Text(PrayerTimeService.locationLabel,style:const TextStyle(color:pale,fontSize:12))),TextButton.icon(onPressed:changing?null:_refreshLocation,icon:const Icon(Icons.my_location,size:17),label:const Text('تحديث الموقع'))])),
   const SizedBox(height:10),
   Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(borderRadius:BorderRadius.circular(24),gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF0D5C3F),ink2,ink]),border:Border.all(color:gold.withValues(alpha:.4))),child:Column(children:[const Text('الصلاة القادمة',style:TextStyle(color:Colors.white60)),const SizedBox(height:6),Text(next.key,style:const TextStyle(color:pale,fontSize:30,fontWeight:FontWeight.bold)),Text(d.inHours.toString().padLeft(2,'0')+':'+(d.inMinutes%60).toString().padLeft(2,'0')+':'+(d.inSeconds%60).toString().padLeft(2,'0'),style:const TextStyle(color:Colors.white,fontSize:35,fontWeight:FontWeight.w300)),Text(PrayerTimeService.locationLabel,style:const TextStyle(color:Colors.white54,fontSize:11))])),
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
    subtitle:Text(changing?'جارٍ تحديث جدول الأذان...':alertsEnabled?'سيتم تنبيهك بمواقيت الصلاة خلال الثلاثين يومًا القادمة':'فعّل المفتاح للسماح بجدولة الأذان تلقائيًا',style:const TextStyle(color:Colors.white54,fontSize:11)),
   )),
   if(status.isNotEmpty)Padding(padding:const EdgeInsets.all(10),child:Text(status,textAlign:TextAlign.center,style:const TextStyle(color:pale,fontSize:12))),
   const SizedBox(height:18),const QiblaCard(),
   const Padding(padding:EdgeInsets.only(top:14),child:Text('يتم حساب المواقيت محليًا حسب إحداثيات موقعك وطريقة الحساب المناسبة للمنطقة.',style:TextStyle(color:Colors.white38,fontSize:10),textAlign:TextAlign.center))
  ]);
 });
}

class QiblaCard extends StatelessWidget{
 const QiblaCard({super.key});
 double get _bearingToKaaba{
  const kaabaLatitude=21.4225,kaabaLongitude=39.8262;
  final lat1=PrayerTimeService.latitude*math.pi/180;
  final lat2=kaabaLatitude*math.pi/180;
  final deltaLongitude=(kaabaLongitude-PrayerTimeService.longitude)*math.pi/180;
  final y=math.sin(deltaLongitude);
  final x=math.cos(lat1)*math.tan(lat2)-math.sin(lat1)*math.cos(deltaLongitude);
  return (math.atan2(y,x)*180/math.pi+360)%360;
 }
 @override Widget build(BuildContext context)=>Container(
  padding:const EdgeInsets.all(16),
  decoration:BoxDecoration(color:ink2,borderRadius:BorderRadius.circular(20),border:Border.all(color:gold.withValues(alpha:.25))),
  child:Column(children:[
   const Text('اتجاه القبلة',style:TextStyle(color:pale,fontWeight:FontWeight.bold)),
   const SizedBox(height:10),
   StreamBuilder<CompassEvent>(
    stream:FlutterCompass.events,
    builder:(c,s){
     final heading=s.data?.heading;
     if(heading==null)return const Text('البوصلة غير متاحة على هذا الجهاز',style:TextStyle(color:Colors.white54,fontSize:11));
     return Transform.rotate(angle:(_bearingToKaaba-heading)*math.pi/180,child:const Icon(Icons.navigation_rounded,color:gold,size:54));
    },
   ),
   Text('اتجاه القبلة من ${PrayerTimeService.locationLabel}',style:const TextStyle(color:Colors.white54,fontSize:10)),
  ]),
 );}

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
  'haram_madani':{'name':'أذان الحرم النبوي — المدينة المنورة','sound':'adhan_haram_madani'},
  'haram_maki':{'name':'أذان الفجر من الحرم المكي','sound':'adhan_haram_maki'},
  'ali_mala':{'name':'علي بن أحمد ملا — الحرم المكي','sound':'adhan_ali_mala'},
  'ahmad_amade':{'name':'أحمد العمادي — قطر','sound':'adhan_ahmad_amade'},
 };
 static Future<void> init()=>_initialization??=_initialize();
 static Future<void> _initialize()async{
  tzdata.initializeTimeZones();
  final deviceTimeZone=await FlutterTimezone.getLocalTimezone();
  tz.setLocalLocation(tz.getLocation(deviceTimeZone));
  await plugin.initialize(const InitializationSettings(android:AndroidInitializationSettings('@mipmap/ic_launcher_zad')));
 }
 static Future<bool> isEnabled()async{final p=await SharedPreferences.getInstance();return p.getBool(_preferenceKey)??false;}
 static Future<void> cancelPrayerAlerts()async{
  for(var dayOffset=0;dayOffset<30;dayOffset++){
   for(var i=0;i<5;i++){
    await plugin.cancel(1000+dayOffset*10+i);
    await plugin.cancel(2000+dayOffset*10+i);
    await plugin.cancel(3000+dayOffset*10+i);
   }
  }
 }
 static Future<void> disable()async{
  await init();
  await cancelPrayerAlerts();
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
  await cancelPrayerAlerts();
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
  for(var dayOffset=0;dayOffset<30;dayOffset++){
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
  Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(color:ink2,borderRadius:BorderRadius.circular(22),border:Border.all(color:gold.withValues(alpha:.3))),child:Column(children:[DropdownButton<String>(value:phrase,dropdownColor:ink2,items:words.map((x)=>DropdownMenuItem(value:x,child:Text(x,style:const TextStyle(color:pale)))).toList(),onChanged:(x)=>setState(()=>phrase=x!)),Text(count.toString(),style:const TextStyle(color:Colors.white,fontSize:60,fontWeight:FontWeight.w300)),InkWell(onTap:(){HapticFeedback.selectionClick();setState(()=>count++);},borderRadius:BorderRadius.circular(100),child:Container(width:150,height:150,decoration:BoxDecoration(shape:BoxShape.circle,gradient:const LinearGradient(colors:[Color(0xFF12704C),ink2]),border:Border.all(color:gold,width:3),boxShadow:[BoxShadow(color:gold.withValues(alpha:.12),blurRadius:20)]),child:const Center(child:Text('اذكر الله',style:TextStyle(color:pale,fontSize:20,fontWeight:FontWeight.bold))))),TextButton.icon(onPressed:()=>setState(()=>count=0),icon:const Icon(Icons.refresh),label:const Text('تصفير العداد'))])),
  const SizedBox(height:18),...azkar.map((e)=>Card(color:ink2,child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(e.$1,style:const TextStyle(color:pale,fontWeight:FontWeight.bold,fontSize:16)),const SizedBox(height:8),Text(e.$2,style:const TextStyle(color:Colors.white,height:1.9,fontSize:15))]))))
 ]);
}

class MiniPlayer extends StatefulWidget{
 final AudioPlayer player;final String title;final String subtitle;final bool isRadio;
 const MiniPlayer({super.key,required this.player,required this.title,required this.subtitle,required this.isRadio});
 @override State<MiniPlayer> createState()=>_MiniPlayerState();
}
class _MiniPlayerState extends State<MiniPlayer> with SingleTickerProviderStateMixin{
 late final AnimationController _eq;
 @override void initState(){super.initState();_eq=AnimationController(vsync:this,duration:const Duration(milliseconds:900))..repeat(reverse:true);}
 @override void dispose(){_eq.dispose();super.dispose();}
 String _fmt(Duration d){String two(int n)=>n.toString().padLeft(2,'0');final h=d.inHours;final m=two(d.inMinutes.remainder(60));final sec=two(d.inSeconds.remainder(60));return h>0?'$h:$m:$sec':'$m:$sec';}
 Future<void> _seekBy(int seconds) async {
  final dur=widget.player.duration;if(dur==null)return;
  var target=widget.player.position+Duration(seconds:seconds);
  if(target<Duration.zero)target=Duration.zero;
  if(target>dur)target=dur;
  await widget.player.seek(target);
 }
 Widget _seekButton(int seconds,IconData icon,bool enabled)=>IconButton(
  onPressed:enabled?()=>_seekBy(seconds):null,
  tooltip:seconds<0?'رجوع 15 ثانية':'تقديم 15 ثانية',
  icon:Stack(alignment:Alignment.center,children:[
   Icon(icon,color:enabled?gold:gold.withValues(alpha:.3),size:30),
   Padding(padding:const EdgeInsets.only(top:2),child:Text('15',style:TextStyle(color:enabled?gold:gold.withValues(alpha:.3),fontSize:8,fontWeight:FontWeight.bold))),
  ]),
 );
 @override Widget build(BuildContext context)=>StreamBuilder<PlayerState>(
  stream:widget.player.playerStateStream,
  builder:(c,s){
   if(widget.player.audioSource==null)return const SizedBox.shrink();
   final playing=s.data?.playing??false;
   if(playing&&!_eq.isAnimating)_eq.repeat(reverse:true);
   if(!playing&&_eq.isAnimating)_eq.stop();
   return Container(
    margin:const EdgeInsets.fromLTRB(10,6,10,8),
    padding:const EdgeInsets.fromLTRB(12,10,12,8),
    decoration:BoxDecoration(
     gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF0A4A33),Color(0xFF04231A)]),
     borderRadius:BorderRadius.circular(24),
     border:Border.all(color:gold.withValues(alpha:.65)),
     boxShadow:[BoxShadow(color:Colors.black.withValues(alpha:.35),blurRadius:14,offset:const Offset(0,4))],
    ),
    child:Column(mainAxisSize:MainAxisSize.min,children:[
     Row(children:[
      zadLogo(46),
      const SizedBox(width:10),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
       Row(children:[
        Flexible(child:Text(widget.title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:pale,fontSize:15,fontWeight:FontWeight.bold))),
        if(widget.isRadio)...[
         const SizedBox(width:8),
         Container(padding:const EdgeInsets.symmetric(horizontal:7,vertical:2),decoration:BoxDecoration(color:Colors.red.withValues(alpha:.18),borderRadius:BorderRadius.circular(10),border:Border.all(color:Colors.redAccent.withValues(alpha:.7))),child:const Row(mainAxisSize:MainAxisSize.min,children:[Icon(Icons.circle,color:Colors.redAccent,size:7),SizedBox(width:4),Text('مباشر LIVE',style:TextStyle(color:Colors.redAccent,fontSize:9,fontWeight:FontWeight.bold))])),
        ],
       ]),
       const SizedBox(height:2),
       Text(widget.isRadio?'إذاعة القرآن الكريم • بث مباشر':widget.subtitle,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white60,fontSize:11)),
      ])),
      _seekButton(-15,Icons.replay, !widget.isRadio),
      Container(
       width:54,height:54,
       decoration:const BoxDecoration(shape:BoxShape.circle,gradient:LinearGradient(colors:[Color(0xFFF0DDAA),gold])),
       child:IconButton(onPressed:()=>playing?widget.player.pause():widget.player.play(),icon:Icon(playing?Icons.pause:Icons.play_arrow,color:ink,size:30)),
      ),
      _seekButton(15,Icons.forward, !widget.isRadio),
      IconButton(onPressed:()=>widget.player.stop(),tooltip:'إيقاف',icon:const Icon(Icons.close,color:Colors.white54,size:19)),
     ]),
     const SizedBox(height:6),
     AnimatedBuilder(animation:_eq,builder:(c,_)=>SizedBox(height:26,child:Row(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.center,children:[
      for(int i=0;i<36;i++)...[
       Container(width:2.6,height:playing?5+20*(0.25+0.75*((math.sin(_eq.value*math.pi*2+i*0.7)+1)/2))*(1-(i-18).abs()/24):4,decoration:BoxDecoration(color:gold.withValues(alpha:.9),borderRadius:BorderRadius.circular(2))),
       const SizedBox(width:2.4),
      ],
     ]))),
     StreamBuilder<Duration>(stream:widget.player.positionStream,builder:(c,posSnap){
      final pos=posSnap.data??Duration.zero;
      final dur=widget.player.duration;
      final seekable=!widget.isRadio&&dur!=null&&dur>Duration.zero;
      final value=seekable?(pos.inMilliseconds/dur.inMilliseconds).clamp(0.0,1.0):0.0;
      return Row(children:[
       Text(_fmt(pos),style:const TextStyle(color:pale,fontSize:10)),
       Expanded(child:SliderTheme(
        data:SliderTheme.of(context).copyWith(trackHeight:3,thumbShape:const RoundSliderThumbShape(enabledThumbRadius:6),overlayShape:const RoundSliderOverlayShape(overlayRadius:12),activeTrackColor:gold,inactiveTrackColor:gold.withValues(alpha:.25),thumbColor:gold),
        child:Slider(value:value,onChanged:seekable?(v)=>widget.player.seek(Duration(milliseconds:(v*dur.inMilliseconds).round())):null),
       )),
       Text(widget.isRadio?'مباشر':(dur==null?'--:--':_fmt(dur)),style:const TextStyle(color:pale,fontSize:10)),
      ]);
     }),
    ]),
   );
  },
 );
}
