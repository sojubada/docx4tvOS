#!/bin/bash
# ci.sh ext : 상태 / 끝났으면 요점과 결과물 받기
n=$1; R=repos/sojubada/${n}4tvOS/actions
read id st co < <(gh api "$R/runs?per_page=1" --jq '.workflow_runs[0]|"\(.id) \(.status) \(.conclusion)"')
echo "== $n $id $st $co"
if [ "$st" = completed ]; then
  for j in $(gh api $R/runs/$id/jobs --jq '.jobs[]|select(.conclusion!="skipped")|.id'); do gh api $R/jobs/$j/logs 2>/dev/null | cut -c30- | grep -E "error:|FAIL|Error|Undefined|PASS \[|PASS 저장|ok .*tipa|warning: var|::error" | grep -v "^##" | awk '!s[$0]++' | cut -c1-400 | head -${2:-70}; done
  D=/tmp/ci/$n; rm -rf $D; mkdir -p $D
  gh api $R/runs/$id/artifacts --jq '.artifacts[]|"\(.id) \(.name)"' | while read a m; do gh api $R/artifacts/$a/zip > $D/$m.zip; unzip -qo $D/$m.zip -d $D/$m; done
  ls $D/sim/out 2>/dev/null | tr '\n' ' '
fi
