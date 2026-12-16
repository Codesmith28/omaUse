mod db;
mod tracker;

use db::Db;
use std::env;
use std::fs;
use std::io::{self, BufRead, Write};
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};
use tracker::{Tracker, current_week_dates, local_date, local_date_offset, normalize_app_name};

const DEFAULT_WEEK_START: u8 = 1;
const RETENTION_DAYS: i32 = 90;

fn now_unix() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

fn resolve_state_dir(path_override: Option<&str>) -> PathBuf {
    if let Some(path) = path_override {
        return PathBuf::from(path);
    }
    if let Ok(xdg) = env::var("XDG_STATE_HOME") {
        if !xdg.is_empty() {
            return PathBuf::from(xdg).join("omarchy").join("omause");
        }
    }
    if let Ok(home) = env::var("HOME") {
        if !home.is_empty() {
            return PathBuf::from(home)
                .join(".local")
                .join("state")
                .join("omarchy")
                .join("omause");
        }
    }
    PathBuf::from(".omause")
}

fn format_snapshot_json(db: &Db, now_ts: i64, week_start: u8) -> Result<String, String> {
    let today = local_date(now_ts);
    let today_sec = db.get_daily_usage(&today.key)?;
    let month_sec = db.get_month_usage(&today.year_month)?;

    let week_dates = current_week_dates(now_ts, week_start);
    let mut week_total_sec = 0u64;
    let mut elapsed_days = 0u64;
    let mut week_json = String::from("[");
    for (index, week_day) in week_dates.iter().enumerate() {
        if index > 0 {
            week_json.push(',');
        }
        let day_seconds = if week_day.is_future {
            0
        } else {
            let sec = db.get_daily_usage(&week_day.date)?;
            week_total_sec += sec;
            elapsed_days += 1;
            sec
        };
        week_json.push_str(&format!(
            "{{\"date\":\"{}\",\"label\":\"{}\",\"sec\":{},\"isToday\":{},\"isFuture\":{}}}",
            week_day.date, week_day.label, day_seconds, week_day.is_today, week_day.is_future
        ));
    }
    week_json.push(']');
    let week_avg_sec = week_total_sec / elapsed_days.max(1);

    let apps = db.get_apps_for_date(&today.key)?;
    let mut apps_json = String::from("[");
    for (index, (app_id, app_sec)) in apps.iter().enumerate() {
        if index > 0 {
            apps_json.push(',');
        }
        let app_name = normalize_app_name(app_id);
        apps_json.push_str(&format!(
            "{{\"id\":\"{}\",\"name\":\"{}\",\"sec\":{}}}",
            app_id, app_name, app_sec
        ));
    }
    apps_json.push(']');

    Ok(format!(
        "{{\"version\":1,\"updatedAt\":{},\"date\":\"{}\",\"todaySec\":{},\"weekTotalSec\":{},\"weekAvgSec\":{},\"monthSec\":{},\"weekStart\":{},\"week\":{},\"apps\":{}}}",
        now_ts.max(0) as u64,
        today.key,
        today_sec,
        week_total_sec,
        week_avg_sec,
        month_sec,
        week_start,
        week_json,
        apps_json
    ))
}

pub fn write_snapshot_atomic(state_dir: &Path, json: &str) -> io::Result<()> {
    fs::create_dir_all(state_dir)?;
    let tmp_path = state_dir.join("snapshot.json.tmp");
    let final_path = state_dir.join("snapshot.json");
    {
        let mut f = fs::File::create(&tmp_path)?;
        f.write_all(json.as_bytes())?;
        f.write_all(b"\n")?;
        f.sync_all()?;
    }
    fs::rename(&tmp_path, &final_path)?;
    Ok(())
}

fn json_str<'a>(line: &'a str, key: &str) -> Option<&'a str> {
    let needle = format!("\"{key}\"");
    let idx = line.find(&needle)?;
    let rest = &line[idx + needle.len()..];
    let colon = rest.find(':')?;
    let after_colon = rest[colon + 1..].trim_start();
    let inner = after_colon.strip_prefix('"')?;
    let end = inner.find('"')?;
    Some(&inner[..end])
}

fn json_bool(line: &str, key: &str) -> Option<bool> {
    let needle = format!("\"{key}\"");
    let idx = line.find(&needle)?;
    let rest = &line[idx + needle.len()..];
    let colon = rest.find(':')?;
    let after_colon = rest[colon + 1..].trim_start();
    if after_colon.starts_with("true") {
        Some(true)
    } else if after_colon.starts_with("false") {
        Some(false)
    } else {
        None
    }
}

fn json_i64(line: &str, key: &str) -> Option<i64> {
    let needle = format!("\"{key}\"");
    let idx = line.find(&needle)?;
    let rest = &line[idx + needle.len()..];
    let colon = rest.find(':')?;
    let after_colon = rest[colon + 1..].trim_start();
    let end = after_colon
        .find(|c: char| !c.is_ascii_digit() && c != '-')
        .unwrap_or(after_colon.len());
    if end == 0 {
        return None;
    }
    after_colon[..end].parse::<i64>().ok()
}

fn format_duration(total_sec: u64) -> String {
    let hours = total_sec / 3600;
    let minutes = (total_sec % 3600) / 60;
    let seconds = total_sec % 60;
    if hours > 0 {
        format!("{hours}h {minutes:02}m")
    } else if minutes > 0 {
        format!("{minutes}m {seconds:02}s")
    } else {
        format!("{seconds}s")
    }
}

fn load_week_start(db: &Db) -> Result<u8, String> {
    Ok(db
        .get_meta("week_start")?
        .and_then(|v| v.parse::<u8>().ok())
        .filter(|w| (1..=7).contains(w))
        .unwrap_or(DEFAULT_WEEK_START))
}

fn cmd_serve(state_dir: &Path) -> Result<(), String> {
    let db = Db::open(&state_dir.join("usage.db"))?;
    let now = now_unix();

    let cutoff = local_date_offset(now, -RETENTION_DAYS).key;
    db.prune_older_than(&cutoff)?;

    let mut week_start = load_week_start(&db)?;
    let mut tracker = Tracker::new(now);

    let snap = format_snapshot_json(&db, now, week_start)?;
    write_snapshot_atomic(state_dir, &snap).map_err(|e| format!("snapshot write failed: {e}"))?;

    let stdin = io::stdin();
    for line_res in stdin.lock().lines() {
        let line = match line_res {
            Ok(l) => l,
            Err(e) => return Err(format!("stdin read error: {e}")),
        };
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }

        let op = match json_str(trimmed, "op") {
            Some(o) => o,
            None => continue,
        };

        let mut emit_ts = now_unix();
        match op {
            "tick" => {
                let active = json_bool(trimmed, "active").unwrap_or(false);
                let locked = json_bool(trimmed, "locked").unwrap_or(false);
                let app = json_str(trimmed, "app");
                let ts = json_i64(trimmed, "ts").unwrap_or_else(now_unix);
                emit_ts = ts;

                let prev_date = tracker.last_date.clone();
                let (credited, attributed_app) = tracker.on_tick(active, locked, app, ts);
                for (date, sec) in credited {
                    db.add_daily_usage(&date, sec)?;
                    if let Some(ref app_id) = attributed_app {
                        db.add_app_usage(&date, app_id, sec)?;
                    }
                }
                if tracker.last_date != prev_date {
                    let cutoff = local_date_offset(ts, -RETENTION_DAYS).key;
                    db.prune_older_than(&cutoff)?;
                }
            }
            "config" => {
                if let Some(ws) = json_i64(trimmed, "weekStart") {
                    if (1..=7).contains(&ws) {
                        week_start = ws as u8;
                        db.set_meta("week_start", &week_start.to_string())?;
                    }
                }
            }
            "reset_today" => {
                let ts = json_i64(trimmed, "ts").unwrap_or_else(now_unix);
                emit_ts = ts;
                let today = local_date(ts).key;
                db.reset_date(&today)?;
            }
            _ => continue,
        }

        let snap = format_snapshot_json(&db, emit_ts, week_start)?;
        write_snapshot_atomic(state_dir, &snap)
            .map_err(|e| format!("snapshot write failed: {e}"))?;
    }

    Ok(())
}

fn cmd_status(state_dir: &Path, as_json: bool) -> Result<(), String> {
    let snap_path = state_dir.join("snapshot.json");
    if snap_path.exists() {
        let content = fs::read_to_string(&snap_path)
            .map_err(|e| format!("failed to read snapshot.json: {e}"))?;
        if as_json {
            println!("{}", content.trim());
            return Ok(());
        }
    }

    let db = Db::open(&state_dir.join("usage.db"))?;
    let now = now_unix();
    let week_start = load_week_start(&db)?;

    if as_json {
        let snap = format_snapshot_json(&db, now, week_start)?;
        println!("{snap}");
    } else {
        let today = local_date(now);
        let today_sec = db.get_daily_usage(&today.key)?;
        let month_sec = db.get_month_usage(&today.year_month)?;
        println!(
            "Date: {} | Today: {} | Month: {}",
            today.key,
            format_duration(today_sec),
            format_duration(month_sec),
        );
    }
    Ok(())
}

fn cmd_stats(state_dir: &Path, days: usize, month_only: bool, as_json: bool) -> Result<(), String> {
    let db = Db::open(&state_dir.join("usage.db"))?;
    let now = now_unix();
    let today = local_date(now);

    if month_only {
        let month_sec = db.get_month_usage(&today.year_month)?;
        if as_json {
            println!("{{\"month\":\"{}\",\"sec\":{}}}", today.year_month, month_sec);
        } else {
            println!("{}: {}", today.year_month, format_duration(month_sec));
        }
        return Ok(());
    }

    let rows = db.get_recent_days(days)?;
    if as_json {
        print!("[");
        for (i, (date, sec)) in rows.iter().enumerate() {
            if i > 0 {
                print!(",");
            }
            print!("{{\"date\":\"{date}\",\"sec\":{sec}}}");
        }
        println!("]");
    } else {
        for (date, sec) in rows {
            println!("{date}: {}", format_duration(sec));
        }
    }
    Ok(())
}

fn cmd_apps(state_dir: &Path, as_json: bool) -> Result<(), String> {
    let db = Db::open(&state_dir.join("usage.db"))?;
    let today = local_date(now_unix()).key;
    let apps = db.get_apps_for_date(&today)?;

    if as_json {
        print!("[");
        for (i, (id, sec)) in apps.iter().enumerate() {
            if i > 0 {
                print!(",");
            }
            let name = normalize_app_name(id);
            print!("{{\"id\":\"{id}\",\"name\":\"{name}\",\"sec\":{sec}}}");
        }
        println!("]");
    } else {
        for (id, sec) in apps {
            println!("{}: {}", normalize_app_name(&id), format_duration(sec));
        }
    }
    Ok(())
}

fn cmd_reset(state_dir: &Path, today_only: bool) -> Result<(), String> {
    let db = Db::open(&state_dir.join("usage.db"))?;
    let now = now_unix();
    if today_only {
        let today = local_date(now).key;
        db.reset_date(&today)?;
    } else {
        db.reset_all()?;
    }
    let week_start = load_week_start(&db)?;
    let snap = format_snapshot_json(&db, now, week_start)?;
    write_snapshot_atomic(state_dir, &snap).map_err(|e| format!("snapshot write failed: {e}"))?;
    Ok(())
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() < 2 {
        eprintln!("Usage: omause <serve|status|stats|apps|reset> [options]");
        std::process::exit(1);
    }

    let subcmd = args[1].as_str();
    let mut state_dir_flag: Option<String> = None;
    let mut as_json = false;
    let mut days = 30usize;
    let mut month_only = false;
    let mut today_only = false;

    let mut arg_index = 2;
    while arg_index < args.len() {
        match args[arg_index].as_str() {
            "--state-dir" => {
                arg_index += 1;
                if arg_index < args.len() {
                    state_dir_flag = Some(args[arg_index].clone());
                }
            }
            "--json" => as_json = true,
            "--days" => {
                arg_index += 1;
                if arg_index < args.len() {
                    days = args[arg_index].parse::<usize>().unwrap_or(30);
                }
            }
            "--month" => month_only = true,
            "--today" => today_only = true,
            _ => {}
        }
        arg_index += 1;
    }

    let state_dir = resolve_state_dir(state_dir_flag.as_deref());
    let command_result = match subcmd {
        "serve" => cmd_serve(&state_dir),
        "status" => cmd_status(&state_dir, as_json),
        "stats" => cmd_stats(&state_dir, days, month_only, as_json),
        "apps" => cmd_apps(&state_dir, as_json),
        "reset" => cmd_reset(&state_dir, today_only),
        other => Err(format!("unknown subcommand: {other}")),
    };

    if let Err(err) = command_result {
        eprintln!("omause error: {err}");
        std::process::exit(1);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn atomic_snapshot_write() {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = env::temp_dir().join(format!("omause_snap_test_{nanos}"));
        let payload = "{\"version\":1,\"test\":true}";
        write_snapshot_atomic(&dir, payload).unwrap();

        let snap_file = dir.join("snapshot.json");
        let tmp_file = dir.join("snapshot.json.tmp");
        assert!(snap_file.exists());
        assert!(!tmp_file.exists());
        let read_back = fs::read_to_string(&snap_file).unwrap();
        assert_eq!(read_back.trim(), payload);

        let _ = fs::remove_dir_all(&dir);
    }
}
