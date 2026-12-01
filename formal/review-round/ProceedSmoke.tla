---- MODULE ProceedSmoke ----
\* 道具を使えるかを見るための小さな仕様。
\* 設計: docs/formal-review-round.md の「確認のコマンド」
\* リーダーの実行 2 つが proceed の記録を書き、最も早い記録の実行だけが次に進む。
EXTENDS Naturals, Sequences, FiniteSets

CONSTANT Runs

VARIABLES claims, pc, proceeded

vars == <<claims, pc, proceeded>>

Init ==
  /\ claims = <<>>
  /\ pc = [r \in Runs |-> "start"]
  /\ proceeded = {}

\* 記録を書く
Claim(r) ==
  /\ pc[r] = "start"
  /\ claims' = Append(claims, r)
  /\ pc' = [pc EXCEPT ![r] = "claimed"]
  /\ UNCHANGED proceeded

\* 読み直して、自分の記録が最も早いときだけ次に進む
Proceed(r) ==
  /\ pc[r] = "claimed"
  /\ pc' = [pc EXCEPT ![r] = "done"]
  /\ proceeded' = IF claims[1] = r THEN proceeded \cup {r} ELSE proceeded
  /\ UNCHANGED claims

\* すべての実行が終わったあとは、止まるだけにする。行き止まりの報告を避けるため
Finished ==
  /\ \A r \in Runs : pc[r] = "done"
  /\ UNCHANGED vars

Next == (\E r \in Runs : Claim(r) \/ Proceed(r)) \/ Finished

Spec == Init /\ [][Next]_vars

TypeOK ==
  /\ pc \in [Runs -> {"start", "claimed", "done"}]
  /\ proceeded \subseteq Runs

\* 次に進む実行は多くても 1 つ
AtMostOne == Cardinality(proceeded) <= 1
====
