import java.lang.reflect.Method;

/** Run as root under app_process. Uses the Android 17 framework, no bundled stubs. */
public final class Motion {
    public static void main(String[] args) throws Exception {
        Class<?> overlay = Class.forName("android.content.om.FabricatedOverlay");
        Class<?> id = Class.forName("android.content.om.OverlayIdentifier");
        Class<?> tx = Class.forName("android.content.om.OverlayManagerTransaction");
        Class<?> builder = Class.forName(tx.getName() + "$Builder");
        Object plan = builder.getConstructor().newInstance();
        Object data = overlay.getConstructor(String.class, String.class)
                .newInstance("LineageMotion17", "com.android.launcher3");
        overlay.getMethod("setOwningPackage", String.class).invoke(data, "com.android.shell");
        Object key = overlay.getMethod("getIdentifier").invoke(data);

        if (args.length == 1 && args[0].equals("remove")) {
            builder.getMethod("unregisterFabricatedOverlay", id).invoke(plan, key);
        } else {
            if (args.length < 2) throw new IllegalArgumentException("Expected resource=value pairs");
            Method setFloat = overlay.getMethod("setResourceValue", String.class, float.class, String.class);
            Method setInt = overlay.getMethod("setResourceValue", String.class, int.class, int.class, String.class);
            for (String arg : args) {
                String[] pair = arg.split("=", 2);
                String resource = "com.android.launcher3:" + pair[0];
                if (pair[0].equals("dimen/swipe_up_max_velocity_y_px_per_s")) {
                    if (!"900".equals(pair[1])) throw new IllegalArgumentException(arg);
                    setInt.invoke(data, resource, 16, 900, null);
                } else if (pair[0].equals("dimen/swipe_up_min_velocity_x_px_per_s")
                        || pair[0].equals("dimen/swipe_up_min_velocity_y_px_per_s")) {
                    if (!"0".equals(pair[1])) throw new IllegalArgumentException(arg);
                    setInt.invoke(data, resource, 16, 0, null); // Launcher reads these with getInt.
                } else if (pair[0].equals("dimen/max_depth_blur_radius_enhanced")
                        || pair[0].equals("dimen/max_shadow_radius")) {
                    if (!"0".equals(pair[1])) throw new IllegalArgumentException(arg);
                    overlay.getMethod("setResourceValue", String.class, float.class, int.class, String.class)
                            .invoke(data, resource, 0f, 0, null); // COMPLEX_UNIT_PX
                } else if (pair[0].startsWith("dimen/")) {
                    float v = Float.parseFloat(pair[1]);
                    if (!(v > 0 && v <= 3000)) throw new IllegalArgumentException(arg);
                    setFloat.invoke(data, resource, v, null);
                } else if (pair[0].startsWith("integer/")) {
                    int ms = Integer.parseInt(pair[1]);
                    if (ms < 180 || ms > 800) throw new IllegalArgumentException(arg);
                    setInt.invoke(data, resource, 16, ms, null); // TYPE_INT_DEC
                } else throw new IllegalArgumentException(arg);
            }
            builder.getMethod("registerFabricatedOverlay", overlay).invoke(plan, data);
            builder.getMethod("setEnabled", id, boolean.class, int.class).invoke(plan, key, true, 0);
        }
        Object binder = Class.forName("android.os.ServiceManager")
                .getMethod("getService", String.class).invoke(null, "overlay");
        Class<?> api = Class.forName("android.content.om.IOverlayManager");
        Object service = Class.forName(api.getName() + "$Stub")
                .getMethod("asInterface", Class.forName("android.os.IBinder")).invoke(null, binder);
        api.getMethod("commit", tx).invoke(service, builder.getMethod("build").invoke(plan));
    }
}
