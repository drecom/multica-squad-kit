---- MODULE ReviewRound ----
\* 同じ回を次へ進める約束の仕様。
\* 設計: docs/formal-review-round.md の「モデル」と「設定と期待する結果」
\* 写す先: common/monitor/squad-review-wait（report・settle・status・proceed）、
\*         common/monitor/squad-review-next（decide）、
\*         common/skills/squad-handoff/references/leader-review-reply.md の拾い直し
\* 約束: この回の次の依頼の書き込みは多くても 1 つ（NextWrittenAtMostOnce）
\*
\* 1 つの回を、役の実行 2 つ（RoleRuns）とリーダーの実行 2 つ（LeaderRuns）が扱う。
\* コメントは書き足すだけの並び（log）で、各動作は読むか書くかの 1 つにする。
\* 仮定: 書き込みは 1 つずつ並び、書いた直後から全員が読める。返事は役ごとに 1 つで、回は 1 つ。
EXTENDS Naturals, Sequences, FiniteSets

CONSTANTS
  RoleRuns,             \* 役の実行
  LeaderRuns,           \* リーダーの実行
  Nobody,               \* 実行を持たない動作（Expire）の印
  ProceedNeedsEarliest, \* TRUE: proceed は自分の記録が最も早いときだけ進む（今のスクリプト）
  ExpireWaitsForDecide  \* TRUE: 決める記録の期限は、decide の途中の役がいる間は切れない（仮定 2）

VARIABLES
  log,      \* コメントの並び。要素は [kind |-> 種類, by |-> 書いた実行]
  pc,       \* 実行ごとの手順の位置
  route,    \* リーダーの実行がどの道で入ったか（"none"・"notice"・"pickup"）
  expired,  \* 決める記録の 15 分の期限が切れたか
  lastAct,  \* 直前の動作の名前（反例を読みやすくするための記録）
  lastRun   \* 直前の動作の実行

vars == <<log, pc, route, expired, lastAct, lastRun>>

Runs == RoleRuns \cup LeaderRuns

\* コメントの種類
\*   result: 役の結果          decide: 決める記録     claim: 次へ回す記録（proceed）
\*   ready : 決まらない知らせ   next  : 次の依頼（数えるのはこの書き込み）
Kinds == {"result", "decide", "claim", "ready", "next"}

Idx(k) == {i \in 1..Len(log) : log[i].kind = k}
Has(k) == Idx(k) # {}
Count(k) == Cardinality(Idx(k))
\* 種類 k の最も早い記録を書いた実行（Has(k) のときだけ使う）
FirstBy(k) == log[CHOOSE i \in Idx(k) : \A j \in Idx(k) : i <= j].by

AllReturned == {log[i].by : i \in Idx("result")} = RoleRuns
\* 決める記録があり、期限が切れていない（deciding）
Deciding == Has("decide") /\ ~expired
\* 次へ回し済み（次の依頼か次へ回す記録がある）
Passed == Has("next") \/ Has("claim")

\* 実行が、decide の途中にいる（役の実行は決める記録を書いたあと、リーダーの実行は拾い直しで入ったあと）
MidDecide(r) == pc[r] \in {"reread", "dread", "dwrite"}

Init ==
  /\ log = <<>>
  /\ pc = [r \in Runs |-> "start"]
  /\ route = [l \in LeaderRuns |-> "none"]
  /\ expired = FALSE
  /\ lastAct = "Init"
  /\ lastRun = Nobody

\* 実行 r の位置を変え、動作の名前を残す
Move(r, act, to) ==
  /\ pc' = [pc EXCEPT ![r] = to]
  /\ lastAct' = act
  /\ lastRun' = r

Append1(r, kind) == log' = Append(log, [kind |-> kind, by |-> r])

\* ---- 役の実行（squad-review-wait の report と settle） ----

\* 役が結果を書く
RoleResult(r) ==
  /\ r \in RoleRuns /\ pc[r] = "start"
  /\ Append1(r, "result")
  /\ Move(r, "RoleResult", "wrote")
  /\ UNCHANGED <<route, expired>>

\* 返事を読む。全員が返していて、次の依頼・次へ回す記録・決める記録・知らせがなければ、決める記録を書く側へ進む。
\* 返していない役がいる間は待って読み直すので、位置は変わらない
RoleRead(r) ==
  /\ r \in RoleRuns /\ pc[r] = "wrote" /\ AllReturned
  /\ IF Has("next") \/ Has("claim") \/ Has("decide") \/ Has("ready")
       THEN Move(r, "RoleRead", "done")
       ELSE Move(r, "RoleRead", "mark")
  /\ UNCHANGED <<log, route, expired>>

\* 決める記録を書く
RoleDecideMark(r) ==
  /\ r \in RoleRuns /\ pc[r] = "mark"
  /\ Append1(r, "decide")
  /\ Move(r, "RoleDecideMark", "reread")
  /\ UNCHANGED <<route, expired>>

\* 読み直す。次へ回し済みか、自分の記録が最も早くなければ、decide を流さない
RoleReread(r) ==
  /\ r \in RoleRuns /\ pc[r] = "reread"
  /\ IF Passed THEN Move(r, "RoleReread", "done")
     ELSE IF FirstBy("decide") = r THEN Move(r, "RoleReread", "dread")
     ELSE Move(r, "RoleReread", "done")
  /\ UNCHANGED <<log, route, expired>>

\* ---- decide（squad-review-next）。役の実行もリーダーの実行も流す ----

\* 書き済み（前の回: でこの回を指す次の依頼）を確認する。次へ回す記録は見ない
DecideRead(r) ==
  /\ pc[r] = "dread"
  /\ IF Has("next") THEN Move(r, "DecideRead", "done")
     ELSE Move(r, "DecideRead", "dwrite")
  /\ UNCHANGED <<log, route, expired>>

\* 次の依頼を書く。読みとの間に別の実行が書いていても、確認しない
DecideWrite(r) ==
  /\ pc[r] = "dwrite"
  /\ Append1(r, "next")
  /\ Move(r, "DecideWrite", "done")
  /\ UNCHANGED <<route, expired>>

\* 決められない。役の実行は知らせを書く（post_stop_notice）。リーダーの実行は何も書かず、proceed へ進む
DecideFail(r) ==
  /\ pc[r] = "dwrite"
  /\ IF r \in RoleRuns
       THEN /\ Append1(r, "ready")
            /\ Move(r, "DecideFail", "done")
       ELSE /\ log' = log
            /\ Move(r, "DecideFail", "pread")
  /\ UNCHANGED <<route, expired>>

\* ---- リーダーの実行（squad-review-wait の status と proceed、leader-review-reply.md） ----

\* 回の状態を読む。次へ回し済みなら何もしない。
\* 決まらない知らせがあればそれで起きたので proceed へ、なければ拾い直しで、期限が切れていれば decide から入る
LeaderStatus(l) ==
  /\ l \in LeaderRuns /\ pc[l] = "start"
  /\ IF Passed THEN
       /\ Move(l, "LeaderStatus", "done")
       /\ UNCHANGED route
     ELSE IF ~AllReturned THEN FALSE
     ELSE IF Has("ready") THEN
       /\ Move(l, "LeaderStatus", "pread")
       /\ route' = [route EXCEPT ![l] = "notice"]
     ELSE IF Deciding THEN
       /\ Move(l, "LeaderStatus", "done")
       /\ UNCHANGED route
     ELSE
       /\ Move(l, "LeaderStatus", "dread")
       /\ route' = [route EXCEPT ![l] = "pickup"]
  /\ UNCHANGED <<log, expired>>

\* proceed の読み。次へ回し済みか、知らせがないまま決める記録が生きていれば、何もしない
ProceedRead(l) ==
  /\ l \in LeaderRuns /\ pc[l] = "pread"
  /\ IF Passed THEN Move(l, "ProceedRead", "done")
     ELSE IF ~Has("ready") /\ Deciding THEN Move(l, "ProceedRead", "done")
     ELSE Move(l, "ProceedRead", "pclaim")
  /\ UNCHANGED <<log, route, expired>>

\* 次へ回す記録を書く
ProceedClaim(l) ==
  /\ l \in LeaderRuns /\ pc[l] = "pclaim"
  /\ Append1(l, "claim")
  /\ Move(l, "ProceedClaim", "preread")
  /\ UNCHANGED <<route, expired>>

\* 読み直す。自分の記録が最も早いときだけ次に進む（ProceedNeedsEarliest が FALSE のときは、見えただけで進む）。
\* 拾い直しで入ったリーダーは、書く前に書き済みを確認する。知らせで起きたリーダーは、確認しない
ProceedReread(l) ==
  /\ l \in LeaderRuns /\ pc[l] = "preread"
  /\ IF ProceedNeedsEarliest /\ FirstBy("claim") # l THEN Move(l, "ProceedReread", "done")
     ELSE IF route[l] = "pickup" THEN Move(l, "ProceedReread", "lcheck")
     ELSE Move(l, "ProceedReread", "lwrite")
  /\ UNCHANGED <<log, route, expired>>

\* 拾い直しのリーダーが、書き済みを確認する（前の回: でこの回を指す次の依頼）
LeaderCheck(l) ==
  /\ l \in LeaderRuns /\ pc[l] = "lcheck"
  /\ IF Has("next") THEN Move(l, "LeaderCheck", "done")
     ELSE Move(l, "LeaderCheck", "lwrite")
  /\ UNCHANGED <<log, route, expired>>

\* 次に進んだリーダーが次の依頼を書く
LeaderWrite(l) ==
  /\ l \in LeaderRuns /\ pc[l] = "lwrite"
  /\ Append1(l, "next")
  /\ Move(l, "LeaderWrite", "done")
  /\ UNCHANGED <<route, expired>>

\* ---- 時間と故障 ----

\* 決める記録の期限が切れる。仮定 2: decide の途中の実行がいる間は切れない
Expire ==
  /\ ~expired /\ Has("decide")
  /\ ExpireWaitsForDecide => \A r \in Runs : ~MidDecide(r)
  /\ expired' = TRUE
  /\ lastAct' = "Expire"
  /\ lastRun' = Nobody
  /\ UNCHANGED <<log, pc, route>>

\* 実行が止まる。始まっていない実行と、終わった実行は対象にしない
Crash(r) ==
  /\ pc[r] \notin {"start", "done", "crashed"}
  /\ Move(r, "Crash", "crashed")
  /\ UNCHANGED <<log, route, expired>>

Next ==
  \/ \E r \in RoleRuns :
       RoleResult(r) \/ RoleRead(r) \/ RoleDecideMark(r) \/ RoleReread(r)
  \/ \E r \in Runs : DecideRead(r) \/ DecideWrite(r) \/ DecideFail(r)
  \/ \E l \in LeaderRuns :
       LeaderStatus(l) \/ ProceedRead(l) \/ ProceedClaim(l) \/ ProceedReread(l)
       \/ LeaderCheck(l) \/ LeaderWrite(l)
  \/ Expire
  \/ \E r \in Runs : Crash(r)

Spec == Init /\ [][Next]_vars

TypeOK ==
  /\ log \in Seq([kind : Kinds, by : Runs])
  /\ pc \in [Runs -> {"start", "wrote", "mark", "reread", "dread", "dwrite",
                      "pread", "pclaim", "preread", "lcheck", "lwrite", "done", "crashed"}]
  /\ route \in [LeaderRuns -> {"none", "notice", "pickup"}]
  /\ expired \in BOOLEAN
  /\ lastRun \in Runs \cup {Nobody}

\* 確認する性質: この回の次の依頼の書き込みは多くても 1 つ
NextWrittenAtMostOnce == Count("next") <= 1
====
