package com.ruin.magpie.tile;

import java.lang.reflect.Field;

/** Shell 的真实进程回归：并发排空、上限、超时与退出码。 */
public final class ShellTest {
    private static int passed;
    private static int failed;

    private static void check(String name, boolean condition, String detail) {
        if (condition) passed++; else failed++;
        System.out.println((condition ? "  PASS  " : "  FAIL  ") + name + (condition ? "" : ": " + detail));
    }

    public static void main(String[] args) throws Exception {
        // 超过 64 KiB 的 stderr 与 stdout 必须同时读完，不能管道互锁。
        Shell.Result both = Shell.execOnce("sh", "i=0; while [ $i -lt 9000 ]; do printf xxxxxxxx; printf yyyyyyyy >&2; i=$((i+1)); done", 5000L);
        check("成功进程保留退出码与启动/超时元数据", both.ok && both.exitCode == 0
                && !both.startFailed && !both.timedOut, "incorrect metadata");
        check("并发消费 stdout/stderr", both.ok && both.out.contains("x")
                && both.err.contains("y"), both.err);
        check("stdout 有输出上限", both.out.length() < 70000
                && both.out.contains("output truncated"), String.valueOf(both.out.length()));
        check("stderr 有输出上限", both.err.length() < 70000
                && both.err.contains("output truncated"), String.valueOf(both.err.length()));

        long start = System.nanoTime();
        Shell.Result timeout = Shell.execOnce("sh", "exec sleep 30", 200L);
        long elapsedMs = (System.nanoTime() - start) / 1000000L;
        check("超时失败且与启动失败区分", !timeout.ok && timeout.timedOut && !timeout.startFailed
                && timeout.err.contains("timed out"), "incorrect timeout metadata");
        check("超时不判为 su 不可用", !Shell.suUnavailable(timeout), "timeout invalidated su");
        check("超时即使含 su 拒绝文本也不能清缓存", !Shell.suUnavailable(new Shell.Result(
                false, "", "su: request denied", 143, false, true)), "timeout classified as denial");
        check("超时及时清理进程", elapsedMs < 5000L, elapsedMs + "ms");

        Shell.Result nonzero = Shell.execOnce("sh", "printf problem >&2; exit 7", 1000L);
        check("保留非零退出与 stderr", !nonzero.ok && nonzero.exitCode == 7
                && !nonzero.startFailed && !nonzero.timedOut && nonzero.err.contains("problem"),
                "incorrect business exit metadata");
        check("非零业务命令不判为 su 不可用", !Shell.suUnavailable(nonzero), "ordinary exit invalidated su");

        Shell.Result missing = Shell.execOnce("/magpie-test-no-such-su", "id -u", 1000L);
        check("启动失败保留独立元数据", !missing.ok && missing.startFailed && !missing.timedOut
                && missing.exitCode == Shell.Result.NO_EXIT_CODE, "incorrect start-failure metadata");
        check("启动失败判为 su 不可用", Shell.suUnavailable(missing), "start failure kept unavailable su");
        for (String denial : new String[]{"su: request denied", "su: permission denied", "su: not allowed",
                "warning\nSU: Request Denied\r\n", "su: permission denied: authorization revoked"}) {
            Shell.Result result = new Shell.Result(false, "", denial, 1, false, false);
            check("明确 su 客户端拒绝才判不可用", Shell.suUnavailable(result), "explicit denial not recognized");
        }
        for (String businessError : new String[]{"denied", "permission denied", "not allowed",
                "sh: /data/private: permission denied", "business: request denied", "error=2",
                "No such file or directory", "business: su: request denied", "su: permission deniedish"}) {
            check("业务 stderr 不判为 su 不可用", !Shell.suUnavailable(
                    new Shell.Result(false, "", businessError, 7, false, false)), "business error invalidated su");
        }
        check("兼容三参数构造器不臆测启动失败", !new Shell.Result(false, "", "error=2").startFailed
                && !Shell.suUnavailable(new Shell.Result(false, "", "permission denied")), "legacy metadata guessed");
        check("成功或空结果不判为 su 不可用", !Shell.suUnavailable(null)
                && !Shell.suUnavailable(new Shell.Result(true, "", "su: request denied")), "invalid success/null classifier");

        // Inject a harmless host shell as the cached executable. Never invoke a
        // real su or print command data; exercise cache invalidation end-to-end.
        Field cached = Shell.class.getDeclaredField("cachedSu");
        cached.setAccessible(true);
        try {
            for (String command : new String[]{"printf 'business permission denied' >&2; exit 7", "exit 9"}) {
                cached.set(null, "sh");
                Shell.Result result = Shell.exec(command, 1000L);
                check("非零业务结果保留缓存且不重放", !result.ok && "sh".equals(cached.get(null)), "cache cleared");
            }
            cached.set(null, "sh");
            Shell.Result cachedTimeout = Shell.exec("exec sleep 30", 100L);
            check("超时保留已缓存 su", cachedTimeout.timedOut && "sh".equals(cached.get(null)), "cache cleared");
            cached.set(null, "sh");
            Shell.exec("printf 'su: request denied' >&2; exit 1", 1000L);
            check("明确 su 拒绝清除缓存", cached.get(null) == null, "denied executable still cached");
            cached.set(null, "/magpie-test-no-such-su");
            Shell.exec("exit 0", 1000L);
            check("无法启动已缓存 su 时清缓存", cached.get(null) == null, "missing executable still cached");
        } finally {
            cached.set(null, null);
        }
        for (String url : new String[]{"http://127.0.0.1:3430/", "http://127.23.0.1:65535/", "http://[::1]:3430/"}) {
            check("接受控制器确认的回环地址 " + url,
                    url.equals(Shell.verifiedPanelUrl(new Shell.Result(true, url, ""))), "unexpected rejection");
        }
        for (String url : new String[]{"http://127.0.0.1:65536/", "http://127.0.0.999:3430/",
                "http://127.00.0.1:3430/", "http://127.0.0.008:3430/", "http://localhost:3430/",
                "http://127.0.0.1:3430/?test=1", "http://127.0.0.1:3430/#fragment",
                "http://[::1]:3430/\nextra output"}) {
            check("拒绝非规范或含额外内容的面板地址",
                    Shell.verifiedPanelUrl(new Shell.Result(true, url, "")) == null, url);
        }
        check("控制器失败时不使用其输出地址",
                Shell.verifiedPanelUrl(new Shell.Result(false, "http://127.0.0.1:3430/", "unavailable")) == null, "accepted failure");
        System.out.println("ShellTest: PASS " + passed + ", FAIL " + failed);
        if (failed != 0) System.exit(1);
    }
}
