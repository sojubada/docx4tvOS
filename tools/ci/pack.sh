#!/usr/bin/env bash
# 실기기용 .app 에 권한을 넣고 .tipa 로 묶은 뒤, 판·플랫폼·권한을 검사한다: pack.sh 앱이름
set -euo pipefail
N=$1; A="$(cat app-path.txt)"; B="$A/$N"
ldid -Sentitlements.plist "$B"
ldid -e "$B" > ent.txt
for k in com.apple.private.security.no-sandbox platform-application com.apple.private.security.storage.AppDataContainers; do grep -q "$k" ent.txt || { echo "::error::권한 없음 $k"; exit 1; }; done
otool -l "$B" | grep -A4 LC_BUILD_VERSION > ver.txt; cat ver.txt
grep -q "platform 3" ver.txt || { echo "::error::tvOS 바이너리가 아님"; exit 1; }
MIN=$(awk '/minos/{print $2}' ver.txt); python3 -c "import sys; sys.exit([int(x) for x in '$MIN'.split('.')] > [16, 6])" || { echo "::error::최소 tvOS $MIN 이 16.6 보다 높음"; exit 1; }
if otool -L "$B" | grep -iE "skia|/usr/local|@rpath"; then echo "::error::들어오면 안 되는 라이브러리"; exit 1; fi
rm -rf Payload "$N.tipa"; mkdir Payload; cp -R "$A" Payload/; zip -qry "$N.tipa" Payload
echo "ok $N.tipa 최소 tvOS $MIN"; ls -lh "$N.tipa"; shasum -a 256 "$N.tipa"
