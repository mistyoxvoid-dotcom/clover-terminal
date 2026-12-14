-- Alerts on a coin's recorded funding rate or summed open interest, weighed
-- by the server against the rows it records (`metric_watch`): condition is
-- one of the price conditions, `price` is the level in the metric's own unit
-- (percent per eight hours for funding, coins for open interest), `coin` the
-- recorded coin behind the market. The log keeps the metric, so its line can
-- still be named after the alert is gone.
ALTER TABLE alert ADD COLUMN metric TEXT CHECK (metric IS NULL OR metric IN ('funding', 'open_interest'));
ALTER TABLE alert ADD COLUMN coin TEXT;
ALTER TABLE alert_log ADD COLUMN metric TEXT;
