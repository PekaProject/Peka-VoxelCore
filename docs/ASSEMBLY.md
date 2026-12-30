# PC controls

English · [Русский](ru/ASSEMBLY.md) · [First boot](../README.md#first-boot) · [Networking](NETWORK.md)

## Installing parts

**Shift + right-click** places an empty case. The M1 has integrated graphics.

| Action | Controls |
| --- | --- |
| Inspect sockets | Alt + right-click the case. Drag with the left button to rotate, scroll to zoom |
| Open the case inventory | Ctrl + right-click the case. Shift + left-click fits a part in a matching slot |
| Remove a part | Right-click with an empty hand. The A14 board sits behind the rear cover |
| Carry a PC with its disks | Shut it down, close the case and Shift + right-click with an empty hand. Breaking the block destroys its parts by default. You can carry a PC within the same world. |
| Connect a PT 80 | Hold the monitor and right-click the case |
| Open BIOS or select a disk | At the M1 logo, press F2 for BIOS or F10 for the boot menu |

A second HDD (`D:/`) fits in place of the FDD+. In the case inventory, right-click the bay once to eject the floppy and again to remove the drive.

## N12 laptop

Right-click in the air to use the laptop in your hands. Place it on a block to swap disks or USB devices. The drive is on the right, the USB ports on the left. Ctrl + right-click closes the lid. Repeat to pick it up.

## Display and keyboard

- Right-click the keyboard to work in the world. Aim with the mouse, scroll to zoom and confirm with a left click or Enter. The keyboard remembers your view. Ctrl + right-click a separate keyboard to open the framed display.
- **Right Ctrl** (**Right Option** on a Mac) releases the mouse. Press again to adjust the view. **Shift + Esc** returns control to the player.

For a video wall, arrange panels in a rectangle without gaps. Right-click with an empty hand to send a left click. Shift + right-click opens the context menu. You can drag windows across panel seams.

## Cables and the T1 tester

Adjacent devices connect automatically. Use D-Link for displays, keyboards and speakers, and [Ethernet](NETWORK.md#wi-fi-and-ethernet) for networking. Place a second cable on the first to cross them. Right-click with an empty hand to remove just the cable under the crosshair.

If several PCs share a line, hold the tester and right-click a case, then a device. Shift + right-click the device to restore automatic selection. To select output B on D2 Graphics, Shift + right-click in the air after picking the PC.

**Black screen at startup?** The BIOS and desktop use output A. Check the A and B buttons on the monitor. Ctrl + right-click a video wall to switch the entire wall.

## Power and background programs

- The power button on a DM 140 or LM 200 switches off only the monitor. A short press on the case asks PekOS to shut down. Holding it for three seconds cuts power without saving.
- Use **Mode** to speed up background work or pause it until you return. Unloading the chunk suspends the PC. After rejoining the world, open the monitor or click **Resume**.

## Updating PekOS

Replacing the mod leaves the system on the hard drive unchanged. Save your documents, shut down the PC and back up the world before updating. Restart the virtual PC after updating.

- Online, [enable access on the router](NETWORK.md#internet-access-through-voxelcore), then open **PekOS > О системе > Обновления** (About > Updates).
- With a newer installation floppy, run `update A:` in Terminal and eject the disk. **A clean install erases drive C.**

## Sharing files with Shared USB

Select the drive in Computer to see its folder in the world save, for example `worlds/<world>/data/peka/shared/USB-0001/`. Press F5 in PekOS after editing files on the host.

One drive always mounts as `S:/`. With two drives, port 1 gets `S:/` and port 2 gets `T:/`. Remove the first drive and the second becomes `S:/`.

**Programs can delete files in this folder without using the trash.** Keep originals elsewhere. Wait for writes to finish before unplugging. After a conflict, look for a copy such as `restored-1.txt` at the root of the drive.

## Creative USB

Plugging it in allows **all programs on this PC to change the world**. This requires single player with cheats enabled. Unplugging stops the work but leaves changes in place.

With [Dev](https://github.com/PekaProject/PekOS/blob/main/docs/DEVELOPMENT.md) installed, run `lua C:/ex/house.lua`. Leave an 11 × 9 block area east of the PC. [Creative USB commands](USB.md#creative-usb)
