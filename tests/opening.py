"""Model the interpolation and inspect the actual packaged resource overlay."""
from pathlib import Path
import subprocess, io, struct, zipfile, xml.etree.ElementTree as ET

root = Path(__file__).resolve().parents[1]
src = root/'overlay/res/interpolator/lineage_motion_open.xml'
props = ET.parse(src).getroot().attrib
x1, y1, x2, y2 = [float(props['{http://schemas.android.com/apk/res/android}control'+k])
                  for k in ('X1','Y1','X2','Y2')]
assert 0 < x1 < x2 < 1 and y1 == 0 and y2 == 1

def bezier(t,a,b):
    return 3*(1-t)**2*t*a + 3*(1-t)*t*t*b + t**3

def progress(x):
    low, high = 0, 1
    for _ in range(40):
        mid = (low+high)/2
        if bezier(mid,x1,x2) < x: low = mid
        else: high = mid
    return bezier(mid,y1,y2)

# Stock app_open_x reaches .66 at .1667 of the animation time.
print('Horizontal progress at 83 ms of 500 ms: %.3f'%progress(.1667))
assert .1 < progress(.1667) < .3
for hz in (60, 90, 120, 144):
    n = hz//2
    steps = [progress((i+1)/n)-progress(i/n) for i in range(n)]
    assert all(0 < s < 2.5/n for s in steps)
    assert steps[-1] < .005

name = 'system/product/overlay/LineageMotion17.apk'
apk = root/'build/LineageMotion17.apk'
with zipfile.ZipFile(root/'LineageMotion17-v1.0.0-beta12.zip') as mod:
    assert mod.testzip() is None
    data = mod.read(name)
    assert data == apk.read_bytes()
    assert not any(n.endswith(('.pk8','.pem','.der')) for n in mod.namelist())
with zipfile.ZipFile(io.BytesIO(data)) as z:
    assert set(z.namelist()) == {'AndroidManifest.xml', 'resources.arsc',
        'res/xml/overlays.xml','res/interpolator/lineage_motion_open.xml'}
    entry = z.getinfo('resources.arsc')
    offset = entry.header_offset
    start = offset + 30 + sum(struct.unpack_from('<HH', data, offset+26))
    assert start % 4 == 0 and entry.compress_type == zipfile.ZIP_STORED

def dump(path):
    return subprocess.check_output([root/'build/aapt2','dump','xmltree',apk,'--file',path],text=True)

manifest = dump('AndroidManifest.xml')
assert '="com.android.launcher3"' in manifest and 'hasCode' in manifest
mapping = dump('res/xml/overlays.xml')
assert mapping.count('E: item') == 2 and mapping.count('value=@') == 2
for key in ('app_open_x','emphasized_interpolator'):
    assert 'target="interpolator/'+key+'"' in mapping
assert 'E: pathInterpolator' in dump('res/interpolator/lineage_motion_open.xml')
print('PASS: interpolation, packaged RRO contents, alignment and mapping')
