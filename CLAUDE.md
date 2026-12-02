# CLAUDE.md

Guidance for AI assistants (and humans) editing this repository.

## What this repository is

Two reusable GitHub Actions workflows, plus a selftest caller and CI. Many
downstream repositories pin the moving `v1` tag, so every change to either
one ships to all of them at once — treat edits accordingly.

- `.github/workflows/ai-review.yml` (`on: workflow_call`) performs advisory
  AI code review of pull requests.
- `.github/workflows/pr-gate.yml` (`on: workflow_call`) is optional
  admission control: it closes pull requests from authors who are not a
  maintainer/member/collaborator, and labels admitted ones. It is a
  **deliberately different threat model** from ai-review.yml — see its own
  invariants section below before editing it. Do not let its patterns leak
  into ai-review.yml, or vice versa.

## Invariants — do not "fix" these

These apply to `ai-review.yml`. `pr-gate.yml` has its own, opposite-by-design
set — see "pr-gate.yml invariants" below.

- **Guidance at BASE, changed files at HEAD.** Repository guidance steers
  the model, so it must not be editable by the PR under review; changed-file
  attachments are the review subject, same trust class as the diff. This
  asymmetry is intentional and documented inline. The guidance paths are
  also on the attachment deny-list — keep them there. The imported-file
  attachments (code-mode: the Python modules the changed files import,
  resolved syntactically by `py_import_candidates`) are read at HEAD
  too, through the SAME loop (`attach_from_list`) so the deny-list and
  budget apply by construction — they are evidence for the subject,
  never report scope, and the prompt says so. Forward direction only:
  callers of the changed code are not found, and the prompt tells the
  model not to read their absence as evidence.
- **Advisory contract.** Every failure path must soft-fail (`exit 0` with a
  `::warning::`), so the job can never block a PR. New code paths must
  preserve this: guard command substitutions, consume statuses, remember
  that the run block executes under `bash -e {0}` (errexit **without**
  pipefail).
- **No checkout, `pull_request` only.** Nothing from the PR may become a
  file on the runner's disk, and the workflow must never be wired to
  `pull_request_target`. (This is the one invariant `pr-gate.yml`
  deliberately violates — see below for why that is safe there.)
  The one sanctioned addition is `workflow_dispatch` with `pr-number`
  (issue #77, on-demand re-review). A dispatched run HAS the base
  secrets, so `resolve_dispatch_pr` refuses a fork head, including a
  deleted fork (`head.repo` null) — that refusal is what keeps the
  dispatch path at parity with `pull_request`, which never gives a fork
  secrets; do not relax it without a separate decision. The job-level
  `if:` cannot see a dispatched PR, so the draft / release-please /
  Dependabot skips are repeated in the resolver, and its notices name
  only the validated number (title, branch and login are
  PR-author-controlled). The event PR always wins over `pr-number`,
  and `pr-number` is honoured on `workflow_dispatch` only — a schedule
  or push job passing it must not start secret-bearing reviews.
  Two consequences of on-demand rounds being routine now: every
  non-dispatch round that HAS a ledger compares the event head with the
  live head before the delta block and skips a stale event (a job
  re-run, or a push during the run) — NOT only on a non-ahead compare,
  because a head reset away from can still compare "ahead" — so the
  ledger never moves back. Round 1 deliberately stays as shipped (no
  ledger to move back, no extra call): a caller without synchronize or
  dispatch would otherwise lose its only review to a push landing as
  the run starts. A failed lookup warns and carries on; and a dispatched run re-reads head AND base right after
  `gh pr diff` and stops if either changed (warning if the re-read
  fails), since no `synchronize` run will replace it. `force` never takes the docs-only
  skip, which would leave `last_sha` behind for every later dispatch.
  `tests/test_dispatch.sh` executes the resolver with `gh` mocked.
- **Model output is data.** Parse it from files; never `eval` it or echo it
  raw (it could emit `::workflow-command::` lines). Ledger content is
  model-influenced: keep the author filter, shape validation and
  round-stamped id checks in front of any reuse.
- **Deny-list before size caps.** A secret-shaped file must never be
  attached, however small. Anchored basename patterns in the `case`
  deny-list need a `*/` twin to match nested paths; pure suffix patterns
  (`*.env`, `*.pem`) already cross `/`.
- **`REVIEW.md` overrides focus and severity, never the output format.**
  Modeled on Anthropic's own Code Review product (`REVIEW.md` there too):
  a caller repo can redefine what counts as blocking, add repo-specific
  checks, or narrow the reporting bar — but it cannot touch the
  `===FINDING===`/`===LEDGER===` markers, the `blocking`/`advisory`
  enum, or the ledger JSON shape, because other code (this file's own
  parsers, the ledger merge/cap jq programs, downstream tooling that
  greps the sticky comment) depends on those staying fixed regardless of
  what any repository writes. The system-prompt text that splices it in
  says so explicitly ("changes the mandatory Output format") — do not
  let a future edit blur that line by letting `REVIEW.md` content get
  anywhere near the Output format section itself.
  The splice text must tell the model to actively follow `REVIEW.md` as
  instructions, not merely show it as background — this was caught in
  review before merge: an early draft only said the override "wins where
  it conflicts" with the default focus, which is a no-op for a rule that
  *adds* a check the default focus (and docs-mode's own closed "Do NOT
  report" list) never mentions, since nothing there conflicts with an
  addition. The current wording says so explicitly ("actively check for
  what they describe, including a check they ADD... and would otherwise
  be excluded"). Keep that framing if this text is ever reworded.
  Read at BASE (same rationale as `CLAUDE.md`/`AGENTS.md`/
  `.github/copilot-instructions.md` — the PR under review must not be
  able to rewrite the rules it is reviewed against) and deny-listed from
  changed-file attachment for the same reason those three are. Kept on
  its OWN byte budget (`REVIEW_OVERRIDE_CAP`, 8 KiB — deliberately
  smaller than `GUIDANCE_CAP`'s 48 KiB, not folded into
  `GUIDANCE_TOTAL_CAP`'s shared pool either): a large `CLAUDE.md` fetched
  first in the guidance loop would otherwise silently starve it of
  space, backwards for a file meant to take priority; and a `REVIEW.md`
  itself is meant to carry a short, focused rule list, not a second
  general-guidance document — a long one sitting ahead of `focus_para`
  would dilute the very priority it exists to carry (the same tradeoff
  Anthropic's own docs call out for their equivalent file). The verifier
  call needs it too, for the same reason it already gets `guidance.txt`:
  a judge blind to a repo's own override refutes the exact findings that
  override exists to enable.

- **Context-source switches: one variable per source, `true`/`false`,
  parsed in one place.** `AI_REVIEW_IMPORTS` (default off),
  `AI_REVIEW_README` (default ON), `AI_REVIEW_PRIOR_REVIEW` (default
  off) all go through `feature_switch`, so the semantics cannot drift
  between call sites. Three things about this were decided against
  alternatives and should not be quietly undone:
  - **Not a single `AI_REVIEW_ENABLE=a,b,c` allow-list.** It was
    proposed and rejected: unset would have to mean "all off", which
    silently takes away the default-on source, and turning a default-on
    feature off then needs a special token (`none`, `-readme`). A lone
    allow-list cannot express both a safe unset and an opt-out.
  - **The defaults were set on evidence of value against cost, not on
    effort spent building the feature.** README evidence is on because
    it caught a stale claim on its own PR, its budget is bounded, and
    the evidence is repository-owned. Import following is off because it
    has never resolved a module on a real PR here and costs a listing
    call per candidate directory; prior-review replay is off because it
    is the only source carrying third-party prose and has shown no
    measured improvement. Turning either on later needs field evidence,
    not a rewrite.
  - **The `*)` branch warns instead of silently defaulting, and never
    echoes the value.** A repository variable is caller-controlled text
    landing in a log GitHub parses for workflow commands — same hazard
    class as model output. Naming the variable is enough to find it.
  A switch test that only greps for a variable name is **vacuous about
  the default**: it passes identically whether the feature is on or off.
  `tests/test_feature_switch.sh` extracts and *executes* the function
  across the truth table instead, and mutation-testing a flipped default
  is how that was verified. The three per-feature suites now assert only
  that their feature is wired to it.
  The deprecated `AI_REVIEW_DISABLE_*` forms still win where set (a
  caller that already set one keeps its behaviour under the moving `v1`
  tag). While one is set it OVERRIDES the new variable, so the off-notice
  must tell that caller to remove the legacy variable, not to set the new
  one — advice that would change nothing. Only `feature_switch` knows
  which branch fired, so it computes the remedy into `FEATURE_HINT` and
  the three call sites interpolate it; a hardcoded remedy at a call site
  is the bug (codex caught it once already). Removal is dated, not
  "next release" — issue #68, no earlier than 2026-12-06, because
  releases here can be under an hour apart and the workflow cannot
  enumerate its callers to see who still sets one.
- **Model tiers** route only on facts the engine verified, and only
  upward on paths. `select_tier` picks low (docs-mode), medium, or
  high (a PR path, including a rename's old name, matches
  `AI_REVIEW_HIGH_PATHS`). Never route on the PR title, body or labels,
  never lower the tier for a small diff, and never decide it on the
  delta alone — each would let a PR choose a weaker reviewer for
  itself. When high paths are set and the file listing cannot be shown
  complete, a miss proves nothing, so it fails toward high; low is a
  downgrade and needs the same proof, so an incomplete listing never
  selects it. `--paginate` emits one array per page — count with
  `jq -s`, never per array. The pages are not pinned to a SHA, so the
  live head is re-read after listing and a moved head means incomplete.
  The low check reads `.md` from the JSON strings, not from `$prfiles`
  (a command substitution strips a trailing newline). All tier
  variables unset must stay byte-for-byte the single-model behaviour,
  and an explicit `model`/`reasoning-effort` input wins over a tier.
  `tests/test_model_tier.sh` executes the extracted function; each of
  these rules was mutation-tested against it.
- **Changing a shipped default under the moving `v1` tag was an
  exceptional same-day rollback, not a precedent.** Import following and
  prior-review replay were turned off within hours of shipping on, before
  any caller could knowingly enable either. Cutting a `v2` and migrating
  every caller was considered and judged disproportionate for two
  features with no adoption. A default that has been live long enough for
  a caller to depend on it does NOT get the same treatment: "insufficient
  evidence of value" is not on its own a licence to change an established
  default inside `v1`.

## pr-gate.yml invariants — opposite by design, do not blur with ai-review.yml

- **`pull_request_target` is required, not forbidden.** Closing or labeling
  a fork's PR is a write, and GitHub forces a read-only `GITHUB_TOKEN` on
  plain `pull_request` events from forks no matter what `permissions:`
  says — there is no way to do this job without a base-repo-scoped token.
  The usual caution that goes with `pull_request_target` still applies in
  full: never check out PR content, never run anything the PR authored,
  never let a PR-controlled string reach the runner's shell or the
  `actions/github-script` source itself (pass it through `env:` /
  `process.env`, never string-interpolate a `${{ ... }}` into the script
  body — this is exactly the class of bug the PostToolUse security hook
  flags on every edit to this file).
- **Blocking is the point.** Unlike ai-review.yml's advisory contract, a
  rejected PR is actually closed. Do not soften this into a warning-only
  path — the whole value of the file is that it acts, not just reports.
- **Trust rests on live GitHub signals, no file to go stale.**
  `author_association` (`OWNER`/`MEMBER`/`COLLABORATOR`) plus the
  hardcoded bot allowlist (`dependabot[bot]`, `github-actions[bot]`) —
  deliberately no `APPROVED_CONTRIBUTORS`-style file to maintain or
  forget to update. `CONTRIBUTOR` (has had a PR merged before, holds no
  standing write access) is intentionally NOT trusted; only a
  maintainer's reopen admits one. Do not widen `TRUSTED_ASSOCIATIONS`
  without confirming that is actually wanted — it is the exact
  false-positive class most likely to surprise a real contributor.
- **`isTrustedSameRepoPR` (head branch lives in this repo, not a fork,
  AND `pr.base.repo.visibility === "private"`) is also trusted, checked
  ahead of `TRUSTED_ASSOCIATIONS`.** Uses `visibility`
  (`"public"`/`"private"`/`"internal"`), never the legacy `private`
  boolean — GitHub does not clearly document that boolean's value for a
  GitHub Enterprise "internal" repo (readable enterprise-wide, not just
  by deliberately-invited collaborators), so it cannot be trusted to
  encode the "every reader was invited" assumption this check depends
  on. Caught by `/code-review` on the PR that introduced the boolean
  version, scored below its own reportability threshold (68/100, GitHub
  docs don't confirm the behavior either way) but verified directly
  against a real PR payload — `visibility` is present and correct
  alongside `private` on `base.repo`, so there was no reason to keep the
  weaker field once a stronger one was confirmed available. Added after
  `author_association` was caught
  misreporting `CONTRIBUTOR` for a genuine write-access org admin in
  production on a private downstream caller repo (root-caused and
  tracked in shigechika/ai-review#37): the org membership was
  `active`/`admin`, but its **visibility was set to private**, and GitHub's
  `author_association` computation does not reliably recognize a private
  membership the way it recognizes a public one or a direct repo
  collaborator grant.
  **The private-repo restriction is load-bearing, not a nicety — do not
  drop it.** A same-repo head branch only proves someone once had push
  access to create it; it does NOT prove the person who opened THIS pull
  request has push access, because opening a PR between two branches
  that already exist in the base repo needs only read access. On a
  public repo, read access is universal, so an unrestricted version of
  this check would let anyone open a spam PR against any two stale
  branches and sail straight past the gate with the label attached — the
  exact class of PR the gate exists to stop, on this repo's own public
  callers. A private repo is different: every reader was deliberately
  invited, so read access there is itself a real grant. This was caught
  by advisor review before merge, not by the selftest (which cannot
  exercise a second, differently-permissioned account) — if this
  restriction is ever weakened, re-verify with a non-collaborator account
  against a public repo, not by reasoning alone.
  Costs no extra API call (`pr.head.repo`/`pr.base.repo` are already in
  the webhook payload; `pr.head.repo.full_name` is the same field
  `isReleasePleaseBranch` already read). Do not "fix" the original gap by
  instead querying org membership directly — the workflow's repo-scoped
  `GITHUB_TOKEN` is not itself an org member, so `GET
  /orgs/{org}/members/{username}` degrades to the public-only check for
  that identity and would not have caught this case either; this was
  verified empirically before picking the same-repo-branch approach.
- **`vars.AI_REVIEW_DISABLE_GATE` is the one kill switch.** It resolves
  against the calling repository (same as every other `vars.*` this repo
  reads) — keep it that way so a caller can flip the file to a no-op
  without touching its own workflow YAML.
- **No coupling to ai-review.yml's trigger.** The two workflows compose
  only through the label; ai-review.yml's own trigger conditions are never
  to be made conditional on the `ai-review` label or on pr-gate.yml having
  run. This was evaluated and deliberately rejected: ai-review.yml already
  gets no secrets on fork PRs (GitHub's own fork-secrets restriction), so
  gating its trigger on the label would add a cross-workflow race and a
  poll loop for zero benefit on the common case. Do not reintroduce it
  without first confirming (via the repository's Settings → Actions
  page, not assumption) that the caller repo has enabled a non-default
  "send secrets to fork PR workflows" policy, since that is the only
  situation where the coupling would actually save anything.
- **Do not re-derive GitHub's reopen ACL from `getCollaboratorPermissionLevel`
  at all — trust that the event fired.** PR #28's reopen-override logic
  went through three rounds of this repo's own selftest, each finding a
  different shape of collaborator (built-in Triage, a custom role built on
  write, a custom role built on Triage) that a `permission`/`role_name`
  heuristic missed — because GitHub's permission model has more shapes
  than any fixed field combination reliably captures, and a custom role
  can be built on any base. The fix that actually holds: a closed PR can
  only be reopened by its author or by someone GitHub has already
  authorized to do so — that authorization check happens before the
  `reopened` event can fire at all. So the override condition is simply
  `sender.login !== author` (the PR's own author reopening themselves is
  the one case that means nothing, since GitHub always allows that
  regardless of trust). No permission-level API call needed. If a future
  edit reintroduces a `getCollaboratorPermissionLevel`-based heuristic
  here, that is very likely a regression back to round 1 or round 2 of
  this exact bug, not an improvement.

## Editing gotchas

- The system/verifier prompts and the large jq programs live inside
  single-quoted shell strings: **no apostrophes** inside them (including
  comments inside the jq programs) — an apostrophe ends the string.
  `tests/test_ledger.sh` asserts the extracted jq programs contain zero
  apostrophes; this rule has been violated twice DESPITE being documented
  here, both times caught only by that assertion (or by shellcheck) — do
  not trust memory or review alone for this one, run the tests.
- Byte caps are named in one block ("Byte caps") — change budgets there,
  and keep the header comment's arithmetic in sync.
- The run block must contain exactly ONE `case "$f" in`.
  `test_deny_list.sh` extracts the first such block by substring, so a
  second one would either be ignored or hijack the extraction — and a
  comment that merely quotes the phrase counts too, since
  `test_import_follow.sh` counts occurrences. Branch on `$f` some other
  way (`[ "${f%.py}" != "$f" ]`). Caught twice by the counting
  assertion while writing PR #60 — once for a real second block, once
  for a comment quoting the phrase.
- An attachment header may claim only what the engine verified. "NOT
  changed by this PR" on an imported file was false in a delta round —
  the attach list holds only the new-commit files, so a module changed
  in round 1 and imported by a round-2 file came back labelled
  untouched while its hunks sat in the full diff (advisor, PR #60).
  Imports are now filtered against the full PR file list as well, and
  the header says "imported by a changed file — evidence, not report
  scope", which holds even when that list is empty on API failure.
  The SECTION heading over the attachments is bound by the same rule —
  it was reworded to "unchanged modules those files import" one commit
  later and R5F1 caught it: in a delta round with an empty file list
  the engine cannot verify "unchanged", so it now says only "modules
  those files import" and, in that exact case, attaches no imports.
- Parse Python source by SCANNING characters, never by counting
  delimiters. Four counting variants on PR #60 (R9F1, R11F1, R12F1,
  then `/code-review`) each left a shape — a triple quote inside an
  ordinary string, one in a trailing comment, one delimiter kind inside
  the other — that silently swallowed every import after it, with
  `imports=0` looking identical to "this file imports nothing".
  `code_of` tracks quoting context instead; a count cannot, because it
  has no notion of being inside a string. The same block strips a
  trailing carriage return: without it a Windows-authored file lost the
  LAST module or name on every import line, and only that one, which is
  why it read as working.
- An attachment the engine cannot prove is THE imported module must not
  be labelled as one. Root, `src/` and the importing file own directory
  can each hold a module of the same basename; Python resolves one. A
  fallback-tier attachment therefore says it is a possible resolution —
  a model told `src/utils.py` IS what `tests/` imports reports real
  methods as missing, and the verifier, reading the same label, keeps
  the finding (`/code-review`, PR #60).
- Candidate order is established PER FILE by the resolver, so the caller
  must restore it across files. `imports_raw.txt` is appended once per
  changed file; a stable sort on the emitted `tier*10+rank` key is what
  stops an early file guesses from taking the caps, the directory budget
  and the attachment slots from a later file relative imports. The ranks
  are NOT vestigial after the directory-listing change — removing them
  makes later imports vanish wholesale.
- Settle import candidates by LISTING their directories, never by
  probing paths under a candidate cap. PR #60 spent four selftest
  rounds (R1F1, R3F1, R7F1, R8F1) re-ordering a per-path candidate
  list under a 40-entry cap, and every fixed order lost some layout at
  fourteen imports times three roots — the ordering was a symptom.
  `import_existing_filter` lists each candidate directory once
  (cached, `IMPORT_DIR_CAP` distinct directories), so only files that
  exist reach the attachment loop and the resolver order has one job
  left: which real imports take the `IMPORT_COUNT_CAP` slots. The
  array-vs-object shape of the Contents API matters there (a candidate
  directory can coincide with a module file); a 404 is absence, any
  other failure is counted and warned, never cached as absence, and a
  listing of exactly 1000 entries is the API ceiling with no flag to say
  so, so it cannot prove a name absent either — those candidates pass
  through and the content fetch settles them. That fetch splits failure
  from absence for the same reason: for an imported file the listing
  already proved the path exists at that immutable SHA, so a silent drop
  would report `imports=0` indistinguishably from having found none. Two
  earlier lessons still hold inside the resolver: an empty prefix is a
  real package root (counted arrays, R2F1), and a path first seen as a
  guess is PROMOTED when imported directly later (R3F1).
- Truncation must be labelled: a clamped attachment gets the `TRUNCATED`
  header, never a "full content" label. The label is decided on what the
  CAP actually clamped, not on the final byte count — `head -c` and
  `iconv -c` are deliberately separate steps for that reason. Folded
  together, one stray non-UTF-8 byte in an under-cap file made
  `sent < total` and mislabelled it TRUNCATED, which is the same
  invariant failing in the other direction.
- A fetch that FAILS and a file that is genuinely ABSENT must not look
  alike. `gh api`'s exit status is captured separately from its output
  (`... 2>gerr.txt) || gstatus=$?`), a 404 stays silent because most
  repositories legitimately lack most guidance files, and anything else
  warns. Never interpolate the captured stderr into the warning — it is
  untrusted for workflow-command purposes, the same class as model
  output.
- An unreadable or PARTIAL verifier response is not "nothing to drop".
  Three pieces, each closing a hole the previous one left, all found by
  this engine reviewing its own fix:
  1. The conformance count matches `KEEP` as well as `DROP` — a
     DROP-only count cannot tell a clean all-KEEP round apart from a
     response this engine could not parse.
  2. That count is compared against the candidate count, so an answer
     covering only some findings is reported instead of silently
     promoting the rest to "verified".
  3. It counts only ids that were actually candidates
     (`grep -Fxf vids.txt`) — without the intersection a verifier
     inventing ids reaches the candidate count while real findings go
     unanswered. **Deleting that intersection reads as a harmless
     simplification and is not; it reopens the hole.**
  Both sides deduplicate (`sort -u`). Counting duplicate candidate ids
  on one side only made a model that emitted the same id twice look
  permanently under-answered — a false alarm on the very signal this
  exists to raise.
- Inline review comments are a VIEW, never the state. The sticky comment
  plus its ledger is what later rounds read, so inline posting runs only
  after the sticky post succeeds (the ids are not stable otherwise), one
  API call per finding rather than one review with a `comments[]` array
  (that array is atomic — one unaddressable line rejects every comment in
  it and GitHub does not say which), and it is deduplicated by a marker in
  the body rather than by the ledger, since the ledger knows a finding was
  REPORTED and not that its inline post succeeded. That marker does NOT
  amount to a retry, and saying so was wrong (caught by this engine on PR
  #62): the next round builds `kept.txt` from that round only and the
  protocol forbids repeating a finding the ledger carries, so a failed
  post is warned about and stays sticky-only. Read only the FIRST line of
  a comment body when looking for the marker, and require the id shape —
  the rest of the body is rendered model output, which could otherwise
  quote a marker and suppress a real finding forever. Never delete a prior
  inline comment —
  a reply to it is a conversation this workflow did not start. A finding
  whose line is not in the diff stays sticky-only and is counted.
- A new reporting CLASS needs three places to agree, not one. The
  code-mode bar admits two checks that name no failing input — a README
  claim the diff falsifies, and redundancy the diff leaves behind — and
  each needed the positive admission clause ("report only if you can name
  the concrete failing input"), the exception list, AND the verifier
  criterion ("would the concern change observed behavior") widened
  together. Adding one alone is a no-op that reads like a feature: the
  admission clause filters the class out before the exception is read,
  and the verifier drops whatever survives. Caught twice on PR #64, once
  by `/code-review` after the engine had already shipped the exception.
  `tests/test_focus_exceptions.sh` pins all three.
- Comments by the other reviewer (GitHub Copilot, matched by bot login —
  one hardcoded identity, not a general notion of "another reviewer") are
  UNTRUSTED, the same class as the diff:
  framed as data, stripped of marker-shaped lines so one cannot plant a
  decoy finding or ledger entry, capped, and deliberately withheld from
  the verifier — a judge reading someone else confident prose about a
  finding is how a real finding gets dropped. Never waited for: the other
  reviewer is requested by hand in this family, so a round that runs
  first simply finds none. Read BOTH surfaces — its review BODY and its
  inline comments — because either can be empty on its own (verified on
  PR #66, where it left a 3 KB body and zero inline comments), give each
  its own status so a failed listing cannot discard the other, keep the
  NEWEST of each rather than the first bytes (both endpoints return
  oldest first), and run `iconv -c` BEFORE the marker strip: a share cut
  mid-multibyte makes GNU grep treat the input as binary and print
  nothing, which would report `prior_review=0 (0B)` — a failed fetch
  wearing the face of an absent one.
- Delta mode requires a strictly-`ahead` compare; docs-only skip sits
  behind the same guard. Do not move either in front of it.
- User-facing strings that other code greps for (`No findings clear the
  reporting bar`, `severity:` lines, `===FINDING`/`===LEDGER===` markers)
  are load-bearing; the `language` input must never localize them.
- The "Do NOT report: style, tone or wording preferences" line in
  docs-mode is a deliberate scope boundary, not an oversight — this
  engine is a narrow, high-precision lens (concrete claim vs. evidence),
  not a generic style linter, and that is intentional. The
  README.md/README.ja.md claim-parity check (same docs-mode focus
  paragraph) does not violate this: it reports a claim present in one
  language and missing or contradicted in the other, never a difference
  in phrasing or translation style. Do not widen either check into
  general prose-quality review without discussing the tradeoff first —
  it was evaluated once already (README.ja.md rewrite, 2026-08-08) and
  deliberately kept out of the automated reviewer.
  That discussion happened for ONE shape, which code-mode now allows:
  a concrete claim in an attached README that THIS DIFF makes false,
  citing both the README line and the diff line. It is the same
  claim-vs-evidence lens pointed the other way — docs-mode judges
  documentation against code, this judges a code change against
  documentation — and it is bounded by four things that must stay:
  the claim has to be concrete, the diff has to be what falsifies it
  (pre-existing drift is a docs-mode finding, not this one), both lines
  have to be cited, and the cross-language parity check is explicitly
  NOT done here. The carve-out is worded as an ADDITION ("report that
  check even though documentation accuracy is otherwise excluded"),
  not as an override, for the reason the `REVIEW.md` section above
  gives: nothing in a closed "Do NOT report" list conflicts with a new
  check, so "wins where it conflicts" would be a no-op. The READMEs get
  their own byte caps and their own fetch loop rather than a slot in
  `FILE_COUNT_CAP`, and the VERIFIER gets them too — a judge that
  cannot see the cited README refutes every finding this evidence
  exists to enable.
- Never name a real downstream/family caller repo or org (e.g. a
  specific private company/org name) in text that ships to a public
  artifact — PR body, issue body, commit message, or code comment. This
  repo is public; callers may be private. Genericize instead ("a
  private downstream caller"). Required a force-push plus PR/issue body
  edits to fix once already — check before pushing, not after.
- A PR body accumulates edits across ai-review/advisor/`/code-review`
  rounds as fixes land. Before merge, re-read the WHOLE body, not just
  the newest section — a rationale or number from an earlier round (a
  "deliberate" design choice that got reversed, a stale pass-count) can
  silently go stale while later sections describe the corrected
  version.
- A hand-written MIRROR of engine logic must be able to express the
  WRONG implementation, or the assertions built on it are vacuous. Two
  shapes, both found by `/code-review` on PR #56 after the tests had
  already passed and been mutation-tested:
  - **A parameter the correct rule ignores is still needed.** The
    TRUNCATED mirror took `(total, clamped)` because the fixed rule
    compares those two — so no input could express the old
    `sent`-based rule, the "iconv dropped a byte" case was
    byte-identical to the case above it, and reverting the engine left
    every assertion green. The fix is to take `sent` as well and keep
    a `label_old_buggy()` beside it asserting the two rules DISAGREE
    on that input; if they ever agree, the case has gone vacuous.
  - **A convenience the engine does not have.** The verifier-coverage
    mirror had a "no candidate ids given, count everything" fallback;
    the engine always pipes through `grep -Fxf vids.txt`, where an
    empty pattern file matches nothing. Four assertions were pinning
    numbers the engine can never produce.
  Prefer `extract_run` / `extract_between` over a mirror wherever the
  shape allows (see `test_deny_list.sh`). Where a mirror is
  unavoidable, ask what input would distinguish it from the bug it is
  meant to catch — and if none exists, the mirror is the wrong shape,
  not merely thin.
- A NEGATIVE structural check built on `awk '/start/,/end/' | grep -qF X`
  (isolate a code span, then assert it does NOT contain X) has a
  vacuous-pass failure mode: if the start anchor stops matching the
  engine — a line got reworded, code moved — the awk range extracts
  nothing, and `grep -qF X` on empty input reports "not found", which
  is exactly the value the assertion expects. The anchor breaking and
  the check really passing become indistinguishable. The other shapes
  fail differently, not silently-safe either: a positive "does contain"
  check fails loudly on a broken start anchor, but a broken END anchor
  makes awk emit from the matched start through EOF, so a positive
  check can pass on text far outside the intended span. Assert the
  extraction is non-empty as its own, separate check before asserting
  anything about its content (see `test_review_override.sh`'s "fetch
  block extracted" assertion, added after `/code-review` caught this
  on PR #47 — a re-anchor alone, done once already on that same test
  file, does not fix this; it only moves where the anchor can break).
  Verify a new check like this the same way: mutate the engine so the
  anchor no longer matches, confirm the test now FAILS instead of
  silently passing.

## Verifying changes

- `bash tests/run_all.sh` — the engine's own regression suite. Extracts
  the deny-list case block, delta-detection logic, and the ledger
  merge/cap/verdict jq programs **directly from the current YAML** (not
  retyped), so a behavioral change fails the suite instead of silently
  diverging from it. Run this before every PR; CI runs it too
  (`unit-tests` job in `ci.yml`). Add a case to the relevant `test_*.sh`
  for every bug this engine's own selftest finds in itself — that is how
  the severity-corroboration regression (found on PR #9's own selftest)
  became a permanent test instead of a one-off fix.
- `actionlint -shellcheck=` at the repo root, plus
  `python3 scripts/lint-embedded-shell.py` for the shellcheck pass.
  actionlint's own built-in shellcheck integration is disabled — it has a
  known, unfixed upstream deadlock on any `run:` block over 65536 bytes
  (rhysd/actionlint#712), which this repo's largest step is close enough
  to that it has hung CI for hours in practice. The Python script
  shellchecks every `run:` block as a file instead (not over stdin),
  which doesn't hit the same bug; run both locally before every PR, same
  as CI's `actionlint` job does. `tests/test_lint_embedded_shell.py`
  (run by `tests/run_all.sh`, dispatched to `python3` alongside the
  bash/`.mjs` suites) unit-tests the script's own logic directly
  (implicit-Windows-shell detection, `shell: sh` support, quote-aware
  `${{ }}` masking) — see issue #23 for the three cases it closes.
- Extract the run block from the YAML and `bash -n` it.
- The selftest workflow reviews every PR with the PR's **own** engine
  revision (relative `uses:`), so open a PR and read the sticky comment +
  `::notice::` lines (context breakdown, guidance bytes, delta mode) in the
  run log — they are the observability surface.
- Keep `README.md` (English) and `README.ja.md` (Japanese) in sync.
- `pr-gate.yml`'s logic lives in an `actions/github-script` block (plain
  JS), which the bash/jq-only `tests/run_all.sh` harness cannot exercise
  directly — `tests/test_pr_gate.mjs` covers it instead: a Node file,
  run by `run_all.sh` alongside the bash suites (no npm dependency,
  `ubuntu-latest` ships Node already), that extracts the real `script:`
  block from the committed YAML at test time (same principle
  `extract_run()` applies to `ai-review.yml`'s `run:` block — never a
  hand-retyped mirror) and runs it against mock `github`/`context`/`core`
  objects across the trust-decision table (fork vs. same-repo,
  public/private/internal visibility, bots, release-please ordering,
  closed/reopened actions). Add a case there for every future bug the
  same way `test_*.sh` already does for `ai-review.yml` — the two bugs
  that motivated this file (public-repo gate bypass, the legacy
  `private`-boolean-vs-`visibility` gap) both slipped past review
  because nothing exercised them mechanically before. Still verified by
  reasoning plus a real PR beyond what the table covers.
  `pr-gate-selftest.yml` dogfoods the deployed behavior on this repo's
  own PRs the same way `selftest.yml` dogfoods `ai-review.yml`, with one
  structural difference worth remembering: `pull_request_target` always
  runs the workflow file as committed on the BASE branch, never the PR's
  own proposed version (that is what makes it safe to use with a
  write-capable token at all) — so a PR that changes `pr-gate.yml` is
  evaluated by the pre-change version, not itself. Real coverage of a
  `pr-gate.yml` change starts on the first PR opened after it merges, not
  the PR that introduces it.

## Releasing

Releases go through **release-please** (`release-type: simple`;
`version.txt` + `CHANGELOG.md` are its managed files). Never hand-tag
`vX.Y.Z`: merge Conventional Commits to `main`, then merge the release PR.
The release-please workflow also force-moves the major tag (`v1`) to each
new release — that step is what actually ships to callers, since they pin
the moving tag.

## Secrets

`AI_REVIEW_ENDPOINT` / `AI_REVIEW_API_KEY` are repository secrets. The
endpoint hostname is treated like a credential: never write it in code,
docs, issues or PRs; the engine masks it in logs.
