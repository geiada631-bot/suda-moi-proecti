# MYRP / GMod server sources

Исходники и конфигурация выделенного сервера Garry's Mod (`D:\steamcmd\Server`).
В репозиторий **не** входят бинарники SteamCMD, карты, игровые материалы движка,
папки `download/`, `data/`, бэкапы и логи — всё это создаётся/скачивается на сервере.

## Структура

```
start.bat                  запуск через server_supervisor.ps1
server_supervisor.ps1      supervisor: рестарт сервера, карта rp_industrial17_exceed, gamemode myrp
garrysmod/cfg/             server.cfg и прочие конфиги (секретов нет)
garrysmod/gamemodes/myrp/  гейммод (Helix-схема, фракции, плагины)
garrysmod/addons/aneurism_hud/  HUD в стиле ANEURISM IV + фракционная рация
```

## Установка на чистый сервер

1. Установить GMod dedicated server через SteamCMD в `D:\steamcmd\Server`.
2. Скопировать содержимое этого репозитория в `D:\steamcmd\Server` с сохранением путей.
3. Поставить зависимости Helix / gamemode (`https://github.com/ClownTheCat/MYRP`,
   `https://github.com/ClownTheCat/MYRP-Helix`) — они не включены сюда целиком.
4. Установить карту `rp_industrial17_exceed` (не включается в репозиторий из-за размера).
5. Запустить `start.bat`.

## ANEURISM IV HUD v1.1.0

Аддон `garrysmod/addons/aneurism_hud` воссоздаёт HUD игры ANEURISM IV:
рация с динамическим LCD, книга-инвентарь, 4 пиксельные иконки состояния,
подсказки `Grab`/`Search` и CRT-оверлей.

Фракционная рация (изначально выключена):

| Действие | Клавиша |
|---|---|
| Разблокировать/заблокировать курсор | `F3` |
| Включить/выключить рацию | клик по корпусу рации |
| Написать в фракционный чат | `X` → ввод → `Enter` |
| Отменить ввод (рация остаётся включённой) | `Esc` |
| Вернуть обычный чат | повторный клик по рации |

Сообщения маршрутизируются сервером только внутри фракции (`combine` / `resistance`).
Подробности — `garrysmod/addons/aneurism_hud/README.md` и
`docs/PROMPT_ANEURISM_IV_UI.md` в том же аддоне.

Проверки в консоли: `aniv_hud_debug`, `aniv_hud_materials`, `aniv_hud_radio on|off`,
`togglehud`, `myrp_aniv_hud_status`.
