# YACM — Yet another clouds manager

Flutter-приложение (только Android) для **публичных ссылок** Cloud mail.ru, Яндекс.Диска и mega.nz: списки папок, просмотр фото, стриминг видео, работа с запароленными шарами.

| | |
|---|---|
| CI | [![CI](https://github.com/oustery/yacm/actions/workflows/ci.yml/badge.svg)](https://github.com/oustery/yacm/actions/workflows/ci.yml) |
| Coverage | [![codecov](https://codecov.io/gh/oustery/yacm/branch/main/graph/badge.svg)](https://codecov.io/gh/oustery/yacm) |
| Release | [![Release](https://img.shields.io/github/v/release/oustery/yacm)](https://github.com/oustery/yacm/releases) |

## Принципы

- **Без OAuth и API-ключей.** Только публичный доступ: имитация браузерного клиента (User-Agent Android Chrome, cookies в CookieJar, Referer, `X-Requested-With`), dispatcher/shard для mail.ru, JSON-RPC `g.api.mega.co.nz/cs` для MEGA, `cloud-api.yandex.net/v1/disk/public/*` для Яндекс.Диска.
- **Локальное хранение.** Ссылки и кэш листингов (24 ч) — в Hive, без синхронизации. Пароли шаров — только в памяти или `flutter_secure_storage` (toggle «Запомнить»).
- **Без офлайн-скачивания** (MVP): только стриминг видео с Range-докачкой чанками и просмотр фото.
- **Фоновая работа:** Foreground Service с уведомлением (название файла + кнопка «Стоп») на Android 14+ (`FOREGROUND_SERVICE_DATA_SYNC`, `POST_NOTIFICATIONS`).

## Установка APK (без сборки на своём компьютере)

1. Откройте вкладку [Actions](https://github.com/oustery/yacm/actions).
2. Выберите последний зелёный запуск **CI**.
3. Внизу страницы, в секции **Artifacts**, скачайте `apk-release`.
4. Внутри — `yacm-v*-arm64-v8a.apk` (современные устройства), `yacm-v*-armeabi-v7a.apk` (старые) или `yacm-v*-universal.apk`, плюс файлы `.sha256`.
5. Установите APK на устройство (разрешите установку из неизвестных источников).

Готовые релизы — в [Releases](https://github.com/oustery/yacm/releases): тег `vX.Y.Z` автоматически создаёт Release с тремя подписанными APK + SHA256 (`git tag v1.0.0 && git push origin v1.0.0`).

## Подпись APK: CI генерирует сам

Заранее готовые secrets **не требуются**:

- если заданы `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`, `ANDROID_STORE_PASSWORD` — CI декодирует keystore и подписывает;
- иначе CI **генерирует** `release.jks` (`keytool -genkeypair -alias yacm -storepass android -keypass android -dname "CN=YACM, OU=YACM, O=YACM"`), подписывает и выкладывает `release.jks` + `key.properties` в артефакт `signing-keystore` **только этого запуска**; SHA-1/SHA-256 fingerprint пишется в job summary вместе с инструкцией, как сохранить keystore в secrets для стабильной подписи следующих релизов.

Шаблон — в `android/key.properties.template`; готовые файлы в git не попадают (`.gitignore`: `key.properties`, `*.jks`).

## Возможности MVP

- Добавление/удаление/переименование ссылок, валидация через `LinkClassifier` (mega.nz, disk.yandex.ru/yadi.sk/disk.yandex.com, cloud.mail.ru).
- Листинг папок: пагинация `limit=100`/`offset`, навигация по подпапкам, кэш 24 ч, статусы «gone» (400/404/410) пропускаются без повторных запросов до истечения кэша.
- Фото: превью `cached_network_image`, fullscreen `photo_view` (pinch-zoom).
- Видео: стриминг по Range без полной загрузки; `video_player`+`chewie`, avi/mkv/wmv/mpg — через `flutter_vlc_player`.
- MEGA: локальный прокси `127.0.0.1` расшифровывает поток на лету (AES-128-CTR, chunk-решётка 128К…1М, ключи и имена расшифровываются локально).
- Запароленные шары: диалог ввода + «Запомнить» → `flutter_secure_storage`. MEGA `#P!`-ссылки расшифровываются локально через PBKDF2-HMAC-SHA512(100000), пароль никуда не отправляется. Для mail.ru используется `pin/exchange` + `&pin=`.

## Ограничения

- Запароленные шары **Яндекс.Диска** через публичный cloud-api недоступны (нужна браузерная сессия с cookies) — MVP показывает понятную ошибку.
- Превью для MEGA-файлов не предусмотрены протоколом без дополнительных запросов — вместо превью иконка.

## Сборка и разработка

```bash
flutter pub get
dart format .
flutter analyze          # 0 issues
flutter test --coverage  # суммарный line coverage >= 80%
flutter build apk --release --split-per-abi   # arm64-v8a + armeabi-v7a + universal
```

`flutter run` / `flutter build` локально не нужны: источник правды — зелёный статус CI.

## Структура

```
lib/
  core/            link_classifier, public_session (UA/CookieJar/RateLimiter), result, range_stream, mega_crypto
  data/providers/  cloud_provider (abstract), yandex, mailru, mega
  data/local/      links_store (Hive), listing_cache (24h + gone), secure_passwords
  domain/models/   cloud_item
  service/         playback_service (Foreground Service)
  ui/screens/      links, folder, viewer, settings
  ui/widgets/      file_card, password_dialog, player/mega_proxy_server
.github/workflows/ ci.yml (analyze_test -> build -> release -> report)
```

Лицензия — MIT.
