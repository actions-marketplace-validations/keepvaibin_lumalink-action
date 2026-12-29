<p align="center"><img src="https://raw.githubusercontent.com/keepvaibin/lumalink/main/assets/icon/lumalink.svg" width="128" height="128" alt="LumaLink"></p>

# LumaLink Action

GitHub Action for building, checking, packing, and verifying [Nebula](https://github.com/keepvaibin/nebula) mods
(`.luma` files) with [LumaLink](https://github.com/keepvaibin/lumalink). It runs on a single Linux runner and
cross-compiles mod code for every platform Nebula supports, using the game's own validator before packing.

Modding docs: [nebula.keepvaibin.com/modding/docs](https://nebula.keepvaibin.com/modding/docs/)

## Usage

Run this in any job on `ubuntu-24.04` (x86-64) or `ubuntu-24.04-arm` (ARM64):

```yaml
steps:
  - uses: actions/checkout@v7
  - uses: keepvaibin/lumalink-action@v1
    with:
      path: .                # folder containing luma.json
      upload-artifact: true
```

## Release on a tag

Push a tag like `v1.0.0` to build the mod and publish a GitHub release with the `.luma` file and a `SHA256SUMS` file:

```yaml
name: release
on:
  push:
    tags: ['v*']

permissions:
  contents: write

jobs:
  release:
    runs-on: ubuntu-24.04
    steps:
      - uses: actions/checkout@v7

      - id: mod
        uses: keepvaibin/lumalink-action@v1

      - name: Publish release
        env:
          GH_TOKEN: ${{ github.token }}
          LUMA: ${{ steps.mod.outputs.luma-path }}
          NAME: ${{ steps.mod.outputs.luma-name }}
          SHA256: ${{ steps.mod.outputs.sha256 }}
        run: |
          set -euo pipefail
          printf '%s  %s\n' "$SHA256" "$NAME" > SHA256SUMS
          gh release create "$GITHUB_REF_NAME" "$LUMA" SHA256SUMS --verify-tag --generate-notes
```

Note that the `.luma` filename uses the version from `luma.json`, not the git tag.

## Inputs

| Input | Description | Default |
|---|---|---|
| `path` | Path to the mod folder containing `luma.json` | `.` |
| `working-directory` | Base directory that `path`, `output`, and `extra-mods` are relative to | `.` |
| `lumalink-version` | LumaLink release version to use (`latest` or a tag like `v1.0.2`) | `latest` |
| `nebula-sdk` | Nebula Mod SDK version to target (`latest` or a version like `2.0.1`). Leave empty to use the SDK bundled with LumaLink | empty |
| `extra-mods` | Folder containing dependency mods (`.luma` files or built mod folders) | empty |
| `platforms` | Space- or comma-separated list of target platforms (for example `windows-x64 linux-x64`). Leave empty for all supported platforms | empty |
| `output` | Output path for the packed `.luma` file | `<id>-<version>.luma` |
| `build` | Compile LumaScript and C/C++ sources | `true` |
| `check` | Run the Nebula validator and script checker and fail on errors | `true` |
| `pack` | Pack the mod into a `.luma` file after validation passes | `true` |
| `verify` | Verify the packed `.luma` matches the staged mod folder | `true` |
| `upload-artifact` | Upload the packed `.luma` as a workflow artifact | `false` |
| `artifact-name` | Workflow artifact name | `<id>-<version>` |

## Outputs

| Output | Description |
|---|---|
| `luma-path` | Full path to the packed `.luma` file |
| `luma-name` | Filename of the packed `.luma` file |
| `sha256` | SHA-256 digest of the packed `.luma` file |
| `mod-id` | Mod `id` from `luma.json` |
| `mod-version` | Mod `version` from `luma.json` |
| `lumalink-version` | Resolved LumaLink release tag |
| `cache-hit` | `true` when LumaLink was restored from cache |

`luma-path`, `luma-name`, and `sha256` are empty when `pack` is `false`.

## How it works

Code is cross-compiled for `windows-x64`, `linux-x64`, `linux-arm64`, `macos-arm64`, `macos-x64`, `android-arm64`, and
`android-x64`, along with any extra platforms already listed in `luma.json`. Windows on ARM uses the `windows-x64`
binary, and iOS does not load mod code.

The action stages a clean copy of the mod folder so your checkout is never modified. Top-level repository files (such
as `.git`, `.github`, `README*`, `LICENSE*`, and `*.luma`) are excluded from the copy, and LumaLink reports any other
unexpected file that does not belong in a mod.

LumaLink is downloaded once per release and CPU architecture, verified against GitHub's release SHA-256 digest, and
restored from `actions/cache` on later runs. `GITHUB_TOKEN` is used automatically to avoid GitHub API rate limits.

## Limitations

- Some validation rules require your own copy of the game, which a GitHub Actions runner does not have, so LumaLink
  refuses to pack mods that depend on those checks (such as custom stages, actors, and music packs). Script mods,
  texture packs, and HUD overlays pack normally. For mods that need game files, set `pack: false` to run the rest of
  the checks in CI.
- Even with `build: false`, `lumalink pack` will still compile a mod that contains source files.
- Modpacks (`.lumas`) are not supported.
- Linux runners only (`ubuntu-24.04` or `ubuntu-24.04-arm`).

## License

Licensed under [GPL-3.0-only](LICENSE).
