CREATE TABLE IF NOT EXISTS callvote_log (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    caller_account_id INTEGER NOT NULL DEFAULT 0,
    created INTEGER NOT NULL DEFAULT 0,
    type INTEGER NOT NULL DEFAULT 0,
    target_account_id INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX IF NOT EXISTS idx_callvote_log_caller_created ON callvote_log (caller_account_id, created);
CREATE INDEX IF NOT EXISTS idx_callvote_log_target_account_created ON callvote_log (target_account_id, created);
