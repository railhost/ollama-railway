#!/usr/bin/env bash
# Builds the image, starts it from docker-compose.yml and checks what a template
# user depends on: the server runs as an unprivileged user, the API refuses
# requests without the key, the key works, the starting model is pulled, chat
# works over both the Ollama and the OpenAI-style API, tokens stream, models
# survive a restart, and the server refuses to start without a key.
# Used locally and by CI. Needs docker, curl, python3 and openssl.
set -euo pipefail

cd "$(dirname "$0")/.."
PORT="${SMOKE_PORT:-39500}"
BASE="http://127.0.0.1:$PORT"
MODEL=smollm2:135m
export SMOKE_PORT="$PORT" SMOKE_MODELS="$MODEL"
export SMOKE_API_KEY="smoke-$(openssl rand -hex 16)"
WORK="$(mktemp -d)"

compose() { docker compose -p ollama-smoke -f docker-compose.yml "$@"; }

cleanup() {
  compose down -v --remove-orphans >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

fail() {
  echo "FAIL: $*" >&2
  compose logs --tail 60 ollama >&2 || true
  exit 1
}

start() {
  compose up -d >/dev/null 2>&1 || { compose logs --tail 60 >&2; fail "the container did not start"; }
  for _ in $(seq 1 120); do
    [ "$(status /health)" = 200 ] && return 0
    sleep 1
  done
  fail "server did not answer /health"
}

# Usage: status [curl options] <path>. Prints the HTTP status code.
status() {
  local path="${!#}" opts=("${@:1:$#-1}")
  curl -s -o /dev/null -w '%{http_code}' ${opts[@]+"${opts[@]}"} "$BASE$path" 2>/dev/null || true
}
# Usage: api <path> [json body]. Calls the API with the key and prints the body.
api() {
  if [ $# -gt 1 ]; then
    curl -fsS -H "Authorization: Bearer $SMOKE_API_KEY" -H 'content-type: application/json' -d "$2" "$BASE$1"
  else
    curl -fsS -H "Authorization: Bearer $SMOKE_API_KEY" "$BASE$1"
  fi
}
# Usage: json <python expression on d>. Reads JSON on stdin.
json() { python3 -I -c "import json, sys; d = json.load(sys.stdin); print($1)"; }
has_model() { api /api/tags | json "'$MODEL' in [m['name'] for m in d['models']]"; }

generate() {
  api /api/generate "{\"model\":\"$MODEL\",\"prompt\":\"Say hello.\",\"stream\":false,\"options\":{\"num_predict\":16}}" \
    | json "d['response'].strip()"
}

if [ -z "${SKIP_BUILD:-}" ]; then
  compose build ollama
fi
compose down -v --remove-orphans >/dev/null 2>&1 || true

echo "== first boot"
start
version="$(compose exec -T ollama cat /etc/ollama-version | tr -d '\r')"
echo "Ollama $version"
[ "$(compose exec -T ollama stat -c %U /proc/1)" = ollama ] || fail "the server is not running as the unprivileged user"
[ "$(compose exec -T ollama stat -c %U /data/models)" = ollama ] || fail "the models folder on the volume is not owned by the app user"

echo "== the API needs the key"
for path in /api/tags /api/version /v1/models /; do
  [ "$(status "$path")" = 401 ] || fail "$path answers without a key"
  [ "$(status -H 'Authorization: Bearer wrong-key' "$path")" = 401 ] || fail "$path answers with a wrong key"
  [ "$(status -H "Authorization: Bearer ${SMOKE_API_KEY}x" "$path")" = 401 ] || fail "$path answers with a longer key"
done
[ "$(status -X POST -d '{"model":"x"}' /api/pull)" = 401 ] || fail "models can be pulled without a key"
[ "$(status -X DELETE -d "{\"model\":\"$MODEL\"}" /api/delete)" = 401 ] || fail "models can be deleted without a key"

echo "== the key works"
[ "$(api /api/version | json "d['version']")" = "$version" ] || fail "/api/version did not report $version"
[ "$(status -H "Authorization: Bearer $SMOKE_API_KEY" /v1/models)" = 200 ] || fail "/v1/models failed with the key"

echo "== the starting model is pulled"
for _ in $(seq 1 300); do
  [ "$(has_model)" = True ] && break
  sleep 1
done
[ "$(has_model)" = True ] || fail "$MODEL was not pulled from MODELS"

echo "== chat works"
reply="$(generate)" || fail "/api/generate failed"
[ -n "$reply" ] || fail "/api/generate gave an empty answer"
echo "Ollama API: $reply"
reply="$(api /v1/chat/completions "{\"model\":\"$MODEL\",\"messages\":[{\"role\":\"user\",\"content\":\"Say hello.\"}],\"max_tokens\":16}" \
  | json "d['choices'][0]['message']['content'].strip()")" || fail "/v1/chat/completions failed"
[ -n "$reply" ] || fail "/v1/chat/completions gave an empty answer"
echo "OpenAI API: $reply"
api /api/generate "{\"model\":\"$MODEL\",\"prompt\":\"Count to five.\",\"options\":{\"num_predict\":16}}" >"$WORK/stream" \
  || fail "streaming /api/generate failed"
[ "$(wc -l <"$WORK/stream")" -gt 2 ] || fail "the answer did not stream"

echo "== restart keeps the models"
compose down >/dev/null 2>&1
SMOKE_MODELS="" start
[ "$(has_model)" = True ] || fail "$MODEL is gone after restart"
[ -n "$(generate)" ] || fail "chat failed after restart"

echo "== no key, no start"
compose down >/dev/null 2>&1
if SMOKE_API_KEY="" compose run --rm -T --no-deps ollama >"$WORK/nokey" 2>&1; then
  fail "the server started without API_KEY"
fi
grep -q 'API_KEY is empty' "$WORK/nokey" || { cat "$WORK/nokey" >&2; fail "no clear error without API_KEY"; }

echo "PASS"
