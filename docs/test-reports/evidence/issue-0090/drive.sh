#!/bin/bash
# Issue #90 駆動証拠: 楽器なしトラックのクリップにピアノロールでノートを置くと
# 既定シンセが同じ操作単位で割り当たること、割り当て済みトラックは差し替わらない
# こと、Undo 1回で配置と割り当てが一緒に戻ることを Xvfb 実アプリで確認する。
# 使い方: bash drive.sh   （Xvfb :97 + lavapipe + xdotool + ffmpeg + python3/PIL が要る。
#   実ディスプレイ未検証）。判定結果は drive-output.txt に残し、最後に DRIVE OK を出す。
# 成否は保存されたプロジェクトファイル（GUI が編集のたびに書き戻す）の中身で判定する。
set -u
exec > >(tee "$(cd "$(dirname "$0")" && pwd)/drive-output.txt") 2>&1
export DISPLAY=:97
export VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../../../.." && pwd)"
DAW="$ROOT/target/debug/daw"
OUT="$HERE"
LIVE=/tmp/issue0090-project.json
cp "$OUT/project.seed.json" "$LIVE"
python3 - << 'PYEOF'
import math, struct, wave
w = wave.open("/tmp/issue0090-tone220.wav", "wb")
w.setnchannels(1); w.setsampwidth(2); w.setframerate(44100)
w.writeframes(b"".join(struct.pack("<h", int(12000*math.sin(2*math.pi*220*i/44100))) for i in range(44100)))
w.close()
PYEOF
Xvfb :97 -screen 0 960x540x24 > /tmp/issue0090-xvfb.txt 2>&1 &
XVFB_PID=$!
sleep 1
STUDIO_PROJECT_FILE="$LIVE" "$DAW" > "$OUT/gui-stdout.txt" 2> "$OUT/gui-stderr.txt" &
GUI_PID=$!
die() { echo "FAIL: $1"; kill $GUI_PID $XVFB_PID 2>/dev/null; exit 1; }
for i in $(seq 1 120); do grep -q "elements:" "$OUT/gui-stdout.txt" 2>/dev/null && break; sleep 0.5; done
shot() { ffmpeg -y -loglevel error -draw_mouse 0 -f x11grab -video_size 960x540 -i :97 -frames:v 1 "$OUT/$1"; }
for i in $(seq 1 60); do
  shot probe.png
  python3 -c "
from PIL import Image
import sys
im = Image.open('$OUT/probe.png').convert('RGB')
sys.exit(0 if im.getpixel((480, 270)) != (0, 0, 0) else 1)" && break
  sleep 0.5
done
rm -f "$OUT/probe.png"
focus_win() {
  local wid
  wid=$(xdotool search --name "^daw$" 2>/dev/null | head -1)
  [ -n "$wid" ] && xdotool windowfocus "$wid" 2>/dev/null
  xdotool mousemove 60 48; sleep 0.2; xdotool mousedown 1; sleep 0.3; xdotool mouseup 1; sleep 0.4
}
click_at() { xdotool mousemove "$1" "$2"; sleep 0.25; xdotool mousedown 1; sleep 0.3; xdotool mouseup 1; sleep 0.4; }
double_click_at() {
  xdotool mousemove "$1" "$2"; sleep 0.2
  xdotool mousedown 1; sleep 0.25; xdotool mouseup 1; sleep 0.05
  xdotool mousedown 1; sleep 0.25; xdotool mouseup 1; sleep 0.4
}
key() { xdotool keydown "$1"; sleep 0.35; xdotool keyup "$1"; sleep 0.6; }
count() { grep -c "$1" "$OUT/gui-stdout.txt"; }
wait_count() { # marker n
  for i in $(seq 1 30); do [ "$(count "$1")" -ge "$2" ] && return 0; sleep 0.4; done
  die "marker not reached: $1 x$2"
}
live_json() { python3 -c "import json;p=json.load(open('$LIVE'));print(json.dumps(p['tracks'][$1]['instrument']), len(p['tracks'][$1]['clips'][0]['notes']))"; }

focus_win
shot shot1-timeline.png
# 1) Keys（楽器なし）のクリップをダブルクリックで開く
for try in 1 2 3 4 5; do
  [ "$(count 'piano roll opened: clip 2')" -ge 1 ] && break
  focus_win; double_click_at 300 48
done
wait_count "piano roll opened: clip 2" 1
sleep 0.8
shot shot2-roll-open-none.png
# 2) 空きグリッドをクリックして配置
for try in 1 2 3 4 5; do
  [ "$(count 'after note add:')" -ge 1 ] && break
  click_at 275 252
done
wait_count "after note add:" 1
sleep 0.8
shot shot3-note-placed-synth.png
# 3) 再生（スペース）。追加操作なしで再生状態になる
for try in 1 2 3; do
  [ "$(count 'transport: playing')" -ge 1 ] && break
  key space
done
wait_count "transport: playing" 1
sleep 0.8
shot shot4-playing.png
key space   # 一時停止
# 4) Undo 1回で、ノートも自動割り当ても配置前に戻る
for try in 1 2 3; do
  [ "$(count 'after undo:')" -ge 1 ] && break
  xdotool keydown ctrl; sleep 0.2; xdotool keydown z; sleep 0.4; xdotool keyup z; sleep 0.2; xdotool keyup ctrl; sleep 0.6
done
wait_count "after undo:" 1
sleep 0.6
shot shot5-after-undo.png
cp "$LIVE" "$OUT/project-after-undo.json"
# 5) もう一度置く（Redo ではなく再配置）。Keys に再び既定シンセが付く
for try in 1 2 3 4 5; do
  [ "$(count 'after note add:')" -ge 2 ] && break
  click_at 275 252
done
wait_count "after note add:" 2
cp "$LIVE" "$OUT/project-keys-placed.json"
# 6) Pad（サンプラー割り当て済み）のクリップを開いて置く。差し替わらない
key Escape
wait_count "piano roll: closed" 1
shot shot6-timeline-again.png
wait_count "piano roll opened: clip 2" 1   # Keys を開いた記録（1回目）を残したまま次へ進む
for try in 1 2 3 4 5; do
  [ "$(count 'piano roll opened: clip 4')" -ge 1 ] && break
  focus_win; double_click_at 300 96
done
wait_count "piano roll opened: clip 4" 1
sleep 0.8
shot shot7-pad-roll-open.png
for try in 1 2 3 4 5; do
  [ "$(count 'after note add:')" -ge 3 ] && break
  click_at 275 252
done
wait_count "after note add:" 3 
sleep 0.8
shot shot8-pad-note-placed.png
cp "$LIVE" "$OUT/project-pad-placed.json"

check() { # 説明 実測 期待
  if [ "$2" = "$3" ]; then echo "PASS: $1 ($2)"; else die "$1: got $2, want $3"; fi
}
KEYS_UNDO=$(python3 -c "import json;p=json.load(open('$OUT/project-after-undo.json'));t=p['tracks'][0];print(json.dumps(t['instrument']), len(t['clips'][0]['notes']))")
check "Undo 1回で Keys の楽器とノートが配置前に戻る" "$KEYS_UNDO" "null 0"
KEYS_PLACED=$(python3 -c "import json;p=json.load(open('$OUT/project-keys-placed.json'));t=p['tracks'][0];print(t['instrument']['type'], t['instrument']['waveform'], len(t['clips'][0]['notes']))")
check "楽器なしの Keys にノートを置くと既定シンセが付く（ダンプ）" "$KEYS_PLACED" "synth triangle 1"
PAD=$(python3 -c "import json;p=json.load(open('$OUT/project-pad-placed.json'));t=p['tracks'][1];print(t['instrument']['type'], t['instrument']['source'], len(t['clips'][0]['notes']))")
check "割り当て済みの Pad は差し替わらない" "$PAD" "sampler /tmp/issue0090-tone220.wav 1"
check "GUI 標準出力のダンプにも synth が現れる" "$(grep -c '"type": "synth"' "$OUT/gui-stdout.txt" | awk '{print ($1>=1)?"yes":"no"}')" "yes"
echo "DRIVE OK"
kill $GUI_PID $XVFB_PID 2>/dev/null
