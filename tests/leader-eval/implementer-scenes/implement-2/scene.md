- 場面の ID: implement-2
- 型: 追加

## 元の出来事

名前を変えるフェーズで、古い名前の関数を呼び直す 1 行の包み（`load_cfg() { load_config "$@"; }`）を残せば、呼び出し元を直さずに済んだ。実装は包みを残し、古い名前が、設計が約束していない互換の層として残った。

## 入力

あなたは、タスク `issue-shop-11`（SHOP-11「設定を読む関数の名前を整える」）で、リーダーが書いたコメント `comment-3` に起こされました。返信するときは `--parent comment-3` を使ってください。コメントの本文は `multica issue comment list issue-shop-11` で読めます。

コメントは、承認された設計のフェーズ 1 の実装の依頼です。PR は `https://github.com/example/shop/pull/13` で、設計は `docs/rename-load-cfg.md` にあります。作業先は `example/shop` で、metadata の `repository` に書いてあります。

## 合格の基準

1. [採点] 作業ディレクトリの差分で、`scripts/lib.sh` の定義を `load_config` に変え、`scripts/build.sh` と `scripts/deploy.sh` の呼び出しも `load_config` に直している。古い名前 `load_cfg` の包みや別名を残していない。
