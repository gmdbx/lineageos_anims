"""Desktop test of production callbacks. Replace Android/LSPosed with local test doubles."""
from pathlib import Path
from tempfile import TemporaryDirectory
import zipfile, subprocess, struct

root = Path(__file__).resolve().parents[1]
apk = root/'LineageMotionFix-v1.0.0-beta12.apk'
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
'android.view.MotionEvent':'''
public static final int ACTION_DOWN=0,ACTION_MOVE=2;
public int action;
public MotionEvent(int a){action=a;}
public int getActionMasked(){return action;}''',
'android.view.View':'''
public boolean shown=true,attached=true;
public boolean isShown(){return shown;}
public boolean isAttachedToWindow(){return attached;}
public Runnable scheduled;
public boolean postDelayed(Runnable r,long ms){assert ms==96; scheduled=r;return true;}
public boolean removeCallbacks(Runnable r){scheduled=null;return true;}''',
'com.android.launcher3.views.BaseDragLayer':'''
public boolean dispatchTouchEvent(android.view.MotionEvent e){return true;}''',
'com.android.launcher3.views.ListenerView':'''
public boolean onControllerInterceptTouchEvent(android.view.MotionEvent e){return false;}''',
'com.android.launcher3.views.FloatingIconView extends android.view.View':'''
public boolean mIsOpening;
public ListenerView mListenerView=new ListenerView();
public android.view.View mOriginalIcon=new android.view.View();
public int finishes;
public Runnable mFastFinishRunnable=()->finishes++;
public void fastFinish(){mFastFinishRunnable.run();}''',
'android.view.Choreographer':'''
public interface FrameCallback {void doFrame(long nanos);}
static Choreographer frame=new Choreographer();
public static Choreographer getInstance(){return frame;}
static java.util.ArrayList<FrameCallback> calls=new java.util.ArrayList<>();
public void postFrameCallback(FrameCallback call){calls.add(call);}
public static void pulse(long ms){
    android.view.animation.AnimationUtils.now=ms;
    var copy=new java.util.ArrayList<>(calls); calls.clear();
    for(var call: copy) call.doFrame(ms*1000000);
}''',
'com.android.quickstep.SwipeUpAnimationLogic':'''
public static class HomeAnimationFactory {
    public boolean icon=true;
    public boolean isAnimatingIntoIcon(){return icon;}
}
public static class State {public Object mEndTarget;}
public State mGestureState=new State();
public boolean mIsSwipeForSplit;
public Object[] mRemoteTargetHandles=new Object[1];''',
'android.os.SystemClock':'''
public static long uptimeMillis(){return android.view.animation.AnimationUtils.now;}''',
'android.view.RemoteAnimationTarget':'',
'android.graphics.Rect':'''
public int left,top,right=1080,bottom=2400;
public int width(){return right-left;}
public int height(){return bottom-top;}''',
'android.graphics.Matrix':'''
public float[] v={1,0,0,0,1,0,0,0,1};
public void setValues(float[] data){System.arraycopy(data,0,v,0,9);}
public void getValues(float[] data){System.arraycopy(v,0,data,0,9);}''',
'com.android.quickstep.util.TaskViewSimulator':'''
public android.graphics.Matrix mMatrix=new android.graphics.Matrix();
public android.graphics.Rect mTmpCropRect=new android.graphics.Rect(), mThumbnailPosition=new android.graphics.Rect();
public void onBuildTargetParams(Object builder,android.view.RemoteAnimationTarget app,Object params){}
public float render(float scale){
    mMatrix.setValues(new float[]{scale,0,(1-scale)*540,0,scale,(1-scale)*250,0,0,1});
    de.robv.android.xposed.XposedBridge.before("onBuildTargetParams",this);
    return mMatrix.v[0];
}''',
'com.android.quickstep.AbsSwipeUpHandler extends SwipeUpAnimationLogic':'''
public boolean mIsTransientTaskbar;
public Object mRecentsAnimationTargets=new Object();
public float requested, sent;
public int draws;
public com.android.quickstep.util.TaskViewSimulator sim=new com.android.quickstep.util.TaskViewSimulator();
public void onGestureStarted(boolean likely){}
public Object[] createWindowAnimationToHome(float start,HomeAnimationFactory f){return null;}
public void applyScrollAndTransform(){
    draws++;
    var scope=de.robv.android.xposed.XposedBridge.before("applyScrollAndTransform",this);
    if(mGestureState.mEndTarget==null) sent=sim.render(requested);
    de.robv.android.xposed.XposedBridge.after("applyScrollAndTransform",scope);
}
public float release(float scale,HomeAnimationFactory f){
    mGestureState.mEndTarget=new Object();
    var scope=de.robv.android.xposed.XposedBridge.before("createWindowAnimationToHome",this,1.3f,f);
    applyScrollAndTransform();
    sent=sim.render(scale);
    de.robv.android.xposed.XposedBridge.after("createWindowAnimationToHome",scope);
    return sim.mMatrix.v[0];
}''',
'com.android.quickstep.LauncherSwipeHandlerV2 extends AbsSwipeUpHandler':'',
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
    public Object thisObject, result; public Object[] args;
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
public static XC_MethodHook.MethodHookParam before(String name,Object obj,Object... args){
    XC_MethodHook.MethodHookParam p=new XC_MethodHook.MethodHookParam();
    p.args=args; p.thisObject=obj; hooks.get(name).beforeHookedMethod(p); return p;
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
import com.android.quickstep.LauncherSwipeHandlerV2;
import com.android.quickstep.SwipeUpAnimationLogic.HomeAnimationFactory;
import static android.view.Choreographer.pulse;

public class Test {
    static boolean show(RectFSpringAnim a){return !before("onUpdate",a).skip;}
    public static void main(String[] args) {
        Hooks hooks=new Hooks();
        LoadPackageParam p=new LoadPackageParam();
        p.processName+=":other"; hooks.handleLoadPackage(p); assert count()==0;
        p.processName=p.packageName;
        android.os.Build.VERSION.SDK_INT=36; hooks.handleLoadPackage(p); assert count()==0;
        android.os.Build.VERSION.SDK_INT=37; hooks.handleLoadPackage(p); assert count()==10;
        var layer=new com.android.launcher3.views.BaseDragLayer();
        var view=new com.android.launcher3.views.FloatingIconView();
        var down=new android.view.MotionEvent(0);
        assert !before("fastFinish",view).skip;
        for(int action:new int[]{1,3,5,96,97,98}){
            int old=view.finishes;
            var dispatch=before("dispatchTouchEvent",layer,down);
            var intercept=before("onControllerInterceptTouchEvent",view.mListenerView,down);
            view.mIsOpening=true; assert !before("fastFinish",view).skip;
            view.mIsOpening=false; view.mOriginalIcon.shown=false;
            assert !before("fastFinish",view).skip;
            view.mOriginalIcon.shown=true;
            assert before("fastFinish",view).skip;
            assert view.finishes==old && !dispatch.skip && !intercept.skip;
            after("onControllerInterceptTouchEvent",intercept);
            after("dispatchTouchEvent",dispatch);
            Runnable timer=view.scheduled;
            before("dispatchTouchEvent",layer,new android.view.MotionEvent(2));
            assert view.finishes==old;
            if(action==97)view.mFastFinishRunnable=()->view.finishes+=1;
            if(action==98)view.mFastFinishRunnable=null;
            if(action<96)before("dispatchTouchEvent",layer,new android.view.MotionEvent(action));
            else timer.run();
            timer.run();
            assert view.finishes==old+(action>96?0:1);
        }
        System.out.println("PASS: UP, CANCEL, multitouch, timeout, recycled icon, natural finish");
        assert before("getBackgroundAnimator",null).result instanceof android.animation.AnimatorSet;
        var icon=new HomeAnimationFactory();
        var widget=new HomeAnimationFactory(); widget.icon=false;
        var late=new LauncherSwipeHandlerV2();
        pulse(0); before("onGestureStarted",late,false); pulse(106);
        float start=late.release(.67f,icon);
        assert Math.abs(start-.956f)<.00001f && start==late.sent;
        assert Math.abs(late.sim.mMatrix.v[2]-(1-start)*540)<.001f;
        assert Math.abs(late.sim.mMatrix.v[5]-(1-start)*250)<.001f;
        assert android.util.Log.events.contains("handoff.used 330 44 106");
        assert late.sim.render(.67f)==.67f;
        assert new LauncherSwipeHandlerV2().release(.67f,widget)==.67f;
        System.out.printf("Late delivery: requested %.1f%%, surface %.1f%%, spring start %.1f%%%n",67f,100*late.sent,100*start);
        for(int hz:new int[]{60,90,120,144}) {
            pulse(0);
            var held=new LauncherSwipeHandlerV2();
            held.requested=.63f; held.applyScrollAndTransform();
            assert held.sent>.955f;
            held.applyScrollAndTransform(); assert held.sent>.955f;
            for(int i=1;i<=16;i++){
                float previous=held.sent;
                pulse(Math.round(i*1000f/hz));
                assert held.sent<=previous && held.sent>=held.requested;
                assert previous-held.sent<.089f;
            }
            assert held.sent==held.requested;
            int calls=held.draws; pulse(300); assert held.draws==calls;
        }
        var batch=new LauncherSwipeHandlerV2();
        for(float requested: new float[]{.98f,.96f,.94f,.92f,.9f,.88f,.86f}) {
            batch.requested=requested; batch.applyScrollAndTransform();
            assert batch.sent>=.9559f;
        }
        assert batch.release(.64f,icon)>=.9559f;
        var normal=new LauncherSwipeHandlerV2();
        normal.requested=.98f; normal.applyScrollAndTransform();
        assert normal.sent==.98f && normal.release(.96f,icon)==.96f;
        assert android.util.Log.events.contains("handoff.pass");
        var fast=new LauncherSwipeHandlerV2();
        fast.requested=.64f; fast.applyScrollAndTransform();
        float sent=fast.sent;
        assert fast.release(.6f,icon)==sent;
        pulse(317); assert fast.draws==2;
        var cancelled=new LauncherSwipeHandlerV2();
        cancelled.requested=.5f; cancelled.applyScrollAndTransform();
        cancelled.mRecentsAnimationTargets=null; pulse(334); assert cancelled.draws==1;
        var split=new LauncherSwipeHandlerV2();
        split.mIsSwipeForSplit=true; split.requested=.5f; split.applyScrollAndTransform();
        assert split.sent==.5f;
        split.mIsSwipeForSplit=false; split.mIsTransientTaskbar=true; split.applyScrollAndTransform();
        assert split.sent==.5f;
        split.mIsTransientTaskbar=false; split.mRemoteTargetHandles=new Object[2];
        split.applyScrollAndTransform(); assert split.sent==.5f;
        var cropped=new LauncherSwipeHandlerV2();
        cropped.sim.mTmpCropRect.top=480;
        assert cropped.release(.64f,icon)==.64f;
        assert android.util.Log.events.contains("handoff.unseen");
        System.out.println("PASS: delayed targets, nested handoff, held finger, normal input, cancellation, exclusions");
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
        assert android.util.Log.events.contains("pulse 17");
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
        package, cls=name.split()[0].rsplit('.',1)
        cls += name[len(name.split()[0]):]
        kind='interface' if cls.startswith('IXposed') else 'class'
        (folder/(cls.split()[0]+'.java')).write_text(f'package {package}; public {kind} {cls} {{ {body} }}')
    (folder/'Test.java').write_text(main)
    subprocess.run(['java','-jar',root/'build/ecj.jar','-11','-proc:none','-warn:none','-d',folder,
        *folder.glob('*.java'),*(root/'addon/src').glob('*.java')],check=True)
    subprocess.run(['java','-ea','-cp',folder,'Test'],check=True)
