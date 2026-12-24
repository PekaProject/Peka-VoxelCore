import argparse
import os
import shutil
import subprocess
from pathlib import Path

from project import ROOT, build

PROFILE = ROOT / ".local" / "profiles" / "play"
USER = PROFILE / "user"
WORLD = "PekaDev"

STARTUP = """
app.config_packs({"base", "peka"})

if world.exists("PekaDev") then
    app.open_world("PekaDev")
else
    app.new_world("PekaDev", "217", "base:flat_grass")
end
"""


def main():
    parser = argparse.ArgumentParser(
        description="Постоянный мир разработки Peka"
    )

    parser.add_argument(
        "--game",
        type=Path,
        default=Path(
            os.getenv("VOXELCORE_ROOT", ROOT / ".local/game")
        ),
    )

    parser.add_argument(
        "--reset",
        action="store_true",
        help="Пересоздать мир разработки",
    )

    args = parser.parse_args()
    game = args.game.resolve()

    exe = game / (
        "VoxelCore.exe" if os.name == "nt" else "VoxelCore"
    )

    if not exe.is_file() or not (game / "res").is_dir():
        raise SystemExit(f"Не найден VoxelCore в {game}")

    # Собираем актуальную версию мода.
    mod = build()

    # Обновляем контент-пак постоянного профиля.
    content = USER / "content"
    content.mkdir(parents=True, exist_ok=True)

    target = content / "peka"

    if target.exists():
        shutil.rmtree(target)

    shutil.copytree(mod, target)

    # При необходимости удаляем только мир разработки.
    if args.reset:
        world = USER / "worlds" / WORLD

        if world.exists():
            shutil.rmtree(world)
            print(f"Мир {WORLD} удалён", flush=True)

    # Сценарий автоматического открытия мира.
    startup = PROFILE / "startup.lua"
    startup.write_text(STARTUP, encoding="utf-8")

    env = dict(os.environ)
    env.update(
        HOME=str(PROFILE),
        TMPDIR=str(PROFILE),
        TMP=str(PROFILE),
        TEMP=str(PROFILE),
    )

    cmd = [
        str(exe),
        "--res", str(game / "res"),
        "--dir", str(USER),
        "--log", str(PROFILE / "game.log"),
        "--script", str(startup),
    ]

    print(f"Профиль: {USER}", flush=True)
    print(f"Запуск мира {WORLD}", flush=True)

    result = subprocess.run(
        cmd,
        check=False,
        cwd=PROFILE,
        env=env,
    )

    raise SystemExit(result.returncode)


if __name__ == "__main__":
    main()