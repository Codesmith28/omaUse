use std::env;
use std::fs::File;
use std::io::Read;
use std::path::Path;

const MIN_EPOCH_SEC: i64 = 0;
const MAX_EPOCH_SEC: i64 = 4_102_444_800; // 2100-01-01T00:00:00Z
const MAX_TZIF_BYTES: usize = 256 * 1024;
const WEEKDAYS: [&str; 7] = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"];
pub const MAX_TICK_GAP_SEC: i64 = 90;
const BROWSERS: [&str; 7] = [
    "chrome", "chromium", "brave", "msedge", "vivaldi", "opera", "helium",
];

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LocalDate {
    pub key: String,         // YYYY-MM-DD
    pub year_month: String,  // YYYY-MM
    pub label: &'static str, // Mo..Su
}

pub fn clamp_epoch(timestamp_sec: i64) -> i64 {
    timestamp_sec.clamp(MIN_EPOCH_SEC, MAX_EPOCH_SEC)
}

#[derive(Debug, Clone)]
pub struct TimeZone {
    transitions: Vec<(i64, i32)>,
    initial_offset_sec: i32,
}

impl TimeZone {
    pub fn fixed(offset_sec: i32) -> Self {
        Self {
            transitions: Vec::new(),
            initial_offset_sec: offset_sec,
        }
    }

    pub fn system(fallback_offset_sec: i32) -> Self {
        if let Ok(tz_env) = env::var("TZ") {
            let trimmed = tz_env.trim();
            if !trimmed.is_empty() {
                let candidate = if trimmed.starts_with('/') {
                    Path::new(trimmed).to_path_buf()
                } else {
                    Path::new("/usr/share/zoneinfo").join(trimmed)
                };
                if let Some(tz) = Self::from_file(&candidate, fallback_offset_sec) {
                    return tz;
                }
            }
        }
        Self::from_file(Path::new("/etc/localtime"), fallback_offset_sec)
            .unwrap_or_else(|| Self::fixed(fallback_offset_sec))
    }

    fn from_file(path: &Path, fallback_offset_sec: i32) -> Option<Self> {
        let file = File::open(path).ok()?;
        let mut buf = Vec::new();
        file.take((MAX_TZIF_BYTES + 1) as u64)
            .read_to_end(&mut buf)
            .ok()?;
        if buf.len() > MAX_TZIF_BYTES {
            return None;
        }
        Self::parse_tzif(&buf, fallback_offset_sec)
    }

    pub fn parse_tzif(data: &[u8], fallback_offset_sec: i32) -> Option<Self> {
        if data.len() < 44 || &data[0..4] != b"TZif" {
            return None;
        }
        let version = data[4];
        let v1_counts = Self::read_header_counts(data, 0)?;

        if version >= b'2' {
            let v1_body_len = v1_counts.0 * 4
                + v1_counts.1 * 4
                + v1_counts.2 * 8
                + v1_counts.3 * 5
                + v1_counts.4 * 6
                + v1_counts.5;
            let v2_offset = 44usize.checked_add(v1_body_len)?;
            if data.len() >= v2_offset + 44 && &data[v2_offset..v2_offset + 4] == b"TZif" {
                if let Some(tz) = Self::parse_block(data, v2_offset, true, fallback_offset_sec) {
                    return Some(tz);
                }
            }
        }

        Self::parse_block(data, 0, false, fallback_offset_sec)
    }

    fn read_header_counts(
        data: &[u8],
        offset: usize,
    ) -> Option<(usize, usize, usize, usize, usize, usize)> {
        let header = data.get(offset..offset + 44)?;
        let read_u32 = |idx: usize| -> usize {
            let start = 20 + idx * 4;
            u32::from_be_bytes([
                header[start],
                header[start + 1],
                header[start + 2],
                header[start + 3],
            ]) as usize
        };
        Some((
            read_u32(0), // ttisutcnt
            read_u32(1), // ttisstdcnt
            read_u32(2), // leapcnt
            read_u32(3), // timecnt
            read_u32(4), // typecnt
            read_u32(5), // charcnt
        ))
    }

    fn parse_block(
        data: &[u8],
        header_offset: usize,
        is_64bit: bool,
        fallback_offset_sec: i32,
    ) -> Option<Self> {
        let (_ttisutcnt, _ttisstdcnt, _leapcnt, timecnt, typecnt, _charcnt) =
            Self::read_header_counts(data, header_offset)?;
        if typecnt == 0 {
            return None;
        }

        let time_size = if is_64bit { 8 } else { 4 };
        let times_start = header_offset + 44;
        let types_start = times_start.checked_add(timecnt.checked_mul(time_size)?)?;
        let ttinfo_start = types_start.checked_add(timecnt)?;
        let ttinfo_end = ttinfo_start.checked_add(typecnt.checked_mul(6)?)?;
        if data.len() < ttinfo_end {
            return None;
        }

        let mut type_offsets = Vec::with_capacity(typecnt);
        for i in 0..typecnt {
            let base = ttinfo_start + i * 6;
            let utoff = i32::from_be_bytes([
                data[base],
                data[base + 1],
                data[base + 2],
                data[base + 3],
            ]);
            type_offsets.push(utoff);
        }

        let initial_offset_sec = *type_offsets.first().unwrap_or(&fallback_offset_sec);
        let mut transitions = Vec::with_capacity(timecnt);
        for i in 0..timecnt {
            let t_base = times_start + i * time_size;
            let ts = if is_64bit {
                i64::from_be_bytes([
                    data[t_base],
                    data[t_base + 1],
                    data[t_base + 2],
                    data[t_base + 3],
                    data[t_base + 4],
                    data[t_base + 5],
                    data[t_base + 6],
                    data[t_base + 7],
                ])
            } else {
                i64::from(i32::from_be_bytes([
                    data[t_base],
                    data[t_base + 1],
                    data[t_base + 2],
                    data[t_base + 3],
                ]))
            };
            let type_idx = data[types_start + i] as usize;
            let offset_sec = *type_offsets.get(type_idx).unwrap_or(&initial_offset_sec);
            transitions.push((ts, offset_sec));
        }
        transitions.sort_unstable_by_key(|&(ts, _)| ts);

        Some(Self {
            transitions,
            initial_offset_sec,
        })
    }

    pub fn offset_at(&self, utc_ts: i64) -> i32 {
        let idx = self.transitions.partition_point(|&(t, _)| t <= utc_ts);
        if idx == 0 {
            self.initial_offset_sec
        } else {
            self.transitions[idx - 1].1
        }
    }
}

/// Howard Hinnant's Gregorian civil-from-days algorithm (days since 1970-01-01).
pub fn civil_from_days(days_since_epoch: i64) -> (i32, u32, u32) {
    let z = days_since_epoch + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = (z - era * 146_097) as u64;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let y = (yoe as i64) + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = (y + if m <= 2 { 1 } else { 0 }) as i32;
    (year, m as u32, d as u32)
}

/// Howard Hinnant's Gregorian days-from-civil algorithm (days since 1970-01-01).
pub fn days_from_civil(year: i32, month: u32, day: u32) -> i64 {
    let y = i64::from(year) - if month <= 2 { 1 } else { 0 };
    let era = if y >= 0 { y } else { y - 399 } / 400;
    let yoe = (y - era * 400) as u64;
    let m = u64::from(month);
    let d = u64::from(day);
    let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + (doe as i64) - 719_468
}

pub fn local_date_with_tz(timestamp_sec: i64, tz: &TimeZone) -> Option<LocalDate> {
    let clamped = clamp_epoch(timestamp_sec);
    let local_sec = clamped + i64::from(tz.offset_at(clamped));
    let days = local_sec.div_euclid(86_400);
    let (year, month, day) = civil_from_days(days);
    let weekday_index = (days + 3).rem_euclid(7) as usize;
    Some(LocalDate {
        key: format!("{year:04}-{month:02}-{day:02}"),
        year_month: format!("{year:04}-{month:02}"),
        label: WEEKDAYS[weekday_index],
    })
}

pub fn local_date_offset_with_tz(
    timestamp_sec: i64,
    days_offset: i32,
    tz: &TimeZone,
) -> Option<LocalDate> {
    let clamped = clamp_epoch(timestamp_sec);
    let local_sec = clamped + i64::from(tz.offset_at(clamped));
    let days = local_sec.div_euclid(86_400) + i64::from(days_offset);
    let (year, month, day) = civil_from_days(days);
    let weekday_index = (days + 3).rem_euclid(7) as usize;
    Some(LocalDate {
        key: format!("{year:04}-{month:02}-{day:02}"),
        year_month: format!("{year:04}-{month:02}"),
        label: WEEKDAYS[weekday_index],
    })
}

pub fn next_local_midnight_with_tz(timestamp_sec: i64, tz: &TimeZone) -> Option<i64> {
    let clamped = clamp_epoch(timestamp_sec);
    let offset = i64::from(tz.offset_at(clamped));
    let local_sec = clamped + offset;
    let days = local_sec.div_euclid(86_400);
    let (year, month, day) = civil_from_days(days);
    let next_days = days_from_civil(year, month, day) + 1;
    let utc_guess = next_days * 86_400 - offset;
    let refined_offset = i64::from(tz.offset_at(utc_guess));
    Some(next_days * 86_400 - refined_offset)
}

/// Splits an active span `[start_ts, end_ts]` across local midnight boundaries.
/// Discards clock jumps `<= 0` or `> MAX_TICK_GAP_SEC` (90s) for suspend/sleep protection.
pub fn credit_elapsed_with_tz(
    start_ts: i64,
    end_ts: i64,
    tz: &TimeZone,
) -> Result<Vec<(String, u64)>, String> {
    let start_clamped = clamp_epoch(start_ts);
    let end_clamped = clamp_epoch(end_ts);
    let delta = end_clamped - start_clamped;
    if delta <= 0 || delta > MAX_TICK_GAP_SEC {
        return Ok(Vec::new());
    }

    let mut out = Vec::new();
    let mut cursor_ts = start_clamped;
    while cursor_ts < end_clamped {
        let date = local_date_with_tz(cursor_ts, tz)
            .ok_or_else(|| "local_date_with_tz failed".to_string())?
            .key;
        let midnight = next_local_midnight_with_tz(cursor_ts, tz)
            .ok_or_else(|| "next_local_midnight_with_tz failed".to_string())?;
        let segment_end_ts = if midnight < end_clamped && midnight > cursor_ts {
            midnight
        } else {
            end_clamped
        };
        let elapsed_sec = (segment_end_ts - cursor_ts) as u64;
        if elapsed_sec > 0 {
            out.push((date, elapsed_sec));
        }
        cursor_ts = segment_end_ts;
    }
    Ok(out)
}

pub fn sanitize_app_id(app: Option<&str>) -> Option<String> {
    let raw_app_id = app?;
    let sanitized_id: String = raw_app_id
        .chars()
        .filter(|ch| ch.is_ascii_alphanumeric() || *ch == '.' || *ch == '_' || *ch == '-')
        .take(64)
        .collect();
    if sanitized_id.is_empty() {
        None
    } else {
        Some(sanitized_id)
    }
}

/// Host of a Chromium web app id, `<browser>-<host>__<path>-<profile>`.
fn web_app_host(app_id: &str) -> Option<&str> {
    let (browser, rest) = app_id.split_once('-')?;
    let (host, _) = rest.split_once("__")?;
    if !BROWSERS.contains(&browser) || !host.contains('.') {
        return None;
    }
    let short = host.strip_prefix("www.").or_else(|| host.strip_prefix("web."));
    // Keep "web.com" whole.
    Some(short.filter(|s| s.contains('.')).unwrap_or(host))
}

pub fn normalize_app_name(app_id: &str) -> String {
    if let Some(host) = web_app_host(app_id) {
        return host.to_string();
    }
    let stripped = app_id.strip_suffix(".desktop").unwrap_or(app_id);
    let base = if stripped.contains('.') {
        stripped.rsplit('.').next().unwrap_or(stripped)
    } else {
        stripped
    };
    let mut words = Vec::new();
    for part in base.split(|ch| ch == '-' || ch == '_') {
        if part.is_empty() {
            continue;
        }
        let mut chars = part.chars();
        if let Some(first) = chars.next() {
            let mut title_word = String::new();
            title_word.push(first.to_ascii_uppercase());
            title_word.extend(chars);
            words.push(title_word);
        }
    }
    if words.is_empty() {
        app_id.to_string()
    } else {
        words.join(" ")
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct WeekDayDate {
    pub date: String,
    pub label: &'static str,
    pub is_today: bool,
    pub is_future: bool,
}

/// Returns the 7 days of the calendar week `week_offset` weeks from the one containing `now_ts`,
/// starting on `week_start` (Qt DayOfWeek `1..=7`, `1=Mo .. 7=Su`, default `1`).
pub fn current_week_dates_with_tz(
    now_ts: i64,
    week_start: u8,
    week_offset: i32,
    tz: &TimeZone,
) -> Result<Vec<WeekDayDate>, String> {
    let clamped = clamp_epoch(now_ts);
    let local_sec = clamped + i64::from(tz.offset_at(clamped));
    let days = local_sec.div_euclid(86_400);
    let today_dow = ((days + 3).rem_euclid(7) as i32) + 1; // 1=Mo..7=Su
    let start_dow = if (1..=7).contains(&week_start) {
        week_start as i32
    } else {
        1
    };
    let days_since_start = (today_dow - start_dow + 7) % 7;

    let mut out = Vec::with_capacity(7);
    for day_offset_in_week in 0..7 {
        let offset = day_offset_in_week - days_since_start + 7 * week_offset;
        let day_entry = local_date_offset_with_tz(clamped, offset, tz)
            .ok_or_else(|| "local_date_offset_with_tz failed".to_string())?;
        out.push(WeekDayDate {
            date: day_entry.key,
            label: day_entry.label,
            is_today: offset == 0,
            is_future: offset > 0,
        });
    }
    Ok(out)
}

pub struct Tracker {
    pub last_ts: Option<i64>,
    pub last_active: bool,
    pub last_app: Option<String>,
    pub last_date: String,
}

impl Tracker {
    pub fn new_with_tz(now_ts: i64, tz: &TimeZone) -> Result<Self, String> {
        let clamped = clamp_epoch(now_ts);
        let date_key = local_date_with_tz(clamped, tz)
            .ok_or_else(|| "local_date_with_tz failed".to_string())?
            .key;
        Ok(Self {
            last_ts: None,
            last_active: false,
            last_app: None,
            last_date: date_key,
        })
    }

    /// Processes a tick and returns `(credited_spans, attributed_app)`.
    /// Credits `[prev_ts, timestamp_sec]` to `self.last_app` when `self.last_active` and this tick
    /// is either active or locked. A merely idle tick (not active, not locked) credits nothing.
    pub fn on_tick_with_tz(
        &mut self,
        active: bool,
        locked: bool,
        app: Option<&str>,
        timestamp_sec: i64,
        tz: &TimeZone,
    ) -> Result<(Vec<(String, u64)>, Option<String>), String> {
        let clamped = clamp_epoch(timestamp_sec);
        let is_active = active && !locked;
        let mut credited = Vec::new();
        let mut attributed_app = None;

        if let Some(prev_ts) = self.last_ts {
            if self.last_active && (is_active || locked) {
                credited = credit_elapsed_with_tz(prev_ts, clamped, tz)?;
                if !credited.is_empty() {
                    attributed_app = self.last_app.clone();
                }
            }
        }

        self.last_ts = Some(clamped);
        self.last_active = is_active;
        self.last_app = if is_active {
            Some(sanitize_app_id(app).unwrap_or_else(|| "desktop".to_string()))
        } else {
            None
        };
        self.last_date = local_date_with_tz(clamped, tz)
            .ok_or_else(|| "local_date_with_tz failed".to_string())?
            .key;

        Ok((credited, attributed_app))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn civil_roundtrip_and_leap_years() {
        for (y, m, d) in [(1970, 1, 1), (2000, 2, 29), (2024, 2, 29), (1900, 3, 1), (2026, 12, 16)] {
            let days = days_from_civil(y, m, d);
            assert_eq!(civil_from_days(days), (y, m, d));
        }
    }

    #[test]
    fn synthetic_tzif_v2_dst_midnight() {
        // Build a minimal TZif v2 with 1 v1 transition (dummy) and 1 v2 transition at 1_700_000_000 (+3600 -> +7200)
        let mut data = Vec::new();
        // v1 header: timecnt=0, typecnt=1
        data.extend_from_slice(b"TZif2");
        data.extend_from_slice(&[0u8; 15]);
        for count in [0u32, 0, 0, 0, 1, 1] {
            data.extend_from_slice(&count.to_be_bytes());
        }
        // v1 ttinfo (6 bytes) + char (1 byte)
        data.extend_from_slice(&3600i32.to_be_bytes());
        data.extend_from_slice(&[0, 0, 0]);

        // v2 header: timecnt=1, typecnt=2
        data.extend_from_slice(b"TZif2");
        data.extend_from_slice(&[0u8; 15]);
        for count in [0u32, 0, 0, 1, 2, 1] {
            data.extend_from_slice(&count.to_be_bytes());
        }
        // v2 transition time (8 bytes)
        data.extend_from_slice(&1_700_000_000i64.to_be_bytes());
        // v2 type index (1 byte)
        data.push(1);
        // v2 ttinfo[0]: +3600
        data.extend_from_slice(&3600i32.to_be_bytes());
        data.extend_from_slice(&[0, 0]);
        // v2 ttinfo[1]: +7200
        data.extend_from_slice(&7200i32.to_be_bytes());
        data.extend_from_slice(&[1, 0]);
        // v2 char
        data.push(0);

        let tz = TimeZone::parse_tzif(&data, 0).unwrap();
        assert_eq!(tz.offset_at(1_699_999_999), 3600);
        assert_eq!(tz.offset_at(1_700_000_000), 7200);
    }

    #[test]
    fn system_timezone_parses_without_panic() {
        let tz = TimeZone::system(0);
        let d = local_date_with_tz(1_797_431_400, &tz).unwrap();
        assert_eq!(d.key.len(), 10);
    }

    #[test]
    fn suspend_gap_clamped() {
        let tz = TimeZone::fixed(0);
        let start = 1_797_431_400;
        let d = local_date_with_tz(start, &tz).unwrap().key;
        assert_eq!(
            credit_elapsed_with_tz(start, start + 60, &tz).unwrap(),
            vec![(d.clone(), 60)]
        );
        assert_eq!(
            credit_elapsed_with_tz(start, start + 90, &tz).unwrap(),
            vec![(d, 90)]
        );
        assert!(credit_elapsed_with_tz(start, start + 91, &tz).unwrap().is_empty());
        assert!(credit_elapsed_with_tz(start, start - 5, &tz).unwrap().is_empty());
    }

    #[test]
    fn midnight_split() {
        let tz = TimeZone::fixed(19_800); // +05:30
        let base = 1_797_431_400;
        let midnight = next_local_midnight_with_tz(base, &tz).unwrap();
        let start = midnight - 30;
        let end = midnight + 30;
        let spans = credit_elapsed_with_tz(start, end, &tz).unwrap();
        assert_eq!(spans.len(), 2);
        assert_eq!(spans[0].0, local_date_with_tz(start, &tz).unwrap().key);
        assert_eq!(spans[0].1, 30);
        assert_eq!(spans[1].0, local_date_with_tz(end, &tz).unwrap().key);
        assert_eq!(spans[1].1, 30);
    }

    #[test]
    fn last_app_attribution_on_app_switch() {
        let tz = TimeZone::fixed(0);
        let t0 = 1_797_431_400;
        let mut tracker = Tracker::new_with_tz(t0, &tz).unwrap();

        let (c1, a1) = tracker.on_tick_with_tz(true, false, Some("firefox"), t0, &tz).unwrap();
        assert!(c1.is_empty());
        assert_eq!(a1, None);

        let (c2, a2) = tracker.on_tick_with_tz(true, false, Some("ghostty"), t0 + 45, &tz).unwrap();
        assert_eq!(c2, vec![(local_date_with_tz(t0, &tz).unwrap().key, 45)]);
        assert_eq!(a2.as_deref(), Some("firefox"));

        let (c3, a3) = tracker.on_tick_with_tz(true, false, Some("ghostty"), t0 + 105, &tz).unwrap();
        assert_eq!(c3, vec![(local_date_with_tz(t0, &tz).unwrap().key, 60)]);
        assert_eq!(a3.as_deref(), Some("ghostty"));
    }

    #[test]
    fn empty_or_none_app_attributes_to_desktop() {
        let tz = TimeZone::fixed(0);
        let t0 = 1_797_431_400;
        let mut tracker = Tracker::new_with_tz(t0, &tz).unwrap();

        let (c1, a1) = tracker.on_tick_with_tz(true, false, None, t0, &tz).unwrap();
        assert!(c1.is_empty());
        assert_eq!(a1, None);

        let (c2, a2) = tracker.on_tick_with_tz(true, false, Some(""), t0 + 30, &tz).unwrap();
        assert_eq!(c2, vec![(local_date_with_tz(t0, &tz).unwrap().key, 30)]);
        assert_eq!(a2.as_deref(), Some("desktop"));

        let (c3, a3) = tracker.on_tick_with_tz(true, false, Some("firefox"), t0 + 60, &tz).unwrap();
        assert_eq!(c3, vec![(local_date_with_tz(t0, &tz).unwrap().key, 30)]);
        assert_eq!(a3.as_deref(), Some("desktop"));
    }

    #[test]
    fn normalize_app_names() {
        assert_eq!(normalize_app_name("org.gnome.Nautilus"), "Nautilus");
        assert_eq!(normalize_app_name("com.mitchellh.ghostty"), "Ghostty");
        assert_eq!(normalize_app_name("brave-browser.desktop"), "Brave Browser");
        assert_eq!(normalize_app_name("firefox"), "Firefox");
    }

    #[test]
    fn calendar_week_mon_and_sun() {
        let tz = TimeZone::fixed(0);
        let wed = 1_797_431_400;
        let mon_week = current_week_dates_with_tz(wed, 1, 0, &tz).unwrap();
        assert_eq!(mon_week.len(), 7);
        assert_eq!(mon_week[0].label, "Mo");
        assert_eq!(mon_week[6].label, "Su");
        assert!(mon_week[2].is_today);
        assert!(!mon_week[2].is_future);
        assert!(mon_week[3].is_future);
        assert!(mon_week[6].is_future);

        let sun_week = current_week_dates_with_tz(wed, 7, 0, &tz).unwrap();
        assert_eq!(sun_week.len(), 7);
        assert_eq!(sun_week[0].label, "Su");
        assert_eq!(sun_week[6].label, "Sa");
        assert!(sun_week[3].is_today);
        assert!(!sun_week[3].is_future);
        assert!(sun_week[4].is_future);
        assert!(sun_week[6].is_future);
    }

    #[test]
    fn lock_credits_tail_but_idle_does_not() {
        let tz = TimeZone::fixed(0);
        let t0 = 1_797_431_400;
        for (locked, expected) in [(true, 40), (false, 0)] {
            let mut tracker = Tracker::new_with_tz(t0, &tz).unwrap();
            tracker.on_tick_with_tz(true, false, Some("firefox"), t0, &tz).unwrap();
            let (spans, app) = tracker.on_tick_with_tz(false, locked, None, t0 + 40, &tz).unwrap();
            assert_eq!(spans.iter().map(|s| s.1).sum::<u64>(), expected);
            assert_eq!(app.as_deref(), locked.then_some("firefox"));
            let (after, _) = tracker.on_tick_with_tz(false, locked, None, t0 + 80, &tz).unwrap();
            assert!(after.is_empty());
        }
    }

    #[test]
    fn past_week_uses_calendar_days_across_dst() {
        let monday = days_from_civil(2026, 3, 30);
        let tz = TimeZone {
            transitions: vec![((monday - 1) * 86_400 + 3600, 3600)],
            initial_offset_sec: 0,
        };
        // Monday 00:30 local; 7 * 86400 s earlier is Sunday 23:30, one week too far back.
        let now = monday * 86_400 + 1800 - 3600;
        let week = current_week_dates_with_tz(now, 1, -1, &tz).unwrap();
        assert_eq!(week[0].date, "2026-03-23");
        assert_eq!(week[6].date, "2026-03-29");
        assert!(week.iter().all(|d| !d.is_today && !d.is_future));
    }

    #[test]
    fn web_app_names() {
        for (id, name) in [
            ("chrome-web.whatsapp.com__-Default", "whatsapp.com"),
            ("brave-chatgpt.com__-Default", "chatgpt.com"),
            ("chrome-calendar.google.com__calendar_u_0_r-Default", "calendar.google.com"),
            ("chromium-www.my-site.com__-Default", "my-site.com"),
            ("chrome-web.com__-Default", "web.com"),
        ] {
            assert_eq!(normalize_app_name(id), name);
        }
        assert_eq!(normalize_app_name("foo-bar.baz__qux"), "Baz Qux");
    }

    #[test]
    fn extreme_timestamps_clamp_without_panicking() {
        let tz = TimeZone::fixed(0);
        assert!(local_date_with_tz(i64::MIN, &tz).is_some());
        assert!(local_date_with_tz(i64::MAX, &tz).is_some());
        assert!(local_date_offset_with_tz(i64::MIN, -7, &tz).is_some());
        assert!(local_date_offset_with_tz(i64::MAX, 7, &tz).is_some());
        assert!(credit_elapsed_with_tz(i64::MIN, i64::MIN + 30, &tz).unwrap().len() <= 1);
        let mut tracker = Tracker::new_with_tz(i64::MIN, &tz).unwrap();
        assert!(tracker.on_tick_with_tz(true, false, Some("app"), i64::MAX, &tz).is_ok());
    }
}
