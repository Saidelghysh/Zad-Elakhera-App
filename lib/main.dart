import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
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
import 'package:workmanager/workmanager.dart' hide TaskStatus;
import 'package:android_intent_plus/android_intent.dart';
import 'package:path_provider/path_provider.dart';
import 'package:archive/archive.dart';
import 'logo_data.dart';
import 'hero_data.dart';
import 'prayer_mosque_data.dart';
import 'opening_pages_data.dart';
import 'catalogue_data.dart';
import 'pre_prayer_sound.dart';
import 'arabic_search.dart';
import 'share_sadaqa.dart';
import 'khatma.dart';

const ink=Color(0xFF04231A), ink2=Color(0xFF073B2A), ink3=Color(0xFF0B4F36);
const gold=Color(0xFFD6B46A), pale=Color(0xFFF0DDAA), paper=Color(0xFFF7F0E2);
const api='https://www.mp3quran.net/api/v3';
final zadLogoBytes=base64Decode(zadLogoWebpBase64);
final umayyadSunsetBytes=base64Decode(umayyadSunsetWebpBase64);
final prayerMosqueBytes=base64Decode(prayerMosqueWebpBase64);
Widget zadLogo(double size)=>ClipRRect(borderRadius:BorderRadius.circular(size*0.22),child:Image.memory(zadLogoBytes,width:size,height:size,fit:BoxFit.cover,cacheWidth:(size*3).round(),cacheHeight:(size*3).round()));

const zadUpdateTask='zad_update_check';
const zadPrayerRenewalTask='zad_prayer_renewal';
const zadFixedUpdateUrl='https://github.com/Saidelghysh/Zad-Elakhera-Releases/releases/latest/download/app-release.apk';
// Incremented when the user taps the update notification while the app is
// already running; HomeScreen listens and opens the update dialog. A prefs
// flag covers the cold-start case.
final ValueNotifier<int> zadUpdateTapRevision=ValueNotifier<int>(0);
Future<void> zadMarkUpdateNotificationTapped()async{
 try{
  final prefs=await SharedPreferences.getInstance();
  await prefs.setBool('update_notification_tapped',true);
 }catch(_){}
 zadUpdateTapRevision.value++;
}

// Samsung/Android battery managers can kill background radio even while the
// foreground-service notification is visible. Opening the system battery
// optimization list needs no extra permission; the user picks the app and
// sets it to unrestricted. (Direct exemption request would need a manifest
// permission added by the CI workflow, which we cannot edit from here.)
Future<void> openBatteryOptimizationSettings()async{
 try{
  const intent=AndroidIntent(action:'android.settings.IGNORE_BATTERY_OPTIMIZATION_SETTINGS');
  await intent.launch();
 }catch(e){debugPrint('Battery settings open failed: $e');}
}
Future<void> showBackgroundRadioGuide(BuildContext context)async{
 await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
  backgroundColor:ink2,
  title:const Text('تشغيل البث في الخلفية',style:TextStyle(color:pale)),
  content:Text('حالة خدمة التشغيل في الخلفية: $zadBackgroundInitStatus\n\nعشان البث ما يفصلش لما تنزّل التطبيق أو تقفل الشاشة، اسمح لزاد الآخرة بالعمل دون قيود البطارية:\n\n1) اضغط «فتح إعدادات البطارية».\n2) اختر «زاد الآخرة» من القائمة.\n3) اختر «غير مقيد» (Unrestricted).\n\nعلى سامسونج كمان: الإعدادات ← العناية بالجهاز ← البطارية ← حدود استخدام الخلفية، وتأكد أن زاد الآخرة ليست في التطبيقات النائمة.',style:const TextStyle(color:Colors.white70,height:1.7)),
  actions:[
   TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('لاحقًا')),
   FilledButton.icon(onPressed:(){Navigator.pop(ctx);openBatteryOptimizationSettings();},icon:const Icon(Icons.battery_saver_rounded),label:const Text('فتح إعدادات البطارية')),
  ],
 ));
}
String zadBackgroundInitStatus='غير معروف';
bool zadIsNewerVersion(String latest,String current){
 List<int> parts(String v)=>v.replaceFirst(RegExp(r'^[vV]'),'').split('+').first.split('.').map((x)=>int.tryParse(x.replaceAll(RegExp(r'[^0-9].*$'),'').trim())??0).toList();
 int build(String v){final p=v.split('+');return p.length>1?(int.tryParse(p[1].replaceAll(RegExp(r'[^0-9]'),''))??0):0;}
 final a=parts(latest),b=parts(current);
 for(var i=0;i<3;i++){final x=i<a.length?a[i]:0,y=i<b.length?b[i]:0;if(x!=y)return x>y;}
 // Same visible version: a higher +build is still an update.
 return build(latest)>build(current);
}
// Safe file-name version: 'v2.3.61-rc1' -> '2.3.61' (never '2.3.611').
String zadSafeVersionForFile(String version){
 var v=version.trim().replaceFirst(RegExp(r'^[vV]'),'');
 v=v.split('-').first.split('+').first;
 v=v.replaceAll(RegExp(r'[^0-9.]'),'').replaceAll(RegExp(r'\.+'),'.');
 v=v.replaceAll(RegExp(r'^\.|\.$'),'');
 return v.isEmpty?'latest':v;
}
// Latest published version without burning the unauthenticated GitHub API
// quota (60/hr per IP, shared behind mobile NAT): the fixed download link
// redirects to .../releases/download/vX.Y.Z/app-release.apk, which proves
// both the version and that the APK asset exists. API is only a fallback,
// and there the .apk asset is verified before anyone is notified.
Future<({String version,String downloadUrl})?> zadFetchLatestRelease()async{
 try{
  final client=HttpClient()..connectionTimeout=const Duration(seconds:8);
  final req=await client.getUrl(Uri.parse(zadFixedUpdateUrl));
  req.followRedirects=false;
  req.headers.set('User-Agent','ZadAlAkhira');
  final resp=await req.close().timeout(const Duration(seconds:12));
  final loc=resp.headers.value('location');
  client.close(force:true);
  if(loc!=null){
   final m=RegExp(r'/releases/download/([^/]+)/app-release\.apk').firstMatch(loc);
   if(m!=null)return (version:m.group(1)!,downloadUrl:zadFixedUpdateUrl);
  }
 }catch(e){debugPrint('Update redirect check failed, trying API: $e');}
 try{
  final response=await http.get(Uri.parse('https://api.github.com/repos/Saidelghysh/Zad-Elakhera-Releases/releases/latest'),headers:const {'Accept':'application/vnd.github+json'}).timeout(const Duration(seconds:15));
  if(response.statusCode!=200)return null;
  final release=Map<String,dynamic>.from(jsonDecode(response.body) as Map);
  final latest=(release['tag_name']??'').toString();
  if(latest.isEmpty)return null;
  final assets=(release['assets'] as List? ?? const []).whereType<Map>().toList();
  final apk=assets.where((x)=>(x['name']??'').toString()=='app-release.apk').toList();
  if(apk.isEmpty)apk.addAll(assets.where((x)=>(x['name']??'').toString().toLowerCase().endsWith('.apk')));
  // Release exists but APK not uploaded yet: do not notify (and do not burn
  // the once-per-version flag) until the asset is really there.
  if(apk.isEmpty)return null;
  final url=(apk.first['browser_download_url']??'').toString();
  if(url.isEmpty)return null;
  return (version:latest,downloadUrl:url);
 }catch(e){debugPrint('Update API check failed: $e');return null;}
}
// A background APK download can finish after Android kills the UI process;
// the completion callback in the dead process never saved the path, forcing
// a full re-download. Recover completed update tasks from the downloader
// database on startup, and keep a global listener for completions while
// the app is alive but backgrounded.
Future<void> zadSaveCompletedUpdateDownload(String filename,String path)async{
 if(!filename.startsWith('zad-elakhera-')||!filename.endsWith('.apk'))return;
 final version=filename.substring('zad-elakhera-'.length,filename.length-4);
 try{
  final file=File(path);
  if(!await file.exists()||await file.length()<=1024*1024)return;
  final prefs=await SharedPreferences.getInstance();
  await prefs.setString('update_downloaded_path',path);
  await prefs.setString('update_downloaded_version','v$version');
 }catch(e){debugPrint('Save completed update download failed: $e');}
}
void zadRegisterUpdateDownloadListener(){
 try{
  FileDownloader().updates.listen((update)async{
   if(update is TaskStatusUpdate&&update.status==TaskStatus.complete){
    try{await zadSaveCompletedUpdateDownload(update.task.filename,await update.task.filePath());}catch(_){}
   }
  },onError:(Object e){debugPrint('Update download listener error: $e');});
 }catch(e){debugPrint('Update download listener registration failed: $e');}
}
Future<void> zadRecoverCompletedUpdateDownload()async{
 try{
  await FileDownloader().start(autoCleanDatabase:true);
  final records=await FileDownloader().database.allRecords();
  for(final record in records){
   if(record.status==TaskStatus.complete){
    try{await zadSaveCompletedUpdateDownload(record.task.filename,await record.task.filePath());}catch(_){}
   }
  }
 }catch(e){debugPrint('Recover completed update download failed: $e');}
}
// Daily background renewal: prayer alerts are scheduled 30 days ahead, so
// without this a user who never opens the app loses adhan on day 31.
Future<void> zadRenewPrayerAlerts()async{
 try{
  // loadToday also rewrites the 31-day widget schedule, so widgets keep
  // rolling to the next prayer even when adhan alerts are disabled.
  final times=await PrayerTimeService.loadToday();
  if(!await PrayerAlerts.isEnabled())return;
  await PrayerAlerts.schedule(times,background:true);
 }catch(e){debugPrint('Prayer alerts renewal failed: $e');}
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
  final release=await zadFetchLatestRelease();
  if(release==null)return;
  final latest=release.version;
  final installed=await PackageInfo.fromPlatform();
  if(!zadIsNewerVersion(latest,'${installed.version}+${installed.buildNumber}'))return;
  if(prefs.getString('update_last_notified_version')==latest)return;
  final plugin=FlutterLocalNotificationsPlugin();
  await plugin.initialize(const InitializationSettings(android:AndroidInitializationSettings('ic_stat_zad')),
   onDidReceiveNotificationResponse:(response){
    if(response.payload=='zad_update')zadMarkUpdateNotificationTapped();
   });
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
  try{WidgetsFlutterBinding.ensureInitialized();}catch(_){}
  if(task==zadUpdateTask)await zadCheckUpdateAndNotify();
  if(task==zadPrayerRenewalTask)await zadRenewPrayerAlerts();
  return true;
 });
}

Future<void> main() async {
 WidgetsFlutterBinding.ensureInitialized();
 // Perf (Said 2026-12-19: app heavy): cap decoded-image memory so full-page
 // Mushaf images cannot crowd out the rest of the app.
 PaintingBinding.instance.imageCache.maximumSizeBytes=64<<20;
 PaintingBinding.instance.imageCache.maximumSize=60;
 // Background audio: foreground media service + notification so live radio
 // and recitations keep playing when the app is minimized.
 try {
  await JustAudioBackground.init(
   androidNotificationChannelId:'com.saidelghysh.zad_elakhera.audio',
   androidNotificationChannelName:'زاد الآخرة — الصوت',
   androidNotificationOngoing:true,
   androidNotificationIcon:'drawable/ic_stat_zad',
   androidStopForegroundOnPause:false,
  ).timeout(const Duration(seconds:5));
  zadBackgroundInitStatus='مفعّلة';
 } catch (e) {
  // One retry: a transient failure here silently kills background radio
  // (playback dies when minimized) for the whole session.
  debugPrint('Background audio init failed, retrying once: $e');
  try {
   await JustAudioBackground.init(
    androidNotificationChannelId:'com.saidelghysh.zad_elakhera.audio',
    androidNotificationChannelName:'زاد الآخرة — الصوت',
    androidNotificationOngoing:true,
    androidNotificationIcon:'drawable/ic_stat_zad',
    androidStopForegroundOnPause:false,
   ).timeout(const Duration(seconds:5));
   zadBackgroundInitStatus='مفعّلة';
  } catch (e2) {
   zadBackgroundInitStatus='فشلت: $e2';
   debugPrint('Background audio init retry failed: $e2');
  }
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
  // Daily top-up of the 30-day adhan schedule (local calculation, no
  // network needed) so alerts never silently stop after 30 days.
  await Workmanager().registerPeriodicTask(
   'zad-prayer-renewal-periodic',zadPrayerRenewalTask,
   frequency:const Duration(hours:24),
   initialDelay:const Duration(hours:2),
   existingWorkPolicy:ExistingPeriodicWorkPolicy.keep,
   backoffPolicy:BackoffPolicy.linear,
   backoffPolicyDelay:const Duration(minutes:30),
  );
 } catch (e) {
  debugPrint('Update background check registration failed: $e');
 }
 zadRegisterUpdateDownloadListener();
 unawaited(zadRecoverCompletedUpdateDownload());
 runApp(const ZadApp());
}


// Offline audio (trial for Said, 2.3.21): explicit per-track download into
// app storage; downloaded tracks play from the local file with no internet.
// Live radio is never cached. Index persists in SharedPreferences.
class OfflineAudio{
 static final ValueNotifier<int> revision=ValueNotifier<int>(0);
 static final Map<String,double> progress={};
 static final Map<String,Map<String,String>> _index={};
 static Directory? _dir;
 static bool _loaded=false;
 static String _key(String url){
  var h=0x811c9dc5;
  for(final c in url.codeUnits){h^=c;h=(h*0x01000193)&0xffffffff;}
  final ext=url.toLowerCase().contains('.m4a')?'.m4a':'.mp3';
  return h.toRadixString(16).padLeft(8,'0')+ext;
 }
 static Future<Directory> _directory()async{
  if(_dir!=null)return _dir!;
  final base=await getApplicationSupportDirectory();
  _dir=Directory(base.path+'/offline_audio');
  if(!await _dir!.exists())await _dir!.create(recursive:true);
  return _dir!;
 }
 static Future<void> load()async{
  if(_loaded)return;_loaded=true;
  try{
   final prefs=await SharedPreferences.getInstance();
   final raw=prefs.getString('offline_audio_index_v1');
   if(raw!=null){
    final decoded=jsonDecode(raw) as Map;
    decoded.forEach((k,v){_index[k.toString()]=Map<String,String>.from((v as Map).map((a,b)=>MapEntry(a.toString(),b.toString())));});
   }
   final dir=await _directory();
   _index.removeWhere((url,meta)=>!File(dir.path+'/'+(meta['file']??'')).existsSync());
  }catch(e){debugPrint('Offline index load failed: $e');}
  revision.value++;
 }
 static Future<void> _save()async{
  final prefs=await SharedPreferences.getInstance();
  await prefs.setString('offline_audio_index_v1',jsonEncode(_index));
 }
 static bool isDownloaded(String url)=>_index.containsKey(url);
 static String? localPath(String url){
  final meta=_index[url];if(meta==null||_dir==null)return null;
  final path=_dir!.path+'/'+meta['file']!;
  return File(path).existsSync()?path:null;
 }
 static int get count=>_index.length;
 static int get totalBytes=>_index.values.fold(0,(a,m)=>a+(int.tryParse(m['size']??'0')??0));
 static List<MapEntry<String,Map<String,String>>> get items=>_index.entries.toList();
 static String formatSize(int bytes){
  if(bytes<1024*1024)return (bytes/1024).toStringAsFixed(0)+' KB';
  if(bytes<1024*1024*1024)return (bytes/1024/1024).toStringAsFixed(1)+' MB';
  return (bytes/1024/1024/1024).toStringAsFixed(2)+' GB';
 }
 static Future<String?> download(String url,String title,String album)async{
  await load();
  final existing=localPath(url);if(existing!=null)return existing;
  if(progress.containsKey(url))return null;
  progress[url]=0;revision.value++;
  try{
   final dir=await _directory();
   final fileName=_key(url);
   final part=File(dir.path+'/'+fileName+'.part');
   final client=http.Client();
   IOSink? sink;
   try{
    // Timeouts: a stalled connection must not freeze adhan scheduling or
    // leave progress spinning forever. The stream timeout is an idle
    // timeout between chunks, so slow-but-alive downloads still finish.
    final response=await client.send(http.Request('GET',Uri.parse(url)))
        .timeout(const Duration(seconds:30));
    if(response.statusCode!=200)throw Exception('HTTP ${response.statusCode}');
    final total=response.contentLength??0;
    var received=0;
    sink=part.openWrite();
    await for(final chunk in response.stream.timeout(const Duration(seconds:60))){
     sink.add(chunk);received+=chunk.length;
     if(total>0){progress[url]=received/total;revision.value++;}
    }
    await sink.close();sink=null;
   }catch(e){
    try{await sink?.close();}catch(_){}
    // Never leave orphaned .part files behind on failure.
    try{if(await part.exists())await part.delete();}catch(_){}
    rethrow;
   }finally{client.close();}
   final target=File(dir.path+'/'+fileName);
   if(await target.exists())await target.delete();
   await part.rename(target.path);
   final size=await target.length();
   if(size<1024)throw Exception('الملف المحمل غير مكتمل');
   _index[url]={'file':fileName,'title':title,'album':album,'size':size.toString()};
   await _save();
   return target.path;
  }catch(e){
   debugPrint('Offline download failed: $e');
   return null;
  }finally{
   progress.remove(url);revision.value++;
  }
 }
 static Future<void> delete(String url)async{
  final meta=_index.remove(url);
  if(meta!=null&&_dir!=null){
   final f=File(_dir!.path+'/'+meta['file']!);
   if(await f.exists())await f.delete();
  }
  await _save();revision.value++;
 }
 static Future<void> clearAll()async{
  for(final url in _index.keys.toList()){await delete(url);}
 }
}

class OfflineButton extends StatelessWidget{
 final String url;final String title;final String album;
 const OfflineButton({super.key,required this.url,required this.title,required this.album});
 @override Widget build(BuildContext context)=>ValueListenableBuilder<int>(
  valueListenable:OfflineAudio.revision,
  builder:(c,_,__){
   final p=OfflineAudio.progress[url];
   if(p!=null){
    return SizedBox(width:40,height:40,child:Stack(alignment:Alignment.center,children:[
     CircularProgressIndicator(value:p>0?p:null,color:gold,strokeWidth:2.5),
     Text('${(p*100).toStringAsFixed(0)}%',style:const TextStyle(color:pale,fontSize:8)),
    ]));
   }
   if(OfflineAudio.isDownloaded(url)){
    return IconButton(
     tooltip:'متاح أوفلاين — اضغط للحذف',
     icon:const Icon(Icons.download_done,color:gold,size:22),
     onPressed:()async{
      final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
       backgroundColor:ink2,
       title:const Text('حذف من الأوفلاين؟',style:TextStyle(color:pale)),
       content:Text(title,style:const TextStyle(color:Colors.white70)),
       actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('إلغاء')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('حذف')),
       ],
      ));
      if(ok==true)await OfflineAudio.delete(url);
     },
    );
   }
   return IconButton(
    tooltip:'تحميل للاستماع بدون إنترنت',
    icon:const Icon(Icons.download_outlined,color:gold,size:22),
    onPressed:()async{
     final path=await OfflineAudio.download(url,title,album);
     if(context.mounted){
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(path!=null?'تم التحميل — متاح الآن بدون إنترنت':'تعذر التحميل، تحقق من الاتصال وحاول مرة أخرى')));
     }
    },
   );
  },
 );
}

class ZadApp extends StatefulWidget {const ZadApp({super.key});@override State<ZadApp> createState()=>_ZadAppState();}
class _ZadAppState extends State<ZadApp> with WidgetsBindingObserver{
 final _messengerKey=GlobalKey<ScaffoldMessengerState>();
 final _navKey=GlobalKey<NavigatorState>();bool _fullPlayerOpen=false;
 final _audioKey=GlobalKey<_AudioScreenState>();
 final _mushafKey=GlobalKey<_MushafScreenState>();
 late final AudioPlayer player;
 late final Future<void> audioReady;
 bool audioReadyState=false;
 int tab=0;String title='';String subtitle='';bool radio=false;
 // Perf: only build a tab the first time it is opened. IndexedStack used to
 // build all five screens at startup, so audio-library network calls, the
 // Mushaf pack auto-download and two 1s timers all ran before first frame
 // of anything Said actually asked for.
 final Set<int> _visited={0};
 void _goTab(int i){setState((){tab=i;_visited.add(i);});if(i==2)WidgetsBinding.instance.addPostFrameCallback((_)=>_audioKey.currentState?.showMain());}
 // Startup verse plays with no on-screen player bar (Said: it shrinks the
 // Mushaf). Any user-started audio/radio clears this and shows the bar.
 bool _hidePlayerBar=false;
 String _curUrl='';bool _wantPlay=false;Duration _resumePos=Duration.zero;int _retryCount=0;Timer? _retryTimer;Timer? _stallTimer;Timer? _stableTimer;
 // Guards against the reconnect loop found in 2.3.21+45: player.stop()
 // inside _loadAndPlay emitted idle, which scheduled a reconnect that
 // restarted loading before the stream ever became ready (faster cut).
 bool _loading=false;int _loadGen=0;bool _liveOpen=false;bool _radioError=false;Timer? _connectTimer;
 // Cairo Quran Radio sources, in order, switched automatically on failure
 // (same behaviour as Said's website). Both are the Cairo broadcast:
 // 1) stable HTTPS mirror named "Holy Quran Radio Cairo" (no expiring
 //    token, verified continuous audio/mpeg), 2) the known Radiojar
 //    Cairo stream (redirects to http + token, upgraded to https).
 // Qurango mix/tarateel from the website are NOT Cairo, so they are not
 // used here (Said: Cairo radio is the one that must play).
 static const _cairoSources=['https://radio.xecod.com/station/quran-cairo','https://stream.radiojar.com/8s5u5tpdtwzuv'];
 int _radioSourceIndex=0;
 // True only for the Cairo broadcast. Other stations from the library must
 // reconnect to their own URL, never hijack to Cairo on a network blip.
 bool _isCairoRadio=false;
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);OfflineAudio.load();audioReady=_initializeAudio();_playStartupVerse();}
 @override void didChangeAppLifecycleState(AppLifecycleState state){
  // Returning to the app: if live radio should be playing but the stream
  // died while minimized, reconnect immediately instead of staying silent.
  if(state==AppLifecycleState.resumed&&_wantPlay&&_curUrl.startsWith('http')&&audioReadyState&&!(player.playing&&player.processingState==ProcessingState.ready)){_retryTimer?.cancel();_stallTimer?.cancel();_connectTimer?.cancel();_loading=false;_loadGen++;if(!radio)_resumePos=player.position;if(_isCairoRadio){_radioSourceIndex=(_radioSourceIndex+1)%_cairoSources.length;_curUrl=_cairoSources[_radioSourceIndex];}_loadAndPlay();}
 }
 Future<void> _playStartupVerse()async{
  try{
   final prefs=await SharedPreferences.getInstance();
   if(!(prefs.getBool('startup_verse_enabled')??true))return;
   await Future.delayed(const Duration(seconds:1));
   if(!mounted||_curUrl.isNotEmpty)return;
   // Al-Ahzab 56 complete, Saad Al-Ghamdi (everyayah exact-verse file, verified).
   await play('https://everyayah.com/data/Ghamadi_40kbps/033056.mp3','إِنَّ اللَّهَ وَمَلَائِكَتَهُ يُصَلُّونَ عَلَى النَّبِيِّ ۚ يَا أَيُّهَا الَّذِينَ آمَنُوا صَلُّوا عَلَيْهِ وَسَلِّمُوا تَسْلِيمًا',album:'الأحزاب 56 — سعد الغامدي',silentFail:true,hideBar:true);
  }catch(e){debugPrint('Startup verse skipped: $e');}
 }
 Future<void> _initializeAudio() async {
  // Create the player immediately; do not block playback on the optional
  // background-media service starting successfully.
  player=AudioPlayer(audioLoadConfiguration:const AudioLoadConfiguration(
   androidLoadControl:AndroidLoadControl(
    minBufferDuration:Duration(seconds:60),
    maxBufferDuration:Duration(seconds:180),
    bufferForPlaybackDuration:Duration(seconds:3),
    bufferForPlaybackAfterRebufferDuration:Duration(seconds:5),
    prioritizeTimeOverSizeThresholds:true,
   ),
   darwinLoadControl:DarwinLoadControl(preferredForwardBufferDuration:Duration(seconds:60)),
  ));
  player.playbackEventStream.listen((event) {}, onError:(Object e, StackTrace st) {
   debugPrint('Audio stream error: $e');
   if(_wantPlay&&_curUrl.startsWith('http')){_loading=false;_loadGen++;if(radio&&mounted)setState(()=>_radioError=true);_scheduleReconnect();}
  });
  player.playerStateStream.listen((state){
   if(_loading)return; // stop()/setAudioSource transients must not reconnect
   if(state.processingState==ProcessingState.ready&&state.playing){
    _stallTimer?.cancel();_connectTimer?.cancel();
    if(_radioError&&mounted)setState(()=>_radioError=false);
    // Only a genuinely stable stretch clears the retry counter, not a
    // momentary ready blip between reconnect attempts.
    _stableTimer?.cancel();
    _stableTimer=Timer(const Duration(seconds:30),(){
     if(_wantPlay&&player.playing&&player.processingState==ProcessingState.ready)_retryCount=0;
    });
   } else if(state.processingState==ProcessingState.buffering&&_wantPlay&&_curUrl.startsWith('http')){
    // Patient stall watchdog: give the stream real time to recover on its
    // own before forcing a fresh connection (new redirect token). A
    // transient pause (minimizing, switching apps, audio focus) must NEVER
    // clear _wantPlay: only an explicit user pause/close does that.
    _stableTimer?.cancel();
    _stallTimer?.cancel();
    final wait=_retryCount==0?20:math.min(40,20+_retryCount*5);
    _stallTimer=Timer(Duration(seconds:wait),(){
     if(_wantPlay&&!_loading&&player.processingState==ProcessingState.buffering){
      // Never leave an endless spinner: surface error + retry in the UI.
      if(radio&&mounted)setState(()=>_radioError=true);
      _scheduleReconnect();
     }
    });
   } else if(state.processingState==ProcessingState.completed&&radio&&_wantPlay){
    _stableTimer?.cancel();
    _scheduleReconnect();
   } else if(state.processingState==ProcessingState.completed){
    // Finished track: hide the player bar instead of leaving it fixed on
    // screen shrinking the Mushaf (Said). Live radio never completes, so
    // its bar stays until closed manually.
    _wantPlay=false;_stallTimer?.cancel();
    if(mounted&&!_hidePlayerBar)setState(()=>_hidePlayerBar=true);
    // Stop fully so the ongoing media notification leaves the shade when a
    // track (incl. the startup verse) finishes instead of sticking there.
    unawaited(player.stop().catchError((Object e){debugPrint('Stop after completion failed: $e');}));
   } else if(state.processingState==ProcessingState.idle&&!state.playing){
    _stallTimer?.cancel();_stableTimer?.cancel();
   }
  });
  await player.setVolume(1.0);
  if(mounted)setState(()=>audioReadyState=true);
 }
 @override void dispose(){WidgetsBinding.instance.removeObserver(this);_retryTimer?.cancel();_stallTimer?.cancel();_stableTimer?.cancel();_connectTimer?.cancel();if(audioReadyState)player.dispose();else audioReady.then((_)=>player.dispose());super.dispose();}
 Future<void> playCairoRadio() async {
  _radioSourceIndex=0;
  await play(_cairoSources[0],'إذاعة القرآن الكريم من القاهرة',album:'إذاعات القرآن',isRadio:true,isCairo:true);
 }
 Future<void> play(String url,String name,{String album='زاد الآخرة',bool isRadio=false,bool isCairo=false,bool silentFail=false,bool hideBar=false})async{
  _retryTimer?.cancel();_stallTimer?.cancel();_stableTimer?.cancel();_connectTimer?.cancel();_retryCount=0;_loading=false;_loadGen++;
  _resumePos=Duration.zero;_curUrl=url;radio=isRadio;_isCairoRadio=isRadio&&isCairo;title=name;subtitle=album;_wantPlay=true;_hidePlayerBar=hideBar;if(isRadio)_radioError=false;
  if(mounted)setState((){});
  // Said 2027-01-02: «والمشغل الجديد فين مش المفروض يظهر كامل زى التصميم»
  // — a user-started recitation opens the approved full player (panel 4)
  // directly; back returns to the list with the mini bar still there.
  // Radio keeps its live screen/card, startup verse stays bar-less.
  if(!isRadio&&!hideBar)_openFullPlayer();
  await _loadAndPlay(first:true,silentFail:silentFail);
  if(isRadio&&mounted){
   // One-time battery guide: foreground notification can be visible while
   // Samsung still kills the stream in the background.
   final prefs=await SharedPreferences.getInstance();
   if(!(prefs.getBool('battery_guide_shown')??false)){
    await prefs.setBool('battery_guide_shown',true);
    if(mounted)await showBackgroundRadioGuide(context);
   }
  }
 }
 void _openFullPlayer(){
  if(_fullPlayerOpen)return;
  final nav=_navKey.currentState;if(nav==null)return;
  _fullPlayerOpen=true;
  nav.push(MaterialPageRoute(builder:(_)=>ZadFullPlayer(player:player,title:title,subtitle:subtitle,onToggle:_togglePlayPause)))
   .whenComplete(()=>_fullPlayerOpen=false);
 }
 Future<void> _loadAndPlay({bool first=false,bool silentFail=false})async{
  if(_loading)return;
  _loading=true;final gen=++_loadGen;
  if(radio){
   // Independent connect watchdog: playerState events are ignored while
   // _loading, so a hung setAudioSource/play used to spin forever with no
   // error and no recovery (Said: stopped, just loading). 45s exceeds the
   // worst legitimate load path (stop 10s + redirect 8s + setSource 20s).
   // no audible ready state, surface the Arabic error + retry and reload
   // with a fresh redirect token.
   _connectTimer?.cancel();
   _connectTimer=Timer(const Duration(seconds:45),(){
    if(radio&&_wantPlay&&gen==_loadGen&&!(player.playing&&player.processingState==ProcessingState.ready)){
     _loading=false;_loadGen++;
     if(mounted)setState(()=>_radioError=true);
     _scheduleReconnect();
    }
   });
  }
  try{
   await audioReady;
   if(gen!=_loadGen)return;
   await player.stop().timeout(const Duration(seconds:10));
   if(gen!=_loadGen)return;
   await player.setVolume(1.0);
   final local=radio?null:(_curUrl.startsWith('file://')?Uri.parse(_curUrl).toFilePath():OfflineAudio.localPath(_curUrl));
   var sourceUrl=_curUrl;
   if(radio){
    // Radiojar redirects https -> http://nXX.radiojar.com/...?rj-tok=...
    // Android blocks cleartext http for ExoPlayer (no usesCleartextTraffic
    // in the manifest), so the stream could stall at "connecting" on the
    // device while curl worked. Resolve the redirect in Dart (not subject
    // to the cleartext policy) and upgrade the final URL to https, which
    // the same host serves fine (verified).
    try{
     final client=HttpClient()..connectionTimeout=const Duration(seconds:8);
     final req=await client.getUrl(Uri.parse(_curUrl));
     req.followRedirects=false;
     req.headers.set('User-Agent','Mozilla/5.0 ZadAlAkhera/2.3');
     final resp=await req.close().timeout(const Duration(seconds:8));
     final loc=resp.headers.value('location');
     // NEVER drain: if the server answers 200 with the live stream instead
     // of a redirect, draining consumes it forever and playback never
     // starts. Headers are all we need; force-close immediately.
     client.close(force:true);
     if(loc!=null&&loc.isNotEmpty){
      final resolved=Uri.parse(_curUrl).resolve(loc);
      sourceUrl=resolved.replace(scheme:'https').toString();
     }
    }catch(e){debugPrint('Radio redirect resolve failed, using original: $e');}
   }
   if(gen!=_loadGen)return;
   await player.setAudioSource(AudioSource.uri(local!=null?Uri.file(local):Uri.parse(sourceUrl),
    headers:local!=null?null:const {'User-Agent':'Mozilla/5.0 ZadAlAkhera/2.3'},
    tag:MediaItem(id:_curUrl,title:title,album:radio?'بث مباشر — زاد الآخرة':subtitle,artist:'زاد الآخرة',genre:radio?'إذاعة القرآن الكريم':null,displayTitle:title,displaySubtitle:radio?'بث مباشر • إذاعة القرآن الكريم':subtitle,displayDescription:radio?'استمع للبث المباشر من تطبيق زاد الآخرة':subtitle)),preload:false).timeout(const Duration(seconds:20));
   if(gen!=_loadGen)return;
   // Do NOT await play(): its future completes only when playback pauses
   // or finishes, which kept _loading=true for the whole stream and
   // disabled the stall watchdog/reconnect (connecting forever / instant
   // cut on minimize with no recovery).
   if(!radio&&_resumePos>Duration.zero){try{await player.seek(_resumePos);}catch(_){}}
   _loading=false;
   unawaited(player.play().catchError((Object e){
    debugPrint('play() failed: $e');
    if(_wantPlay&&_curUrl.startsWith('http')){if(radio&&mounted)setState(()=>_radioError=true);_scheduleReconnect();}
   }));
  }catch(e,st){
   debugPrint('Audio playback failed for $_curUrl: $e\n$st');
   if(_wantPlay&&_curUrl.startsWith('http')){_loading=false;if(first&&radio&&mounted)setState(()=>_radioError=true);_scheduleReconnect();}
   else if(first&&!silentFail)_messengerKey.currentState?.showSnackBar(SnackBar(content:Text(radio?'البث المباشر يحتاج إلى اتصال بالإنترنت':'تعذر تشغيل الصوت، تحقق من الاتصال أو حمّل المقطع أوفلاين')));
  }finally{
   if(gen==_loadGen)_loading=false;
  }
 }
 Future<void> _togglePlayPause()async{
  if(player.playing){_wantPlay=false;_retryTimer?.cancel();_stallTimer?.cancel();_stableTimer?.cancel();_connectTimer?.cancel();await player.pause();}
  else if(radio&&player.processingState!=ProcessingState.ready){
   // Resume the station the user actually chose, not always Cairo.
   if(_isCairoRadio||_curUrl.isEmpty)await playCairoRadio();
   else await play(_curUrl,title,album:subtitle,isRadio:true);
  }
  else{_wantPlay=true;await player.play();}
 }
 // Close button: stop playback (and radio reconnect) and hide the bar
 // completely; playing anything new shows it again via play().
 Future<void> _closePlayer()async{
  _wantPlay=false;_retryTimer?.cancel();_stallTimer?.cancel();_stableTimer?.cancel();_connectTimer?.cancel();_loading=false;_loadGen++;
  if(mounted)setState(()=>_hidePlayerBar=true);
  await player.stop();
 }
 Future<void> _openLive()async{setState(()=>_liveOpen=true);}
 Future<void> _liveToggle()async{
  // In-place Cairo radio toggle for the home card (Said: the card itself
  // is the player, it must not open a screen inside).
  if(radio&&_curUrl.isNotEmpty&&(player.playing||player.processingState==ProcessingState.ready)){
   await _togglePlayPause();
  }else{
   await playCairoRadio();
  }
 }
 void _scheduleReconnect(){
  if(!_wantPlay||!_curUrl.startsWith('http')||_loading)return;
  if(!radio&&player.position>Duration.zero)_resumePos=player.position;
  if(_retryTimer?.isActive??false)return;
  // Never interrupt a stream that is actually playing.
  if(player.playing&&player.processingState==ProcessingState.ready)return;
  _retryCount++;
  // Bounded retries: after ~40 attempts the error UI with its retry button
  // is the way back, instead of an endless 30s loop on a dead network.
  if(_retryCount>60){if(radio&&mounted)setState(()=>_radioError=true);return;}
  // Switch to the next Cairo source on failure, like the website does.
  // Non-Cairo stations keep their own URL.
  if(_isCairoRadio){
   _radioSourceIndex=(_radioSourceIndex+1)%_cairoSources.length;
   _curUrl=_cairoSources[_radioSourceIndex];
  }
  const delays=[1,2,4,8,15,30,60];
  final delay=Duration(seconds:delays[math.min(_retryCount-1,delays.length-1)]);
  debugPrint('Audio reconnect #$_retryCount in ${delay.inSeconds}s resume=$_resumePos');
  _retryTimer=Timer(delay,(){
   if(_wantPlay&&!_loading&&!(player.playing&&player.processingState==ProcessingState.ready))_loadAndPlay();
  });
 }
 @override Widget build(BuildContext context){
  Widget pageAt(int i){
   if(!_visited.contains(i))return const SizedBox.shrink();
   return switch(i){
    0=>HomeScreen(active:tab==0,go:_goTab,player:player,isRadioCurrent:radio&&_curUrl.isNotEmpty,radioError:_radioError,onRadioToggle:_liveToggle,openLibrarySection:(i){_goTab(2);WidgetsBinding.instance.addPostFrameCallback((_)=>_audioKey.currentState?.openSection(i));}),
    1=>MushafScreen(key:_mushafKey,onHome:()=>_goTab(0)),
    2=>AudioScreen(key:_audioKey,onPlay:play,onOpenLive:_openLive),
    3=>PrayerScreen(active:tab==3,onPlay:play),
    _=>const AzkarScreen(),
   };
  }
  final pages=[for(var i=0;i<5;i++)TickerMode(enabled:tab==i,child:pageAt(i))];
  return MaterialApp(
   scaffoldMessengerKey:_messengerKey,navigatorKey:_navKey,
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
   home:PopScope(
    canPop:false,
    onPopInvokedWithResult:(didPop,result){
     if(didPop)return;
     if(_liveOpen){setState(()=>_liveOpen=false);return;} // back leaves live screen, broadcast keeps playing
     // Phone back button: step back inside sections first, then home;
     // only exit from the home tab itself.
     if(tab==2&&(_audioKey.currentState?.handleBack()??false))return;
     if(tab==1&&(_mushafKey.currentState?.handleBack()??false))return;
     if(tab!=0){_goTab(0);return;}
     SystemNavigator.pop();
    },
    child:Scaffold(
    body:SafeArea(child:_liveOpen
     ?LiveRadioScreen(player:player,isCurrentRadio:radio&&_curUrl.isNotEmpty,hasError:_radioError,onBack:()=>setState(()=>_liveOpen=false),onToggle:_liveToggle,onRetry:playCairoRadio,onClosePlayer:_closePlayer)
     :Column(children:[
     Expanded(child:IndexedStack(index:tab,children:pages)),
     // Never two players for the same broadcast (Said): on Home the radio
     // card itself is the player, so the bottom bar stays hidden there
     // while radio is current; it appears only on screens without the
     // card, and returning Home hides it again without touching playback.
     if(audioReadyState&&!_hidePlayerBar&&title.isNotEmpty&&!(radio&&_curUrl.isNotEmpty&&tab==0))MiniPlayer(player:player,title:title,subtitle:subtitle,isRadio:radio,onClose:_closePlayer,onToggle:_togglePlayPause,onExpand:radio?null:_openFullPlayer),
    ])),
    bottomNavigationBar:(_liveOpen||tab==1)?null:NavigationBarTheme(data:NavigationBarThemeData(iconTheme:WidgetStateProperty.resolveWith((states)=>IconThemeData(color:states.contains(WidgetState.selected)?gold:paper.withValues(alpha:.82),size:24))),child:NavigationBar(
     height:66,
     // Emerald bar with gold selection so icons/labels stay readable
     // (the cream bar rendered washed-out on Said's device).
     backgroundColor:ink2,
     surfaceTintColor:Colors.transparent,
     indicatorColor:gold.withValues(alpha:.28),
     labelTextStyle:WidgetStateProperty.resolveWith((states)=>TextStyle(color:states.contains(WidgetState.selected)?gold:paper.withValues(alpha:.82),fontSize:12,fontWeight:states.contains(WidgetState.selected)?FontWeight.bold:FontWeight.w600)),
     selectedIndex:tab,
     onDestinationSelected:_goTab,
     destinations:const[
      NavigationDestination(icon:Icon(Icons.home_outlined),selectedIcon:Icon(Icons.home),label:'الرئيسية'),
      NavigationDestination(icon:Icon(Icons.menu_book_outlined),selectedIcon:Icon(Icons.menu_book),label:'المصحف'),
      NavigationDestination(icon:Icon(Icons.library_music_outlined),selectedIcon:Icon(Icons.library_music),label:'المكتبة'),
      NavigationDestination(icon:Icon(Icons.mosque_outlined),selectedIcon:Icon(Icons.mosque),label:'الصلاة'),
      NavigationDestination(icon:Icon(Icons.auto_awesome_outlined),selectedIcon:Icon(Icons.auto_awesome),label:'الأذكار'),
     ],
    )),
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
 static DateTime? _lastLocationCheck;
 // Bumped when GPS moves the coordinates materially, so Home/Prayer screens
 // reload times instead of showing (and scheduling from) the stale place.
 static final ValueNotifier<int> locationRevision=ValueNotifier<int>(0);
 static bool get locationStale=>_lastLocationCheck==null||
  DateTime.now().difference(_lastLocationCheck!)>const Duration(minutes:30);
 static String calculationMethod='auto';
 static Map<String,int> minuteOffsets={};
 static bool use24Hour=true;
 static String language='ar';
 static Future<void> loadSettings()async{
  final prefs=await SharedPreferences.getInstance();
  calculationMethod=prefs.getString('calc_method')??'auto';
  use24Hour=prefs.getBool('time_24h')??true;
  language=prefs.getString('app_language')??'ar';
  minuteOffsets={};
  for(final k in ['Fajr','Sunrise','Dhuhr','Asr','Maghrib','Isha'])minuteOffsets[k]=prefs.getInt('offset_$k')??0;
 }
 static String displayTime(String value){
  final parts=value.split(' ').first.split(':');
  var h=int.parse(parts[0]);final m=parts[1];
  if(use24Hour)return '${h.toString().padLeft(2,'0')}:$m';
  final suffix=h>=12?'م':'ص';h=h%12;if(h==0)h=12;
  return '$h:$m $suffix';
 }
 static Future<void> clearCache()async{
  final prefs=await SharedPreferences.getInstance();
  for(final k in prefs.getKeys().where((k)=>k.startsWith('prayer_times_')).toList())await prefs.remove(k);
 }
 static String _dateKey(DateTime d)=>'prayer_times_${calculationMethod}_${minuteOffsets.values.join('_')}_${latitude.toStringAsFixed(3)}_${longitude.toStringAsFixed(3)}_${d.year.toString().padLeft(4,'0')}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
 static String _format(DateTime value){
  final local=value.toLocal();
  return local.hour.toString().padLeft(2,'0')+':'+local.minute.toString().padLeft(2,'0');
 }
 static Future<void> _loadSavedLocation()async{
  await loadSettings();
  final prefs=await SharedPreferences.getInstance();
  latitude=prefs.getDouble('prayer_latitude')??fallbackLatitude;
  longitude=prefs.getDouble('prayer_longitude')??fallbackLongitude;
  locationLabel=prefs.getString('prayer_location_label')??'قطر (موقع افتراضي)';
  usingDeviceLocation=prefs.getBool('prayer_device_location')??false;
 }
 // Returns true when coordinates moved materially (~1 km+) or device
 // location replaced the fallback, so callers can refresh times/alerts.
 static Future<bool> ensureLocation({bool force=false})async{
  await _loadSavedLocation();
  if(!force && _checkedLocationThisSession)return false;
  final oldLat=latitude,oldLon=longitude,wasDevice=usingDeviceLocation;
  try{
   if(!await Geolocator.isLocationServiceEnabled())return false;
   var permission=await Geolocator.checkPermission();
   if(permission==LocationPermission.denied)permission=await Geolocator.requestPermission();
   if(permission==LocationPermission.denied || permission==LocationPermission.deniedForever || permission==LocationPermission.unableToDetermine)return false;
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
   return !wasDevice||(latitude-oldLat).abs()>0.01||(longitude-oldLon).abs()>0.01;
  }catch(e){
   debugPrint('Location lookup failed; using saved coordinates: $e');
   return false;
  }finally{
   _checkedLocationThisSession=true;
   _lastLocationCheck=DateTime.now();
  }
 }
 static Map<String,dynamic> calculate(DateTime date){
  final auto=(latitude>=24.4 && latitude<=26.3 && longitude>=50.5 && longitude<=51.8)
      ?CalculationMethodParameters.qatar()
      :(latitude>=22.0 && latitude<=32.0 && longitude>=24.0 && longitude<=37.0)
       ?CalculationMethodParameters.egyptian()
       :(latitude>=16.0 && latitude<=33.0 && longitude>=34.0 && longitude<=56.0)
        ?CalculationMethodParameters.ummAlQura()
        :CalculationMethodParameters.muslimWorldLeague();
  final parameters=switch(calculationMethod){
   'qatar'=>CalculationMethodParameters.qatar(),
   'egyptian'=>CalculationMethodParameters.egyptian(),
   'ummAlQura'=>CalculationMethodParameters.ummAlQura(),
   'muslimWorldLeague'=>CalculationMethodParameters.muslimWorldLeague(),
   'karachi'=>CalculationMethodParameters.karachi(),
   'northAmerica'=>CalculationMethodParameters.northAmerica(),
   'dubai'=>CalculationMethodParameters.dubai(),
   'kuwait'=>CalculationMethodParameters.kuwait(),
   'turkiye'=>CalculationMethodParameters.turkiye(),
   'gulfRegion'=>CalculationMethodParameters.gulfRegion(),
   _=>auto,
  };
  final times=PrayerTimes(
   coordinates:Coordinates(latitude,longitude),
   date:DateTime(date.year,date.month,date.day),
   calculationParameters:parameters,
  );
  String adj(String k,DateTime t)=>_format(t.add(Duration(minutes:minuteOffsets[k]??0)));
  return {'Fajr':adj('Fajr',times.fajr),'Sunrise':adj('Sunrise',times.sunrise),'Dhuhr':adj('Dhuhr',times.dhuhr),'Asr':adj('Asr',times.asr),'Maghrib':adj('Maghrib',times.maghrib),'Isha':adj('Isha',times.isha)};
 }
 static bool _validTimes(Map<String,dynamic> t){
  // A truncated/corrupt cached map must never reach the UI, where parsing
  // 'null' would crash Home/Prayer build.
  final re=RegExp(r'^\d{1,2}:\d{2}$');
  for(final k in ['Fajr','Sunrise','Dhuhr','Asr','Maghrib','Isha']){
   if(!re.hasMatch((t[k]??'').toString().split(' ').first))return false;
  }
  return true;
 }
 static Future<Map<String,dynamic>> loadToday()async{
  // Perf: never block first content on GPS (up to 12s + permission).
  // Show times for the saved/default location instantly; when GPS then
  // moves the coordinates materially, refresh the UI and reschedule the
  // adhan for the real place instead of the pre-GPS one.
  await _loadSavedLocation();
  unawaited(ensureLocation().then((changed)async{
   if(!changed)return;
   await clearCache();
   locationRevision.value++;
   try{
    if(await PrayerAlerts.isEnabled()){
     await PrayerAlerts.schedule(calculate(DateTime.now()));
    }
   }catch(e){debugPrint('Reschedule after GPS move failed: $e');}
  }).catchError((Object e){debugPrint('Background location refresh failed: $e');}));
  final today=DateTime.now();
  final prefs=await SharedPreferences.getInstance();
  final cached=prefs.getString(_dateKey(today));
  Map<String,dynamic>? timings;
  if(cached!=null){try{final t=Map<String,dynamic>.from(jsonDecode(cached) as Map);if(_validTimes(t))timings=t;}catch(_){}}
  if(timings==null){
   timings=calculate(today);
   await prefs.setString(_dateKey(today),jsonEncode(timings));
  }
  // Keep the home-screen widgets alive without the app: hand native a
  // 31-day prayer schedule so it can roll to the next prayer by itself.
  unawaited(writeWidgetSchedule());
  return timings;
 }
 // Writes 'widget_schedule' for the native widgets: one line per prayer
 // for the next 31 days, "epochMillis|name|displayTime|six display times
 // comma-joined". Native picks the first future entry, shows its day's
 // six times, and arms an alarm at that prayer to refresh. Without this
 // the widget only ever showed the next prayer from the last app open.
 static Future<void> writeWidgetSchedule()async{
  try{
   await _loadSavedLocation();
   const keys=['Fajr','Dhuhr','Asr','Maghrib','Isha'];
   const names=['الفجر','الظهر','العصر','المغرب','العشاء'];
   const six=['Fajr','Sunrise','Dhuhr','Asr','Maghrib','Isha'];
   final now=DateTime.now();
   final lines=<String>[];
   String? nextName;String? nextTime;String? todaySix;
   for(var d=0;d<31;d++){
    final day=DateTime(now.year,now.month,now.day).add(Duration(days:d));
    final t=calculate(day);
    final sixDisplay=[for(final k in six)displayTime(t[k].toString())].join(',');
    if(d==0)todaySix=sixDisplay.replaceAll(',',' • ');
    for(var i=0;i<keys.length;i++){
     final parts=t[keys[i]].toString().split(' ').first.split(':');
     final at=DateTime(day.year,day.month,day.day,int.parse(parts[0]),int.parse(parts[1]));
     lines.add('${at.millisecondsSinceEpoch}|${names[i]}|${displayTime(t[keys[i]].toString())}|$sixDisplay');
     if(nextName==null&&at.isAfter(now)){nextName=names[i];nextTime=displayTime(t[keys[i]].toString());}
    }
   }
   final prefs=await SharedPreferences.getInstance();
   await prefs.setString('widget_schedule',lines.join('\n'));
   if(todaySix!=null)await prefs.setString('widget_times',todaySix);
   if(nextName!=null&&nextTime!=null)await ZadNative.updateWidget(nextName,nextTime);
  }catch(e){debugPrint('Widget schedule write failed: $e');}
 }
 static Future<Map<String,dynamic>> forDate(DateTime date,{required Map<String,dynamic> todayTimes})async{
  await ensureLocation();
  final today=DateTime.now();
  if(date.year==today.year&&date.month==today.month&&date.day==today.day)return todayTimes;
  final prefs=await SharedPreferences.getInstance();
  final cached=prefs.getString(_dateKey(date));
  if(cached!=null){try{final t=Map<String,dynamic>.from(jsonDecode(cached) as Map);if(_validTimes(t))return t;}catch(_){}}
  final timings=calculate(date);
  await prefs.setString(_dateKey(date),jsonEncode(timings));
  return timings;
 }
 static Future<void> refreshLocationIfStale()async{
  if(!locationStale)return;
  final changed=await ensureLocation(force:true);
  if(!changed)return;
  await clearCache();
  locationRevision.value++;
  try{
   if(await PrayerAlerts.isEnabled()){
    await PrayerAlerts.schedule(calculate(DateTime.now()));
   }
  }catch(e){debugPrint('Reschedule after travel failed: $e');}
 }
 static Future<Map<String,dynamic>> refreshForCurrentLocation()async{
  await ensureLocation(force:true);
  final prefs=await SharedPreferences.getInstance();
  final keys=prefs.getKeys().where((k)=>k.startsWith('prayer_times_')).toList();
  for(final key in keys){await prefs.remove(key);}
  return loadToday();
 }
}

// Umm al-Qura Hijri conversion, in-app table 1440-1465 AH (no network).
// Verified: 19 Dec 2026 = 10 Rajab 1448. Day rolls over at local midnight.
const _ummAlQuraMonthDays=<List<int>>[[29,30,29,30,30,30,29,30,29,30,29,29],[30,29,30,29,30,30,29,30,30,29,30,29],[29,30,29,30,29,30,29,30,30,29,30,29],[30,29,30,29,30,29,30,29,30,29,30,30],[29,30,29,30,30,29,29,30,29,30,29,30],[29,30,30,30,29,30,29,29,30,29,29,30],[29,30,30,30,29,30,30,29,29,30,29,29],[30,29,30,30,30,29,30,29,30,29,30,29],[29,30,29,30,30,29,30,30,29,30,29,30],[29,29,30,29,30,29,30,30,29,30,30,29],[30,29,30,29,29,30,29,30,29,30,30,29],[30,30,29,30,29,29,30,29,30,29,30,29],[30,30,30,29,30,29,29,30,29,30,29,30],[29,30,30,30,29,29,30,29,30,29,30,29],[29,30,30,30,29,30,29,30,29,30,29,30],[29,29,30,30,29,30,29,30,30,29,30,29],[30,29,29,30,29,30,29,30,30,30,29,30],[29,30,29,29,30,29,29,30,30,29,30,30],[30,29,30,29,29,30,29,29,30,30,29,30],[30,30,29,30,29,29,30,29,29,30,30,29],[30,30,29,30,29,30,29,30,29,29,30,30],[29,30,29,30,30,29,30,29,30,29,30,29],[30,29,30,29,30,29,30,29,30,30,29,30],[29,30,29,29,30,29,30,30,29,30,30,29],[30,29,30,29,29,30,29,30,29,30,30,30],[29,30,29,30,29,29,30,29,29,30,30,30]];
(int,int,int) hijriFromGregorian(DateTime date){
 // UTC day math: local DateTime.difference truncates 23-hour DST days and
 // would shift the Hijri date by one across DST transitions.
 var days=DateTime.utc(date.year,date.month,date.day)
     .difference(DateTime.utc(2018,9,11)).inDays;
 final totalDays=_ummAlQuraMonthDays.fold<int>(0,(a,y)=>a+y.fold<int>(0,(x,d)=>x+d));
 // Outside the 1440-1465 table (wrong phone clock, far future) fall back
 // to the arithmetic Islamic calendar instead of throwing RangeError
 // inside Home/Prayer build. It can differ from Umm al-Qura by a day,
 // which is why the table stays authoritative inside its range.
 if(days<0||days>=totalDays)return _hijriArithmetic(date);
 var year=1440;
 while(days>=_ummAlQuraMonthDays[year-1440].fold(0,(a,b)=>a+b)){days-=_ummAlQuraMonthDays[year-1440].fold(0,(a,b)=>a+b);year++;}
 var month=1;
 while(days>=_ummAlQuraMonthDays[year-1440][month-1]){days-=_ummAlQuraMonthDays[year-1440][month-1];month++;}
 return (year,month,days+1);
}
(int,int,int) _hijriArithmetic(DateTime date){
 final jd=DateTime.utc(date.year,date.month,date.day)
     .difference(DateTime.utc(1970,1,1)).inDays+2440588;
 var l=jd-1948440+10632;
 final n=(l-1)~/10631;
 l=l-10631*n+354;
 final j=((10985-l)~/5316)*((50*l)~/17719)+(l~/5670)*((43*l)~/15238);
 l=l-((30-j)~/15)*((17719*j)~/50)-(j~/16)*((15238*j)~/43)+29;
 final month=(24*l)~/709;
 final day=l-(709*month)~/24;
 final year=30*n+j-30;
 return (year,month,day);
}
String _arabicIndic(int n)=>n.toString().replaceAllMapped(RegExp(r'[0-9]'),(m)=>'٠١٢٣٤٥٦٧٨٩'[int.parse(m.group(0)!)]);
Widget hijriPill(){
 final now=DateTime.now();
 final h=hijriFromGregorian(now);
 const weekdays=['الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت','الأحد'];
 const months=['محرم','صفر','ربيع الأول','ربيع الآخر','جمادى الأولى','جمادى الآخرة','رجب','شعبان','رمضان','شوال','ذو القعدة','ذو الحجة'];
 const gregMonths=['يناير','فبراير','مارس','أبريل','مايو','يونيو','يوليو','أغسطس','سبتمبر','أكتوبر','نوفمبر','ديسمبر'];
 return Container(
  margin:const EdgeInsets.only(top:16),
  padding:const EdgeInsets.all(3),
  decoration:BoxDecoration(borderRadius:BorderRadius.circular(999),border:Border.all(color:gold,width:1.6)),
  child:Container(
   padding:const EdgeInsets.symmetric(horizontal:18,vertical:7),
   decoration:BoxDecoration(borderRadius:BorderRadius.circular(999),border:Border.all(color:gold.withValues(alpha:.75)),color:ink.withValues(alpha:.35)),
   child:Column(children:[
    Row(mainAxisAlignment:MainAxisAlignment.center,children:[
     const Icon(Icons.nightlight_round,color:gold,size:22),
     const SizedBox(width:10),
     Flexible(child:FittedBox(fit:BoxFit.scaleDown,child:Text('${weekdays[now.weekday-1]} ${_arabicIndic(h.$3)} ${months[h.$2-1]} ${_arabicIndic(h.$1)} هـ',style:const TextStyle(color:gold,fontSize:21,fontWeight:FontWeight.bold)))),
    ]),
    Text('${now.day} ${gregMonths[now.month-1]} ${now.year}',style:const TextStyle(color:paper,fontSize:12)),
   ]),
  ),
 );
}

class HomeScreen extends StatefulWidget{
 final bool active;
 final ValueChanged<int> go;
 final AudioPlayer player;
 final bool isRadioCurrent;
 final bool radioError;
 final Future<void> Function() onRadioToggle;
 final ValueChanged<int> openLibrarySection;
 const HomeScreen({super.key,this.active=true,required this.go,required this.player,required this.isRadioCurrent,required this.radioError,required this.onRadioToggle,required this.openLibrarySection});
 @override State<HomeScreen> createState()=>_HomeScreenState();
}
class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver{
 Future<Map<String,dynamic>>? prayerTimes;
 Timer? clock;
 DateTime now=DateTime.now();
 String _lastSeenDay=DateTime.now().toIso8601String().substring(0,10);
 void _onLocationRevision(){if(mounted)setState(()=>prayerTimes=_loadPrayerTimes());}
 void _onUpdateTap(){if(mounted)_checkForUpdate();}
 @override void initState(){super.initState();prayerTimes=_loadPrayerTimes();clock=Timer.periodic(const Duration(seconds:1),(_){if(mounted&&widget.active)setState(()=>now=DateTime.now());});WidgetsBinding.instance.addObserver(this);
  PrayerTimeService.locationRevision.addListener(_onLocationRevision);
  zadUpdateTapRevision.addListener(_onUpdateTap);
  if(!kDebugMode)Future.delayed(const Duration(seconds:3),()async{
   if(!mounted)return;
   // Ask once for notification permission so update alerts can reach the user.
   try{
    await PrayerAlerts.init();
    final android=PrayerAlerts.plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
    // After an update, replace previously scheduled (possibly silent-channel)
    // adhan notifications with the current channel/sound without requiring
    // the user to reopen prayer settings and save again.
    try{
     if(await PrayerAlerts.isEnabled()){
      final times=await prayerTimes;
      if(times!=null)await PrayerAlerts.schedule(times);
     }
    }catch(e){debugPrint('Adhan reschedule after update failed: $e');}
    final launch=await PrayerAlerts.plugin.getNotificationAppLaunchDetails();
    if(launch?.didNotificationLaunchApp==true&&launch?.notificationResponse?.payload=='zad_update'){
     if(mounted)_checkForUpdate();
     return;
    }
   }catch(e){debugPrint('Notification permission request failed: $e');}
   await _consumePendingIntents();
   if(mounted)_checkForUpdate(silent:true);
  });}
 @override void didChangeAppLifecycleState(AppLifecycleState state){
  if(state==AppLifecycleState.resumed&&!kDebugMode){
   zadCheckUpdateAndNotify(throttle:true);
   _consumePendingIntents();
   // Travel / DST / midnight while the app stayed in memory: refresh the
   // timezone, reload today's times and top up alerts for the new day.
   final todayKey=DateTime.now().toIso8601String().substring(0,10);
   if(todayKey!=_lastSeenDay){
    _lastSeenDay=todayKey;
    if(mounted)setState(()=>prayerTimes=_loadPrayerTimes());
    unawaited(()async{
     await PrayerAlerts.refreshTimeZone();
     try{
      if(await PrayerAlerts.isEnabled()){
       final times=await PrayerTimeService.loadToday();
       await PrayerAlerts.schedule(times);
      }
     }catch(e){debugPrint('Day-change reschedule failed: $e');}
    }());
   }
   unawaited(PrayerTimeService.refreshLocationIfStale());
  }
 }
 // Intents recorded while the app was dead/backgrounded: update-notification
 // tap, Fajr-notification tap, and an update APK that finished downloading
 // in the background after the UI process was killed.
 Future<void> _consumePendingIntents()async{
  try{
   final prefs=await SharedPreferences.getInstance();
   if(prefs.getBool('update_notification_tapped')==true){
    await prefs.remove('update_notification_tapped');
    if(mounted)_checkForUpdate();
    return;
   }
   if(prefs.getBool('zad_fajr_calls_pending')==true){
    await prefs.remove('zad_fajr_calls_pending');
    if(mounted)await zadRunFajrCalls(context);
    return;
   }
   final version=prefs.getString('update_downloaded_version');
   final path=prefs.getString('update_downloaded_path');
   if(version!=null&&path!=null&&prefs.getString('update_recovered_shown')!=version){
    final installed=await PackageInfo.fromPlatform();
    if(zadIsNewerVersion(version,'${installed.version}+${installed.buildNumber}')){
     final file=File(path);
     if(await file.exists()&&await file.length()>1024*1024){
      await prefs.setString('update_recovered_shown',version);
      if(mounted)await _showInstallFallback(path,version,
       permissionMissing:!(await ZadNative.canInstallPackages()),
       detail:'اكتمل تنزيل التحديث في الخلفية، وهو محفوظ داخل التطبيق وجاهز للتثبيت دون إعادة تنزيل.');
     }
    }
   }
  }catch(e){debugPrint('Consume pending intents failed: $e');}
 }
 @override void dispose(){WidgetsBinding.instance.removeObserver(this);clock?.cancel();PrayerTimeService.locationRevision.removeListener(_onLocationRevision);zadUpdateTapRevision.removeListener(_onUpdateTap);super.dispose();}
 Future<void> _shareApp() async {
  await SharePlus.instance.share(ShareParams(
   title:'زاد الآخرة',
   subject:'تطبيق زاد الآخرة — صدقة جارية',
   text:'تطبيق زاد الآخرة 🌙\nرفيقٌ إلى الطمأنينة والنور، يضم المصحف الشريف والأذكار ومواقيت الصلاة ومكتبة التلاوات.\nصدقة جارية على روح الحاج عبدالحميد إبراهيم الغايش رحمه الله.\n\nلتحميل التطبيق مباشرة (آخر إصدار):\nhttps://github.com/Saidelghysh/Zad-Elakhera-Releases/releases/latest/download/app-release.apk',
  ));
 }
 bool _updateDownloadActive=false;
 bool _isNewerVersion(String latest,String current)=>zadIsNewerVersion(latest,current);
 Future<void> _checkForUpdate({bool silent=false}) async {
  try{
   final release=await zadFetchLatestRelease();
   if(release==null)throw Exception('تعذر الوصول إلى صفحة الإصدارات');
   final latest=release.version;
   final installed=await PackageInfo.fromPlatform();
   if(!_isNewerVersion(latest,'${installed.version}+${installed.buildNumber}')){
    if(mounted&&!silent)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('أنت تستخدم أحدث إصدار من زاد الآخرة.')));
    return;
   }
   final download=release.downloadUrl;
   if(!mounted)return;
   showDialog(context:context,builder:(ctx)=>AlertDialog(
    backgroundColor:ink2,
    title:const Text('يتوفر تحديث جديد',style:TextStyle(color:pale)),
    content:Text('الإصدار المتاح: $latest\nاضغط «تحديث الآن» وسيتم التنزيل داخل التطبيق مباشرة مع شريط تقدم، ثم تظهر شاشة تثبيت أندرويد — بدون متصفح وبدون البحث عن ملفات. بياناتك وإعداداتك ستظل محفوظة.\n\nلو لم تظهر شاشة التثبيت، يمكنك تنزيل أحدث إصدار من الرابط الثابت وتثبيته فوق التطبيق دون حذف بياناتك.',style:const TextStyle(color:Colors.white70,height:1.6)),
    actions:[
     TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('لاحقًا')),
     FilledButton.icon(onPressed:(){Navigator.pop(ctx);_downloadAndInstallUpdate(download,latest);},icon:const Icon(Icons.system_update_alt),label:const Text('تحديث الآن')),
    ],
   ));
  }catch(e){
   if(mounted&&!silent)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر التحقق من التحديث: $e')));
  }
 }
 String _installFallbackMessage(String version,bool permissionMissing,String? detail){
  final buffer=StringBuffer('اكتمل تنزيل التحديث $version داخل التطبيق');
  if(permissionMissing){
   buffer.write('، لكن أندرويد يحتاج إذنك لتثبيت التطبيقات من زاد الآخرة.\n\nاضغط «فتح إعدادات السماح»، فعّل السماح لتطبيق زاد الآخرة، ثم ارجع واضغط «تثبيت الآن» — لن يتم التنزيل مرة أخرى.');
  }else{
   buffer.write('.\n\nاضغط «تثبيت الآن» لفتح شاشة تثبيت أندرويد. إذا لم تظهر، استخدم «تنزيل من الرابط الثابت».');
  }
  if(detail!=null)buffer.write('\n\n$detail');
  return buffer.toString();
 }
 Future<void> _showInstallFallback(String path,String version,{required bool permissionMissing,String? detail})async{
  if(!mounted)return;
  await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
   backgroundColor:ink2,
   title:Text(permissionMissing?'السماح بالتثبيت':'اكتمل التنزيل',style:const TextStyle(color:pale)),
   content:Text(_installFallbackMessage(version,permissionMissing,detail),style:const TextStyle(color:Colors.white70,height:1.6)),
   actions:[
    TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('لاحقًا')),
    TextButton.icon(onPressed:(){launchUrl(Uri.parse('https://github.com/Saidelghysh/Zad-Elakhera-Releases/releases/latest/download/app-release.apk'),mode:LaunchMode.externalApplication);},icon:const Icon(Icons.download_rounded),label:const Text('تنزيل من الرابط الثابت')),
    if(permissionMissing)TextButton.icon(onPressed:()=>ZadNative.openSettings('install'),icon:const Icon(Icons.settings_rounded),label:const Text('فتح إعدادات السماح')),
    FilledButton.icon(onPressed:(){Navigator.pop(ctx);_installDownloadedApk(path,version);},icon:const Icon(Icons.system_update_alt),label:const Text('تثبيت الآن')),
   ],
  ));
 }
 Future<void> _installDownloadedApk(String path,String version)async{
  final file=File(path);
  if(!await file.exists()||await file.length()<1024*1024){
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('ملف التحديث غير مكتمل، حاول التنزيل مرة أخرى.')));
   return;
  }
  if(!await ZadNative.canInstallPackages()){
   await _showInstallFallback(path,version,permissionMissing:true);
   return;
  }
  try{
   final result=await OpenFilex.open(path,type:'application/vnd.android.package-archive').timeout(const Duration(seconds:20));
   if(result.type==ResultType.done)return;
   debugPrint('APK installer did not open: ${result.type} ${result.message}');
   await _showInstallFallback(path,version,permissionMissing:result.type==ResultType.permissionDenied,detail:'لم تظهر شاشة التثبيت تلقائيًا، لكن ملف التحديث محفوظ داخل التطبيق.');
  }catch(e){
   debugPrint('APK installer launch failed: $e');
   await _showInstallFallback(path,version,permissionMissing:false,detail:'لم تظهر شاشة التثبيت تلقائيًا، لكن ملف التحديث محفوظ داخل التطبيق.');
  }
 }
 Future<void> _downloadAndInstallUpdate(String url,String version) async {
  if(_updateDownloadActive){
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تنزيل التحديث جارٍ بالفعل.')));
   return;
  }
  _updateDownloadActive=true;
  try{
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
   await FileDownloader().start(autoCleanDatabase:true);
   FileDownloader().configureNotification(
    running:const TaskNotification('زاد الآخرة','جارٍ تنزيل التحديث: {filename}'),
    complete:const TaskNotification('زاد الآخرة','اكتمل تنزيل {filename} — افتح التطبيق للتثبيت'),
    error:const TaskNotification('زاد الآخرة','تعذر تنزيل التحديث'),
    progressBar:true,
   );
   final safeVersion=zadSafeVersionForFile(version);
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
   final transfer=await FileDownloader().transfers.start(task);
   if(!mounted)return;

   var dialogOpen=true;
   var dialogShown=false;
   var closeRequested=false;
   var cancelRequested=false;
   void closeDialog(){
    if(!dialogOpen)return;
    dialogOpen=false;
    if(dialogShown&&mounted){
     Navigator.of(context,rootNavigator:true).pop();
    }else{
     // Completion beat the first frame: builder closes it as soon as shown,
     // instead of popping whatever route is underneath.
     closeRequested=true;
    }
   }

   // IMPORTANT: do not await this dialog. It is intentionally
   // non-dismissible; awaiting it before transfer.file deadlocked the old
   // flow at 100%, so completion/install code below was never reached.
   unawaited(showDialog<void>(context:context,barrierDismissible:false,builder:(ctx){
    dialogShown=true;
    if(closeRequested){
     WidgetsBinding.instance.addPostFrameCallback((_){
      if(ctx.mounted)Navigator.of(ctx,rootNavigator:true).pop();
     });
    }
    return PopScope(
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
      const Text('ستصلك أيضًا رسالة عند اكتمال التنزيل، وعند 100% ستظهر شاشة التثبيت أو خيارات بديلة.',style:TextStyle(color:Colors.white54,fontSize:11)),
     ]),
     actions:[
      TextButton(onPressed:(){
       cancelRequested=true;
       closeDialog();
       unawaited(FileDownloader().cancelTaskWithId(transfer.taskId));
      },child:const Text('إلغاء التنزيل')),
      TextButton.icon(onPressed:(){launchUrl(Uri.parse('https://github.com/Saidelghysh/Zad-Elakhera-Releases/releases/latest/download/app-release.apk'),mode:LaunchMode.externalApplication);},icon:const Icon(Icons.download_rounded),label:const Text('الرابط الثابت')),
     ],
    ),
   );}).whenComplete(()=>dialogOpen=false));

   File file;
   try{
    // Watchdog: no progress/status change for three minutes surfaces an
    // error/fallback instead of leaving the dialog stuck (including 100%).
    var lastProgress=transfer.progress;
    var lastStatus=transfer.status;
    var lastChange=DateTime.now();
    final completion=Completer<File>();
    final watchdog=Timer.periodic(const Duration(seconds:5),(_){
     if(completion.isCompleted)return;
     if(transfer.progress!=lastProgress||transfer.status!=lastStatus){
      lastProgress=transfer.progress;
      lastStatus=transfer.status;
      lastChange=DateTime.now();
     }else if(DateTime.now().difference(lastChange)>const Duration(minutes:3)){
      completion.completeError(TimeoutException('توقف تنزيل التحديث دون تقدم'));
     }
    });
    unawaited(()async{
     try{
      final downloaded=await transfer.file;
      if(!completion.isCompleted)completion.complete(downloaded);
     }catch(error,stack){
      if(!completion.isCompleted)completion.completeError(error,stack);
     }
    }());
    try{
     file=await completion.future.timeout(const Duration(minutes:30),onTimeout:(){
      throw TimeoutException('استغرق تنزيل التحديث وقتًا طويلًا');
     });
    }finally{
     watchdog.cancel();
    }
   }catch(e){
    closeDialog();
    if(cancelRequested)return;
    // If bytes reached disk despite a stalled final status, offer install
    // from the saved file instead of trapping the user in the dialog.
    try{
     final partial=File(await task.filePath());
     if((transfer.progress??0)>=1&&await partial.exists()&&await partial.length()>1024*1024){
      final prefs=await SharedPreferences.getInstance();
      await prefs.setString('update_downloaded_path',partial.path);
      await prefs.setString('update_downloaded_version',version);
      await _showInstallFallback(partial.path,version,permissionMissing:!(await ZadNative.canInstallPackages()),detail:'وصل التنزيل إلى 100% لكن تأكيد الاكتمال تأخر. يمكنك محاولة التثبيت الآن أو استخدام الرابط الثابت.');
      return;
     }
    }catch(_){}
    rethrow;
   }
   closeDialog();
   if(!await file.exists()||await file.length()<1024*1024)throw Exception('ملف التحديث غير مكتمل');
   final prefs=await SharedPreferences.getInstance();
   await prefs.setString('update_downloaded_path',file.path);
   await prefs.setString('update_downloaded_version',version);
   await _installDownloadedApk(file.path,version);
  }catch(e){
   debugPrint('Update download/install failed: $e');
   if(mounted)await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
     backgroundColor:ink2,
     title:const Text('تعذر إتمام التحديث',style:TextStyle(color:pale)),
     content:const Text('حدثت مشكلة أو توقف أثناء تنزيل التحديث داخل التطبيق. جرّب مرة أخرى، أو نزّل أحدث إصدار من الرابط الثابت وثبّته فوق التطبيق دون حذف بياناتك.',style:TextStyle(color:Colors.white70,height:1.6)),
     actions:[
      TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('إغلاق')),
      FilledButton.icon(onPressed:(){Navigator.pop(ctx);launchUrl(Uri.parse('https://github.com/Saidelghysh/Zad-Elakhera-Releases/releases/latest/download/app-release.apk'),mode:LaunchMode.externalApplication);},icon:const Icon(Icons.download_rounded),label:const Text('تنزيل من الرابط الثابت')),
     ],
    ));
  }finally{
   _updateDownloadActive=false;
  }
 }
 void _showSettings(){
  Navigator.push(context,MaterialPageRoute(builder:(_)=>ZadSettingsScreen(
   onUpdate:_checkForUpdate,onShare:_shareApp,onAbout:_showAbout)));
 }
 Future<void> _showAbout()async{
  final info=await PackageInfo.fromPlatform();
  if(!mounted)return;
  showAboutDialog(
   context:context,
   applicationName:'زاد الآخرة',
   applicationVersion:info.version,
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
    margin:const EdgeInsets.fromLTRB(16,12,16,2),
    padding:const EdgeInsets.symmetric(horizontal:17,vertical:13),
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
 @override Widget build(BuildContext context)=>Container(color:paper,child:CustomScrollView(slivers:[
  // Hero matching Said's approved reference: full-bleed sunset mosque,
  // gold title + sadaqa inside the image, analog clock on its side,
  // Hijri/Gregorian date and the dua for his father inside it too.
  SliverToBoxAdapter(child:Stack(children:[
   Image.memory(umayyadSunsetBytes,height:345,width:double.infinity,fit:BoxFit.cover,cacheWidth:1080),
   Positioned.fill(child:Container(decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.centerLeft,end:Alignment.centerRight,stops:[0,.52,.78,1],colors:[Color(0xF2032A1E),Color(0xB3032A1E),Color(0x33032A1E),Colors.transparent])))),
   Positioned.fill(child:Container(decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,stops:[0,.55,.82,1],colors:[Color(0x66031A12),Colors.transparent,Color(0x80031A12),Color(0xE6031A12)])))),
   _heroTimeOverlay(),
   Positioned(top:8,left:12,right:12,child:Row(mainAxisAlignment:MainAxisAlignment.end,children:[
    _heroIcon(Icons.settings,'إعدادات التطبيق',_showSettings),
    _heroIcon(Icons.info_outline_rounded,'حول التطبيق',_showAbout),
    Padding(padding:const EdgeInsets.only(left:6),child:Material(color:Colors.black26,shape:StadiumBorder(side:BorderSide(color:gold.withValues(alpha:.7))),child:InkWell(onTap:_checkForUpdate,borderRadius:BorderRadius.circular(999),child:const Padding(padding:EdgeInsets.symmetric(horizontal:10,vertical:7),child:Row(mainAxisSize:MainAxisSize.min,children:[Icon(Icons.system_update_alt_rounded,color:paper,size:16),SizedBox(width:4),Text('تحديث',style:TextStyle(color:paper,fontSize:12,fontWeight:FontWeight.bold))]))))),
    _heroIcon(Icons.share_rounded,'مشاركة التطبيق',_shareApp),
   ])),
   Positioned(left:18,top:52,width:230,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Text('زَادُ الآخِرَة',style:TextStyle(color:gold,fontSize:34,height:1.2,fontWeight:FontWeight.bold,shadows:[Shadow(color:Colors.black87,blurRadius:10)])),
    const SizedBox(height:4),
    Row(children:[Container(width:52,height:1,color:gold),const Padding(padding:EdgeInsets.symmetric(horizontal:6),child:Icon(Icons.auto_awesome,color:gold,size:14)),Container(width:52,height:1,color:gold)]),
    const SizedBox(height:5),
    const Text('صدقة جارية',style:TextStyle(color:paper,fontSize:20,fontWeight:FontWeight.bold,shadows:[Shadow(color:Colors.black87,blurRadius:8)])),
    const SizedBox(height:4),
    const Text('رفيقك اليومي للقرآن الكريم والذكر والعبادة',style:TextStyle(color:Colors.white70,fontSize:11,height:1.6,shadows:[Shadow(color:Colors.black87,blurRadius:8)])),
    const SizedBox(height:6),
    const Text('على روح الحاج عبدالحميد إبراهيم الغايش',style:TextStyle(color:pale,fontSize:12.5,fontWeight:FontWeight.bold,height:1.6,shadows:[Shadow(color:Colors.black87,blurRadius:8)])),
    const Text('اللهم اغفر له وارحمه واجعل هذا العمل نورًا في قبره، ولكل من نشرها وانتفع بها',style:TextStyle(color:Colors.white70,fontSize:10.5,height:1.6,shadows:[Shadow(color:Colors.black87,blurRadius:8)])),
   ])),
   // Clock raised opposite «صدقة جارية» (Said), large enough for its
   // numerals to read clearly, clear of the dua below.
   const Positioned(left:6,top:88,child:ZadAnalogClock(size:88)),
   Positioned(left:14,right:14,bottom:10,child:hijriPill()),
  ])),
  SliverToBoxAdapter(child:_countdownCard()),
  // Radio card = the player itself (Said): tapping it plays/pauses the
  // Cairo broadcast in place, same reference design, no inner screen.
  SliverToBoxAdapter(child:StreamBuilder<PlayerState>(stream:widget.player.playerStateStream,initialData:widget.player.playerState,builder:(context,snap){
   final state=snap.data;
   final playing=widget.isRadioCurrent&&(state?.playing??false)&&state?.processingState==ProcessingState.ready;
   final buffering=widget.isRadioCurrent&&!widget.radioError&&(state?.processingState==ProcessingState.loading||state?.processingState==ProcessingState.buffering);
   final status=widget.radioError?'تعذر الاتصال — اضغط للمحاولة مرة أخرى':buffering?'جارٍ الاتصال بالبث…':playing?'يُشغَّل الآن — اضغط للإيقاف':'تلاوة عطرة على مدار الساعة';
   // Card shape matches Said's first reference design: dark scenic
   // mosque-at-sunset card, red live dot, white/gold title on the right,
   // big gold play button with sound arcs on the left, waveform below.
   return Padding(padding:const EdgeInsets.fromLTRB(16,12,16,2),child:Material(color:const Color(0xFF032A1E),borderRadius:BorderRadius.circular(22),elevation:2,shadowColor:Colors.black26,child:InkWell(onTap:widget.onRadioToggle,borderRadius:BorderRadius.circular(22),child:ClipRRect(borderRadius:BorderRadius.circular(22),child:SizedBox(height:188,child:Stack(children:[
    Positioned.fill(child:Image.memory(umayyadSunsetBytes,fit:BoxFit.cover,cacheWidth:900)),
    Positioned.fill(child:Container(decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.centerRight,end:Alignment.centerLeft,stops:[0,.45,.78,1],colors:[Color(0xE6032A1E),Color(0x99032A1E),Color(0x4D032A1E),Color(0xB3032A1E)])))),
    Positioned.fill(child:Container(decoration:BoxDecoration(borderRadius:BorderRadius.circular(22),border:Border.all(color:gold,width:1.2)))),
    Positioned(right:18,top:14,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Row(mainAxisSize:MainAxisSize.min,children:[Container(width:9,height:9,decoration:BoxDecoration(shape:BoxShape.circle,color:playing?Colors.red:Colors.red.withValues(alpha:.55))),const SizedBox(width:7),const Text('بث مباشر',style:TextStyle(color:pale,fontSize:13.5,fontWeight:FontWeight.bold,shadows:[Shadow(color:Colors.black87,blurRadius:6)]))]),
     const SizedBox(height:2),
     const Text('إذاعة القرآن',style:TextStyle(color:Colors.white,fontSize:35,height:1.25,fontWeight:FontWeight.bold,shadows:[Shadow(color:Colors.black87,blurRadius:8)])),
     const Text('من القاهرة',style:TextStyle(color:gold,fontSize:30,height:1.25,fontWeight:FontWeight.bold,shadows:[Shadow(color:Colors.black87,blurRadius:8)])),
     const SizedBox(height:4),
     Text(status,style:TextStyle(color:widget.radioError?const Color(0xFFFFB4A2):Colors.white70,fontSize:12,shadows:const [Shadow(color:Colors.black87,blurRadius:6)])),
    ])),
    Positioned(left:16,top:32,child:SizedBox(width:124,height:124,child:Stack(alignment:Alignment.center,children:[
     for(final d in const [124.0,102.0,82.0])Container(width:d,height:d,decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:gold.withValues(alpha:playing ? .75:.4),width:1.3))),
     Container(width:64,height:64,decoration:BoxDecoration(shape:BoxShape.circle,gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xFFF0D79A),Color(0xFFC79A4B)]),border:Border.all(color:const Color(0xFF8A6A2F),width:1.6),boxShadow:const [BoxShadow(color:Colors.black45,blurRadius:10,offset:Offset(0,3))]),child:buffering?const Padding(padding:EdgeInsets.all(18),child:CircularProgressIndicator(color:Color(0xFF063F27),strokeWidth:3)):Icon(playing?Icons.pause:Icons.play_arrow,color:const Color(0xFF063F27),size:38)),
    ]))),
    Positioned(left:18,right:18,bottom:9,child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[for(final h in const [6.0,11.0,16.0,9.0,19.0,13.0,7.0,15.0,21.0,12.0,17.0,8.0,14.0,20.0,10.0,16.0,7.0,13.0,18.0,11.0,15.0,9.0,17.0,12.0,19.0,8.0,14.0,16.0,10.0,13.0])Expanded(child:AnimatedContainer(duration:const Duration(milliseconds:450),height:playing?(now.second.isEven?h:23-h):h*.5,margin:const EdgeInsets.symmetric(horizontal:1.5),decoration:BoxDecoration(color:gold.withValues(alpha:playing ? .9:.45),borderRadius:BorderRadius.circular(2))))])),
   ]))))));})),

  SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.fromLTRB(18,18,18,10),child:Row(children:[
   const Icon(Icons.auto_awesome,color:gold,size:18),const SizedBox(width:8),
   const Text('أقسام التطبيق',style:TextStyle(color:Color(0xFF063F27),fontSize:20,fontWeight:FontWeight.bold)),
   const Spacer(),
   TextButton(onPressed:()=>widget.go(2),child:const Text('عرض الكل ‹',style:TextStyle(color:Color(0xFF5A6B60),fontSize:12))),
  ]))),
  SliverPadding(padding:const EdgeInsets.symmetric(horizontal:16),sliver:SliverGrid.count(crossAxisCount:3,mainAxisSpacing:10,crossAxisSpacing:10,childAspectRatio:.80,children:[
   HomeTile(icon:Icons.auto_stories_rounded,title:'الختمة',sub:'تتبع وردك اليومي',tap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>KhatmaScreen(onContinue:(){Navigator.pop(context);widget.go(1);},surahLabel:(pg){try{final r=getPageData(pg).first;return '${_MushafScreenState.surahNames[int.parse(r['surah'].toString())-1]} • الآية ${r['start']}';}catch(_){return 'الصفحة $pg';}})))),
   HomeTile(icon:Icons.menu_book_rounded,title:'تلاوات نادرة',sub:'استمع وتدبر',tap:()=>widget.openLibrarySection(1)),
   HomeTile(icon:Icons.import_contacts_rounded,title:'المصحف',sub:'جميع السور',tap:()=>widget.go(1)),
   HomeTile(icon:Icons.volunteer_activism,title:'الأذكار',sub:'صباح ومساء',tap:()=>widget.openLibrarySection(4)),
   HomeTile(icon:Icons.mosque_rounded,title:'مواقيت الصلاة',sub:'حسب موقعك',tap:()=>widget.go(3)),
   HomeTile(icon:Icons.library_music,title:'ابتهالات',sub:'أدعية وأناشيد',tap:()=>widget.openLibrarySection(7)),
   HomeTile(icon:Icons.explore_rounded,title:'القبلة',sub:'اتجاه الكعبة المشرفة',tap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const QiblaScreen()))),
  ])),
  SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.fromLTRB(16,14,16,20),child:Container(padding:const EdgeInsets.symmetric(horizontal:18,vertical:16),decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),gradient:const LinearGradient(colors:[Color(0xFF0A5233),Color(0xFF032A1E)]),border:Border.all(color:gold)),child:const Column(children:[
   Text('﴿ إِنَّ هَٰذَا الْقُرْآنَ يَهْدِي لِلَّتِي هِيَ أَقْوَمُ ﴾',textAlign:TextAlign.center,style:TextStyle(color:pale,fontSize:16,height:1.9,fontWeight:FontWeight.bold)),
   Text('سورة الإسراء — الآية 9',style:TextStyle(color:gold,fontSize:11)),
  ])))),
 ]));

 // Said's idea: the sunset hero follows local time — bright morning,
 // sunset as-is, dark night with a moon. Drawn overlays only, zero new
 // assets, so the APK does not grow.
 int get _heroPhase{
  // By the user's actual location prayer times (Said): day after
  // sunrise, sunset around Maghrib, night after Isha until Fajr.
  try{
   final t=PrayerTimeService.calculate(now);
   int mins(String k){final p=t[k].toString().split(' ').first.split(':');return int.parse(p[0])*60+int.parse(p[1]);}
   final m=now.hour*60+now.minute;
   if(m>=mins('Isha')||m<mins('Fajr'))return 2;
   if(m>=mins('Maghrib')-45)return 1;
   if(m>=mins('Sunrise'))return 0;
   return 1; // Fajr..sunrise dawn glow
  }catch(_){
   final m=now.hour*60+now.minute;
   if(m>=300&&m<1020)return 0;
   if(m>=1020&&m<1170)return 1;
   return 2;
  }
 }
 Widget _heroTimeOverlay(){
  if(_heroPhase==1)return const SizedBox.shrink();
  if(_heroPhase==0)return Positioned.fill(child:Stack(children:[
   Positioned.fill(child:Container(decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,stops:[0,.55,1],colors:[Color(0x59FFF3C4),Color(0x1AFFF3C4),Colors.transparent])))),
   Positioned(top:18,right:34,child:Container(width:54,height:54,decoration:BoxDecoration(shape:BoxShape.circle,gradient:const RadialGradient(colors:[Color(0xFFFFF8DC),Color(0xFFFFD76A),Color(0x00FFD76A)]),boxShadow:const [BoxShadow(color:Color(0x99FFD76A),blurRadius:34,spreadRadius:10)]))),
  ]));
  return Positioned.fill(child:Stack(children:[
   Positioned.fill(child:Container(color:const Color(0x8C020D24))),
   for(final s in const [[.08,.10],[.18,.22],[.30,.08],[.44,.16],[.58,.06],[.70,.20],[.84,.12],[.93,.26],[.64,.30],[.24,.34]])
    Positioned(left:s[0]*360,top:s[1]*345,child:Container(width:2.4,height:2.4,decoration:const BoxDecoration(shape:BoxShape.circle,color:Color(0xCCFFFFFF)))),
   Positioned(top:20,right:36,child:SizedBox(width:46,height:46,child:Stack(children:[
    Container(width:42,height:42,decoration:const BoxDecoration(shape:BoxShape.circle,color:Color(0xFFF5EBC8),boxShadow:[BoxShadow(color:Color(0x66F5EBC8),blurRadius:24,spreadRadius:6)])),
    Positioned(left:14,top:-4,child:Container(width:38,height:38,decoration:const BoxDecoration(shape:BoxShape.circle,color:Color(0xFF0A1B33)))),
   ]))),
  ]));
 }
 Widget _heroIcon(IconData icon,String tooltip,VoidCallback onPressed)=>Padding(padding:const EdgeInsets.only(left:6),child:Material(color:Colors.black26,shape:CircleBorder(side:BorderSide(color:gold.withValues(alpha:.7))),child:IconButton(tooltip:tooltip,onPressed:onPressed,padding:const EdgeInsets.all(5),constraints:const BoxConstraints(minWidth:34,minHeight:34),icon:Icon(icon,color:paper,size:18))));

}

// Analog clock on the side of the home countdown card (Said asked for it
// in this update): emerald-gold, device local time, 1s tick, no images.
class ZadAnalogClock extends StatefulWidget{
 final double size;final bool roman;
 const ZadAnalogClock({super.key,this.size=64,this.roman=false});
 @override State<ZadAnalogClock> createState()=>_ZadAnalogClockState();
}
class _ZadAnalogClockState extends State<ZadAnalogClock>{
 Timer? _timer;
 @override void initState(){super.initState();_timer=Timer.periodic(const Duration(seconds:1),(_){if(mounted)setState((){});});}
 @override void dispose(){_timer?.cancel();super.dispose();}
 @override Widget build(BuildContext context)=>SizedBox(width:widget.size,height:widget.size,child:CustomPaint(painter:_ZadClockPainter(DateTime.now(),roman:widget.roman)));
}
class _ZadClockPainter extends CustomPainter{
 final DateTime now;final bool roman;
 _ZadClockPainter(this.now,{this.roman=false});
 @override void paint(Canvas canvas,Size size){
  final c=Offset(size.width/2,size.height/2);
  final r=size.width/2;
  // Ornate gold frame like the approved design: outer bead ring + double rim.
  canvas.drawCircle(c,r,Paint()..color=const Color(0xFF8A6A2F));
  canvas.drawCircle(c,r-2.5,Paint()..color=gold);
  canvas.drawCircle(c,r-6,Paint()..color=const Color(0xFF0A4A33));
  canvas.drawCircle(c,r-6,Paint()..color=gold.withValues(alpha:.65)..style=PaintingStyle.stroke..strokeWidth=1.2);
  canvas.drawCircle(c,r-13,Paint()..color=gold.withValues(alpha:.28)..style=PaintingStyle.stroke..strokeWidth=.8);
  for(var i=0;i<36;i++){
   final a=i*math.pi/18;
   canvas.drawCircle(c+Offset(math.sin(a)*(r-4),-math.cos(a)*(r-4)),i%3==0?1.7:1.1,Paint()..color=const Color(0xFF063F27));
  }
  final numerals=roman?const ['XII','I','II','III','IIII','V','VI','VII','VIII','IX','X','XI']:const ['١٢','١','٢','٣','٤','٥','٦','٧','٨','٩','١٠','١١'];
  for(var i=0;i<12;i++){
   final a=i*math.pi/6;
   final pos=c+Offset(math.sin(a)*(roman?r-19:r*.72),-math.cos(a)*(roman?r-19:r*.72));
   final tp=TextPainter(text:TextSpan(text:numerals[i],style:TextStyle(color:roman?gold:pale,fontSize:roman?r*.15:r*.26,fontWeight:FontWeight.w900)),textDirection:TextDirection.rtl)..layout();
   tp.paint(canvas,Offset(pos.dx-tp.width/2,pos.dy-tp.height/2));
  }
  if(roman){
   // Reference luxury face: dotted bead ring outside the rim.
   for(var i=0;i<48;i++){
    final a=i*math.pi/24;
    canvas.drawCircle(c+Offset(math.sin(a)*(r-1.5),-math.cos(a)*(r-1.5)),i%4==0?1.8:1.1,Paint()..color=gold);
   }
   // Crescent moon sub-dial in the lower half, as in the reference.
   final sub=c+Offset(0,r*.42);
   canvas.drawArc(Rect.fromCircle(center:sub,radius:r*.30),math.pi*.15,math.pi*.7,false,Paint()..color=gold.withValues(alpha:.8)..style=PaintingStyle.stroke..strokeWidth=1.2);
   canvas.drawCircle(sub+Offset(0,-r*.02),r*.13,Paint()..color=gold);
   canvas.drawCircle(sub+Offset(r*.06,-r*.06),r*.115,Paint()..color=const Color(0xFF0A4A33));
  }else{
   // Crescent accent above centre.
   canvas.drawCircle(c+Offset(0,-r*.30),r*.075,Paint()..color=gold);
   canvas.drawCircle(c+Offset(r*.035,-r*.325),r*.065,Paint()..color=const Color(0xFF0A4A33));
  }
  void hand(double angle,double len,double width,Color color){
   canvas.drawLine(c,c+Offset(math.sin(angle)*len,-math.cos(angle)*len),Paint()..color=color..strokeWidth=width..strokeCap=StrokeCap.round);
  }
  final hour=((now.hour%12)+now.minute/60)*math.pi/6;
  final minute=(now.minute+now.second/60)*math.pi/30;
  final second=now.second*math.pi/30;
  hand(hour,r*.42,4,roman?gold:pale);
  hand(minute,r*.62,2.8,roman?gold:pale);
  hand(second,r*.68,1.1,gold);
  canvas.drawCircle(c,3.4,Paint()..color=gold);
  canvas.drawCircle(c,1.6,Paint()..color=const Color(0xFF063F27));
 }
 @override bool shouldRepaint(_ZadClockPainter old)=>old.now.second!=now.second||old.roman!=roman;
}

class HomeTile extends StatelessWidget{
 final IconData icon;final String title,sub;final VoidCallback tap;final bool featured;
 const HomeTile({super.key,required this.icon,required this.title,required this.sub,required this.tap,this.featured=false});
 @override Widget build(BuildContext context)=>Material(color:const Color(0xFFFFFBF2),borderRadius:BorderRadius.circular(18),elevation:1.5,shadowColor:Colors.black26,child:InkWell(onTap:tap,borderRadius:BorderRadius.circular(18),child:Container(decoration:BoxDecoration(borderRadius:BorderRadius.circular(18),border:Border.all(color:gold.withValues(alpha:.55))),child:Column(children:[
  Padding(padding:const EdgeInsets.fromLTRB(6,12,6,2),child:Text(title,textAlign:TextAlign.center,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Color(0xFF063F27),fontWeight:FontWeight.bold,fontSize:14.5))),
  Text(sub,textAlign:TextAlign.center,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Color(0xFF5A6B60),fontSize:10)),
  const Spacer(),
  Container(margin:const EdgeInsets.fromLTRB(10,6,10,0),height:62,decoration:const BoxDecoration(color:Color(0xFFDCEEE2),borderRadius:BorderRadius.vertical(top:Radius.circular(60))),child:Center(child:Icon(icon,color:const Color(0xFF0A5233),size:38))),
 ]))));
}

List<int> _extractPackPartFile((String,String) args){
 // Runs in an isolate: read + unzip one part at a time so six ~18 MB zips
 // are never all resident in RAM on low-memory phones.
 final zip=ZipDecoder().decodeBytes(File(args.$1).readAsBytesSync());
 final written=<int>[];
 for(final f in zip.files){
  if(!f.isFile)continue;
  final name=f.name.split('/').last;
  if(!name.endsWith('.webp'))continue;
  final target=File('${args.$2}/$name');
  if(!(target.existsSync()&&target.lengthSync()>20000)){
   final tmp=File('${target.path}.tmp');
   tmp.writeAsBytesSync(f.content as List<int>,flush:true);
   tmp.renameSync(target.path);
  }
  final num=int.tryParse(name.substring(5,8))??0;
  if(num>0)written.add(num);
 }
 return written;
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
 final Set<int> _textFallback={};
 int? bookmark;
 String? reminderTime;
 PageController? _pageCtl;
 int _ctlRevision=-1;
 static const surahNames=['سورة الفاتحة','سورة البقرة','سورة آل عمران','سورة النساء','سورة المائدة','سورة الأنعام','سورة الأعراف','سورة الأنفال','سورة التوبة','سورة يونس','سورة هود','سورة يوسف','سورة الرعد','سورة إبراهيم','سورة الحجر','سورة النحل','سورة الإسراء','سورة الكهف','سورة مريم','سورة طه','سورة الأنبياء','سورة الحج','سورة المؤمنون','سورة النور','سورة الفرقان','سورة الشعراء','سورة النمل','سورة القصص','سورة العنكبوت','سورة الروم','سورة لقمان','سورة السجدة','سورة الأحزاب','سورة سبأ','سورة فاطر','سورة يس','سورة الصافات','سورة ص','سورة الزمر','سورة غافر','سورة فصلت','سورة الشورى','سورة الزخرف','سورة الدخان','سورة الجاثية','سورة الأحقاف','سورة محمد','سورة الفتح','سورة الحجرات','سورة ق','سورة الذاريات','سورة الطور','سورة النجم','سورة القمر','سورة الرحمن','سورة الواقعة','سورة الحديد','سورة المجادلة','سورة الحشر','سورة الممتحنة','سورة الصف','سورة الجمعة','سورة المنافقون','سورة التغابن','سورة الطلاق','سورة التحريم','سورة الملك','سورة القلم','سورة الحاقة','سورة المعارج','سورة نوح','سورة الجن','سورة المزمل','سورة المدثر','سورة القيامة','سورة الإنسان','سورة المرسلات','سورة النبأ','سورة النازعات','سورة عبس','سورة التكوير','سورة الانفطار','سورة المطففين','سورة الانشقاق','سورة البروج','سورة الطارق','سورة الأعلى','سورة الغاشية','سورة الفجر','سورة البلد','سورة الشمس','سورة الليل','سورة الضحى','سورة الشرح','سورة التين','سورة العلق','سورة القدر','سورة البينة','سورة الزلزلة','سورة العاديات','سورة القارعة','سورة التكاثر','سورة العصر','سورة الهمزة','سورة الفيل','سورة قريش','سورة الماعون','سورة الكوثر','سورة الكافرون','سورة النصر','سورة المسد','سورة الإخلاص','سورة الفلق','سورة الناس'];

 @override void initState(){
  super.initState();
  // Index is bundled (surahNames); no network loadSurahs() here — its
  // unawaited failure used to surface as an unhandled async error.
  SharedPreferences.getInstance().then((p){
   if(!mounted)return;
   setState((){
    page=(p.getInt('last_mushaf_page')??1).clamp(1,604).toInt();
    bookmark=p.getInt('mushaf_bookmark_page');
    reminderTime=p.getString('mushaf_reminder_time');_textMode=p.getBool('mushaf_text_mode')??false;_paperMode=(p.getInt('mushaf_paper_mode')??0).clamp(0,2).toInt();
    syncSurahFromPage(page);
    revision++;
   });
   // Said wants Mushaf offline/instant: fetch the fast pack automatically
   // in the background on first open (resumable, reuses cached pages).
   if(p.getBool('mushaf_pack_done')!=true)downloadAllPages();
  });
 }
 @override void dispose(){_pageCtl?.dispose();_dlProgress.dispose();super.dispose();}

 bool handleBack()=>false; // Said 2026-12-19: phone back returns straight to the main list/home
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
  await prefs.setInt('last_mushaf_page',v);khatmaRecordPage(v);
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
   color:_paperColor,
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
        child:QcfPage(pageNumber:p,h:h,theme:QcfThemeData(pageBackgroundColor:_paperColor,verseTextColor:_nightPaper?const Color(0xFFF3E7C4):const Color(0xFF28251F),verseNumberColor:_nightPaper?gold:const Color(0xFF9A7B2D),basmalaColor:_nightPaper?gold:ink,headerTextColor:_nightPaper?gold:ink,verseHeight:verseHeight)),
       )),
      ),
     ),
    ));
   }),
  );
 }

 // Coloured printed Madani pages (King Fahd Complex, Hafs, 1441 printing),
 // served per page from archive.org item Green-standard-39-1441
 // (CC BY-NC-ND 4.0 as listed on the item; attribution in About/settings
 // is unchanged, source noted here and in the test report).
 // Leaf mapping verified visually: leaf n(page+2) = printed page
 // (n3=page1 Al-Fatiha, n130=page128 Al-An'am, n295=page293 Al-Kahf,
 // n606=page604 An-Nas). Pages download on demand (~0.4-0.7 MB each)
 // and are cached in app documents, so viewed pages read offline.
 static final Map<int,Future<File>> _pageFiles={};
 // App-identity recolour (Said, 2026-12-19: «خلي الصفحات واخده طابع
 // التطبيق في اللون»): the printed bright-green/pink ornament is
 // remapped to the app emerald/gold identity. Only saturated pixels
 // change: greens -> deep emerald (darkened), pinks/reds -> gold.
 // Verse text is near-black/low-saturation and is left untouched, as
 // is the white page background. Processed once per page and cached
 // in mushaf_pages_emerald_v1 (cache-versioned folder, so pages cached
 // by older builds are recoloured too, reusing the old download).
 // Speed + offline (Said 2026-12-19: «بتتاخر في التحميل» + «عايزها
 // اوفلاين»): measured archive.org ~100-200 KB/s per connection, a
 // ~425 KB page took 2-4 s, then per-pixel recolour + PNG encode
 // (~2 MB file) added more delay and slower decode. Now: original JPG
 // is cached as-is and the emerald/gold look is a GPU ColorFilter
 // matrix at display time (instant, no processing, text stays black,
 // white becomes warm cream). Download-all fetches all 604 pages with
 // 6 parallel connections, resumable, reusing cached pages.
 static const _emeraldMatrix=<double>[
  0.744,-0.402,0.622,0,0.7,
  0.487,0.421,0.039,0,3.4,
  -0.319,0.199,1.001,0,-3.8,
  0,0,0,1,0];
 bool _textMode=false;
 // Paper tone inside the approved frame: 0 ivory (default), 1 white,
 // 2 night emerald. Text mode recolours paper+ink fully. Image mode
 // only tints the surround: the printed page itself is never filtered,
 // so diacritics/tajweed colours cannot be obscured (stated in picker).
 int _paperMode=0;
 Color get _paperColor=>switch(_paperMode){1=>Colors.white,2=>const Color(0xFF09241C),_=>paper};
 bool get _nightPaper=>_paperMode==2;
 Future<void> _setPaperMode(int v)async{
  setState(()=>_paperMode=v);
  final pr=await SharedPreferences.getInstance();
  await pr.setInt('mushaf_paper_mode',v);
 }
 void _showPaperPicker(){
  const options=[(0,'ورق عاجي','اللون الحالي الدافئ',Color(0xFFF6EED8)),(1,'ورق أبيض','أفتح وأوضح في النهار',Colors.white),(2,'ليلي زمردي','مريح للعين في الظلام',Color(0xFF09241C))];
  showModalBottomSheet(context:context,backgroundColor:ink2,shape:const RoundedRectangleBorder(borderRadius:BorderRadius.vertical(top:Radius.circular(28))),builder:(ctx)=>SafeArea(child:Padding(padding:const EdgeInsets.fromLTRB(18,16,18,18),child:Column(mainAxisSize:MainAxisSize.min,children:[
   const Row(mainAxisAlignment:MainAxisAlignment.center,children:[Icon(Icons.lightbulb_outline,color:gold,size:20),SizedBox(width:8),Text('لون ورق المصحف',style:TextStyle(color:pale,fontSize:18,fontWeight:FontWeight.bold))]),
   const SizedBox(height:6),
   const Text('داخل الإطار المعتمد نفسه. في وضع الصورة يبقى لون الصفحة المطبوعة كما هو حفاظًا على التشكيل، ويتغيّر ما حولها فقط؛ وفي وضع النص يتغيّر الورق والحبر معًا.',textAlign:TextAlign.center,style:TextStyle(color:Colors.white54,fontSize:11.5,height:1.7)),
   const SizedBox(height:14),
   for(final o in options)Padding(padding:const EdgeInsets.only(bottom:10),child:Material(color:ink,borderRadius:BorderRadius.circular(18),child:InkWell(
    borderRadius:BorderRadius.circular(18),
    onTap:(){Navigator.pop(ctx);_setPaperMode(o.$1);},
    child:Container(padding:const EdgeInsets.symmetric(horizontal:16,vertical:12),decoration:BoxDecoration(borderRadius:BorderRadius.circular(18),border:Border.all(color:_paperMode==o.$1?gold:gold.withValues(alpha:.25),width:_paperMode==o.$1?1.6:1)),child:Row(children:[
     Container(width:44,height:44,decoration:BoxDecoration(color:o.$4,borderRadius:BorderRadius.circular(12),border:Border.all(color:gold.withValues(alpha:.6))),alignment:Alignment.center,child:Text('بِسْمِ',style:TextStyle(color:o.$1==2?const Color(0xFFF3E7C4):ink,fontSize:13,fontWeight:FontWeight.bold))),
     const SizedBox(width:14),
     Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(o.$2,style:const TextStyle(color:pale,fontSize:16,fontWeight:FontWeight.bold)),Text(o.$3,style:const TextStyle(color:Colors.white54,fontSize:11.5))])),
     if(_paperMode==o.$1)const Icon(Icons.check_circle,color:gold,size:26),
    ])),
   ))),
  ]))));
 }
 bool _dlAll=false;int _dlDone=0;bool _dlCancel=false;
 final ValueNotifier<int> _dlProgress=ValueNotifier<int>(0);
 // Opening pages 1-2 only (Said 2026-12-19: version excellent except
 // Al-Fatiha and the next page): their large bright-green ornament
 // looked brighter than the app emerald and the facing-page spread
 // design sat offset to one edge. They get a one-time selective
 // recolour (saturated greens -> deep emerald, pinks/reds -> gold,
 // near-white -> warm cream, verse text untouched) cached as PNG in
 // mushaf_pages_emerald_v3, and are centred standalone with the full
 // ornate frame inside the screen (see printedPageImage). All other
 // pages keep the instant display-time matrix unchanged.
 Future<File> openingPageEmerald(File src,File dst,int p)async{
  final codec=await ui.instantiateImageCodec(await src.readAsBytes());
  final frame=await codec.getNextFrame();
  final full=frame.image;
  // Pre-crop to the standalone page rect (v3 cache): the displayed file
  // IS one complete page, so no OverflowBox alignment math can show
  // the facing page or offset it to an edge (Said screenshot 2026-12-19
  // showed pages 1+2 side by side with the old overflow layout).
  final double cropX=p==1?30:141;
  const double cropW=1209;
  final rec=ui.PictureRecorder();
  final canvas=Canvas(rec);
  canvas.drawImageRect(full,Rect.fromLTWH(cropX,0,cropW,full.height.toDouble()),Rect.fromLTWH(0,0,cropW,full.height.toDouble()),Paint());
  final img=await rec.endRecording().toImage(cropW.toInt(),full.height);
  final data=await img.toByteData(format:ui.ImageByteFormat.rawRgba);
  if(data==null)throw Exception('page decode failed');
  final px=data.buffer.asUint8List();
  for(var i=0;i<px.length;i+=4){
   final r=px[i],g=px[i+1],b=px[i+2];
   final mx=math.max(r,math.max(g,b)),mn=math.min(r,math.min(g,b));
   final sat=mx==0?0:(mx-mn)/mx;
   if(g>r*1.15&&g>b*1.05&&sat>0.25){
    px[i]=(mx*0.10).round();px[i+1]=(mx*0.48).round();px[i+2]=(mx*0.34).round();
   }else if(r>g*1.08&&r>b*1.05&&sat>0.18&&mx>89){
    px[i]=(mx*0.92).round();px[i+1]=(mx*0.70).round();px[i+2]=(mx*0.34).round();
   }else if(mx>235&&sat<0.12){
    px[i]=247;px[i+1]=240;px[i+2]=226;
   }
  }
  final completer=Completer<ui.Image>();
  ui.decodeImageFromPixels(px,img.width,img.height,ui.PixelFormat.rgba8888,completer.complete);
  final out=await completer.future;
  final png=await out.toByteData(format:ui.ImageByteFormat.png);
  if(png==null)throw Exception('page encode failed');
  await dst.parent.create(recursive:true);
  final tmp=File('${dst.path}.tmp');
  await tmp.writeAsBytes(png.buffer.asUint8List(),flush:true);
  await tmp.rename(dst.path);
  return dst;
 }
 Future<File> printedPageFile(int p){
  final existing=_pageFiles[p];
  if(existing!=null)return existing;
  final future=_printedPageFileLoad(p);
  _pageFiles[p]=future;
  // Evict failed futures: caching a rejected future left the page stuck on
  // the error screen until manual retry even after connectivity returned.
  unawaited(future.then<void>((_){},onError:(Object _){
   if(identical(_pageFiles[p],future))_pageFiles.remove(p);
  }));
  return future;
 }
 Future<File> _printedPageFileLoad(int p)async{
   final dir=await getApplicationDocumentsDirectory();
   final folder=Directory('${dir.path}/mushaf_pages');
   await folder.create(recursive:true);
   final file=File('${folder.path}/page_${p.toString().padLeft(3,'0')}.jpg');
   final png=File('${dir.path}/mushaf_pages_emerald_v1/page_${p.toString().padLeft(3,'0')}.png');
   if(p<=2){
    final v2=File('${dir.path}/mushaf_pages_emerald_v3/page_${p.toString().padLeft(3,'0')}.png');
    if(await v2.exists()&&await v2.length()>50000)return v2;
    if(await file.exists()&&await file.length()>50000)return openingPageEmerald(file,v2,p);
    try{
     final r=await http.get(Uri.parse('https://archive.org/download/Green-standard-39-1441/page/n${p+2}.jpg')).timeout(const Duration(seconds:60));
     final b=r.bodyBytes;
     if(r.statusCode!=200||b.length<50000||b[0]!=0xFF||b[1]!=0xD8)throw Exception('page download failed');
     final tmp=File('${file.path}.tmp');
     await tmp.writeAsBytes(b,flush:true);
     await tmp.rename(file.path);
     return await openingPageEmerald(file,v2,p);
    }catch(_){
     if(await png.exists()&&await png.length()>50000)return openingPageEmerald(png,v2,p);
     rethrow;
    }
   }
   final webp=File('${dir.path}/mushaf_pages_webp/page_${p.toString().padLeft(3,'0')}.webp');
   if(await webp.exists()&&await webp.length()>20000)return webp;
   if(await file.exists()&&await file.length()>50000)return file;
   if(await png.exists()&&await png.length()>50000)return png;
   final r=await http.get(Uri.parse('https://archive.org/download/Green-standard-39-1441/page/n${p+2}.jpg')).timeout(const Duration(seconds:60));
   final b=r.bodyBytes;
   if(r.statusCode!=200||b.length<50000||b[0]!=0xFF||b[1]!=0xD8)throw Exception('page download failed');
   final tmp=File('${file.path}.tmp');
   await tmp.writeAsBytes(b,flush:true);
   await tmp.rename(file.path);
   return file;
 }
 void prefetchAround(int p){
  // Forward-biased: next pages are what reading needs; the fast pack
  // download fills everything else in the background. Pages 1-2 render
  // from bundled images, so never download/recolour them here.
  for(var d=1;d<=6;d++){final q=p+d;if(q<=604&&q>2)printedPageFile(q).catchError((_)=>File(''));}
  for(var d=1;d<=2;d++){final q=p-d;if(q>2)printedPageFile(q).catchError((_)=>File(''));}
 }
 Future<int> cachedPageCount()async{
  // Perf: one directory listing per folder instead of up to 604x4
  // sequential exists()+length() calls, which ran repeatedly during
  // pack download and stalled the UI.
  final dir=await getApplicationDocumentsDirectory();
  final found=<int>{1,2}; // opening pages are bundled in the app
  for(final folder in ['mushaf_pages_webp','mushaf_pages','mushaf_pages_emerald_v1','mushaf_pages_emerald_v3']){
   final d=Directory('${dir.path}/$folder');
   if(!await d.exists())continue;
   await for(final e in d.list()){
    if(e is! File)continue;
    final name=e.path.split('/').last;
    final m=RegExp(r'page_(\d{3})\.').firstMatch(name);
    if(m==null)continue;
    if(await e.length()>20000)found.add(int.parse(m.group(1)!));
   }
  }
  return found.length;
 }
 // Fast offline pack (Said 2026-12-19: «تحميل الصفحات بتفضل تحمل»):
 // archive.org measured 30-86 KB/s per connection here, so a page took
 // 4-14 s. Pages are recompressed WebP 1080w (~190 KB vs ~430 KB) and
 // hosted as 6 zip parts on GitHub releases (measured ~1.4 MB/s).
 // Download-all fetches parts in parallel, extracts to
 // mushaf_pages_webp, resumable per part, reusing cached pages.
 static const _packBase='https://github.com/Saidelghysh/Zad-Elakhera-App/releases/download/mushaf-pages-v1';
 Future<void> downloadAllPages([StateSetter? update])async{
  if(_dlAll)return;
  _dlAll=true;_dlCancel=false;
  void notify(){
   try{_dlProgress.value=_dlDone;}catch(_){}
   // The dialog may already be closed; its StateSetter then throws.
   try{update?.call((){});}catch(_){}
  }
  try{
   final prefs=await SharedPreferences.getInstance();
   await prefs.setBool('mushaf_download_all',true);
   _dlDone=await cachedPageCount();notify();
   final dir=await getApplicationDocumentsDirectory();
   final outDir=Directory('${dir.path}/mushaf_pages_webp');
   await outDir.create(recursive:true);
   final client=http.Client();
   try{
    // Sequential parts, streamed to a temp file: six parallel in-memory
    // zip isolates could spike past 150-250 MB and get the app killed on
    // 2-3 GB phones. One part at a time keeps the peak near one zip.
    for(var i=1;i<=6;i++){
     if(_dlCancel)break;
     final doneKey='mushaf_pack_part_$i';
     if(prefs.getBool(doneKey)==true)continue;
     final zipFile=File('${dir.path}/mushaf-part$i.zip.tmp');
     try{
      final req=http.Request('GET',Uri.parse('$_packBase/mushaf-part$i.zip'));
      final resp=await client.send(req).timeout(const Duration(seconds:30));
      if(resp.statusCode!=200)throw Exception('pack $i ${resp.statusCode}');
      final sink=zipFile.openWrite();
      try{
       await for(final chunk in resp.stream.timeout(const Duration(seconds:60))){
        if(_dlCancel)break;
        sink.add(chunk);
       }
      }finally{await sink.close();}
      if(_dlCancel)break;
      final written=await compute(_extractPackPartFile,(zipFile.path,outDir.path));
      for(final num in written)_pageFiles.remove(num);
      await prefs.setBool(doneKey,true);
     }catch(_){/* part retries next run; per-page fallback still works */}
     try{if(await zipFile.exists())await zipFile.delete();}catch(_){}
     _dlDone=await cachedPageCount();notify();
    }
   }finally{client.close();}
   // Any pages still missing (pack unreachable) fall back to the
   // original per-page source so offline can still complete. Two workers
   // only, for the same memory reason.
   _dlDone=await cachedPageCount();notify();
   if(_dlDone<604&&!_dlCancel){
    var next=3;
    Future<void> worker()async{
     while(!_dlCancel){
      final p=next++;
      if(p>604)return;
      try{await printedPageFile(p);}catch(_){_pageFiles.remove(p);}
      _dlDone=await cachedPageCount();notify();
     }
    }
    await Future.wait([worker(),worker()]);
   }
   _dlDone=await cachedPageCount();
   if(_dlDone>=604){await prefs.setBool('mushaf_download_all',false);await prefs.setBool('mushaf_pack_done',true);}
  }finally{
   _dlAll=false;
   notify();
  }
 }
 Future<void> showDownloadAll()async{
  _dlDone=await cachedPageCount();_dlProgress.value=_dlDone;
  if(!mounted)return;
  await showDialog<void>(context:context,barrierDismissible:false,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(
   backgroundColor:ink2,
   title:const Text('المصحف بدون إنترنت',style:TextStyle(color:pale,fontWeight:FontWeight.bold)),
   content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(_dlDone>=604?'المصحف كاملًا محفوظ على جهازك ويعمل بدون إنترنت.':'حمّل صفحات المصحف الـ604 مرة واحدة (حوالي 115 ميجا من مصدر سريع) وبعدها القراءة كلها بدون إنترنت ومن غير انتظار. لو وقفت التحميل يكمل من حيث وقف.',style:const TextStyle(color:Colors.white70,height:1.6)),
    const SizedBox(height:16),
    ValueListenableBuilder<int>(valueListenable:_dlProgress,builder:(c,done,_)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     LinearProgressIndicator(value:done/604,color:gold,backgroundColor:Colors.white12,minHeight:8,borderRadius:BorderRadius.circular(8)),
     const SizedBox(height:10),
     Text('تم تحميل $done من 604 صفحة',style:const TextStyle(color:pale,fontWeight:FontWeight.bold)),
    ])),
   ]),
   actions:[
    if(_dlAll)TextButton(onPressed:(){_dlCancel=true;update((){});},child:const Text('إيقاف مؤقت',style:TextStyle(color:gold))),
    if(!_dlAll&&_dlDone<604)FilledButton(onPressed:()=>downloadAllPages(update),style:FilledButton.styleFrom(backgroundColor:ink3,foregroundColor:pale),child:Text(_dlDone==0?'تحميل المصحف كاملًا':'إكمال التحميل')),
    TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(_dlAll?'إغلاق ويكمل في الخلفية':'إغلاق',style:const TextStyle(color:gold))),
   ],
  )));
 }
 // Full printed frame inside the screen (Said, 2026-12-19:
 // «الجناب مانقدرش ندخلها جوه الصفحه»): scale the coloured page so
 // the complete ornate border on all four sides, the printed
 // surah/juz' corner headers and the page number are all visible,
 // as large as that allows. Fit by width; the remaining space is
 // split evenly above/below on continuous white. No distortion and
 // no verse cropping. Source rects (1382x1976) measured from the
 // scans: binding side alternates by parity; opening pages 1-2 have
 // wider ornament reaching the scan edges.
 Widget printedPageImage(File file,int p){
  if(p<=2){
   // Standalone pre-cropped opening page: contain + centre, hard clip.
   return Container(color:_paperColor,padding:const EdgeInsets.symmetric(horizontal:14),child:ClipRect(child:Image.file(file,fit:BoxFit.contain,gaplessPlayback:true,width:double.infinity,height:double.infinity)));
  }
  // source rect containing the full printed frame + headers + number
  final double rx=p==1?30:p==2?141:p.isOdd?62:230;
  final double ry=p<=2?0:92;
  final double rw=p<=2?1209:1088;
  final double rh=p<=2?1976:1780;
  final double cx=rx+rw/2,cy=ry+rh/2;
  return LayoutBuilder(builder:(ctx,constraints){
   final w=constraints.maxWidth,h=constraints.maxHeight;
   final scaleW=(p<=2?w*0.94:w)/rw,scaleH=h/rh;
   final scale=scaleW<scaleH?scaleW:scaleH;
   final imgW=1382*scale,imgH=1976*scale;
   final left=w/2-cx*scale,top=h/2-cy*scale;
   double align(double pos,double child,double view)=>child<=view?0:(2*pos/(view-child)-1).clamp(-1.0,1.0).toDouble();
   return SizedBox(
    width:w,height:h,
    child:ClipRect(child:OverflowBox(
     maxWidth:imgW,maxHeight:imgH,
     alignment:Alignment(align(left,imgW,w),align(top,imgH,h)),
     child:file.path.endsWith('.png')?Image.file(file,width:imgW,height:imgH,fit:BoxFit.fill,gaplessPlayback:true):ColorFiltered(colorFilter:const ColorFilter.matrix(_emeraldMatrix),child:Image.file(file,width:imgW,height:imgH,fit:BoxFit.fill,gaplessPlayback:true)),
    )),
   );
  });
 }
 Widget printedPage(int p,BuildContext c){
  if(_textMode||_textFallback.contains(p))return qcfPage(p,c);
  if(p<=2){
   // Definitive opening-page path (2.3.33): bundled pre-cropped
   // standalone image decoded from embedded data. No download, no
   // cache file, no runtime crop/recolour can bypass or stale this.
   return Container(color:_paperColor,padding:const EdgeInsets.symmetric(horizontal:14),child:ClipRect(child:Image.memory(base64Decode(p==1?openingPage1Base64:openingPage2Base64),fit:BoxFit.contain,gaplessPlayback:true,width:double.infinity,height:double.infinity)));
  }
  return Container(
   color:p<=2?paper:Colors.white,
   child:FutureBuilder<File>(
    future:printedPageFile(p),
    builder:(ctx,snap){
     if(snap.hasData){
      if(p==page)prefetchAround(p);
      return printedPageImage(snap.data!,p);
     }
     if(snap.hasError){
      return Center(child:Padding(
       padding:const EdgeInsets.all(28),
       child:Column(mainAxisSize:MainAxisSize.min,children:[
        const Icon(Icons.cloud_off_rounded,color:ink3,size:44),
        const SizedBox(height:14),
        Text('تعذر تحميل صورة صفحة $p',style:const TextStyle(color:ink,fontSize:17,fontWeight:FontWeight.bold)),
        const SizedBox(height:8),
        const Text('الصفحات التي فتحتها من قبل تعمل بدون إنترنت. تأكد من الاتصال ثم حاول مرة أخرى.',textAlign:TextAlign.center,style:TextStyle(color:Colors.black54,height:1.6)),
        const SizedBox(height:18),
        FilledButton.icon(
         onPressed:()=>setState(()=>_pageFiles.remove(p)),
         icon:const Icon(Icons.refresh_rounded),label:const Text('حاول مرة أخرى'),
         style:FilledButton.styleFrom(backgroundColor:ink3,foregroundColor:pale),
        ),
        TextButton(
         onPressed:()=>setState(()=>_textFallback.add(p)),
         child:const Text('عرض الصفحة كنص بدون صورة',style:TextStyle(color:ink3)),
        ),
       ]),
      ));
     }
     // Never stare at a spinner: show the page as text instantly
     // while its image downloads, with a slim loading banner.
     return Stack(children:[
      qcfPage(p,c),
      Positioned(top:0,left:0,right:0,child:Container(
       color:ink2.withValues(alpha:.92),padding:const EdgeInsets.symmetric(vertical:6,horizontal:12),
       child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
        const SizedBox(width:14,height:14,child:CircularProgressIndicator(color:gold,strokeWidth:2)),
        const SizedBox(width:10),
        Text('جارٍ تحميل صورة صفحة $p… النص ظاهر لحد ما تجهز',style:const TextStyle(color:pale,fontSize:12,fontWeight:FontWeight.bold)),
       ]),
      )),
     ]);
    },
   ),
  );
 }
 Widget mushafBody(){
  // Stable controller: recreating it (and the PageView key) on every
  // revision could leave the view resting between two pages, which is
  // how pages 1+2 appeared side by side on Said's device. External
  // page changes jump the existing controller instead.
  _pageCtl??=PageController(initialPage:page-1);
  if(_ctlRevision!=revision){
   _ctlRevision=revision;
   final target=page-1;
   WidgetsBinding.instance.addPostFrameCallback((_){
    if(_pageCtl!=null&&_pageCtl!.hasClients)_pageCtl!.jumpToPage(target);
   });
  }
  return PageView.builder(
   controller:_pageCtl,
   physics:const PageScrollPhysics(),
   itemCount:604,
   onPageChanged:onPageSwiped,
   itemBuilder:(c,i)=>printedPage(i+1,c),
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
       child:Builder(builder:(c){
        // Offline index: built from the bundled surah names, no network.
        final q=search.text.trim();
        final items=<int>[for(var i=1;i<=114;i++)if(q.isEmpty||arabicSearchMatches(surahNames[i-1],q)||i.toString()==q)i];
        if(items.isEmpty)return const Center(child:Text('لا توجد سورة بهذا الاسم',style:TextStyle(color:pale)));
        return ListView.separated(
         padding:const EdgeInsets.fromLTRB(14,0,14,18),
         itemCount:items.length,
         separatorBuilder:(_,__)=>Divider(height:1,color:gold.withValues(alpha:.10),indent:58),
         itemBuilder:(c,i){
          final number=items[i];
          return ListTile(
           contentPadding:const EdgeInsets.symmetric(horizontal:8,vertical:2),
           leading:Container(
            width:42,height:42,
            decoration:BoxDecoration(color:ink,borderRadius:BorderRadius.circular(13),border:Border.all(color:gold.withValues(alpha:.45))),
            alignment:Alignment.center,
            child:Text(number.toString(),style:const TextStyle(color:gold,fontSize:13,fontWeight:FontWeight.bold)),
           ),
           title:Text(surahNames[number-1],style:const TextStyle(color:pale,fontWeight:FontWeight.bold,fontSize:16)),
           subtitle:Text('صفحة ${getPageNumber(number,1)} من 604',style:const TextStyle(color:Colors.white54,fontSize:11)),
           trailing:const Icon(Icons.chevron_left,color:gold,size:20),
           onTap:(){Navigator.pop(ctx);openSurah(number,surahNames[number-1]);},
          );
         },
        );
       }),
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
  // Said 2026-12-19: «مش عايز المس الشاشه يظهرلي الترويسه خليها ثابته»
  // The header (and bottom page bar) are FIXED and always visible;
  // no tap-to-show overlay. Centre tap does nothing; edges turn pages.
  // Header+bar are slim enough to sit in the white space the printed
  // frame leaves above/below, so the page itself does not shrink.
  Widget hdrBtn(IconData icon,String tip,VoidCallback? fn)=>IconButton(
   onPressed:fn,tooltip:tip,icon:Icon(icon,color:gold,size:21),
   constraints:const BoxConstraints(minWidth:38,minHeight:38),
   padding:EdgeInsets.zero,visualDensity:VisualDensity.compact);
  return Column(children:[
   Container(
    padding:const EdgeInsets.symmetric(horizontal:6,vertical:2),
    decoration:BoxDecoration(
     gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[ink3,ink2]),
     border:Border(bottom:BorderSide(color:gold.withValues(alpha:.55),width:1.2)),
    ),
    child:Row(children:[
     Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(surahName,style:const TextStyle(color:pale,fontSize:16,fontWeight:FontWeight.bold),maxLines:1,overflow:TextOverflow.ellipsis),
      FittedBox(fit:BoxFit.scaleDown,alignment:AlignmentDirectional.centerStart,child:Text('الجزء $juzNumber · الحزب $hizbNumber · صفحة $page/604',style:const TextStyle(color:Colors.white70,fontSize:11),maxLines:1)),
     ])),
     hdrBtn(Icons.home_outlined,'الرئيسية',widget.onHome),
     if(bookmark!=null&&bookmark!=page)hdrBtn(Icons.bookmarks_outlined,'مرجعك: صفحة $bookmark — أكمل من حيث وقفت',goBookmark),
     hdrBtn(bookmark==page?Icons.bookmark:Icons.bookmark_border,'حفظ مرجع هنا',saveBookmark),
     hdrBtn(reminderTime==null?Icons.notifications_none:Icons.notifications_active,'تذكير يومي بالتلاوة',setReminder),
     hdrBtn(Icons.list_alt_rounded,'فهرس السور',showIndex),
     hdrBtn(Icons.find_in_page_outlined,'الانتقال إلى صفحة',jump),
     hdrBtn(_textMode?Icons.image_outlined:Icons.menu_book_outlined,_textMode?'قراءة الصورة':'قراءة النص بدلًا من الصورة',()async{setState(()=>_textMode=!_textMode);final pr=await SharedPreferences.getInstance();await pr.setBool('mushaf_text_mode',_textMode);}),
     hdrBtn(Icons.lightbulb_outline,'لون ورق المصحف',_showPaperPicker),
     hdrBtn(Icons.download_for_offline_outlined,'تحميل المصحف كاملًا بدون إنترنت',showDownloadAll),
    ]),
   ),
   Expanded(child:Stack(children:[
    Positioned.fill(child:Container(color:Colors.white,child:mushafBody())),
    // Tap edges turn pages (left = next, right = previous).
    Positioned.fill(child:Row(children:[
     Expanded(flex:2,child:GestureDetector(behavior:HitTestBehavior.translucent,onTap:()=>page<604?goToPage(page+1):null)),
     const Expanded(flex:6,child:SizedBox.expand()),
     Expanded(flex:2,child:GestureDetector(behavior:HitTestBehavior.translucent,onTap:()=>page>1?goToPage(page-1):null)),
    ])),
   ])),
   Container(
    padding:const EdgeInsets.fromLTRB(6,0,6,2),
    decoration:BoxDecoration(
     gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[ink3,ink2]),
     border:Border(top:BorderSide(color:gold.withValues(alpha:.55),width:1.2)),
    ),
    child:Row(children:[
     TextButton(onPressed:page>1?()=>goToPage(page-1):null,style:TextButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:6),minimumSize:const Size(0,38),tapTargetSize:MaterialTapTargetSize.shrinkWrap),child:const Text('السابق',style:TextStyle(color:pale,fontWeight:FontWeight.bold,fontSize:13))),
     Expanded(child:SliderTheme(
      data:SliderTheme.of(context).copyWith(activeTrackColor:gold,inactiveTrackColor:Colors.white24,thumbColor:gold,overlayColor:gold.withValues(alpha:.2),trackHeight:3),
      child:Slider(min:1,max:604,divisions:603,value:page.toDouble(),label:'صفحة $page',onChanged:(_){},onChangeEnd:(v)=>goToPage(v.round())),
     )),
     TextButton(onPressed:page<604?()=>goToPage(page+1):null,style:TextButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:6),minimumSize:const Size(0,38),tapTargetSize:MaterialTapTargetSize.shrinkWrap),child:const Text('التالي',style:TextStyle(color:pale,fontWeight:FontWeight.bold,fontSize:13))),
    ]),
   ),
  ]);
 }
}
List<dynamic> _parseArchiveFiles(String body){
 // Keep only name+title: huge collections (الشحات 2113 / الليثي 2720) ship
 // 3.6-5.2 MB of metadata; the minimal index is a fraction of that and is
 // what gets cached on disk, so repeat opens are instant and light.
 final f=(jsonDecode(body)['files'] as List?)??[];
 final a=<Map<String,String>>[];
 for(final x in f){
  if(x is! Map)continue;
  final name=(x['name']??'').toString();
  final lower=name.toLowerCase();
  if(!lower.endsWith('.mp3')||lower=='muslem.mp3')continue;
  a.add({'name':name,'title':(x['title']??'').toString()});
 }
 a.sort((x,y)=>x['name']!.compareTo(y['name']!));
 return a;
}
class AudioScreen extends StatefulWidget{
 final Future<void> Function(String,String,{String album,bool isRadio}) onPlay;
 final VoidCallback? onOpenLive;
 const AudioScreen({super.key,required this.onPlay,this.onOpenLive});
 @override State<AudioScreen> createState()=>_AudioScreenState();
}
class _AudioScreenState extends State<AudioScreen>{
 int? librarySection;Future<List<dynamic>>? reciters,radios,surahs;
 String? ibtihalSinger;String ibtihalQuery='';String libraryQuery='';
 // Quran-screen chips stay IN the page (Said 2027-01-02: tapping «السور»
 // «بيخرج من الصفحه»): readers/surahs/featured switch the list below the
 // chips; surahPick shows that surah's recitations in the same page.
 String quranChip='readers';int? surahPick;
 final TextEditingController librarySearchCtl=TextEditingController();
 @override void dispose(){librarySearchCtl.dispose();super.dispose();}
 final Map<String,Future<List<dynamic>>> archiveCache={};
 void openSection(int i)=>setState((){librarySection=i;ibtihalSinger=null;});
 // Said 2027-01-02: «الشاشه نفسها ما بتظهرش غير لما بفتح الشاشه الاخيره
 // واعمل رجوع» — IndexedStack keeps librarySection, so re-entering the
 // library tab showed the last inner section instead of the Quran screen.
 // Entering the tab now lands on the Quran screen directly; a home-tile
 // deep link (openSection, queued after this) still opens its section.
 void showMain(){if(!mounted)return;librarySearchCtl.clear();setState((){librarySection=null;ibtihalSinger=null;libraryQuery='';quranChip='readers';surahPick=null;});}
 bool handleBack(){
  if(librarySection==7&&ibtihalSinger!=null){setState(()=>ibtihalSinger=null);return true;}
  if(librarySection!=null){setState(()=>librarySection=null);return true;}
  if(surahPick!=null){setState(()=>surahPick=null);return true;}
  if(quranChip!='readers'){setState(()=>quranChip='readers');return true;}
  return false;
 }
 Future<List<dynamic>> archiveCached(String id)=>archiveCache.putIfAbsent(id,()=>_archiveIndex(id));
 // Disk cache for archive indexes: first open fetches once, later opens read
 // the small cached index immediately (no multi-MB metadata download) and
 // refresh in the background when it is older than 3 days.
 Future<List<dynamic>> _archiveIndex(String id)async{
  try{
   final dir=await getApplicationSupportDirectory();
   final safe=id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'),'_');
   final file=File(dir.path+'/archive_index_'+safe+'.json');
   if(await file.exists()){
    final cached=jsonDecode(await file.readAsString());
    if(cached is List&&cached.isNotEmpty){
     final age=DateTime.now().difference(await file.lastModified());
     if(age.inDays>=3){
      unawaited(archive(id).then((fresh)=>file.writeAsString(jsonEncode(fresh))).catchError((_)=>file));
     }
     return cached;
    }
   }
   final fresh=await archive(id);
   unawaited(file.writeAsString(jsonEncode(fresh)).catchError((_)=>file));
   return fresh;
  }catch(_){
   return archive(id);
  }
 }
 Widget audioTile({required String title,required String url,required String album,String? subtitle,bool dense=false})=>ListTile(
  dense:dense,
  leading:const Icon(Icons.play_circle_fill,color:gold,size:30),
  title:Text(title,style:TextStyle(color:Colors.white,fontSize:dense?12:14,fontWeight:FontWeight.w600)),
  subtitle:subtitle==null?null:Text(subtitle,style:const TextStyle(color:Colors.white38,fontSize:10)),
  trailing:const Icon(Icons.play_arrow,color:gold),
  onTap:()=>widget.onPlay(url,title,album:album),
 );
 // Instant catalogue (Said: «الابتهالات وخواطر الشعراوي بتتاخر»): bundled
 // metadata shows immediately; archive.org refresh replaces it in background.
 final Map<String,List<List<String>>> _ibtihalLive={};
 final Set<String> _ibtihalRefreshing={};
 final Map<int,List<List<String>>> _sharawyLive={};
 bool _sharawyRefreshing=false;
 void _refreshIbtihal(String singer,List<(String,String)> sources){
  if(!_ibtihalRefreshing.add(singer))return;
  ()async{
   try{
    final lists=await Future.wait(sources.map((src)=>archiveCached(src.$1)));
    final tracks=<List<String>>[];
    for(var i=0;i<sources.length;i++){
     final src=sources[i];
     for(final raw in lists[i]){
      final name=(raw as Map)['name'].toString();
      if(src.$2.startsWith('!')){
       if(src.$2.substring(1).split('|').any((k)=>name.contains(k)))continue;
      }else if(src.$2.isNotEmpty&&!name.contains(src.$2))continue;
      tracks.add([cleanIbtihalTitle(name),'https://archive.org/download/'+src.$1+'/'+Uri.encodeComponent(name)]);
     }
    }
    if(mounted&&tracks.isNotEmpty)setState(()=>_ibtihalLive[singer]=tracks);
   }catch(_){/* bundled catalogue stays */}
  }();
 }
 void _refreshSharawy(){
  if(_sharawyRefreshing)return;_sharawyRefreshing=true;
  ()async{
   try{
    // One pass over the (disk-cached) collection instead of 114 sequential
    // full-list scans, and always reset the flag so a later retry can run.
    const collection='Khwater.El-Sharawy.Fi.Tafsir.EL-Quran-Karim-Up-By-mUSLEm';
    final files=await archiveCached(collection);
    final bySurah=<int,List<List<String>>>{};
    for(final raw in files){
     final f=raw as Map;
     final name=f['name'].toString();
     final m=RegExp(r'^(\d{3})_').firstMatch(name);
     if(m==null)continue;
     final n=int.parse(m.group(1)!);
     bySurah.putIfAbsent(n,()=>[]).add([archiveTitle(f),'https://archive.org/download/'+collection+'/'+Uri.encodeComponent(name)]);
    }
    // Source naming buckets: 051_ holds surahs 51-60, 061_ holds 61-114
    // (same mapping loadSharawyEpisodes uses per surah).
    bySurah.forEach((n,tracks){
     if(tracks.isEmpty)return;
     if(n==51){for(var k=51;k<=60;k++)_sharawyLive[k]=tracks;}
     else if(n==61){for(var k=61;k<=114;k++)_sharawyLive[k]=tracks;}
     else if(n>=1&&n<=114)_sharawyLive[n]=tracks;
    });
    if(mounted)setState((){});
   }catch(_){/* bundled catalogue stays */}
   finally{_sharawyRefreshing=false;}
  }();
 }
 final Set<String> _expanded={};
 Future<List<dynamic>>? _sharawyCollection;
 static const classic=['عبدالباسط عبدالصمد','محمد صديق المنشاوي','محمود خليل الحصري','مصطفى إسماعيل','محمود علي البنا','محمد رفعت','كامل يوسف البهتيمي','أبو العينين شعيشع'];
 static const modern=['عبدالرحمن السديس','ماهر المعيقلي','ياسر الدوسري','سعد الغامدي','عبدالله بصفر'];
 static const haflas=[('محمد صديق المنشاوي','Tasjilat-Mojawada_Kharijia_Mohamed-siddiq-al-minshawi_uP_bY_mUSLEm'),('عبدالباسط عبدالصمد','Tasjilat-Mojawada_Kharijia_Abdel-Baset_Abd-samed_uP_bY_mUSLEm'),('الشحات محمد أنور','alsha77aat-mo7ammad-anwar----reeding-quran-____telawat--khashe3ah---7aflat-mog'),('محمد الليثي — الحفلات الكاملة','2720___telawah-khashe3ah-by-mohammad-alleithy'),('محمد الليثي','Tasjilat-mojawada_kharijia_mohammadAl-laythi_up_by_muslem'),('محمود علي البنا','Tasjilat-Mojawada_Kharijia_Mahmud_Ali_Al_Banna_uP_bY_mUSLEm'),('مصطفى إسماعيل','Tasjilat-Mojawada_Kharijia_Mustapha_Ismail_uP_bY_mUSLEm'),('عبد الفتاح الشعشاعي','Tasjilat-Mojawada_Kharijia_Abdul-Fatah-Alsheshai_uP_bY_mUSLEm'),('السعيد عبد الصمد الزناتي','Tasjilat-Mojawada_Kharijia_As-Said-Az-Zinati_uP_bY_mUSLEm'),('محمود أبو الوفاء الصعيدي','Tasjilat-Mojawada_Kharijia_Mahmoud-Abou-Al-Wafa_uP_bY_mUSLEm'),('سيد سعيد','Tasjilat-Mojawada_Kharijia_Sayed-Said_uP_bY_mUSLEm'),('كامل يوسف البهتيمي','Tasjilat-Mojawada_Kharijia_Kamel_Yusuf_Albahtemy_uP_bY_mUSLEm'),('محمد رفعت','Tasjilat-Mojawada_Kharijia_Mohammed_Refat_uP_bY_mUSLEm'),('أبو العينين شعيشع','Tasjilat-Mojawada_Kharijia_Abou_Il_Ainin_Chichaa_uP_bY_mUSLEm'),('عبد المنعم الطوخي','Tasjilat-Mojawada_Kharijia_Abdul-Moneim-Al-Toukhi_uP_bY_mUSLEm'),('سيد النقشبندي','Tasjilat-Mojawada_Kharijia_Sayed_Al_Nakshabandi_uP_bY_mUSLEm'),('سيد متولي','Tasjilat-Mojawada_Kharijia_Saiid_Metwali_uP_bY_mUSLEm')];
 // تلاوات مفردة موثقة العنوان (ليست مجموعة أرشيف واحدة) — نفس مختارات الموقع.
 static const rareCustom=<String,List<(String,String,String)>>{
  'محمد شبيب':[
   ('سورة يوسف','elsami3a_gmail_20180505_2337','محمد شبيب يوسف.mp3'),
   ('سورة التوبة 33-46 — مسجد الحسين 24-4-1979','33-46-24-4-1979','-الشيخ محمد شبيب  سورة التوبة 33-46  مسجد الحسين 24 4 1979م.mp3'),
   ('سورة الحجر 1-48 — ختمة الفجر، مسجد الإمام الحسين 22-5-1979','1-48-22-5-1979','الشيخ محمد شبيب  سورة الحجر 1-48  ختمة الفجر من مسجد الإمام الحسين 22-5-1979 م.mp3'),
   ('الكهف 107 إلى مريم 36 — قرآن المغرب 19 رمضان 1443','107-36','قرآن المغرب اليوم ١٩رمضان١٤٤٣ للقارئ الشيخ محمد شبيب من 107 سورة الكهف إلى 36 من سورة مريم.mp3'),
   ('سورة إبراهيم 23-37 — فجر 5 رمضان 1400هـ، مسجد الإمام الحسين','23-37-5-1400-17-7-1980','الشيخ محمد شبيب  سورة إبراهيم 23-37  تلاوة فجر 5 رمضان 1400هـ 17-7-1980م مسجد الإمام الحسين نادرة.mp3'),
   ('سورة آل عمران 15-36 — شعائر صلاة الفجر، مسجد الإمام الحسين 27-2-1979','15-36-27-2-1979','الشيخ محمد شبيب  سورة آل عمران 15 36  شعائر صلاة الفجر من مسجد الإمام الحسين 27 2 1979م.mp3'),
  ],
 };
 // الابتهالات مقسمة حسب المبتهل؛ كل مجموعة من أرشيف منسوب لصاحبه في عنوانه.
 // المجموعة العامة (56) وُزعت فقط بما تدل عليه أسماء الملفات، والباقي
 // «غير منسوبة» دون نسبة لأحد.
 static const ibtihalSingers=<(String,List<(String,String)>)>[
  ('سيد النقشبندي',[('20230916_20230916_1551',''),('20240220_20240220_0219','النقشبندي')]),
  ('طه الفشني',[('20230916_20230916_1609','')]),
  ('نصر الدين طوبار',[('20230916_20230916_0316',''),('20240220_20240220_0219','طوبار'),('20240220_20240220_0219','جل المنادي')]),
  ('محمد عمران',[('20230916_20230916_0318','')]),
  ('محمد الطوخي',[('20230916_20230916_1546','')]),
  ('عبد الحميد البساتيني',[('20240220_20240220_0219','بساتين')]),
  ('ابتهالات وتواشيح — غير منسوبة',[('20240220_20240220_0219','!بساتين|النقشبندي|طوبار|جل المنادي')]),
 ];
 @override void initState(){super.initState();reciters=cachedLoad(api+'/reciters?language=ar','reciters');radios=cachedLoad(api+'/radios?language=ar','radios');surahs=Future.value(staticSurahs());}
 static const ayahCounts=[7,286,200,176,120,165,206,75,129,109,123,111,43,52,99,128,111,110,98,135,112,78,118,64,77,227,93,88,69,60,34,30,73,54,45,83,182,88,75,85,54,53,89,59,37,35,38,29,18,45,60,49,62,55,78,96,29,22,24,13,14,11,11,18,12,12,30,52,52,44,28,28,20,56,40,31,50,40,46,42,29,19,36,25,22,17,19,26,30,20,15,21,11,8,8,19,5,8,8,11,11,8,3,9,5,4,7,3,6,3,5,4,5,6];
 List<dynamic> staticSurahs()=>[for(var i=1;i<=114;i++){'number':i,'name':_MushafScreenState.surahNames[i-1],'numberOfAyahs':ayahCounts[i-1]}];
  Future<List<dynamic>> load(String url,String key)async{final r=await http.get(Uri.parse(url)).timeout(const Duration(seconds:20));if(r.statusCode!=200)throw Exception('network');final j=await compute(jsonDecode,r.body);final d=(j as Map)[key]??j['data'];if(d is! List)throw Exception('format');return d;}
  // Time-to-first-content (Said: «بتغيب اوى لما بتحمل»): show the last
  // good response instantly from local cache, refresh in the background.
  // No blocking spinner on repeat opens; first ever open still loads once.
  Future<List<dynamic>> cachedLoad(String url,String key)async{
   // Cache on disk, not in SharedPreferences: the full reciters JSON in
   // prefs slowed every SharedPreferences.getInstance() app-wide. Migrate
   // any old prefs copy once, then remove it.
   final dir=await getApplicationSupportDirectory();
   final file=File(dir.path+'/lib_cache_'+key+'.json');
   String? cached;
   try{if(await file.exists())cached=await file.readAsString();}catch(_){}
   if(cached==null){
    final prefs=await SharedPreferences.getInstance();
    cached=prefs.getString('lib_cache_$key');
    if(cached!=null){
     try{await file.writeAsString(cached);}catch(_){}
     await prefs.remove('lib_cache_$key');
    }
   }
   Future<void> refresh()async{
    try{
     final fresh=await load(url,key);
     try{await file.writeAsString(jsonEncode(fresh));}catch(_){}
     final prefs=await SharedPreferences.getInstance();
     await prefs.remove('lib_cache_$key');
     if(cached==null&&mounted)setState((){if(key=='reciters')reciters=Future.value(fresh);else radios=Future.value(fresh);});
    }catch(_){/* keep showing cache; retry button covers first-load failure */}
   }
   if(cached!=null){
    unawaited(refresh());
    try{return (jsonDecode(cached) as List);}catch(_){}
   }
   final fresh=await load(url,key);
   try{await file.writeAsString(jsonEncode(fresh));}catch(_){}
   return fresh;
  }
 Future<void> playRadio(Map r)async{final u=(r['url']??'').toString();if(u.isNotEmpty)await widget.onPlay(u,(r['name']??'إذاعة القرآن').toString(),album:'إذاعات القرآن',isRadio:true);}
 String archiveTitle(Map f){var t=(f['title']??'').toString().trim();t=t.replaceFirst(RegExp(r'^\d+\s*-\s*'),'');if(t.isEmpty||t=='المنشاوي')t=(f['name']??'').toString().replaceAll(RegExp(r'\.mp3$',caseSensitive:false),'');return t;}
 Future<List<dynamic>> archive(String id)async{final r=await http.get(Uri.parse('https://archive.org/metadata/'+id)).timeout(const Duration(seconds:25));if(r.statusCode!=200)throw Exception('archive');return compute(_parseArchiveFiles,r.body);}
 static const adhkarAudio=<(String,String,String)>[
  ('أذكار الصباح — رامي محمد','azkar-alsaba7-Ramy-mohamed-qurancloud','azkar-alsaba7-Ramy-mohamed-qurancloud.mp3'),
  ('أذكار الصباح — ماهر المعيقلي','adkar-sabah-maher-moaiqly','أذكار الصباح بصوت الشيخ ماهر المعيقلي Adkar sabah Maher Moaiqly.mp3'),
  ('أذكار الصباح — فارس عباد','adhkar-alsabah-walmasa-faris-abaad','أذكار الصباح.mp3'),
  ('أذكار المساء — فارس عباد','adhkar-alsabah-walmasa-faris-abaad','أذكار المساء.mp3'),
  ('أذكار الصباح والمساء — إدريس أبكر','Athka2472472472422dreesAbkar','Athkar Idrees Abkar.mp3'),
  ('أذكار الصباح والمساء — هاني الرفاعي','AthkarHani247247247247245242aei','Athkar Hani Alrefaei.mp3'),
 ];
 static const ruqyahAudio=<(String,String,String)>[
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
  final titles=['المسجد الأموي','تلاوات نادرة','بث الإذاعة','خواطر الشيخ الشعراوي','أذكار الصباح والمساء','المصحف المرتل','الرقية الشرعية','الابتهالات'];
  if(librarySection!=null){
   final body=switch(librarySection){0=>umayyadTab(),1=>rareHaflasTab(),2=>radioTab(),3=>sharawyTab(),4=>staticAudioTab(adhkarAudio,'أذكار الصباح والمساء'),5=>reciterTab(),6=>staticAudioTab(ruqyahAudio,'الرقية الشرعية'),_=>ibtihalatTab()};
   return Column(children:[
    Padding(padding:const EdgeInsets.fromLTRB(10,10,10,4),child:Row(children:[
     IconButton(onPressed:()=>setState(()=>librarySection=null),icon:const Icon(Icons.arrow_forward,color:gold,size:28)),
     Expanded(child:Text(titles[librarySection!],textAlign:TextAlign.center,style:const TextStyle(color:gold,fontSize:22,fontWeight:FontWeight.bold))),
     const SizedBox(width:48),
    ])),
    Expanded(child:body),
   ]);
  }
  // Quran screen exactly as the approved final board (2027-01-01, panel 3):
  // emerald mihrab header «القرآن الكريم», cream search pill, three gold
  // chips (السور/القراء/التلاوات المميزة), cream rows with heart + play.
  // Every existing section stays reachable from the rows below.
  final sections=<({IconData icon,String title,String sub,int index})>[
   (icon:Icons.mosque,title:'المسجد الأموي',sub:'$umayyadCount مقطع من تلاوات كبار القراء',index:0),
   (icon:Icons.mic,title:'تلاوات نادرة',sub:'${haflas.length} مجموعات أرشيفية وحفلات خارجية',index:1),
   (icon:Icons.menu_book,title:'المصحف المرتل',sub:'114 سورة بأصوات كبار القراء',index:5),
   (icon:Icons.lightbulb_outline,title:'خواطر الشيخ الشعراوي',sub:'خواطر لكل سورة من القرآن الكريم',index:3),
   (icon:Icons.volunteer_activism,title:'أذكار الصباح والمساء',sub:'${adhkarAudio.length} ذكر من الأذكار المأثورة',index:4),
   (icon:Icons.library_music,title:'الابتهالات',sub:'${ibtihalSingers.length} مبتهلين من كبار المبتهلين',index:7),
   (icon:Icons.shield,title:'الرقية الشرعية',sub:'${ruqyahAudio.length} مقاطع من الرقية الشرعية',index:6),
  ];
  // Search must find reciters/tracks, not only section titles (Said,
  // 2027-01-02: «البحث مش شغال» — typing a reciter name matched none of
  // the seven section rows). Empty query keeps the approved board rows;
  // a query searches sections, murattal reciters, rare collections,
  // Umayyad reciters/tracks, ibtihal singers, adhkar/ruqyah and surahs.
  bool hit(String t)=>arabicSearchMatches(t,libraryQuery);
  final shown=<({IconData icon,String title,String sub,int index,VoidCallback? tap})>[];
  if(libraryQuery.isEmpty){
   shown.addAll(sections.map((e)=>(icon:e.icon,title:e.title,sub:e.sub,index:e.index,tap:null)));
  }else{
   for(final e in sections){if(hit(e.title)||hit(e.sub))shown.add((icon:e.icon,title:e.title,sub:e.sub,index:e.index,tap:null));}
   for(final name in [...classic,...modern]){if(hit(name))shown.add((icon:Icons.headphones,title:name,sub:'المصحف المرتل — اضغط لعرض السور',index:5,tap:()=>setState((){_expanded.add('rec$name');librarySection=5;})));}
   for(final e in haflas){if(hit(e.$1))shown.add((icon:Icons.mic,title:e.$1,sub:'تلاوات نادرة — حفلات وتسجيلات خارجية',index:1,tap:()=>setState((){_expanded.add('rare${e.$2}');librarySection=1;})));}
   for(final e in rareCustom.entries){
    if(hit(e.key))shown.add((icon:Icons.mic,title:e.key,sub:'تلاوات نادرة موثقة',index:1,tap:null));
    for(final t in e.value){if(hit(t.$1)||hit(e.key+' '+t.$1))shown.add((icon:Icons.play_circle_fill,title:e.key+' — '+t.$1,sub:'تلاوات نادرة — اضغط للتشغيل',index:1,tap:()=>widget.onPlay('https://archive.org/download/'+t.$2+'/'+Uri.encodeComponent(t.$3),e.key+' — '+t.$1,album:'حفلات وتسجيلات خارجية نادرة')));}
   }
   for(final e in umayyad.entries){
    if(hit(e.key))shown.add((icon:Icons.mosque,title:e.key,sub:'المسجد الأموي — ${e.value.length} تلاوة',index:0,tap:()=>setState((){_expanded.add('um${e.key}');librarySection=0;})));
    for(final t in e.value){if(hit(t.$1)||hit(e.key+' '+t.$1))shown.add((icon:Icons.play_circle_fill,title:e.key+' — '+t.$1,sub:'المسجد الأموي — اضغط للتشغيل',index:0,tap:()=>widget.onPlay('https://archive.org/download/'+t.$2+'/'+Uri.encodeComponent(t.$3),e.key+' — '+t.$1,album:'من المسجد الأموي بدمشق')));}
   }
   for(final e in ibtihalSingers){if(hit(e.$1))shown.add((icon:Icons.library_music,title:e.$1,sub:'الابتهالات — اضغط لعرض الابتهالات',index:7,tap:()=>setState((){librarySection=7;ibtihalSinger=e.$1;ibtihalQuery='';_refreshIbtihal(e.$1,e.$2);} )));}
   for(final t in adhkarAudio){if(hit(t.$1))shown.add((icon:Icons.volunteer_activism,title:t.$1,sub:'أذكار الصباح والمساء — اضغط للتشغيل',index:4,tap:()=>widget.onPlay('https://archive.org/download/'+t.$2+'/'+Uri.encodeComponent(t.$3),t.$1,album:'أذكار الصباح والمساء')));}
   for(final t in ruqyahAudio){if(hit(t.$1))shown.add((icon:Icons.shield,title:t.$1,sub:'الرقية الشرعية — اضغط للتشغيل',index:6,tap:()=>widget.onPlay('https://archive.org/download/'+t.$2+'/'+Uri.encodeComponent(t.$3),t.$1,album:'الرقية الشرعية')));}
   for(var i=1;i<=114;i++){final n=_MushafScreenState.surahNames[i-1];if(hit(n))shown.add((icon:Icons.menu_book,title:n,sub:'خواطر الشيخ الشعراوي — اضغط للاستماع',index:3,tap:()=>setState((){_expanded.add('sh$i');librarySection=3;_refreshSharawy();})));}
  }
  Widget chip(IconData icon,String label,String mode)=>Expanded(child:Material(
   color:quranChip==mode?gold:ink2,borderRadius:BorderRadius.circular(14),
   child:InkWell(onTap:()=>setState((){quranChip=mode;surahPick=null;}),borderRadius:BorderRadius.circular(14),
    child:Container(padding:const EdgeInsets.symmetric(vertical:9),
     decoration:BoxDecoration(borderRadius:BorderRadius.circular(14),border:Border.all(color:gold,width:1.2),
      gradient:quranChip==mode?const LinearGradient(colors:[Color(0xFFF0D79A),Color(0xFFC79A4B)]):null),
     child:Column(children:[Icon(icon,color:quranChip==mode?ink:gold,size:22),const SizedBox(height:3),
      Text(label,style:TextStyle(color:quranChip==mode?ink:pale,fontSize:12.5,fontWeight:FontWeight.bold))])))));
  Widget creamRow(({IconData icon,String title,String sub,int index,VoidCallback? tap}) e)=>Padding(
   padding:const EdgeInsets.only(bottom:10),
   child:Material(color:const Color(0xFFFFF6E0),borderRadius:BorderRadius.circular(18),
    child:InkWell(onTap:e.tap??()=>setState(()=>librarySection=e.index),borderRadius:BorderRadius.circular(18),
     child:Container(padding:const EdgeInsets.symmetric(horizontal:14,vertical:12),
      decoration:BoxDecoration(borderRadius:BorderRadius.circular(18),border:Border.all(color:gold,width:1.2)),
      child:Row(children:[
       Container(width:46,height:46,decoration:BoxDecoration(shape:BoxShape.circle,color:ink2,border:Border.all(color:gold,width:1.4)),
        child:const Icon(Icons.play_arrow_rounded,color:gold,size:28)),
       const SizedBox(width:12),
       Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(e.title,style:const TextStyle(color:Color(0xFF063F27),fontSize:16.5,fontWeight:FontWeight.bold)),
        const SizedBox(height:2),
        Text(e.sub,style:const TextStyle(color:Color(0xFF7A6A45),fontSize:11.5)),
       ])),
       Icon(e.icon,color:const Color(0xFF8A6A2F),size:24),
       const SizedBox(width:10),
       const Icon(Icons.favorite_border,color:Color(0xFF8A6A2F),size:22),
      ])))));
  return Container(decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Color(0xFF0A4A33),ink,ink])),
   child:ListView(padding:const EdgeInsets.fromLTRB(16,14,16,18),children:[
   Row(children:[
    const Icon(Icons.settings_outlined,color:gold,size:24),
    const Expanded(child:Column(children:[
     Text('زاد الآخرة',textAlign:TextAlign.center,style:TextStyle(color:pale,fontSize:13,fontWeight:FontWeight.bold)),
     Text('القرآن الكريم',textAlign:TextAlign.center,style:TextStyle(color:Color(0xFFF0D79A),fontSize:34,fontWeight:FontWeight.bold,height:1.15)),
     Text('استمع إلى أجمل التلاوات',textAlign:TextAlign.center,style:TextStyle(color:Colors.white70,fontSize:12)),
    ])),
    zadLogo(40),
   ]),
   const SizedBox(height:14),
   TextField(controller:librarySearchCtl,textInputAction:TextInputAction.search,onChanged:(v)=>setState(()=>libraryQuery=v.trim()),
    style:const TextStyle(color:Color(0xFF063F27),fontWeight:FontWeight.w600),
    decoration:InputDecoration(hintText:quranChip=='surahs'?'ابحث عن اسم السورة أو رقمها...':'ابحث عن اسم القارئ...',hintStyle:const TextStyle(color:Color(0xFF9A8A65),fontSize:13),
     prefixIcon:const Icon(Icons.search,color:Color(0xFF8A6A2F)),
     suffixIcon:libraryQuery.isEmpty?null:IconButton(icon:const Icon(Icons.close,color:Color(0xFF8A6A2F)),tooltip:'مسح البحث',onPressed:(){librarySearchCtl.clear();setState(()=>libraryQuery='');}),
     filled:true,fillColor:const Color(0xFFFFF6E0),
     contentPadding:const EdgeInsets.symmetric(vertical:12),
     enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(999),borderSide:const BorderSide(color:gold,width:1.2)),
     focusedBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(999),borderSide:const BorderSide(color:gold,width:1.6)))),
   const SizedBox(height:12),
   Row(children:[
    chip(Icons.menu_book_rounded,'السور','surahs'),
    const SizedBox(width:10),
    chip(Icons.person_rounded,'القراء','readers'),
    const SizedBox(width:10),
    chip(Icons.auto_awesome,'التلاوات المميزة','featured'),
   ]),
   const SizedBox(height:16),
   if(quranChip=='surahs')...surahRows(creamRow)
   else if(quranChip=='featured')...featuredRows(creamRow)
   else ...[
    if(shown.isEmpty)const Padding(padding:EdgeInsets.symmetric(vertical:24),
     child:Text('لا توجد نتائج مطابقة',textAlign:TextAlign.center,style:TextStyle(color:pale))),
    ...shown.map(creamRow),
   ],
   const SizedBox(height:6),
   ValueListenableBuilder<int>(valueListenable:OfflineAudio.revision,builder:(c,_,__)=>Card(color:ink2,child:ListTile(
    leading:const Icon(Icons.download_done,color:gold),
    title:const Text('المحتوى المحمّل أوفلاين',style:TextStyle(color:pale,fontWeight:FontWeight.bold)),
    subtitle:Text(OfflineAudio.count==0?'لا يوجد محتوى محمّل بعد':'${OfflineAudio.count} مقطع — ${OfflineAudio.formatSize(OfflineAudio.totalBytes)}',style:const TextStyle(color:Colors.white54,fontSize:11)),
    trailing:const Icon(Icons.chevron_left,color:gold),
    onTap:showOfflineManager,
   ))),
  ]));
 }

 // «السور» chip, in-page: 114 surahs filtered by the same search box;
 // tapping one lists its murattal recitations + Shaarawi khawater here,
 // without leaving the Quran screen (Said 2027-01-02).
 List<Widget> surahRows(Widget Function(({IconData icon,String title,String sub,int index,VoidCallback? tap})) creamRow){
  final pick=surahPick;
  if(pick==null){
   final rows=<Widget>[];
   for(var i=1;i<=114;i++){
    final n=_MushafScreenState.surahNames[i-1];
    if(libraryQuery.isNotEmpty&&!arabicSearchMatches(n,libraryQuery)&&libraryQuery!='$i')continue;
    rows.add(creamRow((icon:Icons.menu_book,title:n,sub:'السورة $i · ${ayahCounts[i-1]} آية — اضغط لعرض التلاوات',index:5,tap:()=>setState(()=>surahPick=i))));
   }
   if(rows.isEmpty)rows.add(const Padding(padding:EdgeInsets.symmetric(vertical:24),child:Text('لا توجد نتائج مطابقة',textAlign:TextAlign.center,style:TextStyle(color:pale))));
   return rows;
  }
  final name=_MushafScreenState.surahNames[pick-1];
  return [
   Row(children:[
    IconButton(onPressed:()=>setState(()=>surahPick=null),icon:const Icon(Icons.arrow_forward,color:gold,size:26),tooltip:'كل السور'),
    Expanded(child:Text(name,textAlign:TextAlign.center,style:const TextStyle(color:pale,fontSize:20,fontWeight:FontWeight.bold))),
    const SizedBox(width:48),
   ]),
   const SizedBox(height:10),
   creamRow((icon:Icons.lightbulb_outline,title:'خواطر الشيخ الشعراوي — $name',sub:'خواطر حول السورة — اضغط للاستماع',index:3,tap:()=>setState((){_expanded.add('sh$pick');librarySection=3;_refreshSharawy();}))),
   FutureBuilder<List<dynamic>>(future:reciters,builder:(c,snap){
    if(snap.connectionState!=ConnectionState.done)return const Padding(padding:EdgeInsets.all(16),child:Center(child:CircularProgressIndicator(color:gold)));
    if(snap.hasError||!snap.hasData)return const Padding(padding:EdgeInsets.all(16),child:Text('تعذر تحميل القراء، تحقق من الاتصال',textAlign:TextAlign.center,style:TextStyle(color:pale)));
    final rows=<Widget>[];
    for(final reciterName in [...classic,...modern]){
     for(final raw in snap.data!){
      final m=Map<String,dynamic>.from(raw as Map);
      final n=(m['name']??'').toString();
      if(!(n.contains(reciterName)||reciterName.contains(n)))continue;
      final ms=(m['moshaf'] as List?)??[];
      if(ms.isEmpty)break;
      final server=(Map<String,dynamic>.from(ms.first as Map)['server']??'').toString();
      if(server.isEmpty)break;
      final url=server+pick.toString().padLeft(3,'0')+'.mp3';
      rows.add(creamRow((icon:Icons.headphones,title:'$reciterName — $name',sub:'المصحف المرتل — اضغط للتشغيل',index:5,tap:()=>widget.onPlay(url,'$reciterName — $name',album:'تلاوات القرآن الكريم'))));
      break;
     }
    }
    if(rows.isEmpty)return const Padding(padding:EdgeInsets.all(16),child:Text('لا توجد تلاوات متاحة لهذه السورة',textAlign:TextAlign.center,style:TextStyle(color:pale)));
    return Column(children:rows);
   }),
  ];
 }
 // «التلاوات المميزة» chip, in-page: featured Umayyad + documented rare
 // tracks, playable directly, filtered by the same search box.
 List<Widget> featuredRows(Widget Function(({IconData icon,String title,String sub,int index,VoidCallback? tap})) creamRow){
  final rows=<Widget>[];
  bool hit(String t)=>libraryQuery.isEmpty||arabicSearchMatches(t,libraryQuery);
  for(final e in umayyad.entries){
   for(final t in e.value){
    if(!hit(e.key+' '+t.$1))continue;
    rows.add(creamRow((icon:Icons.mosque,title:e.key+' — '+t.$1,sub:'المسجد الأموي — اضغط للتشغيل',index:0,tap:()=>widget.onPlay('https://archive.org/download/'+t.$2+'/'+Uri.encodeComponent(t.$3),e.key+' — '+t.$1,album:'من المسجد الأموي بدمشق'))));
   }
  }
  for(final e in rareCustom.entries){
   for(final t in e.value){
    if(!hit(e.key+' '+t.$1))continue;
    rows.add(creamRow((icon:Icons.mic,title:e.key+' — '+t.$1,sub:'تلاوات نادرة موثقة — اضغط للتشغيل',index:1,tap:()=>widget.onPlay('https://archive.org/download/'+t.$2+'/'+Uri.encodeComponent(t.$3),e.key+' — '+t.$1,album:'حفلات وتسجيلات خارجية نادرة'))));
   }
  }
  if(rows.isEmpty)rows.add(const Padding(padding:EdgeInsets.symmetric(vertical:24),child:Text('لا توجد نتائج مطابقة',textAlign:TextAlign.center,style:TextStyle(color:pale))));
  return rows;
 }
 void showOfflineManager(){
  showModalBottomSheet(context:context,isScrollControlled:true,backgroundColor:ink2,shape:const RoundedRectangleBorder(borderRadius:BorderRadius.vertical(top:Radius.circular(28))),builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>SizedBox(
   height:MediaQuery.of(ctx).size.height*.8,
   child:Column(children:[
    const SizedBox(height:16),
    const Text('المحتوى المحمّل أوفلاين',style:TextStyle(color:pale,fontSize:19,fontWeight:FontWeight.bold)),
    const SizedBox(height:6),
    Text('${OfflineAudio.count} مقطع — ${OfflineAudio.formatSize(OfflineAudio.totalBytes)} — يعمل بدون إنترنت',style:const TextStyle(color:Colors.white54,fontSize:11)),
    const SizedBox(height:12),
    Expanded(child:OfflineAudio.count==0
     ?const Center(child:Text('لا يوجد محتوى محمّل بعد.',textAlign:TextAlign.center,style:TextStyle(color:Colors.white54,height:1.8)))
     :ListView(children:OfflineAudio.items.map((e)=>ListTile(
       leading:const Icon(Icons.play_circle_fill,color:gold),
       title:Text(e.value['title']??'',style:const TextStyle(color:Colors.white,fontSize:13)),
       subtitle:Text('${e.value['album']??''} — ${OfflineAudio.formatSize(int.tryParse(e.value['size']??'0')??0)}',style:const TextStyle(color:Colors.white38,fontSize:10)),
       trailing:IconButton(icon:const Icon(Icons.delete_outline,color:Colors.redAccent),tooltip:'حذف',onPressed:()async{await OfflineAudio.delete(e.key);update((){});}),
       onTap:(){Navigator.pop(ctx);widget.onPlay(e.key,e.value['title']??'',album:e.value['album']??'زاد الآخرة');},
      )).toList())),
    if(OfflineAudio.count>0)Padding(padding:const EdgeInsets.all(16),child:SizedBox(width:double.infinity,child:OutlinedButton.icon(
     onPressed:()async{await OfflineAudio.clearAll();update((){});},
     icon:const Icon(Icons.delete_sweep,color:Colors.redAccent),
     label:const Text('حذف كل المحتوى المحمّل',style:TextStyle(color:Colors.redAccent)),
    ))),
   ]),
  )));
 }
 String cleanIbtihalTitle(String name){
  var t=name.replaceAll(RegExp(r'\.mp3$',caseSensitive:false),'');
  t=t.replaceFirst(RegExp(r'^\d+\s+'),'').trim();
  return t;
 }
 Widget ibtihalatTab(){
  final singer=ibtihalSinger;
  if(singer==null){
   return ListView(padding:const EdgeInsets.all(14),children:[
    Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),gradient:const LinearGradient(colors:[Color(0xFF0E5A3E),ink2]),border:Border.all(color:gold.withValues(alpha:.5))),child:const Column(children:[Icon(Icons.library_music,color:gold,size:38),SizedBox(height:8),Text('الابتهالات',style:TextStyle(color:pale,fontSize:18,fontWeight:FontWeight.bold)),Text('ابتهالات كبار المبتهلين، مقسمة حسب كل مبتهل',style:TextStyle(color:Colors.white60,fontSize:11))])),
    const SizedBox(height:12),
    ...ibtihalSingers.map((e)=>Card(color:ink2,child:ListTile(
     leading:const CircleAvatar(backgroundColor:ink3,child:Icon(Icons.mic,color:gold)),
     title:Text(e.$1,style:const TextStyle(color:pale,fontWeight:FontWeight.bold)),
     subtitle:const Text('اضغط لعرض الابتهالات',style:TextStyle(color:Colors.white54,fontSize:11)),
     trailing:const Icon(Icons.chevron_left,color:gold),
     onTap:(){setState((){ibtihalSinger=e.$1;ibtihalQuery='';});_refreshIbtihal(e.$1,e.$2);},
    ))),
   ]);
  }
  return Column(children:[
   Padding(padding:const EdgeInsets.fromLTRB(14,12,14,4),child:TextField(
    onChanged:(v)=>setState(()=>ibtihalQuery=v.trim()),
    style:const TextStyle(color:pale),
    decoration:InputDecoration(
     hintText:'ابحث في ابتهالات $singer',
     hintStyle:const TextStyle(color:Colors.white38,fontSize:12),
     prefixIcon:const Icon(Icons.search,color:gold),
     filled:true,fillColor:ink2,
     contentPadding:const EdgeInsets.symmetric(vertical:10),
     enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(16),borderSide:BorderSide(color:gold.withValues(alpha:.22))),
     focusedBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(16),borderSide:const BorderSide(color:gold)),
    ),
   )),
   Expanded(child:Builder(builder:(c){
     final all=_ibtihalLive[singer]??bundledIbtihalat[singer]??const <List<String>>[];
     final tracks=all.where((t)=>arabicSearchMatches(t[0],ibtihalQuery)).toList();
     if(tracks.isEmpty)return const Center(child:Text('لا توجد نتائج مطابقة',style:TextStyle(color:pale)));
     return ListView.builder(padding:const EdgeInsets.all(14),itemCount:tracks.length+1,itemBuilder:(c,i){
      if(i==0)return section(singer,'${tracks.length} ابتهال');
      final t=tracks[i-1];
      return Card(color:ink2,child:audioTile(title:t[0],url:t[1],album:'الابتهالات — $singer',dense:true));
     });
    })),
  ]);
 }
 Widget staticAudioTab(List<(String,String,String)> items,String heading)=>ListView(padding:const EdgeInsets.all(14),children:[
  Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),gradient:const LinearGradient(colors:[Color(0xFF0E5A3E),ink2]),border:Border.all(color:gold.withValues(alpha:.5))),child:Column(children:[const Icon(Icons.volunteer_activism,color:gold,size:38),const SizedBox(height:8),Text(heading,textAlign:TextAlign.center,style:const TextStyle(color:pale,fontSize:18,fontWeight:FontWeight.bold)),const Text('تسجيلات موثقة المصدر من الأرشيف',style:TextStyle(color:Colors.white60,fontSize:11))])),
  const SizedBox(height:12),
  ...items.map((t){
   final url='https://archive.org/download/'+t.$2+'/'+Uri.encodeComponent(t.$3);
   return Card(color:ink2,child:audioTile(title:t.$1,url:url,album:heading));
  }),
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
  return Card(color:ink2,margin:const EdgeInsets.only(bottom:8),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16),side:BorderSide(color:gold.withValues(alpha:.16))),child:ExpansionTile(key:ValueKey('rec$name-${_expanded.contains('rec$name')}'),initiallyExpanded:_expanded.contains('rec$name'),onExpansionChanged:(v)=>setState(()=>v?_expanded.add('rec$name'):_expanded.remove('rec$name')),leading:CircleAvatar(backgroundColor:ink3,child:const Icon(Icons.headphones,color:gold)),title:Text(name,style:const TextStyle(color:pale,fontWeight:FontWeight.w600)),subtitle:Text((m?['name']??'تلاوات').toString(),style:const TextStyle(color:Colors.white54,fontSize:11)),children:[if(_expanded.contains('rec$name')&&server.isEmpty)const Padding(padding:EdgeInsets.all(12),child:Text('لا يوجد رابط صوت متاح')),if(_expanded.contains('rec$name')&&server.isNotEmpty)FutureBuilder<List<dynamic>>(future:surahs,builder:(c,s){if(!s.hasData)return const Padding(padding:EdgeInsets.all(12),child:LinearProgressIndicator(color:gold));return Column(children:s.data!.map((raw){final x=Map<String,dynamic>.from(raw as Map);final no=x['number'] as int;final url=server+no.toString().padLeft(3,'0')+'.mp3';return audioTile(title:name+' — '+x['name'].toString(),url:url,album:'تلاوات القرآن الكريم',subtitle:x['numberOfAyahs'].toString()+' آية',dense:true);}).toList());})]));
 }
 Widget radioTab()=>FutureBuilder<List<dynamic>>(future:radios,builder:(c,s){
  if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator(color:gold));
  if(s.hasError)return retry('تعذر تحميل الإذاعات',()=>setState(()=>radios=load(api+'/radios?language=ar','radios')));
  final list=s.data!.map((x)=>Map<String,dynamic>.from(x as Map)).toList();
  return ListView.builder(padding:const EdgeInsets.all(14),itemCount:list.length+2,itemBuilder:(c,i){
   if(i==0)return Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),gradient:const LinearGradient(colors:[Color(0xFF0E5A3E),ink2]),border:Border.all(color:gold.withValues(alpha:.5))),child:Column(children:[const Icon(Icons.radio,color:gold,size:38),const SizedBox(height:8),const Text('إذاعة القرآن الكريم من القاهرة',style:TextStyle(color:pale,fontSize:18,fontWeight:FontWeight.bold)),const Text('بث مباشر من المصدر',style:TextStyle(color:Colors.white60,fontSize:11)),const SizedBox(height:12),FilledButton.icon(onPressed:()=>widget.onOpenLive?.call(),icon:const Icon(Icons.play_arrow),label:const Text('استمع الآن'))]));
   if(i==1)return section('كل الإذاعات','اختر الإذاعة التي تفضلها');
   final r=list[i-2];
   return ListTile(leading:const Icon(Icons.podcasts,color:gold),title:Text((r['name']??'إذاعة').toString(),style:const TextStyle(color:Colors.white)),trailing:IconButton(onPressed:()=>playRadio(r),icon:const Icon(Icons.play_circle,color:gold)));
  });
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
    key:ValueKey('um${e.key}-${_expanded.contains('um${e.key}')}'),
    initiallyExpanded:_expanded.contains('um${e.key}'),
    onExpansionChanged:(v)=>setState(()=>v?_expanded.add('um${e.key}'):_expanded.remove('um${e.key}')),
    leading:const Icon(Icons.library_music,color:gold),
    title:Text(e.key,style:const TextStyle(color:pale)),
    subtitle:Text(e.value.length.toString()+' تلاوة من الأموي',style:const TextStyle(color:Colors.white54,fontSize:11)),
    children:e.value.map((t){
     final url='https://archive.org/download/'+t.$2+'/'+Uri.encodeComponent(t.$3);
     return audioTile(title:e.key+' — '+t.$1,url:url,album:'من المسجد الأموي بدمشق',dense:true);
    }).toList(),
   ))),
  ]);
 }
 final Map<String,String> _rareQuery={};
 final Map<String,int> _rareShown={};
 bool _shahatLoading=false;
 Future<void> _playShahatAalaGhashiya()async{
  if(_shahatLoading)return;
  setState(()=>_shahatLoading=true);
  try{
   final dir=await getTemporaryDirectory();
   final file=File(dir.path+'/shahat-aala-ghashiya.m4a');
   if(!await file.exists()||await file.length()<1000000){
    final b64=StringBuffer();
    for(var i=1;i<=8;i++){
     final r=await http.get(Uri.parse('https://saidelghysh.github.io/Elghysh/audio/shahat-aala-ghashiya-$i.txt')).timeout(const Duration(seconds:30));
     if(r.statusCode!=200)throw Exception('chunk $i');
     b64.write(r.body.trim());
    }
    await file.writeAsBytes(base64Decode(b64.toString()),flush:true);
   }
   await widget.onPlay(Uri.file(file.path).toString(),'الشحات محمد أنور — سورتي الأعلى والغاشية',album:'حفلات وتسجيلات خارجية نادرة');
  }catch(_){
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر تحميل التلاوة، تحقق من الاتصال')));
  }finally{
   if(mounted)setState(()=>_shahatLoading=false);
  }
 }
 Widget rareHaflasTab(){
  return ListView(padding:const EdgeInsets.all(14),children:[
   section('حفلات وتسجيلات خارجية نادرة','تسجيلات أرشيفية لكبار القراء'),
   ...rareCustom.entries.map((e)=>Card(color:ink2,child:ExpansionTile(
    leading:const Icon(Icons.library_music,color:gold),
    title:Text(e.key,style:const TextStyle(color:pale)),
    subtitle:Text(e.value.length.toString()+' تلاوات نادرة موثقة',style:const TextStyle(color:Colors.white54,fontSize:11)),
    children:e.value.map((t){
     final url='https://archive.org/download/'+t.$2+'/'+Uri.encodeComponent(t.$3);
     return audioTile(title:e.key+' — '+t.$1,url:url,album:'حفلات وتسجيلات خارجية نادرة',dense:true);
    }).toList(),
   ))),
   ...haflas.map((e)=>Card(color:ink2,child:ExpansionTile(
    key:ValueKey('rare${e.$2}-${_expanded.contains('rare${e.$2}')}'),
    initiallyExpanded:_expanded.contains('rare${e.$2}'),
    onExpansionChanged:(v)=>setState(()=>v?_expanded.add('rare${e.$2}'):_expanded.remove('rare${e.$2}')),
    leading:const Icon(Icons.library_music,color:gold),
    title:Text(e.$1,style:const TextStyle(color:pale)),
    subtitle:const Text('تسجيلات أرشيفية',style:TextStyle(color:Colors.white54,fontSize:11)),
    children:[if(_expanded.contains('rare${e.$2}'))FutureBuilder<List<dynamic>>(future:archiveCached(e.$2),builder:(c,s){
     if(s.connectionState!=ConnectionState.done)return const Padding(padding:EdgeInsets.all(12),child:LinearProgressIndicator(color:gold));
     if(s.hasError)return const Padding(padding:EdgeInsets.all(12),child:Text('الملفات غير متاحة حاليًا'));
     final all=s.data??[];
     final q=(_rareQuery[e.$2]??'').trim();
     final filtered=q.isEmpty?all:all.where((f)=>arabicSearchMatches(archiveTitle(f as Map),q)||arabicSearchMatches((f['name']??'').toString(),q)).toList();
     // Huge collections (الشحات/الليثي آلاف الملفات): render at most 300
     // tiles so the app stays light; search covers the whole collection.
     final shownCount=_rareShown[e.$2]??60;
     final shown=filtered.take(shownCount).toList();
     return Column(children:[
      if(e.$1=='الشحات محمد أنور')ListTile(
       dense:true,
       leading:_shahatLoading?const SizedBox(width:30,height:30,child:CircularProgressIndicator(color:gold,strokeWidth:2)):const Icon(Icons.play_circle_fill,color:gold,size:30),
       title:const Text('سورتي الأعلى والغاشية',style:TextStyle(color:pale,fontSize:12,fontWeight:FontWeight.w600)),
       subtitle:const Text('في ذكرى وفاة الشيخ 13 يناير 2008 (57 سنة) — 11:10',style:TextStyle(color:Colors.white54,fontSize:10)),
       trailing:const Icon(Icons.play_arrow,color:gold),
       onTap:_playShahatAalaGhashiya,
      ),
      if(all.length>40)Padding(padding:const EdgeInsets.fromLTRB(14,8,14,4),child:TextField(
       onChanged:(v)=>setState((){_rareQuery[e.$2]=v;_rareShown[e.$2]=60;}),
       style:const TextStyle(color:pale,fontSize:13),
       decoration:InputDecoration(
        hintText:'ابحث في ${all.length} تلاوة — ${e.$1}',
        hintStyle:const TextStyle(color:Colors.white38,fontSize:12),
        prefixIcon:const Icon(Icons.search,color:gold,size:20),
        filled:true,fillColor:ink3,
        contentPadding:const EdgeInsets.symmetric(vertical:8),
        enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:BorderSide(color:gold.withValues(alpha:.22))),
        focusedBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:const BorderSide(color:gold)),
       ),
      )),
      if(filtered.length>shown.length)Padding(padding:const EdgeInsets.all(8),child:Text('يُعرض ${shown.length} من ${filtered.length} — البحث يشمل الكل',style:const TextStyle(color:Colors.white54,fontSize:11))),
      ...shown.map((f){
       final name=(f as Map)['name'].toString();final title=archiveTitle(f);
       final url='https://archive.org/download/'+e.$2+'/'+Uri.encodeComponent(name);
       return audioTile(title:e.$1+' — '+title,url:url,album:'حفلات وتسجيلات خارجية نادرة',dense:true);
      }),
      if(filtered.length>shown.length)Padding(padding:const EdgeInsets.fromLTRB(14,4,14,12),child:OutlinedButton.icon(
       onPressed:()=>setState(()=>_rareShown[e.$2]=shownCount+100),
       icon:const Icon(Icons.expand_more,color:gold),
       label:const Text('عرض المزيد',style:TextStyle(color:pale)),
       style:OutlinedButton.styleFrom(side:BorderSide(color:gold.withValues(alpha:.45))),
      )),
     ]);
    })],
   ))),
  ]);
 }
 Future<List<Map<String,String>>> loadSharawyEpisodes(int surahNumber) async {
  // elsharawy.com now blocks automated access, so use the complete
  // archive.org collection of the Shaykh's Khawatir recordings.
  const collection='Khwater.El-Sharawy.Fi.Tafsir.EL-Quran-Karim-Up-By-mUSLEm';
  List<dynamic> files;
  try{
   files=await (_sharawyCollection??=archiveCached(collection));
  }catch(e){
   _sharawyCollection=null; // never cache a failed future forever
   rethrow;
  }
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
   return ListView.builder(
    padding:const EdgeInsets.all(14),
    itemCount:items.length+3,
    itemBuilder:(c,idx){
     if(idx==0)return Column(children:[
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
     ]);
     if(idx<=items.length){
      final raw=items[idx-1];
      final surah=Map<String,dynamic>.from(raw as Map);
      final number=surah['number'] as int;
      final name=surah['name'].toString();
      return Card(
       color:ink2,
       margin:const EdgeInsets.only(bottom:7),
       child:ExpansionTile(
        key:ValueKey('sh$number-${_expanded.contains('sh$number')}'),
        initiallyExpanded:_expanded.contains('sh$number'),
        onExpansionChanged:(v){setState(()=>v?_expanded.add('sh$number'):_expanded.remove('sh$number'));if(v)_refreshSharawy();},
        leading:CircleAvatar(backgroundColor:ink3,child:Text(number.toString(),style:const TextStyle(color:gold,fontSize:12))),
        title:Text(name,style:const TextStyle(color:pale,fontWeight:FontWeight.w600)),
        subtitle:Text('خواطر سورة '+name,style:const TextStyle(color:Colors.white54,fontSize:10)),
        children:[
         if(_expanded.contains('sh$number'))Column(children:(_sharawyLive[number]??bundledSharawy[number]??const <List<String>>[]).map((item)=>audioTile(
            title:item[0],
            url:item[1],
            album:'خواطر الشيخ الشعراوي — '+name,
            subtitle:'تشغيل داخل زاد الآخرة',
            dense:true,
           )).toList()),
        ],
       ),
      );
     }
     return Column(children:[
     const SizedBox(height:8),
     Card(color:ink2,child:ListTile(
      leading:const Icon(Icons.radio,color:gold),
      title:const Text('البرنامج التراثي — إذاعة القرآن الكريم',style:TextStyle(color:pale)),
      subtitle:const Text('فتح صفحة البرنامج من المصدر الرسمي',style:TextStyle(color:Colors.white54,fontSize:10)),
      trailing:const Icon(Icons.open_in_new,color:gold),
      onTap:()=>launchUrl(Uri.parse('https://misrquran.gov.eg/programmes/details/b0bcd502-20c1-4b53-a342-3d3f2f99b3c8'),mode:LaunchMode.externalApplication),
     )),
     ]);
    },
   );
  },
 ); Widget section(String a,String b)=>Padding(padding:const EdgeInsets.only(bottom:10),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(a,style:const TextStyle(color:pale,fontSize:17,fontWeight:FontWeight.bold)),Text(b,style:const TextStyle(color:Colors.white54,fontSize:11))]));
 Widget retry(String msg,VoidCallback fn)=>Center(child:Column(mainAxisSize:MainAxisSize.min,children:[Text(msg),TextButton(onPressed:fn,child:const Text('إعادة المحاولة'))]));
}

// --- Prayer page ornaments matching Said's approved reference ---
class _MihrabClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final w = size.width, h = size.height;
    return Path()
      ..moveTo(0, h)
      ..lineTo(0, h * .34)
      ..quadraticBezierTo(0, h * .16, w * .10, h * .13)
      ..quadraticBezierTo(w * .22, h * .10, w * .30, h * .045)
      ..quadraticBezierTo(w * .40, h * .005, w / 2, 0)
      ..quadraticBezierTo(w * .60, h * .005, w * .70, h * .045)
      ..quadraticBezierTo(w * .78, h * .10, w * .90, h * .13)
      ..quadraticBezierTo(w, h * .16, w, h * .34)
      ..lineTo(w, h)
      ..close();
  }

  @override
  bool shouldReclip(_MihrabClipper old) => false;
}

class _MihrabFramePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = _MihrabClipper().getClip(size);
    canvas.drawPath(
      path,
      Paint()
        ..color = gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
    final inner = Path()..addPath(path, Offset.zero);
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(.965, .94);
    canvas.translate(-size.width / 2, -size.height / 2);
    canvas.drawPath(
      inner,
      Paint()
        ..color = gold.withValues(alpha: .55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    canvas.restore();
    // Star medallion at the arch apex.
    final c = Offset(size.width / 2, 4);
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      canvas.drawLine(
        c,
        c + Offset(math.sin(a) * 11, -math.cos(a) * 11),
        Paint()
          ..color = gold
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.drawCircle(c, 4.5, Paint()..color = gold);
    canvas.drawCircle(c, 2, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_MihrabFramePainter old) => false;
}

// Subtle arabesque diamond lattice for the page background.
class _ArabesquePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = gold.withValues(alpha: .05)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    const step = 44.0;
    for (var y = 0.0; y < size.height + step; y += step) {
      for (var x = 0.0; x < size.width + step; x += step) {
        final cx = x + ((y / step).round().isOdd ? step / 2 : 0);
        canvas.drawPath(
          Path()
            ..moveTo(cx, y - step * .32)
            ..lineTo(cx + step * .32, y)
            ..lineTo(cx, y + step * .32)
            ..lineTo(cx - step * .32, y)
            ..close(),
          paint,
        );
        canvas.drawCircle(
          Offset(cx, y),
          1.4,
          Paint()..color = gold.withValues(alpha: .07),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_ArabesquePainter old) => false;
}

// Gold line-art prayer icons drawn in code, as in the reference:
// 0 Fajr sunrise, 1 Dhuhr sun, 2 Asr sun+cloud, 3 Maghrib mosque, 4 Isha crescent.
class PrayerGlyph extends StatelessWidget {
  final int kind;
  final double size;
  const PrayerGlyph({super.key, required this.kind, this.size = 54});
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: gold, width: 1.4),
      color: ink.withValues(alpha: .35),
      boxShadow: [BoxShadow(color: gold.withValues(alpha: .18), blurRadius: 8)],
    ),
    child: CustomPaint(painter: _PrayerGlyphPainter(kind)),
  );
}

class _PrayerGlyphPainter extends CustomPainter {
  final int kind;
  _PrayerGlyphPainter(this.kind);
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;
    final line = Paint()
      ..color = gold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = gold;
    void rays(
      Offset centre,
      double inner,
      double outer,
      int count,
      double from,
      double to,
    ) {
      for (var i = 0; i < count; i++) {
        final a = from + (to - from) * (count == 1 ? 0 : i / (count - 1));
        canvas.drawLine(
          centre + Offset(math.sin(a) * inner, -math.cos(a) * inner),
          centre + Offset(math.sin(a) * outer, -math.cos(a) * outer),
          line,
        );
      }
    }

    switch (kind) {
      case 0: // sunrise over horizon lines
        canvas.drawArc(
          Rect.fromCircle(center: c + Offset(0, r * .18), radius: r * .34),
          math.pi,
          math.pi,
          false,
          line,
        );
        rays(
          c + Offset(0, r * .18),
          r * .44,
          r * .58,
          7,
          -math.pi / 2.4,
          math.pi / 2.4,
        );
        for (var i = 0; i < 3; i++) {
          final y = c.dy + r * (.30 + i * .17);
          canvas.drawLine(
            Offset(c.dx - r * (.52 - i * .09), y),
            Offset(c.dx + r * (.52 - i * .09), y),
            line,
          );
        }
      case 1: // full sun
        canvas.drawCircle(c, r * .30, line);
        canvas.drawCircle(c, r * .20, line);
        rays(c, r * .42, r * .60, 12, 0, math.pi * 11 / 6);
      case 2: // afternoon sun behind cloud
        canvas.drawCircle(c + Offset(r * .16, -r * .22), r * .24, line);
        rays(
          c + Offset(r * .16, -r * .22),
          r * .32,
          r * .46,
          7,
          -math.pi / 2.2,
          math.pi / 1.6,
        );
        final cloud = Path()
          ..moveTo(c.dx - r * .48, c.dy + r * .34)
          ..quadraticBezierTo(
            c.dx - r * .52,
            c.dy + r * .02,
            c.dx - r * .26,
            c.dy,
          )
          ..quadraticBezierTo(
            c.dx - r * .16,
            c.dy - r * .24,
            c.dx + r * .06,
            c.dy - r * .10,
          )
          ..quadraticBezierTo(
            c.dx + r * .34,
            c.dy - r * .16,
            c.dx + r * .42,
            c.dy + r * .08,
          )
          ..quadraticBezierTo(
            c.dx + r * .56,
            c.dy + r * .20,
            c.dx + r * .44,
            c.dy + r * .34,
          )
          ..close();
        canvas.drawPath(cloud, line);
      case 3: // mosque with dome and minarets
        final base = c.dy + r * .42;
        canvas.drawLine(
          Offset(c.dx - r * .56, base),
          Offset(c.dx + r * .56, base),
          line,
        );
        canvas.drawRect(
          Rect.fromLTRB(c.dx - r * .34, c.dy + r * .02, c.dx + r * .34, base),
          line,
        );
        canvas.drawArc(
          Rect.fromCircle(
            center: Offset(c.dx, c.dy + r * .04),
            radius: r * .30,
          ),
          math.pi,
          math.pi,
          false,
          line,
        );
        canvas.drawLine(
          Offset(c.dx, c.dy - r * .26),
          Offset(c.dx, c.dy - r * .44),
          line,
        );
        canvas.drawCircle(Offset(c.dx, c.dy - r * .50), r * .055, fill);
        for (final side in [-1.0, 1.0]) {
          final x = c.dx + side * r * .48;
          canvas.drawLine(Offset(x, base), Offset(x, c.dy - r * .30), line);
          canvas.drawLine(
            Offset(x - r * .09, c.dy - r * .30),
            Offset(x + r * .09, c.dy - r * .30),
            line,
          );
          canvas.drawPath(
            Path()
              ..moveTo(x - r * .09, c.dy - r * .30)
              ..lineTo(x, c.dy - r * .52)
              ..lineTo(x + r * .09, c.dy - r * .30),
            line,
          );
        }
        canvas.drawArc(
          Rect.fromCircle(center: Offset(c.dx, base), radius: r * .13),
          math.pi,
          math.pi,
          false,
          line,
        );
      default: // crescent and stars
        canvas.drawCircle(c + Offset(-r * .06, 0), r * .42, line);
        canvas.drawCircle(
          c + Offset(r * .16, -r * .12),
          r * .36,
          Paint()..color = ink2,
        );
        canvas.drawArc(
          Rect.fromCircle(
            center: c + Offset(r * .16, -r * .12),
            radius: r * .36,
          ),
          math.pi * .55,
          math.pi * 1.05,
          false,
          line,
        );
        for (final star in [
          Offset(r * .34, -r * .34),
          Offset(r * .48, -r * .05),
          Offset(r * .30, r * .26),
        ]) {
          final sc = c + star;
          canvas.drawPath(
            Path()
              ..moveTo(sc.dx, sc.dy - r * .11)
              ..lineTo(sc.dx + r * .035, sc.dy - r * .035)
              ..lineTo(sc.dx + r * .11, sc.dy)
              ..lineTo(sc.dx + r * .035, sc.dy + r * .035)
              ..lineTo(sc.dx, sc.dy + r * .11)
              ..lineTo(sc.dx - r * .035, sc.dy + r * .035)
              ..lineTo(sc.dx - r * .11, sc.dy)
              ..lineTo(sc.dx - r * .035, sc.dy - r * .035)
              ..close(),
            fill,
          );
        }
    }
  }

  @override
  bool shouldRepaint(_PrayerGlyphPainter old) => old.kind != kind;
}

// Ornate corner flourish for the next-prayer card.
class _CornerOrnament extends StatelessWidget {
  final bool flipX, flipY;
  const _CornerOrnament({this.flipX = false, this.flipY = false});
  @override
  Widget build(BuildContext context) => Transform.scale(
    scaleX: flipX ? -1 : 1,
    scaleY: flipY ? -1 : 1,
    child: CustomPaint(size: const Size(46, 46), painter: _CornerPainter()),
  );
}

class _CornerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = gold.withValues(alpha: .8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromLTWH(2, 2, 34, 34),
      math.pi,
      math.pi / 2,
      false,
      line,
    );
    canvas.drawArc(
      Rect.fromLTWH(8, 8, 22, 22),
      math.pi,
      math.pi / 2,
      false,
      line,
    );
    canvas.drawCircle(const Offset(24, 24), 2.2, Paint()..color = gold);
    canvas.drawLine(const Offset(36, 4), const Offset(44, 4), line);
    canvas.drawLine(const Offset(4, 36), const Offset(4, 44), line);
  }

  @override
  bool shouldRepaint(_CornerPainter old) => false;
}

class PrayerScreen extends StatefulWidget{
 final bool active;
 final Future<void> Function(String,String,{String album,bool isRadio})? onPlay;
 const PrayerScreen({super.key,this.active=true,this.onPlay});
 @override State<PrayerScreen> createState()=>_PrayerScreenState();
}
class _PrayerScreenState extends State<PrayerScreen>{
 Future<Map<String,dynamic>>? future;Timer? timer;DateTime now=DateTime.now();String status='';bool alertsEnabled=false;bool changing=false;bool permissionDenied=false;String selectedMuezzin='abdulbasit';int preAlertMinutes=10;int iqamaDelayMinutes=15;
 @override void initState(){super.initState();future=loadTimes();timer=Timer.periodic(const Duration(seconds:1),(_){if(mounted&&widget.active)setState(()=>now=DateTime.now());});_restoreAlerts();
  PrayerTimeService.locationRevision.addListener(_onLocationRevision);}
 void _onLocationRevision(){if(mounted)setState(()=>future=loadTimes());}
 @override void didUpdateWidget(PrayerScreen old){
  super.didUpdateWidget(old);
  // Settings changed elsewhere (sounds screen) must not be overwritten by
  // stale state held here: reload selections when this tab becomes active.
  if(widget.active&&!old.active){_restoreAlerts();setState(()=>future=loadTimes());}
 }
 @override void dispose(){timer?.cancel();PrayerTimeService.locationRevision.removeListener(_onLocationRevision);super.dispose();}
 Future<void> _restoreAlerts()async{
  try{
   await PrayerAlerts.init();
   final prefs=await SharedPreferences.getInstance();
   final saved=prefs.getBool('prayer_alerts_enabled')??false;
   if(!mounted)return;
   setState((){
    alertsEnabled=saved;
    selectedMuezzin=prefs.getString(PrayerAlerts.selectedMuezzinKey)??'abdulbasit';if(!PrayerAlerts.muezzinOptions.containsKey(selectedMuezzin))selectedMuezzin='abdulbasit';
    preAlertMinutes=prefs.getInt(PrayerAlerts.preAlertKey)??10;
    iqamaDelayMinutes=prefs.getInt(PrayerAlerts.iqamaDelayKey)??15;
   });
   if(saved){final t=await future!;await PrayerAlerts.schedule(t);}
  }catch(e){if(mounted)setState(()=>status='تعذر تهيئة التنبيهات.');}
 }
 Future<void> _saveSettings(Map<String,dynamic> times)async{
  try{
   final prefs=await SharedPreferences.getInstance();
   await prefs.setString(PrayerAlerts.selectedMuezzinKey,selectedMuezzin);
   await prefs.setInt(PrayerAlerts.preAlertKey,preAlertMinutes);
   await prefs.setInt(PrayerAlerts.iqamaDelayKey,iqamaDelayMinutes);
   if(alertsEnabled){await PrayerAlerts.schedule(times);if(mounted)setState(()=>status='تم حفظ الإعدادات وتحديث التنبيهات.');}
   else if(mounted)setState(()=>status='تم حفظ إعدادات المؤذن والتنبيهات. فعّل المفتاح لتشغيلها.');
  }catch(e){if(mounted)setState(()=>status='تعذر حفظ الإعدادات.');}
 }
 Widget _adhanSettings(Map<String,dynamic> times)=>Container(
  margin:const EdgeInsets.only(top:14),
  padding:const EdgeInsets.all(16),
  decoration:BoxDecoration(color:ink2,borderRadius:BorderRadius.circular(18),border:Border.all(color:gold.withValues(alpha:.28))),
  child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
   const Row(children:[Icon(Icons.tune,color:gold),SizedBox(width:8),Text('إعدادات الأذان والإقامة',style:TextStyle(color:pale,fontWeight:FontWeight.bold,fontSize:15))]),
   const SizedBox(height:12),
   const Text('اختر المؤذن',style:TextStyle(color:pale,fontSize:12)),
   const SizedBox(height:8),
   DropdownButtonFormField<String>(
    value:selectedMuezzin,dropdownColor:ink2,isExpanded:true,decoration:const InputDecoration(labelText:'المؤذن',border:OutlineInputBorder()),
    items:PrayerAlerts.muezzinOptions.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value['name']!,overflow:TextOverflow.ellipsis))).toList(),
    onChanged:changing?null:(v){if(v!=null)setState(()=>selectedMuezzin=v);},
   ),
   const SizedBox(height:10),
   DropdownButtonFormField<int>(
    value:preAlertMinutes,dropdownColor:ink2,decoration:const InputDecoration(labelText:'تذكير صوتي قبل الصلاة — اقترب موعد الصلاة',border:OutlineInputBorder()),
    items:const [0,5,10,15,20].map((v)=>DropdownMenuItem(value:v,child:Text(v==0?'إيقاف التذكير الصوتي':'قبل الصلاة بـ $v دقائق'))).toList(),
    onChanged:(v){if(v!=null)setState(()=>preAlertMinutes=v);},
   ),
   const SizedBox(height:10),
   DropdownButtonFormField<int>(
    value:iqamaDelayMinutes,dropdownColor:ink2,decoration:const InputDecoration(labelText:'تذكير الإقامة بعد الأذان',border:OutlineInputBorder()),
    items:const [0,5,10,15,20,30].map((v)=>DropdownMenuItem(value:v,child:Text(v==0?'بدون تذكير للإقامة':'بعد الأذان بـ $v دقيقة'))).toList(),
    onChanged:(v){if(v!=null)setState(()=>iqamaDelayMinutes=v);},
   ),
   const SizedBox(height:12),
   SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:changing?null:_testAdhan,icon:const Icon(Icons.notifications_active_outlined),label:const Text('اختبار إشعار وأذان بعد دقيقة'),style:FilledButton.styleFrom(backgroundColor:gold,foregroundColor:ink,padding:const EdgeInsets.symmetric(vertical:13)))),
   const SizedBox(height:8),
   SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:changing?null:()=>_saveSettings(times),icon:const Icon(Icons.save_outlined),label:const Text('حفظ'))),
  ]),
 );
 Future<void> _testAdhan()async{
  setState(()=>changing=true);
  try{
   final prefs=await SharedPreferences.getInstance();
   await prefs.setString(PrayerAlerts.selectedMuezzinKey,selectedMuezzin);
   await PrayerAlerts.scheduleTestAdhan(selectedMuezzin);
   if(mounted)setState(()=>status='سيصلك إشعار وصوت الأذان بعد دقيقة للاختبار.');
  }catch(e){
   if(mounted)setState(()=>status='تعذر جدولة اختبار الأذان.');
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
  }catch(e){if(mounted)setState(()=>status='تعذر تحديث الموقع.');}
  finally{if(mounted)setState(()=>changing=false);}
 }
 DateTime parse(String v){final p=v.split(' ').first.split(':');return DateTime(now.year,now.month,now.day,int.parse(p[0]),int.parse(p[1]));}
 Future<void> _openNotificationSettings()async{
  try{
   await const AndroidIntent(action:'android.settings.APP_NOTIFICATION_SETTINGS',arguments:{'android.provider.extra.APP_PACKAGE':'com.saidelghysh.zad_elakhera'}).launch();
  }catch(_){
   try{await const AndroidIntent(action:'android.settings.APPLICATION_DETAILS_SETTINGS',data:'package:com.saidelghysh.zad_elakhera').launch();}catch(e){if(mounted)setState(()=>status='افتح إعدادات الهاتف ← التطبيقات ← زاد الآخرة ← الإشعارات وفعّلها.');}
  }
 }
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
    await PrayerAlerts.schedule(times);
    if(!mounted)return;
    setState((){alertsEnabled=true;permissionDenied=false;});
    setState(()=>status='تم تفعيل الأذان والتنبيهات.');
   }else{
    await PrayerAlerts.disable();
    if(!mounted)return;
    setState(()=>alertsEnabled=false);
    setState(()=>status='تم إيقاف تنبيهات الأذان.');
   }
  }catch(e){
   debugPrint('Prayer alert activation failed: $e');
   final denied=e.toString().contains('Notification permission denied')||e.toString().contains('إذن الإشعارات');
   if(mounted)setState((){permissionDenied=denied;status=denied?'إذن الإشعارات مرفوض من إعدادات الهاتف، فلا يمكن تفعيل الأذان. فعّل إشعارات زاد الآخرة من الزر بالأسفل ثم جرّب المفتاح مرة أخرى.':'تعذر التفعيل، حاول مرة أخرى.';});
  }finally{if(mounted)setState(()=>changing=false);}
 }
 @override Widget build(BuildContext context)=>FutureBuilder<Map<String,dynamic>>(future:future,builder:(c,s){
  if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator(color:gold));
  if(s.hasError)return Center(child:TextButton(onPressed:()=>setState(()=>future=loadTimes()),child:const Text('تعذر تحميل المواقيت — إعادة المحاولة')));
  final t=s.data!;const keys=['Fajr','Sunrise','Dhuhr','Asr','Maghrib','Isha'];const names=['الفجر','الشروق','الظهر','العصر','المغرب','العشاء'];
  final entries=<MapEntry<String,DateTime>>[];
  for(var i=0;i<keys.length;i++){entries.add(MapEntry(names[i],parse(t[keys[i]].toString())));}
  final upcoming=entries.where((e)=>e.key!='الشروق'&&e.value.isAfter(now)).toList();final next=upcoming.isEmpty?MapEntry('الفجر',entries.first.value.add(const Duration(days:1))):upcoming.first;final d=next.value.difference(now);
  final passed=entries.where((e)=>e.key!='الشروق'&&!e.value.isAfter(now)).toList();final current=passed.isEmpty?null:passed.last.key;
  String fmt(DateTime v)=>PrayerTimeService.displayTime(v.hour.toString().padLeft(2,'0')+':'+v.minute.toString().padLeft(2,'0'));
  final h=hijriFromGregorian(now);
  const weekdays=['الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت','الأحد'];
  const hMonths=['محرم','صفر','ربيع الأول','ربيع الآخر','جمادى الأولى','جمادى الآخرة','رجب','شعبان','رمضان','شوال','ذو القعدة','ذو الحجة'];
  const gMonths=['يناير','فبراير','مارس','أبريل','مايو','يونيو','يوليو','أغسطس','سبتمبر','أكتوبر','نوفمبر','ديسمبر'];
  final sunrise=entries[1].value;
  final rows=[entries[0],entries[2],entries[3],entries[4],entries[5]];
  final subs=['قبل الشروق ${fmt(sunrise)}','بعد الزوال','صلاة العصر','بعد الغروب','صلاة العشاء'];
  final prevEntry=passed.isEmpty?null:passed.last;
  final progress=(prevEntry==null||next.value==prevEntry.value)?0.0:(now.difference(prevEntry.value).inSeconds/next.value.difference(prevEntry.value).inSeconds).clamp(0.0,1.0);
  return Container(decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[ink3,ink,ink])),child:Stack(children:[
   Positioned.fill(child:CustomPaint(painter:_ArabesquePainter())),
   ListView(padding:const EdgeInsets.fromLTRB(14,10,14,16),children:[
   const Center(child:Column(children:[
    Icon(Icons.menu_book_rounded,color:gold,size:20),
    Text('زاد الآخرة',style:TextStyle(color:pale,fontSize:24,fontWeight:FontWeight.bold,height:1.1)),
    Text('ZAD AL-AKHIRAH',style:TextStyle(color:gold,fontSize:9,letterSpacing:3)),
   ])),
   const SizedBox(height:8),
   SizedBox(height:252,width:double.infinity,child:Stack(children:[
    Positioned.fill(child:ClipPath(clipper:_MihrabClipper(),child:Stack(children:[
     Positioned.fill(child:Image.memory(prayerMosqueBytes,fit:BoxFit.cover,cacheWidth:1080)),
     Positioned.fill(child:Container(color:switch(current){'الفجر'=>const Color(0x33FFD76A),'الظهر'||'العصر'=>const Color(0x1AFFF3C4),'المغرب'=>const Color(0x40FF9A3C),_=>const Color(0x59020D24)})),
     Positioned.fill(child:Container(decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,stops:[0,.42,.72,1],colors:[Colors.transparent,Colors.transparent,Color(0xB3032A1E),Color(0xF2032A1E)])))),
    ]))),
    Positioned.fill(child:CustomPaint(painter:_MihrabFramePainter())),
    Positioned(left:14,right:14,bottom:10,child:Column(children:[
     const Text('مواقيت الصلاة',style:TextStyle(color:Color(0xFFF0D79A),fontSize:36,height:1.15,fontWeight:FontWeight.bold,shadows:[Shadow(color:Colors.black87,blurRadius:10)])),
     Row(mainAxisAlignment:MainAxisAlignment.center,children:[Container(width:56,height:1,color:gold),const Padding(padding:EdgeInsets.symmetric(horizontal:6),child:Icon(Icons.auto_awesome,color:gold,size:13)),Container(width:56,height:1,color:gold)]),
     const SizedBox(height:6),
     Row(children:[
      Expanded(child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
       const Icon(Icons.location_on,color:gold,size:15),const SizedBox(width:3),
       Flexible(child:Text(PrayerTimeService.locationLabel,style:const TextStyle(color:Colors.white,fontSize:12.5,fontWeight:FontWeight.bold,shadows:[Shadow(color:Colors.black87,blurRadius:6)]),overflow:TextOverflow.ellipsis)),
       IconButton(onPressed:changing?null:_refreshLocation,icon:const Icon(Icons.my_location,size:15,color:gold),padding:EdgeInsets.zero,constraints:const BoxConstraints(minWidth:28,minHeight:28),tooltip:'تحديث الموقع'),
      ])),
      Container(width:1,height:30,color:gold.withValues(alpha:.6)),
      Expanded(child:Column(children:[
       Text('${weekdays[now.weekday-1]} ${h.$3} ${hMonths[h.$2-1]} ${h.$1} هـ',style:const TextStyle(color:Colors.white,fontSize:12,fontWeight:FontWeight.bold,shadows:[Shadow(color:Colors.black87,blurRadius:6)]),overflow:TextOverflow.ellipsis),
       Text('${now.day} ${gMonths[now.month-1]} ${now.year}',style:const TextStyle(color:pale,fontSize:11,shadows:[Shadow(color:Colors.black87,blurRadius:6)])),
      ])),
     ]),
    ])),
   ])),
   const SizedBox(height:12),
   Container(decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF0D5C3F),ink2,ink]),border:Border.all(color:gold,width:1.4),boxShadow:[BoxShadow(color:gold.withValues(alpha:.22),blurRadius:16,offset:const Offset(0,5))]),child:Stack(children:[
    const Positioned(top:4,right:4,child:_CornerOrnament()),
    const Positioned(top:4,left:4,child:_CornerOrnament(flipX:true)),
    const Positioned(bottom:4,right:4,child:_CornerOrnament(flipY:true)),
    const Positioned(bottom:4,left:4,child:_CornerOrnament(flipX:true,flipY:true)),
    Padding(padding:const EdgeInsets.fromLTRB(16,14,16,14),child:Column(children:[
     Row(crossAxisAlignment:CrossAxisAlignment.center,children:[
      const ZadAnalogClock(size:138,roman:true),
      const SizedBox(width:12),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.center,children:[
       Row(mainAxisAlignment:MainAxisAlignment.center,children:[Container(width:26,height:1,color:gold.withValues(alpha:.7)),const Padding(padding:EdgeInsets.symmetric(horizontal:6),child:Text('الصلاة القادمة',style:TextStyle(color:pale,fontSize:13,fontWeight:FontWeight.bold))),Container(width:26,height:1,color:gold.withValues(alpha:.7))]),
       const SizedBox(height:2),
       FittedBox(fit:BoxFit.scaleDown,child:Text('صلاة ${next.key}',style:const TextStyle(color:Color(0xFFF0D79A),fontSize:34,fontWeight:FontWeight.bold,height:1.15))),
       Container(padding:const EdgeInsets.symmetric(horizontal:14,vertical:2),decoration:BoxDecoration(borderRadius:BorderRadius.circular(999),border:Border.all(color:gold.withValues(alpha:.65))),child:Text('متبقٍّ على الصلاة ${fmt(next.value)}',style:const TextStyle(color:pale,fontSize:11.5))),
       const SizedBox(height:8),
       Row(mainAxisAlignment:MainAxisAlignment.center,children:[
        for(var i=0;i<3;i++)...[
         if(i>0)const Padding(padding:EdgeInsets.symmetric(horizontal:3),child:Text(':',style:TextStyle(color:gold,fontSize:20,fontWeight:FontWeight.bold))),
         Container(width:52,padding:const EdgeInsets.symmetric(vertical:5),decoration:BoxDecoration(color:ink.withValues(alpha:.45),borderRadius:BorderRadius.circular(12),border:Border.all(color:gold.withValues(alpha:.75))),child:Column(children:[Text([(d.inHours),(d.inMinutes%60),(d.inSeconds%60)][i].toString().padLeft(2,'0'),style:const TextStyle(color:pale,fontSize:21,fontWeight:FontWeight.bold,height:1.1)),Text(const ['ساعة','دقيقة','ثانية'][i],style:const TextStyle(color:Colors.white70,fontSize:9.5))])),
        ],
       ]),
      ])),
     ]),
     const SizedBox(height:12),
     Row(children:[
      Text(prevEntry==null?'':fmt(prevEntry.value),style:const TextStyle(color:Colors.white70,fontSize:11)),
      const SizedBox(width:8),
      Expanded(child:Stack(alignment:Alignment.centerRight,children:[
       Container(height:5,decoration:BoxDecoration(color:gold.withValues(alpha:.25),borderRadius:BorderRadius.circular(999))),
       FractionallySizedBox(widthFactor:progress,child:Container(height:5,decoration:BoxDecoration(gradient:const LinearGradient(colors:[gold,Color(0xFFF0D79A)]),borderRadius:BorderRadius.circular(999),boxShadow:[BoxShadow(color:gold.withValues(alpha:.7),blurRadius:6)]))),
      ])),
      const SizedBox(width:8),
      Text(fmt(next.value),style:const TextStyle(color:pale,fontSize:11,fontWeight:FontWeight.bold)),
     ]),
     if(prevEntry!=null)Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text(next.key,style:const TextStyle(color:Colors.white54,fontSize:10)),Text(prevEntry.key,style:const TextStyle(color:Colors.white54,fontSize:10))]),
    ])),
   ])),
   const SizedBox(height:12),
   ...List.generate(rows.length,(i){
    final e=rows[i];final isNext=e.key==next.key&&upcoming.isNotEmpty;final isCurrent=e.key==current&&!isNext;
    return Container(margin:const EdgeInsets.only(bottom:8),child:Stack(clipBehavior:Clip.none,children:[
     Container(padding:const EdgeInsets.symmetric(horizontal:14,vertical:10),decoration:BoxDecoration(borderRadius:BorderRadius.circular(16),gradient:isCurrent?const LinearGradient(colors:[Color(0xFF8A6A2F),Color(0xFF0D5C3F),ink2]):const LinearGradient(colors:[Color(0xFF0A4A33),ink2]),border:Border.all(color:gold.withValues(alpha:isCurrent?1.0:isNext?0.8:0.45),width:isCurrent?1.6:1.1),boxShadow:isCurrent?[BoxShadow(color:gold.withValues(alpha:.45),blurRadius:16,offset:const Offset(0,4))]:null),child:Row(children:[
      PrayerGlyph(kind:i,size:52),
      const SizedBox(width:12),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
       Text(e.key,style:TextStyle(color:isCurrent?pale:Colors.white,fontSize:19,fontWeight:FontWeight.bold,height:1.15)),
       Text(isNext?'الصلاة القادمة':subs[i],style:TextStyle(color:isNext?gold:Colors.white60,fontSize:11.5)),
      ])),
      Text(fmt(e.value),style:TextStyle(color:isCurrent?const Color(0xFFF0D79A):pale,fontSize:21,fontWeight:FontWeight.bold)),
     ])),
     if(isCurrent)Positioned(top:-8,right:18,child:Container(padding:const EdgeInsets.symmetric(horizontal:12,vertical:2),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFFF0D79A),gold]),borderRadius:BorderRadius.circular(999),boxShadow:[BoxShadow(color:gold.withValues(alpha:.5),blurRadius:8)]),child:const Text('الآن',style:TextStyle(color:ink,fontSize:11,fontWeight:FontWeight.bold)))),
    ]));
   }),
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
   if(permissionDenied)Padding(padding:const EdgeInsets.only(top:10),child:SizedBox(width:double.infinity,child:OutlinedButton.icon(onPressed:_openNotificationSettings,icon:const Icon(Icons.settings_outlined,color:gold),label:const Text('فتح إعدادات إشعارات التطبيق')))),
   if(status.isNotEmpty)Padding(padding:const EdgeInsets.all(10),child:Text(status,textAlign:TextAlign.center,style:const TextStyle(color:pale,fontSize:12))),
   const Padding(padding:EdgeInsets.only(top:14),child:Text('يتم حساب المواقيت محليًا حسب إحداثيات موقعك وطريقة الحساب المناسبة للمنطقة.',style:TextStyle(color:Colors.white38,fontSize:10),textAlign:TextAlign.center))
   ])]));
 });
}

// Qibla bearing from the current location (unchanged calculation).
double qiblaBearingToKaaba(){
 const kaabaLatitude=21.4225,kaabaLongitude=39.8262;
 final lat1=PrayerTimeService.latitude*math.pi/180;
 final lat2=kaabaLatitude*math.pi/180;
 final deltaLongitude=(kaabaLongitude-PrayerTimeService.longitude)*math.pi/180;
 final y=math.sin(deltaLongitude);
 final x=math.cos(lat1)*math.tan(lat2)-math.sin(lat1)*math.cos(deltaLongitude);
 return (math.atan2(y,x)*180/math.pi+360)%360;
}

// Black-and-gold qibla compass matching Said's reference image: glowing
// gold rings with graduations, N/E/S/W dial turning with the device
// heading, a large gold needle and a small Kaaba marker on the rim, both
// following the real qibla direction. Degree below is the real bearing.
class QiblaCompass extends StatelessWidget{
 final double size;
 const QiblaCompass({super.key,this.size=340});
 @override Widget build(BuildContext context){
  final bearing=qiblaBearingToKaaba();
  return StreamBuilder<CompassEvent>(
   stream:FlutterCompass.events,
   builder:(c,snap){
    final heading=snap.data?.heading;
    return Column(mainAxisSize:MainAxisSize.min,children:[
     SizedBox(width:size,height:size,child:CustomPaint(painter:_QiblaPainter(bearing:bearing,heading:heading??0))),
     const SizedBox(height:6),
     Row(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.start,children:[
      Container(width:44,height:1,margin:const EdgeInsets.only(top:34),color:gold.withValues(alpha:.45)),
      const SizedBox(width:14),
      Text('${bearing.round()}°',style:const TextStyle(color:Color(0xFFE8C87E),fontSize:58,height:1.05,fontWeight:FontWeight.w300)),
      const SizedBox(width:14),
      Container(width:44,height:1,margin:const EdgeInsets.only(top:34),color:gold.withValues(alpha:.45)),
     ]),
     const Text('درجة',style:TextStyle(color:pale,fontSize:13)),
     const SizedBox(height:4),
     Text(heading==null?'البوصلة غير متاحة على هذا الجهاز — الدرجة من موقعك الحالي':'اتجاه القبلة من ${PrayerTimeService.locationLabel}',textAlign:TextAlign.center,style:const TextStyle(color:Colors.white54,fontSize:11)),
    ]);
   },
  );
 }
}

class _QiblaPainter extends CustomPainter{
 final double bearing,heading;
 _QiblaPainter({required this.bearing,required this.heading});
 Offset _dir(double deg)=>Offset(math.sin(deg*math.pi/180),-math.cos(deg*math.pi/180));
 @override void paint(Canvas canvas,Size size){
  final center=Offset(size.width/2,size.height/2);
  final r=size.width/2-16;
  const bright=Color(0xFFF3D68B),deep=Color(0xFFB98A3E);
  // Soft emerald heart glow on the black ground (app identity, light touch).
  canvas.drawCircle(center,r,Paint()..shader=RadialGradient(colors:[ink3.withValues(alpha:.35),Colors.transparent]).createShader(Rect.fromCircle(center:center,radius:r)));
  // Glowing outer gold ring.
  canvas.drawCircle(center,r,Paint()..style=PaintingStyle.stroke..strokeWidth=5..color=bright.withValues(alpha:.55)..maskFilter=const MaskFilter.blur(BlurStyle.normal,9));
  canvas.drawCircle(center,r,Paint()..style=PaintingStyle.stroke..strokeWidth=2.4..shader=SweepGradient(colors:const [deep,bright,deep,bright,deep]).createShader(Rect.fromCircle(center:center,radius:r)));
  canvas.drawCircle(center,r-16,Paint()..style=PaintingStyle.stroke..strokeWidth=1..color=gold.withValues(alpha:.5));
  canvas.drawCircle(center,r-52,Paint()..style=PaintingStyle.stroke..strokeWidth=.8..color=gold.withValues(alpha:.28));
  // Graduations turn with the dial (north stays true north).
  for(var i=0;i<72;i++){
   final deg=i*5-heading;
   final major=i%6==0,mid=i%2==0;
   final len=major?13.0:mid?8.0:4.5;
   canvas.drawLine(center+_dir(deg)*(r-4),center+_dir(deg)*(r-4-len),Paint()..strokeWidth=major?1.6:.9..color=gold.withValues(alpha:major ? .95 : .55));
  }
  // Cardinal letters on the dial.
  const cards=[('N',0.0),('E',90.0),('S',180.0),('W',270.0)];
  for(final (label,deg) in cards){
   final tp=TextPainter(text:TextSpan(text:label,style:TextStyle(color:label=='N'?bright:pale.withValues(alpha:.85),fontSize:15,fontWeight:FontWeight.w600)),textDirection:TextDirection.ltr)..layout();
   final pos=center+_dir(deg-heading)*(r-34);
   tp.paint(canvas,pos-Offset(tp.width/2,tp.height/2));
  }
  // Faint cross hairs.
  final cross=Paint()..strokeWidth=.7..color=gold.withValues(alpha:.18);
  canvas.drawLine(center+_dir(-heading)*(r-52),center-_dir(-heading)*(r-52),cross);
  canvas.drawLine(center+_dir(90-heading)*(r-52),center-_dir(90-heading)*(r-52),cross);
  // Large gold needle toward the Kaaba, relative to device heading.
  final rel=bearing-heading;
  final d=_dir(rel),perp=Offset(-d.dy,d.dx);
  final tip=center+d*(r-24),tail=center-d*(r*.34);
  final needle=Path()
   ..moveTo(tip.dx,tip.dy)
   ..lineTo((center+perp*11).dx,(center+perp*11).dy)
   ..lineTo(tail.dx,tail.dy)
   ..lineTo((center-perp*11).dx,(center-perp*11).dy)
   ..close();
  canvas.drawPath(needle,Paint()..color=Colors.black54..maskFilter=const MaskFilter.blur(BlurStyle.normal,5));
  canvas.drawPath(needle,Paint()..shader=LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:const [bright,deep]).createShader(Rect.fromCircle(center:center,radius:r)));
  canvas.drawLine(center,tip,Paint()..strokeWidth=1.2..color=const Color(0xFFFFF3D0).withValues(alpha:.8));
  // Kaaba marker riding the rim where the needle points.
  final k=center+d*r;
  canvas.drawCircle(k,21,Paint()..color=bright.withValues(alpha:.35)..maskFilter=const MaskFilter.blur(BlurStyle.normal,8));
  canvas.drawCircle(k,20,Paint()..style=PaintingStyle.stroke..strokeWidth=1.6..color=bright);
  final cube=Rect.fromCenter(center:k,width:24,height:21);
  canvas.drawRRect(RRect.fromRectAndRadius(cube,const Radius.circular(2)),Paint()..color=const Color(0xFF111111));
  canvas.drawRect(Rect.fromLTWH(cube.left,cube.top+4.5,cube.width,4),Paint()..color=bright);
  canvas.drawRect(Rect.fromLTWH(k.dx+3.5,k.dy+1,5.5,9.5),Paint()..color=deep);
  canvas.drawRRect(RRect.fromRectAndRadius(cube,const Radius.circular(2)),Paint()..style=PaintingStyle.stroke..strokeWidth=.8..color=gold.withValues(alpha:.8));
  // Centre hub.
  canvas.drawCircle(center,15,Paint()..shader=RadialGradient(colors:const [bright,deep]).createShader(Rect.fromCircle(center:center,radius:15)));
  canvas.drawCircle(center,15,Paint()..style=PaintingStyle.stroke..strokeWidth=1..color=const Color(0xFF8A6A2F));
  canvas.drawCircle(center,5,Paint()..color=const Color(0xFF6E521F));
 }
 @override bool shouldRepaint(_QiblaPainter old)=>old.bearing!=bearing||old.heading!=heading;
}

// Full qibla screen in the reference shape: black ground, gold title,
// big compass, real degree beneath.
class QiblaScreen extends StatelessWidget{
 const QiblaScreen({super.key});
 @override Widget build(BuildContext context){
  final w=MediaQuery.sizeOf(context).width;
  return Scaffold(
   backgroundColor:const Color(0xFF050505),
   appBar:AppBar(backgroundColor:Colors.transparent,elevation:0,iconTheme:const IconThemeData(color:gold)),
   body:SafeArea(child:SingleChildScrollView(child:Column(children:[
    const Icon(Icons.nightlight_round,color:gold,size:20),
    const SizedBox(height:8),
    const Text('بوصلة القبلة',style:TextStyle(color:pale,fontSize:30,fontWeight:FontWeight.bold)),
    const SizedBox(height:4),
    const Text('اتجاه الكعبة المشرفة',style:TextStyle(color:Colors.white60,fontSize:13)),
    const SizedBox(height:22),
    QiblaCompass(size:math.min(w-28,392)),
    const SizedBox(height:14),
    const Padding(padding:EdgeInsets.symmetric(horizontal:32),child:Text('أدر الهاتف حتى يشير السهم الذهبي والكعبة إلى اتجاه القبلة، وأبعد الهاتف عن المعادن لمعايرة البوصلة.',textAlign:TextAlign.center,style:TextStyle(color:Colors.white38,fontSize:11,height:1.7))),
    const SizedBox(height:24),
   ]))),
  );
 }
}

class PrayerAlerts{
 static final plugin=FlutterLocalNotificationsPlugin();
 static const _preferenceKey='prayer_alerts_enabled';
 static const selectedMuezzinKey='selected_adhan_muezzin';
 static const preAlertKey='prayer_pre_alert_minutes';
 static const iqamaDelayKey='prayer_iqama_delay_minutes';
 static Future<void>? _initialization;
 static const Map<String,Map<String,String>> muezzinOptions={
  'abdulbasit':{'name':'عبدالباسط عبدالصمد','sound':'adhan_abdulbasit'},
  'yasser':{'name':'ياسر الدوسري','sound':'adhan_yasser'},
  'haram_madani':{'name':'أذان الحرم النبوي — المدينة المنورة','sound':'adhan_haram_madani'},
  'haram_maki':{'name':'أذان الفجر من الحرم المكي','sound':'adhan_haram_maki'},
  'ali_mala':{'name':'علي بن أحمد ملا — الحرم المكي','sound':'adhan_ali_mala'},
  'ahmad_amade':{'name':'أحمد العمادي — قطر','sound':'adhan_ahmad_amade'},
  // Verified on archive.org (title attribution + range request 206):
  // Athanlelmenshawy «أذان الشيخ محمد صديق المنشاوي من المسجد الأموي بدمشق».
  'minshawi':{'name':'محمد صديق المنشاوي','url':'https://archive.org/download/Athanlelmenshawy/%D8%A3%D8%B0%D8%A7%D9%86%20%D8%A7%D9%84%D8%B4%D9%8A%D8%AE%20%D9%85%D8%AD%D9%85%D8%AF%20%D8%B5%D8%AF%D9%8A%D9%82%20%D8%A7%D9%84%D9%85%D9%86%D8%B4%D8%A7%D9%88%D9%8A.mp3'},
  // 20240913_20240913_2350 «أذان من الشيخ ناصر القطامي».
  'qatami':{'name':'ناصر القطامي','url':'https://archive.org/download/KuranDosyalarm/NasirKatemi-kurdiMakami.mp3'},
  // Adhans collection (archive.org/details/KuranDosyalarm), file-name attribution, range-checked 206:
  'toukhy':{'name':'محمد الطوخي','url':'https://archive.org/download/KuranDosyalarm/MuhammedTuhi.mp3'},
  'rifaat':{'name':'محمد رفعت','url':'https://archive.org/download/KuranDosyalarm/MuhammmedRifat-1.mp3'},
  'tobar':{'name':'نصر الدين طوبار','url':'https://archive.org/download/KuranDosyalarm/NasreddinTubar.mp3'},
  'naqshabandi':{'name':'سيد النقشبندي','url':'https://archive.org/download/KuranDosyalarm/SeyyidNakshibendi.mp3'},
  'behtimi':{'name':'كامل يوسف البهتيمي','url':'https://archive.org/download/KuranDosyalarm/KamilYusufBehtimi-1.mp3'},
  'shashai':{'name':'عبد الفتاح الشعشاعي','url':'https://archive.org/download/KuranDosyalarm/AbdulfettahShashai.mp3'},
  'husari':{'name':'محمود خليل الحصري','url':'https://archive.org/download/KuranDosyalarm/MahmudHalilHusari-rastMakami.mp3'},
  'mustafa_ismail':{'name':'مصطفى إسماعيل','url':'https://archive.org/download/KuranDosyalarm/1-mustafaIsmail.mp3'},
 };
 static Future<void> init()async{
  try{await (_initialization??=_initialize());}
  catch(e){_initialization=null;rethrow;}
 }
 static Future<void> _initialize()async{
  tzdata.initializeTimeZones();
  await refreshTimeZone();
  final ok=await plugin.initialize(const InitializationSettings(android:AndroidInitializationSettings('ic_stat_zad')),
   onDidReceiveNotificationResponse:(response){
    if(response.payload=='zad_update')zadMarkUpdateNotificationTapped();
   });
  if(ok!=true)throw StateError('تعذر تهيئة الإشعارات');
 }
 // Re-read the device timezone (travel/DST while the process stayed alive).
 // Some OEMs return non-standard names; fall back instead of throwing and
 // leaving every alarm unscheduled.
 static Future<void> refreshTimeZone()async{
  try{
   tzdata.initializeTimeZones();
   final deviceTimeZone=await FlutterTimezone.getLocalTimezone();
   try{
    tz.setLocalLocation(tz.getLocation(deviceTimeZone));
   }catch(_){
    const aliases={'Asia/Calcutta':'Asia/Kolkata','US/Eastern':'America/New_York',
     'US/Central':'America/Chicago','US/Mountain':'America/Denver',
     'US/Pacific':'America/Los_Angeles','GMT':'UTC','Etc/GMT':'UTC'};
    final alias=aliases[deviceTimeZone];
    if(alias!=null)tz.setLocalLocation(tz.getLocation(alias));
    else debugPrint('Unknown device timezone kept as-is: $deviceTimeZone');
   }
  }catch(e){debugPrint('Timezone refresh failed: $e');}
 }
 // Live diagnostic for the adhan settings screen: permission, exact-alarm
 // capability and how many notifications Android currently holds for us.
 static Future<String> diagnostic()async{
  try{
   await init();
   final android=plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
   final granted=await android?.areNotificationsEnabled();
   final exact=await android?.canScheduleExactNotifications();
   final pending=await plugin.pendingNotificationRequests();
   final enabled=await isEnabled();
   return 'الإشعارات: ${granted==true?'مسموحة':'غير مسموحة'} · المنبه الدقيق: ${exact==true?'متاح':'غير متاح'} · الأذان مفعّل: ${enabled?'نعم':'لا'} · تنبيهات مجدولة الآن: ${pending.length}';
  }catch(e){return 'تعذر فحص حالة الإشعارات: $e';}
 }
 static Future<bool> isEnabled()async{final p=await SharedPreferences.getInstance();return p.getBool(_preferenceKey)??false;}
 static Future<void> cancelPrayerAlerts()async{
  for(var dayOffset=0;dayOffset<30;dayOffset++){
   for(var i=0;i<5;i++){
    await plugin.cancel(1000+dayOffset*10+i);
    await plugin.cancel(2000+dayOffset*10+i);
    await plugin.cancel(3000+dayOffset*10+i);
    await plugin.cancel(4000+dayOffset*10+i);
   }
   await plugin.cancel(5000+dayOffset);
   await plugin.cancel(5100+dayOffset);
   await plugin.cancel(5200+dayOffset);
  }
 }
 static Future<void> disable()async{
  await init();
  await cancelPrayerAlerts();
  // Native silent windows / Fajr calls must stop too, not just notifications.
  try{await ZadNative.scheduleSilentWindows(const []);}catch(_){}
  try{await ZadNative.scheduleFajrCalls(const []);}catch(_){}
  final p=await SharedPreferences.getInstance();
  await p.setBool(_preferenceKey,false);
  await p.remove('prayer_alerts_fingerprint');
  await p.remove('prayer_alerts_schedule_day');
 }
 static Future<AndroidNotificationSound> _resolveSound(Map<String,String> chosen)async{
  final raw=chosen['sound'];
  if(raw!=null)return RawResourceAndroidNotificationSound(raw);
  final url=chosen['url'];
  if(url!=null){
   try{
    // Bounded wait: a stalled muezzin download must not freeze scheduling;
    // the fallback channel is keyed by sound, so once the file lands the
    // next schedule creates the correct channel automatically.
    final path=await OfflineAudio.download(url,'أذان — ${chosen['name']}','الأذان')
        .timeout(const Duration(minutes:2),onTimeout:()=>null);
    if(path!=null&&await File(path).exists()&&await File(path).length()>10000){
     final external=await _externalSound(path);
     if(external!=null)return external;
    }
   }catch(e){debugPrint('Muezzin notification sound resolve failed: $e');}
  }
  // Never schedule a silent adhan: if a downloaded muezzin file cannot be
  // resolved/read by the notification service, fall back to a bundled raw
  // adhan that Android can always play from the APK.
  return const RawResourceAndroidNotificationSound('adhan_abdulbasit');
 }
 // Said's decision (2026-12-28): the adhan rings even when the phone is
 // silent, so it always uses the alarm stream. Respect-silent applies to
 // the pre-prayer reminder and iqama only. The channel id carries the
 // resolved sound key: Android channel sound is immutable, so a channel
 // first created with the fallback sound must not lock a URL muezzin to
 // Abdul Basit forever — when the real file resolves, the key changes and
 // a fresh channel is created.
 static String _soundKey(AndroidNotificationSound sound){
  final raw=sound is RawResourceAndroidNotificationSound?sound.sound
      :sound is UriAndroidNotificationSound?sound.sound:'default';
  var h=0x811c9dc5;
  for(final c in raw.codeUnits){h^=c;h=(h*0x01000193)&0xffffffff;}
  return h.toRadixString(16).padLeft(8,'0');
 }
 static String _adhanChannelId(String selected,AndroidNotificationSound sound)=>
  'adhan_${selected}_v11_${_soundKey(sound)}_alarm';
 static Future<void> _createAdhanChannel(String selected,Map<String,String> chosen,AndroidNotificationSound sound)async{
  final android=plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  if(android==null)return;
  // Android notification channel sound/importance are immutable after first
  // creation. Earlier adhan channels could be created silent (sound not yet
  // resolved / user-lowered importance), so delete them and create a fresh
  // alarm-usage channel with the resolved sound before scheduling.
  for(final oldId in ['adhan_${selected}_v10_alarm','adhan_${selected}_v9_notif','adhan_${selected}_v9_alarm','adhan_${selected}_v8_alarm','adhan_${selected}_v7_alarm','adhan_${selected}_v6_alarm','adhan_${selected}_v5','adhan_${selected}_v4','adhan_${selected}_v3','adhan_${selected}_v2','adhan_$selected']){
   try{await android.deleteNotificationChannel(oldId);}catch(_){}
  }
  await android.createNotificationChannel(AndroidNotificationChannel(
   _adhanChannelId(selected,sound),'الأذان — ${chosen['name']}',
   description:'تنبيه الأذان بصوت المؤذن المختار',
   importance:Importance.max,playSound:true,sound:sound,
   enableVibration:true,
   // The adhan is an alarm: notification-usage sound follows the separate
   // notification volume, which can be zero on a ringing phone and made
   // the 2.3.52 test arrive silent. Alarm usage plays on the alarm stream.
   audioAttributesUsage:AudioAttributesUsage.alarm,
  ));
 }

 static Future<UriAndroidNotificationSound?> _externalSound(String sourcePath)async{
  // File-URI sounds in app-specific storage are silent on Samsung: the
  // notification service cannot read them under scoped storage. Publish a
  // copy to shared audio storage (MediaStore) and use its content:// URI,
  // which the system can read. Cache the URI so scheduling does not create
  // duplicate media entries.
  try{
   final source=File(sourcePath);
   if(!await source.exists()||await source.length()<=10000)return null;
   final name=sourcePath.split('/').last;
   final prefs=await SharedPreferences.getInstance();
   final cacheKey='notif_sound_uri_${name}_${await source.length()}';
   final cached=prefs.getString(cacheKey);
   if(cached!=null&&cached.startsWith('content://')){
    // The user may have cleaned Music/ZadAlAkhira; a stale content:// URI
    // makes the adhan arrive completely silent. Verify, then re-publish.
    if(await ZadNative.contentUriExists(cached))return UriAndroidNotificationSound(cached);
    await prefs.remove(cacheKey);
   }
   final ext=await getExternalStorageDirectory();
   final base=ext??await getApplicationSupportDirectory();
   final dir=Directory(base.path+'/notification_sounds');
   if(!await dir.exists())await dir.create(recursive:true);
   final copy=File(dir.path+'/'+name);
   if(await copy.exists())await copy.delete();
   await source.copy(copy.path);
   final uri=await FileDownloader().uri.moveFileToSharedStorage(
    Uri.file(copy.path),SharedStorage.audio,directory:'ZadAlAkhira',mimeType:'audio/mpeg');
   if(uri==null)return null;
   await prefs.setString(cacheKey,uri.toString());
   return UriAndroidNotificationSound(uri.toString());
  }catch(e){debugPrint('Shared notification sound failed: $e');return null;}
 }
 static Future<AndroidNotificationSound?> _prePrayerSound()async{
  try{
   final ext=await getExternalStorageDirectory();
   final base=ext??await getApplicationSupportDirectory();
   final dir=Directory(base.path+'/notification_sounds');
   if(!await dir.exists())await dir.create(recursive:true);
   final file=File(dir.path+'/pre_prayer_voice.mp3');
   final bytes=base64Decode(prePrayerSoundBase64);
   if(!await file.exists()||await file.length()!=bytes.length){
    await file.writeAsBytes(bytes,flush:true);
   }
   return await _externalSound(file.path);
  }catch(_){return null;}
 }
 // Real scheduled test: a genuine notification with the adhan sound one
 // minute from now (not an in-app preview), so the whole path — permission,
 // exact alarm, channel, receiver, sound — is proven on the device without
 // waiting for a prayer. Returns a human-readable status for the screen.
 static Future<String> scheduleTestAdhan(String selected)async{
  await init();
  final chosen=muezzinOptions[selected]??muezzinOptions['abdulbasit']!;
  final android=plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  final granted=await android?.requestNotificationsPermission();
  if(granted==false)throw StateError('إذن الإشعارات غير مسموح به من إعدادات الهاتف');
  final exact=await android?.canScheduleExactNotifications()==true;
  final sound=await _resolveSound(chosen);
  await _createAdhanChannel(selected,chosen,sound);
  final details=NotificationDetails(android:AndroidNotificationDetails(
   _adhanChannelId(selected,sound),'الأذان — ${chosen['name']}',
   channelDescription:'تنبيه الأذان بصوت المؤذن المختار',
   importance:Importance.max,priority:Priority.max,playSound:true,
   sound:sound,category:AndroidNotificationCategory.alarm,
   audioAttributesUsage:AudioAttributesUsage.alarm,
   enableVibration:true,
  ));
  final when=DateTime.now().add(const Duration(seconds:60));
  await plugin.zonedSchedule(9902,'اختبار الأذان — زاد الآخرة','هذا إشعار مجدول حقيقي بصوت المؤذن: ${chosen['name']}',tz.TZDateTime.from(when,tz.local),details,androidScheduleMode:exact?AndroidScheduleMode.exactAllowWhileIdle:AndroidScheduleMode.inexactAllowWhileIdle,uiLocalNotificationDateInterpretation:UILocalNotificationDateInterpretation.absoluteTime);
  final hh=when.hour.toString().padLeft(2,'0'),mm=when.minute.toString().padLeft(2,'0'),ss=when.second.toString().padLeft(2,'0');
  return 'تمت جدولة اختبار حقيقي الساعة $hh:$mm:$ss (بعد دقيقة). اقفل الشاشة واستنى الإشعار وصوت الأذان.\nالقناة: ${_adhanChannelId(selected,sound)} · الصوت: ${chosen['sound']??'adhan_abdulbasit'} · مسار الصوت: منبّه (alarm)\n${await diagnostic()}';
 }
 static Future<void> _zoned(int id,String title,String body,DateTime when,NotificationDetails details,AndroidScheduleMode mode)async{
  // A time that passed during the long scheduling pass must be skipped,
  // not thrown: zonedSchedule in the past throws and would abort the
  // remaining 30 days of alarms.
  if(!when.isAfter(DateTime.now().add(const Duration(seconds:2))))return;
  try{await plugin.zonedSchedule(id,title,body,tz.TZDateTime.from(when,tz.local),details,androidScheduleMode:mode,uiLocalNotificationDateInterpretation:UILocalNotificationDateInterpretation.absoluteTime);}
  catch(e){debugPrint('zonedSchedule $id failed ($e), retry inexact');
   await plugin.zonedSchedule(id,title,body,tz.TZDateTime.from(when,tz.local),details,androidScheduleMode:AndroidScheduleMode.inexactAllowWhileIdle,uiLocalNotificationDateInterpretation:UILocalNotificationDateInterpretation.absoluteTime);}
 }
 static Future<int>? _scheduling;
 // Coalesce concurrent reschedules: HomeScreen (3s after open) and
 // PrayerScreen (restore) both call schedule() on every app open. Running
 // two full cancel+reschedule passes at once, or killing the app during
 // the long sequential cancel phase, could leave today's adhan cancelled
 // and never rescheduled — while the one-shot test button still worked.
 static Future<int> schedule(Map<String,dynamic> todayTimes,{bool background=false}){
  return _scheduling??=_schedule(todayTimes,background:background).whenComplete(()=>_scheduling=null);
 }
 static Future<int> _schedule(Map<String,dynamic> todayTimes,{bool background=false})async{
  await init();
  final prefs=await SharedPreferences.getInstance();
  final selected=prefs.getString(selectedMuezzinKey)??'abdulbasit';
  final chosen=muezzinOptions[selected]??muezzinOptions['abdulbasit']!;
  final preMinutes=prefs.getInt(preAlertKey)??10;
  final iqamaMinutes=prefs.getInt(iqamaDelayKey)??15;
  final adhanEnabled=prefs.getBool('alert_adhan_enabled')??true;
  final iqamaEnabled=prefs.getBool('alert_iqama_enabled')??true;
  final endMinutes=prefs.getInt('alert_end_minutes')??0;
  final duhaEnabled=prefs.getBool('alert_duha_enabled')??false;
  final lastThirdEnabled=prefs.getBool('alert_last_third_enabled')??false;
  final silentEnabled=prefs.getBool('alert_silent_prayer_enabled')??false;
  final silentMinutes=prefs.getInt('alert_silent_minutes')??30;
  final respectSilent=prefs.getBool('alert_respect_silent')??true;
  final generalVolumeEnabled=prefs.getBool('alert_general_volume_enabled')??false;
  final generalVolume=prefs.getInt('alert_general_volume')??10;
  final adhanStopMinutes=prefs.getInt('alert_adhan_stop_minutes')??0;
  final fajrCallsEnabled=prefs.getBool('fajr_calls_enabled')??false;
  final fajrCallOffset=prefs.getInt('fajr_calls_offset_minutes')??0;
  final fajrList=prefs.getStringList('fajr_calls_list')??[];
  final fajrCallCount=fajrList.length;
  // Skip the full 30-day reschedule when it already ran today with the
  // same settings and Android still holds the alarms. Re-running it on
  // every app open was the churn that could cancel today's adhan.
  // The version tag forces one reschedule after this update.
  final fingerprint='2.3.62|$selected|$preMinutes|$iqamaMinutes|$adhanEnabled|$iqamaEnabled|$endMinutes|$duhaEnabled|$lastThirdEnabled|$silentEnabled|$silentMinutes|$respectSilent|$fajrCallsEnabled|$fajrCallOffset|${fajrList.join(';')}|${todayTimes.values.join(',')}';
  final todayKey=DateTime.now().toIso8601String().substring(0,10);
  if(prefs.getString('prayer_alerts_fingerprint')==fingerprint&&prefs.getString('prayer_alerts_schedule_day')==todayKey){
   final pending=await plugin.pendingNotificationRequests();
   if(pending.length>=100){
    // Notifications survived, but native silent/Fajr alarms may have been
    // cleared by a reboot; re-arm them from persisted state (cheap).
    try{await ZadNative.restoreNativeAlarms();}catch(_){}
    return pending.length;
   }
  }
  if(generalVolumeEnabled){try{await ZadNative.setAlarmVolume(generalVolume);}catch(_){}}
  final android=plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  // Background renewal cannot show a permission dialog; only check status.
  final notificationsGranted=background
      ?await android?.areNotificationsEnabled()
      :await android?.requestNotificationsPermission();
  if(notificationsGranted==false)throw StateError('إذن الإشعارات مرفوض');
  // Android may return null while the exact-alarm settings screen is opening
  // or on devices where the permission is unavailable. Never interpret null
  // as permission granted: verify the actual capability after requesting it.
  // USE_EXACT_ALARM is auto-granted for alarm apps; never pop the system
  // exact-alarm settings screen from an automatic reschedule. If exact is
  // somehow unavailable, inexact alarms still deliver (possibly delayed).
  var exactGranted=false;
  try{exactGranted=await android?.canScheduleExactNotifications()==true;}
  catch(e){debugPrint('Exact alarm check failed, using inexact: $e');}
  // Notifications must still be scheduled when exact-alarm access is denied.
  // Inexact alarms may be delayed by Android, but must not make activation fail.
  final scheduleMode=exactGranted
      ?AndroidScheduleMode.exactAllowWhileIdle
      :AndroidScheduleMode.inexactAllowWhileIdle;
  const keys=['Fajr','Dhuhr','Asr','Maghrib','Isha'];
  const names=['الفجر','الظهر','العصر','المغرب','العشاء'];
  var adhanSound=await _resolveSound(chosen);
  try{await _createAdhanChannel(selected,chosen,adhanSound);}
  catch(e){debugPrint('Adhan channel create failed, fallback raw: $e');
   adhanSound=const RawResourceAndroidNotificationSound('adhan_abdulbasit');
   await _createAdhanChannel(selected,chosen,adhanSound);}
  final adhanDetails=NotificationDetails(android:AndroidNotificationDetails(
   _adhanChannelId(selected,adhanSound),'الأذان — ${chosen['name']}',
   channelDescription:'تنبيه الأذان بالصوت المختار',
   importance:Importance.max,priority:Priority.max,playSound:true,
   sound:adhanSound,category:AndroidNotificationCategory.alarm,
   audioAttributesUsage:AudioAttributesUsage.alarm,
   enableVibration:true,timeoutAfter:adhanStopMinutes>0?adhanStopMinutes*60*1000:null,
  ));
  // Spoken pre-prayer reminder (Said): voice says «اقترب موعد الصلاة»,
  // downloaded once into app storage like the new muezzins; the prayer
  // name is in the notification title/body.
  final preSound=preMinutes>0?await _prePrayerSound():null;
  if(preMinutes>0){
   final androidPlugin=plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
   for(final oldId in ['prayer_prealert_voice_v8_alarm','prayer_prealert_voice_v7_alarm','prayer_prealert_voice_v6_alarm','prayer_prealert_voice_v4','prayer_prealert_voice_v3','prayer_prealert_voice']){
    try{await androidPlugin?.deleteNotificationChannel(oldId);}catch(_){}
   }
   // Channel audio usage is immutable, so respect-silent needs its own
   // channel id; toggling the setting then actually changes behaviour.
   try{await androidPlugin?.createNotificationChannel(AndroidNotificationChannel(
    respectSilent?'prayer_prealert_voice_v9_notif':'prayer_prealert_voice_v9_alarm','تذكير صوتي قبل الصلاة',
    description:'صوت يقول اقترب موعد الصلاة قبل دخول وقتها',
    importance:Importance.max,playSound:true,sound:preSound,
    enableVibration:true,audioAttributesUsage:respectSilent?AudioAttributesUsage.notification:AudioAttributesUsage.alarm,
   ));}catch(e){debugPrint('Prealert channel create failed: $e');}
  }
  final preDetails=NotificationDetails(android:AndroidNotificationDetails(
   respectSilent?'prayer_prealert_voice_v9_notif':'prayer_prealert_voice_v9_alarm','تذكير صوتي قبل الصلاة',
   channelDescription:'صوت يقول اقترب موعد الصلاة قبل دخول وقتها',
   importance:Importance.max,priority:Priority.max,playSound:true,
   sound:preSound,category:AndroidNotificationCategory.alarm,
   audioAttributesUsage:respectSilent?AudioAttributesUsage.notification:AudioAttributesUsage.alarm,
   enableVibration:true,
  ));
  // Iqama respects silent mode (unlike the adhan itself): notification
  // usage when respect-silent is on, alarm usage when it is off.
  final iqamaDetails=NotificationDetails(android:AndroidNotificationDetails(
   respectSilent?'prayer_iqama_v3_notif':'prayer_iqama_v3_alarm','تذكير الإقامة',
   channelDescription:'تذكير بموعد الإقامة بعد الأذان',
   importance:Importance.high,priority:Priority.high,playSound:false,
   audioAttributesUsage:respectSilent?AudioAttributesUsage.notification:AudioAttributesUsage.alarm,
   enableVibration:true,
  ));
  const reminderDetails=NotificationDetails(android:AndroidNotificationDetails(
   'prayer_reminders_v1','تذكيرات الصلاة',
   channelDescription:'الضحى والثلث الأخير واقتراب انتهاء وقت الصلاة',
   importance:Importance.high,priority:Priority.high,playSound:true,
   enableVibration:true,
  ));
  // Do NOT cancel all alarms first: zonedSchedule with the same id
  // replaces the existing alarm, so rescheduling over the top keeps
  // today's adhan alive even if the process dies mid-pass. The old
  // cancel-all-first pass (690 sequential cancels) was the window in
  // which a real prayer adhan could be lost.
  final now=DateTime.now();
  final silentWindows=<Map<String,int>>[];
  final fajrCallTimes=<int>[];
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
      await _zoned(1000+dayOffset*10+i,'اقترب موعد صلاة '+names[i],'متبقي '+preMinutes.toString()+' دقيقة على الصلاة. استعد للصلاة.',preTime,preDetails,scheduleMode);
      count++;
     }
    }
    if(adhanEnabled){
     await _zoned(2000+dayOffset*10+i,'حان الآن وقت صلاة '+names[i],'زاد الآخرة — حي على الصلاة · المؤذن: '+chosen['name']!,scheduled,adhanDetails,scheduleMode);
     count++;
    }
    if(silentEnabled&&silentMinutes>0&&scheduled.isAfter(now)){
     silentWindows.add({'start':scheduled.millisecondsSinceEpoch,'end':scheduled.add(Duration(minutes:silentMinutes)).millisecondsSinceEpoch});
    }
    if(endMinutes>0){
     // End of this prayer's time = next prayer (Isha ends at next Fajr approx).
     DateTime? nextTime;
     if(i<keys.length-1){final np=timings[keys[i+1]].toString().split(' ').first.split(':');nextTime=DateTime(day.year,day.month,day.day,int.parse(np[0]),int.parse(np[1]));}
     else{final nt=await PrayerTimeService.forDate(day.add(const Duration(days:1)),todayTimes:todayTimes);final np=nt['Fajr'].toString().split(' ').first.split(':');nextTime=DateTime(day.year,day.month,day.day+1,int.parse(np[0]),int.parse(np[1]));}
     final endTime=nextTime.subtract(Duration(minutes:endMinutes));
     if(endTime.isAfter(now)&&endTime.isAfter(scheduled)){
      await _zoned(4000+dayOffset*10+i,'اقترب انتهاء وقت صلاة '+names[i],'متبقي $endMinutes دقيقة على انتهاء وقت الصلاة.',endTime,reminderDetails,scheduleMode);
      count++;
     }
    }
    if(iqamaEnabled&&iqamaMinutes>0){
     final iqamaTime=scheduled.add(Duration(minutes:iqamaMinutes));
     await _zoned(3000+dayOffset*10+i,'تذكير بإقامة صلاة '+names[i],'مرّ '+iqamaMinutes.toString()+' دقيقة على الأذان. حان وقت الاستعداد للإقامة.',iqamaTime,iqamaDetails,scheduleMode);
     count++;
    }
   }
   if(duhaEnabled){
    final sp=timings['Sunrise'].toString().split(' ').first.split(':');
    final duha=DateTime(day.year,day.month,day.day,int.parse(sp[0]),int.parse(sp[1])).add(const Duration(minutes:20));
    if(duha.isAfter(now)){await _zoned(5000+dayOffset,'تذكير بصلاة الضحى','حان وقت صلاة الضحى، صدقة عن كل مفصل.',duha,reminderDetails,scheduleMode);count++;}
   }
   if(lastThirdEnabled){
    final mp=timings['Maghrib'].toString().split(' ').first.split(':');
    final maghrib=DateTime(day.year,day.month,day.day,int.parse(mp[0]),int.parse(mp[1]));
    final nt=await PrayerTimeService.forDate(day.add(const Duration(days:1)),todayTimes:todayTimes);
    final fp=nt['Fajr'].toString().split(' ').first.split(':');
    final nextFajr=DateTime(day.year,day.month,day.day+1,int.parse(fp[0]),int.parse(fp[1]));
    final lastThird=maghrib.add(Duration(milliseconds:(nextFajr.difference(maghrib).inMilliseconds*2/3).round()));
    if(lastThird.isAfter(now)){await _zoned(5100+dayOffset,'الثلث الأخير من الليل','بدأ الثلث الأخير من الليل، وقت الدعاء والقيام.',lastThird,reminderDetails,scheduleMode);count++;}
   }
   if(fajrCallsEnabled&&fajrCallCount>0){
    final fp=timings['Fajr'].toString().split(' ').first.split(':');
    final callTime=DateTime(day.year,day.month,day.day,int.parse(fp[0]),int.parse(fp[1])).subtract(Duration(minutes:fajrCallOffset));
    if(callTime.isAfter(now))fajrCallTimes.add(callTime.millisecondsSinceEpoch);
   }
  }
  // Native helpers: silent windows + Fajr call alarms (best-effort; Android
  // may still require user confirmation to place calls from background).
  try{await ZadNative.scheduleSilentWindows(silentWindows);}catch(e){debugPrint('Silent windows schedule failed: $e');}
  try{await ZadNative.scheduleFajrCalls(fajrCallTimes);}catch(e){debugPrint('Fajr calls schedule failed: $e');}
  // Silent-windows-only / Fajr-calls-only setups schedule no notifications
  // but are still a valid activation.
  if(count==0&&silentWindows.isEmpty&&fajrCallTimes.isEmpty){
   throw StateError('لا توجد تنبيهات قادمة للجدولة — فعّل الأذان أو التذكير أو الصامت وقت الصلاة أو قائمة الفجر');
  }
  await prefs.setBool(_preferenceKey,true);
  await prefs.setString('prayer_alerts_fingerprint',fingerprint);
  await prefs.setString('prayer_alerts_schedule_day',todayKey);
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

// Full-screen live radio, matching the design Said approved on 2026-12-17
// (emerald/gold, mosque skyline, ornate card, LIVE badge, glowing play
// button, Al-Isra 9, bottom player bar). Agreed exceptions: no invented
// listener/bitrate numbers and no fake phone status bar.
class _MosqueSkylinePainter extends CustomPainter{
 @override void paint(Canvas canvas,Size size){
  final w=size.width,h=size.height;
  final fill=Paint()..shader=LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[gold.withValues(alpha:.55),gold.withValues(alpha:.08)]).createShader(Rect.fromLTWH(0,0,w,h));
  final line=Paint()..color=gold.withValues(alpha:.75)..style=PaintingStyle.stroke..strokeWidth=1.4;
  void dome(double cx,double baseY,double r,double neckH){
   final path=Path()
    ..moveTo(cx-r,baseY)
    ..lineTo(cx-r,baseY-neckH)
    ..quadraticBezierTo(cx-r,baseY-neckH-r*.9,cx,baseY-neckH-r*1.35)
    ..quadraticBezierTo(cx+r,baseY-neckH-r*.9,cx+r,baseY-neckH)
    ..lineTo(cx+r,baseY)
    ..close();
   canvas.drawPath(path,fill);canvas.drawPath(path,line);
   canvas.drawLine(Offset(cx,baseY-neckH-r*1.35),Offset(cx,baseY-neckH-r*1.35-10),line);
   canvas.drawCircle(Offset(cx,baseY-neckH-r*1.35-13),3,line);
  }
  void minaret(double cx,double baseY,double height){
   final shaft=Rect.fromLTWH(cx-5,baseY-height,10,height);
   canvas.drawRect(shaft,fill);canvas.drawRect(shaft,line);
   canvas.drawRect(Rect.fromLTWH(cx-10,baseY-height*.62,20,5),fill);
   final cap=Path()..moveTo(cx-9,baseY-height)..lineTo(cx,baseY-height-34)..lineTo(cx+9,baseY-height)..close();
   canvas.drawPath(cap,fill);canvas.drawPath(cap,line);
   canvas.drawLine(Offset(cx,baseY-height-34),Offset(cx,baseY-height-46),line);
   canvas.drawCircle(Offset(cx,baseY-height-49),3.2,line);
  }
  final base=h-2;
  // side domes and twin minarets framing the central logo, like the design
  dome(w*.10,base,w*.075,14);dome(w*.90,base,w*.075,14);
  dome(w*.21,base,w*.115,24);dome(w*.79,base,w*.115,24);
  dome(w*.38,base,w*.07,12);dome(w*.62,base,w*.07,12);
  minaret(w*.115,base,h*.80);minaret(w*.885,base,h*.80);
  canvas.drawLine(Offset(0,base),Offset(w,base),line);
  // scattered stars
  final star=Paint()..color=pale.withValues(alpha:.8);
  for(int i=0;i<36;i++){
   final x=(i*97%100)/100*w;final y=(i*57%70)/100*h;
   canvas.drawCircle(Offset(x,y),i%5==0?1.8:1.0,star);
  }
 }
 @override bool shouldRepaint(covariant CustomPainter oldDelegate)=>false;
}

Widget _ornamentDivider()=>Row(mainAxisAlignment:MainAxisAlignment.center,children:[
 Container(width:52,height:1,color:gold.withValues(alpha:.6)),
 const SizedBox(width:8),
 Transform.rotate(angle:math.pi/4,child:Container(width:7,height:7,decoration:BoxDecoration(border:Border.all(color:gold),color:ink2))),
 const SizedBox(width:8),
 Container(width:52,height:1,color:gold.withValues(alpha:.6)),
]);

class LiveRadioScreen extends StatefulWidget{
 final AudioPlayer player;final bool isCurrentRadio;final bool hasError;
 final VoidCallback onBack;final Future<void> Function() onToggle;
 final Future<void> Function() onRetry;final VoidCallback onClosePlayer;
 const LiveRadioScreen({super.key,required this.player,required this.isCurrentRadio,required this.hasError,required this.onBack,required this.onToggle,required this.onRetry,required this.onClosePlayer});
 @override State<LiveRadioScreen> createState()=>_LiveRadioScreenState();
}
class _LiveRadioScreenState extends State<LiveRadioScreen> with SingleTickerProviderStateMixin{
 late final AnimationController _eq;
 @override void initState(){super.initState();_eq=AnimationController(vsync:this,duration:const Duration(milliseconds:1100))..repeat(reverse:true);}
 @override void dispose(){_eq.dispose();super.dispose();}

 Widget _waveform(bool playing,bool buffering)=>AnimatedBuilder(animation:_eq,builder:(c,_)=>SizedBox(height:38,child:Row(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.center,children:[
  for(int i=0;i<37;i++)...[
   Container(width:3.2,height:(playing||buffering)?6+30*(0.18+0.82*((math.sin(_eq.value*math.pi*2+i*0.62)+1)/2))*(1-(i-18).abs()/27):7,decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.bottomCenter,end:Alignment.topCenter,colors:[gold.withValues(alpha:.4),pale]),borderRadius:BorderRadius.circular(3),boxShadow:playing?[BoxShadow(color:gold.withValues(alpha:.35),blurRadius:6)]:null)),
   const SizedBox(width:3.0),
  ],
 ])));

 Widget _infoItem(IconData icon,String label,{VoidCallback? onTap})=>Expanded(child:InkWell(
  onTap:onTap,borderRadius:BorderRadius.circular(16),
  child:Column(children:[
   Container(width:46,height:46,decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:gold.withValues(alpha:.75)),color:gold.withValues(alpha:.07)),child:Icon(icon,color:gold,size:22)),
   const SizedBox(height:6),
   Text(label,textAlign:TextAlign.center,style:const TextStyle(color:pale,fontSize:11.5,fontWeight:FontWeight.w600,height:1.3)),
  ]),
 ));

 @override Widget build(BuildContext context)=>StreamBuilder<PlayerState>(
  stream:widget.player.playerStateStream,
  builder:(c,snap){
   final state=snap.data;
   final playing=widget.isCurrentRadio&&(state?.playing??false);
   final showError=widget.hasError&&!playing;
   final buffering=widget.isCurrentRadio&&!showError&&(state?.processingState==ProcessingState.buffering||state?.processingState==ProcessingState.loading);
   return Container(
    // Full-bleed: the gradient must fill the whole screen. Previously the
    // Container shrink-wrapped the scaled FittedBox, so the design sat
    // off-centre with a dark empty strip on the right (Said's screenshot).
    width:double.infinity,height:double.infinity,
    decoration:const BoxDecoration(gradient:RadialGradient(center:Alignment(0,-.55),radius:1.25,colors:[Color(0xFF0B5C3D),Color(0xFF063F27),Color(0xFF032116)])),
    child:Padding(padding:const EdgeInsets.fromLTRB(16,10,16,12),child:Column(children:[
       // Header: back (right in RTL), title, bell opens background guide
       Row(children:[
        Container(decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:gold,width:1.4),color:ink2.withValues(alpha:.6)),child:IconButton(onPressed:widget.onBack,tooltip:'رجوع',icon:const Icon(Icons.arrow_forward,color:gold,size:24))),
        Expanded(child:Column(children:[
         const Text('البث المباشر',textAlign:TextAlign.center,style:TextStyle(color:gold,fontSize:30,fontWeight:FontWeight.bold,height:1.2,shadows:[Shadow(color:Color(0x66000000),blurRadius:8,offset:Offset(0,2))])),
         const SizedBox(height:2),_ornamentDivider(),
        ])),
        Container(decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:gold,width:1.4),color:ink2.withValues(alpha:.6)),child:IconButton(onPressed:()=>showBackgroundRadioGuide(context),tooltip:'تشغيل البث في الخلفية',icon:const Icon(Icons.notifications_none_rounded,color:gold,size:24))),
       ]),
       // Skyline + logo
       SizedBox(height:64,child:Stack(alignment:Alignment.bottomCenter,children:[
        Positioned.fill(child:CustomPaint(painter:_MosqueSkylinePainter())),
        Container(
         margin:const EdgeInsets.only(bottom:2),
         decoration:BoxDecoration(borderRadius:BorderRadius.circular(26),border:Border.all(color:gold,width:1.8),boxShadow:[BoxShadow(color:gold.withValues(alpha:.4),blurRadius:24,spreadRadius:-2),const BoxShadow(color:Color(0x66000000),blurRadius:14,offset:Offset(0,6))]),
         child:ClipRRect(borderRadius:BorderRadius.circular(24),child:zadLogo(50)),
        ),
       ])),
       const SizedBox(height:12),
       // Main ornate card fills remaining height; inner content scales
       // down inside it on short screens instead of overflowing.
       Expanded(child:Container(
        width:double.infinity,
        padding:const EdgeInsets.fromLTRB(16,16,16,13),
        decoration:BoxDecoration(
         gradient:const LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Color(0xFF085033),Color(0xFF04301F)]),
         borderRadius:BorderRadius.circular(30),
         border:Border.all(color:gold,width:1.8),
         boxShadow:[BoxShadow(color:Colors.black.withValues(alpha:.45),blurRadius:20,offset:const Offset(0,8)),BoxShadow(color:gold.withValues(alpha:.14),blurRadius:26,spreadRadius:-8)],
        ),
        child:LayoutBuilder(builder:(c,cardBox)=>FittedBox(
         fit:BoxFit.scaleDown,alignment:Alignment.center,
         child:SizedBox(width:cardBox.maxWidth,child:Container(
         padding:const EdgeInsets.fromLTRB(10,13,10,10),
         decoration:BoxDecoration(borderRadius:BorderRadius.circular(24),border:Border.all(color:gold.withValues(alpha:.45))),
         child:Column(children:[
          // LIVE badge
          Container(
           padding:const EdgeInsets.symmetric(horizontal:18,vertical:6),
           decoration:BoxDecoration(
            gradient:LinearGradient(colors:(playing||buffering)?const [Color(0xFFD81F36),Color(0xFF9E0E22)]:[ink3,ink2]),
            borderRadius:BorderRadius.circular(22),
            border:Border.all(color:(playing||buffering)?Colors.redAccent:gold.withValues(alpha:.6)),
            boxShadow:(playing||buffering)?[BoxShadow(color:Colors.red.withValues(alpha:.45),blurRadius:14)]:null,
           ),
           child:Row(mainAxisSize:MainAxisSize.min,children:[
            AnimatedBuilder(animation:_eq,builder:(c,_)=>Container(width:9,height:9,decoration:BoxDecoration(shape:BoxShape.circle,color:Colors.white.withValues(alpha:playing?0.55+0.45*_eq.value:0.85)))),
            const SizedBox(width:8),
            Text(playing?'مباشر LIVE':(buffering?'جارٍ الاتصال':'بث مباشر'),style:const TextStyle(color:Colors.white,fontSize:15,fontWeight:FontWeight.bold,letterSpacing:.4)),
           ]),
          ),
          const SizedBox(height:10),
          const Text('إذاعة القرآن الكريم\nمن القاهرة',textAlign:TextAlign.center,style:TextStyle(color:gold,fontSize:25,fontWeight:FontWeight.bold,height:1.3,shadows:[Shadow(color:Color(0x80000000),blurRadius:10,offset:Offset(0,3))])),
          const SizedBox(height:10),_ornamentDivider(),const SizedBox(height:10),
          const Text('استماع مباشر من داخل التطبيق',style:TextStyle(color:pale,fontSize:15,fontWeight:FontWeight.w600)),
          const SizedBox(height:8),
          _waveform(playing,buffering),
          const SizedBox(height:12),
          // Big glowing play/pause
          GestureDetector(
           onTap:buffering?widget.onRetry:widget.onToggle,
           child:Container(
            width:74,height:74,
            decoration:BoxDecoration(
             shape:BoxShape.circle,
             gradient:const RadialGradient(colors:[Color(0xFF0E6B47),Color(0xFF04301F)]),
             border:Border.all(color:gold,width:3),
             boxShadow:[BoxShadow(color:gold.withValues(alpha:.55),blurRadius:30,spreadRadius:2),const BoxShadow(color:Color(0x66000000),blurRadius:16,offset:Offset(0,6))],
            ),
            child:Container(
             margin:const EdgeInsets.all(7),
             decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:pale.withValues(alpha:.65),width:1.2)),
             child:buffering
              ?const Padding(padding:EdgeInsets.all(30),child:CircularProgressIndicator(color:pale,strokeWidth:3.5))
              :Icon(playing?Icons.pause_rounded:Icons.play_arrow_rounded,color:pale,size:50),
            ),
           ),
          ),
          const SizedBox(height:12),
          Text(buffering?'جارٍ الاتصال بالبث…':(playing?'إيقاف البث':'تشغيل البث'),style:const TextStyle(color:pale,fontSize:21,fontWeight:FontWeight.bold)),
          const SizedBox(height:6),_ornamentDivider(),
          if(showError)...[
           const SizedBox(height:14),
           Container(
            padding:const EdgeInsets.all(12),
            decoration:BoxDecoration(color:Colors.red.withValues(alpha:.1),borderRadius:BorderRadius.circular(16),border:Border.all(color:Colors.redAccent.withValues(alpha:.55))),
            child:Column(children:[
             const Text('تعذر الاتصال بالبث المباشر. تأكد من اتصال الإنترنت وحاول مرة أخرى.',textAlign:TextAlign.center,style:TextStyle(color:Colors.white70,height:1.6)),
             const SizedBox(height:8),
             FilledButton.icon(onPressed:widget.onRetry,icon:const Icon(Icons.refresh_rounded),label:const Text('إعادة المحاولة')),
            ]),
           ),
          ],
          const SizedBox(height:10),
          Row(children:[
           _infoItem(Icons.radio_rounded,'بث مباشر\nمن المصدر'),
           Container(width:1,height:52,color:gold.withValues(alpha:.35)),
           _infoItem(Icons.headphones_rounded,'يعمل في\nالخلفية',onTap:()=>showBackgroundRadioGuide(context)),
           Container(width:1,height:52,color:gold.withValues(alpha:.35)),
           _infoItem(Icons.favorite_rounded,'صدقة جارية\nلكل من نشرها'),
          ]),
         ]),
        ))),
       ))),
       const SizedBox(height:14),
       const Text('«إِنَّ هَٰذَا الْقُرْآنَ يَهْدِي لِلَّتِي هِيَ أَقْوَمُ»',textAlign:TextAlign.center,style:TextStyle(color:pale,fontSize:19,fontWeight:FontWeight.w600,height:1.7)),
       const Text('سورة الإسراء - 9',style:TextStyle(color:gold,fontSize:12)),
       const SizedBox(height:12),
       // Bottom player bar (same spirit as design; no fake progress)
       Container(
        padding:const EdgeInsets.fromLTRB(12,9,12,9),
        decoration:BoxDecoration(
         gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF0A4A33),Color(0xFF04231A)]),
         borderRadius:BorderRadius.circular(24),
         border:Border.all(color:gold.withValues(alpha:.8),width:1.3),
         boxShadow:[BoxShadow(color:Colors.black.withValues(alpha:.4),blurRadius:16,offset:const Offset(0,5))],
        ),
        child:Row(children:[
         Container(decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:gold,width:1.4)),child:ClipOval(child:zadLogo(46))),
         const SizedBox(width:10),
         Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('إذاعة القرآن الكريم',maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:pale,fontSize:14.5,fontWeight:FontWeight.bold)),
          const SizedBox(height:2),
          Row(children:[
           Container(width:7,height:7,decoration:BoxDecoration(shape:BoxShape.circle,color:playing?Colors.redAccent:Colors.white38)),
           const SizedBox(width:5),
           Flexible(child:Text(playing?'من القاهرة - بث مباشر':(buffering?'جارٍ الاتصال…':'من القاهرة - جاهز للتشغيل'),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white60,fontSize:11))),
          ]),
         ])),
         Container(
          width:54,height:54,
          decoration:BoxDecoration(shape:BoxShape.circle,gradient:const RadialGradient(colors:[Color(0xFF0E6B47),Color(0xFF04301F)]),border:Border.all(color:gold,width:2),boxShadow:[BoxShadow(color:gold.withValues(alpha:.45),blurRadius:14)]),
          child:buffering
           ?const Padding(padding:EdgeInsets.all(15),child:CircularProgressIndicator(color:pale,strokeWidth:3))
           :IconButton(onPressed:widget.onToggle,tooltip:playing?'إيقاف':'تشغيل',icon:Icon(playing?Icons.pause_rounded:Icons.play_arrow_rounded,color:pale,size:28)),
         ),
         const SizedBox(width:8),
         Container(decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:gold.withValues(alpha:.7))),child:IconButton(onPressed:widget.onClosePlayer,tooltip:'إغلاق المشغّل',padding:EdgeInsets.zero,constraints:const BoxConstraints(minWidth:40,minHeight:40),icon:const Icon(Icons.close,color:pale,size:20))),
        ]),
       ),
      ])));

  },
 );
}

class MiniPlayer extends StatefulWidget{
 final AudioPlayer player;final String title;final String subtitle;final bool isRadio;final VoidCallback onClose;final Future<void> Function() onToggle;final VoidCallback? onExpand;
 const MiniPlayer({super.key,required this.player,required this.title,required this.subtitle,required this.isRadio,required this.onClose,required this.onToggle,this.onExpand});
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
 // Elderly-friendly 48dp touch targets in the LIBRARY player only;
 // the Cairo radio bar (isRadio) keeps its exact current size.
 Widget _seekButton(int seconds,IconData icon,bool enabled)=>IconButton(
  onPressed:enabled?()=>_seekBy(seconds):null,
  constraints:const BoxConstraints(minWidth:48,minHeight:48),
  padding:EdgeInsets.zero,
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
   final buffering=s.data?.processingState==ProcessingState.buffering||s.data?.processingState==ProcessingState.loading;
   if(playing&&!_eq.isAnimating)_eq.repeat(reverse:true);
   if(!playing&&_eq.isAnimating)_eq.stop();
   // Slim bar (Said: the old card was huge and covered home content):
   // one thin row, small logo, no waveform block.
   return Container(
    margin:const EdgeInsets.fromLTRB(10,4,10,6),
    padding:const EdgeInsets.fromLTRB(8,6,10,6),
    decoration:BoxDecoration(
     gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF0C5A3B),Color(0xFF04231A)]),
     borderRadius:BorderRadius.circular(20),
     border:Border.all(color:gold.withValues(alpha:.8),width:1.2),
     boxShadow:[BoxShadow(color:Colors.black.withValues(alpha:.4),blurRadius:12,offset:const Offset(0,4))],
    ),
    child:Material(color:Colors.transparent,child:InkWell(onTap:widget.onExpand,borderRadius:BorderRadius.circular(20),child:Column(mainAxisSize:MainAxisSize.min,children:[
     Row(children:[
      Container(decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:gold,width:1.3)),child:ClipOval(child:zadLogo(38))),
      const SizedBox(width:9),
      Expanded(child:InkWell(onTap:widget.onExpand,child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
       Text(widget.title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:pale,fontSize:13.5,fontWeight:FontWeight.bold,height:1.2)),
       const SizedBox(height:2),
       Row(children:[
        if(widget.isRadio)...[
         AnimatedBuilder(animation:_eq,builder:(c,_)=>Container(width:7,height:7,decoration:BoxDecoration(shape:BoxShape.circle,color:Colors.redAccent.withValues(alpha:playing?0.55+0.45*_eq.value:0.45)))),
         const SizedBox(width:4),
         const Text('مباشر الآن',style:TextStyle(color:Colors.redAccent,fontSize:10.5,fontWeight:FontWeight.bold)),
         const SizedBox(width:7),
        ],
        Flexible(child:Text(buffering?'جارٍ الاتصال بالبث…':(widget.isRadio?'إذاعة القرآن الكريم من القاهرة':widget.subtitle),maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:buffering?gold:Colors.white60,fontSize:10.5,fontWeight:buffering?FontWeight.w600:FontWeight.normal))),
       ]),
      ]))),
      if(!widget.isRadio)_seekButton(-15,Icons.replay,true),
      Container(
       width:widget.isRadio?44:48,height:widget.isRadio?44:48,
       decoration:BoxDecoration(shape:BoxShape.circle,gradient:const LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Color(0xFFF6E7BE),gold]),border:Border.all(color:pale,width:1.2),boxShadow:[BoxShadow(color:gold.withValues(alpha:.4),blurRadius:10)]),
       child:buffering
        ?const Padding(padding:EdgeInsets.all(12),child:CircularProgressIndicator(color:ink,strokeWidth:2.6))
        :IconButton(onPressed:widget.onToggle,tooltip:playing?'إيقاف مؤقت':'تشغيل',padding:EdgeInsets.zero,constraints:BoxConstraints(minWidth:widget.isRadio?44:48,minHeight:widget.isRadio?44:48),icon:Icon(playing?Icons.pause_rounded:Icons.play_arrow_rounded,color:ink,size:widget.isRadio?26:28)),
      ),
      if(!widget.isRadio)_seekButton(15,Icons.forward,true),
      const SizedBox(width:4),
      IconButton(onPressed:widget.onClose,tooltip:'إغلاق المشغّل',padding:EdgeInsets.zero,constraints:BoxConstraints(minWidth:widget.isRadio?32:48,minHeight:widget.isRadio?32:48),icon:Icon(Icons.close,color:pale,size:widget.isRadio?18:20)),
      if(!widget.isRadio)IconButton(onPressed:widget.onExpand,tooltip:'المشغل الكامل',padding:EdgeInsets.zero,constraints:const BoxConstraints(minWidth:40,minHeight:48),icon:const Icon(Icons.keyboard_arrow_up_rounded,color:gold,size:26)),
     ]),
     if(!widget.isRadio)
     StreamBuilder<Duration>(stream:widget.player.positionStream,builder:(c,posSnap){
      final pos=posSnap.data??Duration.zero;
      final dur=widget.player.duration;
      final seekable=dur!=null&&dur>Duration.zero;
      final value=seekable?(pos.inMilliseconds/dur.inMilliseconds).clamp(0.0,1.0):0.0;
      return Row(children:[
       Text(_fmt(pos),style:const TextStyle(color:pale,fontSize:9.5)),
       Expanded(child:SliderTheme(
        data:SliderTheme.of(context).copyWith(trackHeight:2.5,thumbShape:const RoundSliderThumbShape(enabledThumbRadius:5),overlayShape:const RoundSliderOverlayShape(overlayRadius:10),activeTrackColor:gold,inactiveTrackColor:gold.withValues(alpha:.25),thumbColor:gold),
        child:Slider(value:value,onChanged:seekable?(v)=>widget.player.seek(Duration(milliseconds:(v*dur.inMilliseconds).round())):null),
       )),
       Text(dur==null?'--:--':_fmt(dur),style:const TextStyle(color:pale,fontSize:9.5)),
      ]);
     }),
    ]))),
   );
  },
 );
}

// ---- Native helpers (Android): widget pin, contacts picker, calls, ringer,
// silent windows and Fajr-call alarms. Implemented in MainActivity.kt /
// ZadReceivers.kt committed under android/ (flutter create preserves them).
class ZadNative{
 static const _ch=MethodChannel('zad/settings');
 static Future<bool> requestPinWidget()async{try{return await _ch.invokeMethod<bool>('requestPinWidget')??false;}catch(_){return false;}}
 static Future<Map<String,String>?> pickContact()async{
  try{final r=await _ch.invokeMapMethod<String,dynamic>('pickContact');
   if(r==null)return null;
   return {'name':(r['name']??'').toString(),'number':(r['number']??'').toString()};}
  catch(_){return null;}
 }
 static Future<bool> callNumber(String number,int sim)async{
  try{return await _ch.invokeMethod<bool>('callNumber',{'number':number,'sim':sim})??false;}
  catch(_){return false;}
 }
 static Future<int> ringerMode()async{try{return await _ch.invokeMethod<int>('ringerMode')??2;}catch(_){return 2;}}
 static Future<void> setAlarmVolume(int level)async{try{await _ch.invokeMethod('setAlarmVolume',{'level':level});}catch(_){}}
 static Future<void> scheduleSilentWindows(List<Map<String,int>> windows)async{
  try{await _ch.invokeMethod('scheduleSilentWindows',{'windows':windows});}catch(_){}
 }
 static Future<void> scheduleFajrCalls(List<int> times)async{
  try{await _ch.invokeMethod('scheduleFajrCalls',{'times':times});}catch(_){}
 }
 static Future<void> restoreNativeAlarms()async{
  try{await _ch.invokeMethod('restoreNativeAlarms');}catch(_){}
 }
 static Future<bool> contentUriExists(String uri)async{
  try{return await _ch.invokeMethod<bool>('contentUriExists',{'uri':uri})??false;}
  catch(_){return false;}
 }
 static Future<void> openSettings(String which)async{
  try{await _ch.invokeMethod('openSettings',{'which':which});}catch(_){}
 }
 static Future<bool> canInstallPackages()async{
  try{return await _ch.invokeMethod<bool>('canInstallPackages')??true;}catch(_){return true;}
 }
 static Future<Map<String,bool>> permissionStatus()async{
  try{final r=await _ch.invokeMapMethod<String,dynamic>('permissionStatus');
   return (r??{}).map((k,v)=>MapEntry(k,v==true));}
  catch(_){return {};}
 }
 static Future<void> updateWidget(String nextName,String nextTime)async{
  try{await _ch.invokeMethod('updateWidget',{'name':nextName,'time':nextTime});}catch(_){}
 }
}

// Sequential Fajr calls from inside the app (user confirms each call if
// Android requires it; background auto-dial is best-effort via native alarm).
Future<void> zadRunFajrCalls(BuildContext context)async{
 final prefs=await SharedPreferences.getInstance();
 final list=prefs.getStringList('fajr_calls_list')??[];
 final sim=prefs.getInt('fajr_calls_sim')??1;
 if(list.isEmpty)return;
 for(final entry in list){
  final cut=entry.lastIndexOf('|');
  final name=cut>=0?entry.substring(0,cut):entry;
  final number=cut>=0?entry.substring(cut+1):'';
  if(number.isEmpty)continue;
  if(!context.mounted)return;
  final go=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
   backgroundColor:ink2,
   title:Text('قائمة الفجر — $name',style:const TextStyle(color:pale)),
   content:Text('الاتصال بـ $name ($number) على شريحة SIM $sim؟\nالمكالمات تتم واحدة تلو الأخرى بترتيب القائمة، وتُحسب على باقة هاتفك.',style:const TextStyle(color:Colors.white70,height:1.6)),
   actions:[
    TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('تخطي')),
    FilledButton.icon(onPressed:()=>Navigator.pop(ctx,true),icon:const Icon(Icons.call),label:const Text('اتصال')),
   ],
  ));
  if(go==true){
   final ok=await ZadNative.callNumber(number,sim);
   if(!ok)await launchUrl(Uri.parse('tel:$number'));
   await Future.delayed(const Duration(seconds:2));
  }
 }
}


// Full-screen player exactly as the approved final board (2027-01-01,
// panel 4): mihrab arches + lanterns, «زاد الآخرة», sadaqa line, big
// title, reciter pill, waveform + seek, skip/play/skip, bottom actions.
// Opens by tapping the mini player; the mini bar shape itself is unchanged.
class ZadFullPlayer extends StatefulWidget{
 final AudioPlayer player;final String title;final String subtitle;final Future<void> Function() onToggle;
 const ZadFullPlayer({super.key,required this.player,required this.title,required this.subtitle,required this.onToggle});
 @override State<ZadFullPlayer> createState()=>_ZadFullPlayerState();
}
class _ZadFullPlayerState extends State<ZadFullPlayer>{
 bool fav=false;
 @override void initState(){super.initState();_loadFav();}
 Future<void> _loadFav()async{
  final p=await SharedPreferences.getInstance();
  final list=p.getStringList('zad_favorites')??[];
  if(mounted)setState(()=>fav=list.contains(widget.title));
 }
 Future<void> _toggleFav()async{
  final p=await SharedPreferences.getInstance();
  final list=p.getStringList('zad_favorites')??[];
  fav?list.remove(widget.title):list.add(widget.title);
  await p.setStringList('zad_favorites',list);
  if(mounted)setState(()=>fav=!fav);
 }
 String _fmt(Duration d){String two(int n)=>n.toString().padLeft(2,'0');final h=d.inHours;return h>0?'$h:${two(d.inMinutes.remainder(60))}:${two(d.inSeconds.remainder(60))}':'${two(d.inMinutes.remainder(60))}:${two(d.inSeconds.remainder(60))}';}
 Future<void> _seekBy(int seconds)async{
  final dur=widget.player.duration;if(dur==null)return;
  var t=widget.player.position+Duration(seconds:seconds);
  if(t<Duration.zero)t=Duration.zero;if(t>dur)t=dur;
  await widget.player.seek(t);
 }
 // Board panel 4: big surah title, sheikh name in the dark marquee pill.
 // Titles arrive as «الشيخ — السورة — المصدر»; split them back apart.
 String get _bigTitle{
  final parts=widget.title.split(' — ');
  return parts.length>=2?parts.sublist(1).join(' — '):widget.title;
 }
 String get _pillText{
  final parts=widget.title.split(' — ');
  if(parts.length>=2)return parts.first;
  return widget.subtitle.isEmpty?'زاد الآخرة':widget.subtitle;
 }
 Widget _action(IconData icon,String label,VoidCallback? fn,{bool active=false})=>Expanded(child:Padding(
  padding:const EdgeInsets.symmetric(horizontal:4),
  child:Material(color:ink.withValues(alpha:.35),borderRadius:BorderRadius.circular(14),
   child:InkWell(onTap:fn,borderRadius:BorderRadius.circular(14),
    child:Container(padding:const EdgeInsets.symmetric(vertical:10),
     decoration:BoxDecoration(borderRadius:BorderRadius.circular(14),border:Border.all(color:active?gold:gold.withValues(alpha:.55))),
     child:Column(children:[Icon(icon,color:active?gold:pale,size:24),const SizedBox(height:4),
      Text(label,style:TextStyle(color:active?gold:pale,fontSize:11,fontWeight:FontWeight.bold))]))))));
 void _showPlaylist()async{
  final p=await SharedPreferences.getInstance();
  final favs=p.getStringList('zad_favorites')??[];
  if(!mounted)return;
  showModalBottomSheet<void>(context:context,backgroundColor:ink2,shape:const RoundedRectangleBorder(borderRadius:BorderRadius.vertical(top:Radius.circular(28))),builder:(ctx)=>Padding(
   padding:const EdgeInsets.fromLTRB(20,18,20,26),
   child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Text('قائمة التشغيل',style:TextStyle(color:pale,fontSize:18,fontWeight:FontWeight.bold)),
    const SizedBox(height:12),
    ListTile(leading:const Icon(Icons.play_circle_fill,color:gold),title:Text(widget.title,style:const TextStyle(color:Colors.white,fontSize:13)),subtitle:Text(widget.subtitle,style:const TextStyle(color:Colors.white54,fontSize:11))),
    if(favs.isNotEmpty)const Padding(padding:EdgeInsets.only(top:8,bottom:4),child:Text('المفضلة',style:TextStyle(color:gold,fontWeight:FontWeight.bold))),
    ...favs.map((f)=>ListTile(dense:true,leading:const Icon(Icons.favorite,color:gold,size:18),title:Text(f,style:const TextStyle(color:Colors.white70,fontSize:12)))),
   ])));
 }
 void _showInfo()=>showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
  backgroundColor:ink2,title:const Text('معلومات المقطع',style:TextStyle(color:pale)),
  content:Text('${widget.title}\n${widget.subtitle}',style:const TextStyle(color:Colors.white70,height:1.8)),
  actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('حسنًا'))]));
 @override Widget build(BuildContext context){
  return Scaffold(backgroundColor:ink,body:SafeArea(child:Container(
   margin:const EdgeInsets.all(10),
   decoration:BoxDecoration(borderRadius:BorderRadius.circular(26),
    gradient:const LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Color(0xFF0A4A33),ink]),
    border:Border.all(color:gold,width:1.4)),
   child:ClipRRect(borderRadius:BorderRadius.circular(25),child:Stack(children:[
    Positioned.fill(child:CustomPaint(painter:_PlayerOrnamentPainter())),
    ListView(padding:const EdgeInsets.fromLTRB(20,6,20,20),children:[
     Row(children:[
      IconButton(onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.arrow_forward,color:pale),tooltip:'رجوع'),
      const Spacer(),
     ]),
     const SizedBox(height:16),
     const Text('زاد الآخرة',textAlign:TextAlign.center,style:TextStyle(color:pale,fontSize:23,fontWeight:FontWeight.bold)),
     const Text('صدقة جارية عن الحاج عبد الحميد إبراهيم الغايش وعن كل المسلمين',textAlign:TextAlign.center,style:TextStyle(color:Colors.white60,fontSize:10.5,height:1.7)),
     const Padding(padding:EdgeInsets.symmetric(horizontal:70,vertical:6),child:Row(children:[
      Expanded(child:Divider(color:gold,thickness:.8)),
      Padding(padding:EdgeInsets.symmetric(horizontal:8),child:Icon(Icons.auto_awesome,color:gold,size:14)),
      Expanded(child:Divider(color:gold,thickness:.8)),
     ])),
     const SizedBox(height:8),
     Text(_bigTitle,textAlign:TextAlign.center,style:const TextStyle(color:Colors.white,fontSize:31,fontWeight:FontWeight.bold,height:1.35)),
     const SizedBox(height:12),
     Container(height:44,decoration:BoxDecoration(borderRadius:BorderRadius.circular(999),color:Colors.black.withValues(alpha:.55),border:Border.all(color:gold)),
      child:Row(children:[
       const Padding(padding:EdgeInsets.symmetric(horizontal:12),child:Text('»',style:TextStyle(color:pale,fontSize:20,fontWeight:FontWeight.bold))),
       Expanded(child:_MarqueeText(_pillText)),
       const Padding(padding:EdgeInsets.symmetric(horizontal:12),child:Text('«',style:TextStyle(color:pale,fontSize:20,fontWeight:FontWeight.bold))),
      ])),
     const SizedBox(height:16),
     StreamBuilder<Duration>(stream:widget.player.positionStream,builder:(c,snap){
      final pos=snap.data??Duration.zero;final dur=widget.player.duration??Duration.zero;
      final ratio=dur.inMilliseconds==0?0.0:(pos.inMilliseconds/dur.inMilliseconds).clamp(0.0,1.0);
      return Column(children:[
       Row(crossAxisAlignment:CrossAxisAlignment.center,children:[
        for(var i=0;i<40;i++)Expanded(child:Container(
         height:8+30*((i*37)%10)/10,margin:const EdgeInsets.symmetric(horizontal:1.2),
         decoration:BoxDecoration(color:(i/40)<=ratio?const Color(0xFFF0D79A):gold.withValues(alpha:.28),borderRadius:BorderRadius.circular(2)))),
       ]),
       SliderTheme(data:SliderTheme.of(context).copyWith(trackHeight:2,thumbShape:const RoundSliderThumbShape(enabledThumbRadius:7),overlayShape:const RoundSliderOverlayShape(overlayRadius:14)),
        child:Slider(value:ratio,onChanged:dur.inMilliseconds==0?null:(v)=>widget.player.seek(Duration(milliseconds:(v*dur.inMilliseconds).round())),
         activeColor:gold,inactiveColor:gold.withValues(alpha:.25))),
       Directionality(textDirection:TextDirection.ltr,child:Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
        Text(_fmt(pos),style:const TextStyle(color:Colors.white,fontSize:13,fontWeight:FontWeight.bold)),
        Text(_fmt(dur),style:const TextStyle(color:Colors.white,fontSize:13,fontWeight:FontWeight.bold)),
       ])),
      ]);
     }),
     const SizedBox(height:14),
     StreamBuilder<PlayerState>(stream:widget.player.playerStateStream,builder:(c,snap){
      final playing=snap.data?.playing??false;
      final buffering=snap.data?.processingState==ProcessingState.buffering||snap.data?.processingState==ProcessingState.loading;
      Widget skip(IconData icon,int seconds,String tip)=>Container(width:64,height:64,decoration:BoxDecoration(shape:BoxShape.circle,color:ink.withValues(alpha:.3),border:Border.all(color:gold,width:1.4)),
       child:IconButton(onPressed:()=>_seekBy(seconds),icon:Icon(icon,color:pale,size:32),tooltip:tip));
      return Row(mainAxisAlignment:MainAxisAlignment.center,children:[
       skip(Icons.skip_next_rounded,15,'تقديم 15 ثانية'),
       const SizedBox(width:20),
       SizedBox(width:112,height:112,child:Stack(alignment:Alignment.center,children:[
        const Positioned.fill(child:CustomPaint(painter:_TickRingPainter())),
        Container(width:98,height:98,decoration:BoxDecoration(shape:BoxShape.circle,color:ink2,border:Border.all(color:gold,width:2),
         boxShadow:[BoxShadow(color:gold.withValues(alpha:.35),blurRadius:22)]),
         child:buffering?const Padding(padding:EdgeInsets.all(30),child:CircularProgressIndicator(color:gold,strokeWidth:3))
          :IconButton(onPressed:widget.onToggle,icon:Icon(playing?Icons.pause_rounded:Icons.play_arrow_rounded,color:pale,size:54),tooltip:playing?'إيقاف مؤقت':'تشغيل')),
       ])),
       const SizedBox(width:20),
       skip(Icons.skip_previous_rounded,-15,'رجوع 15 ثانية'),
      ]);
     }),
     const SizedBox(height:18),
     StreamBuilder<LoopMode>(stream:widget.player.loopModeStream,builder:(c,snap){
      final loop=snap.data==LoopMode.one;
      return StreamBuilder<bool>(stream:widget.player.shuffleModeEnabledStream,builder:(c2,snap2){
       final shuffle=snap2.data??false;
       return Row(children:[
        _action(Icons.repeat_rounded,'تكرار',()=>widget.player.setLoopMode(loop?LoopMode.off:LoopMode.one),active:loop),
        _action(Icons.shuffle_rounded,'عشوائي',()=>widget.player.setShuffleModeEnabled(!shuffle),active:shuffle),
        _action(Icons.queue_music_rounded,'قائمة التشغيل',_showPlaylist),
        _action(fav?Icons.favorite:Icons.favorite_border,'المفضلة',_toggleFav,active:fav),
       ]);
      });
     }),
     const SizedBox(height:16),
     Center(child:Material(color:ink.withValues(alpha:.35),borderRadius:BorderRadius.circular(999),
      child:InkWell(onTap:_showInfo,borderRadius:BorderRadius.circular(999),
       child:Container(padding:const EdgeInsets.symmetric(horizontal:34,vertical:10),
        decoration:BoxDecoration(borderRadius:BorderRadius.circular(999),border:Border.all(color:gold.withValues(alpha:.7))),
        child:const Row(mainAxisSize:MainAxisSize.min,children:[
         Text('معلومات المقطع',style:TextStyle(color:pale,fontSize:13,fontWeight:FontWeight.bold)),
         SizedBox(width:8),
         Icon(Icons.info_outline_rounded,color:pale,size:18),
        ]))))),
    ]),
   ])),
  )));
 }
}

// Scrolling sheikh name inside the dark pill, as on the approved board.
class _MarqueeText extends StatefulWidget{
 final String text;
 const _MarqueeText(this.text);
 @override State<_MarqueeText> createState()=>_MarqueeTextState();
}
class _MarqueeTextState extends State<_MarqueeText> with SingleTickerProviderStateMixin{
 late final AnimationController _ctl;
 @override void initState(){super.initState();_ctl=AnimationController(vsync:this,duration:const Duration(seconds:9))..repeat();}
 @override void dispose(){_ctl.dispose();super.dispose();}
 @override Widget build(BuildContext context){
  const style=TextStyle(color:pale,fontSize:15,fontWeight:FontWeight.bold);
  return LayoutBuilder(builder:(c,box){
   final painter=TextPainter(text:TextSpan(text:widget.text,style:style),textDirection:TextDirection.rtl,maxLines:1)..layout();
   if(painter.width<=box.maxWidth)return Center(child:Text(widget.text,style:style,maxLines:1,overflow:TextOverflow.ellipsis));
   final travel=painter.width-box.maxWidth+24;
   return ClipRect(child:AnimatedBuilder(animation:_ctl,builder:(c2,_)=>Transform.translate(
    offset:Offset(travel*(1-2*(_ctl.value<.5?_ctl.value*2:(1-_ctl.value)*2)),0),
    child:Center(child:Text(widget.text,style:style,maxLines:1,softWrap:false)))));
  });
 }
}

// Concentric mihrab arches, hanging lanterns and faint eight-point stars,
// drawn in code to match panel 4 of the approved final board.
class _PlayerOrnamentPainter extends CustomPainter{
 const _PlayerOrnamentPainter();
 @override void paint(Canvas canvas,Size size){
  final goldPaint=Paint()..color=gold.withValues(alpha:.75)..style=PaintingStyle.stroke..strokeWidth=1.3;
  // Inner frame.
  canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(7,7,size.width-14,size.height-14),const Radius.circular(20)),Paint()..color=gold.withValues(alpha:.45)..style=PaintingStyle.stroke..strokeWidth=1);
  // Faint stars.
  final starPaint=Paint()..color=gold.withValues(alpha:.14)..style=PaintingStyle.stroke..strokeWidth=1;
  for(var i=0;i<26;i++){
   final x=(i*97%100)/100*size.width,y=(i*61%100)/100*size.height,r=7.0+(i%3)*3;
   final path=Path();
   for(var k=0;k<16;k++){
    final a=k*3.14159265/8,rr=k.isEven?r:r*.45;
    final px=x+rr*math.cos(a),py=y+rr*math.sin(a);
    k==0?path.moveTo(px,py):path.lineTo(px,py);
   }
   canvas.drawPath(path..close(),starPaint);
  }
  // Concentric pointed arches over the title.
  final cx=size.width/2;
  for(var i=0;i<4;i++){
   final w=size.width*.36-i*13,top=34.0+i*11,bottom=205.0-i*4;
   final path=Path()
    ..moveTo(cx-w,bottom)
    ..lineTo(cx-w,top+70)
    ..quadraticBezierTo(cx-w,top+18,cx,top)
    ..quadraticBezierTo(cx+w,top+18,cx+w,top+70)
    ..lineTo(cx+w,bottom);
   canvas.drawPath(path,goldPaint..color=gold.withValues(alpha:.65-i*.1));
   // Drop finial at each arch foot.
   for(final sx in [cx-w,cx+w]){
    canvas.drawCircle(Offset(sx,bottom+7),3.2,Paint()..color=gold.withValues(alpha:.8));
   }
  }
  // Eight-point star medallion at the arch crown.
  final medallion=Path();
  for(var k=0;k<16;k++){
   final a=k*3.14159265/8-3.14159265/2,rr=k.isEven?17.0:8.0;
   final px=cx+rr*math.cos(a),py=52+rr*math.sin(a);
   k==0?medallion.moveTo(px,py):medallion.lineTo(px,py);
  }
  canvas.drawPath(medallion..close(),Paint()..color=gold..style=PaintingStyle.stroke..strokeWidth=2);
  // Hanging lanterns on chains, both sides.
  for(final lx in [26.0,size.width-26]){
   final chain=Paint()..color=gold.withValues(alpha:.7)..strokeWidth=1.2;
   for(var y=8.0;y<104;y+=9)canvas.drawCircle(Offset(lx,y),1.8,chain..style=PaintingStyle.stroke);
   final body=Path()
    ..moveTo(lx,104)..lineTo(lx+19,128)..lineTo(lx+13,168)..lineTo(lx,182)
    ..lineTo(lx-13,168)..lineTo(lx-19,128)..close();
   canvas.drawPath(body,Paint()..color=gold.withValues(alpha:.16));
   canvas.drawPath(body,Paint()..color=gold..style=PaintingStyle.stroke..strokeWidth=1.6);
   canvas.drawLine(Offset(lx-19,128),Offset(lx+19,128),goldPaint);
   canvas.drawLine(Offset(lx-13,168),Offset(lx+13,168),goldPaint);
   canvas.drawOval(Rect.fromCenter(center:Offset(lx,148),width:15,height:26),Paint()..color=const Color(0xFFF0D79A).withValues(alpha:.9));
   canvas.drawCircle(Offset(lx,196),3,Paint()..color=gold);
  }
 }
 @override bool shouldRepaint(_PlayerOrnamentPainter old)=>false;
}

// Tick ring around the big play button, as on the approved board.
class _TickRingPainter extends CustomPainter{
 const _TickRingPainter();
 @override void paint(Canvas canvas,Size size){
  final c=Offset(size.width/2,size.height/2);
  final paint=Paint()..color=gold.withValues(alpha:.85)..strokeWidth=1.6;
  for(var i=0;i<60;i++){
   final a=i*3.14159265/30;
   final r1=size.width/2-7,r2=size.width/2-(i%5==0?1:4);
   canvas.drawLine(c+Offset(r1*math.cos(a),r1*math.sin(a)),c+Offset(r2*math.cos(a),r2*math.sin(a)),paint);
  }
 }
 @override bool shouldRepaint(_TickRingPainter old)=>false;
}

class ZadSettingsScreen extends StatefulWidget{
 final VoidCallback onUpdate;
 final VoidCallback onShare;
 final VoidCallback onAbout;
 const ZadSettingsScreen({super.key,required this.onUpdate,required this.onShare,required this.onAbout});
 @override State<ZadSettingsScreen> createState()=>_ZadSettingsScreenState();
}
class _ZadSettingsScreenState extends State<ZadSettingsScreen>{
 bool loading=true;
 String calcMethod='auto';bool use24=true;String language='ar';bool startupVerse=true;
 Map<String,int> offsets={};
 String status='';
 @override void initState(){super.initState();_load();}
 Future<void> _load()async{
  final prefs=await SharedPreferences.getInstance();
  await PrayerTimeService.loadSettings();
  if(!mounted)return;
  setState((){
   calcMethod=PrayerTimeService.calculationMethod;
   use24=PrayerTimeService.use24Hour;
   language=PrayerTimeService.language;
   offsets=Map.of(PrayerTimeService.minuteOffsets);
   startupVerse=prefs.getBool('startup_verse_enabled')??true;
   loading=false;
  });
 }
 Future<void> _reschedule()async{
  await PrayerTimeService.clearCache();
  await PrayerTimeService.loadSettings();
  try{
   if(await PrayerAlerts.isEnabled()){
    final times=await PrayerTimeService.loadToday();
    await PrayerAlerts.schedule(times);
   }
  }catch(e){debugPrint('Settings reschedule failed: $e');}
 }
 void _msg(String m){if(mounted){setState(()=>status=m);ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(m)));}}
 Widget _tile(IconData icon,String title,String sub,VoidCallback onTap)=>Padding(
  padding:const EdgeInsets.only(bottom:10),
  child:Material(color:paper,borderRadius:BorderRadius.circular(28),child:InkWell(
   onTap:onTap,borderRadius:BorderRadius.circular(28),
   child:Container(padding:const EdgeInsets.symmetric(horizontal:18,vertical:15),
    decoration:BoxDecoration(borderRadius:BorderRadius.circular(28),border:Border.all(color:gold.withValues(alpha:.55))),
    child:Row(children:[
     Icon(icon,color:ink3,size:24),const SizedBox(width:12),
     Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(title,style:const TextStyle(color:ink,fontWeight:FontWeight.bold,fontSize:15)),
      if(sub.isNotEmpty)Text(sub,style:const TextStyle(color:Colors.black54,fontSize:11)),
     ])),
     const Icon(Icons.chevron_left,color:ink3),
    ])),
  )),
 );
 Future<String?> _pick(String title,Map<String,String> options,String current)async{
  return showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
   backgroundColor:ink2,title:Text(title,style:const TextStyle(color:pale)),
   content:SizedBox(width:double.maxFinite,child:ListView(shrinkWrap:true,children:options.entries.map((e)=>RadioListTile<String>(
    value:e.key,groupValue:current,activeColor:gold,
    title:Text(e.value,style:const TextStyle(color:pale)),
    onChanged:(v)=>Navigator.pop(ctx,v),
   )).toList())),
  ));
 }
 Future<void> _calcMethod()async{
  final v=await _pick('طريقة الحساب',const{
   'auto':'تلقائي حسب الموقع','qatar':'قطر','egyptian':'الهيئة المصرية العامة للمساحة',
   'ummAlQura':'أم القرى — مكة المكرمة','muslimWorldLeague':'رابطة العالم الإسلامي',
   'karachi':'جامعة العلوم الإسلامية — كراتشي','northAmerica':'أمريكا الشمالية ISNA',
   'dubai':'دبي','kuwait':'الكويت','turkiye':'تركيا — ديانت','gulfRegion':'منطقة الخليج',
  },calcMethod);
  if(v==null)return;
  final prefs=await SharedPreferences.getInstance();
  await prefs.setString('calc_method',v);
  setState(()=>calcMethod=v);
  await _reschedule();_msg('تم حفظ طريقة الحساب وتحديث المواقيت والتنبيهات.');
 }
 Future<void> _offsets()async{
  const keys=['Fajr','Sunrise','Dhuhr','Asr','Maghrib','Isha'];
  const names=['الفجر','الشروق','الظهر','العصر','المغرب','العشاء'];
  final local=Map<String,int>.of(offsets);
  final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setS)=>AlertDialog(
   backgroundColor:ink2,title:const Text('تعديل أوقات الصلاة (دقائق)',style:TextStyle(color:pale)),
   content:SizedBox(width:double.maxFinite,child:ListView(shrinkWrap:true,children:[
    for(var i=0;i<keys.length;i++)Row(children:[
     Expanded(child:Text(names[i],style:const TextStyle(color:pale))),
     IconButton(onPressed:()=>setS(()=>local[keys[i]]=((local[keys[i]]??0)-1).clamp(-30,30)),icon:const Icon(Icons.remove_circle_outline,color:gold)),
     SizedBox(width:44,child:Text('${local[keys[i]]??0}',textAlign:TextAlign.center,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.bold))),
     IconButton(onPressed:()=>setS(()=>local[keys[i]]=((local[keys[i]]??0)+1).clamp(-30,30)),icon:const Icon(Icons.add_circle_outline,color:gold)),
    ]),
    const Text('القيمة الموجبة تؤخر الوقت، والسالبة تقدّمه.',style:TextStyle(color:Colors.white54,fontSize:11)),
   ])),
   actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('إلغاء')),
    FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('حفظ'))],
  )));
  if(ok!=true)return;
  final prefs=await SharedPreferences.getInstance();
  for(final k in keys)await prefs.setInt('offset_$k',local[k]??0);
  setState(()=>offsets=local);
  await _reschedule();_msg('تم حفظ تعديلات الدقائق وتحديث المواقيت والتنبيهات.');
 }
 Future<void> _location()async{
  final v=await _pick('الموقع',const{
   'gps':'تحديد موقعي الحالي (GPS)','doha':'الدوحة — قطر','cairo':'القاهرة — مصر','makkah':'مكة المكرمة',
  },'gps');
  if(v==null)return;
  if(v=='gps'){
   await PrayerTimeService.refreshForCurrentLocation();
  }else{
   final coords={'doha':(25.2919,51.4244,'الدوحة — قطر'),'cairo':(30.0444,31.2357,'القاهرة — مصر'),'makkah':(21.4225,39.8262,'مكة المكرمة')}[v]!;
   final prefs=await SharedPreferences.getInstance();
   await prefs.setDouble('prayer_latitude',coords.$1);
   await prefs.setDouble('prayer_longitude',coords.$2);
   await prefs.setString('prayer_location_label',coords.$3);
   await prefs.setBool('prayer_device_location',false);
   PrayerTimeService.latitude=coords.$1;PrayerTimeService.longitude=coords.$2;
   PrayerTimeService.locationLabel=coords.$3;PrayerTimeService.usingDeviceLocation=false;
   await PrayerTimeService.clearCache();
  }
  await _reschedule();
  if(mounted)setState((){});
  _msg('الموقع الحالي: ${PrayerTimeService.locationLabel}');
 }

 Future<void> _sounds()async{
  await Navigator.push(context,MaterialPageRoute(builder:(_)=>const ZadSoundsScreen()));
  await _reschedule();
 }
 Future<void> _fajr()async{
  await Navigator.push(context,MaterialPageRoute(builder:(_)=>const ZadFajrListScreen()));
  await _reschedule();
 }
 Future<void> _widget()async{
  // Save current next-prayer data for the home-screen widget, then ask
  // Android to pin it (launcher shows its own confirmation).
  try{
   final times=await PrayerTimeService.loadToday();
   const keys=['Fajr','Dhuhr','Asr','Maghrib','Isha'];
   const names=['الفجر','الظهر','العصر','المغرب','العشاء'];
   final now=DateTime.now();String nextName='الفجر';String nextTime=times['Fajr'].toString();
   for(var i=0;i<keys.length;i++){
    final p=times[keys[i]].toString().split(':');
    final dt=DateTime(now.year,now.month,now.day,int.parse(p[0]),int.parse(p[1]));
    if(dt.isAfter(now)){nextName=names[i];nextTime=times[keys[i]].toString();break;}
   }
   final prefs=await SharedPreferences.getInstance();
   await prefs.setString('widget_times',[for(final k in const ['Fajr','Sunrise','Dhuhr','Asr','Maghrib','Isha'])PrayerTimeService.displayTime(times[k].toString())].join(' • '));
   await ZadNative.updateWidget(nextName,PrayerTimeService.displayTime(nextTime));
  }catch(_){}
  final ok=await ZadNative.requestPinWidget();
  _msg(ok?'اختر مكان الويدجت على الشاشة الرئيسية.':'إذا لم تظهر نافذة الإضافة، اضغط مطولًا على الشاشة الرئيسية ← الويدجت ← زاد الآخرة.');
 }
 @override Widget build(BuildContext context){
  if(loading)return const Scaffold(backgroundColor:ink,body:Center(child:CircularProgressIndicator(color:gold)));
  return Scaffold(
   backgroundColor:ink,
   appBar:AppBar(backgroundColor:ink,title:const Text('الإعدادات',style:TextStyle(color:pale,fontWeight:FontWeight.bold))),
   body:ListView(padding:const EdgeInsets.fromLTRB(18,14,18,30),children:[
    Center(child:zadLogo(64)),const SizedBox(height:8),
    const Center(child:Text('زاد الآخرة',style:TextStyle(color:pale,fontSize:20,fontWeight:FontWeight.bold))),
    const SizedBox(height:18),
    const Padding(padding:EdgeInsets.only(bottom:10),child:Text('الصلاة والتنبيهات',style:TextStyle(color:gold,fontWeight:FontWeight.bold,fontSize:14))),
    _tile(Icons.calculate_outlined,'طريقة الحساب',calcMethod=='auto'?'تلقائي حسب الموقع':calcMethod,_calcMethod),
    _tile(Icons.more_time_outlined,'تعديل أوقات الصلاة (دقائق)','تقديم أو تأخير كل صلاة',_offsets),
    _tile(Icons.location_on_outlined,'الموقع',PrayerTimeService.locationLabel,_location),
    _tile(Icons.volume_up_outlined,'الأصوات والتنبيهات','الأذان والتذكيرات والصامت والضحى والثلث الأخير',_sounds),
    _tile(Icons.schedule_outlined,'صيغة الوقت',use24?'24 ساعة':'12 ساعة',()async{
     final v=await _pick('صيغة الوقت',const{'24':'24 ساعة','12':'12 ساعة (ص/م)'},use24?'24':'12');
     if(v==null)return;
     final prefs=await SharedPreferences.getInstance();
     await prefs.setBool('time_24h',v=='24');
     PrayerTimeService.use24Hour=v=='24';setState(()=>use24=v=='24');
     _msg('تم حفظ صيغة الوقت.');
    }),
    _tile(Icons.wb_twilight_outlined,'قائمة الفجر','الاتصال بمن تحب إيقاظهم لصلاة الفجر',_fajr),
    const Padding(padding:EdgeInsets.only(top:8,bottom:10),child:Text('التطبيق',style:TextStyle(color:gold,fontWeight:FontWeight.bold,fontSize:14))),
    _tile(Icons.widgets_outlined,'إضافة ويدجت','الصلاة القادمة على الشاشة الرئيسية',_widget),
    _tile(Icons.system_update_alt_rounded,'التحقق من التحديث','تنزيل أحدث إصدار داخل التطبيق',widget.onUpdate),
    _tile(Icons.share_rounded,'نشر التطبيق ومشاركته','شارك رابط التحميل صدقة جارية',widget.onShare),
    Padding(padding:const EdgeInsets.only(bottom:10),child:Material(color:paper,borderRadius:BorderRadius.circular(28),
     child:SwitchListTile(
      secondary:const Icon(Icons.play_circle_outline,color:ink3),
      title:const Text('آية بدء التشغيل',style:TextStyle(color:ink,fontWeight:FontWeight.bold,fontSize:15)),
      subtitle:const Text('آية الصلاة على النبي ﷺ بصوت سعد الغامدي عند فتح التطبيق',style:TextStyle(color:Colors.black54,fontSize:11)),
      value:startupVerse,activeThumbColor:ink3,
      onChanged:(v)async{setState(()=>startupVerse=v);final prefs=await SharedPreferences.getInstance();await prefs.setBool('startup_verse_enabled',v);},
     ))),
    _tile(Icons.battery_saver_rounded,'تشغيل البث في الخلفية','منع فصل البث عند تصغير التطبيق',()=>showBackgroundRadioGuide(context)),
    _tile(Icons.volunteer_activism_outlined,'شارك الصدقة','بطاقة صدقة جارية تُرسم على هاتفك وتشاركها إن أحببت',()=>showShareSadaqaSheet(context,logoBytes:zadLogoBytes,fixedLink:zadFixedUpdateUrl)),
    _tile(Icons.info_outline_rounded,'حول التطبيق','الإصدار والصدقة الجارية',widget.onAbout),
    if(status.isNotEmpty)Padding(padding:const EdgeInsets.all(8),child:Text(status,textAlign:TextAlign.center,style:const TextStyle(color:pale,fontSize:12))),
   ]),
  );
 }
}

class ZadSoundsScreen extends StatefulWidget{
 const ZadSoundsScreen({super.key});
 @override State<ZadSoundsScreen> createState()=>_ZadSoundsScreenState();
}
class _ZadSoundsScreenState extends State<ZadSoundsScreen>{
 bool loading=true;
 int preMinutes=10;bool adhanEnabled=true;int adhanStop=0;bool iqamaEnabled=true;int iqamaMinutes=15;
 bool silentEnabled=false;int silentMinutes=30;int endMinutes=0;bool duha=false;bool lastThird=false;
 bool volumeEnabled=false;double volume=10;bool respectSilent=true;
 String muezzin='abdulbasit';
 @override void initState(){super.initState();_load();}
 Future<void> _load()async{
  final p=await SharedPreferences.getInstance();
  if(!mounted)return;
  setState((){
   preMinutes=p.getInt(PrayerAlerts.preAlertKey)??10;
   adhanEnabled=p.getBool('alert_adhan_enabled')??true;
   adhanStop=p.getInt('alert_adhan_stop_minutes')??0;
   iqamaEnabled=p.getBool('alert_iqama_enabled')??true;
   iqamaMinutes=p.getInt(PrayerAlerts.iqamaDelayKey)??15;
   silentEnabled=p.getBool('alert_silent_prayer_enabled')??false;
   silentMinutes=p.getInt('alert_silent_minutes')??30;
   endMinutes=p.getInt('alert_end_minutes')??0;
   duha=p.getBool('alert_duha_enabled')??false;
   lastThird=p.getBool('alert_last_third_enabled')??false;
   volumeEnabled=p.getBool('alert_general_volume_enabled')??false;
   volume=(p.getInt('alert_general_volume')??10).toDouble();
   respectSilent=p.getBool('alert_respect_silent')??true;
   muezzin=p.getString(PrayerAlerts.selectedMuezzinKey)??'abdulbasit';if(!PrayerAlerts.muezzinOptions.containsKey(muezzin))muezzin='abdulbasit';
   loading=false;
  });
 }
 Future<void> _save()async{
  final p=await SharedPreferences.getInstance();
  await p.setInt(PrayerAlerts.preAlertKey,preMinutes);
  await p.setBool('alert_adhan_enabled',adhanEnabled);
  await p.setInt('alert_adhan_stop_minutes',adhanStop);
  await p.setBool('alert_iqama_enabled',iqamaEnabled);
  await p.setInt(PrayerAlerts.iqamaDelayKey,iqamaMinutes);
  await p.setBool('alert_silent_prayer_enabled',silentEnabled);
  await p.setInt('alert_silent_minutes',silentMinutes);
  await p.setInt('alert_end_minutes',endMinutes);
  await p.setBool('alert_duha_enabled',duha);
  await p.setBool('alert_last_third_enabled',lastThird);
  await p.setBool('alert_general_volume_enabled',volumeEnabled);
  await p.setInt('alert_general_volume',volume.round());
  await p.setBool('alert_respect_silent',respectSilent);
  await p.setString(PrayerAlerts.selectedMuezzinKey,muezzin);
  if(volumeEnabled)await ZadNative.setAlarmVolume(volume.round());
  try{
   if(await PrayerAlerts.isEnabled()){
    final times=await PrayerTimeService.loadToday();
    final n=await PrayerAlerts.schedule(times);
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تم الحفظ وتحديث $n تنبيهًا.')));
   }else if(mounted){
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم الحفظ. فعّل الأذان والتنبيهات من صفحة الصلاة لتشغيلها.')));
   }
  }catch(e){
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تم الحفظ، وتعذر إعادة الجدولة: $e')));
  }
 }
 Widget _card(List<Widget> children)=>Container(
  margin:const EdgeInsets.only(bottom:12),padding:const EdgeInsets.symmetric(horizontal:6,vertical:6),
  decoration:BoxDecoration(color:paper,borderRadius:BorderRadius.circular(22),border:Border.all(color:gold.withValues(alpha:.5))),
  child:Column(children:children));
 Widget _switch(String title,String sub,bool value,ValueChanged<bool> onChanged)=>SwitchListTile(
  title:Text(title,style:const TextStyle(color:ink,fontWeight:FontWeight.bold,fontSize:14)),
  subtitle:sub.isEmpty?null:Text(sub,style:const TextStyle(color:Colors.black54,fontSize:11)),
  value:value,activeThumbColor:ink3,onChanged:onChanged);
 Widget _drop(String title,int value,List<int> options,String Function(int) label,ValueChanged<int> onChanged)=>ListTile(
  title:Text(title,style:const TextStyle(color:ink,fontWeight:FontWeight.bold,fontSize:14)),
  trailing:DropdownButton<int>(value:value,items:options.map((v)=>DropdownMenuItem(value:v,child:Text(label(v)))).toList(),
   onChanged:(v){if(v!=null)onChanged(v);}));
 @override Widget build(BuildContext context){
  if(loading)return const Scaffold(backgroundColor:ink,body:Center(child:CircularProgressIndicator(color:gold)));
  return Scaffold(
   backgroundColor:ink,
   appBar:AppBar(backgroundColor:ink,title:const Text('الأصوات والتنبيهات',style:TextStyle(color:pale,fontWeight:FontWeight.bold))),
   body:ListView(padding:const EdgeInsets.fromLTRB(16,12,16,30),children:[
    _card([
     _drop('التنبيه قبل الصلاة',preMinutes,const[0,5,10,15,20],(v)=>v==0?'إيقاف':'قبلها بـ $v دقائق',(v)=>setState(()=>preMinutes=v)),
     const Padding(padding:EdgeInsets.symmetric(horizontal:16),child:Text('صوت يقول «اقترب موعد الصلاة».',style:TextStyle(color:Colors.black54,fontSize:11))),
     ListTile(title:const Text('صوت الأذان',style:TextStyle(color:ink,fontWeight:FontWeight.bold,fontSize:14)),
      subtitle:Text(PrayerAlerts.muezzinOptions[muezzin]?['name']??'',style:const TextStyle(color:Colors.black54,fontSize:11)),
      trailing:const Icon(Icons.chevron_left,color:ink3),
      onTap:()async{
       final v=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
        backgroundColor:ink2,title:const Text('اختر المؤذن',style:TextStyle(color:pale)),
        content:SizedBox(width:double.maxFinite,child:ListView(shrinkWrap:true,
         children:PrayerAlerts.muezzinOptions.entries.map((e)=>RadioListTile<String>(
          value:e.key,groupValue:muezzin,activeColor:gold,
          title:Text(e.value['name']!,style:const TextStyle(color:pale)),
          onChanged:(x)=>Navigator.pop(ctx,x))).toList()))));
       if(v!=null)setState(()=>muezzin=v);
      }),
     _switch('تفعيل صوت الأذان','',adhanEnabled,(v)=>setState(()=>adhanEnabled=v)),
     _drop('إيقاف الأذان',adhanStop,const[0,1,2,3,5],(v)=>v==0?'حتى ينتهي':'بعد $v دقيقة',(v)=>setState(()=>adhanStop=v)),
     _switch('الإقامة','تذكير بعد الأذان',iqamaEnabled,(v)=>setState(()=>iqamaEnabled=v)),
     _drop('موعد الإقامة',iqamaMinutes,const[0,5,10,15,20,30],(v)=>v==0?'بدون':'بعد $v دقيقة',(v)=>setState(()=>iqamaMinutes=v)),
    ]),
    _card([
     _switch('صامت وقت الصلاة','كتم رنين الهاتف مؤقتًا عند دخول الوقت ثم إعادته',silentEnabled,(v)=>setState(()=>silentEnabled=v)),
     _drop('مدة الصامت',silentMinutes,const[15,30,45,60],(v)=>'$v دقيقة',(v)=>setState(()=>silentMinutes=v)),
     _drop('اقترب انتهاء وقت الصلاة',endMinutes,const[0,10,15,20,30],(v)=>v==0?'إيقاف':'قبل الانتهاء بـ $v دقيقة',(v)=>setState(()=>endMinutes=v)),
     _switch('تذكير بصلاة الضحى','بعد الشروق بعشرين دقيقة',duha,(v)=>setState(()=>duha=v)),
     _switch('تذكير بالثلث الأخير من الليل','عند بدء الثلث الأخير',lastThird,(v)=>setState(()=>lastThird=v)),
    ]),
    _card([
     _switch('مستوى الصوت العام','يرفع مستوى صوت المنبّه/الأذان أو يخفضه',volumeEnabled,(v)=>setState(()=>volumeEnabled=v)),
     Row(children:[
      IconButton(onPressed:volumeEnabled?()=>setState(()=>volume=(volume-1).clamp(0,10)):null,icon:const Icon(Icons.remove_circle,color:ink3)),
      Expanded(child:Slider(value:volume,min:0,max:10,divisions:10,activeColor:gold,
       onChanged:volumeEnabled?(v)=>setState(()=>volume=v):null)),
      IconButton(onPressed:volumeEnabled?()=>setState(()=>volume=(volume+1).clamp(0,10)):null,icon:const Icon(Icons.add_circle,color:ink3)),
      SizedBox(width:30,child:Text('${volume.round()}',style:const TextStyle(color:ink,fontWeight:FontWeight.bold))),
     ]),
     _switch('احترام وضع الصامت','الأذان يرن حتى لو الهاتف صامتًا، والتذكير قبل الصلاة والإقامة يحترمان وضع الصامت',respectSilent,(v)=>setState(()=>respectSilent=v)),
    ]),
    FilledButton.icon(onPressed:_save,icon:const Icon(Icons.save_outlined),label:const Text('حفظ'),
     style:FilledButton.styleFrom(backgroundColor:ink3,foregroundColor:pale,padding:const EdgeInsets.symmetric(vertical:15))),
   ]),
  );
 }
}

class ZadFajrListScreen extends StatefulWidget{
 const ZadFajrListScreen({super.key});
 @override State<ZadFajrListScreen> createState()=>_ZadFajrListScreenState();
}
class _ZadFajrListScreenState extends State<ZadFajrListScreen>{
 bool loading=true;bool enabled=false;int offset=0;int sim=1;
 List<Map<String,String>> people=[];
 @override void initState(){super.initState();_load();}
 Future<void> _load()async{
  final p=await SharedPreferences.getInstance();
  if(!mounted)return;
  setState((){
   enabled=p.getBool('fajr_calls_enabled')??false;
   offset=p.getInt('fajr_calls_offset_minutes')??0;
   sim=p.getInt('fajr_calls_sim')??1;
   people=(p.getStringList('fajr_calls_list')??[]).map((e){
    final cut=e.lastIndexOf('|');
    return {'name':cut>=0?e.substring(0,cut):e,'number':cut>=0?e.substring(cut+1):''};
   }).toList();
   loading=false;
  });
 }
 Future<void> _save()async{
  final p=await SharedPreferences.getInstance();
  await p.setBool('fajr_calls_enabled',enabled);
  await p.setInt('fajr_calls_offset_minutes',offset);
  await p.setInt('fajr_calls_sim',sim);
  await p.setStringList('fajr_calls_list',people.map((e)=>"${(e['name']??'').replaceAll('|',' ')}|${e['number']}").toList());
  try{
   if(await PrayerAlerts.isEnabled()){
    final times=await PrayerTimeService.loadToday();
    await PrayerAlerts.schedule(times);
   }
  }catch(e){debugPrint('Fajr list reschedule failed: $e');}
  if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم حفظ قائمة الفجر.')));
 }
 Future<void> _addManual()async{
  final nameC=TextEditingController();final numC=TextEditingController();
  final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
   backgroundColor:ink2,title:const Text('إضافة رقم',style:TextStyle(color:pale)),
   content:Column(mainAxisSize:MainAxisSize.min,children:[
    TextField(controller:nameC,decoration:const InputDecoration(labelText:'الاسم')),
    TextField(controller:numC,keyboardType:TextInputType.phone,decoration:const InputDecoration(labelText:'رقم الهاتف')),
   ]),
   actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('إلغاء')),
    FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('إضافة'))],
  ));
  final name=nameC.text.trim(),number=numC.text.trim();
  nameC.dispose();numC.dispose();
  if(ok==true&&number.isNotEmpty){
   setState(()=>people.add({'name':name.isEmpty?'بدون اسم':name,'number':number}));
   await _save();
  }
 }
 @override Widget build(BuildContext context){
  if(loading)return const Scaffold(backgroundColor:ink,body:Center(child:CircularProgressIndicator(color:gold)));
  return Scaffold(
   backgroundColor:ink,
   appBar:AppBar(backgroundColor:ink,title:const Text('قائمة الفجر',style:TextStyle(color:pale,fontWeight:FontWeight.bold))),
   body:ListView(padding:const EdgeInsets.fromLTRB(18,14,18,30),children:[
    const Text('أضف من تحب أن توقظه لصلاة الفجر. حدّد قبل أذان الفجر بكم دقيقة تبدأ المكالمات، وسيتصل الهاتف بالجميع واحدًا بعد الآخر بترتيب القائمة. تقبّل الله منكم وجعله في ميزان حسناتكم.',
     style:TextStyle(color:pale,height:1.8,fontSize:14)),
    const SizedBox(height:14),
    Container(decoration:BoxDecoration(color:paper,borderRadius:BorderRadius.circular(22),border:Border.all(color:gold.withValues(alpha:.5))),
     child:Column(children:[
      SwitchListTile(title:const Text('الاتصال بالقائمة عند الفجر',style:TextStyle(color:ink,fontWeight:FontWeight.bold)),
       value:enabled,activeThumbColor:ink3,
       onChanged:(v)async{setState(()=>enabled=v);await _save();}),
      ListTile(title:const Text('الاتصال بالجميع قبل أذان الفجر بـ',style:TextStyle(color:ink,fontSize:13)),
       subtitle:const Text('الصفر يعني وقت الأذان',style:TextStyle(color:Colors.black54,fontSize:11)),
       trailing:DropdownButton<int>(value:offset,items:const[0,5,10,15,20,30].map((v)=>DropdownMenuItem(value:v,child:Text('$v دقيقة'))).toList(),
        onChanged:(v)async{if(v!=null){setState(()=>offset=v);await _save();}})),
      ListTile(title:const Text('شريحة المكالمات',style:TextStyle(color:ink,fontSize:13)),
       trailing:DropdownButton<int>(value:sim,items:const[1,2].map((v)=>DropdownMenuItem(value:v,child:Text('SIM $v'))).toList(),
        onChanged:(v)async{if(v!=null){setState(()=>sim=v);await _save();}})),
     ])),
    const SizedBox(height:18),
    const Text('من سيتم الاتصال بهم',style:TextStyle(color:pale,fontWeight:FontWeight.bold,fontSize:16)),
    const SizedBox(height:8),
    if(people.isEmpty)const Text('لم تضف أحدًا بعد.',style:TextStyle(color:Colors.white54)),
    for(var i=0;i<people.length;i++)
     Card(color:ink2,child:ListTile(
      leading:CircleAvatar(backgroundColor:gold.withValues(alpha:.15),child:Text('${i+1}',style:const TextStyle(color:gold))),
      title:Text(people[i]['name']!,style:const TextStyle(color:pale)),
      subtitle:Text(people[i]['number']!,style:const TextStyle(color:Colors.white54)),
      trailing:Row(mainAxisSize:MainAxisSize.min,children:[
       IconButton(icon:const Icon(Icons.call,color:gold),onPressed:()async{
        final ok=await ZadNative.callNumber(people[i]['number']!,sim);
        if(!ok)await launchUrl(Uri.parse('tel:${people[i]['number']}'));
       }),
       IconButton(icon:const Icon(Icons.delete_outline,color:Colors.redAccent),onPressed:()async{
        setState(()=>people.removeAt(i));await _save();
       }),
      ]),
     )),
    const SizedBox(height:14),
    FilledButton.icon(onPressed:()async{
      final picked=await ZadNative.pickContact();
      if(picked!=null&&picked['number']!.isNotEmpty){
       setState(()=>people.add(picked));await _save();
      }else if(mounted){
       ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر اختيار جهة اتصال، جرّب «إضافة رقم».')));
      }
     },icon:const Icon(Icons.contacts_outlined),label:const Text('إضافة من جهات الاتصال'),
     style:FilledButton.styleFrom(backgroundColor:ink3,foregroundColor:pale,padding:const EdgeInsets.symmetric(vertical:15))),
    const SizedBox(height:10),
    OutlinedButton.icon(onPressed:_addManual,icon:const Icon(Icons.person_add_outlined,color:gold),
     label:const Text('إضافة رقم',style:TextStyle(color:pale)),
     style:OutlinedButton.styleFrom(side:const BorderSide(color:gold),padding:const EdgeInsets.symmetric(vertical:15))),
    const SizedBox(height:14),
    Text('تبدأ المكالمات قبل أذان الفجر بـ $offset دقيقة، وتُجرى واحدة تلو الأخرى بترتيب القائمة (الأول ثم الثاني ثم الثالث) وليس كلها في وقت واحد. المكالمات تُحسب على باقة هاتفك العادية.\n\nتنبيه أندرويد: الاتصال التلقائي من الخلفية قد يطلب تأكيدك أو يفتح شاشة الاتصال حسب إعدادات الهاتف والأذونات؛ عندها اضغط «اتصال» لكل شخص بالترتيب.',
     style:const TextStyle(color:Colors.white54,height:1.7,fontSize:11)),
    const SizedBox(height:14),
    FilledButton.icon(onPressed:()=>zadRunFajrCalls(context),icon:const Icon(Icons.call),label:const Text('بدء الاتصال بالقائمة الآن'),
     style:FilledButton.styleFrom(backgroundColor:gold,foregroundColor:ink,padding:const EdgeInsets.symmetric(vertical:15))),
   ]),
  );
 }
}
