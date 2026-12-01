#!/usr/bin/env python3
"""Compile real LauncherIcon/SerialExecutor against in-memory PM and controller stubs."""
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "tile-app/src/com/ruin/magpie/tile"
FILES = {
    "android/content/ComponentName.java": """package android.content;
public class ComponentName { public ComponentName(Context c,String s) {} }""",
    "android/os/UserManager.java": """package android.os;
public class UserManager { public boolean isSystemUser(){return true;} }""",
    "android/content/Context.java": """package android.content;
import android.content.pm.PackageManager;
import android.os.UserManager;
public class Context {
    public final PackageManager pm = new PackageManager();
    public PackageManager getPackageManager(){return pm;}
    public String getPackageName(){return "com.ruin.magpie.tile";}
    public <T> T getSystemService(Class<T> type){return type.cast(new UserManager());}
}""",
    "android/content/pm/PackageManager.java": """package android.content.pm;
import android.content.ComponentName;
public class PackageManager {
    public static final int COMPONENT_ENABLED_STATE_DEFAULT=0, COMPONENT_ENABLED_STATE_ENABLED=1,
            COMPONENT_ENABLED_STATE_DISABLED=2, COMPONENT_ENABLED_STATE_DISABLED_USER=3, DONT_KILL_APP=1;
    public int state=COMPONENT_ENABLED_STATE_DEFAULT;
    public boolean deny;
    public int getComponentEnabledSetting(ComponentName n){return state;}
    public void setComponentEnabledSetting(ComponentName n,int s,int f){
        if(f!=DONT_KILL_APP)throw new AssertionError("changes must not kill the open settings Activity");
        if(deny)throw new SecurityException("stub rejection");
        state=s;
    }
}""",
    "com/ruin/magpie/tile/Shell.java": """package com.ruin.magpie.tile;
import java.util.ArrayList;
final class Shell {
    interface Callback<T>{ void onResult(T t); }
    static class Result {
        final boolean ok;
        final String out, err;
        Result(boolean ok,String out,String err){this.ok=ok;this.out=out;this.err=err;}
        String trimmed(){return out.trim();}
    }
    static final ArrayList<Runnable> ready=new ArrayList<>();
    static final SerialExecutor ordered=new SerialExecutor(r -> ready.add(r));
    static Result next;
    static String saved;
    static String launcherCommand(boolean hidden){return hidden ? "hidden" : "visible";}
    static void runSerial(final String choice,final Callback<Result> cb){
        ordered.execute(() -> {
            Result r=next; next=null;
            if(r==null){saved=choice; r=new Result(true,choice,"");}
            cb.onResult(r);
        });
    }
    static void completeNewest(){
        if(ready.size()!=1)throw new AssertionError("unexpected queue size="+ready.size());
        ready.remove(ready.size()-1).run();
    }
}""",
    "com/ruin/magpie/tile/LauncherTest.java": """package com.ruin.magpie.tile;
import android.content.Context;
import java.util.ArrayList;
public class LauncherTest {
    private static void check(boolean yes,String why){if(!yes)throw new AssertionError(why);}
    public static void main(String[] args){
        Context c=new Context(); String choice=args[0];
        ArrayList<LauncherIcon.Outcome> replies=new ArrayList<>();
        switch(choice){
          case "no-tile": Shell.next=new Shell.Result(false,"no_tile",""); break;
          case "unknown-layout": Shell.next=new Shell.Result(false,"tile_unknown",""); break;
          case "timeout": Shell.next=new Shell.Result(false,"hidden","command timed out"); break;
          case "pm-denied": c.pm.deny=true; break;
        }
        if(!choice.matches("[01]+")){
            LauncherIcon.setHidden(c,true,replies::add);
            Shell.completeNewest();
            LauncherIcon.Outcome want = choice.equals("no-tile") ? LauncherIcon.Outcome.ADD_TILE_FIRST
                    : choice.equals("unknown-layout") ? LauncherIcon.Outcome.TILE_PLACEMENT_UNKNOWN
                    : choice.equals("pm-denied") ? LauncherIcon.Outcome.SAVED_NOT_APPLIED
                    : LauncherIcon.Outcome.UNCONFIRMED;
            check(replies.size()==1 && replies.get(0)==want,"wrong outcome: "+replies);
            check(Boolean.FALSE.equals(LauncherIcon.isHidden(c)),"alias changed despite failure");
            check((Shell.saved!=null)==choice.equals("pm-denied"),"controller preference mismatch");
        }else{
            for(int i=0;i<choice.length();i++)LauncherIcon.setHidden(c,choice.charAt(i)=='1',replies::add);
            check(Boolean.FALSE.equals(LauncherIcon.isHidden(c)),"alias changed before persistence");
            while(!Shell.ready.isEmpty())Shell.completeNewest();
            boolean last=choice.charAt(choice.length()-1)=='1';
            check(Boolean.valueOf(last).equals(LauncherIcon.isHidden(c)),"alias differs from last choice");
            check((last?"hidden":"visible").equals(Shell.saved),"preference differs from last choice");
            check(replies.size()==choice.length(),"missing replies");
            for(LauncherIcon.Outcome reply:replies)check(reply==LauncherIcon.Outcome.APPLIED,"failed to change alias");
        }
    }
}""",
}


class LauncherRegression(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = tempfile.TemporaryDirectory(prefix="magpie-launcher-test.")
        cls.addClassCleanup(tmp.cleanup)
        work = Path(tmp.name)
        for name, content in FILES.items():
            path = work / "src" / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content, encoding="utf-8")
        cls.classes = work / "classes"
        cls.classes.mkdir()
        result = subprocess.run(["javac", "-encoding", "UTF-8", "-d", cls.classes,
                                 *sorted((work / "src").rglob("*.java")),
                                 SRC / "LauncherIcon.java", SRC / "SerialExecutor.java"],
                                capture_output=True, text=True, timeout=90)
        if result.returncode:
            raise AssertionError(result.stdout + result.stderr)

    def check_case(self, choice):
        result = subprocess.run(["java", "-cp", self.classes, "com.ruin.magpie.tile.LauncherTest", choice],
                                capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_hide_then_show(self):
        self.check_case("10")

    def test_show_then_hide(self):
        self.check_case("01")

    def test_many_rapid_choices(self):
        self.check_case("101001101010")

    def test_hiding_requires_placed_tile(self):
        self.check_case("no-tile")

    def test_unknown_placement_has_distinct_feedback_and_keeps_entry(self):
        self.check_case("unknown-layout")

    def test_timeout_never_changes_alias(self):
        self.check_case("timeout")

    def test_applied_and_saved_are_distinct(self):
        self.check_case("pm-denied")


if __name__ == "__main__":
    unittest.main(verbosity=2)
