#!/usr/bin/env bash
# Pins the Dockerfile to the latest stable releases of Ollama and Caddy.
#
# GitHub's "latest release" skips pre-releases, so the template only follows
# stable releases. The update workflow runs this once a day.
#
# Prints a markdown summary of the changes; prints nothing if nothing changed.
set -euo pipefail

DOCKERFILE="$(dirname "$0")/../Dockerfile"
auth=()
[ -n "${GH_TOKEN:-}" ] && auth=(-H "Authorization: Bearer $GH_TOKEN")

# Usage: bump <ARG name> <label> <GitHub repo> <Docker image>
bump() {
  local arg="$1" label="$2" repo="$3" image="$4" old tag new
  old="$(sed -n "s/^ARG $arg=//p" "$DOCKERFILE")"
  tag="$(curl -fsSL ${auth[@]+"${auth[@]}"} "https://api.github.com/repos/$repo/releases/latest" \
    | sed -n 's/^  "tag_name": "\(.*\)",$/\1/p')"
  new="${tag#v}"

  [[ "$new" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Could not read the latest release of $repo" >&2; exit 1; }
  [ "$old" = "$new" ] && return 0
  docker manifest inspect "$image:$new" >/dev/null || { echo "The image $image:$new does not exist yet" >&2; exit 1; }

  sed -i.bak "s/^ARG $arg=.*/ARG $arg=$new/" "$DOCKERFILE" && rm -f "$DOCKERFILE.bak"
  printf -- '- %s: `%s` → `%s` ([release notes](https://github.com/%s/releases/tag/%s))\n' "$label" "$old" "$new" "$repo" "$tag"
}

bump OLLAMA_VERSION Ollama ollama/ollama ollama/ollama
bump CADDY_VERSION Caddy caddyserver/caddy caddy
