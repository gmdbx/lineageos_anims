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
assert 250 <= t90(k,d) <= 270
print('Modeled t90 (ms): stock',t90(500,.99),'beta6',t90(144,1),'beta7',t90(k,d))

# Model the extra travel imparted by RectFSpringAnim.adjustVelocity
# with the icon below the release point. No frame rate assumptions.
def upward_travel(speed, threshold, factor, spring, distance):
    v = speed if speed <= threshold else threshold + (speed-threshold)**(1/factor)
    w = sqrt(spring)
    t = v/(w*(w*distance + v))
    return (distance + (w*distance + v)*t)*exp(-w*t) - distance

cap = values['swipe_up_max_velocity_y_px_per_s']
factor = values['swipe_up_max_velocity_fall_off_factor']
for distance in (100, 400, 900):
    for speed in (1000, 3000, 6000, 10000):
        before = upward_travel(speed, 2600, 1.4, 144, distance)
        after = upward_travel(speed, cap, factor, k, distance)
        assert 0 <= after < before
        if speed == 6000 and distance == 400:
            print('Modeled upward excursion (px), 6000 px/s, 400 px below: %.1f -> %.1f'%(before, after))
