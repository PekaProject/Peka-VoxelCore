"""Prepare development floppies in a dedicated VoxelCore world."""

import argparse
from pathlib import Path
import os
import shutil
import tempfile

import development
from project import ROOT, BUILD, tests
import system


def voxelcore(game, play, images):
    dev = images is not None
    # Existing PekaDevelopment inventories store the pack name.
    BUILD.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=BUILD) as folder:
        pack = Path(folder) / "peka_media"
        shutil.copytree(ROOT / "tests/dev_disks", pack)
        dest = pack / "disks"
        dest.mkdir()
        if not dev:
            (dest / "tools.img").write_bytes(b"A" * 16384 + b"B" * 512)
            (dest / "source.img").write_bytes(b"Q" * 512)
        else:
            for image in images:
                shutil.copyfile(image, dest / image.name)
        tests(
            argparse.Namespace(
                game=game,
                action="play" if play else "headless",
                disk_pack=pack,
                dev_disks=dev,
                system_image=system.IMAGE if dev else None,
                suites="",
                seed=1,
                timeout=None if play else 90,
                firmware=None,
                pc=True,
                bios=dev,
                system=dev,
                floppy=None,
                hdd=None,
                persistent_profile=play,
            )
        )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("play", "test", "disk-api"))
    parser.add_argument("--game", type=Path, default=Path(os.getenv("VOXELCORE_ROOT", ROOT / ".local/game")))
    args = parser.parse_args()
    images = None if args.action == "disk-api" else development.disks(*development.build())
    voxelcore(args.game, args.action == "play", images)
