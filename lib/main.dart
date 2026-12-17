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
import 'package:android_intent_plus/android_intent.dart';
import 'package:path_provider/path_provider.dart';
import 'logo_data.dart';
import 'pre_prayer_sound.dart';

const ink=Color(0xFF04231A), ink2=Color(0xFF073B2A), ink3=Color(0xFF0B4F36);
const gold=Color(0xFFD6B46A), pale=Color(0xFFF0DDAA), paper=Color(0xFFF7F0E2);
const api='https://www.mp3quran.net/api/v3';
final zadLogoBytes=base64Decode(zadLogoPngBase64);
Widget zadLogo(double size)=>ClipRRect(borderRadius:BorderRadius.circular(size*0.22),child:Image.memory(zadLogoBytes,width:size,height:size,fit:BoxFit.cover));

const zadUpdateTask='zad_update_check';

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
   androidStopForegroundOnPause:false,
  ).timeout(const Duration(seconds:5));
  zadBackgroundInitStatus='مفعّلة';
 } catch (e) {
  zadBackgroundInitStatus='فشلت: $e';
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
   try{
    final response=await client.send(http.Request('GET',Uri.parse(url)));
    if(response.statusCode!=200)throw Exception('HTTP ${response.statusCode}');
    final total=response.contentLength??0;
    var received=0;
    final sink=part.openWrite();
    await for(final chunk in response.stream){
     sink.add(chunk);received+=chunk.length;
     if(total>0){progress[url]=received/total;revision.value++;}
    }
    await sink.close();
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
 final _audioKey=GlobalKey<_AudioScreenState>();
 final _mushafKey=GlobalKey<_MushafScreenState>();
 late final AudioPlayer player;
 late final Future<void> audioReady;
 bool audioReadyState=false;
 int tab=0;String title='';String subtitle='';bool radio=false;
 // Startup verse plays with no on-screen player bar (Said: it shrinks the
 // Mushaf). Any user-started audio/radio clears this and shows the bar.
 bool _hidePlayerBar=false;
 String _curUrl='';bool _wantPlay=false;int _retryCount=0;Timer? _retryTimer;Timer? _stallTimer;Timer? _stableTimer;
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
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);OfflineAudio.load();audioReady=_initializeAudio();_playStartupVerse();}
 @override void didChangeAppLifecycleState(AppLifecycleState state){
  // Returning to the app: if live radio should be playing but the stream
  // died while minimized, reconnect immediately instead of staying silent.
  if(state==AppLifecycleState.resumed&&radio&&_wantPlay&&audioReadyState&&!(player.playing&&player.processingState==ProcessingState.ready)){_retryTimer?.cancel();_stallTimer?.cancel();_connectTimer?.cancel();_loading=false;_loadGen++;_radioSourceIndex=(_radioSourceIndex+1)%_cairoSources.length;_curUrl=_cairoSources[_radioSourceIndex];_loadAndPlay();}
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
    minBufferDuration:Duration(seconds:30),
    maxBufferDuration:Duration(seconds:60),
    bufferForPlaybackDuration:Duration(seconds:2),
    bufferForPlaybackAfterRebufferDuration:Duration(seconds:4),
    prioritizeTimeOverSizeThresholds:true,
   ),
   darwinLoadControl:DarwinLoadControl(preferredForwardBufferDuration:Duration(seconds:60)),
  ));
  player.playbackEventStream.listen((event) {}, onError:(Object e, StackTrace st) {
   debugPrint('Audio stream error: $e');
   if(radio&&_wantPlay){_loading=false;_loadGen++;if(mounted)setState(()=>_radioError=true);_scheduleReconnect();}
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
     if(radio&&_wantPlay&&player.playing&&player.processingState==ProcessingState.ready)_retryCount=0;
    });
   } else if(state.processingState==ProcessingState.buffering&&radio&&_wantPlay){
    // Patient stall watchdog: give the stream real time to recover on its
    // own before forcing a fresh connection (new redirect token). A
    // transient pause (minimizing, switching apps, audio focus) must NEVER
    // clear _wantPlay: only an explicit user pause/close does that.
    _stableTimer?.cancel();
    _stallTimer?.cancel();
    final wait=_retryCount==0?8:math.min(30,8+_retryCount*5);
    _stallTimer=Timer(Duration(seconds:wait),(){
     if(radio&&_wantPlay&&!_loading&&player.processingState==ProcessingState.buffering){
      // Never leave an endless spinner: surface error + retry in the UI.
      if(mounted)setState(()=>_radioError=true);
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
  await play(_cairoSources[0],'إذاعة القرآن الكريم من القاهرة',album:'إذاعات القرآن',isRadio:true);
 }
 Future<void> play(String url,String name,{String album='زاد الآخرة',bool isRadio=false,bool silentFail=false,bool hideBar=false})async{
  _retryTimer?.cancel();_stallTimer?.cancel();_stableTimer?.cancel();_connectTimer?.cancel();_retryCount=0;_loading=false;_loadGen++;
  _curUrl=url;radio=isRadio;title=name;subtitle=album;_wantPlay=true;_hidePlayerBar=hideBar;if(isRadio)_radioError=false;
  if(mounted)setState((){});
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
 Future<void> _loadAndPlay({bool first=false,bool silentFail=false})async{
  if(_loading)return;
  _loading=true;final gen=++_loadGen;
  if(radio){
   // Independent connect watchdog: playerState events are ignored while
   // _loading, so a hung setAudioSource/play used to spin forever with no
   // error and no recovery (Said: stopped, just loading). After 25s with
   // no audible ready state, surface the Arabic error + retry and reload
   // with a fresh redirect token.
   _connectTimer?.cancel();
   _connectTimer=Timer(const Duration(seconds:12),(){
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
   final local=radio?null:OfflineAudio.localPath(_curUrl);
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
   _loading=false;
   unawaited(player.play().catchError((Object e){
    debugPrint('play() failed: $e');
    if(radio&&_wantPlay){if(mounted)setState(()=>_radioError=true);_scheduleReconnect();}
   }));
  }catch(e,st){
   debugPrint('Audio playback failed for $_curUrl: $e\n$st');
   if(radio&&_wantPlay){_loading=false;if(first&&mounted)setState(()=>_radioError=true);_scheduleReconnect();}
   else if(first&&!silentFail)_messengerKey.currentState?.showSnackBar(SnackBar(content:Text(radio?'البث المباشر يحتاج إلى اتصال بالإنترنت':'تعذر تشغيل الصوت، تحقق من الاتصال أو حمّل المقطع أوفلاين')));
  }finally{
   if(gen==_loadGen)_loading=false;
  }
 }
 Future<void> _togglePlayPause()async{
  if(player.playing){_wantPlay=false;_retryTimer?.cancel();_stallTimer?.cancel();_stableTimer?.cancel();_connectTimer?.cancel();await player.pause();}
  else if(radio&&player.processingState!=ProcessingState.ready){await playCairoRadio();}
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
  if(radio&&_curUrl.isNotEmpty&&player.playing&&player.processingState==ProcessingState.ready){
   await _togglePlayPause();
  }else{
   await playCairoRadio();
  }
 }
 void _scheduleReconnect(){
  if(!radio||!_wantPlay||_curUrl.isEmpty||_loading)return;
  if(_retryTimer?.isActive??false)return;
  // Never interrupt a stream that is actually playing.
  if(player.playing&&player.processingState==ProcessingState.ready)return;
  _retryCount++;
  // Switch to the next Cairo source on failure, like the website does.
  _radioSourceIndex=(_radioSourceIndex+1)%_cairoSources.length;
  _curUrl=_cairoSources[_radioSourceIndex];
  const delays=[1,2,4,8,15,30];
  final delay=Duration(seconds:delays[math.min(_retryCount-1,delays.length-1)]);
  debugPrint('Radio reconnect #$_retryCount in ${delay.inSeconds}s');
  _retryTimer=Timer(delay,(){
   if(_wantPlay&&radio&&!_loading&&!(player.playing&&player.processingState==ProcessingState.ready))_loadAndPlay();
  });
 }
 @override Widget build(BuildContext context){
  final pages=[HomeScreen(go:(i)=>setState(()=>tab=i),onRadio:_openLive,openLibrarySection:(i){setState(()=>tab=2);WidgetsBinding.instance.addPostFrameCallback((_)=>_audioKey.currentState?.openSection(i));}),MushafScreen(key:_mushafKey,onHome:()=>setState(()=>tab=0)),AudioScreen(key:_audioKey,onPlay:play,onOpenLive:_openLive),PrayerScreen(onPlay:play),const AzkarScreen()];
  return MaterialApp(
   scaffoldMessengerKey:_messengerKey,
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
     if(tab!=0){setState(()=>tab=0);return;}
     SystemNavigator.pop();
    },
    child:Scaffold(
    body:SafeArea(child:_liveOpen
     ?LiveRadioScreen(player:player,isCurrentRadio:radio&&_curUrl.isNotEmpty,hasError:_radioError,onBack:()=>setState(()=>_liveOpen=false),onToggle:_liveToggle,onRetry:playCairoRadio,onClosePlayer:_closePlayer)
     :Column(children:[
     Expanded(child:IndexedStack(index:tab,children:pages)),
     if(audioReadyState&&!_hidePlayerBar)MiniPlayer(player:player,title:title,subtitle:subtitle,isRadio:radio,onClose:_closePlayer,onToggle:_togglePlayPause),
    ])),
    bottomNavigationBar:(_liveOpen||tab==1)?null:NavigationBar(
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
 final ValueChanged<int> openLibrarySection;
 const HomeScreen({super.key,required this.go,required this.onRadio,required this.openLibrarySection});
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
   ListTile(leading:const Icon(Icons.battery_saver_rounded,color:gold),title:const Text('تشغيل البث في الخلفية',style:TextStyle(color:pale)),subtitle:const Text('منع فصل البث عند تصغير التطبيق أو قفل الشاشة',style:TextStyle(color:Colors.white54,fontSize:11)),onTap:(){Navigator.pop(ctx);showBackgroundRadioGuide(context);}),
   ListTile(leading:const Icon(Icons.info_outline_rounded,color:gold),title:const Text('حول التطبيق',style:TextStyle(color:pale)),subtitle:const Text('الإصدار والصدقة الجارية',style:TextStyle(color:Colors.white54,fontSize:11)),onTap:(){Navigator.pop(ctx);_showAbout();}),
  ])));
 }
 void _showAbout(){
  showAboutDialog(
   context:context,
   applicationName:'زاد الآخرة',
   applicationVersion:'2.3.21',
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
   HomeTile(icon:Icons.volunteer_activism,title:'أذكار الصباح والمساء',sub:'أذكار صوتية بأصوات المشايخ',tap:()=>widget.openLibrarySection(4)),
   HomeTile(icon:Icons.library_music,title:'الابتهالات',sub:'النقشبندي وطه الفشني وطوبار وغيرهم',tap:()=>widget.openLibrarySection(7))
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

 bool handleBack(){if(full){setState(()=>full=false);return true;}return false;}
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
       child:Builder(builder:(c){
        // Offline index: built from the bundled surah names, no network.
        final q=search.text.trim();
        final items=<int>[for(var i=1;i<=114;i++)if(q.isEmpty||surahNames[i-1].contains(q)||i.toString()==q)i];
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
 final VoidCallback? onOpenLive;
 const AudioScreen({super.key,required this.onPlay,this.onOpenLive});
 @override State<AudioScreen> createState()=>_AudioScreenState();
}
class _AudioScreenState extends State<AudioScreen>{
 int? librarySection;Future<List<dynamic>>? reciters,radios,surahs;
 String? ibtihalSinger;String ibtihalQuery='';
 final Map<String,Future<List<dynamic>>> archiveCache={};
 void openSection(int i)=>setState((){librarySection=i;ibtihalSinger=null;});
 bool handleBack(){
  if(librarySection==7&&ibtihalSinger!=null){setState(()=>ibtihalSinger=null);return true;}
  if(librarySection!=null){setState(()=>librarySection=null);return true;}
  return false;
 }
 Future<List<dynamic>> archiveCached(String id)=>archiveCache.putIfAbsent(id,()=>archive(id));
 Widget audioTile({required String title,required String url,required String album,String? subtitle,bool dense=false})=>ListTile(
  dense:dense,
  leading:const Icon(Icons.play_circle_fill,color:gold,size:30),
  title:Text(title,style:TextStyle(color:Colors.white,fontSize:dense?12:14,fontWeight:FontWeight.w600)),
  subtitle:subtitle==null?null:Text(subtitle,style:const TextStyle(color:Colors.white38,fontSize:10)),
  trailing:Row(mainAxisSize:MainAxisSize.min,children:[
   OfflineButton(url:url,title:title,album:album),
   const Icon(Icons.play_arrow,color:gold),
  ]),
  onTap:()=>widget.onPlay(url,title,album:album),
 );
 final Map<int,Future<List<Map<String,String>>>> sharawyCache={};
 static const classic=['عبدالباسط عبدالصمد','محمد صديق المنشاوي','محمود خليل الحصري','مصطفى إسماعيل','محمود علي البنا','محمد رفعت','كامل يوسف البهتيمي','أبو العينين شعيشع'];
 static const modern=['مشاري راشد العفاسي','عبدالرحمن السديس','ماهر المعيقلي','ياسر الدوسري','سعد الغامدي','عبدالله بصفر'];
 static const haflas=[('محمد صديق المنشاوي','Tasjilat-Mojawada_Kharijia_Mohamed-siddiq-al-minshawi_uP_bY_mUSLEm'),('عبدالباسط عبدالصمد','Tasjilat-Mojawada_Kharijia_Abdel-Baset_Abd-samed_uP_bY_mUSLEm'),('محمد الليثي','Tasjilat-mojawada_kharijia_mohammadAl-laythi_up_by_muslem'),('محمود علي البنا','Tasjilat-Mojawada_Kharijia_Mahmud_Ali_Al_Banna_uP_bY_mUSLEm'),('مصطفى إسماعيل','Tasjilat-Mojawada_Kharijia_Mustapha_Ismail_uP_bY_mUSLEm'),('سيد النقشبندي','Tasjilat-Mojawada_Kharijia_Sayed_Al_Nakshabandi_uP_bY_mUSLEm'),('سيد متولي','Tasjilat-Mojawada_Kharijia_Saiid_Metwali_uP_bY_mUSLEm')];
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
 @override void initState(){super.initState();reciters=load(api+'/reciters?language=ar','reciters');radios=load(api+'/radios?language=ar','radios');surahs=load('https://api.alquran.cloud/v1/surah','data').catchError((_)=>staticSurahs());}
 static const ayahCounts=[7,286,200,176,120,165,206,75,129,109,123,111,43,52,99,128,111,110,98,135,112,78,118,64,77,227,93,88,69,60,34,30,73,54,45,83,182,88,75,85,54,53,89,59,37,35,38,29,18,45,60,49,62,55,78,96,29,22,24,13,14,11,11,18,12,12,30,52,52,44,28,28,20,56,40,31,50,40,46,42,29,19,36,25,22,17,19,26,30,20,15,21,11,8,8,19,5,8,8,11,11,8,3,9,5,4,7,3,6,3,5,4,5,6];
 List<dynamic> staticSurahs()=>[for(var i=1;i<=114;i++){'number':i,'name':_MushafScreenState.surahNames[i-1],'numberOfAyahs':ayahCounts[i-1]}];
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
  final titles=['المسجد الأموي','تلاوات نادرة','بث الإذاعة','خواطر الشيخ الشعراوي','أذكار الصباح والمساء','المصحف المرتل','الرقية الشرعية','الابتهالات'];
  if(librarySection!=null){
   final bodies=[umayyadTab(),rareHaflasTab(),radioTab(),sharawyTab(),staticAudioTab(adhkarAudio,'أذكار الصباح والمساء'),reciterTab(),staticAudioTab(ruqyahAudio,'الرقية الشرعية'),ibtihalatTab()];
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
    libraryCard(Icons.mic,'تلاوات نادرة','${haflas.length} مجموعات أرشيفية',1),
    libraryCard(Icons.radio,'بث الإذاعة','مباشر الآن',2),
    libraryCard(Icons.lightbulb_outline,'خواطر الشيخ الشعراوي','114 سورة',3),
    libraryCard(Icons.volunteer_activism,'أذكار الصباح والمساء','${adhkarAudio.length} ذكر',4),
    libraryCard(Icons.menu_book,'المصحف المرتل','114 سورة',5),
   ]),
   const SizedBox(height:16),
   Row(children:[
    Expanded(child:SizedBox(height:MediaQuery.of(context).size.width*0.45,child:libraryCard(Icons.shield,'الرقية الشرعية','${ruqyahAudio.length} مقاطع',6))),
    const SizedBox(width:16),
    Expanded(child:SizedBox(height:MediaQuery.of(context).size.width*0.45,child:libraryCard(Icons.library_music,'الابتهالات','${ibtihalSingers.length} مبتهلين',7))),
   ]),
   const SizedBox(height:16),
   ValueListenableBuilder<int>(valueListenable:OfflineAudio.revision,builder:(c,_,__)=>Card(color:ink2,child:ListTile(
    leading:const Icon(Icons.download_done,color:gold),
    title:const Text('المحتوى المحمّل أوفلاين',style:TextStyle(color:pale,fontWeight:FontWeight.bold)),
    subtitle:Text(OfflineAudio.count==0?'حمّل أي مقطع بزر التحميل ليعمل بدون إنترنت':'${OfflineAudio.count} مقطع — ${OfflineAudio.formatSize(OfflineAudio.totalBytes)}',style:const TextStyle(color:Colors.white54,fontSize:11)),
    trailing:const Icon(Icons.chevron_left,color:gold),
    onTap:showOfflineManager,
   ))),
  ]));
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
     ?const Center(child:Text('لا يوجد محتوى محمّل بعد.\nاستخدم زر التحميل بجوار أي مقطع.',textAlign:TextAlign.center,style:TextStyle(color:Colors.white54,height:1.8)))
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
     onTap:()=>setState((){ibtihalSinger=e.$1;ibtihalQuery='';}),
    ))),
   ]);
  }
  final entry=ibtihalSingers.firstWhere((e)=>e.$1==singer);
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
   Expanded(child:FutureBuilder<List<List<dynamic>>>(
    future:Future.wait(entry.$2.map((src)=>archiveCached(src.$1))),
    builder:(c,s){
     if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator(color:gold));
     if(s.hasError||!s.hasData)return retry('تعذر تحميل قائمة الابتهالات — تحقق من الإنترنت، أو شغّل المحمّل أوفلاين من المكتبة',()=>setState((){archiveCache.clear();}));
     final tracks=<({String title,String url})>[];
     for(var i=0;i<entry.$2.length;i++){
      final src=entry.$2[i];
      for(final raw in s.data![i]){
       final name=(raw as Map)['name'].toString();
       if(src.$2.startsWith('!')){
        final excluded=src.$2.substring(1).split('|');
        if(excluded.any((k)=>name.contains(k)))continue;
       }else if(src.$2.isNotEmpty&&!name.contains(src.$2))continue;
       final title=cleanIbtihalTitle(name);
       if(ibtihalQuery.isNotEmpty&&!title.contains(ibtihalQuery))continue;
       tracks.add((title:title,url:'https://archive.org/download/'+src.$1+'/'+Uri.encodeComponent(name)));
      }
     }
     if(tracks.isEmpty)return const Center(child:Text('لا توجد نتائج مطابقة',style:TextStyle(color:pale)));
     return ListView(padding:const EdgeInsets.all(14),children:[
      section(singer,'${tracks.length} ابتهال — زر التحميل للاستماع بدون إنترنت'),
      ...tracks.map((t)=>Card(color:ink2,child:audioTile(title:t.title,url:t.url,album:'الابتهالات — $singer',dense:true))),
     ]);
    },
   )),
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
  return Card(color:ink2,margin:const EdgeInsets.only(bottom:8),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16),side:BorderSide(color:gold.withValues(alpha:.16))),child:ExpansionTile(leading:CircleAvatar(backgroundColor:ink3,child:const Icon(Icons.headphones,color:gold)),title:Text(name,style:const TextStyle(color:pale,fontWeight:FontWeight.w600)),subtitle:Text((m?['name']??'تلاوات').toString(),style:const TextStyle(color:Colors.white54,fontSize:11)),children:[if(server.isEmpty)const Padding(padding:EdgeInsets.all(12),child:Text('لا يوجد رابط صوت متاح')),if(server.isNotEmpty)FutureBuilder<List<dynamic>>(future:surahs,builder:(c,s){if(!s.hasData)return const Padding(padding:EdgeInsets.all(12),child:LinearProgressIndicator(color:gold));return Column(children:s.data!.map((raw){final x=Map<String,dynamic>.from(raw as Map);final no=x['number'] as int;final url=server+no.toString().padLeft(3,'0')+'.mp3';return audioTile(title:name+' — '+x['name'].toString(),url:url,album:'تلاوات القرآن الكريم',subtitle:x['numberOfAyahs'].toString()+' آية',dense:true);}).toList());})]));
 }
 Widget radioTab()=>FutureBuilder<List<dynamic>>(future:radios,builder:(c,s){
  if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator(color:gold));
  if(s.hasError)return retry('تعذر تحميل الإذاعات',()=>setState(()=>radios=load(api+'/radios?language=ar','radios')));
  final list=s.data!.map((x)=>Map<String,dynamic>.from(x as Map)).toList();
  return ListView(padding:const EdgeInsets.all(14),children:[
   Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),gradient:const LinearGradient(colors:[Color(0xFF0E5A3E),ink2]),border:Border.all(color:gold.withValues(alpha:.5))),child:Column(children:[const Icon(Icons.radio,color:gold,size:38),const SizedBox(height:8),const Text('إذاعة القرآن الكريم من القاهرة',style:TextStyle(color:pale,fontSize:18,fontWeight:FontWeight.bold)),const Text('بث مباشر من المصدر',style:TextStyle(color:Colors.white60,fontSize:11)),const SizedBox(height:12),FilledButton.icon(onPressed:()=>widget.onOpenLive?.call(),icon:const Icon(Icons.play_arrow),label:const Text('استمع الآن'))])),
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
     return audioTile(title:e.key+' — '+t.$1,url:url,album:'من المسجد الأموي بدمشق',dense:true);
    }).toList(),
   ))),
  ]);
 }
 Widget rareHaflasTab(){
  return ListView(padding:const EdgeInsets.all(14),children:[
   section('حفلات وتسجيلات خارجية نادرة','تسجيلات أرشيفية لكبار القراء'),
   ...haflas.map((e)=>Card(color:ink2,child:ExpansionTile(
    leading:const Icon(Icons.library_music,color:gold),
    title:Text(e.$1,style:const TextStyle(color:pale)),
    subtitle:const Text('تسجيلات أرشيفية',style:TextStyle(color:Colors.white54,fontSize:11)),
    children:[FutureBuilder<List<dynamic>>(future:archiveCached(e.$2),builder:(c,s){
     if(s.connectionState!=ConnectionState.done)return const Padding(padding:EdgeInsets.all(12),child:LinearProgressIndicator(color:gold));
     if(s.hasError)return const Padding(padding:EdgeInsets.all(12),child:Text('الملفات غير متاحة حاليًا'));
     return Column(children:(s.data??[]).map((f){
      final name=(f as Map)['name'].toString();final title=archiveTitle(f);
      final url='https://archive.org/download/'+e.$2+'/'+Uri.encodeComponent(name);
      return audioTile(title:e.$1+' — '+title,url:url,album:'حفلات وتسجيلات خارجية نادرة',dense:true);
     }).toList());
    })],
   ))),
  ]);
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
           return Column(children:episodes.data!.map((item)=>audioTile(
            title:item['title']!,
            url:item['url']!,
            album:'خواطر الشيخ الشعراوي — '+name,
            subtitle:'تشغيل داخل زاد الآخرة',
            dense:true,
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

class PrayerScreen extends StatefulWidget{
 final Future<void> Function(String,String,{String album,bool isRadio})? onPlay;
 const PrayerScreen({super.key,this.onPlay});
 @override State<PrayerScreen> createState()=>_PrayerScreenState();
}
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
   SizedBox(width:double.infinity,child:OutlinedButton.icon(onPressed:changing?null:_previewAdhan,icon:const Icon(Icons.play_circle_outline,color:gold),label:const Text('معاينة الصوت'))),
   const SizedBox(height:8),
   SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:changing?null:()=>_saveSettings(times),icon:const Icon(Icons.save_outlined),label:const Text('حفظ'))),
  ]),
 );
 Future<void> _previewAdhan()async{
  final option=PrayerAlerts.muezzinOptions[selectedMuezzin];
  final url=option?['url'];
  if(url!=null&&widget.onPlay!=null){
   await widget.onPlay!(url,'أذان — ${option!['name']}',album:'استماع للمؤذن');
  }else{
   await _testAdhan();
  }
 }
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
 static Future<AndroidNotificationSound> _resolveSound(Map<String,String> chosen)async{
  final raw=chosen['sound'];
  if(raw!=null)return RawResourceAndroidNotificationSound(raw);
  final url=chosen['url'];
  if(url!=null){
   try{
    final path=await OfflineAudio.download(url,'أذان — ${chosen['name']}','الأذان');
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
 static String _adhanChannelId(String selected)=>'adhan_${selected}_v7_alarm';
 static Future<void> _createAdhanChannel(String selected,Map<String,String> chosen,AndroidNotificationSound sound)async{
  final android=plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  if(android==null)return;
  // Android notification channel sound/importance are immutable after first
  // creation. Earlier adhan channels could be created silent (sound not yet
  // resolved / user-lowered importance), so delete them and create a fresh
  // alarm-usage channel with the resolved sound before scheduling.
  for(final oldId in ['adhan_${selected}_v5','adhan_${selected}_v4','adhan_${selected}_v3','adhan_${selected}_v2','adhan_$selected']){
   try{await android.deleteNotificationChannel(oldId);}catch(_){}
  }
  await android.createNotificationChannel(AndroidNotificationChannel(
   _adhanChannelId(selected),'الأذان — ${chosen['name']}',
   description:'تنبيه الأذان بصوت المؤذن المختار',
   importance:Importance.max,playSound:true,sound:sound,
   enableVibration:true,audioAttributesUsage:AudioAttributesUsage.alarm,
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
   if(cached!=null&&cached.startsWith('content://'))return UriAndroidNotificationSound(cached);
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
 static Future<void> testAdhan(String selected)async{
  await init();
  final chosen=muezzinOptions[selected]??muezzinOptions['abdulbasit']!;
  final android=plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  final granted=await android?.requestNotificationsPermission();
  if(granted==false)throw StateError('إذن الإشعارات غير مسموح به من إعدادات الهاتف');
  final sound=await _resolveSound(chosen);
  await _createAdhanChannel(selected,chosen,sound);
  final details=NotificationDetails(android:AndroidNotificationDetails(
   _adhanChannelId(selected),'الأذان — ${chosen['name']}',
   channelDescription:'اختبار صوت الأذان المختار',
   importance:Importance.max,priority:Priority.max,playSound:true,
   sound:sound,audioAttributesUsage:AudioAttributesUsage.alarm,category:AndroidNotificationCategory.alarm,
   enableVibration:true,
  ));
  await plugin.show(9901,'اختبار الأذان','المؤذن المختار: ${chosen['name']}',details);
 }
 static Future<void> _zoned(int id,String title,String body,DateTime when,NotificationDetails details,AndroidScheduleMode mode)async{
  try{await plugin.zonedSchedule(id,title,body,tz.TZDateTime.from(when,tz.local),details,androidScheduleMode:mode,uiLocalNotificationDateInterpretation:UILocalNotificationDateInterpretation.absoluteTime);}
  catch(e){debugPrint('zonedSchedule $id failed ($e), retry inexact');
   await plugin.zonedSchedule(id,title,body,tz.TZDateTime.from(when,tz.local),details,androidScheduleMode:AndroidScheduleMode.inexactAllowWhileIdle,uiLocalNotificationDateInterpretation:UILocalNotificationDateInterpretation.absoluteTime);}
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
  var exactGranted=false;
  try{
   exactGranted=await android?.canScheduleExactNotifications()==true;
   if(!exactGranted){
    await android?.requestExactAlarmsPermission();
    exactGranted=await android?.canScheduleExactNotifications()==true;
   }
  }catch(e){debugPrint('Exact alarm check failed, using inexact: $e');}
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
   _adhanChannelId(selected),'الأذان — ${chosen['name']}',
   channelDescription:'تنبيه الأذان بالصوت المختار',
   importance:Importance.max,priority:Priority.max,playSound:true,
   sound:adhanSound,audioAttributesUsage:AudioAttributesUsage.alarm,category:AndroidNotificationCategory.alarm,
   enableVibration:true,
  ));
  // Spoken pre-prayer reminder (Said): voice says «اقترب موعد الصلاة»,
  // downloaded once into app storage like the new muezzins; the prayer
  // name is in the notification title/body.
  final preSound=preMinutes>0?await _prePrayerSound():null;
  if(preMinutes>0){
   final androidPlugin=plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
   for(final oldId in ['prayer_prealert_voice_v4','prayer_prealert_voice_v3','prayer_prealert_voice']){
    try{await androidPlugin?.deleteNotificationChannel(oldId);}catch(_){}
   }
   try{await androidPlugin?.createNotificationChannel(AndroidNotificationChannel(
    'prayer_prealert_voice_v6_alarm','تذكير صوتي قبل الصلاة',
    description:'صوت يقول اقترب موعد الصلاة قبل دخول وقتها',
    importance:Importance.max,playSound:true,sound:preSound,
    enableVibration:true,audioAttributesUsage:AudioAttributesUsage.alarm,
   ));}catch(e){debugPrint('Prealert channel create failed: $e');}
  }
  final preDetails=NotificationDetails(android:AndroidNotificationDetails(
   'prayer_prealert_voice_v6_alarm','تذكير صوتي قبل الصلاة',
   channelDescription:'صوت يقول اقترب موعد الصلاة قبل دخول وقتها',
   importance:Importance.max,priority:Priority.max,playSound:true,
   sound:preSound,audioAttributesUsage:AudioAttributesUsage.alarm,category:AndroidNotificationCategory.alarm,
   enableVibration:true,
  ));
  const iqamaDetails=NotificationDetails(android:AndroidNotificationDetails(
   'prayer_iqama_v2','تذكير الإقامة',
   channelDescription:'تذكير بموعد الإقامة بعد الأذان',
   importance:Importance.high,priority:Priority.high,playSound:false,
   enableVibration:true,
  ));
  await cancelPrayerAlerts();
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
      await _zoned(1000+dayOffset*10+i,'اقترب موعد صلاة '+names[i],'متبقي '+preMinutes.toString()+' دقيقة على الصلاة. استعد للصلاة.',preTime,preDetails,scheduleMode);
      count++;
     }
    }
    await _zoned(2000+dayOffset*10+i,'حان الآن وقت صلاة '+names[i],'زاد الآخرة — حي على الصلاة · المؤذن: '+chosen['name']!,scheduled,adhanDetails,scheduleMode);
    count++;
    if(iqamaMinutes>0){
     final iqamaTime=scheduled.add(Duration(minutes:iqamaMinutes));
     await _zoned(3000+dayOffset*10+i,'تذكير بإقامة صلاة '+names[i],'مرّ '+iqamaMinutes.toString()+' دقيقة على الأذان. حان وقت الاستعداد للإقامة.',iqamaTime,iqamaDetails,scheduleMode);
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
 final AudioPlayer player;final String title;final String subtitle;final bool isRadio;final VoidCallback onClose;final Future<void> Function() onToggle;
 const MiniPlayer({super.key,required this.player,required this.title,required this.subtitle,required this.isRadio,required this.onClose,required this.onToggle});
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
    child:Column(mainAxisSize:MainAxisSize.min,children:[
     Row(children:[
      Container(decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:gold,width:1.3)),child:ClipOval(child:zadLogo(38))),
      const SizedBox(width:9),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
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
      ])),
      if(!widget.isRadio)_seekButton(-15,Icons.replay,true),
      Container(
       width:44,height:44,
       decoration:BoxDecoration(shape:BoxShape.circle,gradient:const LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Color(0xFFF6E7BE),gold]),border:Border.all(color:pale,width:1.2),boxShadow:[BoxShadow(color:gold.withValues(alpha:.4),blurRadius:10)]),
       child:buffering
        ?const Padding(padding:EdgeInsets.all(12),child:CircularProgressIndicator(color:ink,strokeWidth:2.6))
        :IconButton(onPressed:widget.onToggle,tooltip:playing?'إيقاف مؤقت':'تشغيل',padding:EdgeInsets.zero,icon:Icon(playing?Icons.pause_rounded:Icons.play_arrow_rounded,color:ink,size:26)),
      ),
      if(!widget.isRadio)_seekButton(15,Icons.forward,true),
      const SizedBox(width:4),
      IconButton(onPressed:widget.onClose,tooltip:'إغلاق المشغّل',padding:EdgeInsets.zero,constraints:const BoxConstraints(minWidth:32,minHeight:32),icon:const Icon(Icons.close,color:pale,size:18)),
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
    ]),
   );
  },
 );
}
