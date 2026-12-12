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
- `App/StatusBar/StatusIcon.swift`: メニューバーの丸と、動いている間の残り時間のカプセル。
- `App/Debug/Tuning.swift`: 試作用の調整値と調整パネル。手触りが決まったら固定値にする。

## デザインのルール

- 枠やカードで囲まない。まとまりは余白と配置で表す。
- セクション見出しを付けない。見出しが必要になるほど項目を増やさない。
- 装飾のためのアイコン、絵文字、グラデーション、影、区切り線を足さない。影は、デスクトップの上で文字を読めるようにするなど、機能上必要なときだけ使う。
- 説明文を足さない。ラベルは短くする。
- 色は `Theme.base` / `Theme.main` / `Theme.accent` と、標準の `.primary` / `.secondary` だけを使う(`App/Design/Theme.swift`)。
- 数字と英字は SF Pro Rounded(`.rounded`)。残り時間などの数字は等幅数字(`.monospacedDigit()`)。
- 日付は `YYYY.MM.DD`。
