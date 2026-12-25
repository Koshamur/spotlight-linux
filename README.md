<h1 align="center">Spotlight</h1>

<p align="center">
  Отдельная конфигурация <a href="https://quickshell.org">Quickshell</a> с одним Spotlight для Hyprland —
  поиск в стиле macOS с жидким стеклом, приложениями, файлами, калькулятором, буфером обмена и эмодзи.
</p>

<p align="center">
  <img alt="MIT License" src="https://img.shields.io/badge/license-MIT-blue.svg">
  <img alt="Quickshell 0.3+" src="https://img.shields.io/badge/Quickshell-0.3%2B-4c8efa.svg">
  <img alt="Hyprland 0.57+" src="https://img.shields.io/badge/Hyprland-0.57%2B-58b4ff.svg">
  <img alt="Wayland" src="https://img.shields.io/badge/Wayland-only-9cf.svg">
</p>

---

## Содержание

- [Возможности](#возможности)
- [Требования](#требования)
- [Установка](#установка)
- [Короткая команда](#короткая-команда)
- [Горячие клавиши](#горячие-клавиши)
- [Как пользоваться](#как-пользоваться)
- [Настройки](#настройки)
- [Структура](#структура)
- [Если что-то не работает](#если-что-то-не-работает)
- [Отличия от MacShell](#отличия-от-macshell)
- [Благодарности и лицензия](#благодарности-и-лицензия)

## Возможности

- **Поиск в одном месте:** приложения, открытые окна, действия, файлы, калькулятор и конвертер единиц.
- **Liquid Glass:** фон панели — снимок рабочего стола через `grim`, преломляемый шейдером `liquidglass.frag`.
- **История буфера обмена:** с поиском, закреплением и удалением записей.
- **Эмодзи-пикер:** категории, поиск по названиям и недавние эмодзи.
- **Браузер приложений:** разделы «Предложения», «Игры», «Разработка» и другие.
- **Локализация:** русский, английский и испанский интерфейс.
- **Настройки в JSON:** тема, акцент, прозрачность стекла, язык, терминал и поведение панели.

## Установка

Проект не требует установки в систему: это папка с `shell.qml`. Переносите её целиком вместе с `assets/`,
`lang/`, `.qsb` и шрифтами.

### 1. Скопировать папку

Рекомендуемое место — `~/.config/quickshell/Spotlight`: тогда работают и `qs -c Spotlight`, и обёртка
`spotlight`.

```sh
mkdir -p ~/.config/quickshell
git clone https://github.com/Koshamur/spotlight-linux.git ~/.config/quickshell/Spotlight
chmod +x ~/.config/quickshell/Spotlight/spotlight
```

Если папка лежит в другом месте, запускайте её через `qs -p /путь/к/Spotlight` — скрипт `spotlight` сам
определяет свой каталог.

### 2. Поставить зависимости

Arch / Omarchy (в Omarchy почти всё уже есть, обычно не хватает только `cliphist`):

```sh
sudo pacman -S --needed quickshell grim wl-clipboard wtype xdg-utils libnotify noto-fonts-emoji cliphist
```

В других дистрибутивах Quickshell 0.3.2+ может отсутствовать в репозитории — тогда его нужно собрать из
исходников по инструкции проекта. Из пакетов нужны как минимум `grim`, `wl-clipboard`, `xdg-utils`,
`libnotify`, шрифт `Noto Color Emoji`, файловый менеджер и тема значков. Названия пакетов отличаются
(Debian/Ubuntu: `fonts-noto-color-emoji`, `libnotify-bin`; Fedora: `google-noto-color-emoji-fonts`).
`cliphist` и `wtype` в некоторых дистрибутивах тоже приходится собирать отдельно.


### 3. Первый запуск

```sh
spotlight start
spotlight
```

Или без обёртки:

```sh
qs -p ~/.config/quickshell/Spotlight        # из любого места
# или
qs -c Spotlight                             # если папка называется Spotlight в ~/.config/quickshell
```

Первый запуск занимает меньше секунды: Quickshell загружает шрифты, собирает или копирует шейдер в
`~/.cache/spotlight` и запускает наблюдатели буфера обмена, если установлен `cliphist`.

Файл `settings.json` создаётся автоматически при первом изменении настроек. Если хотите начать с готового
примера:

```sh
cp ~/.config/quickshell/Spotlight/settings.example.json ~/.config/quickshell/Spotlight/settings.json
```

### 6. Биндинги и автозапуск

Вставьте строку ниже в hyprland.lua 
```
o.bind("CONTROL + TAB", "Spotlight", "spotlight toggle")
```

```sh
hyprctl reload
```

Восстановить ссылку на команду:

```sh
ln -sfn ~/.config/quickshell/Spotlight/spotlight ~/.local/bin/spotlight
```

## Настройки

Файл `settings.json` лежит рядом с `shell.qml` и перезаписывается при изменениях. Все ключи относятся только
к Spotlight:

| Ключ | Значение |
| --- | --- |
| `spotlightEnabled` | включить Spotlight целиком |
| `reduceMotion` | отключить анимации появления и прокрутки |
| `appearanceMode` | `light`, `dark` или `auto` (светлое днём, тёмное вечером) |
| `darkMode` | вычисленное текущее оформление; можно задать вручную |
| `accent` | цвет выделения, например `#0A84FF` |
| `glassOpacity`, `glassRim`, `glassGrain`, `glassLiquid` | плотность, кромка, зерно и преломление стекла |
| `language` | `auto`, `en`, `ru` или `es` |
| `use24h` | 24-часовой формат времени в истории буфера |
| `terminal` | терминал для консольных приложений |
| `launcher` | если не пусто, вместо Spotlight запускается эта команда |
| `appUsage` | счётчики запусков для «Предложений» (заполняется само) |
| `clipHistory` | хранить историю буфера |
| `clipAutoPaste` | вставлять выбранное в активное окно |
| `emojiRecent` | недавние эмодзи (заполняется само) |
| `spotOffsetX`, `spotOffsetY` | положение панели относительно центра (по умолчанию `-120`, `-40`); меняется перетаскиванием |

История буфера и снимки фона хранятся в `~/.cache/spotlight`; её можно удалить в любой момент.

`settings.json` добавлен в `.gitignore`, потому что содержит пользовательские данные (счётчики запусков,
недавние эмодзи, позицию панели). В репозитории вместо него лежит `settings.example.json`.

## Если что-то не работает

| Симптом | Что проверить |
| --- | --- |
| `spotlight: failed to start` | запустить `qs -p <путь>` в терминале и прочитать ошибку; проверить `qs --version` (нужен 0.3.2+) |
| `Could not find … config` | путь к папке; для `qs -c Spotlight` нужен файл `~/.config/quickshell/Spotlight/shell.qml` |
| Панель без стекла, тёмный фон | нет `grim` или снимок не удался; без него панель работает с градиентом |
| Стекло плоское, без преломления | шейдер не собрался или несовместим с Qt; проверить `~/.cache/spotlight/liquidglass.frag.qsb` и лог запуска |
| Буфер обмена пуст с сообщением | установить `cliphist` и `wl-clipboard`, затем `spotlight restart` |
| Автовставка не срабатывает | поставить `wtype` (или `ydotool`); на Hyprland 0.57 резервный `sendshortcut` может не работать |
| Эмодзи пустые или чёрно-белые | установить `noto-fonts-emoji`; проверить `fc-match emoji` |
| Пустые значки приложений | поставить тему значков (Papirus/Adwaita) или задать `QS_ICON_THEME` |
| Настройки не сохраняются | папка с `shell.qml` должна быть доступна на запись (Nix store и системные каталоги не подходят) |
| Окно из результатов не фокусируется | фокус окон использует Lua-API Hyprland 0.57 (`hyprctl eval` + `hl.dsp`), как в Omarchy; на старой версии Hyprland замените `swFocusTimer` на старые `hyprctl dispatch` |
| Консольное приложение не запускается | в `settings.json` ключ `terminal` должен указывать на установленный терминал |
| Ничего не открывается по `SUPER+Space` | проверить `bind`/`hyprctl reload`; `spotlight status`; не занята ли комбинация другим шеллом |

Логи запущенного экземпляра лежат в `$XDG_RUNTIME_DIR/quickshell/by-id/<id>/log.qslog`; список экземпляров —
`qs list --all`.


## Благодарности и лицензия

Spotlight вырос из проекта [MacShell](https://github.com/0-ss/MacShell) (автор — Rickky): интерфейсные
компоненты, шейдер Liquid Glass, логика поиска и часть ресурсов были взяты оттуда и переработаны в
самостоятельную конфигурацию Quickshell. Спасибо автору MacShell за отличную основу.

Проект распространяется под лицензией [MIT](LICENSE). Исходный код MacShell также распространяется под MIT,
поэтому уведомление об авторских правах Rickky сохранено в `LICENSE`.
