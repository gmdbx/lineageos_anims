#!/system/bin/sh
cd "${0%/*}" || exit 1
fail() { echo "$*" >&2; exit 1; }
[ ! -f disable ] && [ ! -f remove ] && [ ! -f update ] || fail "Включи модуль и перезагрузи телефон."
case "$1" in
    status)
        if [ -f profile ]; then cat profile; else echo unknown; fi
        if [ -f status.log ]; then tail -n 16 status.log; fi
        ;;
    smooth|snap|stock)
        sh "$PWD/apply.sh" "$1"
        result=$?
        tail -n 16 status.log
        exit "$result"
        ;;
    restart)
        [ "$(am get-current-user)" = 0 ] || fail "Перезапуск доступен только владельцу телефона."
        home=$(cmd package resolve-activity --brief --user 0 -a android.intent.action.MAIN -c android.intent.category.HOME | tail -n 1)
        case "$home" in
            com.android.launcher3/?*) ;;
            *) fail "Выбери Launcher3 домашним экраном по умолчанию." ;;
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
