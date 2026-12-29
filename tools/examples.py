"""Compare D2 frames with a C reference."""

import argparse
import os
import subprocess
import sys

from paths import BUILD, ROOT
from screen import check_frames, write_png
from toolchain import CLANG, compiler


def compile_example(name, *sources):
    dest = BUILD / f"{name}.d2"
    subprocess.run(
        compiler(
            *sources,
            "-o",
            dest,
            "--listing",
            BUILD / f"{name}.txt",
            "--ir",
            BUILD / f"{name}.ll",
        ),
        check=True,
    )
    return dest


def verify(scene="boot", standalone=False):
    if scene == "boot":
        sources = [ROOT / "computer/examples/boot.c", ROOT / "computer/examples/title.c"]
        firmware = compile_example("candidate", *sources)
        compile_example("hello", ROOT / "computer/examples/hello.c")
        for name in ("abi", "phi", "widths"):
            compile_example(name, ROOT / f"system/tests/cases/{name}.c")
        suites = "compiler,boot"
    else:
        sources = [
            ROOT / f"computer/examples/island/{name}.c" for name in ("main", "draw", "sky")
        ]
        firmware = compile_example("island", *sources)
        suites = "boot"
    prefix = "" if scene == "boot" else f"{scene}-"
    native = BUILD / (prefix + ("native.exe" if os.name == "nt" else "native"))
    subprocess.run(
        [
            CLANG,
            "-std=c11",
            "-O2",
            "-Wall",
            "-Wextra",
            "-DD2_NATIVE",
            "-I",
            ROOT / "core/sdk",
            "-I",
            ROOT / "computer/sdk",
            *sources,
            ROOT / "system/tests/native.c",
            "-o",
            native,
        ],
        check=True,
    )
    result = subprocess.run(
        [native], check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=10
    )
    if result.stderr.replace(b"\r\n", b"\n") != b"D2\n":
        raise SystemExit("Ошибка последовательного порта в проверочной сборке")
    (BUILD / f"{prefix}native.bin").write_bytes(result.stdout)
    check_frames(prefix + "native", scene)
    runner = [sys.executable, "-B", ROOT / "tools/project.py"]
    for engine, filename in (("test", "standalone.bin"), ("headless", "voxel.bin")):
        if standalone and engine == "headless":
            continue
        subprocess.run(
            [
                *runner,
                engine,
                "--suites",
                suites,
                "--scene",
                scene,
                "--firmware",
                firmware,
            ],
            check=True,
        )
        if (BUILD / (prefix + filename)).read_bytes() != result.stdout:
            raise SystemExit(f"Кадры {filename} не совпадают с нативным C")
    if prefix:
        write_png(
            BUILD / f"{scene}.png",
            (BUILD / f"{prefix}standalone.bin").read_bytes()[:256000],
        )
    print(
        "Проверены нативная сборка и LuaJIT"
        + ("" if standalone else ", включая VoxelCore")
    )
    return firmware


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("scene", choices=["boot", "island"])
    parser.add_argument("--standalone", action="store_true")
    args = parser.parse_args()
    verify(args.scene, args.standalone)
