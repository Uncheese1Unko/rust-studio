# 試験レポート: #102 studio-api がプロジェクトファイルを読み込めるようにする

対象 PBI: #102「studio-api がプロジェクトファイルを読み込めるようにする」（EPIC #97）
実施日: 2026-12-10
ベース: `e313559`

根本原因は、studio-api がプロジェクトファイルの読み込みを持たず、`main.rs` が `ApiState::new(Project::new("untitled"))` 固定で空から始まっていたこと。ADR-0010 の共有ファイル方式は GUI と MCP だけが対象で、API は対象外だった。`--project-file <path>` を足し、起動時にファイルを読み込んで `GET /project` で返すようにした。

## 実装内容

- `crates/studio-api/src/lib.rs`: `ApiState::from_project_file(path)` を追加。`Project::load_from_path(path).map(Self::new)` で、失敗時は `Err(PersistenceError)` を返し空プロジェクトに黙ってフォールバックしない。読み込み状態は `History::new` を通るので履歴は空から始まる。`handle_request` は無変更。
- `crates/studio-api/src/main.rs`: `--project-file <path>` を引数から取り除き、残りの先頭を addr とする（addr との順序は問わない）。読み込み失敗は stderr に出して終了コード 1、path 欠落は終了コード 2。未指定は従来どおり空の `untitled`。
- `crates/studio-api/tests/api_tests.rs`: テスト3件を追加。

## 判断

永続化方針（受け入れ条件3）は **ADR-0025** に記録した。

- 起動時に1回だけ読み込むスナップショット。ファイル変更は監視しない。
- コマンド適用後の状態はメモリ内のみ。ファイルへ書き戻さない（読み込み専用）。オーナーが 2026-12-10 に確定。
- MCP（変更のたびに保存、ADR-0010）とは非対称。MCP が後からファイルを更新しても API の `GET /project` には反映されない。

レビュー指摘1・2への対応はこの ADR と本レポートで行った。

## 受け入れ条件ごとの結果

| # | 受け入れ条件 | 結果 | 根拠 |
|---|---|---|---|
| 1 | `--project-file <path>` で指定でき、`GET /project` がファイルの状態（トラック、ノート、音色、割り当て）を返す | ✅ | 駆動: `evidence/issue-0102/drive-output.txt` ステップ1〜2。MCP でトラック・ノート・Sampler 音色・割り当て（`tone_id = 3`、`notes = 1`、`tones = [sampler]`）入りのファイルを作り、`--project-file` 付きで起動した `GET /project` がファイルと一致（`GET /project == file: OK`）。自動テスト: `from_project_file_serves_the_saved_state`（`GET /project` のダンプが `project.dump_json()` と一致）。ただし自動テストのファイルは `AddTrack` 1件のみで、ノート・音色・割り当ては駆動確認でのみ確認した（`Project` 全体のシリアライズ往復のため回帰の危険は低い） |
| 2 | ファイル未指定時は従来どおり空から始まる | ✅ | 駆動ステップ4（`no flag -> empty untitled: OK`）。既存の `ApiState::new` を使う12件のテストが変更後も通過 |
| 3 | 永続化方針が明示され、試験レポートに記録される | ✅ | ADR-0025（読み込み専用、MCP と非対称）と本レポート。挙動の裏付け: 駆動ステップ3（コマンド適用後、API は `tracks in API: 2` に変わるがファイルは `file unchanged: OK`）、自動テスト `from_project_file_does_not_write_back_after_commands`（ファイル内容の不変のみ確認。mtime や `.tmp` の残存は見ていない） |

エラー系（受け入れ条件には明記されていない振る舞い）: 存在しない／壊れたファイルは `Err` を返し、壊れたファイルには触れない（`from_project_file_rejects_missing_and_broken_files`）。バイナリは終了コード 1（存在しない、壊れている）と 2（path 欠落）で終わる（駆動ステップ5）。**CLI 引数解析と終了コードには自動テストがなく、駆動確認のみ**（レビュー指摘3、任意項目として今回は対象外）。

「画面で観測できる受け入れ条件」はない（HTTP API のみ）。観測は API のダンプで行った。

## TDD の記録（red）

**元の red 出力は保存されていない。** 実装時に落ちるのを見た記録を当時のセッションで残さなかったため、以下は**事後取得**である。

base コミット `e313559` の scratch worktree（作業ツリーとは別、取得後に削除）に、新規テスト（`tests/api_tests.rs`）だけを適用して `cargo test -p studio-api --test api_tests` を実行した。出力全文は `evidence/issue-0102/red-posthoc.txt`。

- 結果: コンパイル失敗（終了コード 101）。`error[E0599]: no associated function or constant named 'from_project_file' found for struct 'ApiState'` が4箇所（3テストの呼び出し位置。`from_project_file_rejects_missing_and_broken_files` は2回呼ぶ）。`error: could not compile 'studio-api' (test "api_tests") due to 4 previous errors`。
- 対象の3テスト: `from_project_file_serves_the_saved_state`、`from_project_file_does_not_write_back_after_commands`、`from_project_file_rejects_missing_and_broken_files`。いずれも `ApiState::from_project_file` が未定義で、期待した理由（機能がない）で落ちる。
- 限界: テストファイルは全体が1つのコンパイル単位なので、個々のテストが実行時に落ちる形の red ではなく、コンパイルエラーという形の red である。読み込み専用（書き戻さない）の assert が実行時に意味のある失敗をするかは、この取得では確かめていない。

## テスト実行結果

- `cargo test -p studio-api`: 通過。`tests/api_tests.rs` は **15件**（既存12件＋新規3件）、失敗0。lib・bin・doc-tests は0件。
- `cargo clippy -p studio-api --all-targets`: 警告なし。
- `cargo fmt -p studio-api -- --check`: 差分なし。
- ワークスペース全体の `cargo test` はこのコミットでは実行していない（変更は studio-api のみで、他クレートが参照するのは公開 API への `pub fn` 1つの追加のみ）。CI で確認する。

## 独立レビュー

レビュー全文: ブランチ外のセッションによるレビュー（`issue102-review.md`）。

- ラウンド1: **条件付き APPROVE**。実装は正しく小さく既存設計に沿う（ADR-0004 の単一経路、ADR-0008 の std のみを崩さない）、ブロッカーなし。ハーネス規約として次を条件に指摘された。
  - 指摘1（中）: 永続化方針の判断が ADR にも試験レポートにもなく、`lib.rs` の doc コメントが存在しないレポートを指し「未決」と書いている。→ **対応済み**: ADR-0025 を足し（読み込み専用で確定、MCP と非対称）、コメントを ADR-0025 とレポートへの参照に改めた（コメント以外のコードは変更なし）。本レポートを作成し、`docs/log.md` と各 `index.md` を更新した。
  - 指摘2（低〜中）: `--project-file` の仕様（起動時1回のスナップショット、変更監視なし、MCP の更新は反映されない）が ADR にない。→ **対応済み**: ADR-0025 に明記した。
- 指摘3〜5（CLI 引数解析の自動テスト、読み込み専用テストの強化、一時ファイル／ポート固定）は任意項目で、今回は対象外。未対応のまま残っている。
- 今回の追加変更（ADR・レポート・`lib.rs` のコメント文言）に対する再レビューは受けていない。

## Definition of Done チェック

- [x] 受け入れ条件を、書いてある確認方法で確かめた（駆動確認＋自動テスト）
- [~] TDD: red は事後取得（元の記録は保存されていない。上記）
- [x] `cargo test -p studio-api` 緑（15件）。ワークスペース全体は CI で確認
- [x] 画面観測の条件はなし。API のダンプで観測できる
- [~] 独立レビュー: 条件付き APPROVE（指摘1・2対応済み、3〜5は任意で未対応）。対応後の再レビューは未実施
- [ ] CI 緑（push 後に確認）
- [x] ADR-0025 を同じコミットで追加
- [x] 試験レポートと証拠を配置
- [ ] Issue のクローズ（今回の作業の対象外。CI 確認とレビュー確認のあとに行う）
