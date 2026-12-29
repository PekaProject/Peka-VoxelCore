# Device API

English · [Русский](ru/DEVICE_API.md)

A VoxelCore pack can add a handheld computer. Supply the item, model, buttons and bootable hard drive image. Peka handles startup, display, sound and sleep. Other computers keep working with the pack disabled.

## Minimal example

[peka:device_api](../platforms/voxelcore/peka/modules/device_api.lua) version 1 ships with [Peka 1.0.2](https://github.com/PekaProject/Peka-VoxelCore/releases/tag/peka-v1.0.2). Add `!peka@>=1.0.2` as a dependency in `package.json`. This example uses the pack ID `player`.

1. Declare `player:unit` with `stack-size` 1 and `script-name` set to `unit`. Assign a regular in-hand item model.
2. Save your boot image as `disks/system.img`. Try a [PekOS hard drive](https://github.com/PekaProject/PekOS/blob/main/docs/OS.md) with a [custom startup menu](https://github.com/PekaProject/PekOS/blob/main/docs/DEVELOPMENT.md#your-own-menu-and-kernel).
3. Put the powered model in `models/player_live.vcm`. Add `"models": ["player_live"]` to `preload.json`.

Register the device as the world loads in `scripts/world.lua`.

```lua
local devices = require("peka:device_api")
assert(devices.VERSION == 1)
assert(devices.register {
    item = "player:unit", title = "Player",
    image = "system.img", shared = true,
    model = "player_live", width = 64, height = 40,
    screen = { x = 16, y = 4, w = 32, h = 32, pixels = 128 },
    buttons = {
        { key = "enter", x = 51, y = 17, w = 8, h = 6 },
        { key = "sleep", x = 5, y = 7, w = 7, h = 4 }
    }
})
```

In `scripts/unit.lua`, send both right-click actions to the same handler. The item stays in its selected slot.

```lua
local devices = require("peka:device_api")

function on_use(pid)
    return devices.use(pid)
end

function on_use_on_block(x, y, z, pid)
    return devices.use(pid)
end
```

## Custom firmware

Without `firmware`, the computer boots the M1 BIOS. To control the display from the first frame, put a [D2IR](https://github.com/PekaProject/D2/blob/main/docs/D2IR.md) program in `programs/boot.d2` in your pack. Add `firmware = "boot.d2"` next to `image`. Supply only the file name. At registration Peka checks the program, its zero-argument entry point and memory requirements.

Firmware can boot directly from the hard drive. Find `D2_DEV_HDD` with `d2_device_at`, read the [D2B1 record](https://github.com/PekaProject/Peka-Computer/blob/main/docs/BIOS.md#d2b1-format) with [d2_read_boot_record](https://github.com/PekaProject/Peka-Computer/blob/main/computer/sdk/include/d2_boot.h) and pass its fields to the controller using `D2_BOOT`. See `boot` in the [stock firmware](https://github.com/PekaProject/Peka-Computer/blob/main/computer/firmware/bios.c). On success, the CPU continues at the kernel entry point. On failure, firmware gets an error code and can retry.

Waking resumes the saved program. If a pack update changes the firmware bytes, Peka restarts the device with its original disk.

## Geometry and controls

The VCM origin is the center of the front face. The display is at Z = 0. X points right and Y up. Regions in the Lua table start at the top left of the case and extend right and down in the same units. This surface matches the example above.

```text
@rect from (16,-16,0) right (-32,0,0) up (0,32,0) texture "$signal" region (0,1,1,0) shading off
```

Peka replaces `$signal` with the live frame. Set `screen.pixels` to the native frame width in pixels for integer scaling when possible. Mode changes preserve the aspect ratio and mouse input area.

- `key` is a VoxelCore key name without `key:`. Clicking the button sends a guest keyboard event. Give each key a unique name within the model.
- `sleep` puts the device away and saves the session, as does Shift + Esc.
- To animate a button, use `$enter` on its moving part and put the two texture names in `texture` and `down`. For example, hide the top surface while pressed to reveal a recessed key beneath it.
- `pulse` is a short press duration in seconds for programs reading the current state via `d2_key_down`. Leave it out for programs reading the `d2_keyboard` queue.

## In-hand position

VoxelCore normally draws the held item. To raise the device from the lower right on opening and lower it again on closing, add `grip` to the registration table.

```lua
grip = { scale = .005, pitch = -50, yaw = -15, roll = -10 },
```

For the powered-off item, use the same geometry and center as the active model with static textures. On the outer VCM block set `@bone rotate (0,-90,0) scale (0.005,0.005,0.005)`. The front faces -X. The `scale` field matches the VCM scale so Peka can align both models during the transition.

Angles in degrees control pitch around X, yaw around Y and roll around Z. Position is relative to the window. The device follows the camera while walking. Once raised, the screen stays still.

## Disks and state

The default configuration includes M1, D2-100, 16 MiB of RAM, graphics, sound and a hard drive. To change it, pass seven `parts` entries in order of board, processor, memory A and B, graphics, audio and hard drive. Use `false` for an empty slot. The image must fit on the drive and consist of whole 512-byte sectors.

On first boot, Peka stores the base image under `data/peka/images` in the world. Identical images share one copy. Each item keeps its own changed disk pages and memory snapshot. Replacing the image in the pack affects new devices. Existing devices keep their base image.

Set `shared = true` to enable a dedicated [shared folder](https://github.com/PekaProject/Peka-Computer/blob/main/docs/HARDWARE.md#shared-usb). Its path appears in the item tooltip after first boot. The folder is disabled by default.
