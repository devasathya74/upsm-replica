package com.upsm.replica;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.util.ArrayList;
import java.util.List;

/**
 * Clean root shell runner invoking the Magisk/KSU/APatch engine at /data/adb/upsm_replica/upsm_engine.sh.
 */
public final class RootShell {
    public static final String ENGINE = "/data/adb/upsm_replica/upsm_engine.sh";

    public interface LineListener {
        void onLine(String line);
    }

    public static final class Result {
        public final int exitCode;
        public final String output;

        public Result(int exitCode, String output) {
            this.exitCode = exitCode;
            this.output = output;
        }

        public boolean ok() {
            return exitCode == 0;
        }
    }

    private RootShell() {}

    public static Result exec(String command) {
        return execStream(command, null);
    }

    public static Result execStream(String command, LineListener listener) {
        StringBuilder sb = new StringBuilder();
        Process proc = null;
        try {
            proc = new ProcessBuilder("su", "-c", command)
                    .redirectErrorStream(true)
                    .start();
            try (BufferedReader br = new BufferedReader(new InputStreamReader(proc.getInputStream()))) {
                String line;
                while ((line = br.readLine()) != null) {
                    if (sb.length() > 0) sb.append('\n');
                    sb.append(line);
                    if (listener != null) listener.onLine(line);
                }
            }
            int code = proc.waitFor();
            return new Result(code, sb.toString());
        } catch (Exception e) {
            return new Result(-1, e.getMessage() == null ? "su error" : e.getMessage());
        } finally {
            if (proc != null) proc.destroy();
        }
    }

    public static boolean hasRoot() {
        Result r = exec("id");
        return r.ok() && r.output.contains("uid=0");
    }

    public static boolean hasEngine() {
        return exec("[ -x " + ENGINE + " ] && echo OK").output.contains("OK");
    }

    public static String quoteShell(String raw) {
        return "'" + raw.replace("'", "'\"'\"'") + "'";
    }

    public static Result syncAllowlist(List<String> packages) {
        List<String> quoted = new ArrayList<>();
        for (String pkg : packages) {
            if (pkg != null && !pkg.isEmpty()) {
                quoted.add(quoteShell(pkg));
            }
        }
        String joined = String.join(" ", quoted);
        return exec("sh " + ENGINE + " allow-set " + joined);
    }

    public static boolean isEngineActive() {
        Result r = exec("sh " + ENGINE + " status");
        if (!r.ok()) return false;
        for (String line : r.output.split("\n")) {
            if (line.startsWith("state=")) {
                return "ACTIVE".equals(line.substring(6).trim());
            }
        }
        return false;
    }
}
