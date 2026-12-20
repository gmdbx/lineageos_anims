package io.github.gmdbx.lineagemotion;

import android.util.Log;
import android.view.MotionEvent;
import android.view.View;
import java.lang.reflect.Field;
import java.lang.reflect.Method;
import de.robv.android.xposed.XC_MethodHook;
import de.robv.android.xposed.XposedBridge;

/** Launcher main thread. Let a closing icon keep moving during the next press. */
final class RetapHooks {
    private final Field opening, listener, original, callback;
    private final Method dispatch, intercept, finish;
    private Object layer, touched;
    private Pending pending;
    private boolean disabled;

    RetapHooks(ClassLoader loader) throws ReflectiveOperationException {
        String views = "com.android.launcher3.views.";
        Class<?> icon = Class.forName(views + "FloatingIconView", false, loader);
        Class<?> drag = Class.forName(views + "BaseDragLayer", false, loader);
        Class<?> observer = Class.forName(views + "ListenerView", false, loader);
        opening = field(icon, "mIsOpening");
        listener = field(icon, "mListenerView");
        original = field(icon, "mOriginalIcon");
        callback = field(icon, "mFastFinishRunnable");
        finish = icon.getDeclaredMethod("fastFinish");
        finish.setAccessible(true);
        dispatch = drag.getDeclaredMethod("dispatchTouchEvent", MotionEvent.class);
        intercept = observer.getDeclaredMethod("onControllerInterceptTouchEvent", MotionEvent.class);
        if (finish.getReturnType() != void.class || callback.getType() != Runnable.class
                || listener.getType() != observer || opening.getType() != boolean.class)
            throw new NoSuchMethodException("Unexpected icon API");
    }

    private static Field field(Class<?> owner, String name) throws ReflectiveOperationException {
        Field f = owner.getDeclaredField(name);
        f.setAccessible(true);
        return f;
    }

    private void disable(Throwable t) {
        disabled = true;
        Hooks.failure("retap", t);
    }

    private final class Pending implements Runnable {
        final View icon;
        final Object token, parent;
        Pending(View view, Object id) { icon = view; token = id; parent = layer; }
        @Override public void run() {
            if (pending != this) return;
            pending = null;
            icon.removeCallbacks(this);
            try {
                // Animation end clears this callback. Cached views may already
                // have been assigned to a completely different transition.
                if (callback.get(icon) == token && !opening.getBoolean(icon)
                        && icon.isAttachedToWindow()) finish.invoke(icon);
            } catch (Throwable t) { disable(t); }
        }
    }

    void install() throws Throwable {
        XposedBridge.hookMethod(dispatch, new XC_MethodHook() {
            @Override protected void beforeHookedMethod(MethodHookParam p) {
                int action = ((MotionEvent)p.args[0]).getActionMasked();
                if (pending != null && pending.parent == p.thisObject && action != MotionEvent.ACTION_MOVE)
                    pending.run();
                if (!disabled && action == MotionEvent.ACTION_DOWN) layer = p.thisObject;
            }
            @Override protected void afterHookedMethod(MethodHookParam p) {
                layer = null;
                touched = null;
            }
        });
        XposedBridge.hookMethod(intercept, new XC_MethodHook() {
            @Override protected void beforeHookedMethod(MethodHookParam p) {
                if (layer != null && ((MotionEvent)p.args[0]).getActionMasked() == MotionEvent.ACTION_DOWN)
                    touched = p.thisObject;
            }
            @Override protected void afterHookedMethod(MethodHookParam p) { touched = null; }
        });
        XposedBridge.hookMethod(finish, new XC_MethodHook() {
            @Override protected void beforeHookedMethod(MethodHookParam p) {
                if (disabled || touched == null || pending != null) return;
                try {
                    View icon = (View)p.thisObject;
                    if (listener.get(icon) != touched || opening.getBoolean(icon)
                            || !icon.isAttachedToWindow()) return;
                    Object token = callback.get(icon);
                    View source = (View)original.get(icon);
                    if (token == null || source == null || !source.isShown()) return;
                    Pending next = new Pending(icon, token);
                    // Never swallow touch events. Flush before UP reaches click
                    // handlers, or after 96 ms if the finger stays down.
                    if (icon.postDelayed(next, 96)) {
                        pending = next;
                        p.setResult(null);
                        Log.i(Hooks.TAG, "retap.used");
                    }
                } catch (Throwable t) { disable(t); }
            }
        });
        Log.i(Hooks.TAG, "retap.ready");
    }
}
