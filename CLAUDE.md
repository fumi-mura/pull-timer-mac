# Pull Timer for Mac

メニューバーに常駐し、水玉を引っ張って離すだけでタイマーが始まるMacアプリ。iOSアプリ「Pull Timer」のMac版で、Mac App Storeで配信する(無料＋¥300の買い切りアンロック)。

## 開発の流れ

- コードはClaude Codeのクラウド環境で書き、GitHubにpushする。
- ビルドとテストはGitHub Actions(`.github/workflows/build.yml`、macOSランナー)で行う。結果を見て直す。
- 手触りの確認は開発者が手元のMacで行う: `git pull` → `xcodegen generate` → Xcodeで実行。
- プロジェクトはXcodeGen(`project.yml`)で生成する。`.xcodeproj` はコミットしない。
- 対応OSはmacOS 14以降。macOS 26以降でしか使えないAPIは `#available` で分ける。

## フォルダ

- `App/`: Mac版のコード
- `App/Drag/PullShape.swift`: 引っ張ったときの形(根元の丸・くびれ・首・先の丸)。Mac版はiOS版のゼリーではなく、まん丸を基本にする。
- `App/StatusBar/StatusIcon.swift`: メニューバーの水の丸と、動いている間の残り時間のカプセル(水位で残りを表す)。メニューバーの項目は右端が動かず、幅を変えると左にだけ伸び縮みする。真ん中から広がって見せるため、始めるときは離した時点で幅を取っておき、引っ張った形を新しい真ん中へ戻してから左右に開く(`revealed`)。終わるときは真ん中へ縮めたあと、右の元の位置に戻す。
- `App/Debug/Tuning.swift`: 手触りの調整値と調整パネル(開発用)。初期値がそのまま製品の値になる。調整パネルは設定画面の開発用の項目(Developer)から開く。同じ所に初回の案内をもう一度出すボタンもある(Debug ビルドはいつも、配布版は option キーを押しながら設定を開いたときだけ出る)。
- `App/Settings/`: 設定画面と、ユーザーが選ぶ値(`Preferences`、UserDefaults に保存)。水の色の選択は `WaterColorPicker` を設定画面と調整パネルで共有する。
- `App/StatusBar/MenuPanel.swift`: アイコンを押すと出るメニュー。標準のメニュー(NSMenu)の中の入力欄はキー入力を受け取れないため、名前をその場で変えられるよう、メニューと同じ見た目のパネルで作っている。
- `App/StatusBar/Onboarding.swift`: 初めて起動したときにアイコンの下に出す案内(引っ張る動きの見本と 1 行)。タイマーを始めるかメニューを開くと、もう出さない。
- `App/Skins/CatFigure.swift`: ねこスキン(試作、Pro にする予定)。ねこを部品(胸・腰・頭・足・しっぽ)の値で描き、形の間を補間して動かす。部品は円・楕円の包み(凸包)でつなぎ、継ぎ目のない輪郭にする(頭は大きめ、体は丸め、しっぽは胴とほぼ平行に後ろへしなる)。待機中は器の縁の中に座ったねこ(白黒のテンプレート画像)。引っ張るとねこだけをつまんで運び、空の縁が残る(`DragController.swift` の `CarriedCat`)。デスクトップの上では濃い色と薄い影で見せ、矢印に隠れないよう少し左下をつまむ。丸からねこの足もとまで、少し曲がった薄い道(ねこの色)が伸びる(`CatCarry`)。離すとねこは向きを変え、その道を駆け上がって(走り始めと丸の手前はゆっくり、途中は速く)縁の中へ溶け込むように飛び込み、カプセルの左端の動物の場所でかがんでから走り出す。右に残った水が残り時間で、ねこの側から減っていく。残りが減るほど速く走る。終わるとその場で座り、カプセルが縮んで待機中の丸に戻る(`StatusItemController` の「ねこ」、`StatusIcon` の「ねこ」)。動物の場所の幅はどの動物でも同じ(`animalZone`)で、動物の形は変えずに大きさをこの幅に合わせる。走っている間のねこはメニューバーのアイコンと同じ色(暗いメニューバーなら白、明るいなら黒)。数字とは場所が分かれているので重ならない。
- `Design/refs/`: 参考にしたほかのアプリの録画(`runcat-runners.mov`: RunCat の走る動物。ねこ・犬・恐竜・スライム・馬)。アプリには入れない。参考にするのは方向だけで、形をまねしない。
- `App/Localizable.xcstrings`: 文字列。
- `App/Assets.xcassets/AppIcon.appiconset`: アプリのアイコン。元の画像は `Design/AppIcon/source.png`(画像生成)。macOS の角丸と影を付けて各サイズに縮めてある。

## リリース

- Mac App Store には iOS 版とは別のアプリとして出す(bundle ID `com.fumi.pulltimer.mac`)。
- fastlane は共通の `fumi-mura/fastlane-shared` を読み込む。Mac のレーンは `bundle exec fastlane mac <lane>`(`build_release` で .pkg、`beta` で TestFlight、`store_listing` で掲載情報)。
- アプリ固有の値は `fastlane/.env`(`.env.example` をコピー。コミットしない)。審査メモ(`APP_REVIEW_NOTES`)もここ。
- 掲載の文章は `fastlane/metadata/{ja,en-US}/`。

## 文字列と言語

- 画面に出す文字は英語をキーにして、日本語訳を `App/Localizable.xcstrings` に書く(開発言語は英語。日本語・英語以外の環境では英語になる)。
- コードでは `String(localized:)` や SwiftUI の `Text("…")` を使い、足した文字は同じ変更でカタログにも足す(`extractionState: manual`)。
- ビルドで文字を抜き出してカタログに書き足す機能は切ってある(`SWIFT_EMIT_LOC_STRINGS: NO`)。Xcode がカタログを並べ替えたり版を上げたりして `git pull` とぶつかるため。
- 調整パネルは開発用なので訳さない(`Text(verbatim:)`)。
- VoiceOver で使えるようにする。メニューバーの項目には残り時間の読み上げを付け、引っ張れない人のためにメニューの「タイマーを始める」から始められるようにしてある。

## デザインのルール

- 枠やカードで囲まない。まとまりは余白と配置で表す。(例外: メニューバーの水の器の縁。水面を見せるための入れ物で、囲みではない)
- セクション見出しを付けない。見出しが必要になるほど項目を増やさない。(例外: 設定画面の開発用の項目に付ける「Developer」。製品の設定と見分けるため)
- 装飾のためのアイコン、絵文字、グラデーション、影、区切り線を足さない。(例外: アイコンを押すと出るメニューは、標準のメニューと同じく、まとまりの間に薄い線を引く)グラデーションは水(メニューバーの丸・カプセル・引っ張る形)にだけ使う(`Water`)。影は、デスクトップの上で文字を読めるようにするなど、機能上必要なときだけ使う。
- 説明文を足さない。ラベルは短くする。
- メニュー項目やボタンの名前に「…」を付けない(「設定…」ではなく「設定」)。
- 記号は意味を伝えるときだけ使う(例: カスタムの色の見本の「＋」)。
- 色は `Theme.base` / `Theme.main` / `Theme.accent` と、標準の `.primary` / `.secondary`、水の色 `Water` だけを使う(`App/Design/Theme.swift`)。
- 動きは意味のある瞬間(引っ張る・始める・残りわずか・終わる)にだけ付ける。それ以外は止めておく。「視差効果を減らす」がオンなら動かさない。
- 数字と英字は SF Pro Rounded(`.rounded`)。残り時間などの数字は等幅数字(`.monospacedDigit()`)。
- 日付は `YYYY.MM.DD`。
