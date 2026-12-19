package io.github.gmdbx.lineagemotion;

import android.graphics.Matrix;
import android.graphics.Rect;
import android.util.Log;
import android.os.SystemClock;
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

/** Scope the matrix hook to a Launcher3 drag or its icon handoff. */
final class GestureHooks {
    private static final String Q = "com.android.quickstep.";
    private final Class<?> launcher, handler;
    private final WeakHashMap<Object, Long> starts = new WeakHashMap<>();
    private final Field targets, state, endTarget, split, taskbar, handles, matrix, screen, crop;
    private final Method apply, build, create, isIcon;
    private final WeakHashMap<Object, Drag> drags = new WeakHashMap<>();
    private final ThreadLocal<Drag> drawing = new ThreadLocal<>();
    private volatile boolean active;

    GestureHooks(ClassLoader loader) throws ReflectiveOperationException {
        Class<?> base = Class.forName(Q + "SwipeUpAnimationLogic", false, loader);
        handler = Class.forName(Q + "AbsSwipeUpHandler", false, loader);
        Class<?> factory = Class.forName(Q + "SwipeUpAnimationLogic$HomeAnimationFactory", false, loader);
        Class<?> simulator = Class.forName(Q + "util.TaskViewSimulator", false, loader);
        launcher = Class.forName(Q + "LauncherSwipeHandlerV2", false, loader);
        targets = field(handler, "mRecentsAnimationTargets");
        taskbar = field(handler, "mIsTransientTaskbar");
        handles = field(base, "mRemoteTargetHandles");
        split = field(base, "mIsSwipeForSplit");
        state = field(base, "mGestureState");
        endTarget = field(state.getType(), "mEndTarget");
        matrix = field(simulator, "mMatrix");
        screen = field(simulator, "mThumbnailPosition");
        crop = field(simulator, "mTmpCropRect");
        apply = handler.getDeclaredMethod("applyScrollAndTransform");
        apply.setAccessible(true);
        Method make;
        try {
            make = handler.getDeclaredMethod("createWindowAnimationToHome", float.class, factory);
        } catch (NoSuchMethodException absent) {
            make = base.getDeclaredMethod("createWindowAnimationToHome", float.class, factory);
        }
        create = make;
        isIcon = factory.getDeclaredMethod("isAnimatingIntoIcon");
        isIcon.setAccessible(true);
        Method write = null;
        for (Method m : simulator.getDeclaredMethods()) {
            Class<?>[] params = m.getParameterTypes();
            if (m.getName().equals("onBuildTargetParams") && params.length == 3
                    && params[1].getName().equals("android.view.RemoteAnimationTarget")
                    && m.getReturnType() == void.class) write = m;
        }
        if (write == null || !handles.getType().isArray() || taskbar.getType() != boolean.class
                || split.getType() != boolean.class || isIcon.getReturnType() != boolean.class
                || matrix.getType() != Matrix.class || screen.getType() != Rect.class
                || crop.getType() != Rect.class || apply.getReturnType() != void.class
                || !create.getReturnType().isArray()) throw new NoSuchMethodException("Quickstep");
        build = write;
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
        final WeakReference<Object> owner, leashSet;
        final WindowStep step = new WindowStep();
        boolean queued, closing;
        long delay = -1;
        Drag(Object h, Object set) {
            owner = new WeakReference<>(h);
            leashSet = new WeakReference<>(set);
        }

        @Override public void doFrame(long frameTimeNanos) {
            queued = false;
            Object h = owner.get();
            if (closing || !step.pending || h == null) return;
            try {
                // A stationary finger produces no new input. Never touch the window
                // after a handoff, cancellation, target change or activity switch.
                if (dragging(h) && targets.get(h) == leashSet.get() && drags.get(h) == this)
                    apply.invoke(h);
            } catch (Throwable t) { stop(t); }
        }
    }

    private Drag drag(Object h) throws IllegalAccessException {
        Object set = targets.get(h);
        Drag drag = drags.get(h);
        if (drag == null || drag.leashSet.get() != set) drags.put(h, drag = new Drag(h, set));
        return drag;
    }

    void install() throws Throwable {
        ArrayList<XC_MethodHook.Unhook> installed = new ArrayList<>();
        try {
            installed.add(XposedBridge.hookMethod(apply, new XC_MethodHook() {
                @Override protected void beforeHookedMethod(MethodHookParam p) {
                    try {
                        if (drawing.get() == null && dragging(p.thisObject))
                            drawing.set(drag(p.thisObject));
                    } catch (Throwable t) { stop(t); }
                }
                @Override protected void afterHookedMethod(MethodHookParam p) {
                    // Updating mCurrentShift inside createWindowAnimationToHome can
                    // call applyScrollAndTransform again before the final matrix.
                    Drag d = drawing.get();
                    if (d != null && !d.closing) drawing.remove();
                }
            }));
            installed.add(XposedBridge.hookMethod(create, new XC_MethodHook() {
                @Override protected void beforeHookedMethod(MethodHookParam p) {
                    if (!active) return;
                    try {
                        if (!single(p.thisObject) || !Boolean.TRUE.equals(isIcon.invoke(p.args[1]))) return;
                        Drag d = drag(p.thisObject);
                        d.closing = true;
                        drawing.set(d);
                    } catch (Throwable t) { stop(t); }
                }
                @Override protected void afterHookedMethod(MethodHookParam p) {
                    Drag d = drawing.get();
                    if (d == null || !d.closing || d.owner.get() != p.thisObject) return;
                    drawing.remove();
                    drags.remove(p.thisObject);
                    if (!active) return;
                    WindowStep w = d.step;
                    starts.remove(p.thisObject);
                    Log.i(Hooks.TAG, !w.seen ? "handoff.unseen" :
                            (w.changed ? "handoff.used " : "handoff.pass ")
                            + w.peakRaw + " " + w.peakSent + " " + d.delay);
                }
            }));
            installed.add(XposedBridge.hookMethod(build, new XC_MethodHook() {
                @Override protected void beforeHookedMethod(MethodHookParam p) {
                    Drag d = drawing.get();
                    if (d == null || !active) return;
                    try {
                        Object sim = p.thisObject;
                        if (!d.step.seen) {
                            Long start = starts.get(d.owner.get());
                            if (start != null) d.delay = SystemClock.uptimeMillis() - start;
                        }
                        // Quickstep copies this matrix into the transaction AND maps
                        // the spring's startRect with it. Adjust both in one place.
                        if (d.step.constrain((Matrix) matrix.get(sim), (Rect) screen.get(sim),
                                (Rect) crop.get(sim), AnimationUtils.currentAnimationTimeMillis())
                                && !d.closing && !d.queued) {
                            Choreographer.getInstance().postFrameCallback(d);
                            d.queued = true;
                        }
                    } catch (Throwable t) { stop(t); }
                }
            }));
            // Optional timing probe. Some builds inline onGestureStarted.
            try {
                Method start = handler.getDeclaredMethod("onGestureStarted", boolean.class);
                XposedBridge.hookMethod(start, new XC_MethodHook() {
                    @Override protected void beforeHookedMethod(MethodHookParam p) {
                        if (active && launcher.isInstance(p.thisObject))
                            starts.put(p.thisObject, SystemClock.uptimeMillis());
                    }
                });
            } catch (Throwable ignored) { /* Geometry is independent of this metric. */ }
            active = true;
            Log.i(Hooks.TAG, "handoff.ready");
        } catch (Throwable t) {
            for (XC_MethodHook.Unhook hook : installed) hook.unhook();
            throw t;
        }
    }
}
