"""Reads luma.json, picks the Nebula target and stages a clean copy of the mod.

Writes <work>/env, a file of shell-quoted assignments for run.sh. LumaLink packs every file in a mod folder and
refuses ones that are not part of a mod (L107), so the repository's own files are left out of the copy. The checkout
is never changed: the build writes into the copy.
"""

import fnmatch
import json
import os
import re
import shlex
import shutil
import sys
import zipfile
from pathlib import Path

# Top-level entries of a repository that are never part of a mod. Anything else unexpected is left in for LumaLink to
# report.
REPOSITORY_FILES = (
    ".git", ".github", ".gitignore", ".gitattributes", ".gitmodules", ".editorconfig", ".vscode", ".idea",
    ".ds_store", "readme*", "license*", "licence*", "copying*", "notice*", "changelog*", "contributing*",
    "sha256sums", "*.luma", "*.lumas",
)
MOD_FOLDERS = {"layers", "code", "media", "saves", "kit", "source", "tests"}
CODE_SUFFIXES = {".lum", ".c", ".cpp", ".cc", ".cxx"}
SAFE_NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._+-]{0,127}")


def fail(message):
    print(f"::error::{message}")
    sys.exit(1)


def read_json(path):
    try:
        with open(path, encoding="utf-8") as file:
            return json.load(file)
    except (OSError, ValueError) as error:
        fail(f"Cannot read {path}: {error}")


def mod_id(path):
    """The id of a mod folder or .luma, or None when it cannot be read (LumaLink then says why)."""
    try:
        if path.is_dir():
            data = (path / "luma.json").read_bytes()
        else:
            with zipfile.ZipFile(path) as archive:
                data = archive.read("luma.json")
        return json.loads(data).get("id")
    except (OSError, ValueError, KeyError, AttributeError, zipfile.BadZipFile):
        return None


def has_code(mod):
    """Whether source/ holds LumaScript, C or C++, which is what `lumalink build` compiles."""
    return any(
        Path(name).suffix.lower() in CODE_SUFFIXES
        for _, _, names in os.walk(mod / "source")
        for name in names
    )


def copy_mod(source, destination, leave_out=()):
    """Copies a mod folder without repository files and without the paths in leave_out. Links stay links."""
    skipped = []

    def ignore(folder, names):
        folder = Path(folder)
        out = []
        for name in names:
            top = folder == source and any(fnmatch.fnmatchcase(name.lower(), p) for p in REPOSITORY_FILES)
            if top or folder / name in leave_out:
                out.append(name)
                skipped.append((folder / name).relative_to(source).as_posix())
        return out

    shutil.copytree(source, destination, symlinks=True, ignore=ignore)
    return sorted(skipped)


def bundled_target(install):
    """The newest target that comes with LumaLink, which is the one LumaLink uses by default."""
    found = []
    for manifest in (install / "targets").glob("*/target.json"):
        data = read_json(manifest)
        version = tuple(int(n) for n in re.findall(r"\d+", str(data.get("min_nebula", ""))))
        found.append((version, data, manifest.parent))
    if not found:
        fail(f"No Nebula SDK found in {install / 'targets'}.")
    _, data, folder = max(found, key=lambda item: item[0])
    return data, folder


def added_target(sdk_zip, data_folder):
    """The target `lumalink target add` made from sdk_zip."""
    with zipfile.ZipFile(sdk_zip) as archive:
        names = [n for n in archive.namelist() if n.split("/")[-1] == "target.json" and n.count("/") <= 1]
        if not names:
            fail(f"No target.json in {sdk_zip.name}.")
        data = json.loads(archive.read(min(names, key=len)))
    return data, data_folder / "targets" / data["id"]


def inside(path, folder):
    return path == folder or folder in path.parents


def main():
    env = os.environ
    work = Path(sys.argv[1]).resolve()
    install = Path(sys.argv[2]).resolve()
    base = Path(env.get("LL_WORKING_DIRECTORY") or ".").resolve()
    mod = (base / (env.get("LL_PATH") or ".")).resolve()

    if not (mod / "luma.json").is_file():
        fail(f"No luma.json in {mod}. Set the path input to the mod folder.")
    manifest = read_json(mod / "luma.json")
    if not isinstance(manifest, dict):
        fail("luma.json is not a JSON object.")
    identifier, version = manifest.get("id"), manifest.get("version")
    for key, value in (("id", identifier), ("version", version)):
        if not isinstance(value, str) or not SAFE_NAME.fullmatch(value):
            fail(f'luma.json needs a "{key}" made of letters, digits and . _ + - (found {value!r}).')

    sdk = env.get("LL_SDK_VERSION")
    if sdk:
        sdk_zip = Path.home() / ".local/share/lumalink-ci/nebula-sdk" / sdk / f"Nebula-{sdk}-ModSDK.zip"
        target, folder = added_target(sdk_zip, Path(env["LUMALINK_DATA"]))
    else:
        target, folder = bundled_target(install)
    names = folder / target.get("names_dir", "luma")

    output = (base / (env.get("LL_OUTPUT") or f"{identifier}-{version}.luma")).resolve()
    if output.suffix != ".luma" or "\n" in str(output):
        fail("The output input must name a .luma file.")
    artifact = env.get("LL_ARTIFACT_NAME") or f"{identifier}-{version}"
    if "\n" in artifact:
        fail("The artifact-name input must be one line.")

    leave_out = {output}
    if inside(output, mod) and output.parent != mod:
        out_top = output.relative_to(mod).parts[0]
        leave_out.add(output.parent if out_top in MOD_FOLDERS else mod / out_top)
    extra = None
    if env.get("LL_EXTRA_MODS"):
        extra = (base / env["LL_EXTRA_MODS"]).resolve()
        if not extra.is_dir():
            fail(f"extra-mods is not a folder: {extra}")
        if inside(mod, extra) and mod == extra:
            fail("extra-mods must not be the mod folder itself.")
        if inside(extra, mod):
            top = extra.relative_to(mod).parts[0]
            leave_out.add(extra if top in MOD_FOLDERS else mod / top)

    stage = work / identifier
    skipped = copy_mod(mod, stage, leave_out)
    if skipped:
        print("Left out of the .luma:", ", ".join(skipped))

    # LumaLink would count this mod's own original in extra-mods as a second mod with the same id (L802).
    mods = ""
    if extra:
        mods = work / "mods"
        mods.mkdir()
        for entry in sorted(extra.iterdir()):
            is_folder = entry.is_dir() and (entry / "luma.json").is_file()
            is_file = entry.is_file() and entry.suffix == ".luma"
            if not (is_folder or is_file) or entry.resolve() == mod or mod_id(entry) == identifier:
                continue
            if is_folder:
                copy_mod(entry.resolve(), mods / entry.name)
                if has_code(entry) and not (entry / "code").is_dir():
                    print(f"::warning::The needed mod {entry.name!r} has source but no built code. "
                          "Build it first, or use its .luma.")
            else:
                shutil.copy2(entry, mods / entry.name)

    values = {
        "TARGET_ID": target["id"],
        "NAMES": names,
        "STAGE": stage,
        "MODS": mods,
        "MOD_ID": identifier,
        "MOD_VERSION": version,
        "HAS_CODE": "true" if has_code(stage) else "false",
        "OUT": output,
        "ARTIFACT_NAME": artifact,
    }
    with open(work / "env", "w", encoding="utf-8", newline="\n") as file:
        for key, value in values.items():
            file.write(f"{key}={shlex.quote(str(value))}\n")


if __name__ == "__main__":
    main()
