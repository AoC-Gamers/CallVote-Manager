CREATE TABLE IF NOT EXISTS callvote_bans (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    account_id INTEGER NOT NULL,
    ban_type INTEGER NOT NULL,
    created_timestamp INTEGER NOT NULL,
    duration_minutes INTEGER NOT NULL DEFAULT 0,
    expires_timestamp INTEGER NOT NULL DEFAULT 0,
    admin_account_id INTEGER DEFAULT NULL,
    reason TEXT DEFAULT NULL,
    is_active INTEGER NOT NULL DEFAULT 1
);

CREATE INDEX IF NOT EXISTS idx_sqlite_account_active ON callvote_bans (account_id, is_active, expires_timestamp);
CREATE INDEX IF NOT EXISTS idx_sqlite_expires ON callvote_bans (expires_timestamp, is_active);
CREATE INDEX IF NOT EXISTS idx_sqlite_admin ON callvote_bans (admin_account_id);
