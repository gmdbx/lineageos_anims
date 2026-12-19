#!/system/bin/sh
cd "${0%/*}" || exit 1
exec >status.log 2>&1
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
        if [ "$key" = dimen/max_depth_blur_radius_enhanced ]; then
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
profile=smooth
if [ -f profile ]; then profile=$(cat profile); fi
case "$1" in
    flow|smooth|snap|stock) profile=$1 ;;
    next)
        case "$profile" in
            smooth) profile=flow ;;
            flow) profile=snap ;;
            snap) profile=stock ;;
            *) profile=smooth ;;
        esac ;;
    remove) profile=stock ;;
    boot) ;;
    *) fail "Unknown command" ;;
esac
echo "Lineage Motion • $profile"
if [ "$profile" = stock ]; then
    if [ "$1" != boot ]; then
        remove_motion || fail "Reboot with module disabled"
        echo stock >profile
    fi
    echo "Stock resources"
    exit 0
fi
[ "$(getprop ro.build.version.sdk)" = 37 ] || fail "Requires Android 17"
# The overlay always targets Launcher3, independent of the selected HOME app.
. ./home.sh
home=$(resolve_home)
echo "HOME: ${home:-unknown}"
case "$profile" in
    flow)
        scale=0.97; x=365; y=365; z=365; xyD=1; zD=1
        folder=260; drawer=480; close=360; page=600; dismiss=760 ;;
    smooth)
        scale=0.91; x=340; y=310; z=365; xyD=0.89; zD=0.94
        folder=285; drawer=440; close=340; page=520; dismiss=650 ;;
    snap)
        scale=0.94; x=625; y=575; z=680; xyD=0.85; zD=0.91
        folder=225; drawer=320; close=255; page=390; dismiss=1050 ;;
    *) fail "Invalid profile" ;;
esac

set --
for pair in dimen/workspace_content_scale=$scale \
    dimen/swipe_up_rect_x_stiffness=$x dimen/swipe_up_rect_y_stiffness=$y \
    dimen/swipe_up_rect_scale_stiffness_v2=$z \
    dimen/swipe_up_rect_x_damping_ratio=$xyD dimen/swipe_up_rect_y_damping_ratio=$xyD \
    dimen/swipe_up_rect_scale_damping_ratio_v2=$zD; do
    read_resource "${pair%=*}" "" || fail "Required resource unavailable: ${pair%=*}"
    set -- "$@" "$pair"
done
for pair in integer/config_materialFolderExpandDuration=$folder \
    integer/config_allAppsOpenDuration=$drawer integer/config_allAppsCloseDuration=$close \
    integer/config_pageSnapAnimationDuration=$page \
    dimen/widget_x_stiffness=$x dimen/widget_y_stiffness=$y dimen/widget_rect_scale_stiffness=$z \
    dimen/dismiss_task_trans_y_stiffness=$dismiss dimen/expressive_dismiss_task_trans_y_stiffness=$dismiss; do
    if read_resource "${pair%=*}" ""; then set -- "$@" "$pair"; else echo "Skipped ${pair%=*}"; fi
done
if [ "$profile" = flow ]; then
    for extra in dimen/swipe_up_min_velocity_x_px_per_s dimen/swipe_up_min_velocity_y_px_per_s dimen/max_depth_blur_radius_enhanced; do
        if read_resource "$extra" ""; then
            set -- "$@" "$extra=0"
            echo "Flow: $extra=0"
        else
            echo "Skipped $extra"
        fi
    done
fi
run_motion "$@" || fail "Overlay transaction failed"
sleep 1
for pair do
    if ! read_resource "${pair%=*}" "${pair#*=}"; then
        echo "Verification failed: ${pair%=*}"
        if remove_motion; then
            echo stock >profile
            echo "Rolled back"
        else
            echo unknown >profile
            echo "Rollback failed. Disable module and reboot."
        fi
        exit 1
    fi
done
echo "$profile" >profile
echo "OK: $# resources verified, workspace scale $scale"
