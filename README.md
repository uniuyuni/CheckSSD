# CheckSSD

SSD 上のファイルを全読み込みし、読み取りエラーや checksum 不一致を確認する macOS SwiftUI アプリです。

## 機能

- フォルダ選択
- 配下の通常ファイルを再帰スキャン
- 非表示ファイルも対象
- チャンク単位の全読み込み
- SHA-256 ハッシュ計算
- Checksum 有効時の 2 回読み込み比較
- 並列処理 ON 時は最大 2 ファイルを同時読み込み
- 進捗、ステータス、ログ表示
- おおよその残り時間表示
- 実行中キャンセル

## 操作

1. 「フォルダ選択」で対象フォルダを選びます。
2. 必要なら `Checksum` を有効にします。
3. 必要なら `並列処理` を有効にします。
4. 「開始」を押します。
5. 実行中は同じボタンが「キャンセル」に変わります。
6. 終了後は再び「開始」に戻ります。

## アプリバンドル作成

Finder から起動できる `.app` を作成します。

```sh
Scripts/build-icon.sh
Scripts/package-app.sh
```

生成されるアプリ:

```text
dist/CheckSSD.app
```

## SwiftPM ビルド

```sh
swift build
```

SwiftPM が直接生成する実行ファイル:

```text
.build/arm64-apple-macosx/debug/CheckSSD
```
