# R8 rules for the release build (proguard-android-optimize.txt comes first).
#
# Compose, AndroidX and Sentry bring their own rules, and the app finds nothing by name: the
# sounds are R.raw references, and there is no reflection or serialization.
#
# Keep file and line numbers, so a stack trace can be read back with the build's mapping.
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile
