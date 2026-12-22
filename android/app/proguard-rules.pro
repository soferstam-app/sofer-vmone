# flutter_local_notifications keeps the notifications it has booked as JSON and
# reads them back with Gson. R8 drops the generic signature Gson reads the type
# from, and every booking and cancelling after the first then failed with
# "Missing type parameter": in a release build no daily reminder was ever booked.
-keepattributes Signature
-keepattributes *Annotation*
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken
-keep class * extends com.google.gson.TypeAdapter
-keep class * implements com.google.gson.TypeAdapterFactory
-keep class * implements com.google.gson.JsonSerializer
-keep class * implements com.google.gson.JsonDeserializer
-keepclassmembers class * {
  @com.google.gson.annotations.SerializedName <fields>;
}
# Its records are written by field name, and a name that changes from build to
# build cannot be read after an update.
-keep class com.dexterous.flutterlocalnotifications.** { *; }
