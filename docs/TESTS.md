# Проверки VoxelCore

Команды выполняются из корня репозитория. Укажите `VOXELCORE_ROOT` с исполняемым файлом игры и каталогом `res`. Проверки используют временный профиль.

| Что изменилось | Команда |
| --- | --- |
| Сборка ПК, питание, USB, сохранение мира | `task test:hardware` |
| Устройства и исполнение D2 внутри игры | `task test -- --suites devices,boot` |
| Загрузка дискет из внешнего пака | `task test:disk-api` |
| Звук и микшер | `task test:audio`, с OpenAL Soft добавьте `-- --display` |
| Wi-Fi, Ethernet, TCP, UDP и HTTP | `task test:net` |
| Передача экрана, звука и ввода | `task test:multiplayer` |
| Подпись пакетов, свободное место и перезагрузка | `task test:update` |
| Каталоги и установка локального файла | `task test:update -- --apps` |
| Кадры CPU и графики в C, LuaJIT и игре | `task compare`, `task island` |
| Работа нескольких машин | `task bench:hardware` |

## Проверка выпуска

Положите скачанный архив [PekOS](https://pekaproject.github.io/PekOS/pekos/PekOS.zip) в корень проекта. Чтобы установить Dev с настоящего канала и выполнить программу на C внутри гостевой системы, запустите

```sh
task package
task test:update -- --live PekOS.zip --pack dist/Peka-1.0.2.zip --apps
```

Для проверки обновления с более ранней версии нужен архив системы с тем же адресом канала. Сценарий берёт копию `hdd.img` из ZIP.
