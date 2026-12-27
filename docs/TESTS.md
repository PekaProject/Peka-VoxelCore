# Тесты

`task d2:test` запускает тесты в LuaJIT 2.1. Для одного набора укажите его имя, например `task d2:test -- --suites isa`. Команда `task voxelcore:test` выполняет тесты в VoxelCore без окна. Путь к игре задаётся через `VOXELCORE_ROOT` или `.local/game/`. Тесты используют временный профиль.

## Как выбрать проверку

| Что изменилось | Команда |
| --- | --- |
| Импорты в инструментах, VM или плате | `task platform:test:deps` |
| Исполнение D2IR и контроль бюджета | `task d2:test -- --suites isa,float,limits,fuzz` |
| Компилятор, связывание, стек C | `task d2:test:cc -- --standalone` |
| Сравнение кадров в нативной сборке, LuaJIT и VoxelCore | `task voxelcore:compare` |
| Плата, устройства и диски | `task d2:test -- --suites hardware,devices,drives,hibernate` |
| Инвентарь, перенос N12, сохранение мира, подключение USB из отдельного пака и остановка построек Creative | `task voxelcore:test:hardware` |
| BIOS и запуск приложения | `task computer:test:bios` |
| Загрузка ядра с SDK и PekOS из отдельных архивов | `task platform:test` |
| Сборка мода без PekOS | `task platform:test -- --clean` |
| [Minecraft](MINECRAFT.md), загрузка из JAR, два D2, звук, ввод и восстановление | `task minecraft:test` |
| Своя ОС, шрифт, курсор и дочерний процесс | `task computer:test:kernel` |
| Загрузка того же диска в VoxelCore после `task computer:kernel:build` | `task voxelcore:test -- --suites kernel --boot build/kernel.img` |
| Файловая система D2FS | `task pekos:test:fs` |
| Установка и процессы PekOS | `task pekos:test` |
| Переход на новую PekOS с установочной дискеты | `task pekos:test -- --upgrade-from PekOS-1.4.0.zip` |
| Подпись, догрузка, нехватка места и перезапуск после обновления | `task voxelcore:test:update` |
| Окна, редактор, разрешения и питание | `task pekos:test:desk -- --section core` |
| Отдельное приложение PekOS | `task pekos:test:desk -- --section files`. Другие разделы рядом с `files` в [сценариях](../tests/pekos.lua) |
| Просмотр, Рисование и второй видеовыход | `task pekos:test:desk -- --section graphics` |
| Правка и запуск Lua без Dev | `task pekos:test:desk -- --section demo` |
| Ускоритель 16.16 и его границы памяти | `task d2:test -- --suites fixed` |
| Графика | `task d2:test -- --suites graphics,raster,panels` |
| Звук | `task computer:test:audio` |
| [Disk API](DISK_API.md), регистрация и замена дискет | `task voxelcore:test:disk-api` |

Для `--upgrade-from` нужен ZIP прежней PekOS с `hdd.img` для HD128. Проверка добавляет в копию диска документ и настройку панели, обновляет систему с дискеты и запускает рабочий стол. Исходный ZIP остаётся целым.

`task platform:check` запускает оба набора, собирает компилятор, проверяет ПК, D2FS, PekOS, звук и две графические сцены, затем упаковывает мод.

## Peka Platform

`task platform:test` распаковывает четыре комплекта в отдельные каталоги. Проверяет собственные порты гостя на C и Lua, две копии программы, загрузку своего ядра и команды PekOS. Запись в консоли должна быть видна до конца сеанса, а файл HDD должен остаться неизменным.

`task platform:test -- --clean` дополнительно собирает d2cc из распакованного SDK. В этом же каталоге собирает мод с диском примера ядра без `system/` и `tools/system.py`. Проверяет имя и содержимое загрузочного диска в ZIP.

## Сеть

`task voxelcore:test:update` запускает два ПК в отдельном мире и раздаёт образ с локального HTTP-сервера. Для временного ключа нужен OpenSSL 3. Проверка не обращается к GitHub.

`task voxelcore:test:update -- --apps` проверяет два каталога, выдачу одного приложения по ссылке, установку с диска и замену файлов с рабочего стола. Ключи и сервер существуют только во время проверки.

Для проверки сайта передайте ZIP предыдущей PekOS с сетевым клиентом. С параметром `--pack` проверяется выпущенный мод. Добавьте `--site build/pages`, чтобы раздать подписанные файлы с локального сервера. Без него проверка разрешает только HTTPS к сайту проекта.

Флаг `--apps` добавляет установку Dev и запуск программы на C после перезагрузки. Если передать архив текущей PekOS, проверка сразу начнётся с Dev. На локальном сайте в этом случае проверяется ещё и обновление Dev через рабочий стол.

```sh
task voxelcore:test:update -- --live PekOS-1.5.0.zip --pack Peka-1.0.0.zip --apps
```

`task d2:test -- --suites lan` проверяет виртуальную сеть. Для проверки Wi-Fi, Ethernet и внешних сокетов на локальных службах выполните `task voxelcore:test:net`. Ключи `-- --mode apps` и `-- --mode sdk` выбирают гостевые программы и сетевой SDK соответственно.

## Разработка внутри PekOS

`task dev:test` запускает один файл Lua без Dev, из Dev и в собранном виде. Проверяет переход на обычный цикл при дырках в массиве, метаметодах и неверных типах. Сверяет окна C и Lua, ищет модули после переноса, проверяет канал между процессами, общий буфер и отказ при одновременной правке документа. Переносит .pek на чистый диск и запускает приложение без компилятора. Оконный клиент на Lua проверяет `task pekos:test:desk -- --section web` с локальными ответами GitHub. `task dev:test -- --headless` проверяет установку с DEV и SRC после повторного открытия мира VoxelCore. Для пересборки отдельных компонентов изнутри системы используйте один из режимов `--self`, `--lua` или `--system`. Эти проверки занимают больше времени.

## Производительность

`task d2:bench -- --standalone` измеряет работу VM в LuaJIT, `task d2:bench` позволяет сравнить её с VoxelCore. `task voxelcore:bench:hardware` измеряет выполнение фоновых программ. Сравнивайте прогоны с одной версией LuaJIT, одинаковыми сценой и настройками.
