"""Desktop test of production callbacks. Replace Android/LSPosed with local test doubles."""
from pathlib import Path
from tempfile import TemporaryDirectory
import zipfile, subprocess, struct

root = Path(__file__).resolve().parents[1]
apk = root/'LineageMotionFix-v1.0.0-beta9.apk'
with zipfile.ZipFile(apk) as z:
    assert z.testzip() is None
    assert set(z.namelist()) == {'AndroidManifest.xml','resources.arsc','classes.dex','assets/xposed_init'}
    assert z.read('assets/xposed_init').strip() == b'io.github.gmdbx.lineagemotion.Hooks'
    assert b'Lio/github/gmdbx/lineagemotion/Hooks;' in z.read('classes.dex')
    assert b'io.github.gmdbx.lineagemotion.hooks' not in z.read('assets/xposed_init')
    entry = z.getinfo('resources.arsc')
    off = entry.header_offset
    assert (off+30+sum(struct.unpack_from('<HH',apk.read_bytes(),off+26))) % 4 == 0
    assert entry.compress_type == zipfile.ZIP_STORED
def dump(*args):
    return subprocess.check_output([root/'build/aapt2','dump',*args,apk],text=True)
assert "uses-permission:" not in dump('badging')
assert '["com.android.launcher3"]' in dump('resources')
print('PASS: LSPosed APK, assets, alignment, scope, no permissions',flush=True)

stubs = {
'android.os.Build':'public static class VERSION { public static int SDK_INT=37; }',
'android.animation.Animator':'',
'android.animation.AnimatorSet extends Animator':'',
'android.view.animation.AnimationUtils':'''
public static long now;
public static long currentAnimationTimeMillis(){return now;}''',
'android.graphics.RectF':'''
public float left=20, right=80, top=700, bottom=800;
public boolean isEmpty(){return left>=right||top>=bottom;}
public float centerX(){return (left+right)/2;}
public float centerY(){return (top+bottom)/2;}''',
'android.util.Log':'''
public static String events="";
public static int i(String tag,String s){events+=s+" ";return 0;}
public static int w(String tag,String s){return i(tag,s);}''',
'de.robv.android.xposed.callbacks.XC_LoadPackage':'''
public static class LoadPackageParam {
    public String packageName="com.android.launcher3",processName=packageName;
    public ClassLoader classLoader=getClass().getClassLoader();
}''',
'de.robv.android.xposed.IXposedHookLoadPackage':'''
void handleLoadPackage(de.robv.android.xposed.callbacks.XC_LoadPackage.LoadPackageParam p);''',
'de.robv.android.xposed.XC_MethodHook':'''
public static class MethodHookParam {
    public Object thisObject, result;
    public boolean skip;
    public void setResult(Object r) { result=r; skip=true; }
}
public class Unhook { public void unhook(){} }
protected void beforeHookedMethod(MethodHookParam p){}
protected void afterHookedMethod(MethodHookParam p){}''',
'de.robv.android.xposed.XposedBridge':'''
static java.util.Map<String,XC_MethodHook> hooks=new java.util.HashMap<>();
public static void log(String s){}
public static XC_MethodHook.Unhook hookMethod(java.lang.reflect.Member m, XC_MethodHook h){
    hooks.put(m.getName(),h); return h.new Unhook();
}
public static XC_MethodHook.MethodHookParam before(String name,Object obj){
    XC_MethodHook.MethodHookParam p=new XC_MethodHook.MethodHookParam();
    p.thisObject=obj; hooks.get(name).beforeHookedMethod(p); return p;
}
public static void after(String name,XC_MethodHook.MethodHookParam p){
    hooks.get(name).afterHookedMethod(p);
}
public static int count(){return hooks.size();}''',
'com.android.launcher3.QuickstepTransitionManager':'''
private android.animation.Animator getBackgroundAnimator(){ return null; }''',
'com.android.quickstep.util.RectFSpringAnim':'''
public boolean mAnimsStarted=true, mRectXAnimEnded,mRectYAnimEnded,mRectScaleAnimEnded;
public float mCurrentCenterX, mCurrentY;
public int mTracking;
public android.graphics.RectF mTargetRect=new android.graphics.RectF();
private void onUpdate(){}
public void end(){}'''
}

main = """
import android.view.animation.AnimationUtils;
import static de.robv.android.xposed.XposedBridge.*;
import de.robv.android.xposed.callbacks.XC_LoadPackage.LoadPackageParam;
import com.android.quickstep.util.RectFSpringAnim;
import io.github.gmdbx.lineagemotion.Hooks;

public class Test {
    static boolean show(RectFSpringAnim a){return !before("onUpdate",a).skip;}
    public static void main(String[] args) {
        Hooks hooks=new Hooks();
        LoadPackageParam p=new LoadPackageParam();
        p.processName+=":other"; hooks.handleLoadPackage(p); assert count()==0;
        p.processName=p.packageName;
        android.os.Build.VERSION.SDK_INT=36; hooks.handleLoadPackage(p); assert count()==0;
        android.os.Build.VERSION.SDK_INT=37; hooks.handleLoadPackage(p); assert count()==3;
        assert before("getBackgroundAnimator",null).result instanceof android.animation.AnimatorSet;
        for (int hz : new int[]{60,90,120,144}) {
            RectFSpringAnim a=new RectFSpringAnim(), b=new RectFSpringAnim();
            for(int i=0;i<hz;i++){
                AnimationUtils.now=i*1000/hz;
                assert !show(a); assert !show(b);
                assert !show(a); assert !show(b);
                assert show(b); assert show(a);
            }
            AnimationUtils.now+=17;
            assert !show(a); a.mRectXAnimEnded=true; assert !show(a); assert show(a);
            AnimationUtils.now+=17;
            assert !show(a); a.mRectYAnimEnded=true; assert show(a);
            AnimationUtils.now+=17; assert show(a);
            AnimationUtils.now+=17; a.mRectXAnimEnded=false; assert !show(a); assert show(a);
        }
        for (int mode=0;mode<3;mode++) {
            RectFSpringAnim a=new RectFSpringAnim();
            a.mTracking=mode;
            assert !show(a);
            a.mTargetRect.left=40;
            var call=before("end",a);
            assert a.mCurrentCenterX==60 && a.mCurrentY==700+50*mode;
            assert show(a); after("end",call);
            a.mAnimsStarted=false;
            assert show(a);
        }
        assert android.util.Log.events.contains("home.used");
        RectFSpringAnim c=new RectFSpringAnim();
        assert !show(c); AnimationUtils.now+=16; assert show(c);
        assert android.util.Log.events.contains("home.off");
        assert show(new RectFSpringAnim());
        System.out.println("PASS: scope, open path, simultaneous springs, early finishes, retarget, interrupted end, fallback");
    }
}
"""
with TemporaryDirectory() as tmp:
    folder=Path(tmp)
    for name, body in stubs.items():
        package, cls=name.rsplit('.',1)
        kind='interface' if cls.startswith('IXposed') else 'class'
        (folder/(cls.split()[0]+'.java')).write_text(f'package {package}; public {kind} {cls} {{ {body} }}')
    (folder/'Test.java').write_text(main)
    subprocess.run(['java','-jar',root/'build/ecj.jar','-11','-proc:none','-warn:none','-d',folder,
        *folder.glob('*.java'),*(root/'addon/src').glob('*.java')],check=True)
    subprocess.run(['java','-ea','-cp',folder,'Test'],check=True)
