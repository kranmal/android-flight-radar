#!/bin/bash
# Builds FlightRadar.apk without Android Studio, using Ubuntu's own packages:
#   sudo apt install aapt apksigner zipalign dalvik-exchange libandroid-23-java android-sdk-platform-23 \
#     android-framework-res libandroid-json-java openjdk-8-jdk-headless
set -euo pipefail
unset JAVA_TOOL_OPTIONS _JAVA_OPTIONS
cd "$(dirname "$0")"
J=/usr/lib/jvm/java-8-openjdk-amd64/bin
RES=/usr/share/android-framework-res/framework-res.apk
API=/usr/lib/android-sdk/platforms/android-23/android.jar
JSON=/usr/share/java/com.android.json.jar
M=app/src/main
B=$(mktemp -d); trap 'rm -rf "$B"' EXIT
mkdir -p "$B"/{gen,cls,test}

$J/javac -encoding UTF-8 -d "$B/test" -cp $JSON $M/java/uk/ketan/radar/{Names,Core}.java app/src/test/java/uk/ketan/radar/CoreCheck.java
$J/java -cp "$B/test:$JSON" uk.ketan.radar.CoreCheck

sed 's|<manifest |<manifest package="uk.ketan.radar" android:versionCode="7" android:versionName="1.6" |' $M/AndroidManifest.xml > "$B/AndroidManifest.xml"
aapt package -f -m -J "$B/gen" -M "$B/AndroidManifest.xml" -S $M/res -A $M/assets -I $RES \
  --min-sdk-version 26 --target-sdk-version 34 -0 arsc -F "$B/app.apk"
$J/javac -encoding UTF-8 -bootclasspath $API -d "$B/cls" $(find "$B/gen" $M/java -name '*.java')
dalvik-exchange --dex --min-sdk-version=26 --output="$B/classes.dex" "$B/cls"
(cd "$B" && aapt add app.apk classes.dex >/dev/null)
zipalign -f 4 "$B/app.apk" "$B/aligned.apk"
export RADAR_KEY_PASSWORD=${RADAR_KEY_PASSWORD:-flightradar}
if [ ! -f flightradar.jks ]; then
  echo "Making a signing key, flightradar.jks. Keep it: updates must be signed with the same one."
  $J/keytool -genkeypair -keystore flightradar.jks -storetype JKS -storepass:env RADAR_KEY_PASSWORD -keypass:env RADAR_KEY_PASSWORD \
    -alias radar -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Flight Radar" 2>/dev/null
fi
apksigner sign --ks flightradar.jks --ks-pass env:RADAR_KEY_PASSWORD --key-pass env:RADAR_KEY_PASSWORD --min-sdk-version 26 --out FlightRadar.apk "$B/aligned.apk"
rm -f FlightRadar.apk.idsig
apksigner verify --min-sdk-version 26 FlightRadar.apk && ls -l FlightRadar.apk
