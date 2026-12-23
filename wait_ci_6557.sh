#!/bin/bash
set -u
TOKEN=$(python3 -c "
import re
s=open('/root/.git-credentials').read().strip().splitlines()[0]
m=re.search(r'://[^:]+:([^@]+)@',s)
print(m.group(1) if m else '')
")
API=https://api.github.com/repos/omega111112/ant1
SHA=815c3e8
RUN=51240668510
LOG=/tmp/ant1_work/wait_ci_6557.log

log(){ echo "[$(date '+%m-%d %H:%M:%S')] $*" | tee -a "$LOG"; }

dispatch(){
  curl -s -o /dev/null -w "dispatch HTTP %{http_code}\n" -X POST \
    -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" \
    -H "Content-Type: application/json" -d '{"ref":"main"}' \
    "$API/actions/workflows/build.yml/dispatches"
  sleep 15
  RUN=$(curl -s -H "Authorization: Bearer $TOKEN" "$API/actions/runs?per_page=10" | python3 -c "
import sys,json
d=json.load(sys.stdin)
for r in d['workflow_runs']:
    if r['head_sha'].startswith('$SHA') and str(r['id']) != '$RUN':
        print(r['id']); break
")
  log "重新 dispatch, 新 run=$RUN"
}

deliver(){
  local aid
  aid=$(curl -s -H "Authorization: Bearer $TOKEN" "$API/actions/runs/$RUN/artifacts" | python3 -c "
import sys,json
d=json.load(sys.stdin)
print(d['artifacts'][0]['id'] if d.get('artifacts') else '')
")
  [ -z "$aid" ] && { log "未找到 artifact"; return 1; }
  curl -s -L -H "Authorization: Bearer $TOKEN" "$API/actions/artifacts/$aid/zip" -o /tmp/v6557_artifact.zip
  rm -rf /tmp/v6557_artifact && mkdir -p /tmp/v6557_artifact
  unzip -o -q /tmp/v6557_artifact.zip -d /tmp/v6557_artifact || return 1
  cp /tmp/v6557_artifact/AntForestPort-v3.4.0-ZhiYao-universal.dylib /workspace/AntForestPort-v6.5.57-universal.dylib
  cp /tmp/v6557_artifact/AntForestPort-v3.4.0-ZhiYao-arm64e.dylib /workspace/AntForestPort-v6.5.57-arm64e.dylib
  cp /tmp/v6557_artifact/AntForestPort-v3.4.0.dylib /workspace/AntForestPort-v6.5.57-main.dylib
  (cd /workspace && zip -q -j AntForestPort-v6.5.57-dylibs.zip AntForestPort-v6.5.57-universal.dylib AntForestPort-v6.5.57-arm64e.dylib AntForestPort-v6.5.57-main.dylib)
  log "产物已落盘:"
  ls -lh /workspace/AntForestPort-v6.5.57-* | tee -a "$LOG"
  file /workspace/AntForestPort-v6.5.57-universal.dylib /workspace/AntForestPort-v6.5.57-arm64e.dylib | tee -a "$LOG"
}

log "开始等待 v6.5.57 CI, run=$RUN"
for round in $(seq 1 12); do
  [ -z "$RUN" ] && dispatch
  log "=== 轮$round run=$RUN ==="
  for i in $(seq 1 55); do
    ST=$(curl -s -H "Authorization: Bearer $TOKEN" "$API/actions/runs/$RUN" | python3 -c "import sys,json;d=json.load(sys.stdin);print(d['status'],d.get('conclusion'))" 2>/dev/null)
    log "r${round}#${i} $ST"
    if [[ "$ST" == completed* ]]; then
      if [[ "$ST" == *success* ]]; then
        log "=== CI 成功 ==="
        deliver && { log "=== DELIVERED ==="; exit 0; }
        break
      else
        log "=== 本轮 $ST, 重新 dispatch ==="
        break
      fi
    fi
    sleep 20
  done
  dispatch
done
log "=== 12 轮后仍未成功 ==="
