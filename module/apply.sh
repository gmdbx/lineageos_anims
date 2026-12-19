#!/system/bin/sh
cd "${0%/*}" || exit 1
exec >status.log 2>&1
pkg=com.android.launcher3
overlay=com.android.shell:LineageMotion17
run_motion() {
    CLASSPATH="$PWD/motion.dex" /system/bin/app_process /system/bin Motion "$@"
}
lookup() {
    cmd overlay lookup --user 0 "$pkg" "$pkg:$1"
}
remove_motion() {
    run_motion remove || cmd overlay disable --user 0 "$overlay"
}
fail() { echo "ERROR: $*"; exit 1; }
profile=smooth
if [ -f profile ]; then profile=$(cat profile); fi
case "$1" in
    smooth|snap|stock) profile=$1 ;;
    next)
        case "$profile" in
            smooth) profile=snap ;;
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
home=$(cmd package resolve-activity --brief --user 0 -a android.intent.action.MAIN -c android.intent.category.HOME | tail -n 1)
case "$home" in
    "$pkg"/*) ;;
    *) fail "Set Launcher3 as default home for user 0 and reboot" ;;
esac
case "$profile" in
    smooth)
        scale=0.91; x=340; y=310; z=365; xyD=0.89; zD=0.94
        folder=285; drawer=440; close=340; page=520; dismiss=650 ;;
    snap)
        scale=0.94; x=625; y=575; z=680; xyD=0.85; zD=0.91
        folder=225; drawer=320; close=255; page=390; dismiss=1050 ;;
    *) fail "Invalid profile" ;;
esac

set --
available() {
    v=$(lookup "$1" 2>/dev/null) || return 1
    case "$v" in ''|*[!0-9.]*) return 1 ;; esac
}
for pair in dimen/workspace_content_scale=$scale \
    dimen/swipe_up_rect_x_stiffness=$x dimen/swipe_up_rect_y_stiffness=$y \
    dimen/swipe_up_rect_scale_stiffness_v2=$z \
    dimen/swipe_up_rect_x_damping_ratio=$xyD dimen/swipe_up_rect_y_damping_ratio=$xyD \
    dimen/swipe_up_rect_scale_damping_ratio_v2=$zD; do
    available "${pair%=*}" || fail "Missing or incompatible: ${pair%=*}"
    set -- "$@" "$pair"
done
for pair in integer/config_materialFolderExpandDuration=$folder \
    integer/config_allAppsOpenDuration=$drawer integer/config_allAppsCloseDuration=$close \
    integer/config_pageSnapAnimationDuration=$page \
    dimen/widget_x_stiffness=$x dimen/widget_y_stiffness=$y dimen/widget_rect_scale_stiffness=$z \
    dimen/dismiss_task_trans_y_stiffness=$dismiss dimen/expressive_dismiss_task_trans_y_stiffness=$dismiss; do
    if available "${pair%=*}"; then set -- "$@" "$pair"; else echo "Skipped ${pair%=*}"; fi
done
run_motion "$@" || fail "Overlay transaction failed"
sleep 1
for pair do
    key=${pair%=*}
    got=$(lookup "$key")
    if [ "$got" != "${pair#*=}" ] && [ "$got" != "${pair#*=}.0" ]; then
        echo "Verification failed: $key = $got"
        if remove_motion; then echo stock >profile; echo "Rolled back"; else echo "Disable module and reboot"; fi
        exit 1
    fi
done
echo "$profile" >profile
echo "OK: $# resources verified, workspace scale $scale"
