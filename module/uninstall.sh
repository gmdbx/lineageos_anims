#!/system/bin/sh
MODDIR=${0%/*}
[ "$(getprop sys.boot_completed)" = 1 ] && sh "$MODDIR/apply.sh" remove
exit 0
