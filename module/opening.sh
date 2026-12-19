# Launcher3 loads two compiled interpolators in QuickstepTransitionManager.
# A fabricated file overlay cannot supply an XML asset to loadInterpolator.
rro=io.github.gmdbx.lineagemotion.launcher
opening_state() {
    apk=$(pm path --user 0 "$rro" </dev/null 2>/dev/null)
    case "$apk" in
        package:/product/overlay/LineageMotion17.apk|package:/system/product/overlay/LineageMotion17.apk) ;;
        *) echo missing; return ;;
    esac
    for curve in app_open_x emphasized_interpolator; do
        resolved=$(cmd overlay lookup --user 0 com.android.launcher3 "com.android.launcher3:interpolator/$curve" </dev/null 2>&1) || { echo unknown; return; }
        case "$resolved" in
            res/interpolator/lineage_motion_open.xml|*" -> res/interpolator/lineage_motion_open.xml") ;;
            *) echo inactive; return ;;
        esac
    done
    echo active
}
disable_opening() {
    result=$(cmd overlay disable --user 0 "$rro" </dev/null 2>&1) || { echo "Disable opening failed: $result"; return 1; }
}
apply_opening() {
    state=$(opening_state)
    case "$state" in
        active) echo "Opening: both interpolators verified"; return ;;
        missing) echo "Opening: product overlay missing. Check systemless mount and reboot."; return ;;
    esac
    result=$(cmd overlay enable --user 0 "$rro" </dev/null 2>&1)
    sleep 1
    state=$(opening_state)
    if [ "$state" = active ]; then
        echo "Opening: both interpolators verified"
    else
        echo "Opening: $state. Disabling unverified overlay. $result"
        disable_opening
    fi
}
