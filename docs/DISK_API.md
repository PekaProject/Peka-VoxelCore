# Disk API

English · [Русский](ru/DISK_API.md)

A VoxelCore pack can add a read-only floppy for the standard Peka drive. Applications from the [PekOS catalog](https://github.com/PekaProject/PekOS/blob/main/docs/APPS.md) can be installed without one.

## Adding a disk to your pack

Add `!peka@>=1.0.0` to the dependencies in `package.json`. Declare an item in `content.json` with `stack-size` 1, an icon and a localized name. Put the image in `disks/tools.img`. Register the disk at world load in `scripts/world.lua`.

```lua
local disks = require("peka:disk_api")
assert(disks.VERSION == 1)
assert(disks.register {
    item = "my_pack:tools", label = "Tools", image = "tools.img", sectors = 32768
})
```

The item name including the pack prefix can take up to 64 bytes. Peka looks only in `my_pack:disks/`. Use ASCII letters, digits, hyphens and underscores before `.img`. The image consists of whole 512-byte sectors. Set `sectors` to the capacity, from 1 to 65,536 sectors. For D2FS, match the formatted capacity including the empty tail. For `install A:`, put programs in `GAMES` as in the [image example](https://github.com/PekaProject/PekOS/blob/main/docs/OS.md#your-own-program).

[Registration](../platforms/voxelcore/peka/modules/disk_api.lua) returns `true` on success or `nil` and a reason. Repeating the same definition is allowed. A different definition for the same item is rejected.

The [drive](../platforms/voxelcore/peka/modules/storage.lua) opens the pack image read-only. Each drive has its own position. The snapshot stores the image size and checksum, so it can omit the disk contents.

`task test:disk-api` opens an isolated world with two small images. The [DEV and SRC disks](../tests/dev_disks/scripts/world.lua) use the same API in `task dev`.
