#!/usr/bin/env bash
# deploy.sh - standalone entrypoint for this demo.
#
#   deploy.sh deploy|verify|cleanup|status|render [-n NS] [--dry-run] [--only STEP]
#   deploy.sh --list-steps          # one deploy step per line, no cluster access
#
# Env: DEMO_NAMESPACE, DEMO_DRY_RUN, DEMO_OFFLINE, DEMO_APPS_DOMAIN, DEMO_OVERLAY, DEMO_STATE,
#      TOOLKIT_OPS_RESULTS (verify writes TSV rows there, else stdout).
# Needs only bash 3.2+, oc and kustomize (jq and yq for the optional modules). No npm install,
# no toolkit libraries.
#
# Idempotency contract (every command is safe to run again, and on a half-deployed cluster):
#   preflight  read-only. Checks the login (and prerequisites you add); changes nothing.
#   manifests  oc apply -k of the overlay: converges to the manifests, never duplicates.
#   wait       read-only. Polls readiness; changes nothing.
#   cleanup    oc delete -k --ignore-not-found, then each imperative undo; each is safe to repeat.
#   Add a step: append its name to STEPS, write step_<name>, and keep it idempotent
#   (get-or-create, apply, or "skip when the desired state already holds").
# Everything the demo creates carries app.kubernetes.io/part-of=<demo name> (the overlay labels
# manifests; secret_apply labels Secrets). Cluster-scoped or cross-namespace objects that carry
# no label go in tests/live/leftovers.txt so the reliability check can prove cleanup removed them.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEMO_NAME="example-demo"
DEFAULT_NS="example-demo"
DEMO_OVERLAY="${DEMO_OVERLAY:-default}"
STEPS="preflight manifests wait"

# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"
# shellcheck source=lib/secrets.sh
. "$SCRIPT_DIR/lib/secrets.sh"
# Optional modules (images, maas, relogin, image-build) exist only when the demo kept them.
for _opt in "$SCRIPT_DIR"/lib/optional/*.sh; do
  # shellcheck source=/dev/null
  [ -f "$_opt" ] && . "$_opt"
done
unset _opt

usage() {
  cat >&2 <<USAGE
Usage: deploy.sh <deploy|verify|cleanup|status|render> [-n NS] [--dry-run] [--only STEP]
       deploy.sh --list-steps
Steps for deploy (in order): $STEPS   (--only runs just that step)
USAGE
  exit 2
}

CMD=""
NS="${DEMO_NAMESPACE:-$DEFAULT_NS}"
DRY="${DEMO_DRY_RUN:-false}"
ONLY=""
LIST=false

while [ $# -gt 0 ]; do
  case "$1" in
    deploy|verify|cleanup|status|render) CMD="$1" ;;
    -n) [ $# -ge 2 ] || usage; NS="$2"; shift ;;
    --dry-run) DRY=true ;;
    --only) [ $# -ge 2 ] || usage; ONLY="$2"; shift ;;
    --list-steps) LIST=true ;;
    -h|--help) usage ;;
    *) warn "unknown argument: $1"; usage ;;
  esac
  shift
done

if [ "$LIST" = "true" ]; then
  for s in $STEPS; do printf '%s\n' "$s"; done
  exit 0
fi
[ -n "$CMD" ] || usage
if [ -n "$ONLY" ]; then
  case " $STEPS " in *" $ONLY "*) ;; *) die "unknown step '$ONLY' (steps: $STEPS)" ;; esac
fi

STAGE=""
cleanup_stage() { [ -z "$STAGE" ] || rm -rf "$STAGE"; }
trap cleanup_stage EXIT

# Copy manifests/ to a temp dir and set the namespace with kustomize (never sed).
stage_manifests() {
  require_cmd kustomize
  STAGE="$(mktemp -d "${TMPDIR:-/tmp}/${DEMO_NAME}.XXXXXX")"
  cp -R "$SCRIPT_DIR/manifests" "$STAGE/manifests"
  ( cd "$STAGE/manifests/overlays/$DEMO_OVERLAY" && kustomize edit set namespace "$NS" )
  OVERLAY_DIR="$STAGE/manifests/overlays/$DEMO_OVERLAY"
}

step_preflight() {
  log "preflight: namespace=$NS"
  if is_dry; then
    oc get namespace "$NS" >/dev/null 2>&1 || dry "namespace $NS not found yet"
    return 0
  fi
  require_cmd oc
  oc whoami >/dev/null 2>&1 || die "not logged in to a cluster (oc login first)"
}

step_manifests() {
  stage_manifests
  if is_dry; then
    dry "would run: oc apply -k <staged overlay $DEMO_OVERLAY> (namespace $NS)"
    kustomize build "$OVERLAY_DIR" >/dev/null
    return 0
  fi
  oc apply -k "$OVERLAY_DIR"
}

step_wait() {
  if is_dry; then
    dry "would wait for demo resources in $NS"
    return 0
  fi
  # Replace with `oc rollout status` / `oc wait --for=condition=Ready ...` for real workloads.
  oc get configmap example-demo-config -n "$NS" >/dev/null
}

cmd_deploy() {
  local s
  for s in $STEPS; do
    if want_step "$s"; then "step_$s"; fi
  done
  # A dry run ends by printing what would be applied.
  if is_dry; then cmd_render; fi
  log "deploy done"
}

cmd_render() {
  stage_manifests
  kustomize build "$OVERLAY_DIR"
}

cmd_verify() {
  local fails=0
  if oc get configmap example-demo-config -n "$NS" >/dev/null 2>&1; then
    tsv_row example configmap PASS "configmap example-demo-config present in $NS" ""
  else
    tsv_row example configmap FAIL "configmap example-demo-config missing in $NS" "run: deploy.sh deploy -n $NS"
    fails=$((fails + 1))
  fi
  [ "$fails" -eq 0 ] || exit 1
}

cmd_status() {
  oc get all,configmap -n "$NS" 2>&1 || true
}

cmd_cleanup() {
  stage_manifests
  if is_dry; then
    dry "would run: oc delete -k <staged overlay> --ignore-not-found"
    return 0
  fi
  oc delete -k "$OVERLAY_DIR" --ignore-not-found
  # Add imperative undo steps here; each must be safe to repeat. Objects outside $NS (a
  # cross-namespace MaaSSubscription, a ClusterRole, a Secret in another namespace) are not
  # removed by the overlay: delete them explicitly, for example
  #   oc delete maassubscription <name> -n <other-namespace> --ignore-not-found
  # and list their kinds in tests/live/leftovers.txt.
}

case "$CMD" in
  deploy)  cmd_deploy ;;
  verify)  cmd_verify ;;
  cleanup) cmd_cleanup ;;
  status)  cmd_status ;;
  render)  cmd_render ;;
esac
