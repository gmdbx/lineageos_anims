#!/system/bin/sh
MODDIR=${0%/*}
sh "$MODDIR/apply.sh" next
result=$?
cat "$MODDIR/status.log"
exit "$result"
