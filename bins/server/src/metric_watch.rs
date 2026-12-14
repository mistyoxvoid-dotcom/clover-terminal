//! Weighing funding and open interest alerts against the rows the server
//! keeps. MODIFIED by Clover Terminal.
//!
//! The price watcher follows trades; this one follows the recorded metric
//! rows: the newest funding rate for the coin (percent per eight hours), and
//! open interest summed from each venue's newest row inside the carry window.
//! A value that meets the condition fires through the same trigger the price
//! watcher takes, so the log, the repeat handling, and the notices are shared.
//! Fire testing happens only once per scan against the prior value this task
//! has seen: the first sight of a series only sets the reference for cross
//! conditions, and an alert set already past its level fires on the first
//! scan, as a price alert set past its level does in the page.

use std::collections::HashMap;
use std::sync::Arc;
use std::time::Duration;

use tokio::time::sleep;
use tradoor_store::now_ms;

use crate::alert_watch::{fires, rearms};
use crate::alerts;
use crate::notify::Notifier;
use crate::telegram;

/// How often the recorded rows are scanned.
const SCAN: Duration = Duration::from_secs(20);
/// How old the newest funding row may be and still be weighed.
const FUNDING_FRESH_MS: i64 = 10 * 60_000;
/// Previous value per (alert, coin): the crossing reference.
type Heard = HashMap<(i64, String), f64>;

pub fn start(pool: deadpool_postgres::Pool, notify: Option<Arc<Notifier>>) {
    tokio::spawn(async move {
        let mut heard: Heard = HashMap::new();
        loop {
            if let Err(e) = scan(&pool, notify.as_ref(), &mut heard).await {
                tracing::warn!(error = %e, "weighing metric alerts");
            }
            sleep(SCAN).await;
        }
    });
    // MODIFIED by Clover Terminal: funding and open interest alerts are weighed here.
    tracing::info!("watching funding and open interest alerts");
}

struct Due {
    id: i64,
    owner: String,
    market: String,
    metric: String,
    coin: String,
    condition: String,
    level: f64,
    repeat: bool,
    armed: bool,
    start: Option<f64>,
}

async fn scan(pool: &deadpool_postgres::Pool, notify: Option<&Arc<Notifier>>, heard: &mut Heard) -> anyhow::Result<()> {
    let client = pool.get().await?;
    let now = now_ms();
    let rows = client
        .query(
            "SELECT a.id, a.owner, a.market, a.condition, a.price, a.repeat, a.armed, a.start_price, a.metric, a.coin FROM alert a
             WHERE a.active AND a.metric IS NOT NULL AND a.coin IS NOT NULL
               AND (EXISTS (SELECT 1 FROM account c WHERE c.owner = a.owner)
                    OR EXISTS (SELECT 1 FROM telegram_chat t WHERE t.owner = a.owner)
                    OR EXISTS (SELECT 1 FROM discord_user d WHERE d.owner = a.owner))
             ORDER BY a.id",
            &[],
        )
        .await?;
    let mut due: Vec<Due> = Vec::new();
    let mut coins: Vec<String> = Vec::new();
    let mut metrics: Vec<String> = Vec::new();
    for r in &rows {
        let coin: String = r.get(9);
        let metric: String = r.get(8);
        if !coins.contains(&coin) {
            coins.push(coin.clone());
        }
        if !metrics.contains(&metric) {
            metrics.push(metric.clone());
        }
        due.push(Due {
            id: r.get(0),
            owner: r.get(1),
            market: r.get(2),
            condition: r.get(3),
            level: r.get(4),
            repeat: r.get(5),
            armed: r.get(6),
            start: r.get(7),
            metric,
            coin,
        });
    }
    if due.is_empty() {
        return Ok(());
    }
    // One query per metric kind, over the distinct coins its alerts name.
    let oi_coins: Vec<&String> = coins.iter().filter(|_| metrics.contains(&"open_interest".to_string())).collect();
    let mut values: HashMap<(String, String), f64> = HashMap::new();
    if metrics.iter().any(|m| m == "funding") {
        let fc: Vec<&str> = coins.iter().map(String::as_str).collect();
        let rows = client
            .query(
                "SELECT DISTINCT ON (coin) coin, rate, time FROM funding WHERE coin = ANY($1) ORDER BY coin, time DESC",
                &[&fc],
            )
            .await?;
        for r in &rows {
            let coin: String = r.get(0);
            let at: i64 = r.get(2);
            if now - at <= FUNDING_FRESH_MS {
                values.insert(("funding".into(), coin), r.get(1));
            }
        }
    }
    if metrics.iter().any(|m| m == "open_interest") {
        let oc: Vec<&str> = oi_coins.iter().map(|s| s.as_str()).collect();
        let rows = client
            .query(
                "SELECT coin, sum(oi) FROM (SELECT DISTINCT ON (coin, venue) coin, oi FROM open_interest WHERE coin = ANY($1) AND time >= $2 ORDER BY coin, venue, time DESC) latest GROUP BY coin",
                &[&oc, &(now - crate::open_interest::STALE_MS)],
            )
            .await?;
        for r in &rows {
            values.insert(("open_interest".into(), r.get(0)), r.get(1));
        }
    }
    // Forget coins no alert names any more, so a fresh series starts clean.
    heard.retain(|(_, coin), _| coins.contains(coin));
    for d in &due {
        let Some(&value) = values.get(&(d.metric.clone(), d.coin.clone())) else { continue };
        let key = (d.id, d.coin.clone());
        let prev = heard.get(&key).copied();
        heard.insert(key.clone(), value);
        // Back from the level: a repeating alert is armed again.
        if d.repeat && !d.armed && rearms(&d.condition, d.level, value) {
            if let Err(e) = client.execute("UPDATE alert SET armed = TRUE WHERE id = $1 AND owner = $2 AND active AND repeat AND NOT armed AND metric IS NOT NULL", &[&d.id, &d.owner]).await {
                tracing::warn!(alert = d.id, error = %e, "arming a metric alert again");
            }
        }
        let armed_now = d.armed || (d.repeat && prev.is_some() && rearms(&d.condition, d.level, value));
        if armed_now && fires(&d.condition, d.level, prev, value) {
            fire(&client, notify, d, value, prev, now).await;
        }
    }
    Ok(())
}

async fn fire(client: &tokio_postgres::Client, notify: Option<&Arc<Notifier>>, d: &Due, value: f64, prev: Option<f64>, now: i64) {
    let from = d.start.or(prev);
    match alerts::record_trigger(client, &d.owner, d.id, value, now, from).await {
        Ok(Some((fired, _))) => {
            tracing::info!(alert = d.id, market = %d.market, metric = %d.metric, coin = %d.coin, condition = %d.condition, level = d.level, value, "metric alert fired");
            telegram::notify_fired(notify, &d.owner, &fired, &d.market, value, now, from, None).await;
        }
        Ok(None) => {}
        Err(e) => tracing::warn!(alert = d.id, error = %e, "recording a metric alert trigger"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_fresh_alert_past_its_level_fires_on_the_first_scan() {
        // `fires` is the shared rule: greater/less fire with no previous value.
        assert!(fires("greater", 0.05, None, 0.08));
        assert!(fires("less", 1_000_000.0, None, 900_000.0));
        assert!(!fires("crossing_up", 0.05, None, 0.08), "a cross needs a value on each side");
        assert!(fires("crossing_up", 0.05, Some(0.01), 0.08));
    }
}
