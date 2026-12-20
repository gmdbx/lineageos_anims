#!/system/bin/sh
cd "${0%/*}" || exit 1
fail() { echo "$*" >&2; exit 1; }
[ ! -f disable ] && [ ! -f remove ] && [ ! -f update ] || fail "Включи модуль и перезагрузи телефон."
. ./home.sh
# Expose only known state tokens for the current Launcher3 process. No raw log.
hook_status() {
    pid=$(pidof com.android.launcher3 2>/dev/null)
    case "$pid" in
        ''|*[!0-9]*) echo "hooks=unknown"; return ;;
    esac
    logcat -b main -d -v raw --pid="$pid" -s LineageMotion12:I </dev/null 2>/dev/null |
        awk '
        $1 ~ /^(home|open|handoff)[.](ready|off|used|pass|unseen)$/ {
            split($1, parts, "[.]")
            state[parts[1]]=parts[2]
            if (parts[1]=="handoff") {
                metrics=""
                gap=""
                if (NF==4 && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ && $4 ~ /^-?[0-9]+$/)
                    metrics=$2 "," $3 "," $4
            }
        }
        $1=="pulse" && $2 ~ /^[0-9]+$/ && NF==2 {gap=$2}
        $1 ~ /^retap[.](ready|off|used)$/ {
            split($1, r, "[.]")
            retap=r[2]
        }
        END {
            print "hooks=" (state["open"] ? state["open"] : "unknown") "," (state["home"] ? state["home"] : "unknown") "," (state["handoff"] ? state["handoff"] : "unknown")
            if (metrics!="") print "motion=" metrics "," gap
            if (retap!="") print "retap=" retap
        }'
}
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
        . ./tuning.sh
        pkg=com.android.launcher3
        state=active
        details=""
        for pair in $core; do
            key=${pair%=*}
            want=${pair#*=}
            got=$(cmd overlay lookup --user 0 "$pkg" "$pkg:$key" </dev/null 2>&1)
            rc=$?
            if [ "$rc" != 0 ]; then
                state=unknown
                details="Ошибка чтения $key ($rc)"
                break
            fi
            case "$got" in
                "$want"|"$want.0") ;;
                ''|*[!0-9.]*) state=unknown; details="Нет значения $key"; break ;;
                *) state=inactive; details="$key = $got, ожидалось $want"; break ;;
            esac
        done
        echo "$state"
        . ./opening.sh
        echo "opening=$(opening_state)"
        scale=$(settings get global animator_duration_scale </dev/null 2>/dev/null)
        echo "scale=${scale:-unknown}"
        hook_status
        [ -z "$details" ] || echo "$details"
        if [ -f mount.log ]; then tail -n 5 mount.log; else echo "Mount: no post-mount log"; fi
        echo "Последнее применение"

        if [ -f status.log ]; then tail -n 28 status.log; fi
        ;;
    apply)
        sh "$PWD/apply.sh" "$1"
        result=$?
        tail -n 28 status.log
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
