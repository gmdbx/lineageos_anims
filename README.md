# Lineage Motion 17

[Скачать ZIP для KernelSU](https://github.com/gmdbx/lineageos_anims/raw/refs/heads/main/LineageMotion17-v1.0.0-beta1.zip) · **v1.0.0-beta1** · Android 17 (API 37)

Модуль меняет масштаб рабочего стола при запуске приложения и движение окна при возврате к иконке. Для этого он подставляет новые значения в штатные анимации Quickstep. Глобальные настройки скорости Android и APK лаунчера остаются без изменений. Устанавливать Zygisk, LSPosed или metamodule для монтирования разделов не требуется.

**Статус беты.** Сборка и сценарии управления проверены на компьютере с имитацией команд Android. На телефоне тестов пока не было. Совместимость с конкретной прошивкой и визуальный результат требуют проверки. Время раскрытия окна из иконки и алгоритм обработки жестов остаются штатными. Анимации OriginOS, HyperOS и ColorOS служат ориентиром.

## Установка

1. Выбери штатный Launcher3 (com.android.launcher3) основным лаунчером владельца устройства. Включи жестовую навигацию для проверки возврата к иконке.
2. Скачай ZIP по ссылке выше. Кнопка GitHub «Download ZIP» упаковывает весь проект и для установки не подходит.
3. Открой KernelSU Manager → Модули → Установить, выбери ZIP и перезагрузи телефон.
4. После полной загрузки подожди несколько секунд. Запусти приложение с рабочего стола и смахни от нижнего края домой. Проверь также папку и список приложений.

## Профили

При первой загрузке действует Smooth. Кнопка «Действие» (Action) переключает Smooth → Snap → Stock → Smooth и сохраняет выбор. При применении лаунчер может ненадолго перезагрузиться.

| Профиль | Рабочий стол при запуске | Возврат к иконке | Папки | Список приложений, открытие / закрытие |
| --- | --- | --- | --- | --- |
| Smooth | 91% | мягкий, с плавным замедлением | 285 мс | 440 / 340 мс |
| Snap | 94% | быстрее, с более выраженной пружиной | 225 мс | 320 / 255 мс |
| Stock | штатный | штатный | штатные | штатные |

Если ресурсы доступны, меняются также длительность доводки страницы, жёсткость возврата к виджету и вертикального смахивания карточек недавних приложений. Флаги прошивки и скорость жеста влияют на то, какие параметры лаунчер использует.

## Проверка и откат

Из терминала с root выполни:

```sh
cat /data/adb/modules/lineage_motion17/status.log
cmd overlay lookup --user 0 com.android.launcher3 com.android.launcher3:dimen/workspace_content_scale
```

OK означает, что система возвращает заданные значения. Skipped обозначает пропущенный дополнительный ресурс. При отсутствии обязательного ресурса модуль останавливается до записи. Если проверка после применения не прошла, скрипт пытается снять свой оверлей. Ограничения SELinux, недоступные системные API и переименованные ресурсы могут помешать работе. Для диагностики приложи status.log и номер сборки LineageOS.

Для полного отката отключи или удали модуль в KernelSU и перезагрузи устройство. LineageOS очищает временные оверлеи com.android.shell при запуске. Модуль создаёт только com.android.shell:LineageMotion17 и включает его для пользователя 0.

## Сборка и тест

Linux, Java 21, curl, sha256sum и Python 3. Скрипт загружает ECJ и D8, сверяет SHA-256 и создаёт установочный ZIP в корне проекта.

```sh
sh tests/check.sh
sh build.sh
```

SHA-256 опубликованного ZIP — `267da6f8139ba685b98ae5e3e19d30159c3d9068503b6e0021858f52ef393d81`.

## Исходники платформы

- [Масштаб при открытии и возврат на домашний экран](https://github.com/LineageOS/android_packages_apps_Launcher3/blob/lineage-24.0/quickstep/src/com/android/launcher3/QuickstepTransitionManager.java)
- [Физика окна RectFSpringAnim](https://github.com/LineageOS/android_packages_apps_Launcher3/blob/lineage-24.0/quickstep/src/com/android/quickstep/util/RectFSpringAnim.java)
- [Ресурсы Launcher3](https://github.com/LineageOS/android_packages_apps_Launcher3/blob/lineage-24.0/res/values/config.xml)
- [FabricatedOverlay и поддержка float](https://github.com/LineageOS/android_frameworks_base/blob/lineage-24.0/core/java/android/content/om/FabricatedOverlay.java)
