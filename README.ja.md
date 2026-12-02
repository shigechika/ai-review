# ai-review

[English](README.md) | 日本語

Pull Requestを**アドバイザリなAIコードレビュー**にかける、再利用可能な
GitHub Actionsワークフローです。自前のOpenAI互換エンドポイント（Azure AI
Foundry v1 APIで検証済み）を使用します。中央に置いた1つのエンジンを、各
リポジトリから約20行のcallerで呼び出す構成のため、エンジン側の修正はタグを
動かすだけで全callerに届きます。ワークフローファイルをリポジトリごとに
コピーして回る必要はありません。

## 何をするか

PRが開かれるたびに（callerが`synchronize`を有効にしていれば、pushの
たびにも）、エンジンは次の処理を行います。

1. PRのタイトル・説明、**リポジトリのガイダンスファイル**（`CLAUDE.md`・
   `AGENTS.md`・`.github/copilot-instructions.md`）、**変更されたファイル
   の全文**（コードのPRでは、それらがimportしているモジュールも — 7を
   参照）、そしてdiffからレビュー用のプロンプトを組み立てます。リポジトリ
   ルートに**`REVIEW.md`**があれば、それは他の全てより先に注入され、
   デフォルトの着眼点・重大度判定と食い違う箇所ではそちらが優先されます
   —重大度をより厳しくする、特定パスをスキップする、常にチェックする
   項目を追加する、といったリポジトリ固有のルールを書くのに使えます。
   ただし出力フォーマット（指摘のマーカー・重大度の値・ledger）を変える
   ことはできません。存在しない場合は他のガイダンスファイルと同様に単に
   スキップされます。
2. モデルに最大5件までの指摘を求めます。各指摘には、具体的にどの入力・
   状態で失敗するかの説明、重大度（`blocking`または`advisory`）、そして
   厳密な出力フォーマットが要求されます。
3. 2回目の、コストの低い**verifier呼び出し**を行い、各候補の指摘に対して
   反証を試みます。反証できた指摘は、投稿される前に取り除かれます。
4. 生き残った指摘を、それぞれが指す行への**インラインレビューコメント**
   として投稿します。あわせてPRごとに**1件のsticky comment**を維持します。このコメントには、1行の
   verdict（判定）、生き残った指摘、そしてラウンドをまたいで指摘の状態
   （`open`／`fixed`／`dismissed`）を保持する機械可読な**findings
   ledger**が含まれます。一度決着した論点が蒸し返されることはありません。
   実際にレビューが走ったラウンド（スキップされるpushについては次の
   項目を参照）は、PRの末尾に新しいコメントを投稿し、それより前のコメント
   を編集ではなく削除します。この「編集せず削除する」方式のため、初回
   だけでなく該当するラウンドのたびにPRの購読者へ通知が飛びます。また、
   スキップされたラウンドであっても、前のラウンドで削除に失敗したり
   競合したりして取り残された孤立マーカーコメントは掃除するため、
   重複が次のラウンドより先に残り続けることはありません（削除の失敗
   自体はwarningを出して次に進むだけなので、ラウンドの間だけ一時的に
   重複が残ることはあります）。結果として、常に最新のレビュー状態は
   `ai-review`のコメントとしては最新のものになります。ただし、スレッド
   全体の一番下のコメントとは限りません — スキップされたpush自体は
   何も投稿しないため、その後に人間が付けたコメントがsticky commentより
   下に並ぶことがあります。インラインコメントは同じ指摘の別ビューであって
   状態ではありません。sticky commentの投稿に成功した後にだけ投稿し、
   1件ずつ別のAPI呼び出しにしているので1件の失敗が残りを巻き込むことは
   なく、本文に埋めたマーカーで重複を防ぎ、diffに含まれない行を指す指摘は
   インライン化せずsticky comment側に残します。ラウンドごとに貼り直す
   sticky commentと違い、過去のインラインコメントを削除することは
   一切ないため、付いた返信もそのまま残ります。callerテンプレートが
   既に付与している`pull-requests: write`以外の権限は不要です。
5. 2回目以降のpushでは**新しいコミットのみ**をレビュー対象にします
   （compare APIによるdeltaラウンド）。コードのPRに対するドキュメントのみ
   のpushや、すでにレビュー済みのheadへのpushでは**投稿自体を省略**し、
   deltaの情報が不完全な場合は安全側に倒してfull-diffのラウンドに切り
   替えます。
6. **ドキュメントのみのPR**では、docs-modeに切り替わります。この場合は
   ドキュメントの正確さそのものがレビュー対象になり、ドキュメントが
   言及しているソースファイルを（PRのhead時点で）証拠として添付し、
   シグネチャ・デフォルト値・挙動に関する記述をコードと突き合わせます。
   PRが`README.md`または`README.ja.md`を変更する場合は、変更されて
   いない側も（存在すれば）一緒に添付されるため、片方にだけある主張や
   矛盾する主張を検知できます。文体や翻訳の言い回しの違いは意図的に
   対象外で、あくまで「何が主張されているか」だけを見ます。
7. **コードのPR**では、変更されたファイルがimportしているPythonモジュール
   も、変更ファイルの後に別の`Imported file`ヘッダで添付されます。変更
   されていない呼び出し先への呼び出しを、推測ではなく実際のシグネチャと
   突き合わせて確認するためです。解決は構文的に行います（checkoutは
   ありません）: まず相対import、次に変更されたパス自身のパッケージ
   ルートを基準にした絶対import、そしてその後ろでリポジトリルート・
   `src/`・importしているファイル自身のディレクトリをフォールバックとして
   常に試します。テストのみのPRでも対象が見つかり、`tests/pkg/`という
   パッケージが`src/pkg/`を隠すこともなく、スクリプトの`import util`は
   `scripts/util.py`に届きます。候補の実在はパスを1つずつ探るのではなく
   候補ディレクトリの一覧を1回取得して確定するため、スロットを争うのは
   実在するファイルだけです。レイアウトのフォールバックから来た候補は
   ヘッダにその旨を書きます。同名のモジュールを複数のディレクトリが持ち
   うる一方でPythonが解決するのは1つだけなので、「importされたモジュール
   そのもの」ではなく「解決先の候補」として提示します。
   **デフォルトはoff**です。`AI_REVIEW_IMPORTS`を`true`にすると
   有効になります。
   追うのは前方向だけで、
   変更されたコードの呼び出し元は見つけません。プロンプトにもその旨を
   明記し、呼び出し元が見当たらないことを根拠にしないようモデルに
   指示しています。deny-listとバイト予算は変更ファイルと共通で、加えて
   専用のスロット上限（6）があります。
8. **コードのPR**では、ルートの`README.md`と`README.ja.md`をHEAD時点で
   ドキュメントの証拠として添付します。バイト予算は専用のもので、7の
   変更ファイルの予算とも、その件数上限とも別枠です。
   これに伴い、報告基準の「ドキュメントの正確さは報告しない」という除外に
   例外が1つだけ加わります。添付されたREADMEにある具体的な記述を、
   **今回のdiffが**偽にしている場合です。その指摘はdiff側の行に紐づけ、
   READMEのファイル名と行番号を本文に書きます。これはドキュメントレビュー
   ではありません。以前から食い違っていた記述、記述の不足、文章の質、
   そして日英の主張の対応チェックは、いずれもコードのPRでは対象外です
   （対応チェックはドキュメントのみのPRの担当。6を参照）。そのラウンドで
   既に変更ファイルとして添付済みの場合はスキップし、
   `AI_REVIEW_README`を`false`にすれば処理ごと止められます。
9. 報告基準が認める「失敗する入力を示せない」種類の指摘は2つだけで、
   どちらも明示が必要です。1つは8のREADMEチェック、もう1つは
   **diffが残した冗長さ**です。プロンプトに既にあるファイルが提供している
   関数・分岐・定数・パターンをdiffが追加した場合や、既存の経路を
   到達不能にした場合が該当します。いずれも両側の行を引用できることが
   条件で、プロンプト内で指し示せない重複は報告できません。プロンプトが
   持つのは変更ファイルとそのimport先だけで、リポジトリ全体ではないから
   です。
10. **GitHub Copilotのコードレビュー**が既にコメントしている場合
   （botのログイン名で照合する、この1つのレビュアーのみ）、インライン
   コメントとレビュー本文の両方をデータとしてモデルに渡します。同じ指摘を
   繰り返すのではなく、見落としを探させるためです。到着を待つことはせず、
   先に走ったラウンドは単に何も見つけません。信頼できない入力として扱い、
   データとして枠づけし、マーカーの形をした行を除去し、上限を設け、
   verifierには渡しません。**デフォルトはoff**です。
   `AI_REVIEW_PRIOR_REVIEW`を`true`にすると有効になります。

このレビューは**アドバイザリ専用**です。すべての失敗経路がsoft-fail
（黙って諦める）するよう設計されているため、このジョブがPRをブロックする
ことは決してありません。

## クイックスタート

1. リポジトリ（またはorganization）に**secrets**を2つ追加します。

   | Secret | 値 |
   |---|---|
   | `AI_REVIEW_ENDPOINT` | リソースルート（例: `https://<resource>.services.ai.azure.com`） |
   | `AI_REVIEW_API_KEY` | そのリソースのAPIキー |

   **実際の（リソース固有の）**エンドポイントのホスト名はcredentialとして
   扱ってください。エンジン側ではログ出力時にマスクしますが、コード・
   ドキュメント・issueにも書かないようにしてください。上記の`<resource>`
   のようなプレースホルダーであれば問題ありません。

2. リポジトリに`.github/workflows/ai-review.yml`を作成します。

   ```yaml
   name: AI review
   on:
     pull_request:
       types: [opened, reopened, ready_for_review, synchronize]
   permissions:
     contents: read
     pull-requests: write
   concurrency:
     group: ai-review-${{ github.event.pull_request.number }}
     cancel-in-progress: true
   jobs:
     review:
       uses: shigechika/ai-review/.github/workflows/ai-review.yml@v1
       secrets:
         AI_REVIEW_ENDPOINT: ${{ secrets.AI_REVIEW_ENDPOINT }}
         AI_REVIEW_API_KEY: ${{ secrets.AI_REVIEW_API_KEY }}
   ```

   pushのたびではなくPRごとに1回だけレビューしたい場合は、`types`から
   `synchronize`を外してください。

   **任意 — 必要なときの再レビュー。** 終わったジョブを再実行しても、新しい
   コミットはレビューされません。GitHubは元のイベントをそのまま再生し、
   その`head.sha`はPRを開いたときのheadなので、レビュー済みとしてスキップ
   します（2ラウンド目以降でその後PRのheadが進んでいれば、再生された
   古いイベントとしてスキップします）。もう1回レビューしたいとき（`synchronize`を外した状態で修正を
   pushした後や、`AI_REVIEW_HIGH_PATHS`などの設定を変えた後）は、
   `workflow_dispatch`も受け付けてPR番号を渡します。

   ```yaml
   name: AI review
   on:
     pull_request:
       types: [opened, reopened, ready_for_review, synchronize]
     workflow_dispatch:
       inputs:
         pr-number:
           description: "Pull request number to review"
           required: true
         force:
           description: "Review even if the current head was already reviewed"
           type: boolean
           default: false
   permissions:
     contents: read
     pull-requests: write
   concurrency:
     group: ai-review-${{ github.event.pull_request.number || inputs.pr-number }}
     cancel-in-progress: true
   jobs:
     review:
       uses: shigechika/ai-review/.github/workflows/ai-review.yml@v1
       with:
         pr-number: ${{ inputs.pr-number }}
         force: ${{ inputs.force || false }}
       secrets:
         AI_REVIEW_ENDPOINT: ${{ secrets.AI_REVIEW_ENDPOINT }}
         AI_REVIEW_API_KEY: ${{ secrets.AI_REVIEW_API_KEY }}
   ```

   手順2のファイルに、`workflow_dispatch`のブロック、`concurrency`の
   group、`with:`の行を足したものです。`synchronize`を残すか外すかは上と
   同じです。あとは`gh workflow run ai-review.yml -f
   pr-number=123`で、そのPRの**今の**headをレビューします。前回のラウンド
   以降の新しいコミットは、`synchronize`のときと同じくdeltaモードで見ます。
   headが変わっていなければ、`-f force=true`を付けると全体をもう一度
   レビューします。どちらの場合もledgerとラウンドの番号は引き継ぎます。
   dispatchの経路でも同じスキップ（Draft、`release-please--*`、Dependabot）
   を行い、同じリポジトリのPRだけをレビューします（セキュリティモデルを
   参照）。

レビュー機能自体はこれで完成です。Draft PR・`release-please--*`ブランチ・
DependabotのPRは、エンジン側で自動的にスキップされます。

3. **任意 — 公開リポジトリ向けの受け入れ管理。** `pr-gate.yml`は、独立した
   もう1つのreusable workflowです。maintainer・member・collaboratorの
   いずれでもない作成者からのPRを、理由を説明する定型コメントとともに
   クローズし、受け入れられたPRには`ai-review`ラベルを付与します。
   `ai-review.yml`とは完全に独立していて、導入してもレビューの動作や
   タイミングは一切変わりません。この仕組みの役割はスパムや勧誘目的の
   未承諾PRが開いたまま残るのを防ぐことだけで、付与されるラベルはbranch
   protectionや別のworkflowのトリガーなど、好きな用途に転用できます。

   専用のトリガーが必要です。上記step 2の`pull_request`トリガーを流用
   しても動作しません。フォークのPRをクローズしたりラベル付けしたりする
   には、ベースリポジトリの権限を持つtokenが必要ですが、通常の
   `pull_request`イベントはフォークに対してtokenを渡しません。それでも
   流用してしまうと、エラーにはならず、このjobが毎回黙ってスキップ
   されるだけになります。

   ```yaml
   name: PR Gate
   on:
     pull_request_target:
       types: [opened, reopened, closed]
   permissions:
     contents: read
     pull-requests: write
     issues: write
   concurrency:
     group: pr-gate-${{ github.event.pull_request.number }}
     cancel-in-progress: false
   jobs:
     gate:
       uses: shigechika/ai-review/.github/workflows/pr-gate.yml@v1
   ```

   信頼できるかどうかの判定は、維持管理が必要な許可リストファイルでは
   なく、その場で取得できるGitHub組み込みの指標だけで行います:
   `author_association`（`OWNER`／`MEMBER`／`COLLABORATOR`）に加えて、
   **プライベートリポジトリに限り**、PRのheadブランチがフォークでは
   なくこのリポジトリ自身に存在するかどうかも見ます。プライベート
   リポジトリでは読み取れる人は全員あらかじめ招待されているため、
   同一リポジトリ内のPRはそれだけで信頼できます（`author_association`
   だけでは埋まらない実在のギャップを塞ぐためです。組織メンバーシップ
   の公開範囲が非公開に設定されていると、実際には書き込み権限を持つ
   組織メンバーや管理者であっても`author_association`が
   `CONTRIBUTOR`を返すことがあります）。パブリックリポジトリでは
   この判定は一切行いません。パブリックリポでは、base repo内に既に
   存在する2つのブランチ間でPRを開くのに必要なのは読み取り権限だけで、
   それは誰でも持っているため、同一リポジトリのブランチというだけでは
   何の証明にもならないからです。ただし次の2点は特別扱いです。

   - `dependabot[bot]`・`github-actions[bot]`、および同一リポジトリの
     `release-please--*`ブランチは常に除外されるため、通常の依存関係
     更新やリリースのPRがクローズされることはありません。どのみち
     `ai-review.yml`自身のスキップロジックによってレビューされない
     PRに、紛らわしいラベルが付くこともありません。
   - 却下された作成者本人がPRをreopenした場合は同じ判定が再実行され、
     再びクローズされます。一方、それ以外の誰かがreopenした場合は
     その判断を尊重します。GitHubはそもそも十分な権限を持つ人物にしか
     reopenという操作自体を許可しないため、こちら側で改めて権限を
     照会する必要がありません。

   リポジトリ変数`AI_REVIEW_DISABLE_GATE`を`true`に設定すると、caller
   ファイルを残したままこのworkflowを無効化できます。

これで完了です。

## 動作確認

実際のPRを1つ開き、`review`ジョブのログを確認してください。draft・
DependabotのPR・同一リポジトリの`release-please--*`ブランチは、いずれも
エンジン自身がスキップするため確認には使えません。

- `::notice::guidance <file>: sent N of M bytes` — リポジトリに存在する
  ガイダンスファイルごとに1行表示されます。1行も表示されない場合は、
  BASEリビジョンに`CLAUDE.md`・`AGENTS.md`・
  `.github/copilot-instructions.md`のいずれも存在しないというだけなので、
  問題ありません。
- `::notice::REVIEW.md: sent N of M bytes` — BASEリビジョンに`REVIEW.md`
  が存在する場合のみ表示されます。表示されない場合は単にファイルが
  存在しないだけなので、問題ありません。
- `::notice::ai-review context: docs_mode=… delta_mode=… diff=…B …
  review_override=…B … files=… imports=… readmes=… prior_review=… tier=… model=…` —
  実際にモデルへ送った内容を要約した行が1行出力されます。`diff=0B`に
  なっていたり、この行自体が出力されていない場合は、diffの取得に失敗して
  います。
- `::warning::AI_REVIEW_ENDPOINT / AI_REVIEW_API_KEY not set — skipping AI
  review`は、文字通りの意味です。リポジトリに2つのsecretsが設定されて
  いない（または空になっている）か、あるいはこのPRがフォークからのもの
  です（フォークからのPRは仕様上secretsを受け取らないため、常にこの
  メッセージになります）。
- sticky commentも`::warning::`もどちらも出ていない場合は、たいてい
  `::notice::...skipping this round`系のいずれか（ドキュメントのみの
  push、またはすでにレビュー済みのheadへのpush）が出力されています。
  バグを疑う前に、まずログを確認してください。`review`ジョブ自体が
  一度も実行されていない場合は、原因はエンジンより手前にあります。
  caller側の`on:`トリガーの設定や、branch protectionのルールを見直して
  ください。

すべての失敗経路は`::warning::`を出力するだけで、それ以外の目に見える
影響を残しません（アドバイザリ専用という設計によるものです）。専用の
ヘルスチェック用エンドポイントやワークフローは用意していません。複数の
リポジトリでこのエンジンを運用している場合、頼りになるシグナルはレビュ
アーが普段から見ているものと同じです — 直近の実際のPRにsticky comment
が付いているかどうか、それだけです。

## 設定

すべての設定項目は任意です。各設定値は次の順序で解決されます。

**input → （呼び出し元リポジトリの）repository variable → デフォルト値**

| Input | Repository variable | デフォルト値 | 意味 |
|---|---|---|---|
| `language` | `AI_REVIEW_LANG` | `en` | 指摘本文の言語（`en`または`ja`）。マーカー・severity・ledgerはどちらの場合も英語のままです。 |
| `model` | `AI_REVIEW_MODEL` | `gpt-6.2-sol` | エンドポイントに送信するdeployment名。 |
| `reasoning-effort` | `AI_REVIEW_EFFORT` | `high` | レビュアー呼び出しの`reasoning_effort`。センチネル値`off`を指定するとパラメータ自体を送信しなくなります（空文字列はデフォルト値にフォールバックしてしまうため、offスイッチとしては機能**しません**）。 |
| — | `AI_REVIEW_VERIFY_EFFORT` | `low` | verifier呼び出しの`reasoning_effort`（同じ`off`センチネルが使えます）。 |
| — | `AI_REVIEW_DOCS_MODEL` / `AI_REVIEW_DOCS_EFFORT` | 未設定 | **low**ランク（docs-modeのPR）のモデルとeffort（「モデルのランク」を参照）。 |
| — | `AI_REVIEW_HIGH_MODEL` / `AI_REVIEW_HIGH_EFFORT` | 未設定 | **high**ランク（`AI_REVIEW_HIGH_PATHS`に当たるPR）のモデルとeffort。 |
| — | `AI_REVIEW_HIGH_PATHS` | 未設定 | カンマまたは改行区切りのシェルのglob（`*`は`/`にも一致、先頭の`**/`はリポジトリ直下にも一致）。例: `.github/workflows/*,src/auth/*,**/*.sql` |
| — | `AI_REVIEW_IMPORTS` | `false` | `true`にすると、変更ファイルがimportするモジュールを添付します（7を参照）。 |
| — | `AI_REVIEW_README` | `true` | `false`にすると、コードのPRでREADMEをドキュメントの証拠として添付する処理を停止します（8を参照）。 |
| — | `AI_REVIEW_PRIOR_REVIEW` | `false` | `true`にすると、Copilotの既存レビューをプロンプトに流し込みます（10を参照）。 |
| `max-total-file-bytes` | — | `131072` | 添付するファイル全文の合計バイト数の上限。変更ファイルを先に、次にそれらがimportするモジュールを添付します。 |
| `pr-number` | — | 空 | `workflow_dispatch`イベントでレビューするPR（必要なときの再レビュー）。イベント自体がPRを持つ場合（`pull_request`など）は無視します。PRを持たないそれ以外のイベントで指定すると、警告を出してスキップします。 |
| `force` | — | `false` | dispatchした実行で、今のheadがレビュー済みでも、もう一度レビューします。それ以外のイベントでは無視します。 |

呼び出されるワークフロー内の`vars.*`は**呼び出し元**リポジトリを基準に
解決されるため、リポジトリごとの設定（例: `AI_REVIEW_LANG=ja`）にinputの
配線は不要です。リポジトリにvariableを設定するだけで、そのリポジトリの
すべてのレビューに反映されます。

最後の3つは、モデルに渡すコンテキストの供給源を1つずつ切り替えます。
値は`true`または`false`で、未設定なら表のデフォルト、それ以外の値なら
`::warning::`を出したうえでデフォルトを使います。打ち間違いに気づけず
機能が動いていないまま放置される、という事態を避けるためです。3つのうち
2つがデフォルトで**off**なのは、コストが実在する一方で価値がまだ実証
できていないからです。importの追従は候補ディレクトリごとに一覧取得を1回
行い、誰もdiffに含めていないファイルを添付します。既存レビューの再生は、
第三者が書いた文章を持ち込む唯一のコンテキスト源です。READMEの添付だけを
デフォルトonにしているのは、予算が有界で、かつ証拠となる文章をそのリポ
ジトリ自身が書いているからです。

> **非推奨。** `AI_REVIEW_DISABLE_IMPORTS`、`AI_REVIEW_DISABLE_README`、
> `AI_REVIEW_DISABLE_PRIOR_REVIEW`は引き続き機能をoffにし、上の変数より
> 優先されます。既に設定済みのリポジトリの挙動を変えないためです。
> 設定されていると`::notice::`を出力し、少なくとも**2026-12-06**までは
> 読み続けます。このリポジトリのリリース間隔は1時間を切ることもあり、
> ジョブログの1行は定期的に読まれる通知経路ではないからです。
> `AI_REVIEW_DISABLE_GATE`は別物で、`pr-gate.yml`のものなので影響を
> 受けません。

deploymentが`reasoning_effort`をHTTP 400で拒否した場合、エンジンはこの
パラメータなしで1回だけ再試行し、その旨をログに出力します。

### モデルのランク

任意の機能で、変数を設定するまでは動きません。どれも設定しなければ、
これまでどおりすべてのPRを`model`でレビューします。ランクはエンジンが
確かめた事実だけで決め、PRのタイトル・本文・ラベルは使いません。PRが
自分に弱いレビュアーを選べないようにするためです。

| ランク | 条件 | モデル / effort |
|---|---|---|
| high | 変更パス（リネーム前の名前を含む）のどれかが`AI_REVIEW_HIGH_PATHS`に当たる | `AI_REVIEW_HIGH_MODEL` / `AI_REVIEW_HIGH_EFFORT` |
| low | docs-mode（変更パスがすべて`*.md`）で、highでない | `AI_REVIEW_DOCS_MODEL` / `AI_REVIEW_DOCS_EFFORT` |
| medium | それ以外 | `model` / `reasoning-effort` |

- 未設定のランク変数は`model` / `reasoning-effort`にフォールバックします。
- 呼び出し元ワークフローで`model`や`reasoning-effort`を**input**として
  明示した場合は、ランクより優先します。
- ランクは新しいコミット分だけでなくPR全体のファイル一覧で決め、diffの
  大きさでランクを下げることはありません。
- high用のパスを設定しているのにファイル一覧が完全だと確かめられない
  場合（APIの失敗、APIが返す件数を超えるファイル数、実行中のpush）は、highランクに
  します。一覧が不完全なときは、lowランクも選びません。
- verifierはそのランクのモデルを`AI_REVIEW_VERIFY_EFFORT`で使います。
- 実行ログの`ai-review context:`行に`tier=`と`model=`を出します。

## `REVIEW.md`の書き方

呼び出し元リポジトリのルートに置いた`REVIEW.md`は、そのリポジトリに
対するレビュアーのデフォルトの焦点とseverity判定を上書きします。
任意であり、存在しなければ何も変わりません。

### 何のためにあるか

エンジンは`CLAUDE.md`・`AGENTS.md`・`.github/copilot-instructions.md`を
すでに*guidance*（モデルが考慮する背景情報）として読み込んでいます。
`REVIEW.md`が違うのは次の3点だけであり、この3つのどれかに当てはまる
ことが`REVIEW.md`を追加する唯一の理由です。

1. **severity（重大度）。** guidanceでは、ある種類の欠陥を必ずblocking
   にする、と宣言できません。デフォルトの判定基準はblockingを「通常の
   運用で誤った挙動になるもの」に限定し、それ以外をadvisoryに送ります。
   たとえば認証情報がログ行に出ることを無条件でblockingとしたい
   リポジトリは、ここでしかそれを表明できません。
2. **チェックの追加。** デフォルトの焦点、特にドキュメントモードには
   *閉じた*「報告してはいけないもの」リストがあります。そのリストに
   含まれるチェックを復活させられるのはここだけです。デフォルトの
   焦点は「追加」とは衝突しないため、「衝突する場合に勝つ」だけの
   上書きでは何も起きないからです。
3. **拘束力のある抑制。** 「ここではこれは報告する価値がない」は、
   guidanceに書かれている限りヒントにすぎません。同じ文が`REVIEW.md`に
   あると、デフォルトの焦点より優先されます。

書きたい内容がこの3つのどれにも当てはまらないなら、それは`CLAUDE.md`か
`.github/copilot-instructions.md`に書くべき内容です。

### 構成

次の順序で3つのセクションを置きます。

```markdown
# Review rules for this repository

## Always blocking
- ...

## Report even though the default focus would not
- ...

## Never report
- ...
```

### 短く保ち、理由は書き写さない

`REVIEW.md`の上限は8 KiBで、guidance 1ファイルあたりの48 KiBより意図的に
小さくしてあります。これはルール一覧であって2つ目のguidance文書では
なく、デフォルトの焦点の手前に長い上書きが居座ると、このファイルが
担うべき優先度そのものが薄まるためです。このリポジトリ自身の
`REVIEW.md`は約2.7 KBで、この比率が目標であって例外ではありません。

ルールとそのseverityだけを書き、*理由*は`CLAUDE.md`や
`.github/copilot-instructions.md`に置いたままにしてください。それらも
レビュアーに渡っています。上書きは設計上必ず勝つため、説明を二重に
書くことは冗長では済みません。`REVIEW.md`側の古い記述が、guidance側で
修正済みの記述にいつまでも勝ち続けてしまいます。

### 起こしやすい失敗

いずれも`REVIEW.md`を最初に導入したリポジトリで、そのファイルを追加した
プルリクエスト自身のレビューで指摘されたものです。

- **すべてのルールは、レビュアーが実際に受け取るものだけで判定できる
  必要がある。** チェックアウトは行われず、リンクも一切辿りません。
  プロンプトに入るのは、diff、*変更された*ファイルのHEAD時点の内容
  （上記の件数・バイト数の上限に収まる分だけで、deny-list対象は
  丸ごと除外）、baseリビジョンのguidanceファイルと`REVIEW.md`、
  そして**切り詰められた**プルリクエスト本文です（ドキュメントのみの
  プルリクエストでは、加えてドキュメントが引用している未変更の
  ソースが添付されます）。したがって「テストで覆われていない呼び出し
  箇所を指摘せよ」のようなルールは誤爆します。テストファイルは変更
  されていないためプロンプトに存在せず、「プロンプトに無い」ことは
  「リポジトリに無い」ことの証拠には決してならないからです——上限が
  ある以上、*変更された*ファイルですら欠けうります。diff自体で決着が
  つくルールを書き、推測したくなる箇所では明示的にそう書いて
  ください。
- **ルールが実際に支配するコードに範囲を絞る。** 「stdoutに書くな」は
  JSON-RPCをstdoutで話すプロセスには正しく、同じリポジトリにある
  レポート出力*そのもの*がstdoutであるCLIには誤りです。範囲を絞らない
  ルールは正しいコードをblockingの指摘に変えてしまい、しかも上書きは
  guidanceより優先されるため、その区別を説明していたguidanceでは
  救えません。
- **ルールだけでなく根拠も検証する。** ルールが正しくても、それを
  正当化する文が偽であることがあります。出典が「クラッシュしうる」と
  しか言っていないのに「CIが実際に捕まえたクラッシュ」と書く、コードが
  `X || Y`なのに「YではなくX」と書く、といった具合です。このファイルは
  蒸留元のguidanceより優先されるため、ここで誇張した根拠の方が勝って
  しまいます。
- **CIがすでに落とすものを書き直さない。** デフォルトの報告基準は、
  linter・型チェッカ・テストスイートが検出するものをすでに除外して
  います。それを復活させても、レビューの往復が1回増えるだけで新しい
  情報は増えません。書こうとしているルールがすでにビルド失敗になる
  なら、それは**Never report**に入れるべきであって、その上ではあり
  ません。
- **「Never report」の項目は無条件にする。** 「ただしXは報告せよ」を
  くっつけると、それは例外の明確化ではなく矛盾として読まれます。
  同じ状況について沈黙と報告の両方を指示することになるためです。
  報告する側の半分は上のセクションに移すか、例外が消えるまで項目を
  絞り込んでください。
- **冒頭で3つのセクション全体を正確に説明する。** `REVIEW.md`がする
  ことは3つ——findingをblockingにする、デフォルトの焦点が飛ばす
  クラスまで対象を*広げる*、ノイズを抑制する——であり、それより
  少なく名乗る冒頭文はファイル自身の内容と矛盾します。「severityを
  決めるだけ」は魅力的ですが誤りです。中間のセクションが変えるのは
  *何を見るか*であって、どれだけ厳しく採点するかだけではありません。
  レビュアーはこれを指摘します。
- **包括的な抑制が、上に書いた規則を打ち消すことがある。** 現時点で
  最も繰り返された失敗で、別々のリポジトリで2回検出されています。
  「CIがすでに落とすものは報告するな」は一見妥当ですが、blockingに
  した規則もCIで強制されていた場合——テストが検出するコミット済みの
  秘密情報や、失敗するテストを同時に追加している差分での認証情報の
  ログ出力——2つの項目が矛盾し、具体的な方が負けます。「anything」と
  書かず、意図する個別のゲートを列挙し、その抑制がblockingセクション
  の規則には決して適用されないことを明記してください。`REVIEW.md`を
  出す前に、**Never report**の各項目を**Always blocking**の全項目と
  突き合わせて読み、文言が飲み込んでしまわないか確認してください。

### 変更できないもの

出力フォーマットは固定です。findingのマーカー、`blocking`/`advisory`
というseverityの値、findings ledgerは、リポジトリが何を書いても
変わりません。他のツールがそれらをパースしているためです。
`REVIEW.md`が変えられるのは*何を*報告するかと*どの重大度で*報告するか
であって、*報告文をどう書くか*ではありません。

### いつから効くか

他のguidanceファイルと同じく、`REVIEW.md`は**base**リビジョンで読まれ
ます。プルリクエストが、自分自身がレビューされる際のルールを書き換え
られないようにするためです。したがって`REVIEW.md`を追加・変更する
プルリクエスト自身は変更前のルールでレビューされ、変更が効くのは次の
プルリクエストからです。

実際に読み込まれているかは、`review`ジョブのログで
`::notice::REVIEW.md: sent N of M bytes`と、context行の
`review_override=`が0でないことを確認してください。

## セキュリティモデル

完全な理屈は[`ai-review.yml`](.github/workflows/ai-review.yml)のヘッダー
コメントを参照してください。要点は次のとおりです。

- **`pull_request`を使用し、`pull_request_target`は使用しません。**
  攻撃者が制御できるheadに対して、secretsを持った状態でジョブを実行して
  はならないためです。結果として、フォークからのPRにはsecretsが渡らず、
  レビューも行われません（これは意図した挙動です）。
- **`workflow_dispatch`での再レビューは同じリポジトリのPRだけ。**
  dispatchした実行はbaseリポジトリのsecretsを持ちます（dispatchできるのは
  write権限を持つユーザーだけです）。エンジンはこの経路でフォークのhead
  （削除されたフォークを含む）を断るので、`pull_request`がフォークに
  渡さないものをdispatchの経路で渡すことはありません。同じリポジトリの
  headなら、`pull_request`の実行と同じ信頼の区分です。`pr-number`は
  正の整数だけを受け付けます。
- **PRの内容をcheckoutしません。** diffと変更ファイルの内容はGitHub API
  経由で取得し、プロンプトを組み立てるためだけにワークフロー自身が名前を
  決めたプレーンテキストファイルへ書き出します。しかしPRのブランチが
  gitのworking treeとしてcheckoutされることはないため、ファイルのパスや
  種類をPR側が制御することは決してできません（symlinkから
  `/proc/self/environ`を読むといった類の攻撃を防いでいるのはこの点です）。
- **ガイダンスはBASEリビジョンで読み込みます。** モデルを*操縦する*側の
  ファイルは、レビュー対象のPRによって書き換え可能であってはならない
  からです。一方、変更されたファイルとそのimport先の添付は意図的にHEAD
  で読み込みます。こちらはレビューの*対象*とその証拠であり、diffと同じ
  信頼レベルとして扱います。
  ガイダンスのパスは添付ファイルのdeny-listにも含まれているため、PRが
  対象ファイルという経路を使って自分自身のガイダンスを持ち込むことも
  できません。
- **サイズ上限より先にdeny-listを適用します。** 機密情報の形をした
  ファイル（`.env`系・`config.ini`・鍵素材・service accountのJSONなど）
  は、どれだけ小さくても添付されません。バイナリやバルクデータもノイズ
  として除外されます。
- **モデルの出力はコードではなくデータとして扱います。** ファイルに書き
  出してパースするだけで、`eval`することも、workflowコマンドとしてecho
  することもありません。findings ledgerは、再利用される前にサニタイズ
  されます（コメント投稿者によるフィルタリング、JSONの形状検証、ラウンド
  番号付きのid検証）。
- ジョブに必要な権限は`contents: read`と`pull-requests: write`だけです。
  diff経由のプロンプトインジェクションが仮に成功したとしても、起こり
  得る最悪の結果は誤ったアドバイザリコメントが投稿される程度です。

## バージョニング

- リリースは**release-please**が担当します。Conventional Commitsを
  `main`にマージすると、release-pleaseがrelease PRを開くので、それを
  マージすると`vX.Y.Z`タグ・GitHub Release・changelogが生成されます。
- `v1`は**移動タグ**です。`@v1`にピン留めしているcallerには、エンジン
  側の修正が自動的に届きます（リリースワークフローがリリースのたびに
  このタグを動かします）。インターフェースを破壊するような変更を行う
  場合は、メジャーバージョンを上げます。
- ピン留めやロールバック用に、不変の`vX.Y.Z`タグも用意されています。
  `git tag -f v1 <last-good> && git push -f origin v1`とすることで、
  全callerを一括でロールバックできます。ローカルでタグを動かすだけでは
  何も起きません — callerはGitHub上のタグを解決しにいくため、実際に
  効くのはforce pushの部分です。
- **このリポジトリは公開状態を維持する必要があります。** GitHubは
  reusable workflowを、呼び出し元が読み取れるリポジトリからしか解決
  できないため、非公開にすると外部のcallerがすべて壊れてしまいます。

## ライセンス

[MIT](LICENSE)
