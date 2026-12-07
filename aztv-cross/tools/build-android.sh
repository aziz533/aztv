#!/bin/bash
# Builds dist/AZTV-<version>.apk from ../web + ../android.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
export JAVA_HOME="$(ls -d "$HOME"/aztv-tools/jdk-17*/Contents/Home | head -1)"
export ANDROID_HOME="$HOME/aztv-tools/sdk"
GRADLE="$(ls -d "$HOME"/aztv-tools/gradle-*/bin/gradle | head -1)"
ASSETS="$HERE/android/app/src/main/assets/web"
rm -rf "$ASSETS" && mkdir -p "$ASSETS" && cp -R "$HERE/web/." "$ASSETS/"
echo "sdk.dir=$ANDROID_HOME" > "$HERE/android/local.properties"
cd "$HERE/android" && "$GRADLE" --no-daemon -q assembleRelease
VER=$(grep versionName app/build.gradle | sed -E "s/.*'(.*)'.*/\1/")
mkdir -p "$HERE/dist" && cp app/build/outputs/apk/release/app-release.apk "$HERE/dist/AZTV-$VER.apk"
echo "built $HERE/dist/AZTV-$VER.apk"
