# Assembling a PC

English · [Русский](ru/ASSEMBLY.md)

The catalog has one item per model. The D2 and T40 towers use the same parts as the A14 all-in-one. Choose how to start when placing the computer.

- **Right-click** to place an assembled PC with a PekOS floppy in the drive.
- **Shift + right-click** for an empty case with the cover off.

The [N12 laptop](#n12-laptop) has a fixed configuration.

The A14 includes a display and speakers. Place it and right-click the screen with an empty hand to open the monitor view. To work in the world, put a keyboard in front of it. Ctrl + right-click anywhere on the A14 to open the case.

For a D2 or T40, put the case next to the monitor and the keyboard directly in front of the screen. Seen from above, the layout looks like this.

```text
[ monitor  ][ case ]
[ keyboard ]

   player
```

If the case is farther away, connect it to the monitor with a D-Link cable. For a PT 80, hold the monitor and right-click the case. No cable is needed.

## Installing PekOS

An assembled PC comes with the floppy already inserted. Right-click the power button and then the screen. At the M1 logo, F2 opens the BIOS and F10 selects the boot disk. For an empty hard drive, choose **Install** and press Y. **Installation erases the selected drive.**

When copying finishes, eject the floppy.

- On a D2, T40 or A14, press PC below the screen. Right-click the drive bay slot once.
- On an N12, press Shift + Esc to leave the view. Place the laptop, open the lid and right-click the floppy icon or the drive on the right edge with an empty hand.

Return to the installer and press **Restart**. If the installer opens again, check the floppy drive.

## Updating PekOS

Save your documents, shut down from the PekOS menu and back up the world. Replacing the mod leaves the version on the hard drive intact. To switch from an old channel, insert a fresh PekOS floppy, run `update A:` and restart without the floppy.

With the game closed, you can replace `content/peka/disks/boot.img` with `install.img` from [PekOS.zip](https://pekaproject.github.io/PekOS/pekos/PekOS.zip). Keep the name `boot.img`. See [updating and restoring from a floppy](https://github.com/PekaProject/PekOS/blob/main/docs/OS.md#updating-from-a-floppy).

### Catalog and online updates

Place a [router](NETWORK.md), right-click it, enable internet access and apply the settings. Join Wi-Fi from the network icon beside the clock. On the first request, allow HTTPS to `pekaproject.github.io`.

- Open **PekOS > About > Updates** to check for and install a new version. Restart the virtual computer afterwards.
- In **Applications**, open **Catalog** and choose **Refresh**. For programming tools, install [Peka Dev](https://github.com/PekaProject/PekOS/blob/main/docs/DEVELOPMENT.md).

## N12 laptop

The N12 has a display, keyboard, speakers, M1, D2-100, 16 MiB of RAM, D2 Graphics, D2 Sound FM, a 128 MiB hard drive and a floppy drive. You can swap the floppy and two USB devices. New laptops come with the [PekOS](https://github.com/PekaProject/PekOS/blob/main/docs/OS.md) installation floppy.

| Action | Control |
| --- | --- |
| Place | Hold the N12 and right-click the top of a block |
| Open | Right-click the closed laptop. A sleeping session resumes |
| Use in place | Right-click the screen for a window, or the keyboard with an empty hand for an in-world view |
| Close the lid | Ctrl + right-click the open laptop, right-click the bezel with an empty hand or press the down arrow by FPS. The laptop stays in place |
| Pick up | Ctrl + right-click the closed laptop with an inventory slot free |
| Use in hand | Select the N12 and right-click in the air. Shift + Esc folds it up |

To change media, place the laptop and open it. The two USB ports are on the left and the floppy drive is on the right. Right-click the port or its mark next to the keyboard. Hold the item to insert it or use an empty hand to eject it. Reset and Power are above the keyboard on the right. Power, hard drive, network and floppy indicators face forward.

Closing the lid suspends execution. Pick up the laptop with its media inserted, leave the world and resume with the same windows open when you return. The world holds the disks and session snapshot. If saving fails, save your documents and retry before leaving.

## Installing parts

Ctrl + right-click to open the case. Drag a part from your inventory to the highlighted slot or Shift + left-click it. Right-click to remove a part.

An M1 board, a CPU and one memory module are enough to enter the [BIOS](https://github.com/PekaProject/Peka-Computer/blob/main/docs/BIOS.md). The board has onboard graphics. To install [PekOS](https://github.com/PekaProject/PekOS/blob/main/docs/OS.md), add a hard drive and put a D2 FDD+ in the drive bay.

| Part | Assembled PC | Alternatives |
| --- | --- | --- |
| CPU | D2-100 | D2-50 gets half as many instructions per frame, D2-200 twice as many |
| Memory | 16 MiB | Two slots for 8, 16 or 32 MiB modules |
| Video | D2 Graphics with two outputs and [3D](https://github.com/PekaProject/Peka-Computer/blob/main/docs/RASTER.md) | Onboard M1 graphics with one output |
| Audio | D2 Sound FM | D2 PCM without FM synthesis |
| Hard drive | 128 MiB | 32 MiB |
| Drive bay | D2 FDD+ with PekOS installation floppy | Can stay empty |

In the case inventory, drag a floppy onto the drive or Shift + left-click it in your inventory. An icon in the corner shows the inserted disk. Hover over the bay for its name. Right-click the bay to return the disk to your inventory. Right-click an empty drive to remove the drive itself.

You can swap disks while the machine runs. Hold a floppy and right-click the case. The drive ejects the previous disk into your inventory and takes the new one. An inserted disk shows a colored edge and a raised button on the right below the slot. Right-click the drive with an empty hand to eject it.

To fill a free socket in a powered-off PC, hold the part and right-click the case.

Save your work before taking the computer apart. Removing parts while it runs has different effects.

| Part | What happens |
| --- | --- |
| CPU | The program stops and the picture disappears. The case fan keeps running |
| RAM | The last frame freezes even if you pull just one of two active modules |
| D2 Graphics | Both outputs lose their signal. The next boot without the card uses onboard M1 graphics |
| Sound card | Playback and recording stop. Fit a new card and restart playback |
| Hard drive or floppy drive | Programs in RAM keep running. Access to the removed device fails. Eject the floppy before removing its drive |

After replacing the CPU, RAM or graphics card, reassemble the computer and hold Reset. Extra RAM in an empty slot becomes available on the next boot.

Remove the processor, memory and cards before taking out the M1. The board controls power and networking. BIOS settings travel with it.

**Collect the disks and parts before breaking the block.** By default they disappear with the case. To move an [N12](#n12-laptop), Ctrl + right-click the closed laptop.

Enable `dropOnBreak` in [config.lua](../platforms/voxelcore/peka/modules/config.lua) and re-enter the world to make a broken desktop drop its parts and empty case. The case stays empty even if placed without Shift. An N12 drops intact and powered off.

## Case controls

In the case inventory, Power On and Resume leave the inventory open. Choose **Screen** to switch to the connected monitor.

Right-click with an empty hand. Power is on the right below the drive on a D2 or A14, above it on a T40. A short press turns the computer on or requests shutdown. Hold Power for one second to cut power. Unsaved changes will be lost.

Reset sits to the left of Power. Hold until the computer restarts. Look away to cancel. Click the left side of a desktop to remove its cover. To place another assembled computer nearby, right-click the table. Hold Shift to place an empty case.

## Keyboard, mouse and speakers

Right-click the screen of an A14, N12, DM 140 or LM 200 to open the [monitor view](#monitor-bezel). All have speakers. A separate stereo panel takes over audio when connected. Right-click the panel to toggle sound.

To work in the world, right-click the keyboard. Aim with the mouse, use the wheel to zoom and confirm with a left click or Enter. The camera aims at a monitor automatically when the keyboard is exactly one block in front of it. Ctrl + right-click a separate keyboard for the monitor view.

- Right Ctrl (Right Option on a Mac) releases the mouse. At the keyboard, press again to adjust the view.
- Shift + Esc returns control to the player.
- Ctrl + right-click an external monitor to change video outputs. A14 and N12 displays always use the first output. [Video walls](#video-walls) display the picture. Use a keyboard for input.

### Monitor bezel

The PC button opens the [case](#case-controls). On the N12, a down arrow closes the lid and saves the session instead. The power button turns the computer on or requests shutdown.

Hover over SIZE, BRI or VOL and scroll to adjust the displayed size, brightness or volume. Middle-click to reset a control.

The square under the controls expands the screen. Right-click it to toggle between fit and integer scaling. To fit more windows, increase the [PekOS resolution](https://github.com/PekaProject/PekOS/blob/main/docs/DESK.md#display-and-mouse).

### Video walls

Place several `peka:monitor` panels in a rectangle, all facing the same way. Connect D-Link to any panel. No cable is needed if the case touches a panel. A hole or protruding panel breaks the rectangle.

Onboard M1 video sends the same picture to all screens. D2 Graphics has a second output. Ctrl + right-click a panel to switch the whole wall. If it goes black, return to the first output. The BIOS and PekOS desktop only use that one.

If you split the wall, each part needs its own cable. Each block stores the output number. See [how the mod draws a wall](HOST.md#displays).

## Power and background programs

When you step away, programs keep running by default. In the case inventory, the Background button cycles through three modes. In Normal, background computers share time. Fast gives more time to an installation, game or build in the background. Fast PCs share time with the open computer, which still has priority. Pause waits for you to come back.

On chunk unload the mod [saves the session](https://github.com/PekaProject/Peka-Computer/blob/main/docs/ARCHITECTURE.md#d2h6-snapshots). If you walked out of range, the computer resumes when you return. After re-entering the world, open the monitor or press Resume in the case. No time passes on the computer while the world is closed.

Save your documents and shut down from the PekOS menu before replacing the mod. If the snapshot format changed, the next boot starts at the BIOS. Files written to the hard drive remain intact.

If disassembly froze the computer or you removed the boot disk, the session won't be saved at unload. The next boot starts at the BIOS.

## Sharing files with Shared USB

The D2 and T40 have two ports above the drive. The A14 ports are to its left. The [N12](#n12-laptop) has both on the left edge. Hold the drive marked with two arrows and right-click the socket. Click the nearby front panel to let the computer choose a free port. To remove the drive, right-click its end with an empty hand.

One Shared USB in either port gets `S:/`. With two drives, port 1 gets `S:/` and port 2 gets `T:/`. Remove the first and the other becomes `S:/`. The number on the drive stays the same when moved to another computer in this world.

In PekOS, open Computer and select the drive. The bottom of the window shows its path relative to the world folder. For USB-0001, that could be `worlds/<world>/data/peka/shared/USB-0001/` in the VoxelCore data directory.

Put a file from the host there. In PekOS, open the USB drive, press F5 and copy the file to `C:/`. For the reverse direction, copy it from `C:/` to the USB drive. You can open the same folder in VS Code. Save `hi.lua` as UTF-8 and [run it in PekOS](https://github.com/PekaProject/PekOS/blob/main/docs/DEVELOPMENT.md#running-lua-without-dev) with `S:/hi.lua`.

[Viewer and Paint](https://github.com/PekaProject/PekOS/blob/main/docs/DESK.md#included-applications) read uncompressed BMPs and non-interlaced PNGs. Double-click to open an image. Ctrl + E opens it in Paint. For a PNG, the editor offers to save a BMP copy.

Save documents and wait for copies to finish before unplugging. Programs can change files and delete them from the shared folder without using the Trash. Keep originals elsewhere. Use regular files and directories without symbolic links.

If another editor changed a file, save your version under a new name. After a failed write, reconnect the drive. If the host changed the file while disconnected, look for the old copy at the drive root under a name such as `restored-1.txt`.

A drive holds 64 MiB. PekOS opens up to 1023 entries including directories. Names can use up to 47 UTF-8 bytes. PekOS skips file and directory names starting with a dot.

## Creative USB

Hold the turquoise drive with a cube and right-click a socket. This permits **every program on this computer to change the world**. Cheats must be enabled. Type `dev` in the PekOS terminal and look for `peka:creative`. The device uses no drive letter. A Shared USB in the other port stays at `S:/`.

For a first build, install [Dev](https://github.com/PekaProject/PekOS/blob/main/docs/DEVELOPMENT.md#installing-the-tools), leave space east of the computer and run `lua C:/ex/house.lua`. The [example](https://github.com/PekaProject/PekOS/blob/main/system/examples/dev/house.lua) replaces air only. The house occupies 11×9 blocks. The near edge of the roof is three blocks from the computer along +X.

To stop construction, right-click the drive with an empty hand. Existing changes remain. To disable access for the entire mod, set `creative=false` in `peka/modules/config.lua` before entering the world. See [commands for programs](USB.md#creative-usb).

## Moving files on a floppy

Insert a blank disk and run `format A:` in the PekOS terminal. **Formatting erases the floppy.** Skip this step if the disk is already formatted.

```bat
echo Hello > A:/note.txt
```

Eject it, insert it into another computer and type `type A:/note.txt`. You can also [transfer an entire program](https://github.com/PekaProject/PekOS/blob/main/docs/DEVELOPMENT.md#sharing-a-program).
