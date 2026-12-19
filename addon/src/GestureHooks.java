package io.github.gmdbx.lineagemotion;

import android.util.Log;
import android.view.Choreographer;
import android.view.animation.AnimationUtils;

import java.lang.ref.WeakReference;
import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.lang.reflect.Modifier;
import java.util.ArrayList;
import java.util.WeakHashMap;

import de.robv.android.xposed.XC_MethodHook;
import de.robv.android.xposed.XposedBridge;

/** Keep the app transform continuous if Quickstep obtains the app leash late. */
final class GestureHooks {
    private static final String Q = "com.android.quickstep.";
    private final Class<?> launcher;
    private final Field targets, state, endTarget, split, taskbar, handles;
    private final Method apply, progress, create, received, isIcon;
    private final WeakHashMap<Object, Drag> drags = new WeakHashMap<>();
    // applyScrollAndTransform and the home handoff run on the launcher UI thread.
    private final ThreadLocal<Drag> drawing = new ThreadLocal<>();
    private final ThreadLocal<Object> receiving = new ThreadLocal<>();
    private volatile boolean active;

    GestureHooks(ClassLoader loader) throws ReflectiveOperationException {
        Class<?> base = Class.forName(Q + "SwipeUpAnimationLogic", false, loader);
        Class<?> handler = Class.forName(Q + "AbsSwipeUpHandler", false, loader);
        Class<?> factory = Class.forName(Q + "SwipeUpAnimationLogic$HomeAnimationFactory", false, loader);
        Class<?> controller = Class.forName(Q + "util.AnimatorControllerWithResistance", false, loader);
        launcher = Class.forName(Q + "LauncherSwipeHandlerV2", false, loader);
        targets = field(handler, "mRecentsAnimationTargets");
        taskbar = field(handler, "mIsTransientTaskbar");
        handles = field(base, "mRemoteTargetHandles");
        split = field(base, "mIsSwipeForSplit");
        state = field(base, "mGestureState");
        endTarget = field(state.getType(), "mEndTarget");
        apply = handler.getDeclaredMethod("applyScrollAndTransform");
        apply.setAccessible(true);
        progress = controller.getDeclaredMethod("setProgress", float.class, float.class);
        create = handler.getDeclaredMethod("createWindowAnimationToHome", float.class, factory);
        isIcon = factory.getDeclaredMethod("isAnimatingIntoIcon");
        isIcon.setAccessible(true);
        Method start = null;
        for (Method m : handler.getDeclaredMethods()) {
            Class<?>[] params = m.getParameterTypes();
            if (m.getName().equals("onRecentsAnimationStart") && params.length == 3
                    && params[1] == targets.getType() && m.getReturnType() == void.class) start = m;
        }
        if (start == null || !handles.getType().isArray() || taskbar.getType() != boolean.class
                || split.getType() != boolean.class || isIcon.getReturnType() != boolean.class
                || apply.getReturnType() != void.class || progress.getReturnType() != void.class
                || !create.getReturnType().isArray()) throw new NoSuchMethodException("Quickstep");
        received = start;
    }

    private static Field field(Class<?> owner, String name) throws ReflectiveOperationException {
        Field f = owner.getDeclaredField(name);
        if (Modifier.isStatic(f.getModifiers())) throw new NoSuchFieldException(name);
        f.setAccessible(true);
        return f;
    }

    private boolean single(Object h) throws IllegalAccessException {
        if (!launcher.isInstance(h) || targets.get(h) == null || split.getBoolean(h)
                || taskbar.getBoolean(h)) return false;
        Object[] remote = (Object[]) handles.get(h);
        return remote != null && remote.length == 1;
    }

    private boolean dragging(Object h) throws IllegalAccessException {
        return active && single(h) && endTarget.get(state.get(h)) == null;
    }

    private void stop(Throwable t) {
        active = false;
        Hooks.failure("handoff", t);
    }

    private final class Drag implements Choreographer.FrameCallback {
        final WeakReference<Object> owner;
        final WeakReference<Object> leashSet;
        long first = -1;
        float last;
        boolean limited, pending, corrected, hasPosition, finished;
        Drag(Object h, Object leashSet) {
            owner = new WeakReference<>(h);
            this.leashSet = new WeakReference<>(leashSet);
        }

        float transform(float requested, long now) {
            if (finished || !Float.isFinite(requested) || requested < 0f) return requested;
            if (first < 0 && requested > 0) first = now;
            // Bound only an initial discontinuity. A normal drag follows input exactly.
            // At 0, 16, 32, 48 ms the upper bounds are .10, .28, .58, 1.0.
            float t = Math.max(0, now - first) / 16f;
            float bound = .10f + t * (.12f + .06f * t);
            limited = first >= 0 && t < 3f && requested <= 1f && requested > bound;
            if (limited && !pending) {
                Choreographer.getInstance().postFrameCallback(this);
                pending = true;
            }
            corrected |= limited;
            hasPosition = true;
            last = limited ? bound : requested;
            return last;
        }

        @Override public void doFrame(long frameTimeNanos) {
            pending = false;
            Object h = owner.get();
            if (!limited || finished || h == null) return;
            try {
                // A stationary finger may produce no further touch events. Only redraw
                // while this very same gesture still owns the same recents targets.
                if (dragging(h) && targets.get(h) == leashSet.get() && drags.get(h) == this)
                    apply.invoke(h);
            } catch (Throwable t) { stop(t); }
        }
    }

    void install() throws Throwable {
        ArrayList<XC_MethodHook.Unhook> installed = new ArrayList<>();
        try {
            installed.add(XposedBridge.hookMethod(received, new XC_MethodHook() {
                @Override protected void beforeHookedMethod(MethodHookParam p) {
                    if (active && launcher.isInstance(p.thisObject)) receiving.set(p.thisObject);
                }
                @Override protected void afterHookedMethod(MethodHookParam p) { receiving.remove(); }
            }));
            installed.add(XposedBridge.hookMethod(apply, new XC_MethodHook() {
                @Override protected void beforeHookedMethod(MethodHookParam p) {
                    Object h = p.thisObject;
                    try {
                        if (!dragging(h)) return;
                        Drag drag = drags.get(h);
                        Object set = targets.get(h);
                        if (drag == null || drag.leashSet.get() != set) drags.put(h, drag = new Drag(h, set));
                        drawing.set(drag);
                    } catch (Throwable t) { stop(t); }
                }
                @Override protected void afterHookedMethod(MethodHookParam p) { drawing.remove(); }
            }));
            installed.add(XposedBridge.hookMethod(progress, new XC_MethodHook() {
                @Override protected void beforeHookedMethod(MethodHookParam p) {
                    Drag drag = drawing.get();
                    if (!active || drag == null) return;
                    try {
                        float requested = (float) p.args[0];
                        float actual = drag.transform(requested, AnimationUtils.currentAnimationTimeMillis());
                        if (actual != requested) p.args[0] = actual;
                    } catch (Throwable t) { stop(t); }
                }
            }));
            installed.add(XposedBridge.hookMethod(create, new XC_MethodHook() {
                @Override protected void beforeHookedMethod(MethodHookParam p) {
                    Object h = p.thisObject;
                    if (!active || !launcher.isInstance(h)) return;
                    try {
                        Drag drag = drags.remove(h);
                        if (drag != null) drag.finished = true;
                        if (!single(h) || !Boolean.TRUE.equals(isIcon.invoke(p.args[1]))) return;
                        float predicted = (float) p.args[0];
                        if (!Float.isFinite(predicted) || predicted < 0 || predicted > 1f) return;
                        boolean known = drag != null && drag.hasPosition && drag.leashSet.get() == targets.get(h);
                        // If HOME was queued until onRecentsAnimationStart, no drag
                        // transform was sent to this app. Its window is still full size.
                        boolean late = !known && receiving.get() == h;
                        float from = known ? drag.last : late ? 0f : predicted;
                        boolean changed = (known && drag.corrected);
                        if (from >= 0 && from < predicted && (late || changed || predicted - from > .04f)) {
                            p.args[0] = from;
                            changed = true;
                        }
                        Log.i(Hooks.TAG, changed ? "handoff.used" : "handoff.pass");
                    } catch (Throwable t) { stop(t); }
                }
            }));
            active = true;
            Log.i(Hooks.TAG, "handoff.ready");
        } catch (Throwable t) {
            for (XC_MethodHook.Unhook hook : installed) hook.unhook();
            throw t;
        }
    }
}
