#!/bin/sh
# build.sh <new empty directory> : rebuilds cookies.apk and cached.apk from src
set -eu
out=$1
cd "$(dirname "$0")"
jar=$ANDROID_HOME/platforms/android-36/android.jar
tools=$ANDROID_HOME/build-tools/36.0.0
for name in Cookies Cached; do
  apk=$(echo "$name" | tr '[:upper:]' '[:lower:]')
  mkdir -p "$out/$apk"
  "$JAVA_HOME/bin/javac" -source 8 -target 8 -classpath "$jar" -sourcepath src -d "$out/$apk" "src/fixture/$name.java"
  "$tools/d8" --min-api 21 --lib "$jar" --classpath "$out/$apk" --output "$out/$apk" "$out/$apk/fixture/$name.class"
  echo "<manifest xmlns:android=\"http://schemas.android.com/apk/res/android\" package=\"fixture.$apk\"><application><meta-data android:name=\"tachiyomi.extension.class\" android:value=\"fixture.$name\"/></application></manifest>" > "$out/$apk/AndroidManifest.xml"
  "$tools/aapt2" link -I "$jar" --manifest "$out/$apk/AndroidManifest.xml" -o "$out/$apk.apk"
  (cd "$out/$apk" && zip -qX "../$apk.apk" classes.dex)
done
