#!/bin/bash
# On-demand re-review (issue #77): resolve_dispatch_pr and the force path.
#
# Both are EXECUTED from the committed YAML, with gh mocked, under
# errexit like the engine (bash -e). The resolver is the only place a
# dispatched run decides whether to proceed with the base repository
# secrets, so every refusal is pinned here, not just the happy path.
set -u
cd "$(dirname "$0")" || exit 1
# shellcheck source=tests/lib.sh
. ./lib.sh

extract_run > /tmp/dp_run.sh
extract_between 'resolve_dispatch_pr() {' '} # /resolve_dispatch_pr' > /tmp/dp_fn.sh

t "resolve_dispatch_pr extracted"               "yes" \
  "$([ -s /tmp/dp_fn.sh ] && grep -qF 'resolve_dispatch_pr() {' /tmp/dp_fn.sh && echo yes || echo no)"
t "...and the extraction is closed"             "yes" \
  "$(tail -1 /tmp/dp_fn.sh | grep -qF '} # /resolve_dispatch_pr' && echo yes || echo no)"

SHA_H=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
SHA_B=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb

# pr_json [jq-update] -> a same-repo, open, non-draft PR #12, then the
# update applied (e.g. '.draft = true').
pr_json() {
  [ $# -gt 0 ] || set -- .
  jq -nc --arg h "$SHA_H" --arg b "$SHA_B" '{
      number: 12, state: "open", draft: false,
      title: "Fix the thing", changed_files: 3,
      user: {login: "alice"},
      head: {sha: $h, ref: "fix/thing", repo: {full_name: "o/r"}},
      base: {sha: $b}
    }' | jq -c "$@"
}

# res <pr-number> <mock-json-or-FAIL> -> "rc=<s> pr=<PR> head=<..> base=<..> files=<..> calls=<n> | <log>"
res() {
  (
    GH_REPO=o/r PR="" HEAD_SHA="" BASE_SHA="" TITLE="" CHANGED_FILES=""
    MOCK=$2
    : > /tmp/dp_calls.txt
    gh() {
      printf '%s\n' "$*" >> /tmp/dp_calls.txt
      if [ "$MOCK" = FAIL ]; then return 1; fi
      printf '%s' "$MOCK"
    }
    # shellcheck disable=SC1091
    . /tmp/dp_fn.sh
    set -e
    rc=0
    resolve_dispatch_pr "$1" > /tmp/dp_log.txt 2>&1 || rc=$?
    set +e
    printf 'rc=%s pr=%s head=%s base=%s files=%s calls=%s | %s' \
      "$rc" "$PR" "${HEAD_SHA:0:4}" "${BASE_SHA:0:4}" "$CHANGED_FILES" \
      "$(wc -l < /tmp/dp_calls.txt | tr -d ' ')" "$(tr '\n' ' ' < /tmp/dp_log.txt)"
  )
}
head5() { cut -d' ' -f1-6; }

# ---- the happy path: values come from the API, i.e. the CURRENT head ----
t "a same-repo open PR resolves"                "rc=0 pr=12 head=aaaa base=bbbb files=3 calls=1" \
  "$(res 12 "$(pr_json)" | head5)"
t "...and asks the API for that PR"             "api repos/o/r/pulls/12" \
  "$(res 12 "$(pr_json)" >/dev/null; cat /tmp/dp_calls.txt)"
t "...and says it is the dispatch path"         "yes" \
  "$(case "$(res 12 "$(pr_json)")" in *'::notice::dispatch: reviewing pull request #12'*) echo yes ;; *) echo no ;; esac)"
t "the title is taken from the API"             "Fix the thing" \
  "$( ( GH_REPO=o/r PR="" TITLE=""; MOCK=$(pr_json); gh() { printf '%s' "$MOCK"; }
        . /tmp/dp_fn.sh; resolve_dispatch_pr 12 >/dev/null 2>&1; printf '%s' "$TITLE" ) )"

# ---- pr-number validation: before it reaches an API path ----
for bad in '' abc 0 012 '1;id' '1 2' '-3' 1234567890; do
  t "pr-number [$bad] is refused without an API call" "rc=1 pr= head= base= files= calls=0" \
    "$(res "$bad" "$(pr_json)" | head5)"
done
t "...and the bad value is never echoed"        "yes" \
  "$(case "$(res '::error::x' "$(pr_json)")" in *'::error::x'*) echo no ;; *) echo yes ;; esac)"

# ---- refusals on the fetched PR (each would otherwise get secrets) ----
t "API failure skips"                           "rc=1 pr= head= base= files= calls=1" \
  "$(res 12 FAIL | head5)"
t "a different PR number in the response skips" "rc=1 pr=" \
  "$(res 12 "$(pr_json '.number = 13')" | cut -d' ' -f1,2)"
t "a closed PR skips"                           "rc=1 pr=" \
  "$(res 12 "$(pr_json '.state = "closed"')" | cut -d' ' -f1,2)"
t "a draft skips, as on pull_request"           "rc=1 pr=" \
  "$(res 12 "$(pr_json '.draft = true')" | cut -d' ' -f1,2)"
t "a fork head is refused"                      "rc=1 pr=" \
  "$(res 12 "$(pr_json '.head.repo.full_name = "evil/r"')" | cut -d' ' -f1,2)"
t "a deleted fork (head.repo null) is refused"  "rc=1 pr=" \
  "$(res 12 "$(pr_json '.head.repo = null')" | cut -d' ' -f1,2)"
t "...and the refusal says why"                 "yes" \
  "$(case "$(res 12 "$(pr_json '.head.repo = null')")" in *'same-repository pull requests only'*) echo yes ;; *) echo no ;; esac)"
t "a same-repo release-please branch skips"     "rc=1 pr=" \
  "$(res 12 "$(pr_json '.head.ref = "release-please--branches--main"')" | cut -d' ' -f1,2)"
# The job-level startsWith() is case-insensitive; the resolver must match.
t "release-please in another case also skips"   "rc=1 pr=" \
  "$(res 12 "$(pr_json '.head.ref = "Release-Please--main"')" | cut -d' ' -f1,2)"
t "a Dependabot PR skips"                       "rc=1 pr=" \
  "$(res 12 "$(pr_json '.user.login = "dependabot[bot]"')" | cut -d' ' -f1,2)"
t "an unreadable head SHA skips"                "rc=1 pr=" \
  "$(res 12 "$(pr_json '.head.sha = "nothex"')" | cut -d' ' -f1,2)"
t "an unreadable base SHA skips"                "rc=1 pr=" \
  "$(res 12 "$(pr_json '.base.sha = null')" | cut -d' ' -f1,2)"
t "malformed JSON skips"                        "rc=1 pr=" \
  "$(res 12 'not json' | cut -d' ' -f1,2)"
# PR-author-controlled strings never reach a log line — on the SUCCESS
# path, where the dispatch notice is printed, and on a refusal path.
# (A refusal-only case could not see a title added to the success
# notice: /code-review on PR #78.)
t "title and login never echoed on success"     "rc=0 yes" \
  "$(out=$(res 12 "$(pr_json '.title = "::error::t" | .user.login = "::error::l"')")
     printf '%s ' "${out%% *}"; case "$out" in *'::error::'*) echo no ;; *) echo yes ;; esac)"
t "branch never echoed on a refusal"            "rc=1 yes" \
  "$(out=$(res 12 "$(pr_json '.head.ref = "release-please--::error::r"')")
     printf '%s ' "${out%% *}"; case "$out" in *'::error::'*) echo no ;; *) echo yes ;; esac)"
# One valid line plus junk: a combined line count accepted this.
t "a SHA with an embedded newline skips"        "rc=1 pr=" \
  "$(res 12 "$(pr_json --arg x "$SHA_B" '.base.sha = ($x + "\nextra")')" | cut -d' ' -f1,2)"
# Forty characters, not hex: only the per-value charset check sees it.
t "a 40-character non-hex SHA skips"            "rc=1 pr=" \
  "$(res 12 "$(pr_json '.head.sha = "gggggggggggggggggggggggggggggggggggggggg"')" | cut -d' ' -f1,2)"
t "a successful resolve marks the run dispatched" "1" \
  "$( ( GH_REPO=o/r PR="" DISPATCHED=0; MOCK=$(pr_json); gh() { printf '%s' "$MOCK"; }
        . /tmp/dp_fn.sh; resolve_dispatch_pr 12 >/dev/null 2>&1; printf '%s' "$DISPATCHED" ) )"

# ---- force: review an already-reviewed head again, in full ----
extract_between 'FORCE_SAME=0' 'FORCE_SAME=1' > /tmp/dp_force.sh
echo 'fi' >> /tmp/dp_force.sh
t "force block extracted"                       "yes" \
  "$(grep -qF 'FORCE_SAME=0' /tmp/dp_force.sh && grep -qF 'FORCE_SAME=1' /tmp/dp_force.sh && echo yes || echo no)"
fs() { # fs <last> <head> <force> -> FORCE_SAME
  ( LAST_SHA=$1 HEAD_SHA=$2 FORCE=$3 prev_rounds=2; set -e
    # shellcheck disable=SC1091
    . /tmp/dp_force.sh >/dev/null; printf '%s' "$FORCE_SAME" )
}
t "force on an unchanged head reviews again"    "1" "$(fs "$SHA_H" "$SHA_H" true)"
t "no force on an unchanged head still skips"   "0" "$(fs "$SHA_H" "$SHA_H" false)"
t "force with new commits keeps delta mode"     "0" "$(fs "$SHA_B" "$SHA_H" true)"
t "force on a first round changes nothing"      "0" "$(fs "" "$SHA_H" true)"
t "the delta guard is bypassed when forced"     "yes" \
  "$(grep -qxF 'if [ -n "$LAST_SHA" ] && [ "$FORCE_SAME" = 0 ]; then' /tmp/dp_run.sh && echo yes || echo no)"
# force must not be skipped as docs-only when the head moved on: the skip
# leaves last_sha behind, so every later forced dispatch would skip too.
t "force bypasses the docs-only skip"           "yes" \
  "$(grep -qF '[ "$DOCS_MODE" != "1" ] && [ "${FORCE:-false}" != true ]; then' /tmp/dp_run.sh && echo yes || echo no)"
# Stale-event guard, EXECUTED with gh mocked (advisor: by execution, not
# by grep). Only rounds with a ledger: round 1 must stay exactly as
# shipped, with no extra call, for callers without synchronize/dispatch.
extract_between 'if [ -n "$LAST_SHA" ] && [ "$DISPATCHED" != 1 ]; then' 'fi # /stale guard' > /tmp/dp_stale.sh
t "stale guard extracted"                       "yes" \
  "$([ -s /tmp/dp_stale.sh ] && tail -1 /tmp/dp_stale.sh | grep -qF 'fi # /stale guard' && echo yes || echo no)"
# sg <last> <dispatched> <live-or-FAIL> -> "exit=<0 skip|go> calls=<n> <log>"
sg() {
  (
    LAST_SHA=$1 DISPATCHED=$2 MOCK=$3 HEAD_SHA=$SHA_H GH_REPO=o/r PR=12 COMMENT_ID=1
    : > /tmp/dp_calls.txt
    gh() { echo call >> /tmp/dp_calls.txt; if [ "$MOCK" = FAIL ]; then return 1; fi; printf '%s\n' "$MOCK"; }
    _gc_stale_stickies() { :; }
    out=$( (set -e; . /tmp/dp_stale.sh; echo GO) 2>&1 )
    case "$out" in *GO) st=go ;; *) st=skip ;; esac
    printf 'st=%s calls=%s %s' "$st" "$(wc -l < /tmp/dp_calls.txt | tr -d ' ')" "$(printf '%s' "$out" | tr '\n' ' ')"
  )
}
t "round 1: no call, proceeds"                  "st=go calls=0" "$(sg '' 0 "$SHA_B" | cut -d' ' -f1,2)"
t "same head: proceeds"                         "st=go calls=1" "$(sg "$SHA_B" 0 "$SHA_H" | cut -d' ' -f1,2)"
t "moved head: skips"                           "st=skip calls=1" "$(sg "$SHA_B" 0 "$SHA_B" | cut -d' ' -f1,2)"
t "failed lookup: proceeds"                     "st=go calls=1" "$(sg "$SHA_B" 0 FAIL | cut -d' ' -f1,2)"
t "...with a warning"                           "yes" \
  "$(case "$(sg "$SHA_B" 0 FAIL)" in *'::warning::could not re-read the pull request head'*) echo yes ;; *) echo no ;; esac)"
t "dispatched: no call, proceeds"               "st=go calls=0" "$(sg "$SHA_B" 1 "$SHA_B" | cut -d' ' -f1,2)"
t "the guard precedes the delta block"          "yes" \
  "$(awk '/^fi # \/stale guard$/ && !r {r=NR} /^FORCE_SAME=0$/ && !f {f=NR} END {print (r && f > r) ? "yes" : "no"}' /tmp/dp_run.sh)"
t "the old status-gated copy is gone"           "0" \
  "$(grep -c 'a replayed event (job re-run?)' /tmp/dp_run.sh)"

# Dispatch path: head re-read right after the diff fetch.
t "dispatched run re-reads the head after the diff" "yes" \
  "$(awk '/^gh pr diff "\$PR" 2>\/dev\/null \| head -c 100000 > fulldiff.txt/ {f=NR} f && /^if \[ "\$DISPATCHED" = 1 \]; then$/ && !g {g=NR} END {print (f && g > f && g < f + 12) ? "yes" : "no"}' /tmp/dp_run.sh)"
# Head AND base, and a failed re-read is a warning (ai-review R2F2/F3).
t "...comparing head and base"                  "yes" \
  "$(grep -qF '[ "$live_now" != "$HEAD_SHA $BASE_SHA" ]' /tmp/dp_run.sh && grep -qF ".head.sha + \" \" + .base.sha" /tmp/dp_run.sh && echo yes || echo no)"
t "...and warning when the re-read fails"       "yes" \
  "$(grep -qF '::warning::could not re-read pull request #$PR after fetching its diff' /tmp/dp_run.sh && echo yes || echo no)"
# force is honoured on dispatched runs only (ai-review R5F2).
t "force is reset outside the dispatch path"    "yes" \
  "$(awk '/^  if ! resolve_dispatch_pr/ {r=NR} /^if \[ "\$DISPATCHED" != 1 \]; then FORCE=false; fi$/ {f=NR} /^FORCE_SAME=0$/ {s=NR} END {print (r && f > r && s > f) ? "yes" : "no"}' /tmp/dp_run.sh)"
t "the skip notice says how to ask again"       "yes" \
  "$(grep -qF 'dispatch the caller workflow with pr-number, and force=true' /tmp/dp_run.sh && echo yes || echo no)"

# ---- wiring ----
t "the event PR wins: resolve only when PR is empty" "yes" \
  "$(grep -qxF 'if [ -z "$PR" ] && [ -n "${PR_NUMBER_INPUT:-}" ]; then' /tmp/dp_run.sh && echo yes || echo no)"
# A schedule or push job passing pr-number must not start a review.
t "pr-number only on workflow_dispatch"         "yes" \
  "$(awk '/^if \[ -z "\$PR" \] && \[ -n "\$\{PR_NUMBER_INPUT:-\}" \]; then$/ {g=1; next} g && /^  if \[ "\$\{EVENT_NAME:-\}" != workflow_dispatch \]; then$/ {e=NR} g && /^    exit 0$/ && e && !x {x=NR} g && /^  if ! resolve_dispatch_pr/ {r=NR; exit} END {print (e && x > e && r > x) ? "yes" : "no"}' /tmp/dp_run.sh)"
t "...wired from github.event_name"             "yes" \
  "$(grep -qF 'EVENT_NAME: ${{ github.event_name }}' "$ENGINE" && echo yes || echo no)"
t "a refusal soft-fails (exit 0)"               "yes" \
  "$(grep -qxF '  if ! resolve_dispatch_pr "$PR_NUMBER_INPUT"; then exit 0; fi' /tmp/dp_run.sh && echo yes || echo no)"
t "resolution precedes the empty-PR check"      "yes" \
  "$(awk '/^  if ! resolve_dispatch_pr/ && !r {r=NR} /no pull_request in the event payload and no pr-number input/ && !w {w=NR} END {print (r && w > r) ? "yes" : "no"}' /tmp/dp_run.sh)"
t "inputs are declared"                         "yes" \
  "$(grep -qF '      pr-number:' "$ENGINE" && grep -qF '      force:' "$ENGINE" && echo yes || echo no)"
t "inputs reach the env"                        "yes" \
  "$(grep -qF "PR_NUMBER_INPUT: \${{ inputs['pr-number'] }}" "$ENGINE" \
     && grep -qF 'FORCE: ${{ inputs.force }}' "$ENGINE" && echo yes || echo no)"
t "both READMEs document pr-number and force"   "yes" \
  "$(for f in ../README.md ../README.ja.md; do
       for v in pr-number force=true workflow_dispatch; do
         grep -qF "$v" "$f" || { echo no; exit 0; }
       done
     done; echo yes)"

t_summary
