# telepath

неофициальный клиент telegram для ios на основе [telegram-ios](https://github.com/TelegramMessenger/Telegram-iOS).

## что добавляет telepath

все настройки собраны в разделе «настройки → telepath».

- **id в профиле.** у пользователей, ботов, групп и каналов показывается id в формате bot api (каналы с префиксом `-100`). скопировать можно долгим нажатием.
- **секунды во времени сообщений.**
- **дата оригинала у пересланных.** в контекстном меню пересланного сообщения видно, когда был написан оригинал.
- **дата вступления участников** в списках участников групп и каналов.
- **расширенный редактор темы** («настройки → оформление»):
  - меняет любой цвет темы, с поиском и превью;
  - палитра заменяет цвет сразу везде;
  - есть отмена, импорт и экспорт `.tgios-theme`.
- **ссылки `tp://`.** работают так же, как `tg://`, но не пересекаются с официальным клиентом.

интерфейс telepath переведён на русский и английский: язык выбирается по языку приложения. строки лежат в `submodules/TelegramPresentationData/Sources/TelepathStrings.swift`.

## сборка

ipa собирает github actions (`.github/workflows/telepath.yml`) на каждый пуш в `main`.

- **номер билда** — порядковый: количество релизов + 1.
- **готовая сборка** публикуется в [releases](../../releases) как `build-N`.
- **кэш bazel** переиспользуется между сборками, поэтому повторные билды быстрые. запуск вручную с `clean_build` собирает всё с нуля.

нужны секреты репозитория `TELEPATH_API_ID` и `TELEPATH_API_HASH` с [my.telegram.org](https://my.telegram.org).

сборка самоподписанная, поэтому перед установкой ipa надо переподписать (sideloadly, altstore и т.п.).

## где что лежит

| что | где |
|---|---|
| настройки telepath | `submodules/TelegramUIPreferences/Sources/TelepathSettings.swift`, `submodules/SettingsUI/Sources/TelepathSettingsController.swift` |
| строки | `submodules/TelegramPresentationData/Sources/TelepathStrings.swift` |
| редактор темы | `submodules/SettingsUI/Sources/Themes/AdvancedThemeEditorController.swift` |
| конфигурация сборки | `build-system/telepath-configuration.json` |
| кэш ci | `build-system/Make/TelepathCache.py` |

правки telepath в коде telegram помечены комментарием `Telepath:`. так их проще найти при обновлении с апстрима.

`CLAUDE.md`, `AGENTS.md` и `docs/` пришли из апстрима и описывают устройство кода telegram.

## лицензия

GPL v2, как у telegram-ios.
