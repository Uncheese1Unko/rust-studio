# #88 スクリプトプレビューの再読み込みとエラー表示

対象: 動画エディタ。ベースの main: `b2f31a4`。

## 受け入れ条件

- 同じ Lua プレビューを続けて表示する場合、最後に成功したフレームを再利用し、Lua の再読み込み・PNG の再デコードを行わない。成功結果は1件だけ保持。素材・スクリプト・無効設定のファイル属性、クリップの実行入力、出力の有無を確認する。ファイルの属性を信頼できない場合は通常経路を使う。外部モジュールや画像に依存し得る AviUtl 互換スクリプトと書き出しは、この早期判定の対象外。
- キャッシュを再計算するときは、同じパスの素材が差し替わっても古い結果を返さないよう、素材のピクセル内容も出力キーに含める。
- ベースフレームが得られない場合は、適用済み画像と前のクリップのエラーを一緒に消す。GUI のラベルが参照するプレビュー状態を回帰テストで確認。表示専用の状態なのでプロジェクト JSON は変更しない。

## TDD の記録

- `preview_cache_hit_skips_render_and_revalidates_inputs`: 再利用なしでは2回目の読み込み・描画経路に入り、`cache hit rendered again` で失敗。修正後は再利用し、時刻・素材・スクリプト・無効設定・出力削除で失効する。
- `missing_script_preview_input_clears_stale_frame_and_error`: 従来どおりフレームだけ消す状態では `preview.error.is_none()` が失敗。修正後に合格。
- `rendered_script_frame_changes_when_same_path_pixels_change`: 旧方式と同様に素材をパスで区別した比較実験では、差し替え後も出力パスが同じで失敗。内容をキーに含めて合格。

## 検証

- Rust 1.92.0: `cargo test --locked --workspace` が551件合格（動画エディタ113件、変更前110件）。`cargo fmt --all --check` と `git diff --check` が合格。
- この環境で `scripts/verify.sh` は Clippy で停止。変更前の `b2f31a4` でも同じ `needless_range_loop` 2件（`aviutl.rs:745,1095`）を再現。ベースの GitHub CI は緑。作業ブランチのコミット `f234e51` でも [GitHub CI](https://github.com/Uncheese1Unko/rust-studio/actions/runs/49276452037) が成功。
- 実アプリを Xvfb + lavapipe で起動。0 ms では悪意のないテスト用 Lua が意図どおりエラー表示を出すことを [画面](evidence/issue-0088/before.png) で確認。ルーラーをクリックして 5000 ms に移動し、素材のないクリップに切り替わると、前のエラーが消えて通常のスクリプト名に戻ることを [画面](evidence/issue-0088/missing.png) で確認。物理ディスプレイ／Windows は未検証。
- 独立レビュー未実施。作業ブランチに push 済み。マージ・イシューの close は行っていない。
