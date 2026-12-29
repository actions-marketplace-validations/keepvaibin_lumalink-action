#!/usr/bin/env bash
# Builds, checks, packs and verifies one mod, then sets the outputs and the job summary.
set -euo pipefail
here=$(dirname "${BASH_SOURCE[0]}")
# shellcheck source=scripts/common.sh
source "$here/common.sh"

for name in BUILD CHECK PACK VERIFY UPLOAD; do
  value="LL_$name"
  [[ "${!value}" == true || "${!value}" == false ]] || fail "The $name input must be true or false, not '${!value}'."
done

install="$HOME/.local/share/lumalink-ci/$LL_TAG-$LL_ARCH"
lumalink="$install/lumalink"
work=$(mktemp -d "$RUNNER_TEMP/lumalink.XXXXXX")
trap 'rm -rf -- "$work"' EXIT

# This run's own data folder, and no overrides from the runner's environment.
unset LUMALINK_TARGET LUMALINK_TARGETS LUMALINK_CLANG LUMA_INCLUDE
export LUMALINK_DATA="$work/data" LUMALINK_NO_UPDATE_CHECK=1

if [[ -n "${LL_SDK_VERSION:-}" ]]; then
  "$lumalink" target add "$HOME/.local/share/lumalink-ci/nebula-sdk/$LL_SDK_VERSION/Nebula-$LL_SDK_VERSION-ModSDK.zip"
fi

python3 -I "$here/prepare.py" "$work" "$install"
# shellcheck source=/dev/null
source "$work/env"

if [[ -n "${LL_SDK_VERSION:-}" ]]; then
  "$lumalink" target use "$TARGET_ID"
fi

# --no-installed keeps an installed Nebula out, so --names has to name the SDK.
inputs=(--target "$TARGET_ID" --no-installed --names "$NAMES")
if [[ -n "$MODS" ]]; then
  inputs+=(--mods "$MODS")
fi
IFS=$' ,\t\r\n' read -r -d '' -a platforms <<<"${LL_PLATFORMS:-}" || true
for platform in "${platforms[@]}"; do
  [[ -n "$platform" ]] && inputs+=(--platform "$platform")
done

done_steps=()
# step <name> <lumalink arguments...>
step() {
  local name=$1
  shift
  echo "::group::lumalink $name"
  "$lumalink" "$name" "$@" || {
    echo "::endgroup::"
    fail "lumalink $name failed for $MOD_ID $MOD_VERSION (see the log above)."
  }
  echo "::endgroup::"
  done_steps+=("$name")
}

if [[ "$LL_BUILD" == true ]]; then
  if [[ "$HAS_CODE" == true ]]; then
    step build "$STAGE" "${inputs[@]}"
  else
    echo "No code in source/, so there is nothing to build."
  fi
fi
if [[ "$LL_CHECK" == true ]]; then
  step check "$STAGE" "${inputs[@]}"
fi

luma_path='' luma_name='' sha256=''
if [[ "$LL_PACK" == true ]]; then
  mkdir -p -- "$(dirname -- "$OUT")"
  # pack never writes over a file.
  rm -f -- "$OUT"
  step pack "$STAGE" "${inputs[@]}" -o "$OUT"
  if [[ "$LL_VERIFY" == true ]]; then
    step verify "$OUT" --source "$STAGE" --target "$TARGET_ID"
  fi
  luma_path=$OUT
  luma_name=$(basename -- "$OUT")
  sha256=$(sha256sum <"$OUT" | cut -d' ' -f1)
fi

{
  echo "luma-path=$luma_path"
  echo "luma-name=$luma_name"
  echo "sha256=$sha256"
  echo "mod-id=$MOD_ID"
  echo "mod-version=$MOD_VERSION"
  echo "artifact-name=$ARTIFACT_NAME"
} >>"$GITHUB_OUTPUT"

built_for=$(python3 -I -c '
import json, sys
from pathlib import Path
stage = Path(sys.argv[1])
code = json.load(open(stage / "luma.json", encoding="utf-8")).get("code") or {}
plats = code.get("platforms") or []
if not plats and (stage / "code").is_dir():
    plats = sorted(p.name for p in (stage / "code").iterdir() if p.is_dir())
print(", ".join(plats) or "none (no code)")
' "$STAGE")

if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  {
    echo "### $MOD_ID $MOD_VERSION"
    echo
    echo "| | |"
    echo "|---|---|"
    echo "| Steps passed | ${done_steps[*]:-none} |"
    echo "| Code platforms | $built_for |"
    echo "| LumaLink | $LL_TAG |"
    echo "| Nebula SDK | ${LL_SDK_VERSION:-bundled} ($TARGET_ID) |"
    if [[ -n "$luma_name" ]]; then
      echo "| File | \`$luma_name\` ($(stat -c %s -- "$OUT") bytes) |"
      echo "| SHA-256 | \`$sha256\` |"
    fi
  } >>"$GITHUB_STEP_SUMMARY"
fi
