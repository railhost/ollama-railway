#!/usr/bin/env bash
# Starts Ollama on localhost and Caddy on $PORT as an unprivileged user, with
# models on the Railway volume. Pulls the models named in MODELS in the
# background, so the service is up while they download. If either process
# exits, the container exits and Railway restarts it.
set -euo pipefail

DATA_DIR="${DATA_DIR:-/data}"
APP_USER=ollama

log() { echo "[railway-entrypoint] $*"; }

# Railway mounts volumes as root. Fix ownership once, then drop privileges.
if [ "$(id -u)" = 0 ]; then
  mkdir -p "$OLLAMA_MODELS"
  rm -rf "$DATA_DIR/lost+found"
  if [ "$(stat -c %U "$DATA_DIR")" != "$APP_USER" ] || [ "$(stat -c %U "$OLLAMA_MODELS")" != "$APP_USER" ]; then
    log "Giving $APP_USER ownership of $DATA_DIR"
    chown -R "$APP_USER:$APP_USER" "$DATA_DIR"
  fi
  exec setpriv --reuid="$APP_USER" --regid="$APP_USER" --init-groups "$0" "$@"
fi

# Without a key the API would be open to anyone who finds the URL.
if [ -z "${API_KEY:-}" ]; then
  log "ERROR: API_KEY is empty. Set it; every request must send Authorization: Bearer <API_KEY>."
  exit 1
fi
if [ "${#API_KEY}" -lt 16 ]; then
  log "WARNING: API_KEY is shorter than 16 characters. Use a long random key."
fi

log "Starting Ollama $(cat /etc/ollama-version) behind an API key on port ${PORT:-8080}"
env -u API_KEY ollama serve &
ollama_pid=$!
caddy run --config /etc/caddy/Caddyfile --adapter caddyfile &
caddy_pid=$!
trap 'kill -TERM "$ollama_pid" "$caddy_pid" 2>/dev/null || true' TERM INT

# Pulls each model in MODELS (commas or spaces between names) that is not on
# the volume yet. A failed pull is logged and does not stop the server.
pull_models() {
  local model out
  for _ in $(seq 1 60); do
    ollama list >/dev/null 2>&1 && break
    sleep 1
  done
  for model in ${MODELS//,/ }; do
    if ollama show "$model" >/dev/null 2>&1; then
      log "Model $model is already on the volume"
    elif out="$(ollama pull "$model" 2>&1)"; then
      log "Pulled model $model"
    else
      log "WARNING: could not pull model $model: ${out##*$'\r'}"
    fi
  done
}
pull_models &

set +e
wait -n "$ollama_pid" "$caddy_pid"
status=$?
kill -TERM "$ollama_pid" "$caddy_pid" 2>/dev/null
wait "$ollama_pid" "$caddy_pid" 2>/dev/null
exit "$status"
