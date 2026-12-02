package com.ruin.magpie.tile;

import android.content.ComponentName;
import android.content.Context;
import android.content.pm.PackageManager;
import android.os.UserManager;

/** Only the Launcher alias changes. The quick-settings preferences Activity stays available. */
final class LauncherIcon {
    enum Outcome { APPLIED, ADD_TILE_FIRST, TILE_PLACEMENT_UNKNOWN, SAVED_NOT_APPLIED, UNCONFIRMED }

    private LauncherIcon() { }

    static boolean isSupported(Context ctx) {
        UserManager users = ctx.getSystemService(UserManager.class);
        return users != null && users.isSystemUser(); // Boot reconciliation is for User 0.
    }

    private static ComponentName alias(Context ctx) {
        return new ComponentName(ctx, ctx.getPackageName() + ".Launcher");
    }

    /** null means the package manager did not confirm a state. No competing local preference. */
    static Boolean isHidden(Context ctx) {
        try {
            int state = ctx.getPackageManager().getComponentEnabledSetting(alias(ctx));
            if (state == PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                    || state == PackageManager.COMPONENT_ENABLED_STATE_DISABLED_USER) return true;
            if (state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                    || state == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT) return false;
        } catch (IllegalArgumentException | SecurityException ignored) { }
        return null;
    }

    static void setHidden(Context ctx, boolean hidden, Shell.Callback<Outcome> callback) {
        Shell.runSerial(Shell.launcherCommand(hidden), new Shell.Callback<Shell.Result>() {
            @Override
            public void onResult(Shell.Result result) {
                if (result == null || (result.err != null && !result.err.trim().isEmpty())) {
                    callback.onResult(Outcome.UNCONFIRMED);
                    return;
                }
                String reply = result.trimmed();
                if (hidden && !result.ok && "no_tile".equals(reply)) {
                    callback.onResult(Outcome.ADD_TILE_FIRST);
                } else if (hidden && !result.ok && "tile_unknown".equals(reply)) {
                    callback.onResult(Outcome.TILE_PLACEMENT_UNKNOWN);
                } else if (result.ok && (hidden ? "hidden" : "visible").equals(reply)) {
                    callback.onResult(apply(ctx, hidden) ? Outcome.APPLIED : Outcome.SAVED_NOT_APPLIED);
                } else {
                    callback.onResult(Outcome.UNCONFIRMED);
                }
            }
        });
    }

    private static boolean apply(Context ctx, boolean hidden) {
        try {
            ctx.getPackageManager().setComponentEnabledSetting(alias(ctx),
                    hidden ? PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                           : PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                    PackageManager.DONT_KILL_APP);
            return Boolean.valueOf(hidden).equals(isHidden(ctx));
        } catch (IllegalArgumentException | SecurityException ignored) {
            return false;
        }
    }
}
