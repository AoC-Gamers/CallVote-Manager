CREATE TABLE IF NOT EXISTS callvote_log (
    id BIGSERIAL PRIMARY KEY,
    caller_account_id INTEGER NOT NULL,
    caller_steamid64 BIGINT NOT NULL DEFAULT 0,
    created INTEGER NOT NULL DEFAULT 0,
    type INTEGER NOT NULL DEFAULT 0,
    target_account_id INTEGER NOT NULL DEFAULT 0,
    target_steamid64 BIGINT NOT NULL DEFAULT 0
);

CREATE INDEX IF NOT EXISTS idx_callvote_log_created ON callvote_log (created);
CREATE INDEX IF NOT EXISTS idx_callvote_log_type_created ON callvote_log (type, created);
CREATE INDEX IF NOT EXISTS idx_callvote_log_caller_account_created ON callvote_log (caller_account_id, created);
CREATE INDEX IF NOT EXISTS idx_callvote_log_caller_steamid64_created ON callvote_log (caller_steamid64, created);
CREATE INDEX IF NOT EXISTS idx_callvote_log_target_account_created ON callvote_log (target_account_id, created);
CREATE INDEX IF NOT EXISTS idx_callvote_log_target_steamid64_created ON callvote_log (target_steamid64, created);
