#!/system/bin/sh
cd "${0%/*}" || exit 1
exec >status.log 2>&1
. ./opening.sh
pkg=com.android.launcher3
overlay=com.android.shell:LineageMotion17
run_motion() {
    CLASSPATH="$PWD/motion.dex" /system/bin/app_process /system/bin Motion "$@"
}
# Binder forwards stdin, stdout and stderr to system_server. Never pass
# private /data/adb descriptors to it, including on post-commit reads.
# Keep the retry budget shared across keys so WebUI requests stay bounded.
retries=6
read_resource() {
    key=$1
    expected=$2
    attempt=1
    while :; do
        value=$(cmd overlay lookup --user 0 "$pkg" "$pkg:$key" </dev/null 2>&1)
        rc=$?
        # Android reports dimensions as e.g. 32.0dip or 0.0px.
        if [ "$key" = dimen/max_depth_blur_radius_enhanced ] || [ "$key" = dimen/max_shadow_radius ]; then
            case "$value" in
                *px|*dip|*dp) value=${value%px}; value=${value%dip}; value=${value%dp} ;;
                *) value="Unexpected dimension: $value" ;;
            esac
        fi
        case "$value" in
            ''|*[!0-9.]*|*.*.*|.*|*.) valid=no ;;
            *) valid=yes ;;
        esac
        if [ "$rc" = 0 ] && [ "$valid" = yes ]; then
            if [ -z "$expected" ] || [ "$value" = "$expected" ] || [ "$value" = "$expected.0" ]; then
                return 0
            fi
            reason="Expected $expected, got $value"
        else
            reason="Read failed (exit $rc): ${value:-empty response}"
            case "$value" in
                *"not found"*|*"failed to get the resource"*|*"bad resource name"*) break ;;
            esac
        fi
        [ "$attempt" -lt 3 ] && [ "$retries" -gt 0 ] || break
        echo "Retry $key: $reason"
        retries=$((retries - 1))
        attempt=$((attempt + 1))
        sleep 1
    done
    echo "$key: $reason"
    return 1
}
remove_motion() {
    run_motion remove && return 0
    response=$(cmd overlay disable --user 0 "$overlay" </dev/null 2>&1) && return 0
    echo "$response"
    return 1
}
fail() { echo "ERROR: $*"; exit 1; }
case "$1" in
    boot|apply) ;;
    remove)
        if [ "$(opening_state)" != missing ]; then disable_opening || echo "Reboot to remove opening overlay"; fi
        remove_motion || fail "Reboot with module disabled"
        echo "Stock resources"
        exit 0 ;;
    *) fail "Unknown command" ;;
esac
[ "$(getprop ro.build.version.sdk)" = 37 ] || fail "Requires Android 17"
. ./home.sh
. ./tuning.sh
home=$(resolve_home)
echo "HOME: ${home:-unknown}"
set --
for pair in $core; do
    read_resource "${pair%=*}" "" || fail "Required resource unavailable: ${pair%=*}"
    echo "${pair%=*}: $value -> ${pair#*=}"
    set -- "$@" "$pair"
done
for pair in $extras; do
    if read_resource "${pair%=*}" ""; then
        set -- "$@" "$pair"
    else
        echo "Skipped ${pair%=*}"
    fi
done
run_motion "$@" || fail "Overlay transaction failed"
sleep 1
for pair do
    if ! read_resource "${pair%=*}" "${pair#*=}"; then
        echo "Verification failed: ${pair%=*}"
        if remove_motion; then
            echo "Rolled back"
        else
            echo "Rollback failed. Disable module and reboot."
        fi
        exit 1
    fi
done
echo "OK: $# resources verified"
apply_opening
