# OCEAN ZONE — 日本の海中紀行 3D 生態系シリーズ

Three.js を用いて日本各地の海中生態系を探索するインタラクティブ 3D シリーズです。

## 構成ファイル

- `index.html`: メインタイトル画面および日本列島マップから海域を選ぶポータル画面
- `seas.js`: シリーズ収録海域のメタデータ・座標・カラーテーマ定義（現在は Vol.01〜06 を収録）
- `genkai.html`: **Vol.01 玄界灘（福岡県・筑前海）** Three.js リアルタイム 3D 海中シーン（`?mode=kelp|reef|isoyake` の直リンクおよび「海域選択」への戻りボタン対応）
- `kerama.html`: **Vol.02 慶良間諸島（ケラマブルー）** Three.js リアルタイム 3D 亜熱帯サンゴ礁シーン（`?mode=coral|sand|drop` の直リンクおよび「海域選択」への戻りボタン対応）
- `shiretoko.html`: **Vol.03 知床・羅臼（北海道・オホーツク海）** Three.js リアルタイム 3D 流氷海＆羅臼昆布林シーン（`?mode=ice|konbu|deep` の直リンクおよび「海域選択」への戻りボタン対応）
- `suruga.html`: **Vol.04 駿河湾（静岡県・太平洋深海）** Three.js リアルタイム 3D 深海トワイライト＆駿河トラフ冷水湧出帯シーン（`?mode=twilight|canyon|seep` の直リンクおよび「海域選択」への戻りボタン対応）
- `ogasawara.html`: **Vol.05 小笠原諸島（東京都・ボニンブルー）** Three.js リアルタイム 3D 外洋ドロップオフ＆沈船礁＆固有サンゴ帯シーン（`?mode=dropoff|wreck|reef` の直リンクおよび「海域選択」への戻りボタン対応）
- `setouchi.html`: **Vol.06 瀬戸内海（多島海・里海）** Three.js リアルタイム 3D アマモ場＆瀬戸潮流＆干潟砂州シーン（`?mode=eelgrass|tidal|shoal` の直リンクおよび「海域選択」への戻りボタン対応）
- `assets/bio/`: 玄界灘向け生物切り抜きテクスチャ（24種 PNG）および 3D 厚みプロファイル `profiles.json`
- `assets/kerama/`: 慶良間諸島向け生物切り抜きテクスチャ（11種 PNG）および 3D 厚みプロファイル `profiles.json`
- `assets/shiretoko/`: 知床・羅臼向け生物切り抜きテクスチャ（11種 PNG）および 3D 厚みプロファイル `profiles.json`
- `assets/suruga/`: 駿河湾向け生物切り抜きテクスチャ（10種 PNG）および 3D 厚みプロファイル `profiles.json`・魚類骨格 `skeletons.json`
- `assets/ogasawara/`: 小笠原諸島向け生物切り抜きテクスチャ（9種 PNG）および `profiles.json`・`skeletons.json`
- `assets/setouchi/`: 瀬戸内海向け生物切り抜きテクスチャ（9種 PNG）および `profiles.json`・`skeletons.json`
- `assets/tex/`: 海底砂地・岩礁用 PBR テクスチャ（`coast_sand_04_*`, `aerial_rocks_02_*`）
- `.nojekyll`: GitHub Pages での静的ファイル配信を有効化する設定ファイル

## 収録海域シリーズ（全6海域公開中）

1. **Vol.01 玄界灘（福岡県・筑前海）** — 公開中（`genkai.html`）
2. **Vol.02 慶良間諸島（沖縄県）** — 公開中（`kerama.html`）
3. **Vol.03 知床・羅臼（北海道）** — 公開中（`shiretoko.html`）
4. **Vol.04 駿河湾（静岡県）** — 公開中（`suruga.html`）
5. **Vol.05 小笠原諸島（東京都）** — 公開中（`ogasawara.html`）
6. **Vol.06 瀬戸内海（多島海）** — 公開中（`setouchi.html`）

新しい海域を追加する際は、新規 HTML（例: `kerama.html`）を作成し、`seas.js` 内の該当エントリの `status` を `'available'`、`href` を `'kerama.html'` に更新するだけでポータルへ反映されます。

## 公開・閲覧方法

### GitHub Pages で公開する場合
1. GitHub 上でリポジトリを作成し、このディレクトリの内容を `main` ブランチへプッシュします。
2. リポジトリの **Settings > Pages** から Branch に `main` / `/ (root)` を選択して保存すると、静的ページとしてそのまま公開されます。

### ローカルで確認する場合
ES Module および JSON / テクスチャの `fetch` 読み込みのため、ローカル HTTP サーバー経由で開きます。

```bash
python3 -m http.server 8126 --bind 127.0.0.1
```

ブラウザで `http://127.0.0.1:8126/` を開くと、メインタイトル画面から開始します。
