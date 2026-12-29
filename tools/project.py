"""Команды разработки Peka. Внешние процессы работают с отдельным профилем."""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
from contextlib import nullcontext
from pathlib import Path

from disk import check_boot
from disk import pack as pack_disk
from paths import BUILD, ROOT
from checks import DEMO
from archives import archive_files
from vectors import fixtures as vectors
from screen import FRAME_HASHES, check_frames, write_png

MOD = BUILD / "content" / "peka"
SUITES = "test,isa,float,devices,hardware,drives,peripherals,processes,graphics,raster,fixed,panels,lan,hibernate,limits,fuzz,boot"


def build(boot=None, label=None):
    import firmware

    target = MOD
    if boot is None:
        import system

        system.build(system.guest_compiler())
        system.check_book(ROOT / "system/os/apps/guide/book.txt", ROOT / "platforms/voxelcore/peka/manual.txt")
        boot = system.IMAGE
        label = "PekOS " + system.version()
    else:
        target = BUILD / "custom/content/peka"
        label = label or boot.stem
        if (
            not label.strip()
            or not label.isprintable()
            or "=" in label
            or len(label.encode()) > 48
        ):
            raise SystemExit(
                "Для --boot-label нужно имя до 48 байт без переноса строк и знака ="
            )
        if target.resolve() in boot.resolve().parents:
            raise SystemExit("Исходный диск должен лежать вне каталога сборки мода")
    if not boot.is_file() or boot.stat().st_size > 32768 * 512:
        raise SystemExit("Нужен загрузочный диск D2B1 до 16 МиБ")
    data = boot.read_bytes()
    try:
        check_boot(data, 32768)
    except ValueError as exc:
        raise SystemExit(str(exc)) from None
    firmware.build()
    if target.exists():
        shutil.rmtree(target)
    # Личные диски не входят в поставку
    shutil.copytree(
        ROOT / "platforms/voxelcore/peka",
        target,
        ignore=shutil.ignore_patterns(".*", "programs", "disks"),
    )
    for source in (ROOT / "core/vm", ROOT / "computer/machine"):
        shutil.copytree(
            source,
            target / "modules" / source.name,
            ignore=shutil.ignore_patterns(".*"),
        )
    shutil.copyfile(ROOT / "computer/VERSION", target / "modules/machine/VERSION")
    shutil.copytree(
        ROOT / "computer/fonts", target / "fonts", ignore=shutil.ignore_patterns(".*")
    )
    shutil.copytree(
        ROOT / "computer/licenses",
        target / "licenses",
        dirs_exist_ok=True,
        ignore=shutil.ignore_patterns(".*"),
    )
    programs = target / "programs"
    programs.mkdir()
    disks = target / "disks"
    disks.mkdir()
    shutil.copyfile(firmware.BIOS, programs / firmware.BIOS.name)
    shutil.copyfile(firmware.SERVICE, disks / firmware.SERVICE.name)
    (disks / "boot.img").write_bytes(data)
    for path in (target / "texts").glob("*.txt"):
        text = path.read_text(encoding="utf-8").replace("{boot}", label)
        path.write_bytes(text.encode("utf-8"))
    disk_api = target / "modules/disk_api.lua"
    text = disk_api.read_text(encoding="utf-8").replace(
        '"{boot}"', json.dumps(label, ensure_ascii=False)
    )
    disk_api.write_bytes(text.encode("utf-8"))
    # VoxelCore загружает модули из виртуальной файловой системы пакета.
    pattern = re.compile(
        r'require\("((?:machine|vm|voxelcore\.peka\.modules)\.[a-z_]+)"\)'
    )
    for script in target.rglob("*.lua"):

        def replace(m):
            name = m[1].removeprefix("voxelcore.peka.modules.").replace(".", "/")
            assert (target / "modules" / f"{name}.lua").is_file(), name
            return f'require("peka:{name}")'

        script.write_bytes(
            pattern.sub(replace, script.read_text(encoding="utf-8")).encode("utf-8")
        )
    print(f"Мод собран в {target}", flush=True)
    return target


def package(boot=None, label=None):
    pack = build(boot, label)
    suffix = "-custom" if boot else ""
    metadata = json.loads((pack / "package.json").read_text(encoding="utf-8"))
    target = ROOT / "dist" / f"Peka-{metadata['version']}{suffix}.zip"
    files = {
        path.relative_to(pack.parent).as_posix(): path
        for path in sorted(pack.rglob("*"))
        if path.is_file() and not path.name.startswith(".")
    }
    for name in ("LICENSE", "ASSETS.md"):
        files[f"{pack.name}/licenses/{name}"] = ROOT / name
    return archive_files(target, files)



def run(cmd, cwd, env, log, timeout):
    try:
        proc = subprocess.run(
            cmd,
            cwd=cwd,
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            timeout=timeout,
            check=False,
        )
    except subprocess.TimeoutExpired as exc:
        log.write_bytes(exc.stdout or b"")
        raise SystemExit(f"Превышено время запуска, журнал в {log}") from exc
    log.write_bytes(proc.stdout)
    lines = proc.stdout.decode("utf-8", errors="replace").splitlines()
    # GLFW сообщает об отсутствии оконных значков на macOS даже при штатном выходе
    errors = []
    closing = False
    for s in lines:
        if s in ("D2_SOCKET_BEGIN", "D2_SOCKET_END"):
            closing = s == "D2_SOCKET_BEGIN"
        if not s.startswith(("D2_FAIL", "[E]")):
            continue
        if sys.platform == "darwin":
            if (
                log.stem in ("display", "play")
                and "GLFW error" in s
                and s.endswith("Cocoa: Regular windows do not have icons on macOS")
            ):
                continue
        # VoxelCore 0.33.1 прерывает блокирующий recv при явном закрытии
        # тестового сокета. За пределами этих меток ошибка остаётся фатальной.
        if closing and env.get("D2_NET") and s.startswith("[E]"):
            cancelled = {
                "darwin": r"\[errno=9\]: Bad file descriptor$",
                "win32": r"\[WSA error=10004\]:",
            }.get(sys.platform)
            if cancelled and re.search(
                r"\bsockets\] (recv\(\.\.\.\)|udp connection \d+ recv) error " + cancelled, s
            ):
                continue
        errors.append(s)
    # При закрытии окна движок завершает Lua до возврата из sleep_until.
    closed = (
        env.get("D2_PLAY") == "yes"
        and "D2_INTERACTIVE" in lines
        and "D2_DONE" not in lines
        and any(line.endswith("] engine finished") for line in lines)
    )
    if proc.returncode or errors or (not closed and lines.count("D2_DONE") != 1):
        print("\n".join(errors + lines[-12:]), file=sys.stderr)
        raise SystemExit(f"Сбой тестов, журнал в {log}")
    for line in lines:
        if line.startswith(("D2_ENV", "D2_OK")):
            print(" ".join(line.split("\t")[1:]), flush=True)
    return lines


def fixtures(path, suites):
    if "bios" in suites:
        (path / "system1.img").write_bytes(pack_disk(DEMO, "hdd"))
    vectors(path, suites)



def tests(args):
    suites = set(args.suites.split(","))
    env = dict(os.environ, D2_SUITES=args.suites, D2_ROUND=str(args.seed))
    env.update(getattr(args, "settings", {}))
    env["D2_SCENE"] = getattr(args, "scene", "boot")
    resource = getattr(args, "resource", None)
    if resource:
        resource = resource.resolve()
        if not resource.is_file() or resource.stat().st_size > 64 * 1024**2:
            raise SystemExit(f"Нужен файл до 64 МиБ  {resource}")
    env["D2_RESOURCE"] = "yes" if resource else "no"
    game = args.game.resolve()
    log = BUILD / (args.action + ".log")
    graphical = args.action in ("display", "play")
    env["D2_PLAY"] = "yes" if args.action == "play" else "no"
    env["D2_DIRECT"] = "yes" if args.firmware else "no"
    scenario = getattr(args, "scenario", None)
    env["D2_MONITORS"] = "yes" if getattr(args, "monitors", False) else "no"
    env["D2_DESK"] = "yes" if getattr(args, "desk", False) else "no"
    env["D2_DESKTOP_SECTION"] = getattr(args, "section", None) or ""
    boot = getattr(args, "boot", None)
    env["D2_OS"] = "yes" if getattr(args, "system", False) or boot else "no"
    media = getattr(args, "data", None) or []
    disk_pack = getattr(args, "disk_pack", None)
    addon = getattr(args, "addon", None)
    env["D2_ADDON"] = addon.name if addon else ""
    env["D2_DEV_DISKS"] = "yes" if getattr(args, "dev_disks", False) else "no"
    env["D2_DISK_PACK"] = disk_pack.name if disk_pack else ""
    env["D2_MEDIA"] = str(len(media))
    env["D2_MEDIA_LARGE"] = "".join(
        "1" if disk.stat().st_size > 16 * 1024**2 else "0" for disk in media
    )
    env["D2_BIOS"] = "yes" if getattr(args, "bios", False) else "no"
    env["D2_BOOT_HDD"] = (
        "yes" if getattr(args, "hdd", None) and not args.floppy else "no"
    )
    env["D2_PREVIEW"] = (
        "yes"
        if graphical
        and getattr(args, "bios", False)
        and (args.floppy or args.hdd)
        and args.action == "display"
        else "no"
    )
    scripts = getattr(args, "test_dir", None)
    if scripts is None:
        scripts = BUILD / "scenarios"
        if scripts.exists():
            shutil.rmtree(scripts)
        scripts.mkdir(parents=True)
        for folder in ("core/tests", "computer/tests", "system/tests", "tests"):
            for script in (ROOT / folder).glob("*.lua"):
                if script.name != "run.lua" or folder == "tests":
                    shutil.copyfile(script, scripts / script.name)
    runner = scripts / ("display.lua" if graphical else "run.lua")
    if getattr(args, "pc", False):
        runner = scripts / "assembly.lua"
    if args.action == "test":
        exe = shutil.which(os.getenv("LUAJIT", "luajit"))
        if not exe:
            raise SystemExit("Нужен LuaJIT, путь можно указать в LUAJIT")
        if suites & {"bios", "kernel", "system", "desk", "net_apps"}:
            from firmware import build as build_firmware

            build_firmware()
        fixtures(BUILD, suites)
        firmware = args.firmware or DEMO
        env["D2_FIRMWARE"] = str(firmware.resolve())
        if resource:
            env["D2_RESOURCE_FILE"] = str(resource)
        if getattr(args, "compare_firmware", None):
            env["D2_COMPARE_FILE"] = str(args.compare_firmware.resolve())
        env.pop("D2_UPGRADE_HDD", None)
        archive = getattr(args, "upgrade_from", None)
        if archive:
            from appinfo import DESCRIPTOR, OFFSET
            from volume import CAPACITY, volume

            import system

            env["PEK_VERSION"] = system.version()
            with tempfile.TemporaryDirectory(dir=BUILD) as folder:
                disk = Path(folder) / "previous.img"
                try:
                    with zipfile.ZipFile(archive) as version:
                        previous = version.getinfo("hdd.img")
                        if (
                            not 512 <= previous.file_size <= CAPACITY["hdd"] * 512
                            or previous.file_size % 512
                        ):
                            raise SystemExit("Неверный размер HDD в ZIP")
                        disk.write_bytes(version.read(previous))
                except KeyError:
                    raise SystemExit(
                        "Для обновления нужен архив PekOS с установленной системой в hdd.img"
                    ) from None
                except zipfile.BadZipFile:
                    raise SystemExit("Не удалось прочитать HDD из ZIP") from None
                if volume(disk, action="capacity") != CAPACITY["hdd"]:
                    raise SystemExit("Нужен образ HD128 из архива PekOS")
                init = Path(folder) / "init.d2"
                volume(disk, action="get", name="sys/init.d2", output=init)
                data = init.read_bytes()
                if len(data) < OFFSET + DESCRIPTOR.size:
                    raise SystemExit("Повреждён файл sys/init.d2 в HDD из ZIP")
                title = (
                    DESCRIPTOR.unpack_from(data, OFFSET)[-1]
                    .rstrip(b"\0")
                    .decode(errors="replace")
                )
                old = re.fullmatch(r"PekOS ([0-9]+\.[0-9]+\.[0-9]+)", title)
                if not old or tuple(map(int, old[1].split("."))) >= tuple(
                    map(int, system.version().split("."))
                ):
                    raise SystemExit("Нужен HDD с предыдущей версией PekOS")
                print(f"{title} -> PekOS {system.version()}", flush=True)
                document = Path(folder) / "user.txt"
                document.write_text("До обновления", encoding="utf-8")
                config = Path(folder) / "panel.ini"
                config.write_text("pin1=C:/apps/guide\n", encoding="utf-8")
                volume(
                    disk,
                    files=[
                        ("games/user.txt", document),
                        ("home/config/panel.ini", config),
                    ],
                )
                env["D2_UPGRADE_HDD"] = str(disk)
                return run([exe, str(runner)], ROOT, env, log, args.timeout)
        return run([exe, str(runner)], ROOT, env, log, args.timeout)
    exe = game / ("VoxelCore.exe" if os.name == "nt" else "VoxelCore")
    if not exe.is_file() or not (game / "res").is_dir():
        raise SystemExit(f"Не найден VoxelCore в {game}. Укажите VOXELCORE_ROOT")
    pack = getattr(args, "pack", None)
    if not pack:
        mod = build(boot, getattr(args, "boot_label", None))
    persistent = getattr(args, "persistent_profile", False)

    if persistent:
        from profiles import PLAY_PROFILE, prepare_world

        folder = PLAY_PROFILE
        folder.mkdir(parents=True, exist_ok=True)
        profile = nullcontext(str(folder))

    elif getattr(args, "keep_profile", False):
        profiles = ROOT / ".local/profiles"
        profiles.mkdir(parents=True, exist_ok=True)
        profile = nullcontext(tempfile.mkdtemp(dir=profiles, prefix="play-"))

    else:
        profile = tempfile.TemporaryDirectory(dir=BUILD)

    with profile as tmp:
        base = Path(tmp)
        local = base / "user"

        env.pop("D2_WORLD_NAME", None)
        if persistent:
            env["D2_WORLD_NAME"] = prepare_world(base, "dev")

        if pack:
            from publish import check_zip

            check_zip(pack)
            with zipfile.ZipFile(pack) as archive:
                archive.extractall(local / "content")
        else:
            target = local / "content" / mod.name
            if target.exists():
                shutil.rmtree(target)
            shutil.copytree(mod, target)

        example = getattr(args, "usb_example", False)
        env["D2_USB_EXAMPLE"] = "yes" if example else "no"
        if example:
            target = local / "content/usb_clock"
            if target.exists():
                shutil.rmtree(target)
            shutil.copytree(ROOT / "examples/usb_clock", target)
        if disk_pack:
            target = local / "content" / disk_pack.name
            if target.exists():
                shutil.rmtree(target)
            shutil.copytree(disk_pack, target)
        if addon:
            shutil.copytree(addon, local / "content" / addon.name)
        for i, image in enumerate(media, 1):
            shutil.copyfile(
                image, local / "content" / MOD.name / f"programs/data{i}.img"
            )
        fixtures(local, suites)
        if resource:
            shutil.copyfile(resource, local / "resource0.bin")
        if getattr(args, "capture_test", False):
            runner = scripts / "audio.lua"
            conf = base / "alsoft.conf"
            conf.write_text(
                "[general]\nchannels=stereo\nsample-type=int16\nfrequency=44100\n"
                "[wave]\nfile=" + (base / "test-mix.wav").as_posix() + "\n",
                encoding="utf-8",
            )
            env.update(ALSOFT_DRIVERS="wave", ALSOFT_CONF=str(conf))
        if getattr(args, "compare_firmware", None):
            shutil.copyfile(args.compare_firmware, local / "compare.d2")
        programs = local / "content" / MOD.name / "programs"
        disks = programs.parent / "disks"
        if getattr(args, "system_image", None):
            shutil.copyfile(args.system_image, disks / "boot.img")
        if getattr(args, "monitors", False):
            # Стенд загружается с A. Таблица нужна только в его временном профиле
            from volume import volume

            from system import examples, guest_compiler

            volume(disks / "boot.img", files=examples(guest_compiler(), "video"))
        if args.firmware or (not getattr(args, "pc", False) and args.action != "play"):
            shutil.copyfile(args.firmware or DEMO, programs / "boot.d2")
        if scenario:
            shutil.copyfile(scenario, local / "scenario.lua")
            if args.hdd and not args.bios:
                shutil.copyfile(args.hdd, local / "system1.img")
        if getattr(args, "bios", False):
            if args.floppy:
                shutil.copyfile(args.floppy, disks / "service.img")
            if args.hdd:
                shutil.copyfile(args.hdd, local / "system1.img")
            elif not args.floppy and env["D2_OS"] != "yes":
                if args.action == "display":
                    (local / "system1.img").write_bytes(pack_disk(DEMO, "hdd"))
                else:
                    env["D2_OS"] = "yes"
        if "system" in suites:
            for name in ("os-boot.img", "os-test.img"):
                shutil.copyfile(BUILD / name, local / name)
        if "desk" in suites:
            for name in ("pekos-hdd.img", "os-boot.img", "desk-example.img"):
                shutil.copyfile(BUILD / name, local / name)
        if "kernel" in suites and not boot:
            shutil.copyfile(BUILD / "kernel.img", local / "kernel.img")
        if "d2fs" in suites:
            shutil.copyfile(BUILD / "d2fs.d2", local / "d2fs.d2")
        if "compiler" in suites:
            for name in ("abi", "phi", "widths", "hello"):
                shutil.copyfile(BUILD / f"{name}.d2", local / f"{name}.d2")
        if "d2cc" in suites:
            table = BUILD / "d2cc-cases.txt"
            shutil.copyfile(table, local / table.name)
            for row in table.read_text(encoding="ascii").splitlines():
                name = row.split()[0] + ".d2"
                shutil.copyfile(BUILD / name, local / name)
        cmd = [
            str(exe),
            "--headless",
            "--res",
            str(game / "res"),
            "--dir",
            str(local),
            "--log",
            str(base / "game.log"),
            "--test",
            str(runner),
        ]
        if graphical:
            cmd.remove("--headless")
        if sys.platform == "darwin" and shutil.which("sandbox-exec"):
            # Внешний движок может писать только в одноразовый профиль
            policy = (
                "(version 1)(allow default)(deny file-write*)"
                f"(allow file-write* (subpath {json.dumps(str(base), ensure_ascii=False)})"
                '(literal "/dev/null")(literal "/dev/tty"))'
            )
            cmd = ["sandbox-exec", "-p", policy, *cmd]
        env.update(HOME=tmp, TMPDIR=tmp, TMP=tmp, TEMP=tmp)
        if args.action == "play" and getattr(args, "pc", False):
            if persistent or getattr(args, "keep_profile", False):
                print(f"Профиль VoxelCore сохранится в {local}", flush=True)
            if not scenario:
                print(
                    "ПКМ по корпусу открывает инвентарь. Откройте монитор или возьмите PT 80 из слота 7 и нажмите ПКМ по корпусу. Shift + Esc возвращает в мир. F8 завершает сеанс.",
                    flush=True,
                )
                if args.bios:
                    print(
                        "Во время заставки M1 нажмите F2 для настроек BIOS или F10 для выбора диска.",
                        flush=True,
                    )
        try:
            lines = run(cmd, base, env, log, args.timeout)
        finally:
            for exported in (local / "export").glob("*"):
                if exported.suffix in (".bin", ".png", ".d2") and exported.is_file():
                    shutil.copyfile(exported, BUILD / exported.name)
        if getattr(args, "capture_test", False):
            if not (base / "test-mix.wav").exists():
                raise SystemExit(
                    "Для записи теста нужен OpenAL Soft с поддержкой вывода в WAV"
                )
            shutil.copyfile(base / "test-mix.wav", BUILD / "test-mix.wav")
        return lines


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "action", choices=["build", "package", "test", "headless", "display", "play"]
    )
    parser.add_argument(
        "--game",
        type=Path,
        default=Path(os.getenv("VOXELCORE_ROOT", ROOT / ".local/game")),
    )
    parser.add_argument("--suites", default=SUITES)
    parser.add_argument(
        "--section",
        choices=(
            "core",
            "files",
            "apps",
            "audio",
            "guide",
            "demo",
            "graphics",
            "web",
            "profile",
        ),
        help="Отдельный сценарий рабочего стола PekOS",
    )
    parser.add_argument("--firmware", type=Path)
    parser.add_argument("--pc", action="store_true", help="Мир сборки компьютеров")
    parser.add_argument(
        "--usb-example", action="store_true", help="Подключить пример USB Clock"
    )
    parser.add_argument(
        "--bios", action="store_true", help="Загрузить компьютер через BIOS"
    )
    parser.add_argument(
        "--desk", action="store_true", help="Проверить окна через монитор Peka"
    )
    parser.add_argument(
        "--system", action="store_true", help="Загрузить установщик PekOS"
    )
    parser.add_argument(
        "--system-image",
        type=Path,
        help="Системная дискета для временного профиля VoxelCore",
    )
    parser.add_argument("--pack", type=Path, help="Запустить ПК из готового ZIP Peka")
    parser.add_argument("--addon", type=Path, help="Дополнительный пак для сценария ПК")
    parser.add_argument(
        "--keep-profile",
        action="store_true",
        help="Оставить мир и файлы игрока в .local/profiles",
    )
    parser.add_argument(
        "--scenario", type=Path, help="Сценарий Lua для тестового мира ПК"
    )
    parser.add_argument(
        "--monitors", action="store_true", help="Поставить стенд с мониторами"
    )
    parser.add_argument(
        "--data",
        type=Path,
        action="append",
        default=[],
        help="Сменный диск D2FS 16 или 32 МиБ",
    )
    parser.add_argument(
        "--upgrade-from",
        type=Path,
        help="Проверить обновление HDD из предыдущего ZIP PekOS",
    )
    parser.add_argument("--floppy", type=Path, help="Образ D2B1 для дискеты")
    parser.add_argument("--hdd", type=Path, help="Образ D2B1 для заводского HDD")
    parser.add_argument(
        "--resource", type=Path, help="Доступный только для чтения ресурс 0"
    )
    parser.add_argument("--scene", choices=FRAME_HASHES, default="boot")
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--timeout", type=int, default=90)
    parser.add_argument(
        "--boot", type=Path, help="Свой образ D2B1 для заводского разъёма A"
    )
    parser.add_argument("--boot-label", help="Название диска в инвентаре")
    args = parser.parse_args(argv)
    if args.addon:
        if (
            not args.pc
            or not args.scenario
            or args.action not in ("display", "play", "headless")
        ):
            parser.error("--addon требует запуска ПК с --pc и --scenario")
        try:
            manifest = (args.addon / "package.json").read_text(encoding="utf-8")
            package_id = json.loads(manifest)["id"]
        except (OSError, ValueError, KeyError, TypeError) as error:
            parser.error(f"Ошибка чтения package.json дополнительного пака  {error}")
        if (
            package_id != args.addon.name
            or not re.fullmatch(r"[a-z][a-z0-9_-]*", package_id)
            or package_id in ("core", "base", MOD.name)
        ):
            parser.error(
                "--addon требует отдельный каталог с именем пака из package.json"
            )
    if args.pack and (
        not args.pc
        or args.action not in ("display", "play", "headless")
        or args.boot
        or args.system_image
        or args.firmware
        or not zipfile.is_zipfile(args.pack)
    ):
        parser.error(
            "Для --pack нужен ZIP мода и запуск ПК без подмены прошивки и установщика"
        )
    if args.boot_label and not args.boot:
        parser.error("--boot-label требует --boot")
    if args.boot:
        if args.action == "play":
            args.pc = args.bios = True
        elif args.action not in ("build", "package", "headless"):
            parser.error("--boot доступен для build, package, headless и play")
        if (
            args.hdd
            or args.floppy
            or args.system
            or args.system_image
            or args.firmware
            or args.scene != "boot"
        ):
            parser.error("--boot задаёт собственный загрузочный диск")
    if args.upgrade_from and (
        args.action != "test"
        or args.suites != "system"
        or not zipfile.is_zipfile(args.upgrade_from)
    ):
        parser.error("Для --upgrade-from нужен test:os и ZIP предыдущей версии PekOS")
    if args.keep_profile and args.action != "play":
        parser.error("--keep-profile используется только для play")
    if args.scenario and (
        args.action not in ("display", "play")
        or not args.pc
        or not args.scenario.is_file()
    ):
        parser.error("Для --scenario нужен display или play с --pc и файлом Lua")
    if (
        args.action == "display"
        and args.pc
        and not (args.scenario or args.system or args.desk)
    ):
        parser.error("Укажите сценарий проверки ПК через --scenario")
    if args.desk and (
        args.action != "display" or args.monitors or not (args.system or args.hdd)
    ):
        parser.error("Проверке PekOS нужна системная дискета или готовый HDD")
    if args.monitors and not args.system:
        parser.error("Стенд мониторов требует систему PekOS без проверки сохранений")
    if args.system_image and (not args.system or not args.system_image.is_file()):
        parser.error("Для --system-image нужен --system и существующий образ")
    if args.system and (not args.bios or args.floppy or args.hdd):
        parser.error("PekOS требует BIOS и свою системную дискету")
    if len(args.data) > 8 or args.data and not (args.system or args.hdd):
        parser.error("В PekOS доступно до восьми сменных носителей")
    for image in args.data:
        if (
            not image.is_file()
            or not 512 <= image.stat().st_size <= 512 * 65536
            or image.stat().st_size % 512
        ):
            parser.error(f"Неверный образ сменного диска {image}")
    if args.bios and (
        not args.pc
        or args.action not in ("play", "display")
        or args.firmware
        or args.scene != "boot"
    ):
        parser.error("BIOS требует окно ПК без прямого запуска")
    for path, limit in ((args.floppy, 2880), (args.hdd, 8193)):
        if path:
            if not args.bios:
                parser.error("Для загрузки образа нужен --bios")
            if (
                not path.is_file()
                or not 512 <= path.stat().st_size <= 512 * limit
                or path.stat().st_size % 512
            ):
                parser.error(f"Ожидается образ из 1-{limit} секторов по 512 байт")
    if not set(args.suites.split(",")) <= set(SUITES.split(",")) | {
        "compiler",
        "bench",
        "background",
        "multiplayer",
        "bios",
        "kernel",
        "d2fs",
        "system",
        "desk",
        "d2cc",
    }:
        parser.error("Неизвестный набор тестов")
    if "multiplayer" in args.suites.split(",") and args.action != "headless":
        parser.error("Для multiplayer нужен VoxelCore в режиме headless")
    if args.timeout <= 0 or not 1 <= args.seed <= 1000000:
        parser.error("Проверьте время ожидания и номер серии")
    if args.scene != "boot" and not args.firmware:
        args.firmware = BUILD / f"{args.scene}.d2"
    if args.firmware and not args.firmware.is_file():
        parser.error("Программа D2IR не найдена")
    BUILD.mkdir(exist_ok=True)
    if args.pc and args.action not in ("headless", "display", "play"):
        parser.error("Сборка ПК запускается только в VoxelCore")
    if args.action in ("display", "play") or args.pc:
        args.suites = ""
    if args.action == "play":
        args.timeout = None
    if args.action == "package":
        package(args.boot, args.boot_label)
    elif args.action == "build":
        build(args.boot, args.boot_label)
    else:
        name = "standalone" if args.action == "test" else "voxel"
        if args.scene != "boot":
            name = f"{args.scene}-{name}"
        if "boot" in args.suites.split(","):
            (BUILD / f"{name}.bin").unlink(missing_ok=True)
        picture = "bios.png" if args.bios else "case.png" if args.pc else "display.png"
        if args.system:
            picture = "os-shell.png"
            if args.monitors:
                picture = "video-wall.png"
        if args.bios and (args.floppy or args.hdd):
            picture = "boot-program.png"
        if args.desk:
            picture = "desk-display.png"
        if args.action == "display" and not args.scenario:
            (BUILD / picture).unlink(missing_ok=True)
        tests(args)
        if (
            args.action == "display"
            and not args.scenario
            and not (BUILD / picture).is_file()
        ):
            raise SystemExit("Движок не сохранил снимок экрана")
        if "boot" in args.suites.split(","):
            check_frames(name, args.scene)
        suites = args.suites.split(",")
        if "system" in suites and not args.upgrade_from:
            raw = BUILD / "pekos-install.bin"
            write_png(raw.with_suffix(".png"), raw.read_bytes(), 640, 400)
            raw.unlink()
        if "desk" in suites:
            names = (
                "desk",
                "pekos-boot",
                "desk-apps",
                "desk-terminal",
                "desk-settings",
                "desk-files",
                "desk-help",
                "desk-choose",
                "desk-paint",
                "desk-tasks",
                "desk-replace",
                "desk-calc",
                "desk-view",
                "desk-power",
                "desk-info",
                "desk-choose-app",
                "desk-properties",
                "desk-progress",
                "desk-conflict",
                "desk-desktop",
                "desk-selection",
                "desk-crash",
                "desk-stalled",
            )
            for name in [
                *(names[:2] if args.section and args.section != "core" else names),
                *(p.stem for p in BUILD.glob("pek12-*.bin")),
            ]:
                raw = BUILD / f"{name}.bin"
                data = raw.read_bytes()
                width = next(
                    w for w in (320, 640, 800, 960, 1024) if w * w * 5 // 2 == len(data)
                )
                write_png(raw.with_suffix(".png"), data, width, width * 5 // 8)
                raw.unlink()


if __name__ == "__main__":
    main()
