#!/usr/bin/env bash
# Optional module: re-authenticate a CLI whose token is short-lived and has no refresh token
# (for example a client-credentials login with a 5 minute access token).
# Secrets stay in the environment of CMD; nothing is passed in argv by this module.

# relogin_stale NAME -> rc 0 when the last successful login for NAME is older than
# RELOGIN_MAX_AGE seconds (default 240) or never happened.
relogin_stale() {
  local stamp now last
  stamp="$(state_dir)/.last-login-$1"
  now="$(date +%s)"; last="$(cat "$stamp" 2>/dev/null || echo 0)"
  [ $((now - last)) -ge "${RELOGIN_MAX_AGE:-240}" ]
}

# relogin_run NAME CMD [ARGS...] -> run CMD (quietly, stdin closed) when NAME's login is stale and
# record the time on success. A failing login is not fatal here: the real command that follows
# reports the auth error. Use it from a wrapper function:
#   mycli() { relogin_run mycli mycli login --non-interactive; command mycli "$@"; }
relogin_run() {
  local name="$1" dir
  shift
  relogin_stale "$name" || return 0
  dir="$(state_dir)"
  mkdir -p "$dir"
  if "$@" </dev/null >/dev/null 2>&1; then
    date +%s > "$dir/.last-login-$name"
  fi
  return 0
}
