# Multiplayer in VoxelCore

English · [Русский](ru/MULTIPLAYER.md)

Everyone sees the same running computer. You can use the keyboard, watch over another player's shoulder or hand control to them. Computers follow the usual [background and sleep rules](ASSEMBLY.md#power-and-background-programs).

## Connecting

Multiplayer is available in a source build. Single player needs no extra packs. The combination tested on macOS is VoxelCore 0.33.1 with LuaJIT, [Neutron Server 0.4.0](https://github.com/Xertis/Neutron-Server/tree/9901c6a1360b2a77f2bc4a38053e93fed36a09b5) and [Neutron Client 0.4.0](https://github.com/Xertis/Neutron-Client/tree/e5a721ac343ce8f54bf957edcb075724f72cf2e4). The links point to the exact revisions.

1. [Build the mod](TESTS.md) with `task build`. Copy `build/content/peka` into `content/peka` on the dedicated server and each client. Use the same build and world packs everywhere.
2. Install Neutron Server in `content/server` in the server profile. For the first start, copy `resources/server_config.json` from the server pack to `config/server_config.json` in the profile.
3. Set `game.content_packs` to `["base", "peka"]` and leave the main world at `overworld`. The tested configuration uses `server.chunks_loading_distance` of 6 and `server.version` of `"0.33.0"`. The [client handshake](https://github.com/Xertis/Neutron-Client/blob/e5a721ac343ce8f54bf957edcb075724f72cf2e4/modules/api/v2/shell/internal/connections.lua) sets the last version component to zero. With manually installed packs you can disable `content_loader.enabled`.
4. From the server profile directory, start VoxelCore with `--dir . --res <path-to-res> --headless --stdin-cmd --script content/server/scripts/main.lua`. Type `stop` to shut down.
5. Install Neutron Client in `content/client` in each client profile. Connect through the [Neutron shell](https://github.com/Xertis/Neutron-Server#readme). Peka joins the pack channel automatically when you enter the main world.

To try control handoff, place an assembled D2 next to a desktop monitor. Open the screen as the first player, then as the second. Hover over the information icon to check whether you're controlling or watching. The first player can type and the second sees the result. Press Shift + Esc as the first player. Control passes to the second without rebooting.

## Using a shared computer

D2 and T40 desktops and the A14 all-in-one use the same protocol. The N12 laptop and handheld devices currently work only in single player. Clients and server need the same mod build.

- Right-click a device as in [single player](ASSEMBLY.md). Ctrl + right-click a case to open assembly. Select a part in your inventory, then a socket. Shift + click finds a suitable socket. Right-click a socket to remove the part. The server moves items.
- One operator controls all outputs of a case. While a screen is open, other players can't change parts or power through the PC interface. Viewers gain control in connection order. Closing the window, leaving or losing access releases held keys.
- Stay within eight blocks of the device used to open the session. The server checks that the display or keyboard is connected to the case. Keep a portable monitor in hand.
- Nearby monitors show the picture even without an open window. Outside the window, you hear the nearest active speaker pair within 12 blocks. Inside the window, you hear the selected computer. Player microphone input isn't transmitted.

## Access

This mode assumes a trusted server and a shared world. Anyone close to a computer can open its screen. The game server manages access to the world, visibility and block protection. Peka doesn't assign individual owners. For a local check, restrict `server.whitelist_ip` to `127.0.0.1` and turn off `server.http_enabled`.

[M1 Ethernet and Wi-Fi](NETWORK.md) connect virtual computers within the world. Multiplayer disables guest internet access, external catalog installation and Creative USB world control. Shared USB uses a folder in the server world. Keep personal data out of it. The router tells clients whether a password is set and receives new passwords through the game transport. Use a separate Wi-Fi password.

## Load and transport

The [world script](../platforms/voxelcore/peka/scripts/world.lua) chooses a transport at startup. The [server](../platforms/voxelcore/peka/modules/multiplayer/server.lua) manages sessions and subscriptions, [world rules](../platforms/voxelcore/peka/modules/multiplayer/world.lua) check block actions and the [client](../platforms/voxelcore/peka/modules/multiplayer/client.lua) handles the HUD. The server owns the computers, disks and LAN. A computer with a viewer skips the ordinary background queue. Extra viewers or LAN peers don't increase its quota.

Set the two budgets in [config.lua](../platforms/voxelcore/peka/modules/config.lua) on the server.

| Setting | Default | Purpose |
| --- | --- | --- |
| `serverCpuPercent` | 50 | Share of the tick interval for open PCs, their network peers and Fast background PCs. The interval is capped at 50 ms |
| `playerKiB` | 512 | Average budget in KiB/s for video, audio and cursor per player. Control packets, world data and transport headers are separate |

A player can receive up to four video outputs. The open output comes first. The rest are selected by distance to monitors within about 16 blocks. The limits are 25 and 5 frames per second respectively. Actual rates depend on ticks, the program and bandwidth. Unchanged frames are skipped. Multiple monitors on one output share a stream per player.

The [Peka protocol](../platforms/voxelcore/peka/modules/multiplayer/wire.lua) needs reliable ordered delivery. A full frame or the changes since the previous frame arrive in chunks up to 24 KiB. Until acknowledgment, the server queues up to 48 KiB per output and at most three frames. The client presents complete frames only and requests a full frame if it loses the base. Audio arrives as stereo PCM blocks.

To use another transport, implement the [adapter interface](../platforms/voxelcore/peka/modules/multiplayer/neutron.lua) and select it at world startup. Provide `side`, `listen(endpoint)`, `close()` and binary strings through `send(data)` on clients or `send(peer, data)` on the server. The server maps a connection to a player in the current world via `player(peer)`. Add `allowed(pid, x, y, z)` to restrict interactions. Pass incoming messages to `receive`, call `disconnect(peer)` on exit and `step()` once per server tick. The [protocol test](TESTS.md#networking) works without Neutron.
