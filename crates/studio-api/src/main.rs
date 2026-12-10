//! studio-api バイナリ: HTTP/JSON API サーバー（Issue #4）。
//!
//! 使い方: `studio-api [addr] [--project-file <path>]`（addr の既定は
//! `127.0.0.1:17890`）。`--project-file` を付けると、起動時にそのファイル
//! （ADR-0010 のプロジェクトファイル）を読み込む（Issue #102）。読み込み
//! 専用で、ファイルへは書き戻さない。読めなければエラー終了する。
//! 付けなければ従来どおり空のプロジェクトから始まる。
//! ローカルでの検証と computer use テストのための独立プロセス。
//! ロジックはすべてライブラリ（`studio_api`）と studio-core 側にある。

use studio_api::ApiState;
use studio_core::Project;

fn main() -> std::io::Result<()> {
    let mut args: Vec<String> = std::env::args().skip(1).collect();
    let project_file = match args.iter().position(|a| a == "--project-file") {
        Some(i) => {
            if i + 1 >= args.len() {
                eprintln!("error: --project-file requires a path argument");
                std::process::exit(2);
            }
            let path = std::path::PathBuf::from(args.remove(i + 1));
            args.remove(i);
            Some(path)
        }
        None => None,
    };
    let addr = args
        .first()
        .cloned()
        .unwrap_or_else(|| "127.0.0.1:17890".to_string());
    let state = match &project_file {
        Some(path) => match ApiState::from_project_file(path) {
            Ok(state) => state,
            Err(e) => {
                eprintln!("error: cannot load project file {}: {e}", path.display());
                std::process::exit(1);
            }
        },
        None => ApiState::new(Project::new("untitled")),
    };
    let listener = std::net::TcpListener::bind(&addr)?;
    println!("studio-api listening on http://{addr}");
    studio_api::serve(listener, state)
}
