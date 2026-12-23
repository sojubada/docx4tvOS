#!/usr/bin/env bash
# 앱을 짓는다: build.sh sim|device 앱이름.  .app 경로를 app-path.txt 에 남긴다.
set -euo pipefail
KIND=$1; NAME=$2
if [ "$KIND" = sim ]; then SDK=appletvsimulator; ARCH=$(uname -m); DEST='generic/platform=tvOS Simulator'; else SDK=appletvos; ARCH=arm64; DEST='generic/platform=tvOS'; fi
bash tools/ci/fetch-fonts.sh Fonts > /dev/null
[ -x tools/engine.sh ] && bash tools/engine.sh "$KIND"
xcodegen generate -q
xcodebuild -project "$NAME.xcodeproj" -scheme "$NAME" -configuration Release -sdk "$SDK" -destination "$DEST" -derivedDataPath "build-$KIND" \
  ARCHS=$ARCH ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build > build.log 2>&1 || {
    grep -E "error:|Undefined symbol|ld: " build.log | sort -u | head -60; tail -15 build.log; exit 1; }
grep -E "\.swift:.*warning:" build.log | sort -u | head -20 || true
find "build-$KIND/Build/Products/Release-$SDK" -maxdepth 1 -name '*.app' | head -1 > app-path.txt
A="$(cat app-path.txt)"; [ -n "$A" ]
N=$(find "$A/Fonts" -name '*.?tf' | wc -l | tr -d ' '); [ "$N" -ge 4 ] || { echo "::error::번들 글꼴 없음"; exit 1; }
[ -f "$A/Assets.car" ] || { echo "::error::앱 아이콘 없음"; exit 1; }
[ -d "$A/icons" ] || { echo "::error::도구 아이콘 없음"; exit 1; }
