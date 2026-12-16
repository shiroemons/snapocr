# 要求定義書: SnapOCR

> macOS メニューバー常駐型 OCR スクリーンキャプチャアプリ

## 1. プロジェクト概要

### 1.1 プロダクト名

**SnapOCR**

### 1.2 コンセプト

グローバルホットキー一発で画面の任意領域をキャプチャし、OCR でテキスト化してクリップボードにコピーする macOS メニューバー常駐アプリ。画像は一切保存せず、テキスト抽出に特化したユーティリティ。

### 1.3 ターゲットユーザー

- 画面上のテキストを素早くコピーしたいユーザー
- PDF や画像内のテキストを手打ちしたくないユーザー
- 同人誌・漫画・縦書きコンテンツを扱うユーザー

### 1.4 対応環境

| 項目 | 値 |
|------|-----|
| OS | macOS 26.0 (Tahoe) 以降 |
| アーキテクチャ | Apple Silicon (arm64) ※macOS 27 以降 Intel 非サポートのため Apple Silicon 専用 |
| 配布形態 | 直接配布（Sparkle 自動アップデート + Homebrew Cask tap + GitHub Releases）。App Sandbox を有効にして配布 |

### 1.5 プロジェクト情報

| 項目 | 値 |
|------|-----|
| リポジトリ | `https://github.com/shiroemons/snapocr` |
| ライセンス | MIT License（オープンソース） |
| バージョニング | SemVer（MAJOR.MINOR.PATCH 形式、例: 1.0.0） |
| Bundle ID | `com.shiroemons.snapocr` |
| クラッシュレポート | なし（v1.0 ではシンプルに。必要に応じて将来導入を検討） |
| プライバシーポリシー | GitHub リポジトリの `PRIVACY.md` に簡易版を配置 |

**プライバシーポリシーの要点:**
- OCR 処理はすべてオンデバイスで完結し、外部サーバーへのデータ送信は行わない
- キャプチャ画像はメモリ上でのみ処理し、ディスクに保存しない
- OCR 履歴はローカルのアプリサンドボックス内のみに保存
- ネットワーク通信は Sparkle の更新確認と更新ファイルのダウンロードに限る
- 個人情報の収集・分析・第三者提供は一切行わない

---

## 2. 技術スタック

| レイヤー | 技術 | 選定理由 |
|----------|------|----------|
| 言語 | Swift 6（言語モード 6.0、ツールチェーンは Xcode 27 の Swift 6.4） | macOS ネイティブ、言語モード 6 によるデータ競合の静的検査 |
| アーキテクチャ | MVVM + Service 層 | SwiftUI + `@Observable` との親和性が高い。メニューバーユーティリティの規模に適切（TCA はオーバーキル） |
| UI フレームワーク | SwiftUI（デプロイメントターゲット macOS 26.0） | Liquid Glass デザイン対応、最新 API を活用可能 |
| メニューバー | NSMenu + NSHostingView (SwiftUI ハイブリッド) | NSPopover より高速でネイティブな挙動。リッチ UI を NSMenu 内に描画 |
| OCR エンジン | VisionKit (`ImageAnalyzer`) | OS 標準、構造化テキスト認識（`transcript` による自動読み順解決）、縦書き日本語対応、外部依存なし |
| スクリーンキャプチャ | ScreenCaptureKit | macOS 12.3+ のモダンな画面キャプチャ API |
| ホットキー | Carbon API (`RegisterEventHotKey`) | レガシーだが最も確実。アクセシビリティ権限不要、多数の実績あり |
| データ永続化 | SwiftData | macOS 26 で安定した Apple 純正 ORM。OCR 履歴の保存に最適 |
| リンター | SwiftLint、actionlint、ShellCheck (Homebrew) | Swift、GitHub Actions、シェルスクリプトを CI で検査 |
| テスト | Swift Testing (`@Test` / `@Suite` / `#expect`) | 並列実行・パラメタライズドテスト対応。性能計測には XCTest を使用 |
| 自動アップデート | Sparkle 2.11.0 (SPM) | EdDSA 署名、Sandbox 対応、Markdown リリースノート |
| CI/CD | GitHub Actions (`xcode-27`、`macos-26`) | ビルド・署名・公証・appcast 生成・リリースの完全自動化 |
| パッケージ配布 | Homebrew Cask (自前 tap) | `brew install` でのインストールをサポート |
| ビルドシステム | Xcode 27.1+ / Swift Package Manager | ビルド検査とリリースは Xcode 27.1、全体テストは Xcode 26.6。依存は `Package.resolved` で固定 |

---

## 3. 機能要件

### 3.1 コア機能: スクリーンキャプチャ → OCR → クリップボード

#### 3.1.1 グローバルホットキー

- デフォルトキー: `⌃ + Shift + O`（OCR の O で直感的。macOS 標準・VS Code・Raycast 等と競合なし）
- アプリがフォアグラウンドでなくても動作すること
- 設定画面からカスタマイズ可能
- 割り当てられるのは `⌃` を含む組み合わせ、または `⌘` と他の修飾キーの組み合わせ。F13〜F20 は修飾キーなしでも可（通常の文字入力や `⌘C` のような標準ショートカットを全アプリから奪わないため）

#### 3.1.2 矩形選択キャプチャ

- ホットキー押下後、macOS 標準スクリーンショット風の矩形選択 UI を表示
- マウスドラッグで任意の矩形領域を選択
- 選択中は半透明のオーバーレイと選択範囲のハイライトを表示
- `Esc` キーでキャンセル可能
- マルチディスプレイ対応（選択開始したディスプレイ上で動作）

#### 3.1.3 OCR 処理

- VisionKit の `ImageAnalyzer` を使用（`.text` 構成）
- `ImageAnalyzer` はシングルトンとして再利用（初期化コスト削減）
- 認識言語: 設定中の言語（既定は日本語 + 英語）を `ImageAnalyzer.Configuration.locales` に渡す
- **縦書きテキスト対応**: `ImageAnalyzer` が自動的に検出・処理
- 認識結果は `analysis.transcript` で取得（自動的に適切な読み順で構造化済み）
  - 横書き・縦書きの読み順ソートは `ImageAnalyzer` が内部処理
- キャンセル済みの場合は認識を開始しない

#### 3.1.4 クリップボードへのコピー

- OCR 結果をプレーンテキストとして `NSPasteboard` にコピー
- 複数行テキストは改行 (`\n`) で結合
- コピー完了時にユーザーに通知（設定による）

#### 3.1.5 キャプチャ画像の取り扱い

- **キャプチャ画像はメモリ上でのみ処理し、一切ディスクに保存しない**
- OCR 処理完了後、速やかにメモリから解放する

### 3.2 通知機能

通知方法は設定画面で切り替え可能とする。複数選択可。

| 通知方法 | 説明 | デフォルト |
|----------|------|-----------|
| macOS 通知センター | `UserNotifications` で通知。本文は既定で文字数のみ。プレビューを有効にしたときだけ認識テキストの先頭 100 文字までを表示 | ON |
| コピー完了音 | システムサウンド or カスタムサウンドを再生 | ON |
| 画面トースト | 通知センターのプレビューとは独立して、先頭 500 文字を上限に最大 5 行を画面右上に表示。2.5 秒後にフェードアウト | OFF |
| 通知なし | 上記すべて無効 | — |

上記の設定はコピー完了の通知に適用する。処理の失敗はトーストで常に表示する（トースト設定の ON/OFF に関係なく）。

### 3.3 設定機能

#### 3.3.1 設定画面（Preferences）

メニューバーアイコンのクリック → 「設定」から開く。SwiftUI ベースの設定ウィンドウ（Liquid Glass デザイン準拠）。

| 設定項目 | 詳細 | デフォルト値 |
|----------|------|-------------|
| ホットキー | キーコンビネーションの録音・変更 UI | `⌃ + Shift + O` |
| OCR 言語 | 認識対象言語の選択（複数選択可） | 日本語 + 英語 |
| 通知方法 | 上記通知方法の ON/OFF 切替 | 通知センター: ON, 完了音: ON |
| ログイン時自動起動 | `SMAppService` による起動項目への登録 | OFF |
| Liquid Glass を使う | アプリ独自の全画面に共通の設定。設定、OCR 履歴、初期設定の背景、履歴のバー、メニューと初期設定の主要操作、トースト、範囲選択カーソルの数値表示に反映する。外観モードと独立して保存し、macOS と Sparkle が管理する画面は変更しない | ON |
| OCR 履歴保存 | 履歴を保存するかどうか。オフにするときは既存履歴の削除を確認する | ON |
| 履歴の保持件数 | 保存する履歴の最大件数 | 100 件 |
| クリップボード自動消去 | OCR と履歴からのコピーを、アプリが起動中で所有者が変わっていない場合に限り 60 秒後に消去する | OFF |
| 履歴ロック | 直近の履歴を隠し、一覧の表示とロック変更に macOS の本人認証を求める | OFF |
| 履歴の鍵更新 | 本人認証後に全件を再暗号化する。対応端末では Secure Enclave による端末限定の保護も選べる | キーチェーン |

#### 3.3.2 ログイン時自動起動

- macOS 13+ の `SMAppService.mainApp` を使用
- 設定画面でトグルで ON/OFF

### 3.4 OCR 履歴機能

#### 3.4.1 履歴の保存

- 各 OCR 結果を以下の情報とともに保存:
  - 認識テキスト
  - タイムスタンプ
  - 認識言語（OCR 実行時に設定中の言語）
- キャプチャ画像は保存しない（テキストのみ）
- 保存先はサンドボックス内の SwiftData ストア（`~/Library/Containers/com.shiroemons.snapocr/Data/Library/Application Support/default.store`）。認識本文をレコードごとに AES-256-GCM で暗号化し、鍵は macOS キーチェーンに保存する。時刻・言語は暗号化しない。検索時はメモリ上で復号する
- レコード ID・時刻・言語・鍵の世代を追加認証データに含める。正規のレコード全体の削除や巻き戻しは検出できない
- 旧形式の平文または暗号文を初回読込時にまとめて移行する。SQLite の空き領域を再構築し WAL を切り詰める。中断時には次回起動で再試行する。旧版での復号はできず、バックアップや物理媒体上の旧データの消去は保証しない
- 鍵更新時は新しい鍵の読み戻しと全件の保存に成功してから世代を切り替える。旧鍵はバックアップ復元用に残す。端末限定時は Secure Enclave の P-256 鍵で履歴鍵を HPKE により保護する。別の Mac への移行前に元の Mac で通常のキーチェーン鍵に更新し、改めてバックアップする
- 起動時に鍵を取得できない場合や移行に失敗した場合は警告を表示し、終了までメモリ内だけで履歴を管理する。暗号化済みの履歴に対して代替鍵は生成しない
- メモリ内にも履歴を作成できない場合は保存されないことを警告し、履歴一覧と履歴設定を非表示にする。OCR とコピーは継続し、保存の設定は変更しない
- v1.0.0 以前の非 Sandbox 版の履歴（`~/Library/Application Support/default.store`）は移行しない（ファイル名が共有名で、他アプリのものの可能性があるため）

#### 3.4.2 履歴一覧

- メニューバーのポップオーバーまたは専用ウィンドウで一覧表示
- 各履歴項目をクリックでクリップボードに再コピー
- 検索・フィルタ機能（テキスト検索）
- 個別削除・一括削除

### 3.5 自動アップデート機能 (Sparkle)

#### 3.5.1 アップデート基盤

- Sparkle 2.11.0 を Swift Package Manager で導入
- EdDSA (Ed25519) 署名によるアップデートの検証
- Apple Code Signing（Developer ID）によるノータリゼーション
- HTTPS 経由の appcast フィード配信
- `SURequireSignedFeed` と `SUVerifyUpdateBeforeExtraction` を有効にし、フィードと展開前の更新ファイルの署名を検証する。配布は DMG に限定し、`SUAllowsPackageUpdates` を無効にする

#### 3.5.2 アップデートの振る舞い

- 配布版は起動時に Sparkle を開始し、ユーザーの自動確認設定と確認間隔に従う。Debug 版は自動確認を開始しない
- 新バージョン検出時にリリースノート付きのアップデートダイアログを表示
- リリースノートは Markdown 形式で記述（Sparkle の Markdown サポートを活用）
- ユーザーの任意でアップデートをインストール（自動インストールは設定で切替可能）
- デルタアップデートは生成せず、DMG 全体をダウンロードする（appcast の生成時に過去の DMG を置かないため）

#### 3.5.3 appcast 配信

- appcast.xml を GitHub Pages でホスト（`shiroemons/appcast` リポジトリ → GitHub Pages、カスタムドメイン `xn--xckxf.jp` で配信）
- `generate_appcast` ツールで自動生成（EdDSA 署名を含む）→ CI/CD で自動化（→ 3.9 参照）
- ベータチャンネルの提供を将来的に検討

#### 3.5.4 メニューバーからの手動チェック

- メニューバーに「アップデートを確認...」項目を配置
- 手動チェック時は結果を即座にダイアログで表示（最新版の場合もその旨を通知）

### 3.6 初回オンボーディング

#### 3.6.1 オンボーディングウィンドウ

初回起動時（または権限未設定時）にウェルカムウィンドウを表示する。ステップ形式で必要な権限をガイドし、ユーザーが迷わずセットアップを完了できるようにする。

**ステップ構成:**

| ステップ | 内容 | 詳細 |
|----------|------|------|
| 1. ようこそ | アプリの紹介 | アプリアイコン、プロダクト名、簡単な説明（「ホットキーで画面のテキストを瞬時にコピー」） |
| 2. 画面収録権限 | 権限の付与 | なぜ必要かを説明 → 「システム設定を開く」ボタンでシステム設定の該当ページへ遷移 → 権限状態をリアルタイムで監視し、有効化されたらチェックマーク ✅ を表示 |
| 3. ホットキー設定 | デフォルトキーの確認・変更 | デフォルト `⌃ + Shift + O` を表示。必要であればその場でカスタマイズ可能 |
| 4. 完了 | セットアップ完了 | 「使い方: ホットキーを押して範囲を選択するだけ」の簡易ガイドを表示。「始める」ボタンでウィンドウを閉じ、メニューバー常駐へ移行 |

#### 3.6.2 権限状態の監視

- `CGPreflightScreenCaptureAccess()` で画面収録権限の有効/無効をチェック
- オンボーディングの権限設定ステップを表示中は、2 秒間隔で権限状態を確認し、変化を UI に反映する
- 権限が有効になるまで「次へ」ボタンは非活性（ただし「スキップ」リンクで先に進むことも可能）

#### 3.6.3 オンボーディングの再表示条件

- 初回起動時に必ず表示
- 「始める」を押すと完了として記録する。× で閉じた場合は未完了のままで、次回起動時も表示する
- 画面収録権限が未付与なら、完了済みでも次回起動時に再表示する
- 設定画面の「一般」タブから手動で再表示可能（「オンボーディングを再表示」ボタン）

### 3.7 権限ステータス管理

#### 3.7.1 メニューバーアイコンの警告表示

- 画面収録権限が無効の場合、メニューバーアイコンに **オレンジの警告ドット** を重畳表示
- 権限が有効な場合は通常アイコンを表示

#### 3.7.2 メニューバーポップオーバーの警告バナー

- 権限未付与の場合、メニューバーポップオーバーの最上部に警告バナーを表示:
  - 警告アイコン（⚠️）+ 「画面収録の権限が必要です」メッセージ
  - 「設定を開く」ボタン → システム設定の画面収録ページへ遷移
- ホットキー押下時に権限がない場合も、トーストで権限が必要な旨を通知（トースト設定の ON/OFF に関係なく表示）

#### 3.7.3 設定画面での権限ステータス表示

設定画面の「一般」タブに権限ステータスセクションを設ける:

| 権限 | 表示 | アクション |
|------|------|-----------|
| 画面収録 | ✅ 有効 / ⚠️ 無効 | 「システム設定を開く」ボタン |

- 権限状態はタブ表示時に毎回チェック（`CGPreflightScreenCaptureAccess()`）
- 無効時はオレンジの警告表示と共にシステム設定への導線を表示
- 有効時は緑のチェックマークとともに「有効」と表示

### 3.8 Homebrew Cask 配布

#### 3.8.1 自前 tap リポジトリ

- 既存の `shiroemons/homebrew-tap` リポジトリを使用（複数アプリの Cask を一元管理）
- `Casks/` ディレクトリに Cask 定義ファイルを配置
- ユーザーは以下のコマンドでインストール可能:

```
brew tap shiroemons/tap
brew install --cask snapocr
```

#### 3.8.2 Cask 定義ファイル

```ruby
cask "snapocr" do
  version "1.0.0"
  sha256 "..."

  url "https://github.com/shiroemons/snapocr/releases/download/v#{version}/SnapOCR.dmg"
  name "SnapOCR"
  desc "OCR screen text via global hotkey and copy to clipboard"
  homepage "https://github.com/shiroemons/snapocr"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on arch: :arm64
  depends_on macos: ">= :tahoe"

  app "SnapOCR.app"

  zap trash: [
    "~/Library/Application Scripts/com.shiroemons.snapocr",
    "~/Library/Caches/com.shiroemons.snapocr",
    "~/Library/Containers/com.shiroemons.snapocr",
    "~/Library/HTTPStorages/com.shiroemons.snapocr",
    "~/Library/Preferences/com.shiroemons.snapocr.plist",
  ]
end
```

共有名の `~/Library/Application Support/default.store` は他アプリのものの可能性があるので、`zap` に含めない。

#### 3.8.3 Cask 要件への対応

- Homebrew 5.0 より Cask の codesigning + notarization が必須（2026年9月以降未対応 Cask は削除）
- Developer ID 署名 + Apple ノータリゼーションは必須要件として対応済み（→ 3.9 CI/CD で自動化）
- DMG 形式で配布（`/Applications` への Finder エイリアス付き）

### 3.9 CI/CD パイプライン (GitHub Actions)

#### 3.9.1 リポジトリ構成

```
shiroemons/snapocr          ← メインアプリリポジトリ
shiroemons/homebrew-tap     ← Homebrew tap リポジトリ（複数アプリ共用）
shiroemons/appcast          ← appcast.xml ホスティング（GitHub Pages + カスタムドメイン xn--xckxf.jp、複数アプリ共用。DMG は各アプリの GitHub Releases に配置）
```

`homebrew-tap` と `appcast` は SnapOCR 専用ではなく、今後の別アプリでも共用する汎用リポジトリとして運用する。

**appcast リポジトリのディレクトリ構成:**
```
shiroemons/appcast/
├── snapocr/
│   └── appcast.xml
├── (将来の別アプリ)/
│   └── appcast.xml
└── index.html              ← GitHub Pages ルート（省略可）
```

DMG ファイルは各アプリの GitHub Releases に配置する。appcast.xml 内の `<enclosure url="...">` は GitHub Releases の DMG URL を参照する:
```
https://github.com/shiroemons/snapocr/releases/download/v1.0.0/SnapOCR.dmg
```

**homebrew-tap リポジトリのディレクトリ構成:**
```
shiroemons/homebrew-tap/
├── Casks/
│   ├── snapocr.rb
│   └── (将来の別アプリ).rb
└── README.md
```

#### 3.9.2 リリースワークフロー（release.yml）

`vMAJOR.MINOR.PATCH` 形式のタグの push をトリガーに、以下を完全自動化。ジョブは `xcode-27` ランナーで Xcode 27.1 に固定し、GitHub Environment `release` で実行する。

**ステップ:**

| # | 処理 | 詳細 |
|---|------|------|
| 1 | チェックアウト | 全履歴を取得。`persist-credentials: false` で認証情報を残さない |
| 2 | タグ検証 | タグの形式、main 上のコミットであること、最新のリリースタグであることを検証 |
| 3 | Sparkle ツール取得 | `Package.resolved` の版と `SPARKLE_VERSION` の一致を確認し、SHA-256 を検証してから展開 |
| 4 | 一時キーチェーン作成 | Developer ID `.p12` 証明書をインポート |
| 5 | ビルド | `xcodebuild` で Release ビルド。`CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO` で `get-task-allow` を入れない。`CFBundleShortVersionString` とタグの一致を確認 |
| 6 | コード署名と検証 | `scripts/sign-app.sh` で Sparkle の `Installer.xpc` → `Downloader.xpc` → `Autoupdate` → `Updater.app` → フレームワーク → アプリ本体の順に `--options runtime` で署名（`--deep` は使わない）。`codesign --verify --deep --strict` と entitlements（App Sandbox、`get-task-allow` なし、Sparkle の mach-lookup 例外）を検査 |
| 7 | ノータリゼーション | `xcrun notarytool submit --wait` → `xcrun stapler staple` → `spctl` で検証 |
| 8 | DMG 作成 | `scripts/create-dmg.sh` で生成し、DMG 自体を署名 → ノータリゼーション → ステープル → `spctl` で検証 |
| 9 | GitHub Release アップロード | 未公開なら DMG を添付し、既存の DMG は署名チームと公証を検証して再利用 |
| 10 | appcast 生成 | `generate_appcast --embed-release-notes` で GitHub Release の本文を埋め込んで署名。Bundle ID とバージョンを照合し、`sign_update --verify` でフィードの署名を検証 |
| 11 | appcast デプロイ | appcast.xml を `shiroemons/appcast` リポジトリの `snapocr/` ディレクトリに SSH デプロイキーで push → GitHub Pages で配信（DMG の URL は GitHub Releases を参照）。GitHub の ed25519 ホスト鍵を固定する |
| 12 | Homebrew tap 更新 | `shiroemons/homebrew-tap` の `Casks/snapocr.rb` を新バージョン + SHA256 で更新して直接 push。トークンは `gh auth setup-git` 経由で渡す |
| 13 | 後片付け | 一時キーチェーンを削除し、元の検索リストを復元（失敗時も実行） |

同じタグで再実行しても公開済みの DMG は差し替えない。差し替えが必要な場合は新しいバージョンを発行する。最新でないタグの再実行は、appcast と Cask を巻き戻さないよう失敗させる。

#### 3.9.3 GitHub Secrets

GitHub Environment `release` に設定する。

| Secret 名 | 用途 |
|-----------|------|
| `DEVELOPER_ID_P12` | Developer ID Application 証明書（base64 エンコード） |
| `DEVELOPER_ID_P12_PASSWORD` | .p12 ファイルのパスワード |
| `APPLE_ID` | Apple ID メールアドレス（ノータリゼーション用） |
| `APPLE_APP_PASSWORD` | Apple ID のアプリ用パスワード |
| `APPLE_TEAM_ID` | Apple Developer Team ID |
| `SPARKLE_PRIVATE_KEY` | Sparkle EdDSA 秘密鍵（`generate_keys` で生成） |
| `DEPLOY_KEY` | `shiroemons/appcast` リポジトリへの push 用 SSH デプロイキー |
| `HOMEBREW_TAP_TOKEN` | `shiroemons/homebrew-tap` リポジトリの Cask 定義更新用 GitHub PAT |

#### 3.9.4 CI ワークフロー（ci.yml）

PR / push 時に実行する品質保証ワークフロー:

- **静的検査**: `swiftlint --strict`、`actionlint`、`shellcheck build.sh scripts/*.sh` に加え、Debug のビルドログで `bash scripts/analyze.sh` を実行
- **ビルド確認**: Debug の `build-for-testing` と Release の `build` は Swift の警告をエラーとする
- **テスト実行**: `xcodebuild test` で並列実行し、`xccov` でターゲット別の行カバレッジを出力する。`scripts/check-coverage.sh` は `SnapOCR.app` の実行可能行と実行行を比較し、未実行行がある場合や計測できない場合に CI を失敗させる
- 依存解決: `-disableAutomaticPackageResolution` で `Package.resolved` の版だけを使う
- ビルドと静的検査は `xcode-27`（Xcode 27.1）、全体テストとカバレッジ判定は `macos-26`（Xcode 26.6）で並行実行する。macOS 27 の仮想 Mac では文字認識モデルが要求する Neural Engine が利用できない
- Action は SHA で固定し、Dependabot で週次に更新を確認する

#### 3.9.5 リリース手順（開発者向け）

1. `project.pbxproj` の `MARKETING_VERSION` を更新（`CFBundleVersion` は `CURRENT_PROJECT_VERSION` で同期される）
2. main に push し、main 上のコミットに `v1.0.0` 形式のタグを push（Release notes を Markdown で書く場合は、先に同じタグで GitHub Release を作る。なければ自動生成する）
3. GitHub Actions が自動で全ステップを実行
4. 完了後: Sparkle 経由で既存ユーザーにアップデート通知 + Homebrew tap が更新 + GitHub Release に DMG 添付

Sparkle を更新するときは、`Package.resolved` と `release.yml` の `SPARKLE_VERSION` / `SPARKLE_SHA256` を揃える（不一致ならリリースは失敗する）。

---

### 3.10 コード品質: SwiftLint

#### 3.10.1 導入方式

- Homebrew で導入し、Xcode のビルドには組み込まない
- CI で `.swiftlint.yml` のルールで lint を実行（→ 3.9.4 参照）

#### 3.10.2 設定ファイル（.swiftlint.yml）

プロジェクトルートに `.swiftlint.yml` を配置:

- 標準ルールはすべて有効。警告もエラーとして扱う
- `opt_in_rules` でアクセシビリティ、変数の隠蔽、未使用引数、未処理の throwing Task、通知オブザーバーの破棄、同一オペランド、不要な配列操作などを検査
- `analyzer_rules` の `capture_variable`、`typesafe_array_init`、`unused_declaration`、`unused_import` は Swift Testing のマクロ展開時の競合を避けるため、`scripts/analyze.sh` でルールごとに実行する。ルールの変更時はスクリプトも更新する
- `excluded`: ビルド成果物、SPM の `.build/` ディレクトリを除外
- `line_length`: warning 120 / error 160
- `function_body_length`: warning 50 / error 100

#### 3.10.3 運用ルール

- CI で SwiftLint violation（warning 含む）がある場合は **ビルド失敗** とする（`--strict` モード）
- `swiftlint --fix` による自動修正を開発者ローカルで推奨（PR 前に実行）
- 新規ルール追加時はチームで合意の上、段階的に導入

### 3.11 テスト戦略: Swift Testing

#### 3.11.1 フレームワーク

- **Swift Testing** を使用（Swift 6 ツールチェーン同梱、追加依存不要）
- 履歴の処理時間とメモリ使用量は XCTest の `measure(metrics:)` で計測する
- `@Test` / `@Suite` / `#expect` / `#require` マクロを活用

#### 3.11.2 テスト構成

| テスト対象 | テスト内容 | 方式 |
|-----------|-----------|------|
| OCR フロー | 代替サービスでの失敗と中断、合成画像と専用ウィンドウを使った VisionKit の実認識 | `@Test` |
| 設定管理 | UserDefaults の読み書き、デフォルト値 | `@Suite` でグループ化 |
| クリップボード | `NSPasteboard` へのコピー処理 | `@Test` |
| 履歴管理 | SwiftData CRUD、件数制限、検索、再コピー、暗号化と移行 | 通常はメモリ内、移行と暗号化は一時 SQLite ストアで検証 |
| 画面 | 日英のレイアウト、ドラッグ確定・キャンセル、権限状態の監視 | SwiftUI と合成した AppKit イベント |
| Sparkle 設定 | appcast URL、公開鍵、署名検証とパッケージ更新の設定 | `@Test` |
| ホットキー | キーコンビネーションの登録・解除、割り当て規則の判定 | `@Test` |

#### 3.11.3 テスト方針

- テストはデフォルトで **並列実行**（Swift Testing の標準動作）
- 状態を共有するテストは `@Suite(.serialized)` で直列化
- `#expect` でアサーション（式の左右両辺が自動キャプチャされ、失敗時の診断が明確）
- `#require` でテスト前提条件のバリデーション（失敗時は即テスト中断）
- パラメタライズドテストで設定値の境界（履歴件数の範囲など）を確認

#### 3.11.4 実機での確認

- ScreenCaptureKit で自プロセスの専用ウィンドウを撮影し、英語を認識する。合成画像でも英語、縦書きの日本語、日英混在、白紙を確認する。ウィンドウ操作、撮影、実画像の認識は同じスイートで直列実行する
- OS の許可ダイアログ、実画面のキャプチャ、多言語の認識精度、通知配信、署名済みの自動更新、VoiceOver の読み上げは別途確認する

---

## 4. 非機能要件

### 4.1 パフォーマンス

| 項目 | 目標値 |
|------|--------|
| ホットキーから選択 UI 表示まで | 200ms 以内 |
| 選択完了から OCR 結果コピーまで | 1 秒以内（一般的なテキスト量） |
| メモリ使用量（待機時） | 50MB 以下 |
| CPU 使用率（待機時） | ほぼ 0% |

### 4.2 セキュリティ・プライバシー

- スクリーンキャプチャには **画面収録権限** が必要（`CGPreflightScreenCaptureAccess` / `CGRequestScreenCaptureAccess`）
- 初回起動時にオンボーディングウィンドウで権限設定をガイド（→ 3.6 参照）
- 起動・再アクティブ化・メニュー表示・キャプチャ開始時に権限を確認し、無効時は警告を表示（→ 3.7 参照）
- キャプチャ画像は一切ディスク保存しない
- OCR 処理はすべてオンデバイスで完結（ネットワーク通信なし）
- 更新確認と DMG の取得に HTTPS を使い、Sparkle で EdDSA とコード署名を検証する
- 履歴データはアプリサンドボックス内のみに保存

### 4.3 アクセシビリティ

- VoiceOver 対応（設定画面・履歴一覧）
- キーボードナビゲーション対応

### 4.4 ローカライゼーション

- v1.0 から **日本語 + 英語** の2言語に対応
- Xcode の String Catalog (`.xcstrings`) を使用（Xcode 15+ の標準ローカライズ管理）
- デフォルト言語: 日本語（`ja`）、英語（`en`）をサポート
- 対象: UI テキスト（メニュー、設定画面、オンボーディング、通知、警告バナー、トースト等）
- macOS のシステム言語設定に自動追従
- `LocalizedStringKey` / `String(localized:)` を使用し、ハードコードされた文字列を排除

---

## 5. 画面構成

### 5.1 メニューバーパネル

メニューバーアイコンをクリックすると、NSMenu + NSHostingView によるリッチなパネルを表示する。NSPopover ではなく NSMenu ベースを採用し、クリック即表示・外側クリックで自動消去のネイティブな挙動を実現する（参考: CleanShot X, Paste, BetterDisplay 等のモダンアプリ）。

「Liquid Glass を使う」がオンのとき、キャプチャボタンはガラス素材を使用する。メニューの背景、角丸、表示位置は常に macOS に任せ、上下に余白の色が帯状に残らないようにする。完了とエラーのトーストはオンで半透明、オフで不透明な背景を使う。

**アイコン:** SF Symbols の `text.viewfinder`（または専用アイコン）を template image として設定。ライト/ダークモード自動対応。

#### 5.1.1 パネルレイアウト

パネル幅は約 320pt。セクションごとに視覚的に区切り、情報密度とアクセスのしやすさを両立する。

```
┌─────────────────────────────────────────┐
│  ⚠️ 画面収録の権限が必要です             │  ← 権限未付与時のみ表示
│  テキストを読み取るには権限が必要です      │    オレンジ背景の警告バナー
│               [システム設定を開く]        │    クリックでシステム設定へ遷移
├─────────────────────────────────────────┤
│                                         │
│  📷  テキストをキャプチャ     ⌃⇧O       │  ← メインアクション（大きめ表示）
│                                         │    クリックで即キャプチャ開始
├─────────────────────────────────────────┤
│  最近のキャプチャ                         │  ← セクションヘッダー（ミュートカラー）
│                                         │
│  📋 シロさん、お帰りなさい     12:34     │  ← 各行ホバーでハイライト
│  📋 Hello World               12:30     │    クリックでクリップボードに再コピー
│  📋 第3章 夏の終わりに         12:25     │    テキストは1行に truncate
│  📋 お問い合わせはこちら       12:20     │
│  📋 2026年3月23日（月）        12:15     │
│                                         │
│  すべての履歴を表示...                    │  ← クリックで履歴ウィンドウを開く
├─────────────────────────────────────────┤
│  ⚙️ 設定...    🔄 アップデートを確認     │  ← フッターツールバー
│                          SnapOCR v1.0   │    バージョン表示
│                              [終了]     │
└─────────────────────────────────────────┘
```

#### 5.1.2 各セクションの詳細

**警告バナー（条件付き表示）**
- 画面収録権限が未付与の場合のみ、パネル最上部にオレンジの警告バナーを表示
- SF Symbols `exclamationmark.triangle.fill` + 説明テキスト + アクションボタン
- 権限が有効な場合はバナーごと非表示（パネルがコンパクトになる）

**メインアクションエリア**
- 「テキストをキャプチャ」ボタンを目立つサイズで配置
- 設定中のホットキーをショートカットラベルとして右端に表示（例: `⌃⇧O`）
- クリックでポップオーバーを閉じ、即座に矩形選択モードに入る
- ホバー時にサブテキスト「矩形で範囲を選択 → テキストをコピー」を表示

**最近のキャプチャ（履歴プレビュー）**
- 直近 5 件の OCR 結果をリスト表示
- 各行: クリップボードアイコン + テキスト（1行 truncate, 最大約30文字）+ タイムスタンプ（相対時間 or HH:mm）
- ホバーでハイライト + ツールチップに全文プレビュー表示
- クリックでクリップボードに再コピー（コピー完了のフィードバックをインラインで表示: アイコンが一瞬 ✅ に変化）
- 履歴が空の場合: 「まだキャプチャがありません」の placeholder テキスト
- 「すべての履歴を表示...」リンクで履歴ウィンドウを開く

**フッターツールバー**
- アイコンボタンを横並びに配置（テキストではなく SF Symbols アイコン中心）
- ⚙️ `gear` → 設定ウィンドウを開く
- 🔄 `arrow.triangle.2.circlepath` → アップデートを確認
- バージョン番号をミュートカラーで右端に表示
- 「終了」ボタンは右下にテキストリンクとして控えめに配置

#### 5.1.3 メニューバーアイコンの状態

| 状態 | アイコン表示 |
|------|-------------|
| 通常（権限有効） | `text.viewfinder` (template image) |
| 権限未付与 | `text.viewfinder` + 小さなオレンジのドットバッジ |

#### 5.1.4 実装方式

- `NSStatusItem` + `NSMenu` に `NSMenuItem` として `NSHostingView(rootView:)` を埋め込む
- NSPopover は不使用（遅延・不自然な挙動を回避）
- パネル内の SwiftUI View は `@Observable` で状態管理
- メニュー表示時に権限状態チェック・履歴データの最新取得を行う
- メニュー外クリックで自動消去（NSMenu のネイティブ挙動）

### 5.2 矩形選択オーバーレイ

座標と選択サイズはオンで半透明の下地、オフで縁取り文字、アクセシビリティの不透明表示では白い下地を使う。読み取り範囲には素材を重ねない。

- 全画面を暗転（半透明黒オーバーレイ）
- マウスドラッグで矩形選択
- 選択中の領域は元の明るさで表示（macOS スクリーンショット風）
- 選択領域のサイズ（px）をリアルタイム表示

### 5.3 オンボーディングウィンドウ

全 4 ステップで設定画面と同じ透過の仕組みを使い、主要な進行ボタンをガラス素材に切り替える。切り替えても現在のステップと本文領域を維持する。

- ステップ形式のウィザード UI（SwiftUI `TabView` + ページスタイル、または独自ステッパー）
- 画面中央に表示、背景は半透明ブラー
- 各ステップに「戻る」「次へ」「スキップ」のナビゲーション

```
┌──────────────────────────────────────┐
│         [SnapOCR アイコン]            │
│                                      │
│     画面収録の権限を設定してください     │
│                                      │
│  SnapOCR が画面上のテキストを読み取る   │
│  ために、画面収録の権限が必要です。      │
│                                      │
│  ┌────────────────────────────────┐  │
│  │  画面収録   ⚠️ 未設定           │  │
│  │  [システム設定を開く]           │  │
│  └────────────────────────────────┘  │
│                                      │
│     （スキップ）         [次へ →]     │
└──────────────────────────────────────┘
```

- 権限が有効化されると「⚠️ 未設定」→「✅ 有効」にリアルタイムで切り替わる
- 有効化後は「次へ」ボタンがアクティブになり、強調表示

### 5.4 設定ウィンドウ

- 設定のツールバーに macOS 標準のセグメントコントロールを置き、選択中の項目名をウィンドウタイトルに表示する。最後の選択を保存し、履歴が使えないときは「一般」を表示する。設定の最小化・拡大は無効にする。
- 設定項目の構成
  - **一般**: 権限ステータス（画面収録: ✅ 有効 / ⚠️ 無効 + 「システム設定を開く」）、ホットキー設定、ログイン時自動起動、外観、Liquid Glass、言語、「オンボーディングを再表示」ボタン
  - **OCR**: 言語選択
  - **通知**: 通知方法の切替、通知本文のプレビュー
  - **履歴**: 履歴の保存 ON/OFF、保持件数設定、一括削除ボタン
  - **アップデート**: 自動チェック ON/OFF、チェック間隔、自動インストール ON/OFF

設定の全タブで背景をタイトルバーまで連続させ、区切り線を表示しない。「一般」の「Liquid Glass を使う」をオフにすると、光沢のない淡い背景に切り替える。設定フォーム内のボタン、タブ、スイッチはオン・オフにかかわらず macOS 標準のスタイルを使う。macOS で「透明度を下げる」または「コントラストを上げる」が有効な場合は、不透明な標準表示を優先する。

### 5.5 履歴ウィンドウ

- リスト形式で OCR 結果を時系列表示
- 各行: テキストプレビュー（1行目のみ）+ タイムスタンプ
- クリックで全文表示 + クリップボードにコピーボタン
- タイトルバーから一覧までの背景、上部の検索バーと編集中の下部操作バーは「Liquid Glass を使う」に連動する。切り替えても検索語や選択状態を維持する
- macOS の「透明度を下げる」または「コントラストを上げる」が有効な間は設定画面で標準ボタン、履歴画面で不透明なバーを使用し、両画面の背景の色の変化をなくす。アプリの保存値は変更しない

---

## 6. 必要な権限 (Entitlements / 権限)

| 権限 | 用途 | 必須 |
|------|------|------|
| 画面収録 (Screen Recording) | スクリーンキャプチャ取得 | ✅ |
| アクセシビリティ (Accessibility) | Carbon API 方式では不要 | — |
| 通知 (Notifications) | 通知センターへの通知送信 | 任意 |
| ネットワーク (Outgoing Connections) | Sparkle の更新確認とダウンロード（HTTPS） | ✅ |

配布版の entitlements は App Sandbox、Outgoing Connections、Sparkle の Installer サービス用の mach-lookup 例外（`<bundle id>-spks` / `-spki`）を含み、`get-task-allow` を含まない（リリース時に `scripts/sign-app.sh` で検査する）。

---

## 7. 既知の技術的課題・検討事項

### 7.1 グローバルホットキーの実装方式

Carbon API (`RegisterEventHotKey` / `UnregisterEventHotKey`) を採用する。

**選定理由:**

- アクセシビリティ権限が不要（`CGEvent` tap 方式と異なり、追加の権限リクエストが発生しない）
- macOS 26 (Tahoe) でも引き続き動作する実績がある
- Alfred、Raycast、CleanShot X 等の著名メニューバーアプリでも広く使用
- サードパーティ依存なし（OS 標準の Carbon フレームワーク）

**実装上の注意点:**

- Carbon API は C ベースのため、Swift からのブリッジコードが必要（`InstallEventHandler` / `EventHotKeyID` 等）
- ホットキーの録音 UI（設定画面でユーザーがキーを変更する部分）は別途 SwiftUI で自前実装するか、録音 UI 部分のみ軽量ライブラリを検討
- `RegisterEventHotKey` で登録したホットキーはアプリ終了時に `UnregisterEventHotKey` で解除すること
- 標準ショートカットを奪わないよう、割り当てられるキーを制限する（→ 3.1.1 参照）。OS が登録を拒否した場合は元のホットキーを維持する

### 7.2 縦書きテキストの読み順

- VisionKit `ImageAnalyzer` の `analysis.transcript` は、横書き・縦書きを問わず適切な読み順で構造化済みのテキストを返す
- 手動での座標ベースのソートは行わない。縦書き 1 列の文字順を実画像で検証する

### 7.3 macOS Tahoe の画面収録権限

- macOS 26 (Tahoe) では画面収録権限のポリシーが従来より厳格化されている
- `ScreenCaptureKit` の `SCContentFilter` + `SCScreenshotManager` の利用を推奨
- Liquid Glass デザインへの対応も考慮すること（SwiftUI macOS 26 SDK で自動対応）
- `CGPreflightScreenCaptureAccess()` は権限の有無を返すが、権限付与ダイアログをトリガーしない
- `CGRequestScreenCaptureAccess()` は初回のみシステムダイアログを表示。2回目以降は表示されないため、オンボーディングではシステム設定への直接遷移を案内する必要がある
- macOS 26 では権限変更後にアプリの再起動が求められるケースがあるため、オンボーディングで権限付与後にリスタート案内を表示することも検討

### 7.4 メニューバーパネルの実装方式: NSMenu vs NSPopover

- **NSPopover**: SwiftUI との統合が容易だが、表示に微妙な遅延があり、外側クリックでの消去挙動が不自然。「フローティングアプリ」のように見え、システムユーティリティらしさに欠ける
- **NSMenu + NSHostingView**: クリック即表示、外側クリックで自動消去。ネイティブなメニュー挙動でシステムに溶け込む。多くのモダンなメニューバーアプリ（CleanShot X, BetterDisplay 等）が採用
- → 推奨: **NSMenu + NSHostingView** 方式を採用。NSMenuItem の `view` プロパティに SwiftUI の `NSHostingView` を設定し、リッチな UI を NSMenu 内に描画する
- 注意: NSMenu 内の SwiftUI View では一部の SwiftUI 機能（シート、フルスクリーンカバー等）が使えないため、設定ウィンドウや履歴ウィンドウは別ウィンドウとして開く

### 7.5 App Sandbox との兼ね合い

- 配布版は直接配布（Sparkle）でも App Sandbox を有効にする
- Sparkle の Installer サービスを有効にし、mach-lookup 例外を entitlements に加える。アプリ本体に Outgoing Connections があるため Downloader サービスは使わない
- Sparkle の部品は必要な entitlements が異なるため、公式手順の順序で内側から署名し、`--deep` は使わない（→ 3.9.2 参照）
- ノータリゼーション（公証）は必須。Developer ID で署名 + `xcrun notarytool` で公証
- macOS 27 以降は Intel Mac 非サポートとなるため、Apple Silicon 専用ビルドで問題なし

---

## 8. マイルストーン（案）

| フェーズ | 内容 | 成果物 |
|----------|------|--------|
| Phase 1 | プロジェクト基盤構築 + コア機能実装（SwiftLint 導入、Swift Testing セットアップ、ホットキー → キャプチャ → OCR → クリップボード） | テスト付き最小動作版 |
| Phase 2 | メニューバー UI + 設定画面 + オンボーディング + 権限ステータス管理 | 設定可能な常駐アプリ |
| Phase 3 | 通知機能（全4種 + 切替）| 通知対応版 |
| Phase 4 | OCR 履歴機能 | 履歴付き完成版 |
| Phase 5 | Sparkle 自動アップデート + ノータリゼーション + appcast 配信基盤 | 配布可能版 |
| Phase 6 | GitHub Actions CI/CD パイプライン構築（ビルド・署名・公証・appcast・リリース全自動化） | 自動リリース基盤 |
| Phase 7 | Homebrew Cask tap 構築 + Cask 自動更新 | `brew install` 対応 |
| Phase 8 | ポリッシュ（アイコン、パフォーマンス最適化、エッジケース対応） | v1.0 リリース候補 |

---

## 9. 将来的な拡張案（v2.0 以降）

- OCR 結果の自動翻訳機能
- テキスト認識後の後処理オプション（トリム、改行除去、正規表現置換等）
- Shortcuts.app 連携（ショートカットアクションの提供）
- OCR 結果を Markdown やリッチテキストとしてコピー
- 連続キャプチャモード（ホットキーを押し続けている間、複数回キャプチャ可能）
- AI ベースの高精度 OCR（オプション）
- UI の多言語対応拡充（中国語（簡体字/繁体字）、韓国語 等）
- Sparkle ベータチャンネルの提供（先行アップデートの配信）
- Homebrew 公式 homebrew-cask への PR 提出（ユーザー数が十分に増えた段階で）
- GitHub Actions でのナイトリービルド自動配信

---

## 改訂履歴

| 日付 | バージョン | 内容 |
|------|-----------|------|
| 2026-03-23 | 0.1 | 初版作成 |
| 2026-03-23 | 0.2 | 最新バージョンに更新: Swift 6.3 / Xcode 26.3+ / macOS 26 (Tahoe) / Apple Silicon 専用 / SwiftData / Liquid Glass デザイン対応 |
| 2026-03-23 | 0.3 | Sparkle 2.9+ による自動アップデート機能を追加。配布形態を直接配布に決定。アップデート設定タブ、メニュー項目、appcast 配信基盤、Phase 5 を追加 |
| 2026-03-23 | 0.4 | 初回オンボーディング（ステップ形式ウィザード）を追加。権限ステータス管理（メニューバー警告バッジ、ポップオーバー警告バナー、設定画面での権限チェック）を追加 |
| 2026-03-23 | 0.5 | メニューバーパネルをモダンアプリ参考に全面刷新。NSMenu + NSHostingView 方式を採用。リッチパネルレイアウト（警告バナー・メインアクション・履歴プレビュー・フッターツールバー）、アイコン状態管理、実装方式を詳細化 |
| 2026-03-23 | 0.6 | Homebrew Cask tap 対応（自前 tap リポジトリ + Cask 定義）と GitHub Actions CI/CD パイプライン（ビルド・署名・公証・appcast・DMG・Homebrew tap 更新の完全自動化）を追加。リポジトリ構成・Secrets 定義・リリース手順を詳細化 |
| 2026-03-23 | 0.7 | リポジトリを `shiroemons/snapocr` に統一。Bundle ID を `com.shiroemons.snapocr` に変更 |
| 2026-03-23 | 0.8 | SwiftLint（SPM Build Tool Plugin、`.swiftlint.yml` 設定、CI --strict 運用）と Swift Testing（`@Test` / `@Suite` / `#expect`、テスト構成・方針）を追加。Phase 1 にプロジェクト基盤構築を含める |
| 2026-03-23 | 0.9 | v1.0 から日本語 + 英語の2言語対応に変更。String Catalog (`.xcstrings`) 採用。Homebrew Cask desc を英語に統一 |
| 2026-03-23 | 0.10 | リポジトリ構成を汎用化: tap を `shiroemons/homebrew-tap`、appcast を `shiroemons/appcast` に変更（複数アプリ共用）。appcast はアプリごとのサブディレクトリ構成。`brew tap shiroemons/tap` に統一 |
| 2026-03-23 | 0.11 | DMG を `shiroemons/snapocr` の GitHub Releases に配置する構成に変更。appcast リポジトリには appcast.xml のみ。デルタアップデートも GitHub Releases に添付 |
| 2026-03-23 | 0.12 | グローバルホットキーを Carbon API (`RegisterEventHotKey`) に確定。アクセシビリティ権限不要。選定理由・実装注意点を詳細化。権限テーブルから Accessibility を不要に変更 |
| 2026-03-23 | 1.0 | 要求定義書ファイナライズ: アプリ名「SnapOCR」確定、MVVM アーキテクチャ採用、MIT License、デフォルトホットキー `⌃⇧O` 確定、クラッシュレポートなし、SemVer バージョニング、プライバシーポリシー方針、プロジェクト情報セクション追加 |
| 2026-03-27 | 1.1 | OCR エンジンを Apple Vision (`VNRecognizeTextRequest`) から VisionKit (`ImageAnalyzer`) に変更。`transcript` による自動読み順解決により縦書きソートロジックが不要に。テスト構成を実装に合わせて更新 |
| 2026-11-06 | 1.2 | 配布版の App Sandbox 有効化、最小 OS macOS 26.0、Xcode 27.1 / Swift 6 言語モード、通知本文の既定（文字数のみ）、失敗時のトースト、オンボーディングの完了条件、警告色、ホットキーの割り当て規則、CI とリリース手順を実装に合わせて更新 |
| 2026-12-16 | 1.3 | Sparkle 2.11.0、再配布時の検証、権限監視、通知と履歴の扱い、静的検査とカバレッジ計測を反映 |
| 2026-12-16 | 1.4 | 設定と履歴管理の Liquid Glass 切り替えと透明度を下げる設定への対応を追加 |
