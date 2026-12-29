![Peka. Компьютеры для VoxelCore](docs/peka.jpg)

<p align="center">
  <strong><a href="https://github.com/boolean-false/Peka/releases/latest">Скачать для VoxelCore</a></strong> ·
  <strong><a href="docs/MINECRAFT.md">Minecraft 1.21.1 · NeoForge</a></strong> ·
  <a href="docs/ASSEMBLY.md">Сборка ПК</a> ·
  <a href="#установка-из-каталога">Каталог</a> ·
  <a href="docs/DEVELOPMENT.md">Lua&nbsp;и&nbsp;C</a>
</p>

**Peka** добавляет в VoxelCore и Minecraft компьютеры, которые можно собрать по частям. Установите [PekOS](docs/OS.md) с дискеты и напишите программу на Lua. В Minecraft она может [открывать дверь](docs/MINECRAFT.md#кнопка-и-железная-дверь) по сигналу редстоуна, а в VoxelCore [построить дом](docs/ASSEMBLY.md#creative-usb).

![Белый D2 и монитор DM 140 в VoxelCore. За окном тот же маяк, что и на обоях PekOS](docs/coast.png)

## Первый запуск в VoxelCore

Нужна сборка VoxelCore с LuaJIT и Bytearray. Для установки PekOS интернет не нужен.

1. На [странице выпуска](https://github.com/boolean-false/Peka/releases/latest) скачайте архив `Peka-*.zip` и распакуйте его в `content`. Проверьте путь `content/peka/package.json` и подключите пак `peka` к миру.
2. Поставьте рядом готовый D2 и монитор DM 140. Клавиатуру разместите перед монитором. Пустой рукой нажмите ПКМ на кнопку питания под дисководом, затем на экран.
3. Дискета PekOS уже в дисководе. Нажмите <kbd>Enter</kbd>, затем <kbd>Y</kbd> (Н на русской раскладке). Когда установка завершится, нажмите **PC** под экраном, выньте дискету и перезагрузите компьютер.

<kbd>Shift</kbd> + <kbd>Esc</kbd> возвращает [управление игроку](docs/ASSEMBLY.md#клавиатура-мышь-и-колонки). Правый <kbd>Ctrl</kbd> (на Mac правый <kbd>Option</kbd>) освобождает мышь.

<details>
<summary>Если в мире уже есть ПК со старой версией Peka</summary>

Перед заменой мода сохраните документы, выключите игровые ПК и сделайте копию мира. Замена пака не обновляет PekOS на диске. [Как обновить систему](docs/OS.md#обновление-установленного-пк)

</details>

## Установка из каталога

Для установки игр и программ из каталога PekOS достаточно основного мода.

1. Поставьте [роутер](docs/NETWORK.md#выход-через-voxelcore) и нажмите по нему ПКМ. Включите **Интернет** и нажмите **Применить**.
2. В PekOS нажмите на значок сети рядом с часами и подключитесь к Wi-Fi роутера.
3. Откройте **Программы → Каталог** и нажмите **Обновить**. Разрешите доступ к `boolean-false.github.io`.
4. Выберите **Doom** или [Peka Dev](docs/DEVELOPMENT.md#поставить-инструменты), нажмите **Установить** и подтвердите выбор.

Чтобы запустить Doom или редактор **Код** из Peka Dev, откройте [Программы → Мои](docs/APPS.md).

## Сборка

Установите [инструменты сборки](docs/RELEASES.md#мод) и выполните обе команды в корне проекта.

```sh
task d2:build
task voxelcore:package
```

Архив появится в `dist/`. Для сборки `dev.pek` и архива с исходниками установите LuaJIT с FFI и выполните `task dev:package`.

Чтобы запустить PekOS без VoxelCore, выполните `task standalone:play`. [Виртуальную машину D2](docs/PLATFORM.md) можно встроить в свою игру, а для самого компьютера написать [свою ОС](docs/KERNEL.md).

В [Minecraft Java 1.21.1](docs/MINECRAFT.md) можно собрать компьютер прямо на столе, установить PekOS с дискеты и соединить несколько ПК по Wi-Fi. Попробуйте вывести изображение на стену из панелей или переложить медь из бочки в сундук программой на Lua через [адаптер D-Link](docs/MINECRAFT-DLINK.md). Для запуска из исходников выполните `task minecraft:dev`.

## Разработка

Из корня проекта вызовите `task` для быстрого старта или `task help:voxelcore` для списка команд мода. Для запуска укажите `VOXELCORE_ROOT` или положите игру в `.local/game/`.

- `task voxelcore:play` открывает постоянный мир PekaDev.
- `task voxelcore:dev` открывает отдельный постоянный мир PekaDevelopment. При первом запуске вы получите ПК и дискеты DEV и SRC. Нажмите F8, чтобы сохранить мир и выйти.
- В сборке из исходников доступна [игра по сети через Neutron](docs/MULTIPLAYER.md). Несколько игроков могут смотреть на один ПК и передавать друг другу управление.

[Команды компонентов и сброс мира](docs/PLATFORM.md#команды-разработки) · [Выбор проверки](docs/TESTS.md)

## Лицензии

Код и документация Peka распространяются по [MIT](LICENSE), оригинальная [графика и звук](ASSETS.md) по CC BY 4.0. Игры и игровые данные в репозиторий не входят.

Отдельные условия для [Lua](core/lua/COPYRIGHT), [xcc](system/dev/cc/xcc/LICENSE), [GNU Unifont](computer/licenses/OFL-Unifont.txt), [таблиц Unicode](computer/licenses/Unicode.txt), [записей механики](platforms/voxelcore/peka/licenses/MECHANICS.md).
