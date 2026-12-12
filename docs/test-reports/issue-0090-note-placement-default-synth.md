# 試験レポート: #90 ピアノロールで新規トラックにノートを置いても音が出ない

対象 PBI: #90「ピアノロールで新規トラックにノートを置いても、楽器を割り当てるまで無音になる」
実施日: 2026-12-10〜12-12
ベース: `2e02115`

根本原因は、GUI で追加したトラックが `instrument: None` で作られ、ピアノロールのノート追加（`Command::AddNote`）が楽器に触れないため、`render_mix` がそのノートを鳴らさなかったこと（#89 と同じ「楽器なし＝無音」の規則。#89 は MIDI 取り込み経路だけを扱った）。

## 実装内容

- `crates/studio-core/src/history.rs`: `History::apply_group` を追加。複数コマンドを1つの操作単位として原子的に適用し、全部成功したら適用前の状態を1件だけ undo スタックへ積む（Undo 1回で全部戻る）。どれか1つでも失敗したら状態も履歴も一切変えない（先に適用したコマンドも巻き戻す）。
- `apps/daw/src/main.rs`: `apply_note_placement` を追加し、ピアノロールのノート配置経路（`handle_roll_pointer`）を差し替えた。配置先トラックの実効楽器（音色割り当て込み、ADR-0018）が無ければ、既定シンセ（ADR-0022）の `SetTrackInstrument` を `AddNote` と同じ操作単位で先に適用する。割り当て済みのトラックは差し替えない。配置が弾かれたときは割り当ても残らない。
- テスト追加：studio-core に2件（`apply_group_is_a_single_undo_step`、`apply_group_failure_changes_neither_state_nor_history`）、daw に5件（下記）。

## 判断

ノート配置と自動割り当てを1つの Undo 単位にする判断は **ADR-0026** に記録した。方針は Issue 本文の推奨（ジェスチャ適用時に同じ操作単位で先に適用する）に沿う。

## 受け入れ条件ごとの結果

| # | 受け入れ条件 | 結果 | 根拠 |
|---|---|---|---|
| 1 | 楽器のないトラックのクリップにピアノロールでノートを置くと、追加操作なしに再生で音が鳴る | ✅（単体テスト）／⚠️（実アプリ駆動は未実施） | `placing_a_note_on_an_instrumentless_track_assigns_the_default_synth`：配置後に `render_mix` のピーク > 0.1 を確認。実アプリ駆動は下記「駆動について」のとおり環境不足で未実施 |
| 2 | 自動割り当てがプロジェクトの状態ダンプに現れる（`instrument` が既定シンセになる） | ✅ | 同テストで `dump_json()` に `"synth"` が含まれることを確認 |
| 3 | ノート追加の Undo が不自然に分かれない | ✅ | `note_placement_and_default_synth_undo_as_one_step`：Undo 1回で配置前（楽器なし・ノートなし）に完全に戻り、Redo 1回で両方戻る。`apply_group_is_a_single_undo_step` でも担保 |
| 4 | 既に楽器や音色が割り当て済みのトラックでは、ノートを置いても楽器が勝手に差し替わらない | ✅ | `placing_a_note_keeps_an_already_assigned_instrument`、`placing_a_note_keeps_a_tone_assigned_track`。配置失敗時に割り当てが残らないことも `rejected_note_placement_does_not_assign_an_instrument` と `apply_group_failure_changes_neither_state_nor_history` で確認 |

## TDD の記録

- red：`evidence/issue-0090/red-daw.txt` — `placing_a_note_on_an_instrumentless_track_assigns_the_default_synth` が FAILED（他4件は既存挙動のガードで合格）。`red-core.txt` は `apply_group` 追加前のコンパイル記録。
- green：`evidence/issue-0090/green-core.txt`（history_tests 13件合格）、`green-daw.txt`（daw 209件＝plugin系12件＋それ以外197件、全て合格。2026-12-12 に監督が再実行して確認。plugin 系は約24秒かかるため分割実行した）。

## 駆動について（未実施の明記）

受け入れ条件1の確認方法は「Xvfb 実アプリ駆動」だったが、この実行環境では GUI を起動できなかった（`evidence/issue-0090/drive-output.txt` に事実を記録）。

- `xdotool` が無く、パッケージも取得できない。
- lavapipe（`lvp_icd.json`）が無く、Xvfb 上で `target/debug/daw` を起動すると wgpu のアダプタ不在（`NoAvailableAdapter`）で落ちる。

駆動スクリプト `drive.sh`（手順と、保存済みプロジェクトファイルで判定するアサーション）は書いてあるが一度も実行していない。画面表示（見出しの `instrument: synth (triangle)`、再生の進行）と、実際の GUI ジェスチャが `apply_note_placement` と同じ経路を通ることは未検証。xdotool と lavapipe（mesa-vulkan-drivers）が使える環境で `bash drive.sh` を実行し、`drive-output.txt` を `DRIVE OK` のログで置き換えること。

## 残件

- 実アプリ駆動の実施（上記環境が用意でき次第）。
- 独立レビュー（別セッション）での APPROVE 取得。実装セッションが途中で終了したため、本レポートと証拠の仕上げは監督が行った。レビューは未実施。
