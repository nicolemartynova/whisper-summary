# Подключение собственного Hermes

## Если Hermes уже установлен

1. Убедитесь, что он отвечает через свой настроенный провайдер модели.
2. В его `~/.hermes/.env` включите API. На существующей установке отредактируйте существующие значения, не добавляйте дубликаты:

```dotenv
API_SERVER_ENABLED=true
API_SERVER_HOST=127.0.0.1
API_SERVER_PORT=8642
API_SERVER_MODEL_NAME=hermes-agent
API_SERVER_KEY=REPLACE_WITH_YOUR_RANDOM_SECRET
```

Сгенерируйте свой ключ, например `openssl rand -hex 32`. Значение выше — заглушка. Не размещайте настоящий ключ в GitHub. Перезапустите работающий Hermes gateway. Настройте инструменты API через `hermes tools`; для текстовых конспектов дополнительные инструменты не нужны.

3. Настройте HTTPS-прокси к `127.0.0.1:8642`. Пример отдельного блока Caddy (замените домен; добавьте в существующую конфигурацию, не удаляя другие сайты):

```caddyfile
notes.example.org {
    @notes {
        method POST
        path /whisper-summary/v1/chat/completions
    }
    handle @notes {
        uri strip_prefix /whisper-summary
        reverse_proxy 127.0.0.1:8642
    }
    handle {
        respond 404
    }
}
```

4. Проверьте запрос без ключа: ожидается 401. Затем запрос с ключом и синтетическим текстом: ожидается непустой `choices[0].message.content`. Наконец, проверьте из приложения на iPhone через мобильную сеть с выключенным Mac.
5. Введите в приложении базовый адрес `https://notes.example.org/whisper-summary` и ключ. Один и тот же личный сервер может обслуживать ваши Mac и iPhone.

Публичный пример VPS приведён в `HERMES-SERVER.txt`. Команды зависят от установленной версии Hermes; перед изменением существующей установки проверьте `hermes --version` и `hermes gateway --help`. Совместимость с произвольной будущей версией сервера не гарантируется.

## Формат запроса приложения

```http
POST /whisper-summary/v1/chat/completions
Authorization: Bearer YOUR_SERVER_KEY
Content-Type: application/json
```

```json
{"model":"hermes-agent","stream":false,"messages":[{"role":"system","content":"Сохрани факты."},{"role":"user","content":"Выдели задачи.\n\nРасшифровка:\nВ пятницу отправлю макет."}]}
```

Успешный ответ:

```json
{"choices":[{"message":{"content":"Отправить макет в пятницу."}}]}
```

Это схема API, фактический системный промпт и Humanizer формируются приложением. Имя `hermes-agent` обозначает агентский endpoint, а реальную модель выбирает сервер.

## Диагностика

- 401: неправильный или отсутствующий ключ; после смены ключа перезапустите gateway и обновите его на обоих устройствах.
- 502: Caddy не может подключиться к Hermes.
- Ошибка TLS: проверьте домен, сертификат и DNS.
- Тайм-аут: попробуйте короткую запись и проверьте доступность провайдера модели.
- GET в браузере возвращает 404: это нормально для данного прокси, проверять нужно POST.
- На Mac запрос идёт не на указанный сервер: проверьте наличие старого исполняемого адаптера `~/Library/Application Scripts/<Bundle ID>/WhisperSummaryHermes`. Переместите его в резервную папку вне Application Scripts и перезапустите приложение, чтобы использовать HTTPS. Удалять установленный Hermes не требуется.

## Официальные материалы

Проверено 27 ноября 2026 года: [API Hermes](https://hermes-agent.nousresearch.com/docs/user-guide/features/api-server). Установка: [Hermes](https://hermes-agent.nousresearch.com/docs/getting-started/installation). HTTPS: [Caddy](https://caddyserver.com/docs/automatic-https).
