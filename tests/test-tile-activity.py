#!/usr/bin/env python3
"""Host behavior tests for the production MainActivity (Python 3 + JDK only).

Compile MainActivity, its real status classifier, and SelfCheck from source.
Android APIs and Shell are memory-only stubs; the unrelated LauncherIcon is
also stubbed out. Tests drive lifecycle callbacks and actual button listeners,
then complete fake requests in a chosen order on the same thread. No device,
su, service commands, Android SDK, or network is needed.

Run: python3 tests/test-tile-activity.py
"""
import json
import shutil
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = "com.ruin.magpie.tile"
PACKAGE_PATH = PACKAGE.replace(".", "/")
SOURCE = ROOT / "tile-app/src" / PACKAGE_PATH

# Keep only the stub behavior that the tests observe: the content view tree,
# text/visibility/enabled state, clicks, and deferred Shell callbacks.
STUBS = {
    "android/content/Context.java": '''
package android.content;
import android.content.res.Resources;
import com.ruin.magpie.tile.R;
public class Context {
    public Resources getResources() { return new Resources(); }
    public Context getApplicationContext() { return this; }
    public String getString(int id) { return R.text(id); }
    public String getString(int id, Object... args) { return String.format(getString(id), args); }
}
''',
    "android/content/res/Resources.java": '''
package android.content.res;
import android.util.DisplayMetrics;
public class Resources {
    public DisplayMetrics getDisplayMetrics() { return new DisplayMetrics(); }
}
''',
    "android/util/DisplayMetrics.java": '''
package android.util;
public class DisplayMetrics { public float density = 1f; }
''',
    "android/app/Activity.java": '''
package android.app;
import android.content.Context;
import android.content.Intent;
import android.os.Bundle;
import android.view.View;
public class Activity extends Context {
    public View contentView;
    public boolean finishing, destroyed, windowFocus = true;
    public RuntimeException navigationFailure;
    public int launched;
    public Intent lastIntent;
    protected void onCreate(Bundle state) {}
    protected void onResume() {}
    protected void onPause() {}
    protected void onDestroy() { destroyed = true; }
    public void setContentView(View view) { contentView = view; }
    public boolean isFinishing() { return finishing; }
    public boolean isDestroyed() { return destroyed; }
    public boolean hasWindowFocus() { return windowFocus; }
    public void startActivity(Intent intent) {
        if (navigationFailure != null) throw navigationFailure;
        launched++;
        lastIntent = intent;
    }
}
''',
    "android/content/Intent.java": '''
package android.content;
import android.net.Uri;
public class Intent {
    public static final String ACTION_VIEW = "view", CATEGORY_BROWSABLE = "browsable";
    public final String action;
    public final Uri uri;
    public String category;
    public Intent(String action, Uri uri) { this.action = action; this.uri = uri; }
    public Intent addCategory(String value) { category = value; return this; }
}
''',
    "android/content/ActivityNotFoundException.java": '''
package android.content;
public class ActivityNotFoundException extends RuntimeException {}
''',
    "android/net/Uri.java": '''
package android.net;
public class Uri {
    private final String value;
    private Uri(String value) { this.value = value; }
    public static Uri parse(String uri) { return new Uri(uri); }
    public String toString() { return value; }
}
''',
    "android/os/Bundle.java": "package android.os; public class Bundle {}\n",
    "android/os/Build.java": '''
package android.os;
public class Build {
    public static class VERSION { public static final int SDK_INT = 35; }
    public static class VERSION_CODES { public static final int Q = 29, R = 30; }
}
''',
    "android/os/Looper.java": '''
package android.os;
public class Looper { public static Looper getMainLooper() { return new Looper(); } }
''',
    "android/os/Handler.java": '''
package android.os;
public class Handler {
    public Handler(Looper looper) {}
    public boolean postDelayed(Runnable action, long delay) {
        throw new AssertionError("unexpected tile retry");
    }
}
''',
    "android/os/SystemClock.java": '''
package android.os;
public class SystemClock { public static long elapsedRealtime() { return 0L; } }
''',
    "android/graphics/Insets.java": '''
package android.graphics;
public class Insets { public int left, top, right, bottom; }
''',
    "android/graphics/drawable/Icon.java": '''
package android.graphics.drawable;
import android.content.Context;
public class Icon {
    public static Icon createWithResource(Context context, int resource) { return new Icon(); }
}
''',
    "android/view/DisplayCutout.java": '''
package android.view;
public class DisplayCutout {
    public int getSafeInsetLeft() { return 0; }
    public int getSafeInsetTop() { return 0; }
    public int getSafeInsetRight() { return 0; }
    public int getSafeInsetBottom() { return 0; }
}
''',
    "android/view/WindowInsets.java": '''
package android.view;
import android.graphics.Insets;
public class WindowInsets {
    public static class Type {
        public static int systemBars() { return 1; }
        public static int displayCutout() { return 2; }
    }
    public Insets getInsets(int mask) { return new Insets(); }
    public int getSystemWindowInsetLeft() { return 0; }
    public int getSystemWindowInsetTop() { return 0; }
    public int getSystemWindowInsetRight() { return 0; }
    public int getSystemWindowInsetBottom() { return 0; }
    public DisplayCutout getDisplayCutout() { return null; }
}
''',
    "android/view/View.java": '''
package android.view;
import android.content.Context;
public class View {
    public static final int VISIBLE = 0, GONE = 8;
    public interface OnClickListener { void onClick(View view); }
    public interface OnApplyWindowInsetsListener {
        WindowInsets onApplyWindowInsets(View view, WindowInsets insets);
    }
    private boolean enabled = true;
    private int visibility = VISIBLE;
    private OnClickListener click;
    public View(Context context) {}
    public void setPadding(int l, int t, int r, int b) {}
    public void setAlpha(float value) {}
    public void setOnApplyWindowInsetsListener(OnApplyWindowInsetsListener listener) {}
    public void setOnClickListener(OnClickListener listener) { click = listener; }
    public void setEnabled(boolean value) { enabled = value; }
    public boolean isEnabled() { return enabled; }
    public void setVisibility(int value) { visibility = value; }
    public int getVisibility() { return visibility; }
    public boolean userClick() {
        if (!enabled || visibility != VISIBLE || click == null) return false;
        click.onClick(this);
        return true;
    }
}
''',
    "android/view/ViewGroup.java": '''
package android.view;
import android.content.Context;
import java.util.ArrayList;
import java.util.List;
public class ViewGroup extends View {
    public static class LayoutParams {
        public static final int MATCH_PARENT = -1, WRAP_CONTENT = -2;
        public LayoutParams(int width, int height) {}
    }
    private final List<View> children = new ArrayList<>();
    public ViewGroup(Context context) { super(context); }
    public void addView(View child) { children.add(child); }
    public void addView(View child, LayoutParams params) { addView(child); }
    public int getChildCount() { return children.size(); }
    public View getChildAt(int index) { return children.get(index); }
}
''',
    "android/widget/TextView.java": '''
package android.widget;
import android.content.Context;
import android.view.View;
public class TextView extends View {
    private final Context context;
    private CharSequence text = "";
    public TextView(Context context) { super(context); this.context = context; }
    public void setText(int id) { setText(context.getString(id)); }
    public void setText(CharSequence value) { text = value; }
    public CharSequence getText() { return text; }
    public void setTextSize(float size) {}
}
''',
    "android/widget/Button.java": '''
package android.widget;
import android.content.Context;
public class Button extends TextView { public Button(Context context) { super(context); } }
''',
    "android/widget/LinearLayout.java": '''
package android.widget;
import android.content.Context;
import android.view.ViewGroup;
public class LinearLayout extends ViewGroup {
    public static final int VERTICAL = 1;
    public static class LayoutParams extends ViewGroup.LayoutParams {
        public int topMargin;
        public LayoutParams(int width, int height) { super(width, height); }
    }
    public LinearLayout(Context context) { super(context); }
    public void setOrientation(int orientation) {}
}
''',
    "android/widget/ScrollView.java": '''
package android.widget;
import android.content.Context;
import android.view.ViewGroup;
public class ScrollView extends ViewGroup { public ScrollView(Context context) { super(context); } }
''',
    "android/service/quicksettings/Tile.java": '''
package android.service.quicksettings;
import android.graphics.drawable.Icon;
public class Tile {
    public static final int STATE_UNAVAILABLE = 0, STATE_INACTIVE = 1, STATE_ACTIVE = 2;
    public void setLabel(CharSequence text) {}
    public void setSubtitle(CharSequence text) {}
    public void setStateDescription(CharSequence text) {}
    public void setIcon(Icon icon) {}
    public void setState(int state) {}
    public void updateTile() {}
}
''',
    "android/service/quicksettings/TileService.java": '''
package android.service.quicksettings;
import android.content.Context;
public class TileService extends Context {
    public void onStartListening() {}
    public void onStopListening() {}
    public void onDestroy() {}
    public void onTileRemoved() {}
    public void onClick() {}
    public Tile getQsTile() { throw new AssertionError("unexpected tile access"); }
    public boolean isLocked() { throw new AssertionError("unexpected lock query"); }
    public void unlockAndRun(Runnable action) { throw new AssertionError("unexpected unlock"); }
    public void stopSelf() {}
}
''',
    f"{PACKAGE_PATH}/LauncherIcon.java": '''
package com.ruin.magpie.tile;
import android.content.Context;
final class LauncherIcon {
    enum Outcome { APPLIED, ADD_TILE_FIRST, TILE_PLACEMENT_UNKNOWN, SAVED_NOT_APPLIED, UNCONFIRMED }
    static boolean isSupported(Context context) { return false; }
    static Boolean isHidden(Context context) { throw new AssertionError("unexpected launcher read"); }
    static void setHidden(Context context, boolean hidden, Shell.Callback<Outcome> callback) {
        throw new AssertionError("unexpected launcher change");
    }
}
''',
    f"{PACKAGE_PATH}/Shell.java": '''
package com.ruin.magpie.tile;
import java.util.ArrayList;
import java.util.List;
final class Shell {
    interface Callback<T> { void onResult(T result); }
    static final class Result {
        final boolean ok;
        final String out, err;
        Result(boolean success, String stdout, String stderr) {
            ok = success;
            out = stdout;
            err = stderr;
        }
        String trimmed() { return out == null ? "" : out.trim(); }
    }
    private static final List<Callback<Result>> reads = new ArrayList<>();
    private static final List<Callback<Result>> grants = new ArrayList<>();
    private static final List<Callback<Result>> panels = new ArrayList<>();
    private static final List<Callback<Result>> checks = new ArrayList<>();
    static boolean failPanelDispatch, failCheckDispatch;
    static String statusCommand() { return "fake-status"; }
    static String toggleIfCommand(String state) { return "fake-toggle:" + state; }
    static String panelUrlCommand() { return "fake-panel-url"; }
    // Address validation itself is covered by the real ShellTest. This harness
    // needs only one approved fixture and a failure, never a real controller.
    static String verifiedPanelUrl(Result result) {
        return result != null && result.ok && "http://127.0.0.1:3430/".equals(result.trimmed())
                ? result.trimmed() : null;
    }
    static void run(String command, Callback<Result> callback) {
        if (statusCommand().equals(command)) reads.add(callback);
        else if (panelUrlCommand().equals(command)) {
            if (failPanelDispatch) throw new IllegalStateException("fixture dispatch failure");
            panels.add(callback);
        } else if (SelfCheck.command().equals(command)) {
            if (failCheckDispatch) throw new IllegalStateException("fixture dispatch failure");
            checks.add(callback);
        } else throw new AssertionError("unexpected shell request: " + command);
    }
    static void grant(Callback<Result> callback) { grants.add(callback); }
    static int readCount() { return reads.size(); }
    static int grantCount() { return grants.size(); }
    static int panelCount() { return panels.size(); }
    static int checkCount() { return checks.size(); }
    // Repeat delivery intentionally models callbacks already queued before
    // invalidation, as well as accidental double completion.
    static void finishPanel(int index, Result result) { panels.get(index).onResult(result); }
    static void finishCheck(int index, Result result) { checks.get(index).onResult(result); }
    static void finishRead(int index, Result result) { finish(reads, index, result); }
    static void finishGrant(Result result) { finish(grants, 0, result); }
    private static void finish(List<Callback<Result>> requests, int index, Result result) {
        Callback<Result> callback = requests.set(index, null);
        if (callback == null) throw new AssertionError("request " + index + " already completed");
        callback.onResult(result);
    }
}
''',
}

HARNESS = '''
package com.ruin.magpie.tile;

import android.os.Bundle;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;

public final class TileActivityHarness {
    private static final Shell.Result RUNNING = new Shell.Result(true, "running", "");
    private static final Shell.Result STOPPED = new Shell.Result(true, "stopped", "");
    private static final Shell.Result NO_ROOT = new Shell.Result(false, "", "no su");
    private static final Shell.Result PANEL = new Shell.Result(true, "http://127.0.0.1:3430/", "");
    private static final Shell.Result CHECK_MISSING = new Shell.Result(true, "mod=0\\ndone=1", "");
    private static final Shell.Result CHECK_OLD = new Shell.Result(true, "mod=1\\nold=1\\ndone=1", "");

    private static void check(boolean condition, String message) {
        if (!condition) throw new AssertionError(message);
    }

    private static void expectRequests(int reads, int grants) {
        check(Shell.readCount() == reads, "expected " + reads + " reads, got " + Shell.readCount());
        check(Shell.grantCount() == grants, "expected " + grants + " grants, got " + Shell.grantCount());
    }

    private static final class Screen {
        final MainActivity activity = new MainActivity();
        final List<TextView> labels = new ArrayList<>();
        final List<Button> buttons = new ArrayList<>();
        final Button refresh, grant, panel, checkButton;

        Screen() {
            activity.onCreate(new Bundle());
            collect(activity.contentView);
            refresh = button(R.string.btn_refresh_status);
            grant = button(R.string.btn_grant);
            panel = button(R.string.btn_open_panel);
            checkButton = button(R.string.btn_check);
        }

        private void collect(View view) {
            if (view instanceof Button) buttons.add((Button) view);
            else if (view instanceof TextView) labels.add((TextView) view);
            if (view instanceof ViewGroup) {
                ViewGroup group = (ViewGroup) view;
                for (int i = 0; i < group.getChildCount(); i++) collect(group.getChildAt(i));
            }
        }

        private Button button(int label) {
            String text = activity.getString(label);
            for (Button button : buttons) if (text.contentEquals(button.getText())) return button;
            throw new AssertionError("missing button: " + text);
        }

        void resume() { activity.onResume(); }
        void pause() { activity.onPause(); }
        void destroy() { activity.onDestroy(); }
        void expectPanelEnabled(boolean enabled) {
            check(panel.isEnabled() == enabled, "panel button should be enabled=" + enabled);
        }
        void expectCheckEnabled(boolean enabled) {
            check(checkButton.isEnabled() == enabled, "check button should be enabled=" + enabled);
        }
        void expectLabel(String text) {
            check(visibleLabels().stream().anyMatch(line -> line.contains(text)), "missing label: " + text);
        }
        void forceRequest(String method) {
            // Bypass Android's disabled-button filtering to test the independent
            // busy guard too, not just View.setEnabled(false).
            try {
                java.lang.reflect.Method action = MainActivity.class.getDeclaredMethod(method);
                action.setAccessible(true);
                action.invoke(activity);
            } catch (ReflectiveOperationException e) { throw new AssertionError(e); }
        }
        void expectState(int status, int hint) { expectState(activity.getString(status), hint); }
        List<String> visibleLabels() {
            List<String> visible = new ArrayList<>();
            for (TextView label : labels) {
                if (label.getVisibility() == View.VISIBLE) visible.add(label.getText().toString());
            }
            return visible;
        }

        void expectState(String status, int hint) {
            List<String> visible = visibleLabels();
            String hintText = activity.getString(hint);
            check(visible.contains(status), "expected visible status '" + status + "', got " + visible);
            check(visible.contains(hintText), "expected visible hint '" + hintText + "', got " + visible);
        }

        void expectRefresh(boolean enabled) {
            check(refresh.getVisibility() == View.VISIBLE, "refresh button is not visible");
            check(refresh.isEnabled() == enabled, "refresh button should be enabled=" + enabled);
        }

        void expectGrant(boolean enabled, int label) {
            check(grant.getVisibility() == View.VISIBLE, "grant button is not visible");
            check(grant.isEnabled() == enabled, "grant button should be enabled=" + enabled);
            check(activity.getString(label).contentEquals(grant.getText()), "wrong grant label: " + grant.getText());
        }

        void expectGrantHidden() {
            check(grant.getVisibility() != View.VISIBLE, "grant button should be hidden");
        }

        void expectLoading() {
            expectState(R.string.state_loading, R.string.tile_hint);
            expectRefresh(false);
        }

        void expectRunning() {
            expectState(R.string.state_running, R.string.tile_hint);
            expectRefresh(true);
            expectGrantHidden();
        }

        void expectGrantPending() {
            expectRefresh(false);
            expectGrant(false, R.string.state_working);
        }

        void expectGrantDenied() {
            expectState(R.string.root_failed, R.string.tile_hint);
            expectRefresh(true);
            expectGrant(true, R.string.btn_grant);
        }
    }

    private static void reverseStatusCallbacks() {
        Screen ui = new Screen();
        ui.resume();
        ui.resume(); // A later foreground resume can overlap a pending query.
        expectRequests(2, 0);
        ui.expectLoading();
        Shell.finishRead(1, RUNNING);
        ui.expectRunning();
        Shell.finishRead(0, NO_ROOT); // Would change the status, hint, and grant visibility.
        ui.expectRunning();
        expectRequests(2, 0);
    }

    private static void latestFailureCanRetry() {
        Screen ui = new Screen();
        ui.resume();
        ui.resume();
        expectRequests(2, 0);
        // A recognizable word in a failed status command is not a verified result.
        Shell.finishRead(1, new Shell.Result(false, "stopped", "command failed"));
        ui.expectState("状态未知", R.string.status_retry_hint);
        ui.expectRefresh(true);
        ui.expectGrant(true, R.string.btn_grant);

        check(ui.refresh.userClick(), "refresh did not dispatch a click after failure");
        expectRequests(3, 0);
        ui.expectLoading();
        Shell.finishRead(0, RUNNING); // Still cannot repaint or enable refresh during the retry.
        ui.expectLoading();
        Shell.finishRead(2, STOPPED);
        ui.expectState(R.string.state_stopped, R.string.tile_hint);
        ui.expectRefresh(true);
        ui.expectGrantHidden();
        expectRequests(3, 0);
    }

    private static Screen beginGrantWithPendingRead() {
        Screen ui = new Screen();
        ui.resume();
        expectRequests(1, 0);
        Shell.finishRead(0, NO_ROOT);
        ui.expectState(R.string.state_no_root, R.string.root_needed);
        ui.expectGrant(true, R.string.btn_grant);
        ui.resume(); // Leave the latest pre-grant read in flight.
        expectRequests(2, 0);
        ui.expectLoading();
        check(ui.grant.userClick(), "grant did not dispatch a click");
        expectRequests(2, 1);
        ui.expectGrantPending();
        return ui;
    }

    private static void oldReadWhileGrantPending() {
        Screen ui = beginGrantWithPendingRead();
        List<String> before = ui.visibleLabels();
        ui.resume(); // Returning to the Activity during a grant must not issue another read.
        expectRequests(2, 1);
        Shell.finishRead(1, RUNNING);
        ui.expectGrantPending();
        check(before.equals(ui.visibleLabels()), "stale read repainted the Activity during authorization");
        Shell.finishGrant(new Shell.Result(true, "0", ""));
        expectRequests(3, 1);
        ui.expectLoading();
        Shell.finishRead(2, RUNNING);
        ui.expectRunning();
        expectRequests(3, 1);
    }

    private static void oldReadAfterGrantDenied() {
        Screen ui = beginGrantWithPendingRead();
        Shell.finishGrant(NO_ROOT);
        ui.expectGrantDenied();
        Shell.finishRead(1, RUNNING); // No newer status query has run after denial.
        ui.expectGrantDenied();
        expectRequests(2, 1);
    }

    private static Screen ready() {
        Screen ui = new Screen();
        ui.resume();
        Shell.finishRead(0, RUNNING);
        ui.expectRunning();
        return ui;
    }

    private static void duplicatePanelClick() {
        Screen ui = ready();
        check(ui.panel.userClick(), "panel click did not dispatch");
        ui.expectPanelEnabled(false);
        check(!ui.panel.userClick(), "disabled panel accepted a second click");
        ui.forceRequest("openPanel");
        check(Shell.panelCount() == 1, "busy guard queued a duplicate panel request");
        Shell.finishPanel(0, PANEL);
        ui.expectPanelEnabled(true);
        check(ui.activity.launched == 1, "approved panel did not navigate exactly once");
        check("http://127.0.0.1:3430/".equals(ui.activity.lastIntent.uri.toString()), "wrong navigation URL");
        check(android.content.Intent.ACTION_VIEW.equals(ui.activity.lastIntent.action), "wrong action");
        check(android.content.Intent.CATEGORY_BROWSABLE.equals(ui.activity.lastIntent.category), "missing browsable category");
        Shell.finishPanel(0, PANEL);
        check(ui.activity.launched == 1, "duplicate completion navigated twice");
    }

    private static void panelFailuresRestoreButton() {
        Screen ui = ready();
        Shell.Result[] failures = {null, NO_ROOT, new Shell.Result(true, "diagnostic output", ""),
                new Shell.Result(false, PANEL.out, "business failed")};
        for (Shell.Result result : failures) {
            check(ui.panel.userClick(), "panel retry disabled after failure");
            int request = Shell.panelCount() - 1;
            ui.expectPanelEnabled(false);
            Shell.finishPanel(request, result);
            ui.expectPanelEnabled(true);
            ui.expectLabel(ui.activity.getString(R.string.panel_unverified));
            check(ui.activity.launched == 0, "failed/unverified panel navigated");
        }
        for (RuntimeException failure : new RuntimeException[]{
                new android.content.ActivityNotFoundException(), new SecurityException()}) {
            ui.activity.navigationFailure = failure;
            check(ui.panel.userClick(), "navigation retry disabled");
            Shell.finishPanel(Shell.panelCount() - 1, PANEL);
            ui.expectPanelEnabled(true);
            ui.expectLabel(ui.activity.getString(R.string.panel_browser_unavailable, PANEL.out));
        }
        ui.activity.navigationFailure = null;
        check(ui.panel.userClick(), "successful retry disabled");
        Shell.finishPanel(Shell.panelCount() - 1, PANEL);
        check(ui.activity.launched == 1, "panel did not recover from failures");
    }

    private static void panelDispatchFailure() {
        Screen ui = ready();
        Shell.failPanelDispatch = true;
        check(ui.panel.userClick(), "panel dispatch failure not exercised");
        ui.expectPanelEnabled(true);
        ui.expectLabel(ui.activity.getString(R.string.panel_unverified));
        check(Shell.panelCount() == 0, "failed dispatch queued a request");
        Shell.failPanelDispatch = false;
        ui.panel.userClick();
        Shell.finishPanel(0, PANEL);
        check(ui.activity.launched == 1, "panel dispatch failure prevented retry");
    }

    private static void latePanelCallback() {
        Screen ui = ready();
        ui.panel.userClick();
        ui.pause();
        ui.expectPanelEnabled(true);
        ui.resume();
        Shell.finishRead(1, RUNNING);
        ui.panel.userClick();
        check(Shell.panelCount() == 2, "new foreground panel request missing");
        List<String> before = ui.visibleLabels();
        Shell.finishPanel(0, PANEL);
        check(ui.activity.launched == 0, "pre-pause panel callback navigated after resume");
        ui.expectPanelEnabled(false);
        check(before.equals(ui.visibleLabels()), "pre-pause panel callback repainted new request");
        Shell.finishPanel(1, PANEL);
        check(ui.activity.launched == 1, "new panel callback did not navigate");
        ui.expectPanelEnabled(true);
        before = ui.visibleLabels();
        Shell.finishPanel(0, NO_ROOT);
        Shell.finishPanel(1, PANEL);
        check(ui.activity.launched == 1 && before.equals(ui.visibleLabels()), "late/duplicate panel callback changed completed UI");
    }

    private static void duplicateSelfCheck() {
        Screen ui = ready();
        check(ui.checkButton.userClick(), "self-check did not dispatch");
        ui.expectCheckEnabled(false);
        check(!ui.checkButton.userClick(), "disabled self-check accepted a second click");
        ui.forceRequest("runSelfCheck");
        check(Shell.checkCount() == 1, "busy guard queued duplicate self-check");
        Shell.finishCheck(0, CHECK_MISSING);
        ui.expectCheckEnabled(true);
        ui.expectLabel("没找到 magpie 模块");
        List<String> before = ui.visibleLabels();
        Shell.finishCheck(0, CHECK_OLD);
        check(before.equals(ui.visibleLabels()), "duplicate self-check callback repainted report");
    }

    private static void lateSelfCheckCallback() {
        Screen ui = ready();
        ui.checkButton.userClick();
        ui.pause();
        ui.expectCheckEnabled(true);
        ui.resume();
        Shell.finishRead(1, RUNNING);
        ui.checkButton.userClick();
        check(Shell.checkCount() == 2, "new foreground self-check request missing");
        List<String> before = ui.visibleLabels();
        Shell.finishCheck(0, CHECK_MISSING);
        ui.expectCheckEnabled(false);
        check(before.equals(ui.visibleLabels()), "old self-check repainted or released new busy guard");
        Shell.finishCheck(1, CHECK_OLD);
        ui.expectCheckEnabled(true);
        ui.expectLabel("模块是旧版");
        before = ui.visibleLabels();
        Shell.finishCheck(0, CHECK_MISSING);
        check(before.equals(ui.visibleLabels()), "late self-check overwrote newer report");
    }

    private static void selfCheckFailureAndDispatchFailure() {
        Screen ui = ready();
        ui.checkButton.userClick();
        Shell.finishCheck(0, null);
        ui.expectCheckEnabled(true);
        ui.expectLabel("自查命令执行失败");
        Shell.failCheckDispatch = true;
        ui.checkButton.userClick();
        ui.expectCheckEnabled(true);
        ui.expectLabel("自查命令执行失败");
        check(Shell.checkCount() == 1, "failed self-check dispatch queued request");
        Shell.failCheckDispatch = false;
        ui.checkButton.userClick();
        Shell.finishCheck(1, CHECK_MISSING);
        ui.expectCheckEnabled(true);
        ui.expectLabel("没找到 magpie 模块");
    }

    private static void pauseResumeInvalidation() {
        Screen ui = ready();
        ui.refresh.userClick();
        ui.panel.userClick();
        ui.checkButton.userClick();
        ui.pause();
        ui.expectRefresh(true);
        ui.expectPanelEnabled(true);
        ui.expectCheckEnabled(true);
        List<String> before = ui.visibleLabels();
        Shell.finishRead(1, NO_ROOT);
        Shell.finishPanel(0, PANEL);
        Shell.finishCheck(0, CHECK_MISSING);
        check(ui.activity.launched == 0 && before.equals(ui.visibleLabels()), "paused callbacks navigated or repainted");
        ui.forceRequest("openPanel");
        ui.forceRequest("runSelfCheck");
        check(Shell.panelCount() == 1 && Shell.checkCount() == 1, "paused Activity dispatched foreground request");
        ui.resume();
        ui.expectLoading();
        Shell.finishRead(2, RUNNING);
        ui.expectRunning();
        ui.panel.userClick();
        ui.checkButton.userClick();
        Shell.finishPanel(1, PANEL);
        Shell.finishCheck(1, CHECK_OLD);
        ui.expectPanelEnabled(true);
        ui.expectCheckEnabled(true);
        ui.expectLabel("模块是旧版");
        check(ui.activity.launched == 1, "new foreground panel did not recover after pause");
    }

    private static void destroyInvalidation() {
        Screen ui = ready();
        ui.panel.userClick();
        ui.checkButton.userClick();
        ui.destroy(); // Also test destroy without a preceding test-harness pause.
        ui.expectPanelEnabled(true);
        ui.expectCheckEnabled(true);
        List<String> before = ui.visibleLabels();
        Shell.finishPanel(0, PANEL);
        Shell.finishCheck(0, CHECK_MISSING);
        check(ui.activity.launched == 0 && before.equals(ui.visibleLabels()), "destroyed Activity accepted stale callback");
        ui.forceRequest("openPanel");
        ui.forceRequest("runSelfCheck");
        check(Shell.panelCount() == 1 && Shell.checkCount() == 1, "destroyed Activity dispatched request");
    }

    private static void unfocusedPanelCompletion() {
        Screen ui = ready();
        ui.panel.userClick();
        ui.activity.windowFocus = false;
        List<String> before = ui.visibleLabels();
        Shell.finishPanel(0, PANEL);
        ui.expectPanelEnabled(true);
        check(ui.activity.launched == 0 && before.equals(ui.visibleLabels()), "unfocused completion navigated or repainted");
        ui.activity.windowFocus = true;
        ui.panel.userClick();
        Shell.finishPanel(1, PANEL);
        check(ui.activity.launched == 1, "unfocused completion left panel busy");
    }

    private static void finishingCallbacks() {
        Screen ui = ready();
        ui.panel.userClick();
        ui.checkButton.userClick();
        ui.activity.finishing = true;
        List<String> before = ui.visibleLabels();
        Shell.finishPanel(0, PANEL);
        Shell.finishCheck(0, CHECK_MISSING);
        ui.expectPanelEnabled(true);
        ui.expectCheckEnabled(true);
        check(ui.activity.launched == 0 && before.equals(ui.visibleLabels()), "finishing Activity accepted callback");
    }

    private static void magiskPolicyWording() {
        Screen ui = ready();
        String[] values = {"2", "1", "0", "unknown"};
        String[] headlines = {"✓ Magisk 记录显示已允许", "✗ Magisk 记录显示已拒绝",
                "! Magisk 尚未记录允许", "· Magisk 授权记录未知，不代表 KernelSU / APatch 未授权"};
        for (int i = 0; i < values.length; i++) {
            String raw = "mod=1\\nsvc=running\\ninstalled=1\\nmagisk=" + values[i]
                    + "\\ninqs=1\\npainted=运行中\\nalive=0\\nfrozen=0\\ndone=1";
            ui.checkButton.userClick();
            Shell.finishCheck(i, new Shell.Result(true, raw, ""));
            final String headline = headlines[i];
            check(ui.visibleLabels().stream().anyMatch(text ->
                    java.util.Arrays.asList(text.split("\\n")).contains(headline)), "wrong exact policy headline");
            if (i < 3) {
                ui.expectLabel("此 Magisk 字段不覆盖 KernelSU / APatch；请以当前 Root 管理器中的授权为准");
            }
            if (i == 1) ui.expectLabel("请在当前 Root 管理器中把「Magpie 磁贴」改为允许（Magisk：超级用户）");
            if (i == 2) ui.expectLabel("请在 App 中申请 root，并在当前 Root 管理器的弹窗中允许");
            check(ui.visibleLabels().stream().noneMatch(text -> text.contains("root 已授权")
                    || text.contains("root 被拒绝了") || text.contains("root 还没授权")), "Magisk evidence generalized to global root");
        }
    }

    private static void independentGenerations() {
        Screen ui = ready();
        ui.panel.userClick();
        ui.checkButton.userClick();
        ui.refresh.userClick();
        check(Shell.panelCount() == 1 && Shell.checkCount() == 1 && Shell.readCount() == 2,
                "independent requests blocked each other");
        Shell.finishRead(1, RUNNING);
        ui.expectPanelEnabled(false);
        ui.expectCheckEnabled(false);
        Shell.finishPanel(0, PANEL);
        ui.expectPanelEnabled(true);
        ui.expectCheckEnabled(false);
        Shell.finishCheck(0, CHECK_MISSING);
        ui.expectCheckEnabled(true);
        ui.expectLabel("没找到 magpie 模块");
        check(ui.activity.launched == 1, "status/self-check invalidated independent panel generation");
    }

    public static void main(String[] args) {
        switch (args[0]) {
            case "reverse_status_callbacks": reverseStatusCallbacks(); break;
            case "latest_failure_can_retry": latestFailureCanRetry(); break;
            case "old_read_while_grant_pending": oldReadWhileGrantPending(); break;
            case "old_read_after_grant_denied": oldReadAfterGrantDenied(); break;
            case "duplicate_panel_click": duplicatePanelClick(); break;
            case "panel_failures_restore_button": panelFailuresRestoreButton(); break;
            case "panel_dispatch_failure": panelDispatchFailure(); break;
            case "late_panel_callback": latePanelCallback(); break;
            case "duplicate_self_check": duplicateSelfCheck(); break;
            case "late_self_check_callback": lateSelfCheckCallback(); break;
            case "self_check_failure_and_dispatch_failure": selfCheckFailureAndDispatchFailure(); break;
            case "pause_resume_invalidation": pauseResumeInvalidation(); break;
            case "destroy_invalidation": destroyInvalidation(); break;
            case "unfocused_panel_completion": unfocusedPanelCompletion(); break;
            case "finishing_callbacks": finishingCallbacks(); break;
            case "independent_generations": independentGenerations(); break;
            case "magisk_policy_wording": magiskPolicyWording(); break;
            default: throw new AssertionError("unknown scenario: " + args[0]);
        }
        System.out.println("PASS " + args[0]);
    }
}
'''


def resource_stub():
    # Resolve the same strings as the app, without building an APK or inventing
    # placeholder text that could hide a user-visible wording regression.
    resources = ET.parse(ROOT / "tile-app/res/values/strings.xml")
    fields, texts = [], []
    for index, node in enumerate(resources.findall("string"), start=1):
        fields.append(f"        public static final int {node.attrib['name']} = {index};")
        texts.append(json.dumps(node.text or "", ensure_ascii=False))
    definitions = "\n".join(fields)
    values = ",\n        ".join(texts)
    return f'''package {PACKAGE};
public final class R {{
    public static final class string {{
{definitions}
    }}
    public static final class drawable {{ public static final int ic_tile = 1; }}
    private static final String[] TEXT = {{
        {values}
    }};
    public static String text(int id) {{ return TEXT[id - 1]; }}
}}
'''


class TileActivityRegression(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        for tool in ("javac", "java"):
            if shutil.which(tool) is None:
                raise RuntimeError(f"missing required tool: {tool}")
        tmp = tempfile.TemporaryDirectory(prefix="magpie-tile-activity-")
        cls.addClassCleanup(tmp.cleanup)
        work = Path(tmp.name)
        cls.classes = work / "classes"
        cls.classes.mkdir()
        production = ("MainActivity", "MagpieTileService", "TileState", "SelfCheck")
        sources = [SOURCE / f"{name}.java" for name in production]
        files = {
            **STUBS,
            f"{PACKAGE_PATH}/R.java": resource_stub(),
            f"{PACKAGE_PATH}/TileActivityHarness.java": HARNESS,
        }
        for relative, content in files.items():
            path = work / "src" / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content, encoding="utf-8")
            sources.append(path)
        result = subprocess.run(
            ["javac", "-encoding", "UTF-8", "-classpath", str(cls.classes),
             "-sourcepath", str(work / "src"), "-d", str(cls.classes), *map(str, sources)],
            capture_output=True, encoding="utf-8", errors="replace", timeout=90,
        )
        if result.returncode:
            raise RuntimeError("Production activity compilation failed:\n" + result.stdout + result.stderr)

    def run_scenario(self, name):
        # Each scenario starts with a clean JVM and stub command history.
        result = subprocess.run(
            ["java", "-cp", str(self.classes), f"{PACKAGE}.TileActivityHarness", name],
            capture_output=True, encoding="utf-8", errors="replace", timeout=10,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn(f"PASS {name}", result.stdout.splitlines())

    def test_reverse_status_callbacks(self):
        self.run_scenario("reverse_status_callbacks")

    def test_latest_failure_shows_unknown_and_manual_refresh_recovers(self):
        self.run_scenario("latest_failure_can_retry")

    def test_old_read_cannot_override_pending_root_grant(self):
        self.run_scenario("old_read_while_grant_pending")

    def test_old_read_cannot_override_denied_root_grant(self):
        self.run_scenario("old_read_after_grant_denied")


    def test_duplicate_panel_click_is_coalesced_and_completion_is_single_use(self):
        self.run_scenario("duplicate_panel_click")

    def test_panel_failures_and_navigation_rejections_restore_button(self):
        self.run_scenario("panel_failures_restore_button")

    def test_panel_dispatch_failure_restores_button_and_retry(self):
        self.run_scenario("panel_dispatch_failure")

    def test_late_panel_callback_cannot_navigate_or_release_new_request(self):
        self.run_scenario("late_panel_callback")

    def test_duplicate_self_check_does_not_queue_or_repaint(self):
        self.run_scenario("duplicate_self_check")

    def test_late_self_check_callback_cannot_overwrite_new_report(self):
        self.run_scenario("late_self_check_callback")

    def test_self_check_failure_and_dispatch_failure_allow_retry(self):
        self.run_scenario("self_check_failure_and_dispatch_failure")

    def test_pause_resume_invalidates_all_foreground_callbacks(self):
        self.run_scenario("pause_resume_invalidation")

    def test_destroy_invalidates_callbacks_and_restores_buttons(self):
        self.run_scenario("destroy_invalidation")

    def test_unfocused_panel_completion_restores_button_without_navigation(self):
        self.run_scenario("unfocused_panel_completion")

    def test_finishing_callbacks_do_not_repaint_or_navigate(self):
        self.run_scenario("finishing_callbacks")

    def test_magisk_policy_wording_is_exact_and_scoped_to_current_manager(self):
        self.run_scenario("magisk_policy_wording")

    def test_status_panel_and_self_check_have_independent_generations(self):
        self.run_scenario("independent_generations")


if __name__ == "__main__":
    unittest.main(verbosity=2)
