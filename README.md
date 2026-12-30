<h1 align="center">Peka for VoxelCore</h1>

<p align="center">English · <a href="README.ru.md">Русский</a></p>

Assemble a computer, connect a few monitors and boot [PekOS](https://github.com/PekaProject/PekOS). Plug in a [Creative USB drive](docs/ASSEMBLY.md#creative-usb) and a Lua program can build a house in your world.

[Download](https://github.com/PekaProject/Peka-VoxelCore/releases/latest) · [Controls](docs/ASSEMBLY.md) · [Networking](docs/NETWORK.md) · [Multiplayer](docs/MULTIPLAYER.md)

![D2 and T40 booting PekOS in VoxelCore](docs/computers.png)

## First boot

For VoxelCore 0.33.1 with LuaJIT and Bytearray. The included PekOS floppy works offline. The installer and PekOS use Russian.

1. Extract the archive into `content` and enable `peka` in your world. Check for `content/peka/package.json`.
2. Place a D2 against a DM 140. With an empty hand, right-click the power button, then the screen.
3. On a new PC, choose **Установить** (Install). This erases the selected drive. To keep existing files, see [Updating PekOS](docs/ASSEMBLY.md#updating-pekos).
4. After installation, click **PC** below the screen, right-click **Bay** once to eject the floppy, then click **Screen** and **Перезагрузить** (Restart).

Press **Shift + Esc** to return to the game.

[Building from source](docs/TESTS.md) · [License](LICENSE) · [Artwork and sound](docs/ASSETS.md)
