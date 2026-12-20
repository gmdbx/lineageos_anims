package io.github.gmdbx.lineagemotion;

import android.animation.Animator;
import android.animation.AnimatorSet;
import android.graphics.RectF;
import android.os.Build;
import android.util.Log;
import android.view.animation.AnimationUtils;

import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.lang.reflect.Modifier;
import java.util.WeakHashMap;

import de.robv.android.xposed.IXposedHookLoadPackage;
import de.robv.android.xposed.XC_MethodHook;
import de.robv.android.xposed.XposedBridge;
import de.robv.android.xposed.callbacks.XC_LoadPackage.LoadPackageParam;

public final class Hooks implements IXposedHookLoadPackage {
    private static final String HOME = "com.android.launcher3";
    static final String TAG = "LineageMotion12";

    @Override public void handleLoadPackage(LoadPackageParam p) {
        if (!HOME.equals(p.packageName) || !HOME.equals(p.processName)
                || Build.VERSION.SDK_INT != 37) return;
        try {
            Class<?> manager = Class.forName(HOME + ".QuickstepTransitionManager", false,
                    p.classLoader);
            // Same no-depth path that Launcher3 uses with allAppsSurface disabled.
            // Keep the entire appAnimator including its duration, alpha and geometry.
            Method background = instanceMethod(manager, "getBackgroundAnimator", Animator.class);
            XposedBridge.hookMethod(background, new XC_MethodHook() {
                private long lastLog = -30000;
                @Override protected void beforeHookedMethod(MethodHookParam param) {
                    param.setResult(new AnimatorSet());
                    long now = AnimationUtils.currentAnimationTimeMillis();
                    if (now - lastLog >= 30000) {
                        lastLog = now;
                        Log.i(TAG, "open.used");
                    }
                }
            });
            Log.i(TAG, "open.ready");
        } catch (Throwable t) {
            failure("open", t);
        }
        try {
            Class<?> spring = Class.forName("com.android.quickstep.util.RectFSpringAnim",
                    false, p.classLoader);
            new SpringHooks(spring).install(spring);
        } catch (Throwable t) {
            failure("home", t);
        }
        try {
            new RetapHooks(p.classLoader).install();
        } catch (Throwable t) {
            failure("retap", t);
        }
        try {
            new GestureHooks(p.classLoader).install();
        } catch (Throwable t) {
            failure("handoff", t);
        }
    }

    static void failure(String part, Throwable t) {
        Log.w(TAG, part + ".off " + t.getClass().getSimpleName());
        XposedBridge.log(TAG + " " + part + " unavailable: " + t);
    }

    private static Method instanceMethod(Class<?> type, String name, Class<?> result)
            throws ReflectiveOperationException {
        Method method = type.getDeclaredMethod(name);
        if (Modifier.isStatic(method.getModifiers()) || method.getReturnType() != result)
            throw new NoSuchMethodException(name);
        return method;
    }

    private static Field field(Class<?> owner, String name, Class<?> type)
            throws ReflectiveOperationException {
        Field f = owner.getDeclaredField(name);
        if (f.getType() != type || Modifier.isStatic(f.getModifiers()))
            throw new NoSuchFieldException(name);
        f.setAccessible(true);
        return f;
    }

    private static final class SpringHooks {
        private final Field started, target, tracking, x, y, xDone, yDone, scaleDone;
        private final WeakHashMap<Object, FrameGate> gates = new WeakHashMap<>();
        private long lastLog = -30000;
        private boolean finished;
        private volatile boolean disabled;

        SpringHooks(Class<?> owner) throws ReflectiveOperationException {
            started = field(owner, "mAnimsStarted", boolean.class);
            target = field(owner, "mTargetRect", RectF.class);
            tracking = field(owner, "mTracking", int.class);
            x = field(owner, "mCurrentCenterX", float.class);
            y = field(owner, "mCurrentY", float.class);
            xDone = field(owner, "mRectXAnimEnded", boolean.class);
            yDone = field(owner, "mRectYAnimEnded", boolean.class);
            scaleDone = field(owner, "mRectScaleAnimEnded", boolean.class);
        }

        private synchronized FrameGate gate(Object anim) {
            FrameGate g = gates.get(anim);
            if (g == null) gates.put(anim, g = new FrameGate());
            return g;
        }

        private void disable(Throwable error) {
            disabled = true;
            failure("home", error);
        }

        void install(Class<?> owner) throws Throwable {
            Method end = instanceMethod(owner, "end", void.class);
            Method update = instanceMethod(owner, "onUpdate", void.class);
            XC_MethodHook.Unhook endHook = XposedBridge.hookMethod(end, new XC_MethodHook() {
                @Override protected void beforeHookedMethod(MethodHookParam p) {
                    if (disabled) return;
                    try {
                        Object anim = p.thisObject;
                        FrameGate g = gate(anim);
                        g.finishing++;
                        if (!started.getBoolean(anim) || g.finishing != 1) return;
                        RectF rect = (RectF) target.get(anim);
                        int mode = tracking.getInt(anim);
                        if (rect == null || rect.isEmpty() || mode < 0 || mode > 2) return;
                        float toX = rect.centerX();
                        float toY = mode == 0 ? rect.top : mode == 2 ? rect.bottom : rect.centerY();
                        if (!Float.isFinite(toX) || !Float.isFinite(toY)) return;
                        // skipToEnd is asynchronous. end() writes only scale synchronously.
                        x.setFloat(anim, toX);
                        y.setFloat(anim, toY);
                        if (!finished) {
                            finished = true;
                            Log.i(TAG, "target.used");
                        }
                    } catch (Throwable t) { disable(t); }
                }

                @Override protected void afterHookedMethod(MethodHookParam p) {
                    if (!disabled) gate(p.thisObject).finishing--;
                }
            });
            try {
                XposedBridge.hookMethod(update, new XC_MethodHook() {
                    @Override protected void beforeHookedMethod(MethodHookParam p) {
                        if (disabled) return;
                        try {
                            Object anim = p.thisObject;
                            if (!started.getBoolean(anim)) return;
                            FrameGate g = gate(anim);
                            if (g.bypass || g.finishing != 0) return;
                            // Choreographer locks the animation clock through this pulse.
                            long now = AnimationUtils.currentAnimationTimeMillis();
                            long gap = g.gapToReport(now);
                            if (gap > 0) Log.i(TAG, "pulse " + gap);
                            if (!g.dispatch(now,
                                    xDone.getBoolean(anim), yDone.getBoolean(anim),
                                    scaleDone.getBoolean(anim))) {
                                p.setResult(null);
                            } else if (g.bypass) {
                                disable(new IllegalStateException("Unexpected spring callback order"));
                            } else if (g.merged && now - lastLog >= 30000) {
                                lastLog = now;
                                Log.i(TAG, "home.used");
                            }
                        } catch (Throwable t) { disable(t); }
                    }
                });
            } catch (Throwable t) {
                endHook.unhook();
                throw t;
            }
            Log.i(TAG, "home.ready");
        }
    }
}
