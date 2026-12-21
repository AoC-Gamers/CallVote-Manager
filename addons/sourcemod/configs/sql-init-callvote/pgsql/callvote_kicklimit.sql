CREATE TABLE IF NOT EXISTS callvote_kicklimit (
    id BIGSERIAL PRIMARY KEY,
    caller_account_id INTEGER NOT NULL,
    caller_steamid64 BIGINT NOT NULL DEFAULT 0,
    created INTEGER NOT NULL DEFAULT 0,
    target_account_id INTEGER NOT NULL DEFAULT 0,
    target_steamid64 BIGINT NOT NULL DEFAULT 0
);

CREATE INDEX IF NOT EXISTS idx_callvote_kicklimit_created ON callvote_kicklimit (created);
CREATE INDEX IF NOT EXISTS idx_callvote_kicklimit_caller_account_created ON callvote_kicklimit (caller_account_id, created);
CREATE INDEX IF NOT EXISTS idx_callvote_kicklimit_caller_steamid64_created ON callvote_kicklimit (caller_steamid64, created);
CREATE INDEX IF NOT EXISTS idx_callvote_kicklimit_target_account_created ON callvote_kicklimit (target_account_id, created);
CREATE INDEX IF NOT EXISTS idx_callvote_kicklimit_target_steamid64_created ON callvote_kicklimit (target_steamid64, created);
