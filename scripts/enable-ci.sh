#!/usr/bin/env bash
# Enables the iOS build workflow once the GitHub token has the `workflow` scope.
#
# GitHub refuses pushes that create or update files under `.github/workflows/`
# unless the token carries the `workflow` scope. The workflow is parked in
# `scripts/ci/ios-build.yml` until that is granted.
#
# Usage:
#   scripts/enable-ci.sh          # activate the workflow and push it
#
# To grant the scope (needs a browser):
#   gh auth refresh -h github.com -s workflow

set -euo pipefail

cd "$(dirname "$0")/.."

SOURCE="scripts/ci/ios-build.yml"
TARGET=".github/workflows/ios-build.yml"

if [[ ! -f "$SOURCE" ]]; then
  echo "Missing $SOURCE" >&2
  exit 1
fi

# Check the token before touching the repo, so a failure is explained.
SCOPES=$(gh auth status 2>&1 | grep -i "token scopes" || true)
echo "Token scopes: ${SCOPES:-unknown}"
if ! echo "$SCOPES" | grep -q "workflow"; then
  cat >&2 <<'EOF'

The token is missing the `workflow` scope, so the push below will be rejected.

Grant it with:
    gh auth refresh -h github.com -s workflow

That prints a one-time code and a URL. Open the URL, enter the code, and
authorize. Then re-run this script.
EOF
  exit 1
fi

mkdir -p "$(dirname "$TARGET")"
cp "$SOURCE" "$TARGET"

# Validate the YAML before pushing it.
python3 - <<'PY'
import sys
try:
    import yaml
except ImportError:
    print("PyYAML not available; skipping YAML validation.")
    sys.exit(0)
with open(".github/workflows/ios-build.yml") as handle:
    yaml.safe_load(handle)
print("Workflow YAML is valid.")
PY

git add "$TARGET"
if git diff --cached --quiet -- "$TARGET"; then
  echo "$TARGET is already committed."
else
  git commit -q -m "ci: enable the iOS build workflow"
fi

git push origin HEAD
echo
echo "The iOS build workflow is live. Watch it with:"
echo "  gh run watch"
echo "  gh run list"
