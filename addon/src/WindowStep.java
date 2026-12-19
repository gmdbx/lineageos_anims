package io.github.gmdbx.lineagemotion;

import android.graphics.Matrix;
import android.graphics.Rect;

/** One gesture, one portrait app. Work in screen fractions, not gesture progress. */
final class WindowStep {
    private final float[] values = new float[9];
    private float scale = 1f, requested = 1f, x, y;
    private long time = -1;
    private float baseScale = 1f, baseX, baseY, budget, baseRequested = 1f;
    private boolean catchingUp;
    private boolean bypass;
    boolean pending, seen, changed;
    int peakRaw, peakSent;

    private static float distance(float ds, float dx, float dy) {
        return Math.max(Math.abs(ds), Math.max(Math.max(Math.abs(dx), Math.abs(dx + ds)),
                Math.max(Math.abs(dy), Math.abs(dy + ds))));
    }

    private boolean skip() {
        bypass = true;
        pending = false;
        return false;
    }

    boolean constrain(Matrix matrix, Rect screen, Rect crop, long now) {
        if (bypass) return false;
        int w = screen.width(), h = screen.height();
        if (w <= 0 || h <= w || screen.left != 0 || screen.top != 0
                || Math.abs(crop.left) > 3 || Math.abs(crop.top) > 3
                || Math.abs(crop.width()-w) > w*.03f || Math.abs(crop.height()-h) > h*.03f)
            return skip();
        matrix.getValues(values);
        for (float v : values) if (!Float.isFinite(v)) return skip();
        float s = values[0], left = values[2]/w, top = values[5]/h;
        if (s < .35f || s > 1.01f || Math.abs(values[4]-s) > .002f
                || values[1] != 0 || values[3] != 0 || values[6] != 0 || values[7] != 0
                || values[8] != 1 || Math.abs(left) > .4f || Math.abs(top) > .4f)
            return skip();

        // Treat all writes in a pulse as one step, even if a series of small
        // changes individually fits the limit. Idle frames do not bank credit.
        if (time < 0 || time != now) {
            long elapsed = time < 0 ? 8L : Math.min(16L, Math.max(0L, now-time));
            budget = elapsed * .0055f;
            baseScale = scale;
            baseRequested = requested;
            baseX = x;
            baseY = y;
            catchingUp = pending;
        }
        float ds = s-baseScale, dx = left-baseX, dy = top-baseY;
        float delta = distance(ds, dx, dy);
        boolean shrinking = ds < -.0001f;
        boolean limit = shrinking && (catchingUp || delta > .055f) && delta > budget;
        if (limit) {
            float ratio = budget / delta;
            values[0] = values[4] = baseScale + ds*ratio;
            values[2] = (baseX + dx*ratio)*w;
            values[5] = (baseY + dy*ratio)*h;
            matrix.setValues(values);
            changed = true;
        }
        // Never undo a small step already sent during this pulse.
        budget = Math.max(budget, distance(values[0]-baseScale,
                values[2]/w-baseX, values[5]/h-baseY));
        seen = true;
        pending = limit;
        float sent = values[0];
        peakRaw = Math.max(peakRaw, Math.round((baseRequested-s)*1000));
        requested = s;
        peakSent = Math.max(peakSent, Math.round((baseScale-sent)*1000));
        scale = sent;
        x = values[2]/w;
        y = values[5]/h;
        if (scale < .9999f || time >= 0) time = now;
        return limit;
    }
}
