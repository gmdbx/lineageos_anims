package io.github.gmdbx.lineagemotion;

/**
 * Per RectFSpringAnim. AndroidX advances each live spring once per animation pulse.
 * Only the last setter should notify listeners. Never post work to the next VSYNC.
 */
final class FrameGate {
    private long pulse = Long.MIN_VALUE;
    private int remaining;
    private long first = -1, maxGap;
    private boolean reported;
    long gapToReport(long now) {
        if (reported) return -1;
        if (first < 0) first = now;
        else if (pulse != Long.MIN_VALUE) maxGap = Math.max(maxGap, now - pulse);
        if (now - first < 180) return -1;
        reported = true;
        return maxGap;
    }
    int finishing;
    boolean bypass;
    boolean merged;

    boolean dispatch(long now, boolean xDone, boolean yDone, boolean scaleDone) {
        if (bypass || finishing != 0 || (xDone && yDone && scaleDone)) return true;
        if (pulse != now) {
            if (remaining != 0) {
                // Unexpected scheduling or partial inlining on a different ROM.
                bypass = true;
                return true;
            }
            pulse = now;
            remaining = (xDone ? 0 : 1) + (yDone ? 0 : 1) + (scaleDone ? 0 : 1);
        }
        if (remaining <= 0) {
            bypass = true;
            return true;
        }
        if (--remaining != 0) {
            merged = true;
            return false;
        }
        return true;
    }
}
