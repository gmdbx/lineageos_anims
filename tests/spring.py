"""Model the zero-velocity scale spring. This does not measure rendered frames."""
from math import sqrt, exp, sin, cos
from pathlib import Path
import re

raw = (Path(__file__).resolve().parents[1]/'module/tuning.sh').read_text()
values = {k:float(v) for k,v in re.findall(r'dimen/(\w+)=([\d.]+)', raw)}
k = values['swipe_up_rect_scale_stiffness_v2']
d = values['swipe_up_rect_scale_damping_ratio_v2']
for axis in 'xy':
    assert values[f'swipe_up_rect_{axis}_stiffness'] == k
    assert values[f'swipe_up_rect_{axis}_damping_ratio'] == d
assert d == 1

def progress(t, stiffness, damping):
    w = sqrt(stiffness)
    z = damping*w
    if damping == 1:
        return 1 - (1+w*t)*exp(-w*t)
    f = w*sqrt(1-damping**2)
    return 1 - exp(-z*t)*(cos(f*t)+z/f*sin(f*t))

def t90(k,d):
    return next(i for i in range(1000) if progress(i/1000,k,d) >= 0.9)

for rate in (60,90,120,144):
    samples = [progress(i/rate,k,d) for i in range(rate+1)]
    assert all(0 <= a <= b <= 1 for a,b in zip(samples,samples[1:]))
assert 300 <= t90(k,d) <= 360
print('Modeled t90 (ms): stock',t90(500,.99),'Flow',t90(365,1),'beta6',t90(k,d))
