"""Build from a Git archive and check release contents."""

import argparse
import json
import re
import subprocess
import sys
import zipfile

from manifest import VERSION, describe, digest
from paths import ROOT
from release import git, snapshot, version, image_info

PEKA_IMAGES = {"programs/bios.d2", "disks/service.img", "disks/boot.img"}
PEKA_RUNTIME = {
    "manual.txt",
    "modules/vm/runtime.lua",
    "modules/machine/platform.lua",
    "modules/machine/crypto.lua",
    "modules/machine/VERSION",
    "modules/disk_api.lua",
    "modules/shared.lua",
    "modules/shared_store.lua",
    "fonts/unifont.bitmap",
}

TAG = re.compile(
    rf"peka-v({VERSION}\.{VERSION}\.{VERSION})(?:-rc\.([1-9][0-9]{{0,2}}))?"
)
DIST = ROOT / "dist"


def package():
    path = ROOT / "platforms/voxelcore/peka/package.json"
    data = json.loads(path.read_text(encoding="utf-8"))
    if data["id"] != "peka":
        raise ValueError(f"Проверьте id в {path}")
    return data

def release_number(tag):
    match = TAG.fullmatch(tag)
    if not match:
        raise ValueError(f"Неизвестный тег {tag}")
    expected = package()["version"]
    if match[1] != expected:
        raise ValueError(f"Тег {tag} не совпадает с версией в исходниках {expected}")
    return tag.removeprefix("peka-v")


def metadata(tag, commit):
    number = package()["version"]
    label = release_number(tag)
    requires = {}
    for dep in package().get("dependencies", ()):
        name, minimum = dep.removeprefix("!").split("@>=")
        requires["voxelcore" if name == "base" else name] = minimum
    return dict(
        format=1,
        product="peka",
        title="Peka " + label.replace("-rc.", " RC"),
        version=number,
        tag=tag,
        prerelease=label != number,
        commit=commit,
        requires=requires,
        includes={
            "d2": (ROOT / "core/VERSION").read_text().strip(),
            "computer": version("computer"),
            "pekos": version("pekos"),
        },
        local=False,
    )


def check_zip(path):
    name = "peka"
    licenses = {f"{name}/licenses/{n}": n for n in ("LICENSE", "ASSETS.md")}
    required = set(
        (f"{name}/package.json", f"{name}/icon.png", f"{name}/scripts/world.lua")
    )
    disks = {f"{name}/{path}" for path in PEKA_IMAGES}
    required.update(f"{name}/{path}" for path in PEKA_RUNTIME)
    licenses["peka/licenses/MECHANICS.md"] = (
        "platforms/voxelcore/peka/licenses/MECHANICS.md"
    )
    for n in ("OFL-Unifont.txt", "Unicode.txt"):
        licenses["peka/licenses/" + n] = "computer/licenses/" + n

    with zipfile.ZipFile(path) as z:
        names = z.namelist()
        if len(set(n.casefold() for n in names)) != len(names) or z.testzip():
            raise ValueError(f"Повреждён архив или повторяются имена в {path.name}")
        missing = (required | disks | licenses.keys()) - set(names)
        if missing:
            raise ValueError(f"В {path.name} нет {sorted(missing)}")
        for entry in names:
            if (
                "\\" in entry
                or ":" in entry
                or any(not p or p.startswith(".") for p in entry.split("/"))
                or entry.lower().endswith(
                    (".pak", ".wad", ".zip", ".key", ".pem", ".exe", ".dll")
                )
                or (entry.lower().endswith((".img", ".d2")) and entry not in disks)
                or not entry.startswith("peka/")
            ):
                raise ValueError(f"Лишний файл в {path.name}   {entry}")
        for dest, src in licenses.items():
            if z.read(dest) != (ROOT / src).read_bytes():
                raise ValueError(f"Проверьте лицензию {dest}")
        if json.loads(z.read("peka/package.json")) != package():
            raise ValueError(f"Изменён package.json в {path.name}")
        if z.read("peka/modules/machine/VERSION").decode().strip() != version("computer"):
            raise ValueError("Неверная версия компьютера в моде")
        image_info(z.read("peka/disks/boot.img"))


def write_or_check(folder, tag, commit, *, write=False):
    data = metadata(tag, commit)
    name = f"Peka-{release_number(tag)}.zip"
    check_zip(folder / name)
    data["files"] = [describe(name, (folder / name).read_bytes())]
    raw = (json.dumps(data, ensure_ascii=False, indent=2) + "\n").encode()
    sums = "".join(f"{f['sha256']}  {f['name']}\n" for f in data["files"])
    sums += f"{digest(raw)}  manifest.json\n"
    for name, content in (("manifest.json", raw), ("SHA256SUMS", sums.encode())):
        path = folder / name
        if write:
            path.write_bytes(content)
        elif path.read_bytes() != content:
            raise ValueError(f"Не совпадает {name} в {folder}")
    expected = {f["name"] for f in data["files"]} | {"manifest.json", "SHA256SUMS"}
    if {p.name for p in folder.iterdir()} != expected or any(
        p.is_symlink() for p in folder.iterdir()
    ):
        raise ValueError(f"Проверьте состав каталога {folder}")
    return data

def build(tag, commit, dest):
    with snapshot(commit) as (folder, env):
        subprocess.run(
            [sys.executable, "-B", "tools/peka.py", "tools/project.py", "package"],
            cwd=folder,
            env=env,
            check=True,
        )
        output = folder / "dist"
        name = f"Peka-{package()['version']}.zip"
        target = f"Peka-{release_number(tag)}.zip"
        if name != target:
            (output / name).rename(output / target)
        data = write_or_check(output, tag, commit, write=True)
        if dest.exists():
            if write_or_check(dest, tag, commit) != data:
                raise ValueError(
                    f"Уже есть другой выпуск {dest}. Сохраните его отдельно"
                )
        else:
            dest.parent.mkdir(parents=True, exist_ok=True)
            output.rename(dest)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("build", "check", "list"))
    parser.add_argument("tag", nargs="?")
    args = parser.parse_args()
    if not args.tag and args.action != "list":
        parser.error("Нужен тег выпуска")
    tag = args.tag or f"peka-v{package()['version']}"
    name = f"Peka-{release_number(tag)}.zip"
    if args.action == "list":
        print(tag, name)
        return
    commit = git("rev-parse", "--verify", f"refs/tags/{tag}^{{commit}}")
    if git("rev-parse", "HEAD") != commit or git(
        "status", "--porcelain", "--untracked-files=no"
    ):
        raise ValueError("Для выпуска нужен чистый рабочий каталог на коммите тега")
    dest = DIST / "releases" / tag
    if args.action == "build":
        build(tag, commit, dest)
    data = write_or_check(dest, tag, commit)
    print(f"{data['title']}   {commit}   {dest}")


if __name__ == "__main__":
    try:
        main()
    except (
        OSError,
        ValueError,
        KeyError,
        zipfile.BadZipFile,
        subprocess.CalledProcessError,
    ) as error:
        sys.exit(str(error))
