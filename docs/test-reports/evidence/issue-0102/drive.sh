#!/usr/bin/env bash
# Issue #102 駆動確認: MCP で作ったプロジェクトファイルを studio-api が読み込み、
# GET /project がファイル内容と一致することを確かめる。
# 使い方: docs/test-reports/evidence/issue-0102/drive.sh（リポジトリ直下から）
set -euo pipefail
cd "$(dirname "$0")/../../../.."
cargo build -q -p studio-api -p studio-mcp
T=$(mktemp -d); F=$T/project.json; PORT=17902
mcp() { printf '%s\n' "$@" | target/debug/studio-mcp --project-file "$F" >/dev/null; }
call() { echo "{\"jsonrpc\":\"2.0\",\"id\":$1,\"method\":\"tools/call\",\"params\":{\"name\":\"$2\",\"arguments\":$3}}"; }

echo "== 1. MCP でファイルを作る（トラック・クリップ・ノート・Sampler 音色・割り当て）"
mcp "$(call 1 add_track '{"name":"Melody","kind":"audio"}')" \
    "$(call 2 add_clip '{"track_id":1,"name":"m","start_ms":0,"duration_ms":2000,"source":"stem.wav"}')" \
    "$(call 3 add_note '{"clip_id":2,"pitch":60,"start_ms":0,"duration_ms":500,"velocity":100}')" \
    "$(call 4 add_tone '{"name":"stem tone","instrument":{"type":"sampler","source":"stem.wav","root_note":60}}')" \
    "$(call 5 set_track_tone '{"track_id":1,"tone_id":3}')"
BEFORE=$(sha256sum "$F")
python3 -c "import json;d=json.load(open('$F'));print({k:(len(v) if isinstance(v,list) else v) for k,v in d.items()})"
python3 -c "import json;d=json.load(open('$F'));t=d['tracks'][0];c=t['clips'][0];print('track.tone_id =',t.get('tone_id'),'notes =',len(c.get('notes',[])),'tones =',[x['instrument'] for x in d['tones']])"

echo "== 2. --project-file 付きで起動し GET /project を取る"
target/debug/studio-api 127.0.0.1:$PORT --project-file "$F" >"$T/api.out" 2>&1 &
PID=$!; trap 'kill $PID 2>/dev/null || true' EXIT
for _ in $(seq 50); do curl -sf localhost:$PORT/project >"$T/dump.json" && break; sleep 0.1; done
python3 -c "import json,sys;a=json.load(open('$F'));b=json.load(open('$T/dump.json'));assert a==b,'MISMATCH';print('GET /project == file: OK')"

echo "== 3. コマンド適用 → API のダンプは変わるが、ファイルは変わらない（メモリ内のみ）"
curl -s -XPOST localhost:$PORT/commands -d '{"type":"add_track","name":"V1","kind":"video"}'; echo
curl -s localhost:$PORT/project | python3 -c "import json,sys;print('tracks in API:',len(json.load(sys.stdin)['tracks']))"
[ "$BEFORE" = "$(sha256sum "$F")" ] && echo "file unchanged: OK"

echo "== 4. ファイル未指定は空のプロジェクト"
kill $PID; wait $PID 2>/dev/null || true
target/debug/studio-api 127.0.0.1:$PORT >/dev/null 2>&1 & PID=$!
for _ in $(seq 50); do curl -sf localhost:$PORT/project >"$T/empty.json" && break; sleep 0.1; done
python3 -c "import json;d=json.load(open('$T/empty.json'));assert d['name']=='untitled' and d['tracks']==[];print('no flag -> empty untitled: OK')"
kill $PID; wait $PID 2>/dev/null || true

echo "== 5. 存在しない／壊れたファイルはエラー終了（空で始めない）"
set +e
target/debug/studio-api 127.0.0.1:$PORT --project-file "$T/nope.json"; echo "missing -> exit $?"
echo '{ bad' >"$T/bad.json"; target/debug/studio-api 127.0.0.1:$PORT --project-file "$T/bad.json"; echo "broken -> exit $?"
target/debug/studio-api --project-file; echo "no arg -> exit $?"
