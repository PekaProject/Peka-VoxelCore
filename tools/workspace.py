"""Общие команды для рабочего дерева Peka."""

import argparse
import os
import shutil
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
        "custom/content/peka",
    ):
        path = BUILD / name
        if path.is_dir():
            if path.resolve() != BUILD.parent.resolve() / "build" / name:
                raise SystemExit(f"Ожидался каталог сборки без ссылок: {path}")
            shutil.rmtree(path)
            print(f"Удалён {path}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("doctor", "clean"))
    args = parser.parse_args()
    if args.command == "doctor":
        doctor()
    else:
        clean()
