#!/usr/bin/env bash
# Offline tests: no cluster, no network. A stub oc on PATH logs argv and keeps tiny state; fake
# credentials are built at runtime, never literals. Run from anywhere: bash tests/offline/run.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT" || exit 1
STUBS="$ROOT/tests/offline/stubs"

PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); echo "ok   - $1"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL - $1"; }
check() { # check DESCRIPTION CMD...
  local d="$1"; shift
  if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi
}

TMP="$(mktemp -d "${TMPDIR:-/tmp}/demo-offline.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

# Fake credentials, generated per run.
FAKE_KEY="stubkey-$(openssl rand -hex 12)"
FAKE_TOKEN="$(openssl rand -hex 12)"

new_state() { # fresh stub state + log
  STUB_STATE="$(mktemp -d "$TMP/state.XXXXXX")"
  STUB_LOG="$STUB_STATE/argv.log"
  : > "$STUB_LOG"
  export STUB_STATE STUB_LOG
  export STUB_OC_TOKEN="$FAKE_TOKEN"
  export DEMO_STATE="$TMP/localstate" DEMO_APPS_DOMAIN=apps.example.com
  unset STUB_STRICT STUB_FAIL_GET STUB_CSV TOOLKIT_OPS_RESULTS DEMO_OFFLINE DEMO_DRY_RUN
}
stub_run() { PATH="$STUBS:$PATH" "$@"; }
no_secret_in() { # no_secret_in FILE...  -> none of the fake credentials appear
  ! grep -qF -e "$FAKE_KEY" -e "$FAKE_TOKEN" "$@"
}

# ---- 1. static checks ------------------------------------------------------------------------
syntax_bad=0
while IFS= read -r f; do
  bash -n "$f" || { syntax_bad=1; echo "  syntax error: $f"; }
done <<EOF_FILES
$(find . -name '*.sh' -not -path './node_modules/*' -not -path './.git/*')
EOF_FILES
[ "$syntax_bad" -eq 0 ] && ok "bash -n on all .sh files" || bad "bash -n on all .sh files"

kfail=0
while IFS= read -r d; do
  kustomize build "$d" >/dev/null 2>&1 || { kfail=1; echo "  kustomize build failed: $d"; }
done <<EOF_K
$(find manifests -name kustomization.yaml -exec dirname {} \;)
EOF_K
[ "$kfail" -eq 0 ] && ok "kustomize build of every kustomization" || bad "kustomize build of every kustomization"

# ---- 2. render --------------------------------------------------------------------------------
new_state
if DEMO_OFFLINE=true bash deploy.sh render >"$TMP/render.out" 2>"$TMP/render.err" \
   && grep -q '^kind: ConfigMap' "$TMP/render.out"; then
  ok "deploy.sh render works offline"
else
  bad "deploy.sh render works offline"
fi
[ "$(yq 'select(.metadata.labels["app.kubernetes.io/part-of"] == "example-demo") | .kind' "$TMP/render.out" | grep -c .)" -ge 1 ] \
  && ok "rendered objects carry app.kubernetes.io/part-of" || bad "rendered objects carry app.kubernetes.io/part-of"
grep -q 'namespace: other-ns' <<<"$(bash deploy.sh render -n other-ns 2>/dev/null)" \
  && ok "render -n NS sets the namespace" || bad "render -n NS sets the namespace"

# ---- 3. steps and --only ------------------------------------------------------------------------
new_state
KUBECONFIG=/dev/null stub_run bash deploy.sh --list-steps >"$TMP/steps.out" 2>"$TMP/steps.err"; rc=$?
if [ "$rc" -eq 0 ] && [ "$(tr '\n' ' ' <"$TMP/steps.out")" = "preflight manifests wait " ] && [ ! -s "$STUB_LOG" ]; then
  ok "--list-steps prints one step per line, rc 0, no cluster access"
else
  bad "--list-steps prints one step per line, rc 0, no cluster access (rc=$rc)"
fi
stub_run bash deploy.sh deploy --only nonsense >"$TMP/only.out" 2>&1; rc=$?
if [ "$rc" -ne 0 ] && grep -q "unknown step 'nonsense'" "$TMP/only.out" && [ ! -s "$STUB_LOG" ]; then
  ok "unknown --only is rejected before any cluster call"
else
  bad "unknown --only is rejected before any cluster call (rc=$rc)"
fi
# every listed step is accepted by --only (strict dry-run so nothing mutates)
export STUB_STRICT=1
allsteps=1
for s in $(bash deploy.sh --list-steps); do
  KUBECONFIG=/dev/null DEMO_DRY_RUN=true stub_run bash deploy.sh deploy --only "$s" >/dev/null 2>&1 || allsteps=0
done
[ "$allsteps" -eq 1 ] && ok "each listed step runs with --only" || bad "each listed step runs with --only"
unset STUB_STRICT

# ---- 4. strict dry-run -----------------------------------------------------------------------------
new_state
export STUB_STRICT=1
KUBECONFIG=/dev/null DEMO_DRY_RUN=true stub_run bash deploy.sh deploy >"$TMP/dry.out" 2>"$TMP/dry.err"; rc=$?
[ "$rc" -eq 0 ] && ok "dry-run deploy rc 0 with strict stub oc" || { bad "dry-run deploy rc 0 with strict stub oc (rc=$rc)"; cat "$TMP/dry.err"; }
grep -Eq '(^| )(apply|create|delete|patch|replace|label|annotate|scale|rollout|start-build|exec)( |$)' "$STUB_LOG" \
  && bad "dry-run deploy made no mutating oc call" || ok "dry-run deploy made no mutating oc call"
grep -q '^kind: ConfigMap' "$TMP/dry.out" && ok "dry-run deploy ends with the rendered manifests" || bad "dry-run deploy ends with the rendered manifests"
KUBECONFIG=/dev/null DEMO_DRY_RUN=true stub_run bash deploy.sh cleanup >/dev/null 2>&1 \
  && ok "dry-run cleanup rc 0 with strict stub oc" || bad "dry-run cleanup rc 0 with strict stub oc"
unset STUB_STRICT

# ---- 5. secrets never reach argv or output ------------------------------------------------------------
new_state
PATH="$STUBS:$PATH" bash -c '
  . "$1/lib/common.sh"; . "$1/lib/secrets.sh"
  DEMO_NAME=example-demo; export FAKE_VALUE="$2"
  secret_apply example-demo demo-creds token=FAKE_VALUE
  [ "$(secret_get example-demo demo-creds token)" = "$2" ]
' _ "$ROOT" "$FAKE_KEY" >"$TMP/sec.out" 2>&1; rc=$?
[ "$rc" -eq 0 ] && ok "secret_apply then secret_get round-trips the value" || bad "secret_apply then secret_get round-trips the value (rc=$rc)"
no_secret_in "$STUB_LOG" "$TMP/sec.out" && ok "the secret value is not in the argv log or output" || bad "the secret value is not in the argv log or output"
[ "$(jq -r '.metadata.labels["app.kubernetes.io/part-of"]' "$STUB_STATE/secret-example-demo_demo-creds.json")" = "example-demo" ] \
  && ok "secret_apply labels the Secret with part-of" || bad "secret_apply labels the Secret with part-of"

# ---- 6. verify TSV --------------------------------------------------------------------------------------------
new_state
stub_run bash deploy.sh verify >"$TMP/v-pass.tsv" 2>/dev/null; rc=$?
if [ "$rc" -eq 0 ] && [ -s "$TMP/v-pass.tsv" ] && awk -F'\t' 'NF!=5 || $3!~/^(PASS|WARN|FAIL|SKIP)$/ {exit 1}' "$TMP/v-pass.tsv"; then
  ok "verify TSV has 5 fields, rc 0 on PASS"
else
  bad "verify TSV has 5 fields, rc 0 on PASS (rc=$rc)"
fi
STUB_FAIL_GET=1 stub_run bash deploy.sh verify >"$TMP/v-fail.tsv" 2>/dev/null; rc=$?
if [ "$rc" -eq 1 ] && grep -q "	FAIL	" "$TMP/v-fail.tsv"; then
  ok "verify exits 1 and reports FAIL"
else
  bad "verify exits 1 and reports FAIL (rc=$rc)"
fi
: > "$TMP/results.tsv"
TOOLKIT_OPS_RESULTS="$TMP/results.tsv" stub_run bash deploy.sh verify >"$TMP/v-out.txt" 2>/dev/null
if [ -s "$TMP/results.tsv" ] && [ ! -s "$TMP/v-out.txt" ]; then
  ok "verify writes to TOOLKIT_OPS_RESULTS when set"
else
  bad "verify writes to TOOLKIT_OPS_RESULTS when set"
fi

# ---- 7. helpers --------------------------------------------------------------------------------------------------------
helpers="$(bash -c '
  . "$1/lib/common.sh"
  ver_ge 4.22.26 4.22.5 && echo ge1; ver_ge 3.5 3.6 || echo lt2
  sq "a b'"'"'c"; echo
  DEMO_APPS_DOMAIN=apps.example.com; export DEMO_APPS_DOMAIN
  echo "https://x.apps.example.com/y" | mask_domain
  r="$(rand_alnum 20)"; [ "${#r}" = 20 ] && echo rand20
  poll 1 1 true && echo poll-ok; poll 0 1 false || echo poll-timeout
' _ "$ROOT" 2>/dev/null | tr '\n' ' ')"
[ "$helpers" = "ge1 lt2 'a b'\\''c' https://x.<apps-domain>/y rand20 poll-ok poll-timeout " ] \
  && ok "common.sh helpers (ver_ge, sq, mask_domain, rand_alnum, poll)" || bad "common.sh helpers (got: $helpers)"

# ---- 8. optional modules (added below by lib/optional/*.sh tests) --------------------------------------------------------
# OPTIONAL_TESTS_BEGIN
# OPTIONAL_TESTS_END

# ---- 9. local-only planning docs are ignored ---------------------------------------------------------------------------
ignored="$(git check-ignore PRD.md Decisions.md prd.md decisions.md 2>/dev/null | wc -l | tr -d ' ')"
[ "$ignored" = "4" ] && ok "PRD.md/Decisions.md (any case) ignored" || bad "PRD.md/Decisions.md (any case) ignored"

echo "$PASS/$((PASS + FAIL)) passed"
[ "$FAIL" -eq 0 ]
