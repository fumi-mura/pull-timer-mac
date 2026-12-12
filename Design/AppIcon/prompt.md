# アプリアイコンの画像生成

`reference.png` は形と構図の指示用のラフ(コードで描いたもの)。画像生成ではこれを参考画像として渡し、下のプロンプトで質感を足す。

## 決まっていること

- 案「2 目だけ」: 引っ張られた水玉。左上の大きな玉(根元)から、細くまっすぐな首が右下へ伸び、先の小さな玉につながる。
- 顔は先の玉に、小さな黒い点の目を 2 つだけ。口・ほっぺ・耳は付けない(動物感は出さない)。
- 色は水の標準色: 上 #D4F6FF → 下 #62C8F4 の縦のグラデーション。背景はとても淡い青白 #F6F8FD。
- 根元の玉に、白い細い弧のハイライトを 1 本。
- macOS のアプリアイコン(角の丸い四角、1024×1024)。

## プロンプト(英語)

```
A macOS app icon, 1024x1024, rounded-square (squircle) shape with a very pale blue-white background (#F6F8FD).
Subject: a glossy, translucent water droplet being pulled. A larger round drop at the upper left
stretches into a thin, straight neck that leads down-right to a slightly smaller round drop.
The smaller drop has two tiny dark navy dot eyes and nothing else: no mouth, no cheeks, no ears.
Water color is a soft vertical gradient from pale aqua (#D4F6FF) at the top to sky blue (#62C8F4) at the bottom,
with gentle refraction, a single thin white curved highlight on the larger drop, and a faint soft contact shadow.
Clean, minimal, calm, slightly cute. Follow the composition of the reference image exactly.
No text, no letters, no extra objects, no outline around the icon.
```

## 生成後

- 背景・水玉・ハイライトを分けた素材にして、Icon Composer でレイヤーにする(ライト・ダーク・色付き・クリアの各表示を確認)。
- 64px 前後に縮めても、目と首が見えるかを確かめる。
