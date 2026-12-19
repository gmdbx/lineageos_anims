# The effective resources are authoritative even if pm path is unavailable.
rro=io.github.gmdbx.lineagemotion.launcher
target_pkg=com.android.launcher3
curves_active() {
    for curve in app_open_x emphasized_interpolator; do
        resolved=$(cmd overlay lookup --user 0 "$target_pkg" "$target_pkg:interpolator/$curve" </dev/null 2>&1) || return 2
        case "$resolved" in
            res/interpolator/lineage_motion_open.xml|*" -> res/interpolator/lineage_motion_open.xml") ;;
            *) return 1 ;;
        esac
    done
}
registered() {
    # Query the overlay service directly. Some builds add diagnostics to pm output.
    listing=$(cmd overlay list --user 0 "$target_pkg" </dev/null 2>/dev/null)
    printf '%s\n' "$listing" | awk -v id="$rro" '$NF == id {ok=1} END {exit !ok}' && return 0
    apk=$(pm path --user 0 "$rro" </dev/null 2>/dev/null)
    printf '%s\n' "$apk" | tr -d '\r' | grep -Eq '^package:/(system/)?product/overlay/([^/]+/)?[^/]+\.apk$'
}
opening_state() {
    curves_active
    rc=$?
    if [ "$rc" = 0 ]; then
        echo active
    elif registered; then
        if [ "$rc" = 2 ]; then echo unknown; else echo inactive; fi
    elif [ -s /product/overlay/LineageMotion17.apk ] || [ -s /system/product/overlay/LineageMotion17.apk ]; then
        echo unregistered
    elif [ -f mount.log ] && grep -q '^Mount: \(readonly\|present\)$' mount.log; then
        echo invisible
    elif [ -f mount.log ] && grep -q '^Mount: \(no_overlayfs\|failed\|busy\|rolled_back\)$' mount.log; then
        echo mount_failed
    else
        echo missing
    fi
}
disable_opening() {
    result=$(cmd overlay disable --user 0 "$rro" </dev/null 2>&1) || { echo "Disable opening failed: $result"; return 1; }
}
apply_opening() {
    state=$(opening_state)
    case "$state" in
        active) echo "Opening: both interpolators verified"; return ;;
        inactive|unknown) ;;
        *) echo "Opening: $state. See mount log."; return ;;
    esac
    result=$(cmd overlay enable --user 0 "$rro" </dev/null 2>&1)
    for delay in 1 1 2; do
        sleep "$delay"
        if curves_active; then
            echo "Opening: both interpolators verified"
            return
        fi
    done
    echo "Opening: verification failed ($curve). $resolved"
    cmd_state=$(cmd overlay list --user 0 "$target_pkg" </dev/null 2>/dev/null | awk -v id="$rro" '$NF == id {print $0}')
    echo "Overlay manager: ${cmd_state:-not listed}"
    echo "Disabling unverified overlay. $result"
    disable_opening
}
