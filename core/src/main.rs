mod db;
#[forbid(unsafe_code)]
mod tracker;

use db::Db;
use std::env;
use std::fs;
use std::io::{self, BufRead, Read, Write};
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};
use tracker::{TimeZone, Tracker, current_week_dates_with_tz, local_date_with_tz, normalize_app_name};

const DEFAULT_WEEK_START: u8 = 1;
const MAX_CMD_LINE_BYTES: usize = 4096;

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

pub fn json_escape(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => {
                out.push_str(&format!("\\u{:04x}", c as u32));
            }
            c => out.push(c),
        }
    }
    out
}

fn apps_json(apps: &[(String, u64)]) -> String {
    let items: Vec<String> = apps
        .iter()
        .map(|(id, sec)| {
            format!(
                "{{\"id\":\"{}\",\"name\":\"{}\",\"sec\":{sec}}}",
                json_escape(id),
                json_escape(&normalize_app_name(id))
            )
        })
        .collect();
    format!("[{}]", items.join(","))
}

fn format_snapshot_json(
    db: &Db,
    now_ts: i64,
    week_start: u8,
    tz: &TimeZone,
) -> Result<String, String> {
    let today = local_date_with_tz(now_ts, tz).ok_or_else(|| "local_date failed".to_string())?;
    let today_sec = db.get_daily_usage(&today.key)?;
    let month_sec = db.get_month_usage(&today.year_month)?;

    let week_dates = current_week_dates_with_tz(now_ts, week_start, 0, tz)?;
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
            json_escape(&week_day.date),
            json_escape(week_day.label),
            day_seconds,
            week_day.is_today,
            week_day.is_future
        ));
    }
    week_json.push(']');
    let week_avg_sec = week_total_sec / elapsed_days.max(1);

    let apps_json = apps_json(&db.get_apps_for_date(&today.key)?);

    Ok(format!(
        "{{\"version\":1,\"updatedAt\":{},\"date\":\"{}\",\"todaySec\":{},\"weekTotalSec\":{},\"weekAvgSec\":{},\"monthSec\":{},\"weekStart\":{},\"week\":{},\"apps\":{}}}",
        now_ts.max(0) as u64,
        json_escape(&today.key),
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
    fs::set_permissions(state_dir, fs::Permissions::from_mode(0o700))?;
    let tmp_path = state_dir.join(format!("snapshot.json.{}.tmp", std::process::id()));
    let final_path = state_dir.join("snapshot.json");
    {
        let mut file = fs::File::create(&tmp_path)?;
        fs::set_permissions(&tmp_path, fs::Permissions::from_mode(0o600))?;
        file.write_all(json.as_bytes())?;
        file.write_all(b"\n")?;
        file.sync_all()?;
    }
    fs::rename(&tmp_path, &final_path)?;
    Ok(())
}

#[derive(Debug, PartialEq)]
enum JsonVal {
    Str(String),
    Bool(bool),
    Int(i64),
    Null,
}

fn parse_json_string(bytes: &[u8], pos: &mut usize) -> Option<String> {
    if bytes.get(*pos) != Some(&b'"') {
        return None;
    }
    *pos += 1;
    let mut out = String::new();
    while *pos < bytes.len() {
        let b = bytes[*pos];
        if b == b'"' {
            *pos += 1;
            return Some(out);
        }
        if b == b'\\' {
            *pos += 1;
            let esc = *bytes.get(*pos)?;
            *pos += 1;
            match esc {
                b'"' => out.push('"'),
                b'\\' => out.push('\\'),
                b'/' => out.push('/'),
                b'n' => out.push('\n'),
                b'r' => out.push('\r'),
                b't' => out.push('\t'),
                _ => out.push(esc as char),
            }
        } else {
            let s = std::str::from_utf8(&bytes[*pos..]).ok()?;
            let ch = s.chars().next()?;
            out.push(ch);
            *pos += ch.len_utf8();
        }
    }
    None
}

fn skip_ws(bytes: &[u8], pos: &mut usize) {
    while *pos < bytes.len() && bytes[*pos].is_ascii_whitespace() {
        *pos += 1;
    }
}

fn parse_top_level_object(line: &str) -> Option<Vec<(String, JsonVal)>> {
    let bytes = line.as_bytes();
    let mut pos = 0;
    skip_ws(bytes, &mut pos);
    if bytes.get(pos) != Some(&b'{') {
        return None;
    }
    pos += 1;
    let mut pairs = Vec::new();
    skip_ws(bytes, &mut pos);
    if bytes.get(pos) == Some(&b'}') {
        pos += 1;
        skip_ws(bytes, &mut pos);
        return (pos == bytes.len()).then_some(pairs);
    }

    loop {
        skip_ws(bytes, &mut pos);
        let key = parse_json_string(bytes, &mut pos)?;
        skip_ws(bytes, &mut pos);
        if bytes.get(pos) != Some(&b':') {
            return None;
        }
        pos += 1;
        skip_ws(bytes, &mut pos);

        let val = match bytes.get(pos).copied()? {
            b'"' => JsonVal::Str(parse_json_string(bytes, &mut pos)?),
            b't' if bytes[pos..].starts_with(b"true") => {
                pos += 4;
                JsonVal::Bool(true)
            }
            b'f' if bytes[pos..].starts_with(b"false") => {
                pos += 5;
                JsonVal::Bool(false)
            }
            b'n' if bytes[pos..].starts_with(b"null") => {
                pos += 4;
                JsonVal::Null
            }
            b'-' | b'0'..=b'9' => {
                let start = pos;
                if bytes[pos] == b'-' {
                    pos += 1;
                }
                while pos < bytes.len() && bytes[pos].is_ascii_digit() {
                    pos += 1;
                }
                let num = std::str::from_utf8(&bytes[start..pos])
                    .ok()?
                    .parse::<i64>()
                    .ok()?;
                JsonVal::Int(num)
            }
            _ => return None,
        };
        pairs.push((key, val));
        skip_ws(bytes, &mut pos);
        match bytes.get(pos).copied() {
            Some(b',') => pos += 1,
            Some(b'}') => {
                pos += 1;
                skip_ws(bytes, &mut pos);
                return (pos == bytes.len()).then_some(pairs);
            }
            _ => return None,
        }
    }
}

fn get_str<'a>(pairs: &'a [(String, JsonVal)], key: &str) -> Option<&'a str> {
    pairs.iter().find_map(|(k, v)| match v {
        JsonVal::Str(s) if k == key => Some(s.as_str()),
        _ => None,
    })
}

fn get_bool(pairs: &[(String, JsonVal)], key: &str) -> Option<bool> {
    pairs.iter().find_map(|(k, v)| match v {
        JsonVal::Bool(b) if k == key => Some(*b),
        _ => None,
    })
}

fn get_i64(pairs: &[(String, JsonVal)], key: &str) -> Option<i64> {
    pairs.iter().find_map(|(k, v)| match v {
        JsonVal::Int(n) if k == key => Some(*n),
        _ => None,
    })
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

fn load_utc_offset_sec(db: &Db) -> Result<i32, String> {
    Ok(db
        .get_meta("utc_offset_sec")?
        .and_then(|v| v.parse::<i32>().ok())
        .filter(|&o| (-43_200..=50_400).contains(&o))
        .unwrap_or(0))
}

fn cmd_serve(state_dir: &Path) -> Result<(), String> {
    let db = Db::open(&state_dir.join("usage.db"))?;
    let now = now_unix();

    let mut tz = TimeZone::system(load_utc_offset_sec(&db)?);

    let mut week_start = load_week_start(&db)?;
    let mut tracker = Tracker::new_with_tz(now, &tz)?;

    let snap = format_snapshot_json(&db, now, week_start, &tz)?;
    write_snapshot_atomic(state_dir, &snap).map_err(|e| format!("snapshot write failed: {e}"))?;

    let stdin = io::stdin();
    let mut locked_stdin = stdin.lock();
    let mut line_buf = Vec::with_capacity(256);

    loop {
        line_buf.clear();
        let bytes_read = locked_stdin
            .by_ref()
            .take((MAX_CMD_LINE_BYTES + 1) as u64)
            .read_until(b'\n', &mut line_buf)
            .map_err(|e| format!("stdin read error: {e}"))?;

        if bytes_read == 0 {
            break;
        }
        if line_buf.len() > MAX_CMD_LINE_BYTES {
            // Drain rest of oversized line without allocating
            if !line_buf.ends_with(b"\n") {
                loop {
                    let avail = match locked_stdin.fill_buf() {
                        Ok(buf) if buf.is_empty() => break,
                        Ok(buf) => buf,
                        Err(_) => break,
                    };
                    if let Some(nl) = avail.iter().position(|&b| b == b'\n') {
                        locked_stdin.consume(nl + 1);
                        break;
                    }
                    let len = avail.len();
                    locked_stdin.consume(len);
                }
            }
            continue;
        }

        let Ok(line) = std::str::from_utf8(&line_buf) else {
            continue;
        };
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }

        let Some(pairs) = parse_top_level_object(trimmed) else {
            continue;
        };
        let Some(op) = get_str(&pairs, "op") else {
            continue;
        };

        let mut emit_ts = now_unix();
        match op {
            "tick" => {
                let active = get_bool(&pairs, "active").unwrap_or(false);
                let locked = get_bool(&pairs, "locked").unwrap_or(false);
                let app = get_str(&pairs, "app");
                let ts = get_i64(&pairs, "ts").unwrap_or_else(now_unix);
                emit_ts = ts;
                // The system zone can change while we run.
                tz = TimeZone::system(load_utc_offset_sec(&db)?);

                let prev_date = tracker.last_date.clone();
                let (credited, attributed_app) =
                    tracker.on_tick_with_tz(active, locked, app, ts, &tz)?;
                let date_changed = tracker.last_date != prev_date;

                if !credited.is_empty() || date_changed {
                    db.with_transaction(|tx| {
                        for (date, sec) in &credited {
                            tx.add_daily_usage(date, *sec)?;
                            if let Some(ref app_id) = attributed_app {
                                tx.add_app_usage(date, app_id, *sec)?;
                            }
                        }
                        Ok(())
                    })?;
                }
            }
            "config" => {
                if let Some(ws) = get_i64(&pairs, "weekStart") {
                    if (1..=7).contains(&ws) {
                        week_start = ws as u8;
                        db.set_meta("week_start", &week_start.to_string())?;
                    }
                }
                if let Some(offset) = get_i64(&pairs, "utcOffsetSec") {
                    if (-43_200..=50_400).contains(&offset) {
                        let offset_i32 = offset as i32;
                        db.set_meta("utc_offset_sec", &offset_i32.to_string())?;
                        tz = TimeZone::system(offset_i32);
                    }
                }
            }
            "reset_today" => {
                let ts = get_i64(&pairs, "ts").unwrap_or_else(now_unix);
                emit_ts = ts;
                let today = local_date_with_tz(ts, &tz)
                    .ok_or_else(|| "local_date failed".to_string())?
                    .key;
                db.reset_date(&today)?;
                // Time before the reset must not be credited by the next tick.
                tracker.last_ts = Some(ts);
            }
            _ => continue,
        }

        let snap = format_snapshot_json(&db, emit_ts, week_start, &tz)?;
        write_snapshot_atomic(state_dir, &snap)
            .map_err(|e| format!("snapshot write failed: {e}"))?;
    }

    Ok(())
}

fn cmd_status(state_dir: &Path, as_json: bool) -> Result<(), String> {
    let db = Db::open(&state_dir.join("usage.db"))?;
    let now = now_unix();
    let week_start = load_week_start(&db)?;
    let tz = TimeZone::system(load_utc_offset_sec(&db)?);

    if as_json {
        let snap = format_snapshot_json(&db, now, week_start, &tz)?;
        println!("{snap}");
    } else {
        let today = local_date_with_tz(now, &tz).ok_or_else(|| "local_date failed".to_string())?;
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
    let tz = TimeZone::system(load_utc_offset_sec(&db)?);
    let today = local_date_with_tz(now, &tz).ok_or_else(|| "local_date failed".to_string())?;

    if month_only {
        let month_sec = db.get_month_usage(&today.year_month)?;
        if as_json {
            println!(
                "{{\"month\":\"{}\",\"sec\":{}}}",
                json_escape(&today.year_month),
                month_sec
            );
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
            print!("{{\"date\":\"{}\",\"sec\":{sec}}}", json_escape(date));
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
    let tz = TimeZone::system(load_utc_offset_sec(&db)?);
    let today = local_date_with_tz(now_unix(), &tz)
        .ok_or_else(|| "local_date failed".to_string())?
        .key;
    let apps = db.get_apps_for_date(&today)?;

    if as_json {
        println!("{}", apps_json(&apps));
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
    let tz = TimeZone::system(load_utc_offset_sec(&db)?);
    if today_only {
        let today = local_date_with_tz(now, &tz)
            .ok_or_else(|| "local_date failed".to_string())?
            .key;
        db.reset_date(&today)?;
    } else {
        db.reset_all()?;
    }
    let week_start = load_week_start(&db)?;
    let snap = format_snapshot_json(&db, now, week_start, &tz)?;
    write_snapshot_atomic(state_dir, &snap).map_err(|e| format!("snapshot write failed: {e}"))?;
    Ok(())
}

fn format_week_json(
    db: &Db,
    now_ts: i64,
    week_start: u8,
    offset: i32,
    tz: &TimeZone,
) -> Result<String, String> {
    let clamped_offset = offset.clamp(-5200, 0);
    let today = local_date_with_tz(now_ts, tz)
        .ok_or_else(|| "local_date failed".to_string())?
        .key;
    let this_week_start = &current_week_dates_with_tz(now_ts, week_start, 0, tz)?[0].date;
    let avg_week_sec = db.get_week_average(this_week_start)?;
    let week_dates = current_week_dates_with_tz(now_ts, week_start, clamped_offset, tz)?;
    let start_date = week_dates[0].date.clone();
    let end_date = week_dates[6].date.clone();

    let mut week_total_sec = 0u64;
    let mut elapsed_days = 0u64;
    let mut active_days = 0u64;
    let mut peak_date = String::new();
    let mut peak_label = "";
    let mut peak_sec = 0u64;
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
            if sec > 0 {
                active_days += 1;
            }
            if sec > peak_sec {
                peak_sec = sec;
                peak_date = week_day.date.clone();
                peak_label = week_day.label;
            }
            sec
        };
        let day_apps = if week_day.is_future {
            Vec::new()
        } else {
            db.get_apps_for_date(&week_day.date)?
        };
        week_json.push_str(&format!(
            "{{\"date\":\"{}\",\"label\":\"{}\",\"sec\":{},\"avgSec\":{},\"isToday\":{},\"isFuture\":{},\"apps\":{}}}",
            json_escape(&week_day.date),
            json_escape(week_day.label),
            day_seconds,
            db.get_weekday_average(&week_day.date, &today)?,
            week_day.is_today,
            week_day.is_future,
            apps_json(&day_apps)
        ));
    }
    week_json.push(']');
    let week_avg_sec = week_total_sec / elapsed_days.max(1);

    // Like-for-like: only as many days of the previous week as have elapsed in this one.
    let prev_week_dates =
        current_week_dates_with_tz(now_ts, week_start, clamped_offset - 1, tz)?;
    let mut prev_week_total_sec = 0u64;
    for prev_day in prev_week_dates.iter().take(elapsed_days as usize) {
        prev_week_total_sec += db.get_daily_usage(&prev_day.date)?;
    }
    let has_earlier = db.has_usage_before(&start_date)?;
    let apps_json = apps_json(&db.get_apps_for_range(&start_date, &end_date)?);

    let peak_json = format!(
        "{{\"date\":\"{}\",\"label\":\"{}\",\"sec\":{}}}",
        json_escape(&peak_date),
        json_escape(peak_label),
        peak_sec
    );

    Ok(format!(
        "{{\"version\":1,\"offset\":{},\"startDate\":\"{}\",\"endDate\":\"{}\",\"weekTotalSec\":{},\"weekAvgSec\":{},\"avgWeekSec\":{},\"prevWeekTotalSec\":{},\"activeDays\":{},\"elapsedDays\":{},\"peakDay\":{},\"week\":{},\"apps\":{},\"hasEarlier\":{}}}",
        clamped_offset,
        json_escape(&start_date),
        json_escape(&end_date),
        week_total_sec,
        week_avg_sec,
        avg_week_sec,
        prev_week_total_sec,
        active_days,
        elapsed_days,
        peak_json,
        week_json,
        apps_json,
        has_earlier
    ))
}

fn cmd_week(state_dir: &Path, offset: i32) -> Result<(), String> {
    let db = Db::open(&state_dir.join("usage.db"))?;
    let now = now_unix();
    let week_start = load_week_start(&db)?;
    let tz = TimeZone::system(load_utc_offset_sec(&db)?);
    let json = format_week_json(&db, now, week_start, offset, &tz)?;
    println!("{json}");
    Ok(())
}

fn usage_error(msg: &str) -> ! {
    eprintln!("omause error: {msg}");
    std::process::exit(2);
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() < 2 {
        eprintln!("Usage: omause <serve|status|stats|apps|week|reset> [options]");
        std::process::exit(1);
    }

    let subcmd = args[1].as_str();
    if subcmd == "--version" {
        println!("omause {}", env!("CARGO_PKG_VERSION"));
        return;
    }
    let mut state_dir_flag: Option<String> = None;
    let mut as_json = false;
    let mut days = 30usize;
    let mut week_offset = 0i32;
    let mut month_only = false;
    let mut today_only = false;

    let mut arg_index = 2;
    while arg_index < args.len() {
        match args[arg_index].as_str() {
            "--state-dir" => {
                arg_index += 1;
                match args.get(arg_index) {
                    Some(dir) => state_dir_flag = Some(dir.clone()),
                    None => usage_error("--state-dir needs a value"),
                }
            }
            "--json" => as_json = true,
            "--days" => {
                arg_index += 1;
                if arg_index < args.len() {
                    days = args[arg_index].parse::<usize>().unwrap_or(30);
                }
            }
            "--offset" => {
                arg_index += 1;
                if arg_index < args.len() {
                    week_offset = args[arg_index].parse::<i32>().unwrap_or(0);
                }
            }
            "--month" => month_only = true,
            "--today" => today_only = true,
            // Ignoring a typo like `reset --toady` would wipe all history.
            other => usage_error(&format!("unknown option: {other}")),
        }
        arg_index += 1;
    }

    let state_dir = resolve_state_dir(state_dir_flag.as_deref());
    let command_result = match subcmd {
        "serve" => cmd_serve(&state_dir),
        "status" => cmd_status(&state_dir, as_json),
        "stats" => cmd_stats(&state_dir, days, month_only, as_json),
        "apps" => cmd_apps(&state_dir, as_json),
        "week" => cmd_week(&state_dir, week_offset),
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
        let tmp_file = dir.join(format!("snapshot.json.{}.tmp", std::process::id()));
        assert!(snap_file.exists());
        assert!(!tmp_file.exists());
        let read_back = fs::read_to_string(&snap_file).unwrap();
        assert_eq!(read_back.trim(), payload);

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn json_escape_handles_special_and_control_chars() {
        assert_eq!(
            json_escape("a\"b\\c\nd\re\tf\x01"),
            "a\\\"b\\\\c\\nd\\re\\tf\\u0001"
        );
    }

    #[test]
    fn top_level_json_parser_respects_escapes_and_spoofed_keys() {
        let line = r#"{"op":"tick","active":true,"locked":false,"app":"foo\"op\":\"reset_today\"bar\\","ts":1797431400}"#;
        let pairs = parse_top_level_object(line).unwrap();
        assert_eq!(get_str(&pairs, "op"), Some("tick"));
        assert_eq!(get_bool(&pairs, "active"), Some(true));
        assert_eq!(get_bool(&pairs, "locked"), Some(false));
        assert_eq!(get_i64(&pairs, "ts"), Some(1_797_431_400));
        assert_eq!(
            get_str(&pairs, "app"),
            Some("foo\"op\":\"reset_today\"bar\\")
        );
        assert!(parse_top_level_object(r#"{"op":"tick"} trailing"#).is_none());
    }

    #[test]
    fn week_json_contract() {
        let dir = env::temp_dir().join(format!("omause_week_test_{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let db = Db::open(&dir.join("usage.db")).unwrap();
        let tz = TimeZone::fixed(0);
        let now = 1_797_431_400; // Wed 2026-12-16
        for (date, sec) in [("2026-12-07", 10), ("2026-12-09", 20), ("2026-12-10", 40)] {
            db.add_daily_usage(date, sec).unwrap();
        }
        db.add_app_usage("2026-12-14", "firefox", 5).unwrap();

        let json = format_week_json(&db, now, 1, 0, &tz).unwrap();
        // Mon..Wed of last week only; Thursday's 40 s is excluded.
        assert!(json.contains("\"prevWeekTotalSec\":30,"));
        assert!(json.contains("\"hasEarlier\":true"));
        assert!(json.contains(
            "\"isFuture\":false,\"apps\":[{\"id\":\"firefox\",\"name\":\"Firefox\",\"sec\":5}]}"
        ));
        assert_eq!(json.matches("\"isFuture\":true,\"apps\":[]").count(), 4);

        let past = format_week_json(&db, now, 1, -1, &tz).unwrap();
        assert!(past.contains("\"hasEarlier\":false"));
        assert!(format_week_json(&db, now, 1, i32::MIN, &tz).unwrap().contains("\"offset\":-5200,"));

        drop(db);
        let _ = fs::remove_dir_all(&dir);
    }
}
