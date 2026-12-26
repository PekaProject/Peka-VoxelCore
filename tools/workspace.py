"""Общие команды для рабочего дерева Peka."""

import argparse
import json
import os
import shutil
import subprocess
import sys

from paths import BUILD


def doctor():
    if sys.version_info < (3, 10):  # noqa: UP036 - doctor проверяет и старые версии Python
        raise SystemExit("Нужен Python 3.10 или новее")
    print("Python", sys.version.split()[0])
    missing = []
    for tool in ("cmake", os.getenv("CLANG", "clang"), os.getenv("LUAJIT", "luajit")):
        path = shutil.which(tool)
        print(tool, path or "не найден")
        if not path:
            missing.append(tool)
    if missing:
        raise SystemExit("Не найдены инструменты: " + ", ".join(missing))


def clean():
    # В build могут находиться образы пользователя и результаты экспериментов.
    for name in (
        "compiler",
        "content/peka",
        "content/peka_media",
        "custom/content/peka",
    ):
        path = BUILD / name
        if path.is_dir():
            if path.resolve() != BUILD.parent.resolve() / "build" / name:
                raise SystemExit(f"Ожидался каталог сборки без ссылок: {path}")
            shutil.rmtree(path)
            print(f"Удалён {path}")


def show_group(group):
    raw = subprocess.check_output(["task", "--list", "--json", "--no-status"])
    for item in json.loads(raw)["tasks"]:
        if item["name"].startswith(group + ":"):
            name = group if group in (item.get("aliases") or []) else item["name"]
            print(f"task {name:<29} {item['desc']}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("help").add_argument("group")
    commands.add_parser("doctor")
    commands.add_parser("clean")
    args = parser.parse_args()
    if args.command == "help":
        show_group(args.group)
    elif args.command == "doctor":
        doctor()
    else:
        clean()
