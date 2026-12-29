# Networking

English · [Русский](ru/NETWORK.md)

For two computers, put one Ethernet block between the cases. For computers far apart, place a router. Click the network icon beside the clock on both PCs and join the same Wi-Fi network.

## Sending a file

Run `net` on the first computer. We'll call it `pc-1`. Substitute your own computer's name.

Type `net recv letter.txt` on the first computer to wait for a file. Press Shift + Esc and open the second computer.

```bat
net peers
echo Hello > note.txt
net send pc-1 note.txt
```

Return to the first PC and run `type letter.txt`. The receiver chooses the name. The command refuses to overwrite an existing file.

To try this from source, `task net` opens a temporary world with two connected computers.

## Wi-Fi and Ethernet

Right-click the router to open its settings. To clear a password, choose **No password**, then **Apply**. Leaving the field blank keeps the previous password. Use a password just for this world. The world stores the network password, and the terminal keeps commands in its history.

```bat
net wifi
net join "Peka Lab"
net saved
net leave
net forget "Peka Lab"
```

For a protected network, put the password after the name. The next `net join` needs only the name. PekOS stores up to eight networks in `C:/sys/wifi.dat` on the boot drive. The file holds names and connection IDs issued by the adapter. At boot PekOS tries networks in order of last selection. Another disk in the same machine won't get the list.

`net saved` lists profiles. `net leave` disables automatic connection until the next `net join`. `net forget` removes a profile. Rejoin after replacing a router or changing its name or password. Wi-Fi covers the whole world even when the router's chunk is unloaded. The computers themselves must run in loaded chunks.

A custom driver can access [port 37](https://github.com/PekaProject/Peka-Computer/blob/main/docs/ABI.md#network-adapter) directly. The player grants internet access in VoxelCore. Changing disks or operating systems has no effect on that permission.

Ethernet takes priority over Wi-Fi. Blue cable carries network traffic. Graphite D-Link connects a monitor and peripherals. For three or more computers on one line, add a router. It joins wired and wireless clients.

If the connection fails, try `net peers` and `ping pc-2`. Computer names can change with the case. Check that the entire line is loaded and that the case doesn't touch two independent networks. Two routers on one cable keep local connectivity but disable internet access.

### Other commands

| Task | First computer | Second computer |
| --- | --- | --- |
| Receive a copy | `net recv copy.txt` | `net send pc-1 notes.txt` |
| Offer a file | `net serve bin/hello.d2` | `net fetch pc-1 demo.d2` |
| Let the second computer inspect the first | `net term /s pc-2` | `net term pc-1` |
| Play Quake on the LAN from `C:/apps/quake` | `quake -listen 2 +map e1m1` | `quake +connect pc-1` |

The `net term` diagnostic console supports `ver`, `net`, `mem`, `df` and `ps`. It can't start programs remotely. Type `exit` to leave. The owner can close the session with Ctrl + C.

## Internet access through VoxelCore

Internet access starts off. Right-click a router, enable Internet and apply the settings. For example, try a weather forecast in the terminal.

```text
net get https://wttr.in/London?lang=en
```

The game asks for permission. Check the computer name, protocol, address and port. Press Esc to decline. If you've stepped away, open the router with a yellow indicator.

Without a file name, `net get` requests text for the terminal. Add `> weather.txt` to save the text. For a binary file, put the name directly after the URL without `>`.

## Permissions

Permission covers all programs on this computer using this router until you leave the world. For HTTP it covers all paths and methods on that host with the same scheme and port. Allowing a host name doesn't pin an IP address. Redirects aren't followed automatically.

**Incoming TCP and UDP open a real port on every interface of the player's computer.** This requires separate permission. Behind the router, `127.0.0.1` means the player's computer. Use the LAN to communicate between virtual computers.

Open Permissions in the router settings, select an entry and choose **Revoke**. The mod closes the sockets. It discards replies from HTTP requests already sent. Reopen connections after leaving and rejoining the world.

To disable external access for the entire world, set `internet=false` in [config.lua](../platforms/voxelcore/peka/modules/config.lua) before startup. The LAN keeps working.

## C and Lua programs

The [PekOS SDK](https://github.com/PekaProject/PekOS/blob/main/docs/SDK.md#networking) lists network functions, requests and events. Try [exchanging a packet between C and Lua](https://github.com/PekaProject/PekOS/blob/main/docs/DEVELOPMENT.md#exchanging-data-between-c-and-lua). Check the [adapter flags](https://github.com/PekaProject/Peka-Computer/blob/main/docs/ABI.md#network-adapter) with `D2_NET_RESTRICTED` for third-party access and `D2_NET_NO_UPDATES` for PekOS updates.

If the world's Wi-Fi catalog is unreadable, Peka keeps it for recovery and leaves Ethernet available. Rejoin after replacing the router or creating another network with the same name.

While you're using a computer, up to two recent UDP peers can share up to a third of the available frame time. This can include a server and a second client. Switching the active computer reselects peers based on recent traffic.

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
