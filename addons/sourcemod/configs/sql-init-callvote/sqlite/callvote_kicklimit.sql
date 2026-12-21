CREATE TABLE IF NOT EXISTS callvote_kicklimit (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    caller_account_id INTEGER NOT NULL DEFAULT 0,
    created INTEGER NOT NULL DEFAULT 0,
    target_account_id INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX IF NOT EXISTS idx_callvote_kicklimit_caller_created ON callvote_kicklimit (caller_account_id, created);
