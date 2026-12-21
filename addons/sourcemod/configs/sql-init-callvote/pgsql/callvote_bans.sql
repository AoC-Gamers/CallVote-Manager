CREATE TABLE IF NOT EXISTS callvote_bans (
    id BIGSERIAL PRIMARY KEY,
    account_id INTEGER NOT NULL,
    steamid64 BIGINT NOT NULL DEFAULT 0,
    ban_type INTEGER NOT NULL,
    created_timestamp INTEGER NOT NULL,
    duration_minutes INTEGER NOT NULL DEFAULT 0,
    expires_timestamp INTEGER NOT NULL DEFAULT 0,
    active_until_timestamp INTEGER NOT NULL DEFAULT 2147483647,
    admin_account_id INTEGER NOT NULL DEFAULT 0,
    admin_steamid64 BIGINT DEFAULT NULL,
    reason TEXT DEFAULT NULL,
    is_active SMALLINT NOT NULL DEFAULT 1
);

CREATE INDEX IF NOT EXISTS idx_callvote_bans_account_active_until_created ON callvote_bans (account_id, is_active, active_until_timestamp, created_timestamp);
CREATE INDEX IF NOT EXISTS idx_callvote_bans_account_created ON callvote_bans (account_id, created_timestamp);
CREATE INDEX IF NOT EXISTS idx_callvote_bans_steamid64_active_until ON callvote_bans (steamid64, is_active, active_until_timestamp);
CREATE INDEX IF NOT EXISTS idx_callvote_bans_admin_created ON callvote_bans (admin_account_id, created_timestamp);
CREATE INDEX IF NOT EXISTS idx_callvote_bans_admin_steamid64_created ON callvote_bans (admin_steamid64, created_timestamp);
CREATE INDEX IF NOT EXISTS idx_callvote_bans_active_until ON callvote_bans (active_until_timestamp, is_active);
CREATE INDEX IF NOT EXISTS idx_callvote_bans_created ON callvote_bans (created_timestamp);
