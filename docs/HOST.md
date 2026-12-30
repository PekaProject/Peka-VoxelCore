# Running the M1 in VoxelCore

English · [Русский](ru/HOST.md)

The mod turns blocks and items into a [computer](https://github.com/PekaProject/Peka-Computer/blob/main/computer/README.md). [terminal.lua](../platforms/voxelcore/peka/modules/terminal.lua) starts the machine, schedules it and connects its devices to the world.

## Cases and items

[Chassis definitions](../platforms/voxelcore/peka/modules/chassis.lua) place the buttons, drive bay, USB ports and attachment points. The low user bit means the cover is off. Set `chassis.emptyState` along with rotation in `block.place` to place an empty case. [case_item.lua](../platforms/voxelcore/peka/scripts/case_item.lua) reads `peka:empty` on a dismantled case before the engine consumes the item.

Once placed, the block inventory determines the build. Eight slots hold parts and the last two hold USB devices. The eighth slot accepts a drive bay module. [bay.lua](../platforms/voxelcore/peka/modules/bay.lua) stores a floppy's name and data in `peka:inserted` on the drive. Ejecting it restores the label, volume ID and any fields added by other packs.

An HDD in slot seven is the primary drive. In slot eight [chassis.lua](../platforms/voxelcore/peka/modules/chassis.lua) reports `d2_bay32` or `d2_bay128` to the board. The item and volume ID stay the same. To move a desktop, [carry.lua](../platforms/voxelcore/peka/modules/carry.lua) stores item names and fields in `peka:case` and restores them in an empty chassis.

[mount.lua](../platforms/voxelcore/peka/modules/mount.lua) maps the camera ray to case coordinates. Picking and rendering share slot offsets. In the A14 the board faces the back and the bay sits below it.

[interior.lua](../platforms/voxelcore/peka/modules/interior.lua) handles the cover, parts and fans. A D2 or A14 releases the interior when the case closes. Behind the T40 window, parts appear within 11 blocks of the camera and disappear beyond 13. Drive and network activity lights use separate entities on demand.

The [N12](../platforms/voxelcore/peka/modules/notebook.lua) switches between `n12` and `n12_open` while keeping its inventory. The lid and pointer projection share the [hinge angle](../platforms/voxelcore/peka/modules/hinge.lua). An open laptop adds a `peka:usb_tip` hit area to each inserted drive.

Picking it up stores the serial number and parts in `peka:notebook`. [Handheld sessions](../platforms/voxelcore/peka/modules/handheld.lua) use a temporary inventory, update the item on board changes and first disk write, then release the machine after a successful save. Placing the laptop restores its inventory and consumes the item even in creative mode. Other packs can register [handheld devices](DEVICE_API.md) with their own firmware.

## Time and memory

In single player, a loaded chunk keeps the computer running. The board stores `peka:background`. The [scheduler](https://github.com/PekaProject/Peka-Computer/blob/main/computer/machine/pool.lua) checks time between slices so a disk operation can finish past the deadline.

| Queue | Shared budget |
| --- | --- |
| Normal background | 1 ms and 262,144 work units per world tick |
| Open PC, network peers and fast background PCs | 9 ms per HUD frame |
| HUD idle for at least 100 ms | Up to 9 ms per world tick including normal background work |

After serving network peers, the open PC gets a double share, at least a third of the remaining time. Waiting or presenting a frame leaves time for another PC. If the budget runs out, the next pass starts with the first PC missed.

[config.lua](../platforms/voxelcore/peka/modules/config.lua) sets `worldRamMiB` to 96 by default. This counts guest RAM across all PCs. Host stacks, translated code and devices use additional memory. Mods in the same Lua state share the LuaJIT cache set by Peka (8,000 traces and 8 MiB of machine code). A [dedicated server](MULTIPLAYER.md) has its own tick budget.

## Cables

A cell contains `peka:d_link`, `peka:net_cable` or the hidden `peka:cable_pair` block for both. [D-Link](../platforms/voxelcore/peka/modules/panels.lua) and [Ethernet](../platforms/voxelcore/peka/modules/wires.lua) read that block independently. Block rotation sets the mounting face. Straight runs, including parallel pairs, use the chunk mesh. At sockets and crossings [cable_path.lua](../platforms/voxelcore/peka/modules/cable_path.lua) calculates the segments used for rendering, highlighting and aiming.

The [T1 tester](ASSEMBLY.md#cables-and-the-t1-tester) stores the source position on the peripheral. The `src_y` field holds the computer's height plus one. Zero means automatic selection. If the line breaks, a manually assigned screen waits for its original source.

## Displays

[panels.lua](../platforms/voxelcore/peka/modules/panels.lua) resolves signal sources. The A14 and open N12 use output 1 internally and can drive external screens. Conflicting sources on the cable leave the internal display running.

[monitors.lua](../platforms/voxelcore/peka/modules/monitors.lua) rebuilds rectangles when neighboring blocks change. All copies of an output and the open monitor window share one Canvas. Uploads stop when nobody is nearby. The latest frame appears when a player returns.

Rendering, pointer projection and touch share the same picture bounds. [surface.lua](../platforms/voxelcore/peka/modules/surface.lua) sends the contact point on a tile. The server checks line of sight and access to both the tile and the PC, then computes guest pixels. DM 140 and LM 200 blocks store their own brightness, volume and power state. The client keeps up to 48 confirmed keyboard views in `world:client/peka-views.json`.

## Audio

The DM 140 and LM 200 have speakers. With external panels connected, the nearest enabled one plays audio. Turning them all off silences the output. Volume is full within two blocks and fades to zero at twelve. VOL adjusts local playback while preserving the program's settings. With no audible output, short effects stop and music pauses. A pause requested by the guest survives reconnection.

[Case sounds](../platforms/voxelcore/peka/modules/mechanics.lua) work without a sound card. Every 150 ms the mod selects the nearest four running cases within twelve blocks and scales the gain by `1/√n`. Only the fan loops. The longest disk seek since the last poll determines the clip. Floppy clicks are at least 650 ms apart. [Recording credits](MECHANICS.md)

## Saving a world

- [Storage](../platforms/voxelcore/peka/modules/storage.lua) assigns `peka:medium` on the first write. Copies of an item with that ID share a disk within the same world. Only one can mount it at a time. `world:data/peka/volumes` holds up to 65,536 files by default, including [D2S1](https://github.com/PekaProject/Peka-Computer/blob/main/docs/HARDWARE.md#d2s1-storage) indices and page copies. Each write is flushed and read back for verification.
- [Disk packs](DISK_API.md) register read-only images. Each drive has its own read position. `d2_service` uses `disks/service.img` and `d2_boot` uses `disks/boot.img`. The latter normally contains the installer. You can [supply a different boot disk](TESTS.md#custom-boot-disk).
- [D2H6 snapshots](https://github.com/PekaProject/Peka-Computer/blob/main/docs/ARCHITECTURE.md#d2h6-snapshots) use the block coordinates and inventory ID on a desktop or a permanent serial number on the N12. [Saving](../platforms/voxelcore/peka/modules/sleep.lua) allows 128 MiB per snapshot and 512 MiB per world. [Publication](../platforms/voxelcore/peka/modules/publication.lua) alternates two files and keeps the previous copy until verification succeeds. Restoring memory leaves the disk as it is.
- [Shared USB](../platforms/voxelcore/peka/modules/shared_store.lua) commits files in 64 KiB chunks. Wait for writes to finish before opening files on the host. A snapshot omits the shared folder and reconnects USB on resume. The old request returns -116. The journal and originals in `world:data/peka/recovery/USB-NNNN` allow rollback at the next connection. If the host file changed, the original gets a separate name.

## Multiplayer protocol

The [Peka protocol](../platforms/voxelcore/peka/modules/multiplayer/wire.lua) needs reliable ordered delivery. A full frame or the changes since the previous frame arrive in chunks up to 24 KiB. Until acknowledgment, the server queues up to 48 KiB per output and at most three frames. The client presents complete frames only and requests a full frame if it loses the base. Audio arrives as stereo PCM blocks.

To use another transport, implement the [adapter interface](../platforms/voxelcore/peka/modules/multiplayer/neutron.lua) and select it at world startup. Provide `side`, `listen(endpoint)`, `close()` and binary strings through `send(data)` on clients or `send(peer, data)` on the server. The server maps a connection to a player in the current world via `player(peer)`. Add `allowed(pid, x, y, z)` to restrict interactions. Pass incoming messages to `receive`, call `disconnect(peer)` on exit and `step()` once per server tick. The [protocol test](TESTS.md#networking) works without Neutron.
