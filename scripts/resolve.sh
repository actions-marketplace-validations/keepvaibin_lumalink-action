#!/usr/bin/env bash
# Resolves the CPU, the exact LumaLink tag and the Nebula SDK version, so that each cache key names one release.
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

[[ "$(uname -s)" == Linux ]] || fail "This action runs on Linux runners only (use runs-on: ubuntu-24.04)."
case "$(uname -m)" in
  x86_64) arch=x64 ;;
  aarch64 | arm64) arch=arm64 ;;
  *) fail "Unsupported CPU: $(uname -m)" ;;
esac

# exact_tag <owner/repo> <latest|version>: the release tag, vX.Y.Z.
exact_tag() {
  local repo=$1 tag=$2 url
  if [[ "$tag" == latest ]]; then
    tag=$(api_get "repos/$repo/releases/latest" 2>/dev/null |
      python3 -I -c 'import json, sys; print(json.load(sys.stdin)["tag_name"])' 2>/dev/null) || tag=''
    if [[ -z "$tag" ]]; then
      # No API (rate limit): the releases/latest page redirects to the tag.
      url=$("${CURL[@]}" -I -o /dev/null -w '%{url_effective}' "https://github.com/$repo/releases/latest") ||
        fail "Could not find the latest release of $repo."
      tag=${url##*/}
    fi
  fi
  [[ "$tag" == v* ]] || tag="v$tag"
  [[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]] || fail "Not a release version of $repo: $tag"
  printf '%s\n' "$tag"
}

tag=$(exact_tag keepvaibin/lumalink "${LL_VERSION:-latest}")
sdk=''
if [[ -n "${LL_SDK:-}" ]]; then
  sdk=$(exact_tag keepvaibin/nebula "$LL_SDK")
  sdk=${sdk#v}
fi

{
  echo "arch=$arch"
  echo "tag=$tag"
  echo "sdk-version=$sdk"
} >>"$GITHUB_OUTPUT"
echo "LumaLink $tag ($arch), Nebula SDK: ${sdk:-bundled with LumaLink}"
