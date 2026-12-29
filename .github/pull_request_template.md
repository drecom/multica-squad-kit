## 概要

この変更で変わる動作を書く。

## 理由

変更が必要な理由を書く。

## 確認

- [ ] 関連テスト `bash tests/run.sh <ファイル…>`。全件の条件に当たるときは `bash tests/run.sh`。実行しなかった全件は「CI で確認する」と書く
- [ ] `bash scripts/check.sh`
- [ ] `bash scripts/build-assets.sh --commit HEAD tmp/assets` で配布物と MANIFEST の照合
- [ ] 非公開の一覧による混入の検査
- [ ] 範囲の原本に手順を足した場合、[足す条件](https://github.com/drecom/multica-squad-kit/blob/main/CONTRIBUTING.md#手順を足す条件)に従い、防ぐ失敗（または合意された要件の根拠）、働いた実績、仕組みにしない理由を PR の本文の設計に書いた（根拠のタスクの識別子はタスクのコメントに置く）

## 注意

人間がする作業（人間が確認する成功の条件を含む）と、まだ決まっていないことだけを書く。要件の合意で決め済みのことと、知らせるだけのことは、概要か設計に書く。
