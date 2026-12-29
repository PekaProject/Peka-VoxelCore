# Disk API

В VoxelCore сторонний пак может добавить дискету только для чтения. Игрок вставляет её в обычный дисковод Peka. Для установки приложений из [каталога PekOS](https://github.com/PekaProject/PekOS/blob/main/docs/APPS.md) дискета не нужна.

## Диск в своём паке

Добавьте зависимость `!peka@>=1.0.0` в `package.json`. Объявите в `content.json` собственный предмет со `stack-size` 1, укажите его значок и локализацию. Положите образ в `disks/tools.img`. В `scripts/world.lua` зарегистрируйте его при загрузке мира.

```lua
local disks=require("peka:disk_api")
assert(disks.VERSION==1)
assert(disks.register{
    item="my_pack:tools", label="Утилиты", image="tools.img", sectors=32768
})
```

Имя предмета с префиксом пака занимает до 64 байт. Файл ищется только в `my_pack:disks/`. В имени до `.img` допустимы латинские буквы, цифры, дефис и подчёркивание. Образ состоит из целых секторов по 512 байт. Поле `sectors` задаёт ёмкость от 1 до 65536 секторов. Для D2FS она должна совпадать с ёмкостью при форматировании, включая пустой хвост. Для установки через `install A:` положите программы в каталог `GAMES`, как в примере [создания образа](https://github.com/PekaProject/PekOS/blob/main/docs/OS.md#собственная-программа).

[Регистрация](../platforms/voxelcore/peka/modules/disk_api.lua) возвращает `true` или `nil` и причину отказа. Повтор того же описания допустим. Второе описание с другими параметрами для того же предмета отклоняется. [Механизм чтения и сохранения](https://github.com/PekaProject/Computer/blob/main/docs/ARCHITECTURE.md#внешние-диски) общий для всех паков.

Проверка `task test:disk-api` запускает отдельный мир с двумя маленькими образами. [Диски DEV и SRC](../tests/dev_disks/scripts/world.lua) используют тот же API в `task dev`.
