#!/bin/sh
# Invoked by build.sh after verifying ECJ, aapt2, Android SDK, D8 and apksig.
set -eu
cd "$(dirname "$0")/.."
api=build/xposed.jar
if [ ! -f "$api" ]; then
    curl -fsSL https://api.xposed.info/de/robv/android/xposed/api/82/api-82.jar -o "$api"
fi
echo "f48c635f1c7469fdec0e00ad2ea0b7a6b2f5b55065784a35b7ca3a84615e8e25  $api" | sha256sum -c -
tmp=$(mktemp -d build/hooks.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
build/aapt2 compile --dir addon/res -o "$tmp/res.zip"
build/aapt2 link -I build/android.jar --manifest addon/AndroidManifest.xml -A addon/assets \
    -o "$tmp/unsigned.apk" "$tmp/res.zip"
java -jar build/ecj.jar -8 -proc:none -cp "build/android.jar:$api" -d "$tmp" addon/src/*.java
java -cp build/r8.jar com.android.tools.r8.D8 --min-api 35 --lib build/android.jar \
    --classpath "$api" --output "$tmp" "$tmp"/io/github/gmdbx/lineagemotion/*.class
python3 - "$tmp" <<'PY'
from pathlib import Path
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED
import sys
tmp = Path(sys.argv[1])
with ZipFile(tmp/'unsigned.apk', 'a') as apk:
    apk.writestr(ZipInfo('classes.dex'), (tmp/'classes.dex').read_bytes(), compress_type=ZIP_DEFLATED)
PY
out=LineageMotionFix-v1.0.0-beta11.apk
java -cp build:build/apksig.jar Sign build/key.pk8 build/cert.pem "$tmp/unsigned.apk" "$out"
sha256sum "$out"
