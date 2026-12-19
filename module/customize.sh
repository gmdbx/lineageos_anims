[ -n "$KSU" ] || abort "Use KernelSU Manager"
[ "$(getprop ro.build.version.sdk)" = 37 ] || abort "Android 17 (API 37) required"
pm path --user 0 com.android.launcher3 | grep -q '^package:' || abort "Launcher3 missing"
[ -s "$MODPATH/system/product/overlay/LineageMotion17.apk" ] || abort "Opening overlay missing"
ui_print "Opening: manager mount or read-only OverlayFS. Full reboot required."
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/motion.dex" 0 0 0444
for script in post-mount service action apply uninstall control; do
    set_perm "$MODPATH/$script.sh" 0 0 0755
done
ui_print "Frame sync requires the separate Lineage Motion Fix APK in LSPosed (Launcher3 only)."
ui_print "Lineage Motion • reboot to enable WebUI"
ui_print "WebUI: status and Launcher3 restart. Action: reapply."
