use std::ffi::{CStr, CString, c_char, c_int, c_void};
use std::os::unix::fs::PermissionsExt;
use std::path::Path;
use std::ptr;

#[repr(C)]
struct Sqlite3 {
    _private: [u8; 0],
}

#[repr(C)]
struct Sqlite3Stmt {
    _private: [u8; 0],
}

const SQLITE_OK: c_int = 0;
const SQLITE_ROW: c_int = 100;
const SQLITE_DONE: c_int = 101;
const SQLITE_TRANSIENT: isize = -1;

#[link(name = "sqlite3")]
unsafe extern "C" {
    fn sqlite3_open(filename: *const c_char, out_db: *mut *mut Sqlite3) -> c_int;
    fn sqlite3_close(db: *mut Sqlite3) -> c_int;
    fn sqlite3_exec(
        db: *mut Sqlite3,
        sql_ptr: *const c_char,
        callback: *const c_void,
        arg: *mut c_void,
        errmsg: *mut *mut c_char,
    ) -> c_int;
    fn sqlite3_free(ptr: *mut c_void);
    fn sqlite3_prepare_v2(
        db: *mut Sqlite3,
        sql_ptr: *const c_char,
        sql_len: c_int,
        out_stmt: *mut *mut Sqlite3Stmt,
        pz_tail: *mut *const c_char,
    ) -> c_int;
    fn sqlite3_step(stmt: *mut Sqlite3Stmt) -> c_int;
    fn sqlite3_finalize(stmt: *mut Sqlite3Stmt) -> c_int;
    fn sqlite3_bind_text(
        stmt: *mut Sqlite3Stmt,
        bind_index: c_int,
        value: *const c_char,
        value_len: c_int,
        destructor: isize,
    ) -> c_int;
    fn sqlite3_bind_int64(stmt: *mut Sqlite3Stmt, bind_index: c_int, value: i64) -> c_int;
    fn sqlite3_column_int64(stmt: *mut Sqlite3Stmt, column_index: c_int) -> i64;
    fn sqlite3_column_text(stmt: *mut Sqlite3Stmt, column_index: c_int) -> *const u8;
    fn sqlite3_errmsg(db: *mut Sqlite3) -> *const c_char;
}

pub struct Db {
    handle: *mut Sqlite3,
}

impl Drop for Db {
    fn drop(&mut self) {
        if !self.handle.is_null() {
            unsafe {
                sqlite3_close(self.handle);
            }
            self.handle = ptr::null_mut();
        }
    }
}

struct Stmt {
    raw: *mut Sqlite3Stmt,
}

impl Drop for Stmt {
    fn drop(&mut self) {
        if !self.raw.is_null() {
            unsafe {
                sqlite3_finalize(self.raw);
            }
            self.raw = ptr::null_mut();
        }
    }
}

impl Db {
    pub fn open(path: &Path) -> Result<Self, String> {
        if let Some(parent) = path.parent() {
            if !parent.as_os_str().is_empty() {
                std::fs::create_dir_all(parent)
                    .map_err(|e| format!("create_dir_all failed: {e}"))?;
                let _ = std::fs::set_permissions(parent, std::fs::Permissions::from_mode(0o700));
            }
        }
        let c_path = CString::new(path.to_string_lossy().as_bytes())
            .map_err(|_| "invalid db path".to_string())?;
        let mut handle: *mut Sqlite3 = ptr::null_mut();
        let rc = unsafe { sqlite3_open(c_path.as_ptr(), &mut handle) };
        if rc != SQLITE_OK {
            let msg = if handle.is_null() {
                format!("sqlite3_open failed with code {rc}")
            } else {
                let err = unsafe { CStr::from_ptr(sqlite3_errmsg(handle)) }
                    .to_string_lossy()
                    .into_owned();
                unsafe { sqlite3_close(handle) };
                err
            };
            return Err(msg);
        }

        let db = Self { handle };
        db.exec_batch(
            "PRAGMA busy_timeout=5000;\
             PRAGMA journal_mode=WAL;\
             PRAGMA synchronous=NORMAL;\
             CREATE TABLE IF NOT EXISTS daily_usage (\
                 date TEXT PRIMARY KEY,\
                 active_sec INTEGER NOT NULL\
             );\
             CREATE TABLE IF NOT EXISTS sessions (\
                 id INTEGER PRIMARY KEY AUTOINCREMENT,\
                 date TEXT NOT NULL,\
                 started_at INTEGER NOT NULL,\
                 ended_at INTEGER NOT NULL\
             );\
             CREATE TABLE IF NOT EXISTS meta (\
                 key TEXT PRIMARY KEY,\
                 value TEXT NOT NULL\
             );\
             CREATE TABLE IF NOT EXISTS app_usage (\
                 date TEXT NOT NULL,\
                 app_id TEXT NOT NULL,\
                 active_sec INTEGER NOT NULL,\
                 PRIMARY KEY (date, app_id)\
             );",
        )?;
        if path.exists() {
            let _ = std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o600));
        }
        Ok(db)
    }

    fn last_error(&self) -> String {
        unsafe { CStr::from_ptr(sqlite3_errmsg(self.handle)) }
            .to_string_lossy()
            .into_owned()
    }

    fn exec_batch(&self, sql: &str) -> Result<(), String> {
        let c_sql = CString::new(sql).map_err(|_| "invalid sql".to_string())?;
        let mut errmsg: *mut c_char = ptr::null_mut();
        let rc = unsafe {
            sqlite3_exec(
                self.handle,
                c_sql.as_ptr(),
                ptr::null(),
                ptr::null_mut(),
                &mut errmsg,
            )
        };
        if rc != SQLITE_OK {
            let msg = if errmsg.is_null() {
                self.last_error()
            } else {
                let s = unsafe { CStr::from_ptr(errmsg) }
                    .to_string_lossy()
                    .into_owned();
                unsafe { sqlite3_free(errmsg.cast()) };
                s
            };
            return Err(msg);
        }
        Ok(())
    }

    fn prepare(&self, sql: &str) -> Result<Stmt, String> {
        let c_sql = CString::new(sql).map_err(|_| "invalid sql".to_string())?;
        let mut raw: *mut Sqlite3Stmt = ptr::null_mut();
        let rc = unsafe {
            sqlite3_prepare_v2(self.handle, c_sql.as_ptr(), -1, &mut raw, ptr::null_mut())
        };
        if rc != SQLITE_OK {
            return Err(self.last_error());
        }
        Ok(Stmt { raw })
    }

    fn bind_text(&self, stmt: &Stmt, bind_index: c_int, value: &str) -> Result<(), String> {
        let len = c_int::try_from(value.len())
            .map_err(|_| "text value exceeds c_int::MAX".to_string())?;
        let result_code = unsafe {
            sqlite3_bind_text(
                stmt.raw,
                bind_index,
                value.as_ptr().cast::<c_char>(),
                len,
                SQLITE_TRANSIENT,
            )
        };
        if result_code != SQLITE_OK {
            return Err(self.last_error());
        }
        Ok(())
    }

    fn bind_i64(&self, stmt: &Stmt, bind_index: c_int, value: i64) -> Result<(), String> {
        let result_code = unsafe { sqlite3_bind_int64(stmt.raw, bind_index, value) };
        if result_code != SQLITE_OK {
            return Err(self.last_error());
        }
        Ok(())
    }

    pub fn with_transaction<T, F: FnOnce(&Self) -> Result<T, String>>(
        &self,
        f: F,
    ) -> Result<T, String> {
        self.exec_batch("BEGIN IMMEDIATE;")?;
        match f(self) {
            Ok(val) => {
                self.exec_batch("COMMIT;")?;
                Ok(val)
            }
            Err(err) => {
                let _ = self.exec_batch("ROLLBACK;");
                Err(err)
            }
        }
    }

    pub fn add_daily_usage(&self, date: &str, sec: u64) -> Result<(), String> {
        if sec == 0 {
            return Ok(());
        }
        let sec_i64 = i64::try_from(sec).map_err(|_| "sec exceeds i64::MAX".to_string())?;
        let stmt = self.prepare(
            "INSERT INTO daily_usage (date, active_sec) VALUES (?1, ?2) \
             ON CONFLICT(date) DO UPDATE SET active_sec = active_sec + excluded.active_sec",
        )?;
        self.bind_text(&stmt, 1, date)?;
        self.bind_i64(&stmt, 2, sec_i64)?;
        let rc = unsafe { sqlite3_step(stmt.raw) };
        if rc != SQLITE_DONE {
            return Err(self.last_error());
        }
        Ok(())
    }

    pub fn get_daily_usage(&self, date: &str) -> Result<u64, String> {
        let stmt = self.prepare("SELECT active_sec FROM daily_usage WHERE date = ?1")?;
        self.bind_text(&stmt, 1, date)?;
        let rc = unsafe { sqlite3_step(stmt.raw) };
        match rc {
            SQLITE_ROW => Ok(unsafe { sqlite3_column_int64(stmt.raw, 0) }.max(0) as u64),
            SQLITE_DONE => Ok(0),
            _ => Err(self.last_error()),
        }
    }

    pub fn get_month_usage(&self, ym_prefix: &str) -> Result<u64, String> {
        let stmt = self.prepare(
            "SELECT COALESCE(SUM(active_sec), 0) FROM daily_usage WHERE date LIKE ?1",
        )?;
        let pattern = format!("{ym_prefix}-%");
        self.bind_text(&stmt, 1, &pattern)?;
        let rc = unsafe { sqlite3_step(stmt.raw) };
        if rc == SQLITE_ROW {
            Ok(unsafe { sqlite3_column_int64(stmt.raw, 0) }.max(0) as u64)
        } else {
            Err(self.last_error())
        }
    }

    /// Runs a query returning one integer; NULL (no rows to average) reads as 0.
    fn query_sec(&self, sql: &str, args: &[&str]) -> Result<u64, String> {
        let stmt = self.prepare(sql)?;
        for (index, arg) in args.iter().enumerate() {
            self.bind_text(&stmt, index as c_int + 1, arg)?;
        }
        if unsafe { sqlite3_step(stmt.raw) } != SQLITE_ROW {
            return Err(self.last_error());
        }
        Ok(unsafe { sqlite3_column_int64(stmt.raw, 0) }.max(0) as u64)
    }

    /// Average of the used days before `today` that fall on the same weekday as `date`.
    pub fn get_weekday_average(&self, date: &str, today: &str) -> Result<u64, String> {
        self.query_sec(
            "SELECT AVG(active_sec) FROM daily_usage WHERE active_sec > 0 AND date < ?2 \
             AND strftime('%w', date) = strftime('%w', ?1)",
            &[date, today],
        )
    }

    /// Average total of the used weeks before the one starting on `week_start_date`.
    pub fn get_week_average(&self, week_start_date: &str) -> Result<u64, String> {
        self.query_sec(
            "SELECT AVG(total) FROM (SELECT SUM(active_sec) AS total FROM daily_usage \
             WHERE active_sec > 0 AND date < ?1 \
             GROUP BY CAST((julianday(?1) - julianday(date) - 1) / 7 AS INTEGER))",
            &[week_start_date],
        )
    }

    pub fn has_usage_before(&self, date: &str) -> Result<bool, String> {
        let stmt = self.prepare("SELECT 1 FROM daily_usage WHERE date < ?1 LIMIT 1")?;
        self.bind_text(&stmt, 1, date)?;
        match unsafe { sqlite3_step(stmt.raw) } {
            SQLITE_ROW => Ok(true),
            SQLITE_DONE => Ok(false),
            _ => Err(self.last_error()),
        }
    }

    pub fn get_recent_days(&self, limit: usize) -> Result<Vec<(String, u64)>, String> {
        let limit_i64 = i64::try_from(limit).map_err(|_| "limit exceeds i64::MAX".to_string())?;
        let stmt = self.prepare(
            "SELECT date, active_sec FROM daily_usage ORDER BY date DESC LIMIT ?1",
        )?;
        self.bind_i64(&stmt, 1, limit_i64)?;
        let mut out = Vec::new();
        loop {
            let rc = unsafe { sqlite3_step(stmt.raw) };
            match rc {
                SQLITE_ROW => {
                    let ptr = unsafe { sqlite3_column_text(stmt.raw, 0) };
                    let date = if ptr.is_null() {
                        String::new()
                    } else {
                        unsafe { CStr::from_ptr(ptr.cast::<c_char>()) }
                            .to_string_lossy()
                            .into_owned()
                    };
                    let sec = unsafe { sqlite3_column_int64(stmt.raw, 1) }.max(0) as u64;
                    out.push((date, sec));
                }
                SQLITE_DONE => break,
                _ => return Err(self.last_error()),
            }
        }
        Ok(out)
    }

    pub fn get_meta(&self, key: &str) -> Result<Option<String>, String> {
        let stmt = self.prepare("SELECT value FROM meta WHERE key = ?1")?;
        self.bind_text(&stmt, 1, key)?;
        let rc = unsafe { sqlite3_step(stmt.raw) };
        match rc {
            SQLITE_ROW => {
                let ptr = unsafe { sqlite3_column_text(stmt.raw, 0) };
                if ptr.is_null() {
                    Ok(None)
                } else {
                    Ok(Some(
                        unsafe { CStr::from_ptr(ptr.cast::<c_char>()) }
                            .to_string_lossy()
                            .into_owned(),
                    ))
                }
            }
            SQLITE_DONE => Ok(None),
            _ => Err(self.last_error()),
        }
    }

    pub fn set_meta(&self, key: &str, value: &str) -> Result<(), String> {
        let stmt = self.prepare(
            "INSERT INTO meta (key, value) VALUES (?1, ?2) \
             ON CONFLICT(key) DO UPDATE SET value = excluded.value",
        )?;
        self.bind_text(&stmt, 1, key)?;
        self.bind_text(&stmt, 2, value)?;
        let rc = unsafe { sqlite3_step(stmt.raw) };
        if rc != SQLITE_DONE {
            return Err(self.last_error());
        }
        Ok(())
    }

    fn delete_where_date_op_in_tx(&self, comparator: &str, date_arg: &str) -> Result<(), String> {
        for table in ["daily_usage", "sessions", "app_usage"] {
            let sql = format!("DELETE FROM {table} WHERE date {comparator} ?1");
            let stmt = self.prepare(&sql)?;
            self.bind_text(&stmt, 1, date_arg)?;
            if unsafe { sqlite3_step(stmt.raw) } != SQLITE_DONE {
                return Err(self.last_error());
            }
        }
        Ok(())
    }

    fn delete_where_date_op(&self, comparator: &str, date_arg: &str) -> Result<(), String> {
        self.with_transaction(|tx| tx.delete_where_date_op_in_tx(comparator, date_arg))
    }

    pub fn reset_date(&self, date: &str) -> Result<(), String> {
        self.delete_where_date_op("=", date)
    }

    pub fn reset_all(&self) -> Result<(), String> {
        self.with_transaction(|tx| {
            tx.exec_batch("DELETE FROM daily_usage; DELETE FROM sessions; DELETE FROM app_usage;")
        })
    }

    #[cfg(test)]
    pub fn prune_older_than(&self, cutoff_date: &str) -> Result<(), String> {
        self.delete_where_date_op("<", cutoff_date)
    }

    #[cfg(test)]
    pub fn prune_older_than_in_tx(&self, cutoff_date: &str) -> Result<(), String> {
        self.delete_where_date_op_in_tx("<", cutoff_date)
    }

    pub fn add_app_usage(&self, date: &str, app_id: &str, sec: u64) -> Result<(), String> {
        if sec == 0 || app_id.is_empty() {
            return Ok(());
        }
        let sec_i64 = i64::try_from(sec).map_err(|_| "sec exceeds i64::MAX".to_string())?;
        let stmt = self.prepare(
            "INSERT INTO app_usage (date, app_id, active_sec) VALUES (?1, ?2, ?3) \
             ON CONFLICT(date, app_id) DO UPDATE SET active_sec = active_sec + excluded.active_sec",
        )?;
        self.bind_text(&stmt, 1, date)?;
        self.bind_text(&stmt, 2, app_id)?;
        self.bind_i64(&stmt, 3, sec_i64)?;
        let rc = unsafe { sqlite3_step(stmt.raw) };
        if rc != SQLITE_DONE {
            return Err(self.last_error());
        }
        Ok(())
    }

    pub fn get_apps_for_date(&self, date: &str) -> Result<Vec<(String, u64)>, String> {
        let stmt = self.prepare(
            "SELECT app_id, active_sec FROM app_usage WHERE date = ?1 \
             ORDER BY active_sec DESC, app_id ASC",
        )?;
        self.bind_text(&stmt, 1, date)?;
        let mut out = Vec::new();
        loop {
            let rc = unsafe { sqlite3_step(stmt.raw) };
            match rc {
                SQLITE_ROW => {
                    let ptr = unsafe { sqlite3_column_text(stmt.raw, 0) };
                    let app_id = if ptr.is_null() {
                        String::new()
                    } else {
                        unsafe { CStr::from_ptr(ptr.cast::<c_char>()) }
                            .to_string_lossy()
                            .into_owned()
                    };
                    let sec = unsafe { sqlite3_column_int64(stmt.raw, 1) }.max(0) as u64;
                    out.push((app_id, sec));
                }
                SQLITE_DONE => break,
                _ => return Err(self.last_error()),
            }
        }
        Ok(out)
    }

    pub fn get_apps_for_range(
        &self,
        start_date: &str,
        end_date: &str,
    ) -> Result<Vec<(String, u64)>, String> {
        let stmt = self.prepare(
            "SELECT app_id, SUM(active_sec) as total_sec FROM app_usage \
             WHERE date >= ?1 AND date <= ?2 \
             GROUP BY app_id \
             ORDER BY total_sec DESC, app_id ASC",
        )?;
        self.bind_text(&stmt, 1, start_date)?;
        self.bind_text(&stmt, 2, end_date)?;
        let mut out = Vec::new();
        loop {
            let rc = unsafe { sqlite3_step(stmt.raw) };
            match rc {
                SQLITE_ROW => {
                    let ptr = unsafe { sqlite3_column_text(stmt.raw, 0) };
                    let app_id = if ptr.is_null() {
                        String::new()
                    } else {
                        unsafe { CStr::from_ptr(ptr.cast::<c_char>()) }
                            .to_string_lossy()
                            .into_owned()
                    };
                    let sec = unsafe { sqlite3_column_int64(stmt.raw, 1) }.max(0) as u64;
                    out.push((app_id, sec));
                }
                SQLITE_DONE => break,
                _ => return Err(self.last_error()),
            }
        }
        Ok(out)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_db_path(name: &str) -> std::path::PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        std::env::temp_dir().join(format!("omause_test_{name}_{nanos}.db"))
    }

    fn cleanup_db_files(path: &Path) {
        let _ = std::fs::remove_file(path);
        let wal = Path::new(&format!("{}-wal", path.display())).to_path_buf();
        let shm = Path::new(&format!("{}-shm", path.display())).to_path_buf();
        let _ = std::fs::remove_file(wal);
        let _ = std::fs::remove_file(shm);
    }

    #[test]
    fn daily_usage_and_monthly_sum() {
        let path = temp_db_path("monthly");
        let db = Db::open(&path).unwrap();
        db.add_daily_usage("2026-12-01", 100).unwrap();
        db.add_daily_usage("2026-12-01", 50).unwrap();
        db.add_daily_usage("2026-12-15", 200).unwrap();
        db.add_daily_usage("2026-11-30", 999).unwrap();

        assert_eq!(db.get_daily_usage("2026-12-01").unwrap(), 150);
        assert_eq!(db.get_month_usage("2026-12").unwrap(), 350);
        assert_eq!(db.get_month_usage("2026-11").unwrap(), 999);

        drop(db);
        cleanup_db_files(&path);
    }

    #[test]
    fn weekday_and_week_averages() {
        let path = temp_db_path("averages");
        let db = Db::open(&path).unwrap();
        assert_eq!(db.get_weekday_average("2026-12-21", "2026-12-21").unwrap(), 0);
        assert_eq!(db.get_week_average("2026-12-21").unwrap(), 0);
        // Mondays 7, 14 and 21 (today); Sundays 13 and 20 close their weeks.
        for (date, sec) in [
            ("2026-12-07", 100),
            ("2026-12-13", 10),
            ("2026-12-14", 300),
            ("2026-12-20", 30),
            ("2026-12-21", 9999),
        ] {
            db.add_daily_usage(date, sec).unwrap();
        }
        assert_eq!(db.get_weekday_average("2026-12-21", "2026-12-21").unwrap(), 200);
        assert_eq!(db.get_week_average("2026-12-21").unwrap(), 220);

        drop(db);
        cleanup_db_files(&path);
    }

    #[test]
    fn prune_90_days() {
        let path = temp_db_path("prune");
        let db = Db::open(&path).unwrap();
        db.add_daily_usage("2026-09-01", 10).unwrap();
        db.add_daily_usage("2026-09-17", 20).unwrap();
        db.add_daily_usage("2026-12-16", 30).unwrap();

        db.prune_older_than("2026-09-17").unwrap();
        assert_eq!(db.get_daily_usage("2026-09-01").unwrap(), 0);
        assert_eq!(db.get_daily_usage("2026-09-17").unwrap(), 20);
        assert_eq!(db.get_daily_usage("2026-12-16").unwrap(), 30);

        drop(db);
        cleanup_db_files(&path);
    }

    #[test]
    fn meta_and_reset() {
        let path = temp_db_path("meta");
        let db = Db::open(&path).unwrap();
        assert_eq!(db.get_meta("paused").unwrap(), None);
        db.set_meta("paused", "1").unwrap();
        assert_eq!(db.get_meta("paused").unwrap().as_deref(), Some("1"));

        db.add_daily_usage("2026-12-16", 120).unwrap();
        db.reset_date("2026-12-16").unwrap();
        assert_eq!(db.get_daily_usage("2026-12-16").unwrap(), 0);

        drop(db);
        cleanup_db_files(&path);
    }

    #[test]
    fn app_usage_upsert_sort_and_prune() {
        let path = temp_db_path("app_usage");
        let db = Db::open(&path).unwrap();
        db.add_app_usage("2026-12-16", "firefox", 100).unwrap();
        db.add_app_usage("2026-12-16", "ghostty", 200).unwrap();
        db.add_app_usage("2026-12-16", "firefox", 150).unwrap();
        db.add_app_usage("2026-12-16", "alacritty", 250).unwrap();
        db.add_app_usage("2026-09-01", "old_app", 50).unwrap();

        let apps = db.get_apps_for_date("2026-12-16").unwrap();
        assert_eq!(
            apps,
            vec![
                ("alacritty".to_string(), 250),
                ("firefox".to_string(), 250),
                ("ghostty".to_string(), 200),
            ]
        );

        db.prune_older_than("2026-09-17").unwrap();
        assert!(db.get_apps_for_date("2026-09-01").unwrap().is_empty());
        assert_eq!(db.get_apps_for_date("2026-12-16").unwrap().len(), 3);

        drop(db);
        cleanup_db_files(&path);
    }

    #[test]
    fn checked_ffi_bounds_and_transaction_rollback() {
        let path = temp_db_path("tx_bounds");
        let db = Db::open(&path).unwrap();

        assert!(db.add_daily_usage("2026-12-16", u64::MAX).is_err());
        assert!(db.add_app_usage("2026-12-16", "firefox", u64::MAX).is_err());

        let res: Result<(), String> = db.with_transaction(|tx| {
            tx.add_daily_usage("2026-12-16", 120)?;
            Err("simulated failure".to_string())
        });
        assert!(res.is_err());
        assert_eq!(db.get_daily_usage("2026-12-16").unwrap(), 0);

        db.with_transaction(|tx| {
            tx.add_daily_usage("2026-12-16", 120)?;
            tx.add_app_usage("2026-12-16", "firefox", 120)?;
            tx.prune_older_than_in_tx("2026-09-17")?;
            Ok(())
        })
        .unwrap();
        assert_eq!(db.get_daily_usage("2026-12-16").unwrap(), 120);
        assert_eq!(
            db.get_apps_for_date("2026-12-16").unwrap(),
            vec![("firefox".to_string(), 120)]
        );

        drop(db);
        cleanup_db_files(&path);
    }
}
