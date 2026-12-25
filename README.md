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
- **История буфера обмена:** через `cliphist`, с поиском, закреплением и удалением записей.
- **Эмодзи-пикер:** категории, поиск по названиям и недавние эмодзи.
- **Браузер приложений:** разделы «Предложения», «Игры», «Разработка» и другие.
- **Перемещение панели:** перетаскивание за значок поиска или `Alt` + перетаскивание; позиция сохраняется.
- **Клик вне панели не закрывает Spotlight:** клики проходят в окна под панелью.
- **Локализация:** русский, английский и испанский интерфейс.
- **Настройки в JSON:** тема, акцент, прозрачность стекла, язык, терминал и поведение панели.

## Требования

| Что | Зачем |
| --- | --- |
| [Quickshell](https://quickshell.org) 0.3.2+ (Qt 6) | сам шелл |
| [Hyprland](https://hyprland.org) | слой `wlr-layer-shell` и `hyprctl` |
| `grim` | снимок фона для стекла; без него будет обычный тёмный фон |
| `wl-clipboard` (`wl-copy`, `wl-paste`) | копирование результатов и автовставка |
| `cliphist` | история буфера обмена; без него вкладка «Буфер обмена» покажет сообщение об ошибке |
| `wtype` или `ydotool` | автовставка в активное окно; иначе используется `hyprctl sendshortcut` |
| `xdg-open`, файловый менеджер | открытие файлов и ссылок из результатов |
| тема значков (Papirus, Adwaita, …) | значки приложений; без неё некоторые значки будут пустыми |
| шрифт эмодзи | `Noto Color Emoji` или другой, находится через `fc-match emoji` |

Проверено на Omarchy 4.6 / Hyprland 0.57.2 / Quickshell 0.3.2. Нужен Wayland и Hyprland: конфигурация
использует `wlr-layer-shell`, `hyprctl` и модуль `Quickshell.Hyprland`, поэтому в GNOME, KDE или Sway она
не заработает.

Шрифт Open Runde уже лежит в `assets/fonts`, шейдер — в `liquidglass.frag` вместе с готовым
`liquidglass.frag.qsb`. При старте Quickshell пытается собрать `qsb` из `.frag`; если `qsb` не установлен,
используется готовый `.qsb`. Пакет `qt6-shadertools` не обязателен.

## Установка

Проект не требует установки в систему: это папка с `shell.qml`. Переносите её целиком вместе с `assets/`,
`lang/`, `.qsb` и шрифтами.

### 1. Скопировать папку

Рекомендуемое место — `~/.config/quickshell/Spotlight`: тогда работают и `qs -c Spotlight`, и обёртка
`spotlight`.

```sh
mkdir -p ~/.config/quickshell
git clone https://github.com/<ваш-профиль>/Spotlight.git ~/.config/quickshell/Spotlight
# или, если папка уже скачана:
# cp -a Spotlight ~/.config/quickshell/Spotlight
chmod +x ~/.config/quickshell/Spotlight/spotlight
```

Если папка лежит в другом месте, запускайте её через `qs -p /путь/к/Spotlight` — скрипт `spotlight` сам
определяет свой каталог.

### 2. Поставить зависимости

Arch / Omarchy (в Omarchy почти всё уже есть, обычно не хватает только `cliphist`):

```sh
sudo pacman -S --needed quickshell grim wl-clipboard wtype xdg-utils libnotify noto-fonts-emoji cliphist
```

Необязательно: `kitty` (значение `terminal` по умолчанию), `papirus-icon-theme`, `qt6-shadertools` (для
сборки шейдера на месте вместо готового `.qsb`).

В других дистрибутивах Quickshell 0.3.2+ может отсутствовать в репозитории — тогда его нужно собрать из
исходников по инструкции проекта. Из пакетов нужны как минимум `grim`, `wl-clipboard`, `xdg-utils`,
`libnotify`, шрифт `Noto Color Emoji`, файловый менеджер и тема значков. Названия пакетов отличаются
(Debian/Ubuntu: `fonts-noto-color-emoji`, `libnotify-bin`; Fedora: `google-noto-color-emoji-fonts`).
`cliphist` и `wtype` в некоторых дистрибутивах тоже приходится собирать отдельно.

### 3. Проверить окружение

Внутри графической сессии Hyprland (не по SSH и не из TTY):

```sh
echo "$WAYLAND_DISPLAY"   # должно быть что-то вроде wayland-1
qs --version              # 0.3.2 или новее
hyprctl version
fc-match emoji            # должен найти цветной шрифт эмодзи
```

### 4. Установить короткую команду

```sh
ln -sfn ~/.config/quickshell/Spotlight/spotlight ~/.local/bin/spotlight
export PATH="$HOME/.local/bin:$PATH"      # добавьте в ~/.profile или конфиг оболочки
spotlight status
```

### 5. Первый запуск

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

Автозапуск не обязателен: `spotlight` запускает шелл сам. Если хотите, чтобы он был готов сразу:

```ini
exec-once = spotlight start

bind = SUPER, Space,  exec, spotlight toggle
bind = SUPER, V,      exec, spotlight clipboard
bind = SUPER, period, exec, spotlight emoji
```

```sh
hyprctl reload
```

`SUPER+Space` в Omarchy уже занят меню Omarchy — выберите другую комбинацию или замените существующую.

## Короткая команда

Скрипт `spotlight` запускает шелл, если он ещё не запущен, и передаёт команду по IPC.

```sh
spotlight                 # открыть / закрыть поиск (при необходимости запустит шелл)
spotlight toggle          # то же самое
spotlight open            # только открыть
spotlight close           # только закрыть
spotlight clipboard       # история буфера
spotlight emoji           # эмодзи
spotlight apps            # приложения
spotlight move DX DY      # сдвинуть панель на DX, DY пикселей экрана
spotlight reset-position  # вернуть панель в исходное положение
spotlight start           # запустить шелл в фоне
spotlight stop            # остановить шелл
spotlight restart         # перезапустить
spotlight status          # запущен ли шелл
```

Восстановить ссылку на команду:

```sh
ln -sfn ~/.config/quickshell/Spotlight/spotlight ~/.local/bin/spotlight
```

## Горячие клавиши

MacShell по умолчанию занимает `SUPER+Space`, `SUPER+V` и `SUPER+.`. В Omarchy `SUPER+Space` уже открывает
меню Omarchy — выберите свободные клавиши или замените существующие биндинги. Пример для `~/.config/hypr/`:

```ini
bind = SUPER, Space,  exec, spotlight toggle
bind = SUPER, V,      exec, spotlight clipboard
bind = SUPER, period, exec, spotlight emoji
```

Если обёртка не установлена, те же команды можно вызывать напрямую:

```sh
qs ipc -p ~/.config/quickshell/Spotlight call spotlight toggle
qs ipc -p ~/.config/quickshell/Spotlight call spotlight clipboard
qs ipc -p ~/.config/quickshell/Spotlight call spotlight emoji
```

## Как пользоваться

- **Открыть:** `SUPER+Space` (или ваша клавиша). `Esc` — назад / закрыть. Клик по другому окну не закрывает
  Spotlight: панель остаётся открытой, а клик уходит в окно под ней.
- **Поиск по приложениям, окнам и действиям:** просто начните печатать.
- **Калькулятор:** `=2+3*4`, `(10+5)/3`, `15%` — `Return` копирует результат.
- **Конвертер:** `10 km to mi`, `100 f to c`, `2 l to ml`.
- **Файлы:** `file отчёт` или `find отчёт` — поиск по `$HOME`; пустой запрос показывает недавние файлы.
- **Буфер обмена:** `SUPER+V` или кнопка. `Return` — вставить, `Shift+Return` — только скопировать,
  `Delete` — удалить запись, `...` — открыть запись в приложении.
- **Эмодзи:** `SUPER+.` или кнопка. `Tab` — категории, стрелки — навигация, `Return` — вставить.
- **Приложения:** кнопка A или `spotlight apps`; разделы «Предложения», «Игры» и т. д. можно сворачивать.
- **Перемещение панели:** потяните её за значок поиска (лупу) или удерживайте `Alt` и тяните панель в любом
  месте. Позиция сохраняется в `settings.json`; вернуть исходную можно командой `spotlight reset-position`.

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
| `terminal` | терминал для консольных приложений (`kitty`, `foot`, …) |
| `launcher` | если не пусто, вместо Spotlight запускается эта команда |
| `appUsage` | счётчики запусков для «Предложений» (заполняется само) |
| `clipHistory` | хранить историю буфера (нужен `cliphist`) |
| `clipAutoPaste` | вставлять выбранное в активное окно |
| `emojiRecent` | недавние эмодзи (заполняется само) |
| `spotOffsetX`, `spotOffsetY` | положение панели относительно центра (по умолчанию `-120`, `-40`); меняется перетаскиванием |

История буфера и снимки фона хранятся в `~/.cache/spotlight`; её можно удалить в любой момент.

`settings.json` добавлен в `.gitignore`, потому что содержит пользовательские данные (счётчики запусков,
недавние эмодзи, позицию панели). В репозитории вместо него лежит `settings.example.json`.

## Структура

```text
spotlight               короткая команда запуска/управления (ссылка в ~/.local/bin)
shell.qml               весь Spotlight: логика, IPC, интерфейс и слой на каждый экран
settings.example.json   пример настроек (рабочий settings.json создаётся автоматически)
MenuBorder.qml          рамка панелей результатов
MorphText.qml           анимация смены текста в заголовках
LiquidScrollBar.qml     полоса прокрутки списков
CornerBorder.qml        скруглённая рамка кнопок и панелей
I18n.js, lang/          переводы интерфейса (ru, es)
EmojiData.js            встроенный список эмодзи, если системного нет
assets/recent-files.sh  недавние файлы для режима «file»
assets/open-path.sh     открытие файла / папки из результатов
assets/open-folder.sh   выбор графического файлового менеджера
assets/fonts/           Open Runde (Regular, Semibold)
liquidglass.frag        шейдер «жидкого стекла»
liquidglass.frag.qsb    готовый скомпилированный шейдер
```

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

## Отличия от MacShell

- Нет строки меню, Dock, Control Center, уведомлений, обоев, скриншотов, экрана блокировки и их настроек.
- Слой называется `spotlight`, а не `macspot`: правила Hyprland для MacShell (`layerrule = blur, macspot`)
  на него не влияют и не нужны.
- Фон стекла — статичный снимок `grim`, а не живой `ScreencopyView`; поэтому панель не «дрожит» при
  движении окон под ней.
- Настройки MacShell (`~/.config/macbar/settings.json`) не читаются и не изменяются.

## Благодарности и лицензия

Spotlight вырос из проекта [MacShell](https://github.com/0-ss/MacShell) (автор — Rickky): интерфейсные
компоненты, шейдер Liquid Glass, логика поиска и часть ресурсов были взяты оттуда и переработаны в
самостоятельную конфигурацию Quickshell. Спасибо автору MacShell за отличную основу.

Проект распространяется под лицензией [MIT](LICENSE). Исходный код MacShell также распространяется под MIT,
поэтому уведомление об авторских правах Rickky сохранено в `LICENSE`.
