# shellcheck shell=bash
# Shared by the action's scripts; sourced, not run.

CURL=(curl -fsSL --retry 3 --retry-all-errors --connect-timeout 20)

fail() {
  printf '::error::%s\n' "$*" >&2
  exit 1
}

# GitHub REST API GET. The token is sent to api.github.com only.
api_get() {
  local -a auth=()
  if [[ -n "${LL_TOKEN:-}" && "${GITHUB_SERVER_URL:-https://github.com}" == https://github.com ]]; then
    auth=(-H "Authorization: Bearer $LL_TOKEN")
  fi
  "${CURL[@]}" "${auth[@]}" -H 'Accept: application/vnd.github+json' "https://api.github.com/$1"
}

# download <owner/repo> <tag> <asset> <file>: a release asset, checked against the SHA-256 GitHub records for it.
download() {
  local repo=$1 tag=$2 asset=$3 file=$4 digest
  "${CURL[@]}" -o "$file.part" "https://github.com/$repo/releases/download/$tag/$asset" ||
    fail "Could not download $asset from $repo $tag."
  digest=$(api_get "repos/$repo/releases/tags/$tag" 2>/dev/null | python3 -I -c '
import json, sys
for asset in json.load(sys.stdin).get("assets", []):
    if asset.get("name") == sys.argv[1]:
        print((asset.get("digest") or "").removeprefix("sha256:"))
        break
' "$asset" 2>/dev/null) || digest=''
  if [[ -z "$digest" ]]; then
    echo "::warning::GitHub gave no SHA-256 for $asset, so the download was not compared."
  elif [[ "$(sha256sum "$file.part" | cut -d' ' -f1)" != "$digest" ]]; then
    fail "$asset does not match the SHA-256 of the release."
  fi
  mv -f -- "$file.part" "$file"
}
