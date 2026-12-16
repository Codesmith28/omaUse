use std::ffi::{c_char, c_int, c_long};
use std::mem::MaybeUninit;

const _: () = assert!(std::mem::size_of::<c_long>() == 8);

const MIN_EPOCH_SEC: i64 = 0;
const MAX_EPOCH_SEC: i64 = 4_102_444_800; // 2100-01-01T00:00:00Z

/// POSIX `struct tm` layout for `localtime_r` and `mktime` FFI.
/// Rust `std` only exposes UTC epoch seconds; POSIX `libc` handles local
/// timezone offsets and DST transitions without external `chrono`/`time` crates.
#[repr(C)]
struct LocalCalendarTime {
    seconds: c_int,
    minutes: c_int,
    hours: c_int,
    day_of_month: c_int,
    month_zero_based: c_int,
    years_since_1900: c_int,
    day_of_week_sunday_zero: c_int,
    day_of_year: c_int,
    is_dst: c_int,
    utc_offset_sec: c_long,
    timezone_abbr: *const c_char,
}

unsafe extern "C" {
    fn localtime_r(time_ptr: *const i64, result: *mut LocalCalendarTime) -> *mut LocalCalendarTime;
    fn mktime(calendar_time: *mut LocalCalendarTime) -> i64;
}

const WEEKDAYS: [&str; 7] = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"];
pub const MAX_TICK_GAP_SEC: i64 = 90;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LocalDate {
    pub key: String,         // YYYY-MM-DD
    pub year_month: String,  // YYYY-MM
    pub label: &'static str, // Mo..Su
}

pub fn clamp_epoch(timestamp_sec: i64) -> i64 {
    timestamp_sec.clamp(MIN_EPOCH_SEC, MAX_EPOCH_SEC)
}

fn to_local_calendar(timestamp_sec: i64) -> Result<LocalCalendarTime, String> {
    let clamped = clamp_epoch(timestamp_sec);
    let mut calendar = MaybeUninit::<LocalCalendarTime>::uninit();
    let ptr = unsafe { localtime_r(&clamped, calendar.as_mut_ptr()) };
    if ptr.is_null() {
        return Err(format!("localtime_r failed for timestamp_sec={clamped}"));
    }
    Ok(unsafe { calendar.assume_init() })
}

pub fn local_date(timestamp_sec: i64) -> Result<LocalDate, String> {
    let calendar = to_local_calendar(timestamp_sec)?;
    let year = calendar.years_since_1900 + 1900;
    let month = calendar.month_zero_based + 1;
    let day = calendar.day_of_month;
    let weekday_index = ((calendar.day_of_week_sunday_zero + 6) % 7) as usize;
    Ok(LocalDate {
        key: format!("{year:04}-{month:02}-{day:02}"),
        year_month: format!("{year:04}-{month:02}"),
        label: WEEKDAYS[weekday_index],
    })
}

pub fn local_date_offset(timestamp_sec: i64, days_offset: i32) -> Result<LocalDate, String> {
    let mut calendar = to_local_calendar(timestamp_sec)?;
    calendar.hours = 12;
    calendar.minutes = 0;
    calendar.seconds = 0;
    calendar.day_of_month += days_offset;
    calendar.is_dst = -1;
    let normalized_ts = unsafe { mktime(&mut calendar) };
    if normalized_ts == -1 {
        return Err("mktime failed in local_date_offset".to_string());
    }
    local_date(normalized_ts)
}

pub fn next_local_midnight(timestamp_sec: i64) -> Result<i64, String> {
    let mut calendar = to_local_calendar(timestamp_sec)?;
    calendar.hours = 0;
    calendar.minutes = 0;
    calendar.seconds = 0;
    calendar.day_of_month += 1;
    calendar.is_dst = -1;
    let midnight = unsafe { mktime(&mut calendar) };
    if midnight == -1 {
        return Err("mktime failed in next_local_midnight".to_string());
    }
    Ok(midnight)
}

/// Splits an active span `[start_ts, end_ts]` across local midnight boundaries.
/// Discards clock jumps `<= 0` or `> MAX_TICK_GAP_SEC` (90s) for suspend/sleep protection.
pub fn credit_elapsed(start_ts: i64, end_ts: i64) -> Result<Vec<(String, u64)>, String> {
    let start_clamped = clamp_epoch(start_ts);
    let end_clamped = clamp_epoch(end_ts);
    let delta = end_clamped - start_clamped;
    if delta <= 0 || delta > MAX_TICK_GAP_SEC {
        return Ok(Vec::new());
    }

    let mut out = Vec::new();
    let mut cursor_ts = start_clamped;
    while cursor_ts < end_clamped {
        let date = local_date(cursor_ts)?.key;
        let midnight = next_local_midnight(cursor_ts)?;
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

pub fn normalize_app_name(app_id: &str) -> String {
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

/// Returns the 7 days of the calendar week containing `now_ts`,
/// starting on `week_start` (Qt DayOfWeek `1..=7`, `1=Mo .. 7=Su`, default `1`).
pub fn current_week_dates(now_ts: i64, week_start: u8) -> Result<Vec<WeekDayDate>, String> {
    let clamped = clamp_epoch(now_ts);
    let calendar = to_local_calendar(clamped)?;
    let today_dow = ((calendar.day_of_week_sunday_zero + 6) % 7) + 1; // 1=Mo..7=Su
    let start_dow = if (1..=7).contains(&week_start) {
        week_start as i32
    } else {
        1
    };
    let days_since_start = (today_dow - start_dow + 7) % 7;

    let mut out = Vec::with_capacity(7);
    for day_offset_in_week in 0..7 {
        let offset = day_offset_in_week - days_since_start;
        let day_entry = local_date_offset(clamped, offset)?;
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
    pub fn new(now_ts: i64) -> Result<Self, String> {
        let clamped = clamp_epoch(now_ts);
        Ok(Self {
            last_ts: None,
            last_active: false,
            last_app: None,
            last_date: local_date(clamped)?.key,
        })
    }

    /// Processes a tick and returns `(credited_spans, attributed_app)`.
    /// Credits `[prev_ts, timestamp_sec]` to `self.last_app` when `self.last_active && is_active`.
    pub fn on_tick(
        &mut self,
        active: bool,
        locked: bool,
        app: Option<&str>,
        timestamp_sec: i64,
    ) -> Result<(Vec<(String, u64)>, Option<String>), String> {
        let clamped = clamp_epoch(timestamp_sec);
        let is_active = active && !locked;
        let mut credited = Vec::new();
        let mut attributed_app = None;

        if let Some(prev_ts) = self.last_ts {
            if self.last_active && is_active {
                credited = credit_elapsed(prev_ts, clamped)?;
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
        self.last_date = local_date(clamped)?.key;

        Ok((credited, attributed_app))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn suspend_gap_clamped() {
        let start = 1_797_431_400;
        let d = local_date(start).unwrap().key;
        assert_eq!(credit_elapsed(start, start + 60).unwrap(), vec![(d.clone(), 60)]);
        assert_eq!(credit_elapsed(start, start + 90).unwrap(), vec![(d, 90)]);
        assert!(credit_elapsed(start, start + 91).unwrap().is_empty());
        assert!(credit_elapsed(start, start - 5).unwrap().is_empty());
    }

    #[test]
    fn midnight_split() {
        let base = 1_797_431_400;
        let midnight = next_local_midnight(base).unwrap();
        let start = midnight - 30;
        let end = midnight + 30;
        let spans = credit_elapsed(start, end).unwrap();
        assert_eq!(spans.len(), 2);
        assert_eq!(spans[0].0, local_date(start).unwrap().key);
        assert_eq!(spans[0].1, 30);
        assert_eq!(spans[1].0, local_date(end).unwrap().key);
        assert_eq!(spans[1].1, 30);
    }

    #[test]
    fn last_app_attribution_on_app_switch() {
        let t0 = 1_797_431_400;
        let mut tracker = Tracker::new(t0).unwrap();

        let (c1, a1) = tracker.on_tick(true, false, Some("firefox"), t0).unwrap();
        assert!(c1.is_empty());
        assert_eq!(a1, None);

        let (c2, a2) = tracker.on_tick(true, false, Some("ghostty"), t0 + 45).unwrap();
        assert_eq!(c2, vec![(local_date(t0).unwrap().key, 45)]);
        assert_eq!(a2.as_deref(), Some("firefox"));

        let (c3, a3) = tracker.on_tick(true, false, Some("ghostty"), t0 + 105).unwrap();
        assert_eq!(c3, vec![(local_date(t0).unwrap().key, 60)]);
        assert_eq!(a3.as_deref(), Some("ghostty"));
    }

    #[test]
    fn empty_or_none_app_attributes_to_desktop() {
        let t0 = 1_797_431_400;
        let mut tracker = Tracker::new(t0).unwrap();

        let (c1, a1) = tracker.on_tick(true, false, None, t0).unwrap();
        assert!(c1.is_empty());
        assert_eq!(a1, None);

        let (c2, a2) = tracker.on_tick(true, false, Some(""), t0 + 30).unwrap();
        assert_eq!(c2, vec![(local_date(t0).unwrap().key, 30)]);
        assert_eq!(a2.as_deref(), Some("desktop"));

        let (c3, a3) = tracker.on_tick(true, false, Some("firefox"), t0 + 60).unwrap();
        assert_eq!(c3, vec![(local_date(t0).unwrap().key, 30)]);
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
        let wed = 1_797_431_400;
        let mon_week = current_week_dates(wed, 1).unwrap();
        assert_eq!(mon_week.len(), 7);
        assert_eq!(mon_week[0].label, "Mo");
        assert_eq!(mon_week[6].label, "Su");
        assert!(mon_week[2].is_today);
        assert!(!mon_week[2].is_future);
        assert!(mon_week[3].is_future);
        assert!(mon_week[6].is_future);

        let sun_week = current_week_dates(wed, 7).unwrap();
        assert_eq!(sun_week.len(), 7);
        assert_eq!(sun_week[0].label, "Su");
        assert_eq!(sun_week[6].label, "Sa");
        assert!(sun_week[3].is_today);
        assert!(!sun_week[3].is_future);
        assert!(sun_week[4].is_future);
        assert!(sun_week[6].is_future);
    }

    #[test]
    fn extreme_timestamps_clamp_without_panicking() {
        assert!(local_date(i64::MIN).is_ok());
        assert!(local_date(i64::MAX).is_ok());
        assert!(local_date_offset(i64::MIN, -7).is_ok());
        assert!(local_date_offset(i64::MAX, 7).is_ok());
        assert!(credit_elapsed(i64::MIN, i64::MIN + 30).unwrap().len() <= 1);
        let mut tracker = Tracker::new(i64::MIN).unwrap();
        assert!(tracker.on_tick(true, false, Some("app"), i64::MAX).is_ok());
    }
}
