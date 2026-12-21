#!/usr/bin/env bash
# Optional module: build an image on the cluster with a binary BuildConfig, skipped when the source
# has not changed. The demo's manifests must hold a BuildConfig and an ImageStream both named
# $IMAGE_NAME (binary source, no build-args). Binary builds ignore --build-arg, so versions live in
# the Containerfile; the source hash is kept as an annotation on the ImageStream after a successful
# build. Needs: oc. Env:
#   IMAGE_NAME        BuildConfig and ImageStream name (default: $DEMO_NAME)
#   IMAGE_SRC_DIR     build context (default: $SCRIPT_DIR/app/$IMAGE_NAME)
#   IMAGE_HASH_EXTRA  extra text mixed into the hash (pinned versions and digests used by the build)

image_name() { printf '%s\n' "${IMAGE_NAME:-${DEMO_NAME:-demo}}"; }
image_src_dir() { printf '%s\n' "${IMAGE_SRC_DIR:-$SCRIPT_DIR/app/$(image_name)}"; }

# image_source_hash -> sha256 over the build context files (sorted) plus IMAGE_HASH_EXTRA
image_source_hash() {
  local dir
  dir="$(image_src_dir)"
  {
    printf 'extra=%s\n' "${IMAGE_HASH_EXTRA:-}"
    ( cd "$dir" && find . -type f -print | LC_ALL=C sort | while IFS= read -r f; do
        printf '%s  %s\n' "$(sha256 "$f")" "$f"
      done )
  } | sha256
}

# image_label_hash -> hash recorded on the ImageStream by the last successful build (empty when the
# tag does not exist yet).
image_label_hash() {
  local n
  n="$(image_name)"
  oc get istag "$n:latest" -n "$NS" >/dev/null 2>&1 || return 0
  oc get is "$n" -n "$NS" -o jsonpath='{.metadata.annotations.io\.rhoai-demo/source-hash}' 2>/dev/null || true
}

# image_ref -> internal registry reference pinned by digest (rc 1 while there is no image)
image_ref() {
  local n d
  n="$(image_name)"
  d="$(oc get istag "$n:latest" -n "$NS" -o jsonpath='{.image.metadata.name}' 2>/dev/null || true)"
  [ -n "$d" ] || return 1
  printf 'image-registry.openshift-image-registry.svc:5000/%s/%s@%s\n' "$NS" "$n" "$d"
}

# image_build -> build when the source hash differs from the recorded one
image_build() {
  local n want have
  n="$(image_name)"
  want="$(image_source_hash)"
  if is_dry; then
    dry "would build $n from $(image_src_dir) when its source hash changed (now $(printf %s "$want" | cut -c1-12))"
    return 0
  fi
  have="$(image_label_hash)"
  if [ -n "$have" ] && [ "$have" = "$want" ]; then
    log "image $n up to date (source-hash $(printf %s "$want" | cut -c1-12)); skipping the build"
    return 0
  fi
  log "building $n on the cluster"
  oc start-build "$n" -n "$NS" --from-dir="$(image_src_dir)" --follow --wait || return 1
  oc annotate is "$n" -n "$NS" --overwrite "io.rhoai-demo/source-hash=$want" >/dev/null
}
