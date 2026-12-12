package com.ruin.magpie.tile;

import android.app.Activity;
import android.content.Intent;
import android.os.Build;
import android.os.Bundle;
import android.view.DisplayCutout;
import android.view.WindowInsets;
import android.view.View;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

/**
 * 极简界面：显示状态、请求 root、打开面板。
 *
 * <p>刻意不做设置项 —— 所有配置都在模块的 magpie.config 里，
 * 这里再做一份只会让两边打架。
 *
 * <p>它存在的另一个理由：TileService 在后台运行，弹不出 root 授权框，
 * 所以必须有一个前台界面让用户完成第一次授权。
 */
public class MainActivity extends Activity {

    private TextView status;
    private TextView hint;
    private Button refreshBtn;
    private long statusGeneration;
    private long panelGeneration;
    private long checkGeneration;
    private boolean resumed;
    private boolean openingPanel;
    private boolean checking;
    private Button panelBtn;
    private boolean grantingRoot;
    private boolean changingLauncher;
    private Button grant;
    private Button launcherBtn;
    private TextView launcherNote;
    private Button checkBtn;
    private TextView checkOut;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(buildUi());
    }

    @Override
    protected void onResume() {
        super.onResume();
        resumed = true;
        refreshStatus();
        refreshLauncherToggle();
    }

    @Override
    protected void onPause() {
        invalidateForegroundRequests();
        super.onPause();
    }

    @Override
    protected void onDestroy() {
        invalidateForegroundRequests();
        super.onDestroy();
    }

    private void invalidateForegroundRequests() {
        resumed = false;
        ++statusGeneration;
        ++panelGeneration;
        ++checkGeneration;
        openingPanel = false;
        checking = false;
        if (refreshBtn != null) refreshBtn.setEnabled(!grantingRoot);
        if (panelBtn != null) panelBtn.setEnabled(true);
        if (checkBtn != null) checkBtn.setEnabled(true);
    }

    private boolean foregroundRequestAllowed() {
        return resumed && !isFinishing() && !isDestroyed();
    }

    private View buildUi() {
        int pad = dp(20);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(pad, pad, pad, pad);
        // targetSdk 35+ 强制 edge-to-edge，内容会顶到状态栏/导航栏下面。
        // 这里按系统 insets 让开，否则标题会被状态栏压住。
        final int basePad = pad;
        root.setOnApplyWindowInsetsListener(new View.OnApplyWindowInsetsListener() {
            @Override
            public WindowInsets onApplyWindowInsets(View v, WindowInsets insets) {
                int left;
                int top;
                int right;
                int bottom;
                if (Build.VERSION.SDK_INT >= 30) {
                    android.graphics.Insets bars = insets.getInsets(
                            WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                    left = bars.left;
                    top = bars.top;
                    right = bars.right;
                    bottom = bars.bottom;
                } else {
                    // API 29 没有 Type/getInsets；刘海可能超出状态栏边界，逐边取较大值。
                    left = insets.getSystemWindowInsetLeft();
                    top = insets.getSystemWindowInsetTop();
                    right = insets.getSystemWindowInsetRight();
                    bottom = insets.getSystemWindowInsetBottom();
                    DisplayCutout cutout = insets.getDisplayCutout();
                    if (cutout != null) {
                        left = Math.max(left, cutout.getSafeInsetLeft());
                        top = Math.max(top, cutout.getSafeInsetTop());
                        right = Math.max(right, cutout.getSafeInsetRight());
                        bottom = Math.max(bottom, cutout.getSafeInsetBottom());
                    }
                }
                v.setPadding(basePad + left, basePad + top,
                        basePad + right, basePad + bottom);
                return insets;
            }
        });

        TextView intro = new TextView(this);
        intro.setText(R.string.intro);
        intro.setTextSize(16f);
        root.addView(intro);

        TextView detail = new TextView(this);
        detail.setText(R.string.intro_detail);
        detail.setTextSize(13f);
        detail.setAlpha(0.7f);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(8);
        root.addView(detail, lp);

        TextView statusLabel = new TextView(this);
        statusLabel.setText(R.string.label_status);
        statusLabel.setTextSize(13f);
        statusLabel.setAlpha(0.7f);
        lp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(24);
        root.addView(statusLabel, lp);

        status = new TextView(this);
        status.setTextSize(20f);
        root.addView(status);

        hint = new TextView(this);
        hint.setTextSize(13f);
        hint.setAlpha(0.7f);
        lp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(8);
        root.addView(hint, lp);

        refreshBtn = new Button(this);
        refreshBtn.setText(R.string.btn_refresh_status);
        refreshBtn.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) { refreshStatus(); }
        });
        lp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(16);
        root.addView(refreshBtn, lp);

        grant = new Button(this);
        grant.setText(R.string.btn_grant);
        grant.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                requestRoot();
            }
        });
        lp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(24);
        root.addView(grant, lp);

        panelBtn = new Button(this);
        panelBtn.setText(R.string.btn_open_panel);
        panelBtn.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                openPanel();
            }
        });
        lp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(8);
        root.addView(panelBtn, lp);

        // ---- 桌面图标开关 ----
        TextView launcherLabel = new TextView(this);
        launcherLabel.setText(R.string.label_launcher);
        launcherLabel.setTextSize(13f);
        launcherLabel.setAlpha(0.7f);
        lp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(28);
        root.addView(launcherLabel, lp);

        launcherBtn = new Button(this);
        launcherBtn.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                toggleLauncher();
            }
        });
        lp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(8);
        root.addView(launcherBtn, lp);

        launcherNote = new TextView(this);
        launcherNote.setTextSize(13f);
        launcherNote.setAlpha(0.7f);
        lp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(8);
        root.addView(launcherNote, lp);
        if (!LauncherIcon.isSupported(this)) {
            launcherLabel.setVisibility(View.GONE);
            launcherBtn.setVisibility(View.GONE);
        }

        // ---- 自查 ----
        TextView checkLabel = new TextView(this);
        checkLabel.setText(R.string.label_check);
        checkLabel.setTextSize(13f);
        checkLabel.setAlpha(0.7f);
        lp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(28);
        root.addView(checkLabel, lp);

        checkBtn = new Button(this);
        checkBtn.setText(R.string.btn_check);
        checkBtn.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                runSelfCheck();
            }
        });
        lp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(8);
        root.addView(checkBtn, lp);

        checkOut = new TextView(this);
        checkOut.setTextSize(14f);
        checkOut.setVisibility(View.GONE);
        lp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(12);
        root.addView(checkOut, lp);

        ScrollView scroll = new ScrollView(this);
        scroll.addView(root);
        return scroll;
    }

    private void refreshStatus() {
        if (grantingRoot) return;
        final long generation = ++statusGeneration;
        status.setText(R.string.state_loading);
        refreshBtn.setEnabled(false);
        hint.setText(R.string.tile_hint);

        Shell.run(Shell.statusCommand(), new Shell.Callback<Shell.Result>() {
            @Override
            public void onResult(Shell.Result r) {
                if (!foregroundRequestAllowed() || generation != statusGeneration) return;
                refreshBtn.setEnabled(true);
                // 与磁贴共用同一套判定，避免「磁贴说启动失败、界面说需要 root」
                String state = MagpieTileService.classifyStatus(r);
                if ("noroot".equals(state)) {
                    status.setText(R.string.state_no_root);
                    hint.setText(R.string.root_needed);
                    grant.setVisibility(View.VISIBLE);
                    return;
                }
                grant.setVisibility(View.GONE);
                if ("running".equals(state)) {
                    status.setText(R.string.state_running);
                } else if ("failed".equals(state)) {
                    status.setText(R.string.state_failed);
                } else if ("nomodule".equals(state)) {
                    status.setText(R.string.state_unavailable);
                    hint.setText(R.string.module_missing);
                } else if ("unknown".equals(state)) {
                    status.setText(R.string.state_unknown);
                    hint.setText(R.string.status_retry_hint);
                    // 某些 Root 管理器撤销授权时只返回一般执行错误，仍可手动授权。
                    grant.setVisibility(View.VISIBLE);
                } else {
                    status.setText(R.string.state_stopped);
                }
            }
        });
    }

    private void requestRoot() {
        if (grantingRoot) return;
        grantingRoot = true;
        ++statusGeneration; // 查询结果不能覆盖用户正进行的授权。
        refreshBtn.setEnabled(false);
        grant.setEnabled(false);
        grant.setText(R.string.state_working);
        // 只是触发一次授权：真正要的是 su 弹窗。单独的路径给用户足够时间点「允许」。
        Shell.grant(new Shell.Callback<Shell.Result>() {
            @Override
            public void onResult(Shell.Result r) {
                if (isFinishing() || isDestroyed()) return;
                grantingRoot = false;
                refreshBtn.setEnabled(true);
                grant.setEnabled(true);
                grant.setText(R.string.btn_grant);
                if (r != null && r.ok && "0".equals(r.trimmed())) {
                    MagpieTileService.refresh(MainActivity.this);
                    refreshStatus();
                } else {
                    status.setText(R.string.root_failed);
                }
            }
        });
    }

    private void openPanel() {
        if (!foregroundRequestAllowed() || openingPanel) return;
        openingPanel = true;
        final long generation = ++panelGeneration;
        panelBtn.setEnabled(false);
        try {
            Shell.run(Shell.panelUrlCommand(), new Shell.Callback<Shell.Result>() {
                @Override
                public void onResult(Shell.Result r) {
                    if (generation != panelGeneration || !openingPanel) return;
                    // Retire this request before any UI or navigation; duplicate
                    // completion must not navigate twice or release a newer guard.
                    openingPanel = false;
                    panelBtn.setEnabled(true);
                    if (!foregroundRequestAllowed() || !hasWindowFocus()) return;
                    String url = Shell.verifiedPanelUrl(r);
                    if (url == null) {
                        hint.setText(R.string.panel_unverified);
                        return;
                    }
                    try {
                        startActivity(new Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url))
                                .addCategory(Intent.CATEGORY_BROWSABLE));
                    } catch (android.content.ActivityNotFoundException | SecurityException ignored) {
                        hint.setText(getString(R.string.panel_browser_unavailable, url));
                    }
                }
            });
        } catch (RuntimeException ignored) {
            if (generation != panelGeneration || !openingPanel) return;
            openingPanel = false;
            panelBtn.setEnabled(true);
            if (foregroundRequestAllowed()) hint.setText(R.string.panel_unverified);
        }
    }

    /** 按当前状态刷新「隐藏/显示桌面图标」按钮与提示。 */
    private void refreshLauncherToggle() {
        if (!LauncherIcon.isSupported(this) || changingLauncher) return;
        Boolean hidden = LauncherIcon.isHidden(this);
        boolean show = Boolean.TRUE.equals(hidden);
        launcherBtn.setEnabled(true);
        launcherBtn.setText(show ? R.string.btn_show_icon : R.string.btn_hide_icon);
        launcherNote.setText(show ? getString(R.string.launcher_hidden_note) : "");
        launcherNote.setVisibility(show ? View.VISIBLE : View.GONE);
    }

    private void toggleLauncher() {
        if (changingLauncher || !LauncherIcon.isSupported(this)) return;
        Boolean hidden = LauncherIcon.isHidden(this);
        if (hidden == null) {
            showLauncherNote(R.string.launcher_change_unsaved);
            return;
        }
        changingLauncher = true;
        launcherBtn.setEnabled(false);
        launcherBtn.setText(R.string.state_working);
        LauncherIcon.setHidden(getApplicationContext(), !hidden, new Shell.Callback<LauncherIcon.Outcome>() {
            @Override
            public void onResult(LauncherIcon.Outcome result) {
                if (isFinishing() || isDestroyed()) return;
                changingLauncher = false;
                refreshLauncherToggle();
                switch (result) {
                    case ADD_TILE_FIRST: showLauncherNote(R.string.launcher_add_tile_first); break;
                    case TILE_PLACEMENT_UNKNOWN: showLauncherNote(R.string.launcher_tile_placement_unknown); break;
                    case SAVED_NOT_APPLIED: showLauncherNote(R.string.launcher_change_pending); break;
                    case UNCONFIRMED: showLauncherNote(R.string.launcher_change_unsaved); break;
                    case APPLIED: break;
                }
            }
        });
    }

    private void showLauncherNote(int message) {
        launcherNote.setText(message);
        launcherNote.setVisibility(View.VISIBLE);
    }

    /** 跑一次自查，把结论按行贴到界面上。 */
    private void runSelfCheck() {
        if (!foregroundRequestAllowed() || checking) return;
        checking = true;
        final long generation = ++checkGeneration;
        checkBtn.setEnabled(false);
        checkOut.setText(R.string.check_running);
        checkOut.setVisibility(View.VISIBLE);
        try {
            Shell.run(SelfCheck.command(), new Shell.Callback<Shell.Result>() {
                @Override
                public void onResult(Shell.Result r) {
                    if (generation != checkGeneration || !checking) return;
                    checking = false;
                    checkBtn.setEnabled(true);
                    if (!foregroundRequestAllowed()) return;
                    showSelfCheck(r);
                }
            });
        } catch (RuntimeException ignored) {
            if (generation != checkGeneration || !checking) return;
            checking = false;
            checkBtn.setEnabled(true);
            if (foregroundRequestAllowed()) showSelfCheck(null);
        }
    }

    private void showSelfCheck(Shell.Result r) {
        StringBuilder sb = new StringBuilder();
        for (String line : SelfCheck.parse(r == null ? null : r.out,
                r != null && r.ok, r == null ? null : r.err).report()) {
            if (sb.length() > 0) sb.append('\n');
            sb.append(line);
        }
        checkOut.setText(sb.toString());
        checkOut.setVisibility(View.VISIBLE);
    }

    private int dp(int v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }
}
