#!/usr/bin/env bash
# Akatheon Turbo: fetches the pinned release archive, checks its SHA-256, and runs it.
# Copyright (c) 2026 Beaverise Inc. ("Akatheon"). All rights reserved. Patent Pending - U.S. Provisional App. No. 64/178,842.
# Use is governed by LICENSE.
set -euo pipefail

VERSION=1.3.3
SHA256=91116c208dc220c2a89786ebf094be21f90c79ac177497c2b5d2dd17f92706ff
URL=${AKATHEON_TURBO_URL:-https://dl.akatheon.com/turbo/$VERSION/akatheon-turbo-$VERSION-linux-x86_64.tar.gz}

ARG=${1:-}

# 1.3.3: Akatheon never blocks a build. When the archive cannot be used (no download, a SHA-256 that does not match, a
# runner it does not support), nothing of it runs: the test command runs as written, every test, and the step says
# why. The licence key, the signing key, the job's token and model API keys stay out of the tests' environment.
fallback() {
  local why=$1
  if [ "$ARG" = key ]; then
    [ -n "${GITHUB_OUTPUT:-}" ] && echo "id=unavailable" >> "$GITHUB_OUTPUT"
    exit 0
  fi
  local then="the test command runs as written (every test)"
  [ "${AKCI_MODE:-shadow}" = plan ] && then="every shard runs, as without Turbo"
  echo "::warning title=Akatheon Turbo::$why; $then"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    printf '### Akatheon Turbo: %s; %s\n' "$why" "$then" >> "$GITHUB_STEP_SUMMARY"
  fi
  if [ "${AKCI_MODE:-shadow}" = plan ]; then
    local n=${AKCI_SHARDS:-}
    [ -n "$n" ] || n=$(printf '%s\n' "${AKCI_COMMAND:-}" | grep -oE -- '--(splits|num-shards)[= ]+[0-9]+' | grep -oE '[0-9]+$' | head -1 || true)
    case "$n" in ''|*[!0-9]*|0) n=1 ;; esac
    local m
    m=$(awk -v n="$n" 'BEGIN { printf "{\"include\":["; for (g = 1; g <= n; g++) printf "%s{\"group\":%d,\"splits\":%d}", (g > 1 ? "," : ""), g, n; printf "]}" }')
    if [ -n "${GITHUB_OUTPUT:-}" ]; then
      { echo "matrix=$m"; echo "fits-one-job=$([ "$n" = 1 ] && echo true || echo false)"; echo "skip=false"
        echo "basis=archive_unavailable"; } >> "$GITHUB_OUTPUT"
    fi
    exit 0
  fi
  [ -n "${AKCI_COMMAND:-}" ] || { echo "Akatheon Turbo: no test command" >&2; exit 2; }
  # the command's words as the action reads them (a bash array, as akatheon-ci does)
  eval "CMD=($AKCI_COMMAND)"
  exec env -u AKCI_LICENSE_KEY -u AKATHEON_CI_TOKEN -u AKCI_SIGNING_KEY -u AKCI_GITHUB_TOKEN -u ANTHROPIC_API_KEY \
    -u OPENAI_API_KEY -u GEMINI_API_KEY -u GOOGLE_API_KEY -u AZURE_API_KEY "${CMD[@]}"
}

if [ "$(uname -s)-$(uname -m)" != Linux-x86_64 ]; then
  fallback "Akatheon Turbo runs on Linux x86_64 runners (this one is $(uname -s)-$(uname -m))"
fi

DIR="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/akatheon-turbo-$VERSION"
if [ ! -f "$DIR/.verified" ]; then
  rm -rf "$DIR" "$DIR.tar.gz"
  mkdir -p "$DIR"
  if ! curl -fsSL --retry 3 --retry-delay 2 "$URL" -o "$DIR.tar.gz"; then
    rm -f "$DIR.tar.gz"
    fallback "the release archive could not be downloaded"
  fi
  if ! echo "$SHA256  $DIR.tar.gz" | sha256sum -c --quiet - ; then
    rm -f "$DIR.tar.gz"
    fallback "the downloaded archive does not match its pinned SHA-256, so none of it ran"
  fi
  if ! tar -xzf "$DIR.tar.gz" -C "$DIR" --strip-components=1; then
    rm -rf "$DIR" "$DIR.tar.gz"
    fallback "the release archive could not be unpacked"
  fi
  rm -f "$DIR.tar.gz"
  touch "$DIR/.verified"
fi

# the certificates folder is never part of the change under test
CERTS=${AKCI_CERTS_DIR:-.akatheon-ci}
if EXCLUDE=$(git rev-parse --git-path info/exclude 2>/dev/null) && ! grep -qxF "$CERTS/" "$EXCLUDE" 2>/dev/null; then
  mkdir -p "$(dirname "$EXCLUDE")"
  echo "$CERTS/" >> "$EXCLUDE"
fi

export AKCI_PLUGIN_DIR="$DIR/poly"
export AKCI_RT_LIB="$DIR/lib/libak_rt.so"
exec "$DIR/bin/akatheon-ci" action "$@"
