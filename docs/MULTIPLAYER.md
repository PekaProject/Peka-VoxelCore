# Multiplayer in VoxelCore

English · [Русский](ru/MULTIPLAYER.md)

## Using a shared computer

Everyone sees the same running D2, T40 or A14. The N12 and handheld devices are single-player only.

- One player controls the PC. Press Shift + Esc to pass control to the next viewer in connection order.
- Stay within eight blocks of the device you used to connect. Keep a portable monitor in hand.
- Touching a display wall reserves input across all outputs until release. The game does not transmit microphone audio.

## Access

Anyone nearby can open a screen. Peka has no PC ownership system. The server handles block protection.

[LAN](NETWORK.md) works within the world. Internet access, the external app catalog and Creative USB are disabled. Shared USB uses a folder on the server. Keep personal files out of it and use a unique Wi-Fi password.

## Connecting

VoxelCore 0.33.1 (LuaJIT) · [Neutron Server 0.4.0](https://github.com/Xertis/Neutron-Server/tree/9901c6a1360b2a77f2bc4a38053e93fed36a09b5) · [Neutron Client 0.4.0](https://github.com/Xertis/Neutron-Client/tree/e5a721ac343ce8f54bf957edcb075724f72cf2e4)

For local testing, restrict `server.whitelist_ip` to `127.0.0.1` and disable `server.http_enabled`.

1. Extract the same Peka archive into `content` on the dedicated server and each client. Check for `content/peka/package.json`. If you [build from source](TESTS.md), copy the `build/content/peka` folder instead. Use the same world packs everywhere.
2. Install Neutron Server in `content/server` in the server profile. For the first start, copy `resources/server_config.json` from the server pack to `config/server_config.json` in the profile.
3. Set `game.content_packs` to `["base", "peka"]` and leave the main world at `overworld`. The tested configuration uses `server.chunks_loading_distance` of 6 and `server.version` of `"0.33.0"`. The [client handshake](https://github.com/Xertis/Neutron-Client/blob/e5a721ac343ce8f54bf957edcb075724f72cf2e4/modules/api/v2/shell/internal/connections.lua) sets the last version component to zero. With manually installed packs you can disable `content_loader.enabled`.
4. From the server profile directory, start VoxelCore with `--dir . --res <path-to-res> --headless --stdin-cmd --script content/server/scripts/main.lua`. Type `stop` to shut down.
5. Install Neutron Client in `content/client` in each client profile. Connect through the [Neutron shell](https://github.com/Xertis/Neutron-Server#readme). Peka joins the pack channel automatically when you enter the main world.

## Load and transport

The server runs the PCs, disks and LAN. More viewers or LAN clients do not increase a PC's time budget.

Set the two budgets in [config.lua](../platforms/voxelcore/peka/modules/config.lua) on the server.

| Setting | Default | Purpose |
| --- | --- | --- |
| `serverCpuPercent` | 50 | Share of the tick interval for open PCs, their network peers and Fast background PCs. The interval is capped at 50 ms |
| `playerKiB` | 512 | Average budget in KiB/s for video, audio and cursor per player. Control packets, world data and transport headers are separate |

A player can receive up to four video outputs. The open output comes first. The rest are selected by distance to monitors within about 16 blocks. The limits are 25 and 5 frames per second respectively. Actual rates depend on ticks, the program and bandwidth. Unchanged frames are skipped. Multiple monitors on one output share a stream per player.

[Protocol and transport adapter](HOST.md#multiplayer-protocol)
