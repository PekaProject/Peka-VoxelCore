# USB

English · [Русский](ru/USB.md)

[Sharing files with Shared USB](ASSEMBLY.md#sharing-files-with-shared-usb) Each drive holds 64 MiB and up to 1,023 entries. Names can use up to 47 UTF-8 bytes. PekOS skips names starting with a dot.

On the D2, T40 and A14, port 1 is on the left and port 2 is on the right. On the [N12](ASSEMBLY.md#n12-laptop) both ports are on the left, with port 1 near the screen and port 2 near the player. Type `dev` in PekOS to see the protocol and version. [Shared USB](https://github.com/PekaProject/Peka-Computer/blob/main/docs/HARDWARE.md#shared-usb) has a separate file interface.

## PekOS programs

Insert a [Creative USB](ASSEMBLY.md#creative-usb), save this as `C:/ground.lua` and [run the file](https://github.com/PekaProject/PekOS/blob/main/docs/DEVELOPMENT.md#running-lua-without-dev) from the terminal. It prints the name and state of the block under the computer.

```lua
local dev = assert(usb.open("peka:creative"))
local x, y, z = dev:query("origin")
if not x then return print("USB error", y) end
print(dev:query("block.get", x, y - 1, z))
```

`usb.open("peka:creative")` finds the first matching device. To pick a specific one, pass the port number as a second argument. Lua calls return `nil` and a negative code on failure. Reopen the device after replacement. [USB reference for Lua and C](https://github.com/PekaProject/PekOS/blob/main/docs/SDK.md#usb)

To get the same coordinates in C, use [pek_usb.h](https://github.com/PekaProject/PekOS/blob/main/system/sdk/include/pek_usb.h).

```c
#include <stdio.h>
#include <pek_usb.h>

int main(void) {
    d2_device d;
    if (pek_usb_find("peka:creative", 0, &d)) return 1;
    char data[64] = "origin";
    int n = pek_usb_call(&d, 1, data, 6, sizeof(data) - 1);
    if (n < 0) return 1;
    data[n] = 0;
    puts(data);
    return 0;
}
```

Port 0 in `pek_usb_find` matches any socket. To read a device event, pass `D2_USB_EVENT` and zero input bytes. Use `pek_usb_next(&event)` for changes on the bus. Queues are shared across the PC. Only one process receives each event.

## VoxelCore packs

Copy [usb_clock](../examples/usb_clock) to `content` and enable it alongside Peka in your world. The clock answers `usb.open("usb_clock:time"):call(1, "")` and sends `day` at sunrise and `night` at sunset.

To make a peripheral, add `!peka@>=1.0.0` to your dependencies in `package.json`, define an item with `"stack-size": 1` and register it in `scripts/world.lua`.

```lua
local usb = require("peka:usb_api")
assert(usb.VERSION == 1)
assert(usb.register{
    item = "my_pack:loop",
    protocol = "my_pack:echo",
    version = 1,
    open = function(ctx)
        local device = {}
        function device:request(op, data, capacity)
            if op ~= 1 then return nil, -38 end
            if #data > capacity then return nil, -90 end
            return data
        end
        return device
    end
})
```

Use `pack:protocol` with lowercase letters, digits, hyphens and underscores, up to 31 bytes. Pick a version from 1 to 65535. The optional `model` field names a model from `preload.json` for the inserted device. By default, the device looks like a Shared USB drive.

Peka calls `open(ctx)` on every connection. Read the port from `ctx.port` and the computer's position from `ctx.x`, `ctx.y` and `ctx.z`. `ctx.emit(bytes)` returns `false` when the queue is full, the message exceeds 4096 bytes or the session has ended. Check `ctx.connected()` before deferred work. Release resources in `device:close()`. Peka reopens the device at BIOS handoff and when the computer wakes up.

`request` runs on the game thread. Return a byte string, possibly empty, or `nil` and an integer from -4095 to -1. For a long operation, queue the work, return a job ID and process a few steps per `on_world_tick`. See the [Creative USB driver](../platforms/voxelcore/peka/modules/creative.lua).

Writing a kernel? See [M1 port 44](https://github.com/PekaProject/Peka-Computer/blob/main/docs/ABI.md#usb).

## Creative USB

`peka:creative` version 1 requires cheats and `creative=true`. All programs on the PC gain access. Removal revokes access and clears the queue. World changes persist.

Operation 1 takes a method name and tab-separated arguments without a trailing newline, up to 1024 bytes per request and 128 per argument. One request might be `block.get\t12\t65\t18`. Replies also use tabs and encode booleans as 1 or 0. To list the methods available in your version of VoxelCore, run the following.

```lua
local d = assert(usb.open("peka:creative"))
for i = 1, assert(d:query("api.count")) do
    local name, min, max = d:query("api.method", i)
    print(name, min, max)
end
```

Coordinates are absolute. Only loaded areas are accessible. `origin` returns the computer's x, y and z. Include the pack name in block names, as in `base:wood`. Use `block.name(0)` for air.

| Method | Result |
| --- | --- |
| `block.get(x,y,z)` | Block name and state |
| `block.set(x,y,z,name[,rotation])` | 1 if changed, otherwise 0 |
| `block.fill(x,y,z,u,v,w,name[,rotation])` | Job ID for a fill between two corners, inclusive |
| `block.replace(x,y,z,u,v,w,from,to[,rotation])` | Job ID for replacing blocks matching `from` |
| `job.status(id)` | `pending`, 0 or an error code, then cells checked, total cells and changes |
| `job.cancel(id)` | 1 on cancellation. The job status becomes -125 |
| `block.raycast(x,y,z,dx,dy,dz,distance)` | Block coordinates, normal and distance, up to 128 blocks |
| `world.raycast(x,y,z,dx,dy,dz,distance)` | `block` or `entity`, ID, hit point and normal |

Rotation ranges from 0 to 5 for `pipe`, 0 to 3 for `pane` and 0 to 7 for `stairs`. Use 4 for a vertical log. You can't change Peka blocks, multi-block structures or blocks with inventories. A job stops at the first invalid cell. Earlier changes remain.

Each connection can queue 16 jobs and 65,536 cells, up to 32,768 per job. The device remembers the last 16 results. A completion event contains `job`, the ID, result code, cells checked and cells changed, separated by tabs. `block.set` returns -16 while the queue is busy. The [Lua house example](https://github.com/PekaProject/PekOS/blob/main/system/examples/dev/house.lua) waits for a job to finish.

`entities.spawn(name,x,y,z[,arg])` returns an entity ID. For `base:drop` pass an item name and for `base:falling_block` a block name. Try `d:query("entities.spawn","base:drop",x,y+2,z,"base:stone.item")`. Allow at least 20 reply bytes. Only entities created during the current connection accept `entities.set_pos(id,x,y,z)`, `entities.set_vel(id,x,y,z)` and `entities.despawn(id)`. The calls `entities.get_all_in_radius(x,y,z,r)` and `entities.get_all_in_box(x,y,z,w,h,d)` return a count and up to 31 IDs. The maximum radius is 32 and each side can be up to 64 blocks.

`world.set_day_time(t)` takes a fraction of a day from 0 to 1. `world.set_day_time_speed(rate)` accepts 0 to 1000. You can also read weather, player position and items. `inventory.size()` returns the size and selected slot. `inventory.get(slot)` returns an item name and count. Slots start at zero.

Add the prefix in the first column to the method name. For example, `d:query("block.get_size", "base:wood")` returns three numbers.

| Prefix | Arguments | Read operations |
| --- | --- | --- |
| `block.`, `item.` | Varies | `defs_count()`, `index(name)`, `name(id)`, `has_tag(name,tag)` |
| `block.` | Block name | `material`, `caption`, `get_size`, `is_extended`, `get_model`, `model_name`, `get_rotation_profile`, `get_picking_item` |
| `block.` | x, y, z | `get_states`, `get_variant`, `get_rotation`, `get_X`, `get_Y`, `get_Z`, `is_solid_at`, `is_replaceable_at`, `is_segment`, `seek_origin` |
| `item.` | Item name | `caption`, `stack_size`, `placing_block`, `uses`, `model_name`, `icon`, `emission` |
| `entities.` | None or type name | `defs_count()`, `def_index(name)` |
| `entities.` | Type ID | `def_name`, `def_solid`, `def_hitbox` |
| `entities.` | Entity ID | `exists`, `get_def`, `get_pos`, `get_vel` |
| `world.` | None | `get_total_time`, `get_day_time`, `get_day_time_speed`, `is_day`, `is_night`, `get_generator`, `get_seed` |
| `weather.` | None | `get_current`, `get_fall_intensity`, `is_transition` |
| `player.` | None | `get_pos`, `get_dir`, `get_rot`, `get_vel`, `get_spawnpoint`, `get_entity`, `get_selected_block`, `get_selected_entity`, `get_interaction_distance`, `is_flight`, `is_noclip`, `is_infinite_items`, `is_instant_destruction` |

Each world allows 256 requests, 64 cell writes and two entity spawns per tick. The driver tracks up to 64 spawned entities at once. On -11, wait until the next tick. Other errors include -2 for no result, -7 for an oversized region, -13 for denied access, -19 for an unloaded area and -28 for a full queue or entity limit.
