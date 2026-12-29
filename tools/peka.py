"""Подключение исходников по peka.lock. В рабочем каталоге остаются только нужные модули."""

import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
MODULES = {"D2": "core", "Computer": "computer", "PekOS": "system"}


def git(folder, *args):
    return subprocess.check_output(["git", *args], cwd=folder).strip()


def checksum(folder):
    digest = hashlib.sha256()
    for path in sorted(folder.rglob("*"), key=lambda p: p.relative_to(folder).as_posix()):
        if path.is_symlink():
            raise SystemExit(f"Ссылка в исходниках {path}")
        if path.is_file() and path != folder / ".peka-version":
            digest.update(path.relative_to(folder).as_posix().encode() + b"\0")
            digest.update(hashlib.sha256(path.read_bytes()).digest())
    return digest.hexdigest()


def export(repo, revision, name, tmp, local):
    target = tmp / name
    if local:
        source = Path(local).expanduser().resolve() / repo
        if not (source / name).is_dir():
            raise SystemExit(f"Нет каталога {source / name}")
        paths = git(source, "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", name)
        for raw in paths.rstrip(b"\0").split(b"\0"):
            rel = Path(raw.decode())
            if (source / rel).is_file():
                (tmp / rel).parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(source / rel, tmp / rel, follow_symlinks=False)
        return
    url = f"https://github.com/PekaProject/{repo}.git"
    git(tmp, "init", "--quiet", "--bare", "git")
    git(tmp / "git", "fetch", "-q", "--depth=1", "--no-tags", url, revision)
    if git(tmp / "git", "rev-parse", "FETCH_HEAD").decode() != revision:
        raise SystemExit(f"Не совпала ревизия {repo}")
    git(tmp / "git", "archive", "--format=zip", "--output=../src.zip", revision, name)
    with zipfile.ZipFile(tmp / "src.zip") as archive:
        archive.extractall(tmp)


def sync(repo, revision):
    name = MODULES[repo]
    if not re.fullmatch("[0-9a-f]{40}", revision):
        raise SystemExit(f"В peka.lock нужна полная ревизия {repo}")
    folder = ROOT / name
    marker = folder / ".peka-version"
    local = os.environ.get("PEKA_WORKSPACE")
    if folder.is_symlink() or marker.is_symlink():
        raise SystemExit(f"Проверьте ссылку {folder}")
    existing = None
    if folder.exists():
        if not marker.is_file():
            raise SystemExit(f"Каталог {folder} занят. Сохраните его отдельно")
        ref, existing = marker.read_text().split()
        if existing != checksum(folder):
            raise SystemExit(f"В {folder} есть изменения. Сохраните их перед сборкой")
        if not local and ref == revision:
            return
    with tempfile.TemporaryDirectory(dir=ROOT, prefix=".import-") as work:
        tmp = Path(work)
        export(repo, revision, name, tmp, local)
        digest = checksum(tmp / name)
        label = "local" if local else revision
        if digest == existing:
            if ref != label:
                marker.write_text(f"{label} {digest}\n")
            return
        (tmp / name / marker.name).write_text(f"{label} {digest}\n")
        if folder.exists():
            folder.rename(tmp / "previous")
        try:
            (tmp / name).rename(folder)
        except OSError:
            if (tmp / "previous").exists():
                (tmp / "previous").rename(folder)
            raise
        print(f"{repo}  {label}", flush=True)


def main():
    lock = json.loads((ROOT / "peka.lock").read_bytes())
    for name in lock:
        sync(name, lock[name])
    if len(sys.argv) == 1:
        return
    paths = [ROOT / "tools", *(ROOT / name / "tools" for name in MODULES.values())]
    env = dict(os.environ, PYTHONPATH=os.pathsep.join(map(str, paths)), PYTHONDONTWRITEBYTECODE="1")
    if (ROOT / "system/sdk").is_dir():
        env["D2_SDK_EXTENSIONS"] = os.pathsep.join(("computer/sdk", "system/sdk"))
    script, *args = sys.argv[1:]
    raise SystemExit(subprocess.call([sys.executable, "-B", ROOT / script, *args], env=env, cwd=ROOT))


if __name__ == "__main__":
    main()
