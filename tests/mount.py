"""Simulate SukiSU Nova's post-mount stage. Never perform a system mount."""
from pathlib import Path
import tempfile, subprocess, os

script = (Path(__file__).resolve().parents[1]/'module/post-mount.sh').read_text()
apk = 'LineageMotion17.apk'

def check(scenario, expected, split=False):
    with tempfile.TemporaryDirectory() as tmp:
        base = Path(tmp)
        mod = base/'module'
        target = base/'product/overlay'
        src = mod/('product/overlay' if split else 'system/product/overlay')
        src.mkdir(parents=True)
        target.mkdir(parents=True)
        (target/'Stock.apk').write_text('stock')
        (src/apk).write_text('motion')
        (base/'filesystems').write_text('nodev overlay' if scenario != 'unsupported' else 'ext4')
        (base/'mountinfo').write_text(f'123 2 3 / {target}/Stock.apk rw' if scenario=='nested' else '')
        if scenario=='present': (target/apk).write_text('manager')
        if scenario=='extra': (src/'.other').touch()
        if scenario=='disabled': (mod/'disable').touch()
        shell = (script.replace('/data/adb/modules/lineage_motion17', str(mod))
                 .replace('/product/overlay',str(target)).replace(str(mod)+str(target),str(mod/'product/overlay'))
                 .replace('system'+str(target),'system/product/overlay')
                 .replace('/proc/self/mountinfo',str(base/'mountinfo'))
                 .replace('/proc/filesystems',str(base/'filesystems')))
        # Replace mount executables in the test copy even if PATH is misconfigured.
        shell = shell.replace('\nmount -t ', '\nmock_mount -t ').replace('\numount "', '\nmock_umount "')
        assert '\nmount ' not in shell and '\numount ' not in shell
        (mod/'stage.sh').write_text("""
getprop() {
    case "$1" in
      sys.boot_completed) [ "$SCENARIO" = late ] && echo 1 || echo 0 ;;
      ro.build.version.sdk) echo 37 ;;
    esac
}
mock_mount() {
    echo "$*" >called
    [ "$SCENARIO" != failed ] || return 1
    cp "$SOURCE/LineageMotion17.apk" "$DEST/"
    if [ "$SCENARIO" = corrupt ]; then echo bad >"$DEST/LineageMotion17.apk"; fi
    return 0
}
mock_umount() { echo "$1" >rollback; }
""" + shell)
        subprocess.run(['sh',str(mod/'stage.sh')],check=True,
                       env=dict(os.environ,SCENARIO=scenario,DEST=str(target),SOURCE=str(src)))
        log=(mod/'mount.log').read_text().strip()
        assert log.endswith('Mount: '+expected), (scenario,log)
        assert (target/'Stock.apk').read_text()=='stock'
        if scenario=='present': assert (target/apk).read_text()=='manager'
        if scenario in ('normal','failed','corrupt'):
            assert (mod/'called').read_text().strip()==f'-t overlay -o ro,nodev,nosuid,noexec,lowerdir={target}:{src} overlay {target}'
        else: assert not (mod/'called').exists()
        assert (mod/'rollback').exists()==(scenario=='corrupt')

check('normal','readonly')
check('normal','readonly',True)
for scenario,expected in [('present','present'), ('extra','extra_files'), ('nested','busy'),
                          ('disabled','skipped'), ('unsupported','no_overlayfs'), ('late','late'),
                          ('failed','failed'), ('corrupt','rolled_back')]:
    check(scenario,expected)
print('PASS: simulated early boot, both layouts, guards, mount denial and rollback')
