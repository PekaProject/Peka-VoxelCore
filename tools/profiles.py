"""Manage persistent VoxelCore development worlds."""

from pathlib import Path
import tempfile

from paths import ROOT

PLAY_PROFILE = ROOT / ".local/profiles/play"
WORLDS = {"play": "PekaDev", "dev": "PekaDevelopment"}


def backup_world(profile, mode):
    world = profile / "user/worlds" / WORLDS[mode]
    if not world.exists():
        print(f"Мир {world.name} ещё не создан")
        return
    backups = profile / "backups"
    backups.mkdir(exist_ok=True)
    dest = Path(tempfile.mkdtemp(dir=backups, prefix=world.name + "-")) / world.name
    world.rename(dest)
    print(f"Мир перенесён в {dest}", flush=True)


def prepare_world(profile, mode):
    world = profile / "user/worlds" / WORLDS[mode]
    # Exiting without saving leaves mod files behind. VoxelCore tries to open any world directory
    # even without a world description.
    if world.is_dir() and not (world / "world.json").exists():
        print(f"В {world.name} отсутствует world.json", flush=True)
        backup_world(profile, mode)
    return world.name
