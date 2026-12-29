# Building and testing the mod

English · [Русский](ru/TESTS.md)

Install Git, Python 3.10+, [Task](https://taskfile.dev/) and [d2cc](https://github.com/PekaProject/D2/blob/main/docs/D2CC.md). Run `task package` in the repository root. It fetches the revisions in [peka.lock](../peka.lock) and writes a ZIP to `dist`. Use `task build` for an unpacked copy in `build/content/peka`.

To run the game, set `VOXELCORE_ROOT` to the directory containing the executable and `res`. Use `task play` for a separate, persistent world. [How the mod hosts the M1](HOST.md)

## Programs and disks

- `task dev` opens the development world. Insert the blue **DEV** floppy, run `A:/setup`, press Y and eject the floppy. The brown **SRC** disk holds the sources for the operating system and tools.
- `task os -- --data build/data.img` puts a [program disk](https://github.com/PekaProject/PekOS/blob/main/docs/OS.md#your-own-program) in your inventory. Boot PekOS, swap floppies and run `A:/games/hello`.
- `task desk -- --data build/counter.img` opens the desktop. Insert the [counter disk](https://github.com/PekaProject/PekOS/blob/main/docs/DESK.md#your-own-window) and open `A:/APPS/COUNTER.D2`.

In the last two commands, replace the path after `--data` with the path to the image you built in PekOS.

### Custom boot disk

[Build a disk image](https://github.com/PekaProject/Peka-Computer/blob/main/docs/BIOS.md#building-a-disk) in Peka Computer. Pass its path to `task bios -- --floppy dist/island.img` or `task bios -- --hdd dist/hello.img`. You can use both options together. The floppy is read-only and the hard drive uses a copy.

To ship your own kernel, copy the [sample disk](https://github.com/PekaProject/Peka-Computer/blob/main/docs/KERNEL.md) to `build/kernel.img` in this repository and run

```sh
task demo -- --boot build/kernel.img
task package -- --boot build/kernel.img --boot-label "Kernel SDK"
```

`--boot` takes a D2B1 image up to 16 MiB. It replaces the installer in a prebuilt PC. The output goes to `build/custom/content/peka` and `dist/Peka-<version>-custom.zip`. Use one build per world. If the hard drive already has an OS, select FDD in the M1 boot menu.

## Tests

Choose a test for the change. The scripts use a temporary game profile.

| Change | Command |
| --- | --- |
| Assembly, power, USB and world persistence | `task test:hardware` |
| Devices and D2 execution inside the game | `task test -- --suites devices,boot` |
| Loading disks from another pack | `task test:disk-api` |
| Audio and mixer | `task test:audio`, add `-- --display` with OpenAL Soft |
| Display walls, wiring and LAN | `task test -- --suites panels,wires,lan` |
| Package signatures, free space and reboot | `task test:update` |
| Catalogs and local installation | `task test:update -- --apps` |
| Comparing frames in native C, LuaJIT and the game | `task compare`, `task island` |
| Running several computers | `task bench:hardware` |

## Networking

Run `task net` to open a world with two computers and a router. Use `task test:net` for Wi-Fi, Ethernet, TCP, UDP and HTTP on a [local network](NETWORK.md). For requests from the kernel through to a PekOS web application, run `task test -- --suites kernel,desk --section web`.

`task test:multiplayer` checks screen, sound and input between players. It only needs the VoxelCore client. [Setting up a Neutron server](MULTIPLAYER.md)

## Release check

Place [PekOS.zip](https://pekaproject.github.io/PekOS/pekos/PekOS.zip) in the repository root. To install Dev from the live channel and run a C program in the guest, use

```sh
task package
task test:update -- --live PekOS.zip --pack dist/Peka-1.0.2.zip --apps
```

To test an upgrade, use an earlier system archive with the same channel URL. The script works on a copy of `hdd.img` from the ZIP.

[Devices](DEVICE_API.md) · [Floppies](DISK_API.md) · [USB](USB.md)
