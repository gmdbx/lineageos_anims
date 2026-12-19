#!/bin/sh
# Host-side simulation only. Stub Binder, Android package manager and overlay lookup.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sed 's|/system/bin/app_process|app_process|' module/apply.sh >"$tmp/apply.sh"
cp module/home.sh module/control.sh "$tmp/"
cd "$tmp"
export PATH="$tmp:$PATH"
echo '#!/bin/sh
echo "${SDK:-37}"' >getprop
echo '#!/bin/sh
exit 0' >sleep
cat >cmd <<'MOCK'
#!/bin/sh
if [ "$1" = package ] && [ -n "$CUSTOM_HOME" ]; then printf "%b\n" "$CUSTOM_HOME"; exit; fi
if [ "$1" = package ]; then echo "${HOME_APP:-com.android.launcher3}/.Launcher"; exit; fi
[ "$2" = lookup ] || exit 1
# A binder shell command must not inherit the module's private log file.
for fd in 0 1 2; do
    if [ "/proc/$$/fd/$fd" -ef status.log ]; then
        echo 'cmd: Failure calling service overlay: Failed transaction (2147483646)' >&2
        exit 1
    fi
done
key=${6#*:}
[ "$key" != "$MISSING" ] || exit 1
if [ "$key" = dimen/max_depth_blur_radius_enhanced ]; then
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
sh ./apply.sh next
grep -q 'OK: 16' status.log
grep -q 'scale=0.91' active
sh ./apply.sh next
grep -q 'OK: 19' status.log
grep -q 'scale=0.97' active
grep -q '^dimen/swipe_up_min_velocity_y_px_per_s=0$' active
grep -q '^dimen/max_depth_blur_radius_enhanced=0$' active
sh ./apply.sh boot
test "$(cat profile)" = flow
sh ./apply.sh next
grep -q 'scale=0.94' active
sh ./apply.sh boot
grep -q 'scale=0.94' active
sh ./apply.sh next
test ! -f active
MISSING=integer/config_allAppsOpenDuration sh ./apply.sh next
grep -q 'OK: 15' status.log
sh ./apply.sh remove
test ! -f active
echo 'PASS: profiles, reboot, optional keys, rollback and compatibility guards'
cat >am <<'MOCK'
#!/bin/sh
if [ "$1" = get-current-user ]; then echo "${USER_ID:-0}"; exit; fi
echo "$*" >> launches
echo "Status: ${LAUNCH_STATUS:-ok}"
MOCK
chmod +x am
for p in flow snap smooth stock; do
    sh ./control.sh "$p"
    test "$(sh ./control.sh status | sed -n '2p')" = "$p"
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
CUSTOM_HOME='No activity found' sh ./control.sh smooth
grep -q 'HOME: unknown' status.log
HOME_APP=other sh ./control.sh snap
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
FAULT=transient sh ./apply.sh smooth
grep -q 'Retry .*Failed transaction' status.log
grep -q 'OK: 16' status.log
test "$(cat profile)" = smooth
sh ./apply.sh stock
FAULT=stale sh ./apply.sh snap
grep -q 'Expected 0.94, got 0.97' status.log
test "$(cat profile)" = snap
for fault in persistent stdout; do
    sh ./apply.sh stock
    if FAULT="$fault" sh ./apply.sh smooth; then exit 1; fi
    test ! -f active
    test "$(grep -c '^Retry ' status.log)" = 2
    grep -q 'Read failed' status.log
    grep -q 'Rolled back' status.log
    test "$(cat profile)" = stock
done
echo 'PASS: private log isolation, Binder errors, stale reads and bounded rollback'

MISSING=dimen/max_depth_blur_radius_enhanced sh ./control.sh flow
grep -q 'OK: 18' status.log
sh ./control.sh stock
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
echo 'PASS: Flow, optional blur, frame statistics'
