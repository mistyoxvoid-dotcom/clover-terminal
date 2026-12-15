-- MODIFIED by Clover Terminal (feature 4): small server-side settings, e.g. the opt-in economic calendar feed.
CREATE TABLE IF NOT EXISTS app_setting (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL,
    updated_at BIGINT NOT NULL
);
