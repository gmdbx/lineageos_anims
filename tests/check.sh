#!/bin/sh
# Host-side simulation only. Stub Binder, Android package manager and overlay lookup.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sed 's|/system/bin/app_process|app_process|' module/apply.sh >"$tmp/apply.sh"
cp module/opening.sh module/tuning.sh module/action.sh module/home.sh module/control.sh "$tmp/"
cd "$tmp"
export PATH="$tmp:$PATH"
echo '#!/bin/sh
echo "${SDK:-37}"' >getprop
echo '#!/bin/sh
exit 0' >sleep
cat >pm <<'MOCK'
#!/bin/sh
[ "$MOUNTED" = yes ] || exit 1
echo package:/product/overlay/LineageMotion17.apk
MOCK
echo '#!/bin/sh
[ "$*" = "get global animator_duration_scale" ] || exit 1
echo 0.5' >settings
chmod +x pm settings
cat >cmd <<'MOCK'
#!/bin/sh
if [ "$1" = package ] && [ -n "$CUSTOM_HOME" ]; then printf "%b\n" "$CUSTOM_HOME"; exit; fi
if [ "$1" = package ]; then echo "${HOME_APP:-com.android.launcher3}/.Launcher"; exit; fi
case "$2" in
    list)
        [ "$5" = com.android.launcher3 ] || exit 1
        [ "$LISTED" = yes ] || exit 0
        echo "[ ] io.github.gmdbx.lineagemotion.launcher"; exit ;;
    lookup) ;;
    enable|disable)
        [ "$5" = io.github.gmdbx.lineagemotion.launcher ] || exit 1
        if [ "$2" = enable ]; then
            [ "$FAIL_OPEN" != yes ] || exit 1
            touch curves
        else rm -f curves; fi
        exit 0 ;;
    *) exit 1 ;;
esac
# A binder shell command must not inherit the module's private log file.
for fd in 0 1 2; do
    if [ "/proc/$$/fd/$fd" -ef status.log ]; then
        echo 'cmd: Failure calling service overlay: Failed transaction (2147483646)' >&2
        exit 1
    fi
done
key=${6#*:}
case "$key" in
    interpolator/*)
        if [ -f curves ] && [ "$PARTIAL" != "$key" ]; then
            echo "@1234 -> res/interpolator/lineage_motion_open.xml"
        else echo "res/$key.xml"; fi
        exit 0 ;;
esac
[ "$key" != "$MISSING" ] || exit 1
if [ "$key" = dimen/max_depth_blur_radius_enhanced ] || [ "$key" = dimen/max_shadow_radius ]; then
    if grep -q "^$key=0$" active 2>/dev/null; then echo 0.0px; else echo 32.0dip; fi
    exit 0
fi
if [ -f active ]; then
    if [ "$key" = dimen/workspace_content_scale ]; then
        case "$FAULT" in
            transient|persistent)
                if [ "$FAULT" = persistent ] || [ ! -f retried ]; then
                    touch retried
                    echo 'cmd: Failure calling service overlay: Failed transaction (2147483646)' >&2
                    exit 1
                fi ;;
            stale)
                if [ ! -f stale ]; then touch stale; echo 0.97; exit; fi ;;
            stdout) echo 'cmd: Failure calling service overlay: Failed transaction (2147483646)'; exit 0 ;;
        esac
    fi
    [ "$BAD" = yes ] && { echo 999; exit; }
    if grep -q "^$key=" active; then grep "^$key=" active | cut -d= -f2; else echo 1; fi
else echo 1; fi
MOCK
cat >app_process <<'MOCK'
#!/bin/sh
shift 2
if [ "$1" = remove ]; then rm -f active; exit; fi
[ "$REJECT" != yes ] || exit 1
printf '%s\n' "$@" >active
MOCK
chmod +x getprop sleep cmd app_process
expect_failure() {
    if env "$1" sh ./apply.sh boot; then exit 1; fi
    test ! -f active
}
expect_failure SDK=36
expect_failure MISSING=dimen/workspace_content_scale
expect_failure REJECT=yes
expect_failure BAD=yes
grep -q 'Rolled back' status.log
echo stock >profile
sh ./apply.sh boot
grep -q 'OK: 22' status.log
grep -q '^dimen/swipe_up_min_velocity_y_px_per_s=0$' active
grep -q '^dimen/swipe_up_max_velocity_y_px_per_s=900$' active
grep -q '^dimen/max_depth_blur_radius_enhanced=0$' active
grep -q '^dimen/swipe_up_rect_scale_stiffness_v2=225$' active
cp active original
sh ./action.sh
cmp active original
test "$(sh ./control.sh status | sed -n '2p')" = active
sed -i 's/stiffness_v2=225/stiffness_v2=500/' active
test "$(sh ./control.sh status | sed -n '2p')" = inactive
test "$(FAULT=stdout sh ./control.sh status | sed -n '2p')" = unknown
sh ./apply.sh remove
test ! -f active
echo 'PASS: one mode, boot, action, live checks and removal'
cat >am <<'MOCK'
#!/bin/sh
if [ "$1" = get-current-user ]; then echo "${USER_ID:-0}"; exit; fi
echo "$*" >> launches
echo "Status: ${LAUNCH_STATUS:-ok}"
MOCK
chmod +x am
for p in flow snap smooth stock next; do
    if sh ./control.sh "$p"; then exit 1; fi
done
if HOME_APP=other sh ./control.sh restart; then exit 1; fi
if USER_ID=10 sh ./control.sh restart; then exit 1; fi
if sh ./control.sh invalid; then exit 1; fi
touch disable
if sh ./control.sh restart; then exit 1; fi
rm disable
test ! -f launches
sh ./control.sh restart
grep -Fx 'start -W -S --user 0 -a android.intent.action.MAIN -c android.intent.category.HOME -n com.android.launcher3/.Launcher' launches
test "$(wc -l < launches)" = 1
if LAUNCH_STATUS=timeout sh ./control.sh restart; then exit 1; fi
echo 'PASS: WebUI commands and guarded Launcher3 restart'
CUSTOM_HOME='No activity found' sh ./control.sh apply
grep -q 'HOME: unknown' status.log
HOME_APP=other sh ./control.sh apply
grep -q 'HOME: other/.Launcher' status.log
for out in 'No activity found' 'android/.ResolverActivity' 'com.android.launcher3/.Launcher\nother/.Home' 'com.android.launcher3.extra/.Home'; do
    if CUSTOM_HOME="$out" sh ./control.sh restart; then exit 1; fi
done
test "$(wc -l < launches)" = 2
CUSTOM_HOME='priority=0\n   com.android.launcher3/.Launcher\r\nwarning' sh ./control.sh restart
test "$(wc -l < launches)" = 3
sh ./control.sh settings
grep -Fx 'start --user 0 -a android.settings.HOME_SETTINGS' launches
echo 'PASS: alternative, ambiguous, missing and noisy HOME responses'
sh ./apply.sh remove
FAULT=transient sh ./apply.sh apply
grep -q 'Retry .*Failed transaction' status.log
grep -q 'OK: 22' status.log
sh ./apply.sh remove
FAULT=stale sh ./apply.sh apply
grep -q 'Expected 0.93, got 0.97' status.log
for fault in persistent stdout; do
    sh ./apply.sh remove
    if FAULT="$fault" sh ./apply.sh apply; then exit 1; fi
    test ! -f active
    test "$(grep -c '^Retry ' status.log)" = 2
    grep -q 'Read failed' status.log
    grep -q 'Rolled back' status.log
done
echo 'PASS: private log isolation, Binder errors, stale reads and bounded rollback'

MISSING=dimen/max_depth_blur_radius_enhanced sh ./control.sh apply
grep -q 'OK: 21' status.log
sh ./apply.sh remove
cat >dumpsys <<'MOCK'
#!/bin/sh
[ "$*" = "gfxinfo com.android.launcher3" ] || exit 1
echo 'Stats since: 34567ns'
echo 'Total frames rendered: 601'
echo 'Janky frames: 14 (2.33%)'
echo 'Janky frames (legacy): 32 (5.32%)'
MOCK
chmod +x dumpsys
test "$(sh ./control.sh frames)" = "since=34567
total=601
jank=14"
echo 'PASS: Optional blur, frame statistics'

sh ./apply.sh boot
sh ./control.sh status | grep '^opening=missing$'
test ! -f curves
export MOUNTED=yes
FAIL_OPEN=yes sh ./apply.sh apply
sh ./control.sh status | grep '^opening=inactive$'
test -f active && test ! -f curves
PARTIAL=interpolator/emphasized_interpolator sh ./apply.sh apply
test ! -f curves
sh ./apply.sh boot
grep 'Opening: both interpolators verified' status.log
sh ./control.sh status | grep '^opening=active$'
sh ./control.sh status | grep '^scale=0.5$'
test -f curves
sh ./apply.sh remove
test ! -f curves
test ! -f active
echo 'PASS: missing mount, disabled and partial RRO, verification, scale detection, uninstall'

unset MOUNTED
echo 'Mount: failed' >mount.log
sh ./control.sh status | grep '^opening=mount_failed$'
echo 'Mount: readonly' >mount.log
sh ./control.sh status | grep '^opening=invisible$'
LISTED=yes sh ./apply.sh apply
test -f curves
# Already resolved even when neither package query is available.
sh ./control.sh status | grep '^opening=active$'
LISTED=yes sh ./apply.sh remove
test ! -f curves
echo 'PASS: overlay service fallback, direct lookup and diagnostics'
cat >pidof <<'MOCK'
#!/bin/sh
[ "$1" = com.android.launcher3 ] && echo "${PID:-1234}"
MOCK
cat >logcat <<'MOCK'
#!/bin/sh
[ "$*" = "-b main -d -v raw --pid=1234 -s LineageMotion12:I" ] || exit 1
echo 'open.ready'
echo 'home.ready'
echo 'retap.ready'
echo 'retap.used'
echo 'open.used'
echo 'home.used'
echo 'handoff.ready'
echo "handoff.${DRAG_STATE:-used} 330 44 106"
echo "pulse 17"
echo "pulse invalid"
echo 'unrelated message'
[ "$OFF" != yes ] || echo 'home.off IllegalStateException'
MOCK
chmod +x pidof logcat
sh ./control.sh status | grep '^hooks=used,used,used$'
sh ./control.sh status | grep '^motion=330,44,106,17$'
sh ./control.sh status | grep '^retap=used$'
OFF=yes sh ./control.sh status | grep '^hooks=used,off,used$'
DRAG_STATE=pass sh ./control.sh status | grep '^hooks=used,used,pass$'
DRAG_STATE=off sh ./control.sh status | grep '^hooks=used,used,off$'
PID="12 34" sh ./control.sh status | grep '^hooks=unknown$'
if sh ./control.sh status | grep -q 'unrelated'; then exit 1; fi
echo 'PASS: LSPosed markers and PID guard'
