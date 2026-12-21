#if defined _callvote_log_storage_included
	#endinput
#endif
#define _callvote_log_storage_included

/*****************************************************************
			G L O B A L   V A R S
*****************************************************************/

ConVar
	g_cvarRegLogSQL,
	g_cvarSQLConfig;

char
	g_sTable[] = "callvote_log";

bool
	g_bSQLConnected,
	g_bSQLTableExists,
	g_bSQLConnecting;

Database
	g_db;

int g_iSQLGeneration;
bool g_bSQLConfigured;

SourceDB g_SQLDriver;

static DataPack PackCommand(int client, int days = 0)
{
	DataPack pack = new DataPack();
	pack.WriteCell(g_iSQLGeneration);
	pack.WriteCell(client == SERVER_INDEX ? SERVER_INDEX : GetClientUserId(client));
	pack.WriteCell(days);
	return pack;
}

enum struct SQLCommandContext
{
	int client;
	int days;

	bool Resolve(Database db, DataPack pack)
	{
		pack.Reset();
		int generation = pack.ReadCell();
		int userId = pack.ReadCell();
		this.days = pack.ReadCell();
		delete pack;
		if (!IsCurrentSQLCallback(db, generation))
			return false;

		this.client = userId == SERVER_INDEX ? SERVER_INDEX : GetClientOfUserId(userId);
		return userId == SERVER_INDEX || this.client > 0;
	}
}

bool IsCurrentSQLCallback(Database db, int generation)
{
	return generation == g_iSQLGeneration && g_db != null && db != null && db.IsSameConnection(g_db);
}

void CloseSQLConnection()
{
	g_iSQLGeneration++;
	g_bSQLConnecting = false;
	g_bSQLConnected = false;
	g_bSQLTableExists = false;
	delete g_db;
}

void SQLSettingChanged(ConVar setting, const char[] previous, const char[] current)
{
	if (!g_bSQLConfigured)
		return;
	if (setting == g_cvarSQLConfig || !g_cvarRegLogSQL.IntValue)
		CloseSQLConnection();
	EnsureSQLConnection();
}

void EnsureSQLConnection()
{
	if (!g_cvarRegLogSQL.IntValue || g_db != null)
		return;
	char configName[64];
	g_cvarSQLConfig.GetString(configName, sizeof(configName));
	ConnectDB(configName);
}

void EnsureSQLiteSchema()
{
	if (g_SQLDriver != SourceDB_SQLite || g_db == null)
		return;

	char sQueryTable[1024];
	int iLen = 0;

	iLen += Format(sQueryTable[iLen], sizeof(sQueryTable) - iLen, "CREATE TABLE IF NOT EXISTS %s ( ", g_sTable);
	iLen += Format(sQueryTable[iLen], sizeof(sQueryTable) - iLen, "id INTEGER PRIMARY KEY AUTOINCREMENT, ");
	iLen += Format(sQueryTable[iLen], sizeof(sQueryTable) - iLen, "caller_account_id INTEGER NOT NULL DEFAULT 0, ");
	iLen += Format(sQueryTable[iLen], sizeof(sQueryTable) - iLen, "created INTEGER NOT NULL DEFAULT 0, ");
	iLen += Format(sQueryTable[iLen], sizeof(sQueryTable) - iLen, "type INTEGER NOT NULL DEFAULT 0, ");
	iLen += Format(sQueryTable[iLen], sizeof(sQueryTable) - iLen, "target_account_id INTEGER NOT NULL DEFAULT 0 ");
	iLen += Format(sQueryTable[iLen], sizeof(sQueryTable) - iLen, ");");

	Transaction schema = new Transaction();
	schema.AddQuery(sQueryTable);
	char indexQuery[256];
	FormatEx(indexQuery, sizeof(indexQuery), "CREATE INDEX IF NOT EXISTS idx_callvote_log_caller_created ON %s (caller_account_id, created)", g_sTable);
	schema.AddQuery(indexQuery);
	FormatEx(indexQuery, sizeof(indexQuery), "CREATE INDEX IF NOT EXISTS idx_callvote_log_target_account_created ON %s (target_account_id, created)", g_sTable);
	schema.AddQuery(indexQuery);
	g_db.Execute(schema, SQLiteSchemaReady, SQLiteSchemaFailed, g_iSQLGeneration);
}

void SQLiteSchemaReady(Database db, any generation, int count, DBResultSet[] results, any[] queryData)
{
	if (IsCurrentSQLCallback(db, generation))
		CheckTableExists();
}

void SQLiteSchemaFailed(Database db, any generation, int count, const char[] error, int failed, any[] queryData)
{
	if (!IsCurrentSQLCallback(db, generation))
		return;
	g_Log.Error(CVLogMask_SQL, "SQL", "[CallVote Log] event=schema_failed query=%d error=%s", failed, error);
}

/*****************************************************************
			P L U G I N   F U N C T I O N S
*****************************************************************/

/** Record only an engine-confirmed session, using the public core snapshot. */
void RecordSQLVote(int sessionId)
{
	if (!g_cvarRegLogSQL.IntValue)
		return;

	CallVoteCoreInfo vote;
	if (!CallVoteCore_GetVote(sessionId, vote))
		return;
	if (!(g_cvarRegLogSQL.IntValue & view_as<int>(GetVoteFlag(vote.type))))
		return;
	if (!g_bSQLConnected || !g_bSQLTableExists)
	{
		g_Log.Error(CVL_MASK_STORAGE, "Storage", "[CallVote Log] event=vote_not_recorded session=%d reason=database_not_ready", sessionId);
		return;
	}
	if (vote.callerAccountId == 0)
	{
		g_Log.Error(CVL_MASK_STORAGE, "Storage", "[CallVote Log] event=identity_unavailable session=%d", sessionId);
		return;
	}

	char query[700];
	if (g_SQLDriver == SourceDB_SQLite)
	{
		g_db.Format(query, sizeof(query),
			"INSERT INTO %s (caller_account_id, created, type, target_account_id) VALUES (%d, %d, %d, %d)",
			g_sTable, vote.callerAccountId, GetTime(), view_as<int>(vote.type), vote.targetAccountId);
	}
	else
	{
		char callerSteamID64[STEAMID64_EXACT_LENGTH + 1];
		char targetSteamID64[STEAMID64_EXACT_LENGTH + 1] = "0";
		if (!SteamIDTools_AccountIDToSteamID64(vote.callerAccountId, callerSteamID64, sizeof(callerSteamID64))
			|| (vote.targetAccountId != 0 && !SteamIDTools_AccountIDToSteamID64(vote.targetAccountId, targetSteamID64, sizeof(targetSteamID64))))
		{
			g_Log.Error(CVL_MASK_STORAGE, "Storage", "[CallVote Log] event=identity_conversion_failed session=%d", sessionId);
			return;
		}
		g_db.Format(query, sizeof(query),
			"INSERT INTO %s (caller_account_id, caller_steamid64, created, type, target_account_id, target_steamid64) VALUES (%d, '%s', %d, %d, %d, '%s')",
			g_sTable, vote.callerAccountId, callerSteamID64, GetTime(), view_as<int>(vote.type), vote.targetAccountId, targetSteamID64);
	}
	g_db.Query(SQLVoteLogCallback, query, g_iSQLGeneration);
}

/**
 * Callback for SQL vote logging queries
 * Handles success/error reporting for vote logging operations
 */
public void SQLVoteLogCallback(Database db, DBResultSet results, const char[] error, any generation)
{
	if (!IsCurrentSQLCallback(db, generation))
		return;
	if (results == null)
		g_Log.Error(CVLogMask_SQL, "SQL", "[CallVote Log] event=insert_failed error=%s", error);
	else
	{
		g_Log.Normal("SQL", "event=vote_recorded");
		g_Log.Debug(CVLogMask_SQL, "SQL", "event=vote_recorded");
	}
}

/**
 * Command to clean up old database records
 * Usage: sm_cvl_cleanup [days] - Clean records older than X days (default: 30)
 */
Action Command_CleanupDB(int iClient, int iArgs)
{
	if (!g_cvarRegLogSQL.IntValue)
	{
		CReplyToCommand(iClient, "%t %t", "Tag", "SQLDisabled");
		return Plugin_Handled;
	}

	if (!g_bSQLConnected || !g_bSQLTableExists)
	{
		CReplyToCommand(iClient, "%t %t", "Tag", "DBNoConnect");
		return Plugin_Handled;
	}

	int days = 30;
	if (iArgs >= 1)
	{
		char sArg[16];
		GetCmdArg(1, sArg, sizeof(sArg));
		days = StringToInt(sArg);

		if (days <= 0 || days > 365)
		{
			CReplyToCommand(iClient, "%t %t", "Tag", "InvalidDaysValue");
			return Plugin_Handled;
		}
	}

	char sQuery[256];
	int cutoffTime = GetTime() - (days * 86400); // Convert days to seconds

	g_db.Format(sQuery, sizeof(sQuery), "DELETE FROM %s WHERE created < %d", g_sTable, cutoffTime);
	DataPack pack = PackCommand(iClient, days);

	g_Log.Debug(CVLogMask_SQL, "SQL", "[Command_CleanupDB] Executing cleanup DELETE query: %s", sQuery);
	g_db.Query(CleanupDB_Callback, sQuery, pack);
	CReplyToCommand(iClient, "%t %t", "Tag", "CleaningUpRecords", days);

	return Plugin_Handled;
}

/**
 * Command to completely truncate (empty) the database table
 * Usage: sm_cvl_truncate - Requires confirmation
 */
Action Command_TruncateDB(int iClient, int iArgs)
{
	if (!g_cvarRegLogSQL.IntValue)
	{
		CReplyToCommand(iClient, "%t %t", "Tag", "SQLDisabled");
		return Plugin_Handled;
	}

	if (!g_bSQLConnected || !g_bSQLTableExists)
	{
		CReplyToCommand(iClient, "%t %t", "Tag", "DBNoConnect");
		return Plugin_Handled;
	}

	if (iArgs < 1)
	{
		CReplyToCommand(iClient, "%t %t", "Tag", "UsageTruncateConfirm");
		CReplyToCommand(iClient, "%t %t", "Tag", "WarningDeleteAllRecords");
		return Plugin_Handled;
	}

	char sConfirm[16];
	GetCmdArg(1, sConfirm, sizeof(sConfirm));

	if (!StrEqual(sConfirm, "CONFIRM", false))
	{
		CReplyToCommand(iClient, "%t %t", "Tag", "MustTypeConfirm");
		return Plugin_Handled;
	}

	char sQuery[128];
	switch (g_SQLDriver)
	{
		case SourceDB_MySQL, SourceDB_PostgreSQL:
		{
			g_db.Format(sQuery, sizeof(sQuery), "TRUNCATE TABLE %s", g_sTable);
		}
		case SourceDB_SQLite:
		{
			g_db.Format(sQuery, sizeof(sQuery), "DELETE FROM %s", g_sTable);
		}
		default:
		{
			CReplyToCommand(iClient, "%t %t", "Tag", "DBUnknownDriver");
			return Plugin_Handled;
		}
	}

	DataPack pack = PackCommand(iClient);

	g_Log.Debug(CVLogMask_SQL, "SQL", "[Command_TruncateDB] Executing table truncate query: %s", sQuery);
	g_db.Query(TruncateDB_Callback, sQuery, pack);
	CReplyToCommand(iClient, "%t %t", "Tag", "TruncatingTable");

	return Plugin_Handled;
}

/**
 * Command to show database statistics
 * Usage: sm_cvl_stats - Show total records and breakdown by vote type
 */
Action Command_DBStats(int iClient, int iArgs)
{
	if (!g_cvarRegLogSQL.IntValue)
	{
		CReplyToCommand(iClient, "%t %t", "Tag", "SQLDisabled");
		return Plugin_Handled;
	}

	if (!g_bSQLConnected || !g_bSQLTableExists)
	{
		CReplyToCommand(iClient, "%t %t", "Tag", "DBNoConnect");
		return Plugin_Handled;
	}

	char sQuery[512];
	int iLen = 0;
	iLen += Format(sQuery[iLen], sizeof(sQuery) - iLen, "SELECT COUNT(*) as total, ");
	iLen += Format(sQuery[iLen], sizeof(sQuery) - iLen, "SUM(CASE WHEN type = %d THEN 1 ELSE 0 END) as difficulty, ", view_as<int>(ChangeDifficulty));
	iLen += Format(sQuery[iLen], sizeof(sQuery) - iLen, "SUM(CASE WHEN type = %d THEN 1 ELSE 0 END) as restart, ", view_as<int>(RestartGame));
	iLen += Format(sQuery[iLen], sizeof(sQuery) - iLen, "SUM(CASE WHEN type = %d THEN 1 ELSE 0 END) as kick, ", view_as<int>(Kick));
	iLen += Format(sQuery[iLen], sizeof(sQuery) - iLen, "SUM(CASE WHEN type = %d THEN 1 ELSE 0 END) as mission, ", view_as<int>(ChangeMission));
	iLen += Format(sQuery[iLen], sizeof(sQuery) - iLen, "SUM(CASE WHEN type = %d THEN 1 ELSE 0 END) as lobby, ", view_as<int>(ReturnToLobby));
	iLen += Format(sQuery[iLen], sizeof(sQuery) - iLen, "SUM(CASE WHEN type = %d THEN 1 ELSE 0 END) as chapter, ", view_as<int>(ChangeChapter));
	iLen += Format(sQuery[iLen], sizeof(sQuery) - iLen, "SUM(CASE WHEN type = %d THEN 1 ELSE 0 END) as alltalk ", view_as<int>(ChangeAllTalk));
	iLen += Format(sQuery[iLen], sizeof(sQuery) - iLen, "FROM %s", g_sTable);

	DataPack pack = PackCommand(iClient);

	g_Log.Debug(CVLogMask_SQL, "SQL", "[Command_DBStats] Executing statistics SELECT query: %s", sQuery);
	g_db.Query(DBStats_Callback, sQuery, pack);

	return Plugin_Handled;
}

/**
 * Callback for database cleanup operation
 */
public void CleanupDB_Callback(Database db, DBResultSet results, const char[] error, DataPack pack)
{
	SQLCommandContext context;
	if (!context.Resolve(db, pack))
		return;
	int client = context.client;

	if (results == null)
	{
		if (client == SERVER_INDEX)
		{
			char sMessage[256];
			FormatEx(sMessage, sizeof(sMessage), "%T", "DatabaseCleanupFailed", LANG_SERVER, error);
			g_Log.Error(CVL_MASK_STORAGE, "Storage", "[CleanupDB_Callback] %s", sMessage);
		}
		else
		{
			CReplyToCommand(client, "%t %t", "Tag", "DatabaseCleanupFailed", error);
			g_Log.Debug(CVL_MASK_STORAGE, "Storage", "[CleanupDB_Callback] Error: %s", error);
		}
		return;
	}

	int affectedRows = results.AffectedRows;
	if (client == SERVER_INDEX)
	{
		char sMessage[256];
		FormatEx(sMessage, sizeof(sMessage), "%T", "DatabaseCleanupCompleted", LANG_SERVER, affectedRows, context.days);
		PrintToServer("[CallVote] %s", sMessage);
	}
	else
		CReplyToCommand(client, "%t %t", "Tag", "DatabaseCleanupCompleted", affectedRows, context.days);
	g_Log.Debug(CVL_MASK_STORAGE, "Storage", "[CleanupDB_Callback] Cleanup completed: %d rows affected", affectedRows);
}

/**
 * Callback for database truncate operation
 */
public void TruncateDB_Callback(Database db, DBResultSet results, const char[] error, DataPack pack)
{
	SQLCommandContext context;
	if (!context.Resolve(db, pack))
		return;
	int client = context.client;

	if (results == null)
	{
		if (client == SERVER_INDEX)
		{
			char sMessage[256];
			FormatEx(sMessage, sizeof(sMessage), "%T", "DatabaseTruncateFailed", LANG_SERVER, error);
			g_Log.Error(CVL_MASK_STORAGE, "Storage", "[TruncateDB_Callback] %s", sMessage);
		}
		else
		{
			CReplyToCommand(client, "%t %t", "Tag", "DatabaseTruncateFailed", error);
			g_Log.Debug(CVL_MASK_STORAGE, "Storage", "[TruncateDB_Callback] Error: %s", error);
		}
		return;
	}

	if (client == SERVER_INDEX)
	{
		char sMessage[256];
		FormatEx(sMessage, sizeof(sMessage), "%T", "DatabaseTruncateCompleted", LANG_SERVER);
		PrintToServer("[CallVote] %s", sMessage);
	}
	else
		CReplyToCommand(client, "%t %t", "Tag", "DatabaseTruncateCompleted");
	g_Log.Debug(CVL_MASK_STORAGE, "Storage", "[TruncateDB_Callback] Table truncated successfully");
}

/**
 * Callback for database statistics query
 */
public void DBStats_Callback(Database db, DBResultSet results, const char[] error, DataPack pack)
{
	SQLCommandContext context;
	if (!context.Resolve(db, pack))
		return;
	int client = context.client;

	if (results == null)
	{
		if (client == SERVER_INDEX)
		{
			char sMessage[256];
			FormatEx(sMessage, sizeof(sMessage), "%T", "DatabaseStatsFailed", LANG_SERVER, error);
			g_Log.Error(CVL_MASK_STORAGE, "Storage", "[DBStats_Callback] %s", sMessage);
		}
		else
		{
			CReplyToCommand(client, "%t %t", "Tag", "DatabaseStatsFailed", error);
			g_Log.Debug(CVL_MASK_STORAGE, "Storage", "[DBStats_Callback] Error: %s", error);
		}
		return;
	}

	if (!results.FetchRow())
	{
		if (client == SERVER_INDEX)
		{
			char sMessage[256];
			FormatEx(sMessage, sizeof(sMessage), "%T", "DatabaseNoData", LANG_SERVER);
			PrintToServer("[CallVote] %s", sMessage);
		}
		else
			CReplyToCommand(client, "%t %t", "Tag", "DatabaseNoData");
		return;
	}

	int total = results.FetchInt(0);
	int difficulty = results.FetchInt(1);
	int restart = results.FetchInt(2);
	int kick = results.FetchInt(3);
	int mission = results.FetchInt(4);
	int lobby = results.FetchInt(5);
	int chapter = results.FetchInt(6);
	int alltalk = results.FetchInt(7);

	if (client == SERVER_INDEX)
	{
		char sMessage[256];
		FormatEx(sMessage, sizeof(sMessage), "%T", "DatabaseStatsHeader", LANG_SERVER);
		PrintToServer("[CallVote] %s", sMessage);
		FormatEx(sMessage, sizeof(sMessage), "%T", "DatabaseStatsTotal", LANG_SERVER, total);
		PrintToServer("[CallVote] %s", sMessage);
		FormatEx(sMessage, sizeof(sMessage), "%T", "DatabaseStatsChangeDifficulty", LANG_SERVER, difficulty);
		PrintToServer("[CallVote] %s", sMessage);
		FormatEx(sMessage, sizeof(sMessage), "%T", "DatabaseStatsRestartGame", LANG_SERVER, restart);
		PrintToServer("[CallVote] %s", sMessage);
		FormatEx(sMessage, sizeof(sMessage), "%T", "DatabaseStatsKick", LANG_SERVER, kick);
		PrintToServer("[CallVote] %s", sMessage);
		FormatEx(sMessage, sizeof(sMessage), "%T", "DatabaseStatsChangeMission", LANG_SERVER, mission);
		PrintToServer("[CallVote] %s", sMessage);
		FormatEx(sMessage, sizeof(sMessage), "%T", "DatabaseStatsReturnToLobby", LANG_SERVER, lobby);
		PrintToServer("[CallVote] %s", sMessage);
		FormatEx(sMessage, sizeof(sMessage), "%T", "DatabaseStatsChangeChapter", LANG_SERVER, chapter);
		PrintToServer("[CallVote] %s", sMessage);
		FormatEx(sMessage, sizeof(sMessage), "%T", "DatabaseStatsChangeAllTalk", LANG_SERVER, alltalk);
		PrintToServer("[CallVote] %s", sMessage);
	}
	else
	{
		CReplyToCommand(client, "%t %t", "Tag", "DatabaseStatsHeader");
		CReplyToCommand(client, "%t %t", "Tag", "DatabaseStatsTotal", total);
		CReplyToCommand(client, "%t %t", "Tag", "DatabaseStatsChangeDifficulty", difficulty);
		CReplyToCommand(client, "%t %t", "Tag", "DatabaseStatsRestartGame", restart);
		CReplyToCommand(client, "%t %t", "Tag", "DatabaseStatsKick", kick);
		CReplyToCommand(client, "%t %t", "Tag", "DatabaseStatsChangeMission", mission);
		CReplyToCommand(client, "%t %t", "Tag", "DatabaseStatsReturnToLobby", lobby);
		CReplyToCommand(client, "%t %t", "Tag", "DatabaseStatsChangeChapter", chapter);
		CReplyToCommand(client, "%t %t", "Tag", "DatabaseStatsChangeAllTalk", alltalk);
	}
}

/**
 * Initiates an asynchronous database connection.
 *
 * Validates the configuration exists, initializes connection status variables,
 * and attempts to establish a database connection using the specified configuration.
 *
 * @param sConfigName   Name of the database configuration in databases.cfg.
 * @noreturn           Function returns early if configuration is not found.
 */
void ConnectDB(char[] sConfigName)
{
	if (g_db != null)
	{
		g_Log.Debug(CVL_MASK_STORAGE, "Storage", "[ConnectDB] Database already connected; skipping reconnect for config: %s", sConfigName);
		return;
	}

	if (g_bSQLConnecting)
	{
		g_Log.Debug(CVL_MASK_STORAGE, "Storage", "[ConnectDB] Database connection already in progress; skipping duplicate connect for config: %s", sConfigName);
		return;
	}

	g_bSQLConnected = false;
	g_bSQLTableExists = false;

	if (!SQL_CheckConfig(sConfigName))
	{
		g_Log.Error(CVL_MASK_STORAGE, "Storage", "[CallVote Log] event=config_missing name=%s", sConfigName);
		return;
	}

	g_bSQLConnecting = true;
	g_Log.Debug(CVL_MASK_STORAGE, "Storage", "[ConnectDB] Attempting to connect to database config: %s", sConfigName);
	Database.Connect(ConnectCallback, sConfigName, g_iSQLGeneration);
}

/**
 * Callback function for database connection attempts.
 *
 * Handles the result of database connection attempts, validates the connection,
 * identifies the database driver type, configures the connection character set,
 * and initiates table existence verification.
 *
 * @param database  Database handle if connection succeeded (null if failed).
 * @param error     Error message if connection failed (empty string if successful).
 * @param data      Additional data passed from the connection request (unused).
 * @noreturn       Sets global connection status variables and triggers table check.
 */
void ConnectCallback(Database database, const char[] error, any generation)
{
	if (generation != g_iSQLGeneration || !g_cvarRegLogSQL.IntValue)
	{
		delete database;
		return;
	}
	g_bSQLConnecting = false;
	g_bSQLConnected = false;
	g_bSQLTableExists = false;

	if (database == null)
	{
		g_Log.Error(CVL_MASK_STORAGE, "Storage", "[CallVote Log] event=connect_failed error=%s", error);
		return;
	}

	if (error[0] != '\0')
	{
		g_Log.Error(CVL_MASK_STORAGE, "Storage", "[CallVote Log] event=connect_failed error=%s", error);
		delete database;
		return;
	}

	g_db = database;
	g_bSQLConnected = true;
	g_Log.Debug(CVL_MASK_STORAGE, "Storage", "[ConnectCallback] Successfully connected to database.");

	g_SQLDriver = CallVoteDatabaseDriver(database);
	if (g_SQLDriver == SourceDB_Unknown)
	{
		CloseSQLConnection();
		return;
	}

	if (g_SQLDriver == SourceDB_SQLite)
		EnsureSQLiteSchema();
	else
		CheckTableExists();
}

// Project the actual columns without reading rows. This also checks the
// current PostgreSQL search_path and accepts a newly created empty table.
void CheckTableExists()
{
	char query[256];
	FormatEx(query, sizeof(query), "SELECT caller_account_id, created, type, target_account_id%s FROM %s LIMIT 0",
		g_SQLDriver == SourceDB_SQLite ? "" : ", caller_steamid64, target_steamid64", g_sTable);
	g_db.Query(CheckTableCallback, query, g_iSQLGeneration);
}

void CheckTableCallback(Database database, DBResultSet results, const char[] error, any generation)
{
	if (!IsCurrentSQLCallback(database, generation))
		return;

	g_bSQLTableExists = results != null;
	if (!g_bSQLTableExists)
		g_Log.Error(CVLogMask_SQL, "SQL", "[CallVote Log] event=table_check_failed name=%s error=%s", g_sTable, error);
	else
	{
		g_Log.Normal("Storage", "event=ready driver=%d", g_SQLDriver);
		g_Log.Debug(CVL_MASK_STORAGE, "Storage", "event=ready driver=%d", g_SQLDriver);
	}
}
