#if defined _cvb_db_included
	#endinput
#endif
#define _cvb_db_included

#define TABLE_BANS "callvote_bans"

bool CVB_IsRemoteDatabase(SourceDB source)
{
	return source == SourceDB_MySQL || source == SourceDB_PostgreSQL;
}

SourceDB CVB_GetActiveDatabase()
{
	return g_bDBConnecting ? SourceDB_Unknown : g_BansSource;
}

void InitDatabase()
{
	if (g_bDBConnecting || (g_BansDB != null && !g_UsingFallback))
		return;

	char config[64];
	g_cvarSQLConfig.GetString(config, sizeof(config));
	TrimString(config);
	if (!config[0] || !SQL_CheckConfig(config))
	{
		ConnectLocalSQLite();
		return;
	}

	// A previous connection failure may have left the local fallback active.
	// Do not mix its cached restrictions with the configured database.
	if (g_UsingFallback)
	{
		CloseDatabase();
		InvalidateRestrictionSnapshots();
	}
	g_bDBConnecting = true;
	Database.Connect(OnBansConnected, config);
}

void ConnectLocalSQLite()
{
	if (g_BansDB != null)
		return;

	char error[256];
	g_BansDB = SQLite_UseDatabase("callvote_bans", error, sizeof(error));
	if (g_BansDB == null)
	{
		LogError("[CallVote Bans] Local SQLite connection failed: %s", error);
		return;
	}
	g_UsingFallback = true;
	ActivateSQLite();
}

void ActivateSQLite()
{
	if (!EnsureSQLiteSchema())
	{
		CloseDatabase();
		return;
	}
	g_BansSource = SourceDB_SQLite;
	ResolvePendingSQLiteJoins();
}

public void OnBansConnected(Database db, const char[] error, any data)
{
	g_bDBConnecting = false;
	if (db == null)
	{
		LogError("[CallVote Bans] Configured connection failed, using local SQLite: %s", error);
		ConnectLocalSQLite();
		return;
	}

	g_BansDB = db;
	SourceDB source = CallVoteDatabaseDriver(db);
	if (source == SourceDB_SQLite)
	{
		ActivateSQLite();
		return;
	}
	if (!CVB_IsRemoteDatabase(source))
	{
		CloseDatabase();
		return;
	}

	// An incompatible remote schema must not silently switch enforcement to a local file.
	g_bDBConnecting = true;
	db.Query(OnBansSchemaChecked,
		"SELECT id, account_id, steamid64, ban_type, created_timestamp, duration_minutes, expires_timestamp, "
		... "active_until_timestamp, admin_account_id, admin_steamid64, reason, is_active FROM callvote_bans LIMIT 0",
		source);
}

public void OnBansSchemaChecked(Database db, DBResultSet results, const char[] error, any source)
{
	g_bDBConnecting = false;
	if (results == null)
	{
		LogError("[CallVote Bans] Cannot use callvote_bans: %s", error);
		CloseDatabase();
		return;
	}
	g_BansSource = view_as<SourceDB>(source);
	QueueRestrictionRefresh();
}

void CloseDatabase()
{
	g_bDBConnecting = false;
	g_UsingFallback = false;
	g_BansSource = SourceDB_Unknown;
	delete g_BansDB;
}

bool EnsureSQLiteSchema()
{
	if (g_BansDB == null)
		return false;

	char query[MAX_QUERY_LENGTH];
	int len = 0;

	len += Format(query[len], sizeof(query) - len, "CREATE TABLE IF NOT EXISTS %s (", TABLE_BANS);
	len += Format(query[len], sizeof(query) - len, "id INTEGER PRIMARY KEY AUTOINCREMENT, ");
	len += Format(query[len], sizeof(query) - len, "account_id INTEGER NOT NULL, ");
	len += Format(query[len], sizeof(query) - len, "ban_type INTEGER NOT NULL, ");
	len += Format(query[len], sizeof(query) - len, "created_timestamp INTEGER NOT NULL, ");
	len += Format(query[len], sizeof(query) - len, "duration_minutes INTEGER NOT NULL DEFAULT 0, ");
	len += Format(query[len], sizeof(query) - len, "expires_timestamp INTEGER NOT NULL DEFAULT 0, ");
	len += Format(query[len], sizeof(query) - len, "admin_account_id INTEGER DEFAULT NULL, ");
	len += Format(query[len], sizeof(query) - len, "reason TEXT DEFAULT NULL, ");
	len += Format(query[len], sizeof(query) - len, "is_active INTEGER NOT NULL DEFAULT 1");
	len += Format(query[len], sizeof(query) - len, ")");

	if (!SQL_FastQuery(g_BansDB, query))
	{
		char error[256];
		SQL_GetError(g_BansDB, error, sizeof(error));
		LogError("[CallVote Bans] Failed to create SQLite table %s: %s", TABLE_BANS, error);
		return false;
	}

	Format(query, sizeof(query), "CREATE INDEX IF NOT EXISTS idx_sqlite_account_active ON %s(account_id, is_active, expires_timestamp)", TABLE_BANS);
	if (!SQL_FastQuery(g_BansDB, query))
	{
		char error[256];
		SQL_GetError(g_BansDB, error, sizeof(error));
		g_Log.Debug(CVLogMask_SQL, "SQLite", "Failed to create SQLite index idx_sqlite_account_active: %s", error);
	}

	Format(query, sizeof(query), "CREATE INDEX IF NOT EXISTS idx_sqlite_expires ON %s(expires_timestamp, is_active)", TABLE_BANS);
	if (!SQL_FastQuery(g_BansDB, query))
	{
		char error[256];
		SQL_GetError(g_BansDB, error, sizeof(error));
		g_Log.Debug(CVLogMask_SQL, "SQLite", "Failed to create SQLite index idx_sqlite_expires: %s", error);
	}

	Format(query, sizeof(query), "CREATE INDEX IF NOT EXISTS idx_sqlite_admin ON %s(admin_account_id)", TABLE_BANS);
	if (!SQL_FastQuery(g_BansDB, query))
	{
		char error[256];
		SQL_GetError(g_BansDB, error, sizeof(error));
		g_Log.Debug(CVLogMask_SQL, "SQLite", "Failed to create SQLite index idx_sqlite_admin: %s", error);
	}
	return true;
}
