#!/system/bin/sh
# Runs synchronously after the manager's mount stage, before package scanning.
# Only add one missing, code-free APK. Never replace an existing entry.
umask 022
cd "${0%/*}" || exit 0
exec >mount.log 2>&1
finish() { echo "Mount: $*"; exit 0; }
[ ! -e disable ] && [ ! -e remove ] && [ ! -e skip_mount ] || finish skipped
[ "$(getprop sys.boot_completed)" != 1 ] || finish late
[ "$(getprop ro.build.version.sdk)" = 37 ] || finish unsupported
file=LineageMotion17.apk
target=$(readlink -f /product/overlay) || finish no_directory
case "$target" in
    /product/overlay|/system/product/overlay) ;;
    *) finish unexpected_directory ;;
esac
[ -d "$target" ] || finish no_directory
[ ! -e "$target/$file" ] && [ ! -L "$target/$file" ] || finish present
if [ -d product/overlay ]; then
    src=$(readlink -f product/overlay) || finish no_source
else
    src=$(readlink -f system/product/overlay) || finish no_source
fi
case "$src" in
    /data/adb/modules/lineage_motion17/product/overlay|/data/adb/modules/lineage_motion17/system/product/overlay) ;;
    *) finish unexpected_source ;;
esac
[ -s "$src/$file" ] && [ -f "$src/$file" ] && [ ! -L "$src/$file" ] || finish no_apk
[ "$(ls -A1 "$src")" = "$file" ] || finish extra_files
# Avoid stacking on another mount or hiding nested bind mounts.
[ -r /proc/self/mountinfo ] || finish no_mountinfo
awk -v d="$target" '$5 == d || index($5, d "/") == 1 {found=1} END {exit found ? 1 : 0}' /proc/self/mountinfo || finish busy
grep -qw overlay /proc/filesystems || finish no_overlayfs
entries=$(ls -A1 "$target") || finish unreadable
before=$(printf '%s\n' "$entries" | sort)
# Original resources always win. Both layers are read-only, with no upperdir.
mount -t overlay -o "ro,nodev,nosuid,noexec,lowerdir=$target:$src" overlay "$target" || finish failed
after=$(ls -A1 "$target" | grep -Fxv "$file" | sort)
if [ "$before" = "$after" ] && cmp -s "$src/$file" "$target/$file"; then
    finish readonly
fi
# Only undo the mount just created here, without forced or lazy unmount.
umount "$target" || finish rollback_failed
finish rolled_back
