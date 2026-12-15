// MODIFIED by Clover Terminal (feature 1): local backups, snapshots and restore.
//! Local backup and restore for the user's own data: one .cloverbackup JSON file
//! with a manifest and checksums, kept under `{data}/Backups`. No secrets are
//! ever included: no Keychain values, no trading-key vault, no sessions.

use std::path::{Path as FsPath, PathBuf};

use axum::extract::{ConnectInfo, Path, State};
use axum::http::HeaderMap;
use std::net::SocketAddr;
use axum::http::StatusCode;
use axum::Json;
use serde_json::{json, Map, Value};
use sha2::{Digest, Sha256};
use tradoor_store::now_ms;

use crate::api::AppState;

/// User data tables included by default (no secrets, no session rows).
pub const USER_TABLES: &[&str] = &[
    "workspace",
    "drawing",
    "alert",
    "alert_log",
    "journal_trade",
    "journal_review",
    "frost_script",
    "training_account",
    "training_order",
    "training_position",
    "training_trade",
    "indicator_favourite",
    "flow_watch",
    "flow_follow",
    "signal_watch",
];

/// Re-fetchable market data, included only when the user asks.
pub const MARKET_TABLES: &[&str] = &[
    "funding",
    "open_interest",
    "heatmap_block",
    "footprint_minute",
    "footprint_hour",
    "footprint_archive",
    "second_bars",
    "long_short",
    "liquidation",
    "liquidation_minute",
    "flow_minute",
    "flow_event",
    "index_bar",
    "index_hour",
    "index_tick",
];

pub const FORMAT: &str = "cloverbackup";
pub const FORMAT_VERSION: i64 = 1;
const KEEP_LAST: usize = 10;
const KEEP_DAYS: i64 = 14;
const DAY: i64 = 86_400_000;

type Reply = Result<Json<Value>, (StatusCode, Json<Value>)>;

fn fail<T>(status: StatusCode, message: &str) -> Result<T, (StatusCode, Json<Value>)> {
    Err((status, Json(json!({ "error": message }))))
}

fn dir_of(data: &FsPath) -> PathBuf {
    data.join("Backups")
}

fn sha(hex: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(hex);
    h.finalize().iter().map(|b| format!("{b:02x}")).collect()
}

fn valid_name(name: &str) -> bool {
    !name.is_empty()
        && name.len() < 120
        && !name.contains('/')
        && !name.contains('\\')
        && !name.contains("..")
        && name.ends_with(".cloverbackup")
}

fn config_path(data: &FsPath) -> PathBuf {
    dir_of(data).join("config.json")
}

fn read_auto(data: &FsPath) -> bool {
    std::fs::read_to_string(config_path(data))
        .ok()
        .and_then(|s| serde_json::from_str::<Value>(&s).ok())
        .and_then(|v| v.get("auto").and_then(Value::as_bool))
        .unwrap_or(true)
}

fn write_auto(data: &FsPath, auto: bool) -> Result<(), String> {
    std::fs::create_dir_all(dir_of(data)).map_err(|e| e.to_string())?;
    let body = serde_json::to_string(&json!({ "auto": auto, "keepLast": KEEP_LAST, "keepDays": KEEP_DAYS })).map_err(|e| e.to_string())?;
    std::fs::write(config_path(data), body).map_err(|e| e.to_string())
}

async fn schema_version(client: &tokio_postgres::Client) -> i64 {
    client
        .query_opt("SELECT max(version) FROM refinery_schema_history", &[])
        .await
        .ok()
        .flatten()
        .and_then(|r| r.get::<_, Option<i32>>(0))
        .map(i64::from)
        .unwrap_or(0)
}

async fn dump_table(client: &tokio_postgres::Client, table: &str) -> Result<Vec<Value>, String> {
    let sql = format!("SELECT COALESCE(json_agg(row_to_json(t)), '[]'::json) FROM (SELECT * FROM {table}) t");
    let row = client.query_one(sql.as_str(), &[]).await.map_err(|e| format!("{table}: {e}"))?;
    // The column is json, not text: read it as a Value or the conversion fails
    // and the table would be dumped as empty.
    let value: Value = row.try_get::<_, Value>(0).unwrap_or_else(|_| Value::Array(vec![]));
    Ok(match value {
        Value::Array(rows) => rows,
        _ => vec![],
    })
}

/// A manifest summary of one backup file, or None when it is not readable.
fn meta_of(path: &FsPath) -> Option<Value> {
    let text = std::fs::read_to_string(path).ok()?;
    let doc: Value = serde_json::from_str(&text).ok()?;
    let name = path.file_name()?.to_string_lossy().to_string();
    let size = std::fs::metadata(path).ok().map(|m| m.len()).unwrap_or(0);
    Some(json!({
        "name": name,
        "createdAt": doc.get("createdAt").cloned().unwrap_or(Value::Null),
        "reason": doc.get("reason").cloned().unwrap_or(Value::Null),
        "size": size,
        "appVersion": doc.get("appVersion").cloned().unwrap_or(Value::Null),
        "schemaVersion": doc.get("schemaVersion").cloned().unwrap_or(Value::Null),
        "formatVersion": doc.get("formatVersion").cloned().unwrap_or(Value::Null),
        "includeMarket": doc.get("includeMarket").and_then(Value::as_bool).unwrap_or(false),
        "included": doc.get("included").cloned().unwrap_or(Value::Null),
        "valid": true,
    }))
}

fn list_files(data: &FsPath) -> Vec<(String, i64, PathBuf)> {
    let dir = dir_of(data);
    let mut out = Vec::new();
    if let Ok(read) = std::fs::read_dir(&dir) {
        for entry in read.flatten() {
            let path = entry.path();
            if !path.is_file() {
                continue;
            }
            let name = entry.file_name().to_string_lossy().to_string();
            if !valid_name(&name) {
                continue;
            }
            let created = std::fs::read_to_string(&path)
                .ok()
                .and_then(|s| serde_json::from_str::<Value>(&s).ok())
                .and_then(|v| v.get("createdAt").and_then(Value::as_i64))
                .unwrap_or(0);
            out.push((name, created, path));
        }
    }
    out.sort_by(|a, b| b.1.cmp(&a.1));
    out
}

fn prune(data: &FsPath) {
    let files = list_files(data);
    let mut keep: std::collections::HashSet<String> = files.iter().take(KEEP_LAST).map(|(n, _, _)| n.clone()).collect();
    let now = now_ms();
    let cutoff = now - KEEP_DAYS * DAY;
    let mut days: std::collections::HashSet<i64> = std::collections::HashSet::new();
    for (name, created, _) in &files {
        if *created < cutoff || days.contains(&(created / DAY)) {
            continue;
        }
        days.insert(created / DAY);
        keep.insert(name.clone());
    }
    for (name, _, path) in files {
        if !keep.contains(&name) {
            let _ = std::fs::remove_file(path);
        }
    }
}

async fn pool_client(state: &AppState) -> Result<deadpool_postgres::Client, String> {
    state.pool.get().await.map_err(|e| e.to_string())
}

/// Creates one snapshot file; returns its manifest.
pub async fn create_snapshot(pool: &deadpool_postgres::Pool, data: &FsPath, reason: &str, include_market: bool) -> Result<Value, String> {
    let client = pool.get().await.map_err(|e| e.to_string())?;
    let version = schema_version(&client).await;
    let mut payload = Map::new();
    let mut included = Vec::new();
    let mut tables: Vec<&str> = USER_TABLES.to_vec();
    if include_market {
        tables.extend(MARKET_TABLES.iter().copied());
    }
    for table in tables {
        let rows = dump_table(&client, table).await?;
        let text = serde_json::to_string(&rows).map_err(|e| e.to_string())?;
        included.push(json!({ "table": table, "rows": rows.len(), "sha256": sha(text.as_bytes()) }));
        payload.insert(table.to_string(), Value::Array(rows));
    }
    let payload_value = Value::Object(payload);
    let payload_text = serde_json::to_string(&payload_value).map_err(|e| e.to_string())?;
    let checksum = sha(payload_text.as_bytes());
    let created_at = now_ms();
    let reason_clean: String = reason.chars().filter(|c| c.is_ascii_alphanumeric() || *c == ' ' || *c == '-' || *c == '_').take(40).collect();
    let reason_clean = if reason_clean.trim().is_empty() { "manual".to_string() } else { reason_clean.trim().replace(' ', "-") };
    let stamp = {
        let secs = created_at / 1000;
        let days = secs / 86_400;
        let rem = secs % 86_400;
        // Civil date from days since epoch (UTC).
        let z = days + 719_468;
        let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
        let doe = z - era * 146_097;
        let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
        let y = yoe + era * 400;
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
        let mp = (5 * doy + 2) / 153;
        let d = doy - (153 * mp + 2) / 5 + 1;
        let m = mp + if mp < 10 { 3 } else { -9 };
        let y = y + if m <= 2 { 1 } else { 0 };
        format!("{y:04}-{m:02}-{d:02}-{:02}-{:02}-{:02}", rem / 3600, (rem / 60) % 60, rem % 60)
    };
    let name = format!("clover-backup-{stamp}-{reason_clean}.cloverbackup");
    let doc = json!({
        "format": FORMAT,
        "formatVersion": FORMAT_VERSION,
        "appVersion": env!("CARGO_PKG_VERSION"),
        "schemaVersion": version,
        "createdAt": created_at,
        "reason": reason,
        "includeMarket": include_market,
        "included": included,
        "checksum": checksum,
        "payload": payload_value,
    });
    let dir = dir_of(data);
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    let tmp = dir.join(format!(".{name}.tmp"));
    let path = dir.join(&name);
    std::fs::write(&tmp, serde_json::to_vec(&doc).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
    std::fs::rename(&tmp, &path).map_err(|e| e.to_string())?;
    prune(data);
    meta_of(&path).ok_or_else(|| "the snapshot could not be read back".to_string())
}

fn parse_and_check(doc: &Value, current: i64) -> Result<(Vec<&'static str>, Map<String, Value>), String> {
    if doc.get("format").and_then(Value::as_str) != Some(FORMAT) {
        return Err("Not a Clover Terminal backup file.".into());
    }
    let fv = doc.get("formatVersion").and_then(Value::as_i64).unwrap_or(0);
    if fv < 1 || fv > FORMAT_VERSION {
        return Err("This backup uses a newer format than this app can read.".into());
    }
    let sv = doc.get("schemaVersion").and_then(Value::as_i64).unwrap_or(0);
    if sv > current {
        return Err("This backup uses a newer database schema than this app can read.".into());
    }
    let payload = doc.get("payload").and_then(Value::as_object).cloned().ok_or("The backup has no data.")?;
    let text = serde_json::to_string(&Value::Object(payload.clone())).map_err(|e| e.to_string())?;
    let checksum = doc.get("checksum").and_then(Value::as_str).unwrap_or("");
    if checksum != sha(text.as_bytes()) {
        return Err("The backup file is damaged: its checksum does not match.".into());
    }
    let mut tables: Vec<&'static str> = Vec::new();
    let included_market = doc.get("includeMarket").and_then(Value::as_bool).unwrap_or(false);
    for t in USER_TABLES {
        if payload.contains_key(*t) {
            tables.push(t);
        }
    }
    if included_market {
        for t in MARKET_TABLES {
            if payload.contains_key(*t) {
                tables.push(t);
            }
        }
    }
    Ok((tables, payload))
}

async fn restore_doc(pool: &deadpool_postgres::Pool, data: &FsPath, doc: &Value) -> Result<Value, String> {
    let mut client = pool.get().await.map_err(|e| e.to_string())?;
    let current = schema_version(&client).await;
    let (tables, payload) = parse_and_check(doc, current)?;
    // Safety snapshot of the current state first.
    drop(client);
    let safety = create_snapshot(pool, data, "before restore", false).await?;
    let mut client = pool.get().await.map_err(|e| e.to_string())?;
    let tx = client.transaction().await.map_err(|e| e.to_string())?;
    let mut counts = Vec::new();
    for table in tables {
        let rows = payload.get(table).cloned().unwrap_or(Value::Array(vec![]));
        let rows_text = serde_json::to_string(&rows).map_err(|e| e.to_string())?;
        tx.execute(format!("DELETE FROM {table}").as_str(), &[]).await.map_err(|e| format!("{table}: {e}"))?;
        tx.execute(
            format!("INSERT INTO {table} SELECT * FROM json_populate_recordset(NULL::{table}, $1::text::json)").as_str(),
            &[&rows_text],
        )
        .await
        .map_err(|e| format!("{table}: {e}"))?;
        counts.push(json!({ "table": table, "rows": rows.as_array().map(|a| a.len()).unwrap_or(0) }));
        // Keep an integer id sequence ahead of the restored rows. Some tables
        // have no `id` column and some use a text id, so check first: an error
        // here would abort the whole restore transaction.
        let has_id = tx
            .query_opt(
                "SELECT 1 FROM pg_attribute WHERE attrelid = to_regclass($1) AND attname = 'id' AND attnum > 0 AND NOT attisdropped",
                &[&table],
            )
            .await
            .ok()
            .flatten()
            .is_some();
        if has_id {
            if let Ok(Some(row)) = tx.query_opt("SELECT pg_get_serial_sequence($1, 'id')", &[&table]).await {
                if let Some(seq) = row.get::<_, Option<String>>(0) {
                    let _ = tx
                        .execute(
                            format!("SELECT setval($1, COALESCE((SELECT max(id) FROM {table}), 0) + 1, false)").as_str(),
                            &[&seq],
                        )
                        .await;
                }
            }
        }
    }
    tx.commit().await.map_err(|e| e.to_string())?;
    Ok(json!({ "restored": counts, "safety": safety.get("name").cloned().unwrap_or(Value::Null) }))
}

pub async fn start_scheduler(pool: deadpool_postgres::Pool, data: PathBuf) {
    tokio::spawn(async move {
        loop {
            if read_auto(&data) {
                let today_start = (now_ms() / DAY) * DAY;
                let newest = list_files(&data).first().map(|(_, created, _)| *created).unwrap_or(0);
                if newest < today_start || list_files(&data).is_empty() {
                    if let Err(e) = create_snapshot(&pool, &data, "daily", false).await {
                        tracing::warn!(error = %e, "daily backup snapshot");
                    }
                }
            }
            tokio::time::sleep(std::time::Duration::from_secs(1800)).await;
        }
    });
}

fn market_bytes_sql() -> String {
    let list = MARKET_TABLES.iter().map(|t| format!("'{t}'")).collect::<Vec<_>>().join(",");
    format!("SELECT COALESCE(sum(pg_total_relation_size(relid)), 0) FROM pg_stat_user_tables WHERE relname IN ({list})")
}

pub async fn list(State(state): State<AppState>) -> Json<Value> {
    let mut backups = Vec::new();
    for (_, _, path) in list_files(&state.data.root()) {
        if let Some(meta) = meta_of(&path) {
            backups.push(meta);
        }
    }
    let client = pool_client(&state).await.ok();
    let (version, market_bytes) = match client {
        Some(c) => {
            let v = schema_version(&c).await;
            let b: i64 = c.query_one(market_bytes_sql().as_str(), &[]).await.ok().and_then(|r| r.try_get::<_, i64>(0).ok()).unwrap_or(0);
            (v, b)
        }
        None => (0, 0),
    };
    Json(json!({
        "backups": backups,
        "config": { "auto": read_auto(&state.data.root()), "keepLast": KEEP_LAST, "keepDays": KEEP_DAYS },
        "schemaVersion": version,
        "marketBytes": market_bytes,
    }))
}

#[derive(serde::Deserialize)]
pub struct CreateBody {
    reason: Option<String>,
    #[serde(rename = "includeMarket")]
    include_market: Option<bool>,
}

pub async fn create(State(state): State<AppState>, Json(body): Json<CreateBody>) -> Reply {
    let reason = body.reason.unwrap_or_else(|| "manual".into());
    match create_snapshot(&state.pool, &state.data.root(), &reason, body.include_market.unwrap_or(false)).await {
        Ok(meta) => Ok(Json(json!({ "backup": meta }))),
        Err(e) => fail(StatusCode::INTERNAL_SERVER_ERROR, &e),
    }
}

#[derive(serde::Deserialize)]
pub struct RestoreBody {
    name: String,
}

pub async fn restore(State(state): State<AppState>, Json(body): Json<RestoreBody>) -> Reply {
    if !valid_name(&body.name) {
        return fail(StatusCode::BAD_REQUEST, "invalid backup name");
    }
    let path = dir_of(&state.data.root()).join(&body.name);
    let text = match std::fs::read_to_string(&path) {
        Ok(t) => t,
        Err(_) => return fail(StatusCode::NOT_FOUND, "backup not found"),
    };
    let doc: Value = match serde_json::from_str(&text) {
        Ok(d) => d,
        Err(_) => return fail(StatusCode::BAD_REQUEST, "the backup file is damaged: it is not valid JSON."),
    };
    match restore_doc(&state.pool, &state.data.root(), &doc).await {
        Ok(result) => Ok(Json(result)),
        Err(e) => fail(StatusCode::BAD_REQUEST, &e),
    }
}

pub async fn restore_file(State(state): State<AppState>, Json(doc): Json<Value>) -> Reply {
    match restore_doc(&state.pool, &state.data.root(), &doc).await {
        Ok(result) => Ok(Json(result)),
        Err(e) => fail(StatusCode::BAD_REQUEST, &e),
    }
}

pub async fn remove(State(state): State<AppState>, Path(name): Path<String>) -> Reply {
    if !valid_name(&name) {
        return fail(StatusCode::BAD_REQUEST, "invalid backup name");
    }
    let path = dir_of(&state.data.root()).join(&name);
    match std::fs::remove_file(path) {
        Ok(()) => Ok(Json(json!({ "deleted": name }))),
        Err(_) => fail(StatusCode::NOT_FOUND, "backup not found"),
    }
}

#[derive(serde::Deserialize)]
pub struct AutoBody {
    auto: bool,
}

pub async fn config_set(State(state): State<AppState>, Json(body): Json<AutoBody>) -> Reply {
    match write_auto(&state.data.root(), body.auto) {
        Ok(()) => Ok(Json(json!({ "auto": body.auto }))),
        Err(e) => fail(StatusCode::INTERNAL_SERVER_ERROR, &e),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_cannot_escape_the_backups_folder() {
        assert!(valid_name("clover-backup-2026-12-15-10-00-00-manual.cloverbackup"));
        for bad in ["../x.cloverbackup", "a/b.cloverbackup", "x.json", "", ".."] {
            assert!(!valid_name(bad), "{bad}");
        }
    }

    #[test]
    fn checksum_and_versions_are_checked() {
        let payload = json!({ "workspace": [] });
        let text = serde_json::to_string(&payload).unwrap();
        let good = json!({
            "format": "cloverbackup", "formatVersion": 1, "schemaVersion": 65,
            "checksum": sha(text.as_bytes()), "payload": payload,
        });
        let (tables, _) = parse_and_check(&good, 65).unwrap();
        assert_eq!(tables, vec!["workspace"]);
        assert!(parse_and_check(&good, 64).unwrap_err().contains("newer database schema"));
        let mut newer = good.clone();
        newer["formatVersion"] = json!(2);
        assert!(parse_and_check(&newer, 65).unwrap_err().contains("newer format"));
        let mut damaged = good.clone();
        damaged["checksum"] = json!("00");
        assert!(parse_and_check(&damaged, 65).unwrap_err().contains("damaged"));
    }
}

/// MODIFIED by Clover Terminal (feature 1): local-only snapshot asked by the
/// native app on quit (once a day) and before an app update. Loopback only,
/// with the page's own origin and Host headers checked like the local sign-in.
pub async fn local_snapshot(
    State(state): State<AppState>,
    ConnectInfo(peer): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    Json(body): Json<CreateBody>,
) -> Reply {
    if state.local.is_none() || !crate::local::from_this_machine(peer, &headers) {
        return fail(StatusCode::FORBIDDEN, "only the app on this machine may ask for this snapshot");
    }
    let reason = match body.reason.as_deref() {
        Some("before update") => "before update",
        _ => "quit",
    };
    if reason == "quit" {
        let today = (now_ms() / DAY) * DAY;
        if list_files(&state.data.root()).iter().any(|(_, created, _)| *created >= today) {
            return Ok(Json(json!({ "skipped": true })));
        }
    }
    match create_snapshot(&state.pool, &state.data.root(), reason, false).await {
        Ok(meta) => Ok(Json(json!({ "backup": meta }))),
        Err(e) => fail(StatusCode::INTERNAL_SERVER_ERROR, &e),
    }
}
