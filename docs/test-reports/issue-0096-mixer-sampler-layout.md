# 試験レポート #96 ミキサー下部とサンプラーの重なり

実施日 2026-12-15。ベース `0398d8e`。Windows、Rust 1.92.0。

## 再現条件

[#94 の画面](evidence/issue-0094/shot2-final.png) と同じ 960×540、1 トラック、音色なし、Delay と EQ の 2 スロットで EQ を選択。左上原点で各背景は x=8〜952、y は COLOR 244〜316、TONES 328〜374、EFFECTS 386〜500。各パネルのラベル中心から 8 px 上が背景上端となる。

FX のスライダーは x=190〜510、y=440〜454、462〜476、484〜498。従来の SAMPLER は見出しの中心が y=440、説明が y=459、鍵盤が x=25.5〜412.5、y=471〜505。2、3 行目と鍵盤が交差する。もう 1 トラック足すと上のパネル群は 84 px 下がり、TONES も重なる。

## TDD の記録

描画前の矩形計算を従来の式のまま切り出し、SAMPLER は見出しの 8 px 上から下端までを領域とした。修正前の `cargo test -p daw --bin daw panels::tests` は次のとおり。1280×720 の `taller_window_keeps_sampler_at_bottom` はこの時点でも合格。

```text
panels::tests::default_window_shows_sampler_and_all_fx_rows
EFFECTS Rect { x: 8.0, y: 386.0, w: 944.0, h: 114.0 } overlaps SAMPLER Rect { x: 8.0, y: 432.0, w: 944.0, h: 108.0 }
panels::tests::extra_tracks_and_wrapped_chips_do_not_cover_sampler
TONES Rect { x: 8.0, y: 412.0, w: 944.0, h: 72.0 } overlaps SAMPLER Rect { x: 8.0, y: 432.0, w: 944.0, h: 108.0 }
test result: FAILED. 1 passed; 2 failed; 0 ignored; 0 measured; 209 filtered out
```

### オフスクリーン描画で見つけた問題

最初の描画ではパネルの分離後に説明文とピッチ表示が消えた。後述の 3 枚で説明文とピッチの領域を調べ、各領域に文字色の画素があることを期待したところ、以下のとおり失敗した。赤成分が 226 未満の画素を数えた。範囲は左上 (x, y) と幅で表し、高さはすべて 16 px。960×540 は (594, 244) 幅 160 と (443, 299) 幅 192、1280×720 は再生ヘッドを避けた (145, 631) 幅 150 と (145, 696) 幅 100 を使った。

```text
eq caption=0 pitch=0
delay caption=0 pitch=0
tall caption=0 pitch=0
```

nannou 0.19 はクリップ矩形の下端を wgpu の上端として渡していた。クリップ矩形だけ Y を反転した後、同じ領域に文字が戻った。目視でも確認した。

```text
eq caption=297 pitch=301
delay caption=297 pitch=301
tall caption=316 pitch=123
```

## 検証結果

- `cargo test -p daw --bin daw panels::tests` は 3 件合格。4 パネルの全組み合わせと鍵盤の収まりを検査。960×540 では EQ、Delay、Reverb、未選択を確認。1280×720 では 2 トラックで下端配置を確認。2 トラック、音色 20 件、FX 12 スロットでは幅 960、800、640 px で非交差を確認した。
- 960×540 の [EQ](evidence/issue-0096/eq.png) と [Delay](evidence/issue-0096/delay.png) では COLOR が x=8〜312、SAMPLER が x=324〜952、どちらも y=244〜316。鍵盤とラベルが分かれ、FX の 3 行がすべて見える。[1280×720 の Delay](evidence/issue-0096/tall.png) では従来の下端位置に鍵盤がある。
- 画像は Windows 上の **オフスクリーン描画**。一時ビルドで DAW のデモプロジェクトを使い、`handle_fx_hit` で Delay、EQ を追加し、EQ をバイパスしてスロットを切り替えた。ウィンドウ作成とフレーム入出力を差し替え、`view` の描画命令を nannou の `render_to_texture` で DX12 テクスチャに描画した。論理 1 px に対して画像 1 px。プロジェクトの変更経路とヒットテストには変更なし。
- **未検証** は実ウィンドウ、DPI 変更、実マウス・キー入力、HTTP API の照合。Windows の画面操作ヘルパーは起動時にタイムアウトし、検証用ウィンドウも DX12 で `Invalid surface` となった。API に表示座標は含まれない。
- 横にも下にも余裕がないときは [ADR-0027](../adr/0027-mixer-sampler-layout.md) どおり下に積む。パネルの画面外への見切れや、全高にわたる既存の再生ヘッド線は今回の対象外。

## Windows の品質ゲート

`C:\Users\cajon\.cargo\bin\cargo.exe` を使用。ローカルの失敗は対象外のため変更していない。

| コマンド | 結果 |
|---|---|
| `cargo fmt --check` | 合格 |
| `cargo clippy --workspace --all-targets -- -D warnings` | 変更前後とも `crates/studio-scripts/src/aviutl.rs` 745、1095 行の `needless_range_loop` で停止 |
| `cargo clippy -p daw --all-targets -- -D warnings` | 未変更の `apps/daw/src/edit.rs` 711 行の `manual_range_contains` で停止 |
| `cargo test --workspace --no-fail-fast` | 543 件合格、11 件失敗、無視 0 件。DAW 本体は 205 件合格、7 件失敗 |

変更前の `cargo test --workspace` は DAW で停止したため、残りは `cargo test --workspace --exclude daw --no-fail-fast` で実行した。合計 540 件合格、11 件失敗。変更後の失敗とテスト名を照合して差分なし。内訳は以下のとおり。

- `separation` 3 件。テスト用の `/bin/true` が存在しない 2 件と、`/work/session.stems` の Windows パスとの差が 1 件。
- `plugin` 4 件。テスト用プラグインのロードで `LoadLibraryExW failed`。
- `studio-scripts` 4 件。テキスト描画用のフォントを検出できず失敗。

[作業ブランチの GitHub Actions](https://github.com/Uncheese1Unko/rust-studio/actions/workflows/ci.yml?query=branch%3Awork%2Fissue-96) は Ubuntu 上で fmt、Clippy、全テストを実行する。

## コードレビュー

独立した `code-reviewer` が `0398d8e` からのステージ済み差分を確認し、初回で **APPROVE**。修正必須の指摘なし。追加 3 件と描画画像 3 枚を確認し、全件再実行でも 543 件合格、11 件失敗だった。実ウィンドウでの確認と push 後の CI はレビュー時点で未実施。

## GitHub Actions

実装コミット [f78b671](https://github.com/Uncheese1Unko/rust-studio/commit/f78b6710c27a806e1a4de0c8aff6976cdb5cf6ab) の [CI #177](https://github.com/Uncheese1Unko/rust-studio/actions/runs/49457592864) は Ubuntu 上で成功した。`cargo fmt --check`、`cargo clippy --workspace --all-targets -- -D warnings`、`cargo test --workspace` がすべて合格。[verify ジョブ](https://github.com/Uncheese1Unko/rust-studio/actions/runs/49457592864/job/152246385450) のテスト結果を合計し、追加 3 件を含む **554 件合格、失敗 0 件、無視 0 件** を確認した。
