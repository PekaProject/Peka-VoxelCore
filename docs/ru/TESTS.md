# Сборка и проверка мода

[English](../TESTS.md) · Русский

[M1](HOST.md) · [Устройства](DEVICE_API.md) · [Дискеты](DISK_API.md) · [USB](USB.md)

Установите Git, Python 3.10+, [Task](https://taskfile.dev/) и [d2cc](https://github.com/PekaProject/D2/blob/main/docs/ru/D2CC.md). В корне репозитория выполните `task package`. Скрипт скачает версии из [peka.lock](../../peka.lock) и положит ZIP в `dist`. Для сборки распакованного пака в `build/content/peka` есть `task build`.

Для релизной сборки нужны LLVM и Clang 21. До первой сборки можно указать `CLANG` (путь к компилятору) и `LLVM_DIR` (каталог с `LLVMConfig.cmake`).

Для `task play` укажите в `VOXELCORE_ROOT` каталог с игрой и `res`. Мир сохраняется между запусками.

## Программы и диски

- `task dev` открывает мир с инструментами DEV (`A:/setup`) и исходниками SRC.
- `task os -- --monitors` подключает две видеостены и монитор.
- `task os -- --data build/data.img` добавляет в инвентарь [дискету с программой](https://github.com/PekaProject/PekOS/blob/main/docs/ru/OS.md#собственная-программа). Загрузите PekOS, смените дискету и выполните `A:/games/hello`.
- `task desk -- --data build/counter.img` открывает рабочий стол. Вставьте [диск со счётчиком](https://github.com/PekaProject/PekOS/blob/main/docs/ru/DESK.md#собственное-окно) и откройте `A:/APPS/COUNTER.D2`.

### Своя загрузочная дискета

В Peka Computer [соберите образ](https://github.com/PekaProject/Peka-Computer/blob/main/docs/ru/BIOS.md#собрать-свой-диск). Передайте путь к нему через `task bios -- --floppy dist/island.img` или `task bios -- --hdd dist/hello.img`. Можно указать оба диска. Дискета доступна для чтения, HDD работает с копией.

Чтобы вложить своё ядро в мод, положите [пример из Peka Computer](https://github.com/PekaProject/Peka-Computer/blob/main/docs/ru/KERNEL.md) в `build/kernel.img` этого репозитория и выполните

```sh
task demo -- --boot build/kernel.img
task package -- --boot build/kernel.img --boot-label "Kernel SDK"
```

`--boot` принимает образ D2B1 до 16 МиБ. Он заменит установочную дискету в готовом ПК. Результат появится в `build/custom/content/peka` и `dist/Peka-<версия>-custom.zip`. Используйте одну сборку в пределах мира. Чтобы загрузиться с дискеты при уже установленной ОС, выберите FDD в меню загрузки M1.

## Проверки

| Что изменилось | Команда |
| --- | --- |
| Сборка ПК, питание, USB, сохранение мира | `task test:hardware` |
| Устройства и исполнение D2 внутри игры | `task test -- --suites devices,boot` |
| Загрузка дискет из внешнего пака | `task test:disk-api` |
| Звук и микшер | `task test:audio`, с OpenAL Soft добавьте `-- --display` |
| Видеостены, проводка и локальная сеть | `task test -- --suites panels,wires,lan` |
| Подпись пакетов, свободное место и перезагрузка | `task test:update` |
| Каталоги и установка локального файла | `task test:update -- --apps` |
| Кадры CPU и графики в C, LuaJIT и игре | `task compare`, `task island` |
| Работа нескольких машин | `task bench:hardware` |

## Сеть

Для двух ПК с роутером запустите `task net`. Команда `task test:net` проверяет Wi-Fi, Ethernet, TCP, UDP и HTTP на [локальном стенде](NETWORK.md). Для проверки пути от ядра до веб-программы в PekOS есть `task test -- --suites kernel,desk --section web`.

Передачу экрана, звука и ввода между игроками проверяет `task test:multiplayer`. Для неё достаточно клиента VoxelCore. [Установка сервера Neutron](MULTIPLAYER.md)

## Проверка выпуска

Положите [PekOS.zip](https://pekaproject.github.io/PekOS/pekos/PekOS.zip) в корень проекта. Проверка устанавливает Dev из каталога и запускает программу на C.

```sh
task package
task test:update -- --live PekOS.zip --pack dist/Peka-1.1.0.zip --apps
```

Для проверки обновления с более ранней версии нужен архив системы с тем же адресом канала. Сценарий берёт копию `hdd.img` из ZIP.
