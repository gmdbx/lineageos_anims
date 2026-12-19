#!/system/bin/sh
cd "${0%/*}" || exit 1
fail() { echo "$*" >&2; exit 1; }
[ ! -f disable ] && [ ! -f remove ] && [ ! -f update ] || fail "Включи модуль и перезагрузи телефон."
. ./home.sh
case "$1" in
    frames)
        # Read only aggregated Launcher3 counters. Never reset system stats.
        dumpsys gfxinfo com.android.launcher3 </dev/null 2>/dev/null |
            sed -n -e 's/^[[:space:]]*Stats since: *\([0-9][0-9]*\).*/since=\1/p' \
              -e 's/^[[:space:]]*Total frames rendered: *\([0-9][0-9]*\).*/total=\1/p' \
              -e 's/^[[:space:]]*Janky frames: *\([0-9][0-9]*\).*/jank=\1/p'
        ;;
    settings)
        am start --user 0 -a android.settings.HOME_SETTINGS
        ;;
    status)
        home=$(resolve_home)
        echo "${home:-unknown}"
        if [ -f profile ]; then cat profile; else echo unknown; fi
        if [ -f status.log ]; then tail -n 16 status.log; fi
        ;;
    flow|smooth|snap|stock)
        sh "$PWD/apply.sh" "$1"
        result=$?
        tail -n 16 status.log
        exit "$result"
        ;;
    restart)
        [ "$(am get-current-user)" = 0 ] || fail "Перезапуск доступен только владельцу телефона."
        home=$(resolve_home) || fail "Android не сообщил домашний экран. Проверь выбор в настройках."
        case "$home" in
            com.android.launcher3/?*) ;;
            *) fail "Сейчас выбран ${home%/*}. Для перезапуска выбери штатный Launcher3." ;;
        esac
        # -S stops only the explicitly resolved HOME package before launching it.
        result=$(am start -W -S --user 0 -a android.intent.action.MAIN -c android.intent.category.HOME -n "$home" 2>&1) || fail "$result"
        case "$result" in
            *"Status: ok"*) echo "Launcher3 запущен." ;;
            *) fail "Не удалось подтвердить запуск. $result" ;;
        esac
        ;;
    *) fail "Неизвестная команда." ;;
esac
