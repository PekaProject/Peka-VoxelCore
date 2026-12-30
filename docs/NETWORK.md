# Networking

English · [Русский](ru/NETWORK.md)

Connect two PCs directly with Ethernet. Use a router for Wi-Fi or three or more PCs. To share one PC with other players, see [Multiplayer](MULTIPLAYER.md).

## Wi-Fi and Ethernet

Choose a network next to the clock. Wi-Fi covers the world, but both PCs must be in loaded chunks. Ethernet takes priority. Check the route with the [T1 tester](ASSEMBLY.md#cables-and-the-t1-tester). Two routers on one line disable internet access.

A blank password field keeps the old password. To remove it, choose "No password" and click "Apply". Use a unique password. The router stores it in the world and the terminal keeps the join command in its history.

- `net wifi` lists networks. Run `net join "Peka Lab"` followed by the password if required.
- `net saved` lists up to eight profiles on the boot drive (`C:/sys/wifi.dat`).
- `net leave` stops automatic connections until the next `net join`. Use `net forget "Peka Lab"` to delete a profile.

## Sending a file

Use `net` for your PC's name and `net peers` for the others. `net recv` won't overwrite an existing file.

| Task | First computer | Second computer |
| --- | --- | --- |
| Receive a copy | `net recv copy.txt` | `net send pc-1 notes.txt` |
| Offer a file | `net serve bin/hello.d2` | `net fetch pc-1 demo.d2` |
| Let the second computer inspect the first | `net term /s pc-2` | `net term pc-1` |

The `net term` diagnostic console supports `ver`, `net`, `mem`, `df` and `ps`. It can't start programs remotely. Type `exit` to leave. The owner can close the session with Ctrl + C.

## Internet access through VoxelCore

In single player, enable "Internet" on the router and apply the settings. Access is off by default. To check the connection, run `net get https://wttr.in/London?lang=en`.

The game asks for permission. Check the computer name, protocol, address and port. Press Esc to decline. If you've stepped away, open the router with a yellow indicator.

Without a file name, `net get` requests text for the terminal. Add `> weather.txt` to save the text. For a binary file, put the name directly after the URL without `>`.

## Permissions

Permission covers all programs on this computer using this router until you leave the world. For HTTP it covers all paths and methods on that host with the same scheme and port. Allowing a host name doesn't pin an IP address. Redirects aren't followed automatically.

**Incoming TCP and UDP open a real port on every interface of the player's computer.** This requires separate permission. Behind the router, `127.0.0.1` means the player's computer. Use the LAN to communicate between virtual computers.

Open Permissions in the router settings, select an entry and choose **Revoke**. The mod closes the sockets. It discards replies from HTTP requests already sent. Reopen connections after leaving and rejoining the world.

To disable external access for the entire world, set `internet=false` in [config.lua](../platforms/voxelcore/peka/modules/config.lua) before startup. The LAN keeps working.

## C and Lua programs

The [PekOS SDK](https://github.com/PekaProject/PekOS/blob/main/docs/SDK.md#networking) lists network functions, requests and events. Try [exchanging a packet between C and Lua](https://github.com/PekaProject/PekOS/blob/main/docs/DEVELOPMENT.md#exchanging-data-between-c-and-lua). Check the [adapter flags](https://github.com/PekaProject/Peka-Computer/blob/main/docs/ABI.md#network-adapter) with `D2_NET_RESTRICTED` for third-party access and `D2_NET_NO_UPDATES` for PekOS updates.

Bit 32 (`D2_NET_SERVING`) in a computer's own `config().flags` means this background machine is serving an active LAN peer. A game can skip drawing its own view on that step. This bit stays clear during ordinary background work, manual priority without an active peer and in `peers()`.

### Limits

| Resource | Limit |
| --- | --- |
| Sockets | 32 per PC including listeners and unaccepted clients. Up to 8 queued connections |
| Local receive queue | 64 KiB and up to 128 fragments per socket. Streams wait when full. Excess datagrams are dropped |
| Datagram | Up to 32,700 bytes on the LAN, 16 KiB for external sends |
| External descriptors | 8 per PC, 32 per world. Up to four concurrent HTTP requests |
| External sends | 128 KiB shared per PC, replenished at 512 KiB/s. Connecting and sending incur overhead |
| HTTP | 32 KiB per request, URL up to 4096 bytes, 64 headers totaling up to 8192 bytes. Response up to 1 MiB of body and 32 KiB of headers. The engine buffers the entire response before passing it to the mod |
| Permissions | 4 distinct requests per PC, 32 per world, 128 approved entries. Duplicate pending addresses on one PC are combined |

[M1 networking](https://github.com/PekaProject/Peka-Computer/blob/main/docs/ARCHITECTURE.md#networking-and-storage) · [C header](https://github.com/PekaProject/PekOS/blob/main/system/sdk/include/d2_net.h) · [Tests](TESTS.md#networking)
