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
java -jar build/ecj.jar -8 -proc:none -d build src/Motion.java
java -cp build/r8.jar com.android.tools.r8.D8 --min-api 35 --output build build/Motion.class
for script in module/*.sh; do sh -n "$script"; done
python3 - <<'PY'
from pathlib import Path
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED
with ZipFile('LineageMotion17-v1.0.0-beta5.zip', 'w') as archive:
    for path in sorted(p for p in Path("module").rglob("*") if p.is_file()) + [Path('build/classes.dex')]:
        info = ZipInfo('motion.dex' if path.suffix == '.dex' else path.relative_to("module").as_posix())
        info.external_attr = (0o100755 if path.suffix == '.sh' else 0o100644) << 16
        archive.writestr(info, path.read_bytes(), compress_type=ZIP_DEFLATED)
PY
sha256sum LineageMotion17-v1.0.0-beta5.zip
