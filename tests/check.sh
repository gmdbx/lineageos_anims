#!/bin/sh
# Host-side simulation only. Stub Binder, Android package manager and overlay lookup.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sed 's|/system/bin/app_process|app_process|' module/apply.sh >"$tmp/apply.sh"
cd "$tmp"
export PATH="$tmp:$PATH"
echo '#!/bin/sh
echo "${SDK:-37}"' >getprop
echo '#!/bin/sh
exit 0' >sleep
cat >cmd <<'MOCK'
#!/bin/sh
if [ "$1" = package ]; then echo "${HOME_APP:-com.android.launcher3}/.Launcher"; exit; fi
[ "$2" = lookup ] || exit 1
key=${6#*:}
[ "$key" != "$MISSING" ] || exit 1
if [ -f active ]; then
    [ "$BAD" = yes ] && { echo 999; exit; }
    grep "^$key=" active | cut -d= -f2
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
expect_failure HOME_APP=other
expect_failure MISSING=dimen/workspace_content_scale
expect_failure REJECT=yes
expect_failure BAD=yes
grep -q 'Rolled back' status.log
sh ./apply.sh next
grep -q 'OK: 16' status.log
grep -q 'scale=0.91' active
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
