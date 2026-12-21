#!/usr/bin/env bash
# Optional module: pin images to what the INSTALLED RHOAI operator ships.
# Needs: oc, jq. Sourced by deploy.sh when present; delete the file if the demo does not use it.

# rhoai_related_image NAME_REGEX -> image reference (registry/repo@sha256:...) of the first
# relatedImages entry of the installed RHOAI operator CSV whose name matches NAME_REGEX
# (jq/PCRE-style, for example '^odh_openshell_gateway_image$'). Prints nothing when offline
# (DEMO_OFFLINE=true), when the CSV is unreadable or when nothing matches, so a static fallback
# digest in your manifests applies. Env: RHOAI_OPERATOR_NS (default redhat-ods-operator),
# RHOAI_CSV_PREFIX (default rhods-operator).
rhoai_related_image() {
  [ "${DEMO_OFFLINE:-false}" = "true" ] && return 0
  local csv
  csv="$(oc get csv -n "${RHOAI_OPERATOR_NS:-redhat-ods-operator}" -o json 2>/dev/null || true)"
  [ -n "$csv" ] || return 0
  printf '%s' "$csv" | RX="$1" PFX="${RHOAI_CSV_PREFIX:-rhods-operator}" jq -r '
    [.items[] | select(.metadata.name | startswith(env.PFX))][0].spec.relatedImages[]?
    | select(.name | test(env.RX)) | .image' 2>/dev/null | head -n 1
}

# rhoai_related_digest NAME_REGEX -> just the sha256:... digest of that image (empty if unknown)
rhoai_related_digest() {
  local img
  img="$(rhoai_related_image "$1")"
  [ -n "$img" ] || return 0
  printf '%s\n' "${img##*@}"
}
