package com.upsm.replica;

import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.os.Bundle;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.LayoutInflater;
import android.view.View;
import android.view.ViewGroup;
import android.widget.BaseAdapter;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.ImageView;
import android.widget.ListView;
import android.widget.TextView;
import android.widget.Toast;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

/**
 * Editable app picker (max 6 slots) mirroring HyperOS AppSelectActivity.
 */
public class AppSelectActivity extends Activity {
    private static final class AppEntry {
        final String pkg;
        final String label;
        final ResolveInfo info;

        AppEntry(String pkg, String label, ResolveInfo info) {
            this.pkg = pkg;
            this.label = label;
            this.info = info;
        }
    }

    private final List<AppEntry> allApps = new ArrayList<>();
    private final List<AppEntry> filtered = new ArrayList<>();
    private final Set<String> selected = new LinkedHashSet<>();
    private AppAdapter adapter;
    private TextView tvCount;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_app_select);

        tvCount = findViewById(R.id.tv_selected_count);
        EditText etSearch = findViewById(R.id.et_search_apps);
        ListView listView = findViewById(R.id.list_apps);
        Button btnSave = findViewById(R.id.btn_save_apps);

        selected.addAll(UpsmPrefs.getAllowedApps(this));
        updateCounter();

        adapter = new AppAdapter();
        listView.setAdapter(adapter);
        listView.setOnItemClickListener((parent, view, position, id) -> toggle(filtered.get(position).pkg));

        etSearch.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
            @Override public void onTextChanged(CharSequence s, int start, int before, int count) {
                applyFilter(s.toString());
            }
            @Override public void afterTextChanged(Editable s) {}
        });

        btnSave.setOnClickListener(v -> {
            List<String> list = new ArrayList<>(selected);
            UpsmPrefs.setAllowedApps(this, list);
            new Thread(() -> RootShell.syncAllowlist(list)).start();
            Toast.makeText(this, "Saved " + list.size() + " apps", Toast.LENGTH_SHORT).show();
            finish();
        });

        loadLaunchableApps();
    }

    private void loadLaunchableApps() {
        PackageManager pm = getPackageManager();
        new Thread(() -> {
            Intent query = new Intent(Intent.ACTION_MAIN);
            query.addCategory(Intent.CATEGORY_LAUNCHER);
            List<ResolveInfo> resolved = pm.queryIntentActivities(query, 0);
            Set<String> seen = new LinkedHashSet<>();
            List<AppEntry> loaded = new ArrayList<>();

            for (ResolveInfo ri : resolved) {
                String pkg = ri.activityInfo.packageName;
                if (pkg.equals(getPackageName()) || !seen.add(pkg)) continue;
                CharSequence lbl = ri.loadLabel(pm);
                loaded.add(new AppEntry(pkg, lbl == null ? pkg : lbl.toString(), ri));
            }
            Collections.sort(loaded, Comparator.comparing(a -> a.label.toLowerCase(Locale.ROOT)));

            runOnUiThread(() -> {
                allApps.clear();
                allApps.addAll(loaded);
                applyFilter("");
            });
        }).start();
    }

    private void applyFilter(String raw) {
        String q = raw.trim().toLowerCase(Locale.ROOT);
        filtered.clear();
        for (AppEntry e : allApps) {
            if (q.isEmpty()
                    || e.label.toLowerCase(Locale.ROOT).contains(q)
                    || e.pkg.toLowerCase(Locale.ROOT).contains(q)) {
                filtered.add(e);
            }
        }
        adapter.notifyDataSetChanged();
    }

    private void toggle(String pkg) {
        if (selected.contains(pkg)) {
            selected.remove(pkg);
        } else {
            if (selected.size() >= UpsmPrefs.MAX_SLOTS) {
                Toast.makeText(this, "Max " + UpsmPrefs.MAX_SLOTS + " apps allowed", Toast.LENGTH_SHORT).show();
                return;
            }
            selected.add(pkg);
        }
        updateCounter();
        adapter.notifyDataSetChanged();
    }

    private void updateCounter() {
        tvCount.setText(selected.size() + " / " + UpsmPrefs.MAX_SLOTS + " selected");
    }

    private final class AppAdapter extends BaseAdapter {
        private final LayoutInflater inflater = LayoutInflater.from(AppSelectActivity.this);
        private final PackageManager pm = getPackageManager();

        @Override public int getCount() { return filtered.size(); }
        @Override public Object getItem(int pos) { return filtered.get(pos); }
        @Override public long getItemId(int pos) { return pos; }

        @Override
        public View getView(int pos, View convertView, ViewGroup parent) {
            View v = convertView != null ? convertView : inflater.inflate(R.layout.item_app_select, parent, false);
            AppEntry entry = filtered.get(pos);
            ImageView icon = v.findViewById(R.id.iv_pick_icon);
            TextView title = v.findViewById(R.id.tv_pick_label);
            TextView sub = v.findViewById(R.id.tv_pick_pkg);
            CheckBox cb = v.findViewById(R.id.cb_pick);

            icon.setImageDrawable(entry.info.loadIcon(pm));
            title.setText(entry.label);
            sub.setText(entry.pkg);
            cb.setChecked(selected.contains(entry.pkg));
            return v;
        }
    }
}
