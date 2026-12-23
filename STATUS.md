# CheckSSD STATUS

## 概要
- SSD 上のファイルを全読み込みして、読み取りエラーと 2 回読みのハッシュ不一致を数える macOS SwiftUI アプリ。詳細は README.md / DESIGN.md。
- バージョン: 0.2.0 (build 2)。Swift 6.2.3 / Xcode、SwiftPM。pixi は使っていない。
- ビルド: `swift build`、テスト: `swift test`(swift-testing 10 件、約 0.02 秒)。アプリ: `Scripts/build-icon.sh` → `Scripts/package-app.sh` で `dist/CheckSSD.app`。
- 既存の `.build/` は旧パス `~/SwiftProjects/CheckSSD` で作られたもので、そのままではビルドが失敗する(PCH のパス不一致)。消すか `--scratch-path` で別の場所に作る。

## 2026-12-23 点検と修正(未コミット)
- 点検: pr-review-toolkit の code-reviewer / silent-failure-hunter / type-design-analyzer で全ソースを点検し、14 件の指摘を確かめた。ユーザーの指示で全件修正した(実装は Sonnet、レビューは Opus と /ponytail-review)。
- 主な修正:
  - `F_NOCACHE` でページキャッシュを避ける。
  - iCloud の dataless ファイルはスキップし、ダウンロードを止める(`setiopolicy_np`)。
  - エラーを errno で分ける: EIO 等 → 読み込みエラー、EACCES/EPERM/ENOENT → スキップ。
  - 読み込み中の変更(fstat の前後比較)はハッシュ不一致と分けて数える。
  - `cancelled` 状態を追加し、実行 ID で古い実行のイベントを捨てる。
  - `Window` を 1 つだけにし、閉じたらキャンセルして終了する。
  - 全ログを `~/Library/Logs/CheckSSD/` に保存し、最後にサマリを出す。
  - 進捗の帳尻を合わせ、残り時間は読み込みの開始から測る。
  - 進捗イベントを `RunEvent` 1 本にまとめ、0.1 秒間隔に間引く。`run` は `@concurrent`。
  - 別ボリュームは走査しない。壊れたシンボリックリンクはスキャンエラーにする。
  - `package-app.sh` は古いアプリを消してから作り直し、警告を出すようにした。
  - 到達しなくなった `failed` 状態を削除した。
- 証拠: `swift test` で 10 件成功、ビルド警告なし。`F_NOCACHE` で読んだ後のページ常駐率は 10% 未満(対照の通常読み込みでは 90% 超、mincore で測定)。
- 判断:
  - `/` と `/System/Volumes/Data` はボリューム ID が同じだったので、マウントポイント判定(`isVolume`)を併用した。
  - EDEADLK(ダウンロードを無効にした状態で dataless を読んだ時のエラー)はスキップ扱いにした。
  - 実行中に終了した時、終了を待たせてサマリを残す対応はしない(不良セクタの読み込みで終了できなくなるため)。
- 未確認:
  - GUI の手動操作(ウィンドウを閉じた時の終了を含む)。
  - 実際の dataless ファイル、`/` を選んだ時の走査、本物の EIO。
  - `package-app.sh` の実行。

## 2026-12-23 整理
- ユーザーの承認を受けて、`~/.Trash/CheckSSD_cleanup_20261223/` に移した(ゴミ箱を空にすると約 166.6 MB 空く):
  - `.build-stale`: 旧パスで作られた `.build`(161.8 MB)
  - `dist-0.1.0`: 0.1.0 のアプリ(2.6 MB)
  - `Packaging/CheckSSD.iconset`(2.2 MB)。`Scripts/build-icon.sh` で作り直せる。`.icns` はリポジトリにある。
- その後 `Scripts/package-app.sh` で 0.2.0 の `dist/CheckSSD.app` を作った(約 11 秒、署名検証 OK、アイコンあり)。起動して正常に終了することを確かめた。ウィンドウの中身は見ていない。
- ビルドでできた新しい `.build/`(69 MB)も、承認を受けて同じフォルダへ `.build-0.2.0` として移した。ゴミ箱を空にすると合計で約 236 MB 空く。
- 残っているのは、リポジトリの中身と `.git`、0.2.0 の `dist/CheckSSD.app` で、合わせて 8.6 MB。

## 次の作業
- 修正はユーザーの指示で main にコミットし(ab78e6b)、origin へ push した。
- 実機で GUI の操作を確かめる(上の「未確認」)。
