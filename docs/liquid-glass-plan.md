# SnapOCR 全体の Liquid Glass 設定

2026-12-16 時点の設計方針と検証項目。実施範囲は[動作確認マトリクス](verification.md)を参照。

## 利用者から見た変更

「設定 → 一般」の「外観」の直下に「Liquid Glass を使う」を配置する。
ライト・ダーク・システム追従とは独立して切り替え、開いている画面に即時反映する。
初期値は[要求定義書](requirements.md)のデザイン方針に合わせてオンとする。
既存ユーザーも初回の更新時はオンになり、以降は選択を保持する。

「管理」は「設定 → 履歴 → 管理」と、そこから開く「OCR 履歴」を指す。
履歴をメニューバーから開いた場合も同じ設定が効く。

| 対象 | オン | オフ |
| --- | --- | --- |
| 設定全タブ | 背後の色や形が透ける背景にインディゴから青緑へのグラデーションを重ね、タイトルバーから本文までつなぐ | 背後の色を通さず、淡い背景をタイトルバーから本文までつなぐ |
| OCR 履歴 | 設定と同じ背景をタイトルバーから本文までつなぐ | 標準のタイトルバーと淡い背景 |
| OCR 履歴の上部 | 検索欄と「選択／完了」を一つの角丸の操作バーにまとめる | 現行のバー背景 |
| OCR 履歴の下部 | 編集中の一括操作バー全体に同じ素材を適用 | 現行のバー背景 |
| 初期設定の全 4 ステップ | タイトルバーまで透ける背景とガラスの主要ボタン | 標準タイトルバー、不透明な背景と標準ボタン |
| メニューの独自パネル | 権限警告・最近の履歴・フッターを含む半透明の背景とガラスのキャプチャボタン | 不透明な背景と標準ボタン |
| 成功・エラーのトースト | メニューと同じ半透明の背景 | 不透明な背景 |
| 範囲選択 | カーソルの座標・寸法に半透明の下地 | 縁取り文字 |

オフにすると SnapOCR が追加した効果だけが消える。標準のタブやスイッチには
macOS の外観が残る。メニューの外枠、確認ダイアログ、認証、権限要求、通知センター、
「SnapOCR について」は macOS に、更新ダイアログは Sparkle に任せる。

設定の各行と OCR 本文は読みやすさを優先し、ガラスを重ねず共通の背景を見せる。
削除ボタンは強調せず、破壊的操作を示す表示と確認手順を保つ。
トーストとカーソルは情報表示のため、文字の背景だけに透明感を加える。

## 技術的な根拠

- SnapOCR の最低対応は macOS 26.0。手元の macOS 26.5 SDK でも
  [Glass.identity][identity] の対応開始は 26.0。
  最低 OS の引き上げや外部依存の追加は不要。
- [Apple のデザイン指針][materials]に従い、操作と移動に使う部分に絞る。
  文字中心の画面では標準の `regular` を使い、ガラスを重ねない。
  [標準部品は OS のデザインに追従する][adoption]ため、設定のツールバーには
  [セグメントコントロール][segments]、本文にはグループ形式の `Form` を使う。
- [設定ウィンドウの指針][settings]に沿って、ツールバーで現在の選択を示し、
  ウィンドウのタイトルも連動させる。設定では最小化と拡大を無効にし、履歴はサイズ変更を許可する。
  設定項目は言語に依存しない識別子で保存し、次回も同じ項目を表示する。
  履歴が利用できない場合、保存値は残したまま「一般」を表示する。
- [Apple の色の指針][color]に沿って操作にはインディゴ、成功表示には青緑を使い、
  文字や記号も併用する。白文字の選択背景はアクセント色と分け、明暗両方で
  [コントラスト比][contrast]を通常 4.5 以上、強調時 7 以上とする。
- [UIDesignRequiresCompatibility][compat] は移行用の設定で、
  [Xcode 27 SDK でビルドすると無視される][engineer]。
  アプリ内の切り替えには使用しない。

## 実装と確認事項

1. **設定を保存する。** `SettingsService` に `isLiquidGlassEnabled` を追加する。
   既存の外観設定と同じく `didSet` で保存し、`restoreAppearanceSettings()` で
   復元する。未設定と明示的なオフを区別する。`SettingsServiceTests` と
   `SettingsServicePersistenceTests` で初期値、両値の復元、外観との独立性を確認する。
2. **一般設定で切り替える。** `GeneralSettingsView` の既存の `@Bindable` を使う。
   `Localizable.xcstrings` にラベルと補足を日英で用意する。
   `ControlMaterial` は[透明度を下げる設定][reduce]またはコントラスト強調が有効な間、バーを不透明な
   システム背景にする。保存値は変えず、解除時に元の選択へ戻す。
   アプリ設定、透明度の低減、コントラスト強調の全 8 通りをテストする。
3. **タイトルバーと本文をつなぐ。** `WindowBackdrop` で背景だけを上端まで広げる。
   オンではウィンドウの下地を透明にし、`NSVisualEffectView` の [behindWindow][behind] によるぼかしを半透明で重ねる。
   その上にライトでは白、ダークでは黒を重ねる。文字とコントロールの不透明度は変えない。
   オフまたは不透明表示ではぼかしを取り除き、ウィンドウの標準背景色を復元する。
   タイトルバーの背景を透過し、境界線を消す。タイトルやウィンドウ操作は AppKit に任せる。
   本文の領域を保ち、共通の表示設定を SwiftUI の環境経由で子ビューに渡す。
   実行環境に依存せず、同じウィンドウで標準・ガラス・不透明の切り替えを確認する。
4. **設定フォーム内は標準のボタンを使う。** [本文領域でのガラスの使用を控える指針][materials]に沿って、
   「オンボーディングを再表示」と「すべての履歴を表示」はオン・オフともに macOS 標準のスタイルを使う。
   履歴サービスが利用できず履歴タブがない場合も設定できることを確認する。
5. **履歴のバーに適用する。** `HistoryListView.searchField` と同ファイルの
   `HistoryRows.editingToolbar` で `HistoryBarStyle` を共有する。
   オンでは既存の `.bar` を外し、余白を含むバーに
   [`glassEffect`][custom] を適用する。オフでは `.identity` と `.bar` を使う。
   切り替え時にウィンドウや一覧の作り直しを避ける。
   検索語、編集状態、選択件数、スクロール位置が維持されることを確認する。
6. **各画面で設定を共有する。** 同じ `SettingsService` をウィンドウや通知に渡す。
   初期設定の主要ボタンは `.glassProminent`、メニューは非アクティブ時もラベルが読めるよう
   `.glassEffect(.regular.interactive())` を使う。初期設定の進行状態や本文領域を保つ。
   範囲選択では AppKit の表示設定も参照し、素材か数値が変わったときだけカーソルを再描画する。
   透明度低減・コントラスト強調時は数値の下地を不透明にする。十字の中心や選択範囲は変えない。
7. **最終検証と文書更新。** 途中の確認は変更箇所に絞る。
   最終版で SwiftLint、型解析、Release ビルド、全体テストと
   `scripts/check-coverage.sh` による本体の行カバレッジ 100% を確認する。
   実装に合わせて要求定義書と README を更新し、検証結果を記録する。

## 画面の受け入れ条件

- `ViewLayoutTests` で日英・オン／オフの両方を確認する。設定は 800 × 600、
  履歴は最小 500 × 400 で、空・長文・複数選択時に操作が欠けないこと。
- macOS 26 と 27 で、ライト／ダーク、透明度の低減、コントラストの強調、
  動きを減らす設定を確認する。検索欄のフォーカス枠や無効状態を判別でき、
  VoiceOver とキーボードで同じ操作ができること。
- 履歴ロックがオフの状態で両画面を開き、切り替えと再起動後の反映を確認する。
  ロックがオンの場合は、設定に移ると従来どおり履歴が閉じること。
  再認証して開くと選んだ外観が反映され、履歴の内容に変更がないこと。

[behind]: https://developer.apple.com/documentation/appkit/nsvisualeffectview/blendingmode-swift.enum/behindwindow
[materials]: https://developer.apple.com/design/human-interface-guidelines/materials
[settings]: https://developer.apple.com/design/human-interface-guidelines/settings
[segments]: https://developer.apple.com/design/human-interface-guidelines/segmented-controls
[color]: https://developer.apple.com/design/human-interface-guidelines/color
[contrast]: https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum
[adoption]: https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass
[identity]: https://developer.apple.com/documentation/swiftui/glass/identity
[custom]: https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views
[reduce]: https://developer.apple.com/documentation/swiftui/environmentvalues/accessibilityreducetransparency
[compat]: https://developer.apple.com/documentation/bundleresources/information-property-list/uidesignrequirescompatibility
[engineer]: https://developer.apple.com/forums/thread/838637
