#!/usr/bin/env bash
# Updates the OpenAPI snapshot the contract test (test/contract) runs against.
#
# Usage: tool/update_contract.sh [tag]   (default: latest release of bonflow-server)
set -euo pipefail
cd "$(dirname "$0")/.."

tag="${1:-latest}"
# Unauthenticated GitHub API calls from shared CI runners are often rate limited (HTTP 403), so use a token if given.
auth=()
if [ -n "${GITHUB_TOKEN:-}" ]; then
  auth=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
fi
if [ "$tag" = latest ]; then
  tag="$(curl -fsSL ${auth[@]+"${auth[@]}"} https://api.github.com/repos/bonflow/bonflow-server/releases/latest | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p')"
fi
curl -fsSL -o test/contract/openapi.json \
  "https://github.com/bonflow/bonflow-server/releases/download/${tag}/openapi-${tag}.json"
echo "Contract snapshot is now bonflow-server ${tag}. Run 'flutter test test/contract'."
