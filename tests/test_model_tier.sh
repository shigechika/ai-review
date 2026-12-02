#!/bin/bash
# select_tier: opt-in model routing (low = docs-mode, medium = default,
# high = a PR path matches AI_REVIEW_HIGH_PATHS).
#
# EXECUTES the function extracted from the committed YAML across a truth
# table rather than grepping for its text — a grep cannot tell which way
# a fallback or a precedence rule goes.
set -u
cd "$(dirname "$0")" || exit 1
# shellcheck source=tests/lib.sh
. ./lib.sh

extract_run > /tmp/mt_run.sh
extract_between 'select_tier() {' '} # /select_tier' > /tmp/mt_fn.sh

# Non-empty and closed FIRST: a start anchor that stopped matching would
# otherwise leave every assertion below running against nothing.
t "select_tier extracted"                       "yes" \
  "$([ -s /tmp/mt_fn.sh ] && grep -qF 'select_tier() {' /tmp/mt_fn.sh && echo yes || echo no)"
t "...and the extraction is closed"             "yes" \
  "$(tail -1 /tmp/mt_fn.sh | grep -qF '} # /select_tier' && echo yes || echo no)"

# files JSON builder: one entry per argument; "old>new" is a rename.
files_json() {
  local a out='[]'
  for a in "$@"; do
    case "$a" in
      *'>'*) out=$(jq -c --arg o "${a%%>*}" --arg n "${a#*>}" '. + [{filename: $n, previous_filename: $o}]' <<<"$out") ;;
      *)     out=$(jq -c --arg n "$a" '. + [{filename: $n}]' <<<"$out") ;;
    esac
  done
  printf '%s' "$out"
}

# tier <files.json> -> "tier=<T> model=<M> effort=<E> unv=<0|1> rc=<s> <log>"
# Environment knobs are passed in by the caller as VAR=value prefixes.
# Subshell so nothing leaks between cases; baseline MODEL/REVIEW_EFFORT
# stand in for the medium tier.
tier() {
  (
    MODEL=base-model
    REVIEW_EFFORT=high
    # shellcheck disable=SC1091
    . /tmp/mt_fn.sh
    # errexit ON, as in the engine (bash -e): a statement that returns
    # non-zero inside select_tier must kill this subshell here too, so the
    # case prints nothing and fails loudly instead of reaching rc=0
    # (Gemini review on PR #75).
    set -e
    select_tier "$1" > /tmp/mt_log.txt 2>&1
    rc=$?
    set +e
    printf 'tier=%s model=%s effort=%s unv=%s rc=%s %s' \
      "$TIER" "$MODEL" "$REVIEW_EFFORT" "$TIER_UNVERIFIED" "$rc" "$(tr '\n' ' ' < /tmp/mt_log.txt)"
  )
}
first5() { cut -d' ' -f1-5; }

files_json src/app.py README.md > /tmp/mt_code.json
files_json README.md docs/a.md > /tmp/mt_docs.json
files_json src/auth/login.py README.md > /tmp/mt_auth.json
files_json 'src/auth/old.py>src/misc/new.py' > /tmp/mt_rename.json
files_json $'src/auth/a\nb.py' README.md > /tmp/mt_nl.json
files_json 'docs/security/policy.md' > /tmp/mt_docs_high.json
: > /tmp/mt_empty.json
# --paginate output: one array per page, concatenated.
{ files_json src/a.py src/b.py; files_json src/c.py src/auth/d.py; } > /tmp/mt_pages_hit.json
{ files_json src/a.py src/b.py; files_json src/c.py; } > /tmp/mt_pages_miss.json
# 3000 entries: the API ceiling, cut off silently.
jq -nc '[range(3000) | {filename: "src/f\(.).py"}]' > /tmp/mt_3000.json
# One non-object entry: the path extractor would stop part-way.
printf '[{"filename":"README.md"},42]' > /tmp/mt_badentry.json
files_json $'notes.md\n' > /tmp/mt_trailnl.json
printf '[]' > /tmp/mt_zero.json

export CHANGED_FILES=''
TIERS='DOCS_MODEL=luna DOCS_EFFORT=medium HIGH_MODEL=sol HIGH_EFFORT=xhigh'

# run "<VAR=value ...>" <json> [high-paths]
# Assignments are word-split with globbing OFF (a glob in a value must not
# expand against the test directory); HIGH_PATHS comes separately so it
# can carry spaces and commas. Subshell: nothing leaks between cases.
run() {
  (
    unset DOCS_MODE DOCS_MODEL DOCS_EFFORT HIGH_MODEL HIGH_EFFORT HIGH_PATHS INPUT_MODEL INPUT_EFFORT LISTING_HEAD_OK
    set -f
    # shellcheck disable=SC2086
    if [ -n "$1" ]; then export $1; fi
    set +f
    if [ $# -ge 3 ]; then export HIGH_PATHS="$3"; fi
    tier "$2"
  )
}

# ---- nothing configured: single-model behaviour, exactly as before ----
t "no vars: code PR stays medium on the base model"  "tier=medium model=base-model effort=high unv=0 rc=0" \
  "$(run "" /tmp/mt_code.json | first5)"
t "no vars: docs PR is tier low but keeps the base model" "tier=low model=base-model effort=high unv=0 rc=0" \
  "$(run "DOCS_MODE=1" /tmp/mt_docs.json | first5)"
t "no vars: an API failure changes nothing"          "tier=medium model=base-model effort=high unv=0 rc=0" \
  "$(run "" /tmp/mt_empty.json | first5)"

# ---- low tier ----
t "docs-mode routes to the docs model and effort"    "tier=low model=luna effort=medium unv=0 rc=0" \
  "$(run "DOCS_MODE=1 $TIERS" /tmp/mt_docs.json | first5)"
t "a code PR ignores the docs model"                 "tier=medium model=base-model effort=high unv=0 rc=0" \
  "$(run "DOCS_MODE=0 $TIERS" /tmp/mt_code.json | first5)"
t "docs model alone keeps the base effort"           "tier=low model=luna effort=high unv=0 rc=0" \
  "$(run "DOCS_MODE=1 DOCS_MODEL=luna" /tmp/mt_docs.json | first5)"

# ---- high tier ----
t "a matching path routes high"                      "tier=high model=sol effort=xhigh unv=0 rc=0" \
  "$(run "$TIERS" /tmp/mt_auth.json 'src/auth/*' | first5)"
t "no matching path stays medium"                    "tier=medium model=base-model effort=high unv=0 rc=0" \
  "$(run "$TIERS" /tmp/mt_code.json 'src/auth/*' | first5)"
# Moving a sensitive file OUT of the sensitive directory is itself a
# sensitive change: the old name has to count.
t "a rename out of a high path still routes high"    "tier=high model=sol effort=xhigh unv=0 rc=0" \
  "$(run "$TIERS" /tmp/mt_rename.json 'src/auth/*' | first5)"
t "* crosses / (nested match)"                       "tier=high" \
  "$(run "$TIERS" /tmp/mt_auth.json 'src/*' | cut -d' ' -f1)"
t "comma list, spaces trimmed, second entry hits"    "tier=high" \
  "$(run "$TIERS" /tmp/mt_auth.json ' .github/* , src/auth/* ' | cut -d' ' -f1)"
# A newline-split list would see "src/auth/a" and "b.py", neither of
# which matches src/auth/*.py, and miss the file; read whole, it matches.
t "a filename with a newline is matched whole"       "tier=high" \
  "$(run "$TIERS" /tmp/mt_nl.json 'src/auth/*.py' | cut -d' ' -f1)"
t "high beats docs-mode"                             "tier=high model=sol effort=xhigh unv=0 rc=0" \
  "$(run "DOCS_MODE=1 $TIERS" /tmp/mt_docs_high.json 'docs/security/*' | first5)"

files_json schema.sql > /tmp/mt_rootsql.json
# Actions-style **/ must also match at the root (bash alone needs a slash).
t "a leading **/ matches a root-level file"          "tier=high" \
  "$(run "$TIERS" /tmp/mt_rootsql.json '**/*.sql' | cut -d' ' -f1)"
t "...and still matches nested files"                "tier=high" \
  "$(run "$TIERS" /tmp/mt_auth.json '**/auth/*' | cut -d' ' -f1)"
t "...without widening a non-matching pattern"       "tier=medium" \
  "$(run "$TIERS" /tmp/mt_rootsql.json '**/*.py' | cut -d' ' -f1)"

# ---- fail toward high when a miss proves nothing ----
t "API failure with high paths set routes high"      "tier=high model=sol effort=xhigh unv=1 rc=0" \
  "$(run "$TIERS" /tmp/mt_empty.json 'src/auth/*' | first5)"
t "fewer entries than changed_files routes high"     "tier=high model=sol effort=xhigh unv=1 rc=0" \
  "$(run "$TIERS CHANGED_FILES=3" /tmp/mt_code.json 'src/auth/*' | first5)"
t "a complete listing is trusted"                    "tier=medium model=base-model effort=high unv=0 rc=0" \
  "$(run "$TIERS CHANGED_FILES=2" /tmp/mt_code.json 'src/auth/*' | first5)"
printf 'not json' > /tmp/mt_bad.json
t "malformed JSON routes high"                       "tier=high model=sol effort=xhigh unv=1 rc=0" \
  "$(run "$TIERS" /tmp/mt_bad.json 'src/auth/*' | first5)"

# ---- paginated listings (codex review) ----
# A per-page length count yields "2\n2", fails the numeric check and
# would send every PR over 100 files to high.
t "a multi-page listing with no match stays medium"  "tier=medium model=base-model effort=high unv=0 rc=0" \
  "$(run "$TIERS CHANGED_FILES=3" /tmp/mt_pages_miss.json 'src/auth/*' | first5)"
t "a match on the second page routes high"           "tier=high model=sol effort=xhigh unv=0 rc=0" \
  "$(run "$TIERS CHANGED_FILES=4" /tmp/mt_pages_hit.json 'src/auth/*' | first5)"

# ---- low is a downgrade and needs the same proof (codex review) ----
t "docs-mode on an incomplete listing stays medium"  "tier=medium model=base-model effort=high unv=0 rc=0" \
  "$(run "DOCS_MODE=1 $TIERS CHANGED_FILES=5" /tmp/mt_docs.json | first5)"
t "docs-mode on a complete listing goes low"         "tier=low model=luna effort=medium unv=0 rc=0" \
  "$(run "DOCS_MODE=1 $TIERS CHANGED_FILES=2" /tmp/mt_docs.json | first5)"

# ---- completeness, second pass (/code-review + ai-review on PR #75) ----
# changed_files comes from the event, the listing is live: a stale count
# must not make a ceiling-truncated listing look complete.
t "3000 entries are incomplete whatever the count"   "tier=high model=sol effort=xhigh unv=1 rc=0" \
  "$(run "$TIERS CHANGED_FILES=2900" /tmp/mt_3000.json 'src/auth/*' | first5)"
# The pages are not pinned to a SHA; the caller re-reads the live head.
t "a moved head makes the listing incomplete"        "tier=high model=sol effort=xhigh unv=1 rc=0" \
  "$(run "$TIERS LISTING_HEAD_OK=0" /tmp/mt_code.json 'src/auth/*' | first5)"
t "...and blocks the low tier"                       "tier=medium model=base-model effort=high unv=0 rc=0" \
  "$(run "DOCS_MODE=1 $TIERS LISTING_HEAD_OK=0" /tmp/mt_docs.json | first5)"
t "a malformed entry routes high, not a miss"        "tier=high model=sol effort=xhigh unv=1 rc=0" \
  "$(run "$TIERS CHANGED_FILES=2" /tmp/mt_badentry.json 'src/auth/*' | first5)"
t "...and blocks the low tier"                       "tier=medium" \
  "$(run "DOCS_MODE=1 $TIERS CHANGED_FILES=2" /tmp/mt_badentry.json | cut -d' ' -f1)"
# DOCS_MODE comes through a command substitution that strips the
# trailing newline; the low check must read the JSON string itself.
t "a name ending in newline is not docs for routing" "tier=medium" \
  "$(run "DOCS_MODE=1 $TIERS CHANGED_FILES=1" /tmp/mt_trailnl.json | cut -d' ' -f1)"
t "zero files with an event count of zero is complete" "tier=medium model=base-model effort=high unv=0 rc=0" \
  "$(run "$TIERS CHANGED_FILES=0" /tmp/mt_zero.json 'src/auth/*' | first5)"
t "zero files with no event count is not"            "tier=high model=sol effort=xhigh unv=1 rc=0" \
  "$(run "$TIERS" /tmp/mt_zero.json 'src/auth/*' | first5)"

# ---- explicit inputs win over the tier ----
t "input model pins the model, tier effort applies"  "tier=high model=base-model effort=xhigh unv=0 rc=0" \
  "$(run "$TIERS INPUT_MODEL=base-model" /tmp/mt_auth.json 'src/auth/*' | first5)"
t "input effort pins the effort, tier model applies" "tier=low model=luna effort=high unv=0 rc=0" \
  "$(run "DOCS_MODE=1 $TIERS INPUT_EFFORT=high" /tmp/mt_docs.json | first5)"

# ---- misconfiguration is visible, values are not echoed ----
t "high model without paths warns"                   "yes" \
  "$(case "$(run "HIGH_MODEL=sol" /tmp/mt_code.json)" in *'AI_REVIEW_HIGH_PATHS is empty'*) echo yes ;; *) echo no ;; esac)"
t "...and never echoes the value"                    "yes" \
  "$(case "$(run "HIGH_MODEL=::error::pwned" /tmp/mt_code.json)" in *'::error::pwned'*) echo no ;; *) echo yes ;; esac)"

# ---- wiring ----
t "select_tier is called on the files listing"       "yes" \
  "$(grep -qxF 'select_tier prfiles.json' /tmp/mt_run.sh && echo yes || echo no)"
# Must run after DOCS_MODE is known AND after the diff fetch (neither the
# listing nor the diff is pinned to a SHA; the live-head re-read must come
# after both — ai-review R2F1), and before the request payload is built.
t "called after docs-mode and the diff, before the payload" "yes" \
  "$(awk '/^ *DOCS_MODE=1$/ && !d {d=NR} /^gh pr diff "\$PR" 2>/ && !f {f=NR} /^select_tier prfiles.json$/ {s=NR} /jq -n --arg model "\$MODEL" --arg system "\$system"/ && !p {p=NR} END {print (d && f && s > d && s > f && p > s) ? "yes" : "no"}' /tmp/mt_run.sh)"
# The live-head re-read happens before select_tier, and only when a tier
# is configured (no extra API call for a caller with no tier variable).
# Order asserted in one chain: diff fetch, then the live-head lookup, then
# select_tier. Checking each against select_tier alone let the lookup move
# back before the diff with every assertion green (ai-review R3F2).
t "diff fetch, then live head, then select_tier"     "yes" \
  "$(awk '/^gh pr diff "\$PR" 2>/ && !f {f=NR} /^LISTING_HEAD_OK=1$/ {h=NR} /gh api "repos\/\$GH_REPO\/pulls\/\$PR" --jq .\.head\.sha./ {g=NR} /^select_tier prfiles.json$/ {s=NR} END {print (f && h > f && g > h && s > g) ? "yes" : "no"}' /tmp/mt_run.sh)"
t "...only when a tier variable is set"              "yes" \
  "$(grep -qF 'if [ -n "${HIGH_PATHS:-}${DOCS_MODEL:-}${DOCS_EFFORT:-}" ]; then' /tmp/mt_run.sh && echo yes || echo no)"
# The live-head comparison itself, EXECUTED with gh mocked: the ordering
# checks above cannot see a flipped != or a misspelt variable here
# (Gemini review on PR #75).
extract_between 'LISTING_HEAD_OK=1' 'fi # /listing head' > /tmp/mt_head.sh
t "live-head block extracted"                        "yes" \
  "$([ -s /tmp/mt_head.sh ] && tail -1 /tmp/mt_head.sh | grep -qF 'fi # /listing head' && echo yes || echo no)"
# head <tier-vars> <live-head-from-api> <event-head> -> "ok=<0|1> calls=<n>"
head_ok() {
  (
    unset HIGH_PATHS DOCS_MODEL DOCS_EFFORT
    set -f
    # shellcheck disable=SC2086
    if [ -n "$1" ]; then export $1; fi
    set +f
    MOCK_HEAD=$2 HEAD_SHA=$3 GH_REPO=o/r PR=1
    : > /tmp/mt_ghcalls.txt
    gh() { echo call >> /tmp/mt_ghcalls.txt; if [ -n "$MOCK_HEAD" ]; then printf '%s\n' "$MOCK_HEAD"; else return 1; fi; }
    set -e
    # shellcheck disable=SC1091
    . /tmp/mt_head.sh
    set +e
    printf 'ok=%s calls=%s' "$LISTING_HEAD_OK" "$(wc -l < /tmp/mt_ghcalls.txt | tr -d ' ')"
  )
}
t "same head: listing trusted"                       "ok=1 calls=1" "$(head_ok 'HIGH_PATHS=x' aaa aaa)"
t "moved head: listing not trusted"                  "ok=0 calls=1" "$(head_ok 'HIGH_PATHS=x' bbb aaa)"
t "failed lookup: listing not trusted"               "ok=0 calls=1" "$(head_ok 'HIGH_PATHS=x' '' aaa)"
t "failed lookup with an empty event head too"       "ok=0 calls=1" "$(head_ok 'HIGH_PATHS=x' '' '')"
t "docs model alone also triggers the check"         "ok=0 calls=1" "$(head_ok 'DOCS_MODEL=luna' bbb aaa)"
t "no tier variable: no API call at all"             "ok=1 calls=0" "$(head_ok '' bbb aaa)"

pairs=0
for v in DOCS_MODEL DOCS_EFFORT HIGH_MODEL HIGH_EFFORT HIGH_PATHS; do
  grep -qF "          $v: \${{ vars.AI_REVIEW_$v }}" "$ENGINE" && pairs=$((pairs + 1))
done
t "each variable reaches its OWN env entry"          "5" "$pairs"
t "inputs are wired apart from the variables"        "yes" \
  "$(grep -qF 'INPUT_MODEL: ${{ inputs.model }}' "$ENGINE" \
     && grep -qF "INPUT_EFFORT: \${{ inputs['reasoning-effort'] }}" "$ENGINE" \
     && grep -qF 'CHANGED_FILES: ${{ github.event.pull_request.changed_files }}' "$ENGINE" && echo yes || echo no)"
t "the context notice reports the tier"              "yes" \
  "$(grep -qF '::notice::ai-review context: docs_mode=' /tmp/mt_run.sh && grep -qF 'tier=${TIER} model=' /tmp/mt_run.sh && echo yes || echo no)"
t "both READMEs document all five"                   "yes" \
  "$(for f in ../README.md ../README.ja.md; do
       for v in AI_REVIEW_DOCS_MODEL AI_REVIEW_DOCS_EFFORT AI_REVIEW_HIGH_MODEL AI_REVIEW_HIGH_EFFORT AI_REVIEW_HIGH_PATHS; do
         grep -qF "$v" "$f" || { echo no; exit 0; }
       done
     done; echo yes)"

t_summary
