#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p build
fetch() {
    if [ ! -f "build/$1" ]; then curl -fLsS "$2" -o "build/$1"; fi
    echo "$3  build/$1" | sha256sum -c -
}
fetch ecj.jar https://repo.maven.apache.org/maven2/org/eclipse/jdt/ecj/3.38.0/ecj-3.38.0.jar 97c566b120009c203a2fc8b291f4a9adbc171cf1ccb70f06f6b4e1828c00ce8e
fetch r8.jar https://storage.googleapis.com/r8-releases/raw/8.6.27/r8.jar fe1e15d8d1dd2cdb43d6d62c6982534466439d5c1a68889a3aa4acf8a944393f
fetch aapt2.jar https://dl.google.com/dl/android/maven2/com/android/tools/build/aapt2/8.6.1-11315950/aapt2-8.6.1-11315950-linux.jar 955f14e61cac2e1d70a4703b1aa539ca4f348469ac64a155dcce47bda3de52c8
fetch apksig.jar https://dl.google.com/dl/android/maven2/com/android/tools/build/apksig/8.6.1/apksig-8.6.1.jar c070ed1394629d74641aa0906f60b2ffa1ee77e6366a1f93437f59717b1aeb89
fetch android.jar https://raw.githubusercontent.com/Sable/android-platforms/master/android-34/android.jar 6cea1df3efb77103ac3e2beb9bf4718964b0e0869ab16d39d29d5cbae1c147ad
unzip -op build/aapt2.jar aapt2 > build/aapt2
chmod +x build/aapt2
build/aapt2 compile --dir overlay/res -o build/res.zip
build/aapt2 link -I build/android.jar --manifest overlay/AndroidManifest.xml \
    --no-resource-deduping --no-resource-removal -o build/unsigned.apk build/res.zip
# Reuse this private signing key for updates. Never package it.
if [ ! -e build/key.pk8 ] && [ ! -e build/cert.pem ]; then
    (umask 077
     openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -outform DER -out build/rsa.der 2>/dev/null
     openssl pkcs8 -topk8 -nocrypt -inform DER -in build/rsa.der -outform DER -out build/key.pk8
     rm build/rsa.der
     openssl req -new -x509 -keyform DER -key build/key.pk8 -out build/cert.pem -days 10000 -subj /CN=LineageMotion17)
fi
java -jar build/ecj.jar -11 -proc:none -cp build/apksig.jar -d build overlay/Sign.java
java -cp build:build/apksig.jar Sign build/key.pk8 build/cert.pem build/unsigned.apk build/LineageMotion17.apk
java -jar build/ecj.jar -8 -proc:none -d build src/Motion.java
java -cp build/r8.jar com.android.tools.r8.D8 --min-api 35 --output build build/Motion.class
for script in module/*.sh; do sh -n "$script"; done
python3 - <<'PY'
from pathlib import Path
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED
with ZipFile('LineageMotion17-v1.0.0-beta12.zip', 'w') as archive:
    for path in sorted(p for p in Path("module").rglob("*") if p.is_file()) + [Path('build/classes.dex'), Path('build/LineageMotion17.apk')]:
        info = ZipInfo('motion.dex' if path.suffix == '.dex' else 'system/product/overlay/LineageMotion17.apk' if path.suffix == '.apk' else path.relative_to("module").as_posix())
        info.external_attr = (0o100755 if path.suffix == '.sh' else 0o100644) << 16
        archive.writestr(info, path.read_bytes(), compress_type=ZIP_DEFLATED)
PY
sha256sum LineageMotion17-v1.0.0-beta12.zip
sh addon/build.sh
