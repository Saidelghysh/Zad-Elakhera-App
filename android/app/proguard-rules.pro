# Gson generic TypeToken signature must survive R8: flutter_local_notifications
# reads its scheduled-notification cache via TypeToken<ArrayList<NotificationDetails>>;
# stripping Signature caused "Missing type parameter" on cancelAll().
-keepattributes Signature,InnerClasses,EnclosingMethod
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken { *; }

# Manifest-declared components are entry points R8 keeps automatically; these
# explicit keeps protect the adhan/widget receivers and the notification
# plugin receivers against any future rule changes. They are tiny.
-keep class com.saidelghysh.zad_elakhera.MainActivity { *; }
-keep class com.saidelghysh.zad_elakhera.ZadWidgetProvider { *; }
-keep class com.saidelghysh.zad_elakhera.ZadAlarmReceiver { *; }
-keep class com.saidelghysh.zad_elakhera.ZadBootReceiver { *; }
-keep class com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver { *; }
-keep class com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver { *; }
