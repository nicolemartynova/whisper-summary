# Whisper Summary — голосовые заметки на Mac и iPhone

Запишите голос или импортируйте аудио/видео. Приложение распознает речь локально с Whisper, сохранит текст и по вашей команде отправит его вашему Hermes для конспекта или поиска ответов по записям. Telegram-бот для этого не требуется.

**Для Mac доступен готовый DMG:** macOS 15+, Apple Silicon и Intel. [Скачать DMG](https://github.com/nicolemartynova/whisper-summary/releases/download/v0.1.1-macos/WhisperSummary-0.1.1-macOS-universal.dmg) · [Установка без Xcode](docs/MAC-DMG.md). Эта версия имеет ad-hoc подпись, не нотарифицирована Apple и работает без iCloud.

Для iPhone и сборок с iCloud доступны исходники. Проверки описаны в `docs/VALIDATION.md`.

[Скачать полный архив с моделью](https://github.com/nicolemartynova/whisper-summary/releases/download/v0.1.0-source/WhisperSummary-source-full.zip) · [Подробная инструкция для Mac](docs/MAC-USER-GUIDE.md)

## Что нужно

- Mac с Xcode и поддержкой SDK macOS 15 / iOS 18 (пакет проверяется с Xcode 26.6).
- macOS 15+ для приложения на Mac; iOS 18+ для iPhone. Watch — дополнительная функция, watchOS 11+.
- Свой Hermes с работающей моделью, HTTPS-адресом API и ключом доступа — только для AI-функций.
- Для самостоятельной сборки с iCloud: Apple Developer Program, свой Bundle ID и контейнер CloudKit. Для локальной библиотеки можно собрать без CloudKit, см. ниже.

## Быстрый старт: приложение уже установлено

1. Разрешите доступ к микрофону. Запишите короткую фразу и дождитесь расшифровки.
2. Откройте шестерёнку → **«Свой сервер Hermes · по желанию»**.
3. Введите базовый адрес, например `https://notes.example.org/whisper-summary`, и ключ **вашего** сервера. Не добавляйте `/v1` или `/chat/completions` к базовому адресу. Ключ вводится без слова `Bearer`.
4. Нажмите **«Готово»**. Откройте запись, выберите поручение и нажмите **«Отправить в Hermes»**. Ответ появится в конспекте.
5. Повторите настройку на втором устройстве: ключ не синхронизируется. Если меняете адрес, введите ключ заново.
6. Для общей библиотеки войдите в один Аккаунт Apple на Mac и iPhone и включите синхронизацию в приложении на обоих устройствах. Самостоятельные сборки должны использовать один контейнер CloudKit.

Для работы iPhone при выключенном Mac используйте Hermes на постоянно работающем сервере. Без Hermes остаются запись, импорт, расшифровка и текстовый поиск.

## Установка из исходников

Распакуйте **полный архив** в обычную папку. Нужны Python 3 и Xcode; запускайте команды из папки `WhisperSummary`.

### С синхронизацией iCloud

Выполните, подставив свой Team ID и уникальный Bundle ID:

```sh
python3 scripts/configure.py --team YOURTEAMID --bundle com.yourname.WhisperSummary
open App/WhisperSummary.xcodeproj
```

В Xcode → Signing & Capabilities проверьте свою Team у трёх targets. Зарегистрируйте контейнер `iCloud.com.yourname.WhisperSummary` и включите его у Mac и Phone. Используйте одинаковые идентификаторы и окружение CloudKit на обоих устройствах. Автоматическая подпись должна создать подходящие provisioning profiles. При публикации перенесите схему CloudKit в Production через CloudKit Console.

### Без iCloud

На свежей распакованной копии выполните:

```sh
python3 scripts/configure.py --bundle com.yourname.WhisperSummary --local-only
open App/WhisperSummary.xcodeproj
```

Для iPhone выберите свою Team в Xcode. Personal Team имеет ограничения подписи и возможностей; Xcode покажет доступный способ установки. Локальная сборка отключает CloudKit и предложение синхронизации. Библиотеки Mac и iPhone будут отдельными.

### Запуск

- **Mac:** схема `WhisperSummaryMac` → My Mac → Run.
- **iPhone:** подключите телефон к Mac, подтвердите доверие, включите Developer Mode при запросе Xcode. Схема `WhisperSummaryPhone` → свой iPhone → Run. Для встроенного Watch target также проверьте Team.
- Затем подключите свой HTTPS-сервер по инструкции выше. XcodeGen не нужен: `.xcodeproj` уже включён.

Произвольный `.ipa` из GitHub нельзя считать универсальной установкой на любой iPhone. Для пользователей без Xcode издателю нужно отдельно организовать TestFlight / App Store. Для Mac удобен подписанный и нотарифицированный релиз. Текущий готовый DMG использует ad-hoc подпись; нотарифицированного релиза и TestFlight пока нет.

## Свой Hermes

Если Hermes уже работает как Telegram-бот, включите у него API и HTTPS: токен Telegram-бота в приложение вводить не нужно. Клиенту нужен отдельный **API_SERVER_KEY**. API-ключ провайдера модели остаётся на сервере.

[Подключение и диагностика](docs/HERMES.md) · [Развёртывание нового VPS](docs/HERMES-SERVER.txt) · [Техническое устройство](docs/ARCHITECTURE.md) · [Подготовка GitHub-релиза](docs/PUBLISHING.md).

При отправке поручения текст поступает в Hermes и к его провайдеру модели. Аудио не отправляется через API Hermes; при включённом iCloud аудио и записи синхронизируются через Apple. Локальное распознавание не требует ключа OpenAI.

Код приложения опубликован под [MIT](LICENSE). Сторонние лицензии сохранены в `App/Resources/*LICENSE*`.
