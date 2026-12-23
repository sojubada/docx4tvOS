#!/bin/bash
# go.sh "메시지" runtime device release note ext...
m=$1; rt=$2; dev=$3; rel=$4; note=$5; shift 5
for e in "$@"; do cd /home/claude/${e}4tvos; git add -A; git commit -qm "$m" ; git push -q origin main 2>&1 | grep -v '^remote' ; R=repos/sojubada/${e}4tvOS/actions
gh api "$R/runs?per_page=5" --jq '.workflow_runs[]|select(.status!="completed")|.id' | while read i; do gh api -X POST $R/runs/$i/cancel >/dev/null; done; sleep 2
gh api -X POST $R/workflows/build.yml/dispatches -f ref=main -f "inputs[sim]=${SIM:-true}" -f "inputs[device]=$dev" -f "inputs[runtime]=$rt" -f "inputs[release]=$rel" -f "inputs[note]=$note" -f "inputs[only]=${ONLY:-}" && echo "$e ok"; done
