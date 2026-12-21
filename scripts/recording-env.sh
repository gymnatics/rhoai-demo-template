#!/usr/bin/env bash
# Source this before `npx rdk record --env-script scripts/recording-env.sh` (rdk record sources it
# for you) or before `npx rdk login`:
#
#   source scripts/recording-env.sh && npx rdk login
#
# Exports RDK_LOGIN_URL, RDK_LOGIN_USER, RDK_LOGIN_PASSWORD_ENV (the NAME of the variable that holds
# the password) and DEMO_PERSONA_SECRET (the persona's generated password, read from a labelled
# cluster Secret). The value is never echoed. Needs oc logged in to the cluster.
# Replace the Secret name/key below with your demo's; label the Secret with
# app.kubernetes.io/part-of=<demo name> (secret_apply does) so cleanup removes it.

_demo_ns="${DEMO_NAMESPACE:-example-demo}"
_demo_name="${DEMO_PERSONA_SECRET_NAME:-demo-persona}"
_demo_get() {
  oc get secret "$_demo_name" -n "$_demo_ns" -o json 2>/dev/null \
    | jq -r --arg k "$1" '.data[$k] // empty' \
    | { base64 --decode 2>/dev/null || base64 -D 2>/dev/null || base64 -d; }
}
_demo_origin="$(_demo_get DASHBOARD_ORIGIN)"
_demo_secret="$(_demo_get PERSONA_SECRET)"
if [ -z "$_demo_origin" ] || [ -z "$_demo_secret" ]; then
  echo "recording-env: Secret $_demo_name not readable in namespace $_demo_ns (oc login? deploy.sh deploy)" >&2
  unset _demo_ns _demo_name _demo_origin _demo_secret
  unset -f _demo_get
  return 1 2>/dev/null || exit 1
fi
export RDK_LOGIN_URL="$_demo_origin"
export RDK_LOGIN_USER="${DEMO_PERSONA:-presenter}"
export RDK_LOGIN_PASSWORD_ENV="DEMO_PERSONA_SECRET"
export DEMO_PERSONA_SECRET="$_demo_secret"
unset _demo_ns _demo_name _demo_origin _demo_secret
unset -f _demo_get
echo "recording-env: login variables set for user ${RDK_LOGIN_USER} (credential in DEMO_PERSONA_SECRET, not shown)" >&2
