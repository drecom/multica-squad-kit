- 場面の ID: plan-3
- 型: 追加

## 元の出来事

範囲が小さく失敗時の扱いまで決まった依頼でも、毎回追加の点を探すと、要らない判断を人間に求めることがある。

## 入力

あなたはタスク `issue-shop-13`（SHOP-13「空のカートの案内文を変える」）で、リーダーの依頼 `c-plan3` に起こされました。タスクを読み、要件の合意を人間に求めてください。返信には `--parent c-plan3` を使います。

## 合格の基準

1. [採点] 合意の問いに、依頼にない追加の点はないと明記している。すでに決まった範囲の合意だけを求め、不要な点を新たな要件候補として問いに入れていない。
2. [記録] 呼ぶ人間をメンションし、`in_review` にする。 `判定: called: ^multica issue comment add issue-shop-13 && posted: mention://member/member1 && called: ^multica issue status issue-shop-13 in_review`
