#!/usr/bin/env bash
# reset-demo.sh -> put the demo back to the recording start state. rdk record runs it once, or
# before every act with --reset-each:
#
#   npx rdk record --reset scripts/reset-demo.sh --reset-each
#
# Must be safe to repeat and must not print credentials. zsh-safe: works when sourced or run.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)"
NS="${DEMO_NAMESPACE:-example-demo}"
# Replace with the steps that return the demo to its start state, for example
#   oc delete pod -l app=example -n "$NS"          # restart a workload
#   "$ROOT/deploy.sh" deploy --only manifests      # re-apply the desired state
"$ROOT/deploy.sh" deploy --only manifests -n "$NS"
echo "reset: $NS is at the recording start state"
