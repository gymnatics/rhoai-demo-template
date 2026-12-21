#!/usr/bin/env bash
# Optional module: a demo-owned MaaSSubscription (manifests/optional/maas/).
# Needs: oc, yq. Set before calling (deploy.sh header or env):
#   MAAS_SUBSCRIPTION            name of the subscription (default: $DEMO_NAME)
#   MAAS_SUBSCRIPTION_NAMESPACE  default models-as-a-service
#   MODEL_NAME, MODEL_NAMESPACE  the MaaS model the subscription grants access to
#   MAAS_TOKENS_PER_MINUTE       default 1000000
# Not wired into a deploy step by default: add `maas_ensure_subscription` to your step and
# `maas_delete_subscription` to cmd_cleanup. The subscription lives outside the demo namespace, so
# list `maassubscription models-as-a-service` in tests/live/leftovers.txt.

# maas_ensure_subscription -> apply the subscription (idempotent: oc apply of a staged copy)
maas_ensure_subscription() {
  local sub="${MAAS_SUBSCRIPTION:-${DEMO_NAME:-demo}}" subns="${MAAS_SUBSCRIPTION_NAMESPACE:-models-as-a-service}"
  local lim="${MAAS_TOKENS_PER_MINUTE:-1000000}" tmp
  [ -n "${MODEL_NAME:-}" ] && [ -n "${MODEL_NAMESPACE:-}" ] || die "set MODEL_NAME and MODEL_NAMESPACE for the MaaS subscription"
  if is_dry; then
    dry "would apply MaaSSubscription $subns/$sub ($lim tokens/min for $MODEL_NAMESPACE/$MODEL_NAME)"
    return 0
  fi
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/${DEMO_NAME:-demo}-maas.XXXXXX")"
  cp "$SCRIPT_DIR/manifests/optional/maas/"*.yaml "$tmp/"
  SUB="$sub" SUBNS="$subns" PART="${DEMO_NAME:-demo}" MN="$MODEL_NAME" MNS="$MODEL_NAMESPACE" LIM="$lim" \
    yq -i '.metadata.name = strenv(SUB) | .metadata.namespace = strenv(SUBNS) |
           .metadata.labels["app.kubernetes.io/part-of"] = strenv(PART) |
           .spec.modelRefs[0].name = strenv(MN) | .spec.modelRefs[0].namespace = strenv(MNS) |
           .spec.modelRefs[0].tokenRateLimits[0].limit = (strenv(LIM) | tonumber)' "$tmp/maassubscription.yaml"
  oc apply -k "$tmp" >/dev/null || { rm -rf "$tmp"; die "could not apply MaaSSubscription $sub"; }
  rm -rf "$tmp"
  log "MaaS subscription $sub: $lim tokens/min for $MODEL_NAMESPACE/$MODEL_NAME"
}

# maas_delete_subscription -> cleanup counterpart (keys minted against it stop working)
maas_delete_subscription() {
  local sub="${MAAS_SUBSCRIPTION:-${DEMO_NAME:-demo}}" subns="${MAAS_SUBSCRIPTION_NAMESPACE:-models-as-a-service}"
  if is_dry; then
    dry "would delete MaaSSubscription $subns/$sub"
    return 0
  fi
  oc delete maassubscription "$sub" -n "$subns" --ignore-not-found >/dev/null 2>&1 || true
}
