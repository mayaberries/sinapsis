#!/usr/bin/env bash
# verify.sh [TEST-ID ...]: Sinapsis' definition of done (the workspace's docs/WORKFLOW.md).
#   With test IDs: lint, then only the suites whose tests carry those IDs, running only
#   those tests. Fails if an ID is in no test.
#   Without: lint, typecheck and every suite (what CI runs).
# Starts PostgreSQL and Redis if they're stopped, so Docker must be running.
set -euo pipefail
cd "$(dirname "$0")"

if [ $# -eq 0 ]; then
  make lint typecheck test
  exit
fi

backend=() unit=() e2e=()
for id in "$@"; do
  [[ "$id" =~ ^[A-Z]{3}-[0-9]{3}$ ]] || { echo "verify.sh: \"$id\" isn't a test ID (XXX-NNN)" >&2; exit 2; }
  found=0
  if grep -rqE "\b$id\b" backend/tests; then backend+=("$id"); found=1; fi
  if grep -rqE "\b$id\b" frontend/tests/unit 2>/dev/null; then unit+=("$id"); found=1; fi
  if grep -rqE "\b$id\b" frontend/tests/e2e 2>/dev/null; then e2e+=("$id"); found=1; fi
  [ $found -eq 1 ] || { echo "verify.sh: no test carries $id" >&2; exit 1; }
done

make lint
join() { local IFS='|'; echo "$*"; }
if [ ${#backend[@]} -gt 0 ]; then
  make services-up
  (cd backend && uv run pytest $(printf -- '--test-id %s ' "${backend[@]}"))
fi
if [ ${#unit[@]} -gt 0 ]; then
  (cd frontend && pnpm test:unit -t "$(join "${unit[@]}")")
fi
if [ ${#e2e[@]} -gt 0 ]; then
  (cd frontend && pnpm test:e2e --grep "$(join "${e2e[@]}")")
fi
