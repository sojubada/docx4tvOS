#!/usr/bin/env bash
# 세 앱이 같이 쓰는 코드(Shared 등)의 원본은 docx4tvOS 저장소다. 고친 뒤 옆 저장소에 그대로 복사한다.
set -euo pipefail
cd "$(dirname "$0")/.."
for r in xlsx4tvos pptx4tvos; do
  [ -d "../$r/.git" ] || { echo "없음: ../$r"; continue; }
  for d in Shared Tests/zlib tools/ci; do
    [ -d "$d" ] || continue
    rm -rf "../$r/$d"; mkdir -p "$(dirname "../$r/$d")"; cp -R "$d" "../$r/$d"
  done
  cp Package.swift "../$r/Package.swift"; cp .gitignore "../$r/.gitignore" 2>/dev/null || true
done
