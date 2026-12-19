#!/system/bin/sh
MODDIR=${0%/*}
for i in $(seq 1 120); do
    if [ "$(getprop sys.boot_completed)" = 1 ]; then
        sleep 4
        [ -f "$MODDIR/disable" ] || sh "$MODDIR/apply.sh" boot
        exit $?
    fi
    sleep 2
done
echo 'Boot timeout' > "$MODDIR/status.log"
