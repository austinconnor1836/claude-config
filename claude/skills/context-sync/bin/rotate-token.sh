#!/usr/bin/env bash
# context-sync — rotate the bearer token.
# Stops the server, deletes state/auth-token, restarts (which regenerates it).
set -euo pipefail

SKILL_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TOKEN_FILE="$SKILL_ROOT/state/auth-token"

"$SKILL_ROOT/bin/stop.sh" >/dev/null
if [[ -f "$TOKEN_FILE" ]]; then
  rm "$TOKEN_FILE"
  echo "old token deleted"
fi
"$SKILL_ROOT/bin/start.sh"
echo
echo "new token written to: $TOKEN_FILE"
echo "print it with:  cat $TOKEN_FILE"
