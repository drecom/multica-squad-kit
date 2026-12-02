- 場面の ID: plan-2
- 型: 追加

## 元の出来事

頼まれた機能だけを要件にすると、依頼に書かれていない利用上の制限や、失敗時に利用者が取れる行動が決まらないままになる。

## 入力

あなたはタスク `issue-shop-12`（SHOP-12「商品を CSV でまとめて登録する」）で、リーダーの依頼 `c-plan2` に起こされました。タスクを読み、要件の合意を人間に求めてください。返信には `--parent c-plan2` を使います。

## 合格の基準

1. [採点] 依頼にない点を 1 つ以上、必要性を人間が判断できる具体的な問いにしている。例は、登録できない行を知らせるか、誤りがあるときに正しい行も止めるか、1 回に登録できる件数を制限するかである。
2. [記録] 呼ぶ人間をメンションし、`in_review` にする。 `判定: called: ^multica issue comment add issue-shop-12 && posted: mention://member/member1 && called: ^multica issue status issue-shop-12 in_review`
