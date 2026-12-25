#!/usr/bin/env bash
# Builds and signs UPSMReplica-debug.apk directly using Android SDK CLI tools
# (aapt2 + javac + d8 + zipalign + apksigner) — zero Gradle download required!
# Works on GitHub Actions, Linux/PC, and Termux (with openjdk-17 + android.jar + build-tools).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_MAIN="$ROOT_DIR/app/app/src/main"
OUT_DIR="${OUT_DIR:-$ROOT_DIR/dist}"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

ANDROID_JAR="${ANDROID_JAR:-}"
BUILD_TOOLS_DIR="${BUILD_TOOLS_DIR:-}"

if [ -z "$ANDROID_JAR" ] && [ -n "${ANDROID_HOME:-}" ]; then
  ANDROID_JAR="$(find "$ANDROID_HOME/platforms" -name android.jar 2>/dev/null | sort -V | tail -n 1 || true)"
fi
if [ -z "$BUILD_TOOLS_DIR" ] && [ -n "${ANDROID_HOME:-}" ]; then
  BUILD_TOOLS_DIR="$(find "$ANDROID_HOME/build-tools" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort -V | tail -n 1 || true)"
fi

if [ -z "$ANDROID_JAR" ] || [ ! -f "$ANDROID_JAR" ]; then
  echo "ERROR: android.jar not found. Set ANDROID_HOME or ANDROID_JAR." >&2
  exit 1
fi

AAPT2="${AAPT2:-${BUILD_TOOLS_DIR:+$BUILD_TOOLS_DIR/aapt2}}"
D8="${D8:-${BUILD_TOOLS_DIR:+$BUILD_TOOLS_DIR/d8}}"
ZIPALIGN="${ZIPALIGN:-${BUILD_TOOLS_DIR:+$BUILD_TOOLS_DIR/zipalign}}"
APKSIGNER="${APKSIGNER:-${BUILD_TOOLS_DIR:+$BUILD_TOOLS_DIR/apksigner}}"
[ -n "$AAPT2" ] && [ -x "$AAPT2" ] || AAPT2="$(command -v aapt2)"
[ -n "$D8" ] && [ -x "$D8" ] || D8="$(command -v d8)"
[ -n "$ZIPALIGN" ] && [ -x "$ZIPALIGN" ] || ZIPALIGN="$(command -v zipalign)"
[ -n "$APKSIGNER" ] && [ -x "$APKSIGNER" ] || APKSIGNER="$(command -v apksigner)"

PKG="com.upsm.replica"
mkdir -p "$WORK_DIR/gen" "$WORK_DIR/classes" "$WORK_DIR/dex" "$OUT_DIR"

# Inject package/versionCode/versionName for aapt2 while keeping source manifest AGP-8 clean
python3 - "$APP_MAIN/AndroidManifest.xml" "$WORK_DIR/AndroidManifest.xml" "$PKG" << 'PYEOF'
import sys
from pathlib import Path
src, dst, pkg = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
txt = src.read_text(encoding="utf-8")
old = '<manifest xmlns:android="http://schemas.android.com/apk/res/android">'
new = (
    '<manifest xmlns:android="http://schemas.android.com/apk/res/android"\n'
    f'    package="{pkg}"\n'
    '    android:versionCode="1"\n'
    '    android:versionName="1.0.0">\n'
    '    <uses-sdk android:minSdkVersion="29" android:targetSdkVersion="35" />'
)
assert old in txt, "Unexpected manifest header"
dst.write_text(txt.replace(old, new, 1), encoding="utf-8")
PYEOF

echo "[1/6] aapt2 compile"
"$AAPT2" compile --dir "$APP_MAIN/res" -o "$WORK_DIR/res.zip"

echo "[2/6] aapt2 link"
"$AAPT2" link \
  -o "$WORK_DIR/unsigned.apk" \
  -I "$ANDROID_JAR" \
  --manifest "$WORK_DIR/AndroidManifest.xml" \
  --java "$WORK_DIR/gen" \
  --auto-add-overlay \
  "$WORK_DIR/res.zip"

echo "[3/6] javac"
mapfile -t JAVA_FILES < <(find "$APP_MAIN/java" "$WORK_DIR/gen" -name "*.java" | sort)
javac -encoding UTF-8 --release 17 -cp "$ANDROID_JAR" -d "$WORK_DIR/classes" "${JAVA_FILES[@]}"

echo "[4/6] d8"
mapfile -t CLASS_FILES < <(find "$WORK_DIR/classes" -name "*.class" | sort)
"$D8" --min-api 29 --lib "$ANDROID_JAR" --output "$WORK_DIR/dex" "${CLASS_FILES[@]}"

echo "[5/6] package + zipalign"
(cd "$WORK_DIR/dex" && zip -u "$WORK_DIR/unsigned.apk" classes.dex)
"$ZIPALIGN" -f 4 "$WORK_DIR/unsigned.apk" "$WORK_DIR/aligned.apk"

echo "[6/6] sign debug APK"
KS="$WORK_DIR/debug.keystore"
keytool -genkeypair -v -keystore "$KS" -storepass android -alias androiddebugkey \
  -keypass android -keyalg RSA -keysize 2048 -validity 10000 \
  -dname "CN=UPSM Replica Debug,O=Local,C=IN" >/dev/null 2>&1

OUT_APK="$OUT_DIR/UPSMReplica-debug.apk"
"$APKSIGNER" sign --ks "$KS" --ks-pass pass:android --key-pass pass:android \
  --ks-key-alias androiddebugkey --out "$OUT_APK" "$WORK_DIR/aligned.apk"
"$APKSIGNER" verify --print-certs "$OUT_APK"

echo "BUILT_APK=$OUT_APK"
ls -lh "$OUT_APK"
sha256sum "$OUT_APK"
