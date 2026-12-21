#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <colors>
#include <dbi>
#include <steamidtools/clients>

#undef REQUIRE_PLUGIN
#include <callvote_core>
#define REQUIRE_PLUGIN

#define PLUGIN_VERSION "1.7.0"
#define CVKL_SQL_QUERY_LENGTH 600
#define CVKL_WINDOW_SECONDS 86400
#define CVKL_CACHE_MAX_SECONDS 60
#define CVKL_RETRY_SECONDS 30.0

enum KickCountLoadState
{
	KickCount_Uninitialized = 0,
	KickCount_Pending,
	KickCount_Ready
}

enum struct PlayerInfo
{
	int AccountID;
	KickCountLoadState LoadState;
	int RequestId;
}

enum struct RuntimeState
{
	bool lateLoad;
	bool hasCore;

	void Reset()
	{
		this.lateLoad = false;
		this.hasCore = false;
	}

	void DetectLibraries()
	{
		this.hasCore = LibraryExists(CALLVOTE_CORE_LIBRARY);
	}

	void SetLibraryAvailability(const char[] name, bool available)
	{
		if (StrEqual(name, CALLVOTE_CORE_LIBRARY))
			this.hasCore = available;
	}
}

enum struct PassedKickEvent
{
	int AccountId;
	int Timestamp;
	int Revision;
	bool InsertConfirmed;
	char InsertConfig[64];
	char AbsorbedConfig[64];
}

enum struct KickCountRequestContext
{
	int UserId;
	int AccountId;
	int RequestId;
	int DatabaseGeneration;
	int MapGeneration;
	int QueryRevision;
}

enum struct SQLCallbackContext
{
	int DatabaseGeneration;
	int Revision;
	int CallerAccountId;
}

PlayerInfo g_Players[MAXPLAYERS + 1];

ConVar g_cvarEnable, g_cvarKickLimit, g_cvarSQL, g_cvarSQLConfig;
char g_sTable[] = "callvote_kicklimit";
bool g_bSQLConnected, g_bSQLTableExists, g_bSQLConnecting, g_bReconcilePending, g_bCoreRemovedCleanup;
RuntimeState g_Runtime;
Database g_db;
enum struct SQLKickState
{
	int count;
	int expiresAt;
	int pendingInserts;
}

StringMap g_hSessionKickCounts, g_SQLKickStates;
ArrayList g_hPassedKickEvents;
Handle g_hRetryTimer;
CallVoteLogger g_Log;
SourceDB g_SQLDriver;
char g_sConnectedConfig[64];
int g_iDatabaseGeneration, g_iMapGeneration, g_iNextRequestId, g_iNextKickRevision;

public Plugin myinfo =
{
	name = "Call Vote Kick Limit",
	author = "lechuga",
	description = "Limits the amount of callvote kick",
	version = PLUGIN_VERSION,
	url = "https://github.com/lechuga16/callvote_manager"
};

bool IsLiveIdentity(int client, int accountId)
{
	return IsValidClient(client)
		&& g_Players[client].AccountID == accountId && GetClientAccountID(client) == accountId;
}

bool FormatAccountIDAsSteamID2(int accountId, char[] output, int maxLen)
{
	if (AccountIDToSteamID2(accountId, output, maxLen))
		return true;
	Format(output, maxLen, "AID:%d", accountId);
	return false;
}

bool FormatTargetSteamID64(int accountId, char[] output, int maxLen)
{
	if (accountId == 0)
	{
		strcopy(output, maxLen, "0");
		return true;
	}
	return accountId > 0 && SteamIDTools_AccountIDToSteamID64(accountId, output, maxLen);
}

bool BuildRemoteKickInsertQuery(int callerAccountId, int targetAccountId, int createdAt, char[] query, int maxLen)
{
	char callerSteamId64[STEAMID64_EXACT_LENGTH + 1], targetSteamId64[STEAMID64_EXACT_LENGTH + 1];
	if (callerAccountId <= 0
		|| !SteamIDTools_AccountIDToSteamID64(callerAccountId, callerSteamId64, sizeof(callerSteamId64))
		|| !FormatTargetSteamID64(targetAccountId, targetSteamId64, sizeof(targetSteamId64)))
	{
		return false;
	}
	Format(query, maxLen, "INSERT INTO %s (caller_account_id, caller_steamid64, created, target_account_id, target_steamid64) VALUES (%d, '%s', %d, %d, '%s')", g_sTable, callerAccountId, callerSteamId64, createdAt, targetAccountId, targetSteamId64);
	return true;
}

void ResetClientState(int client)
{
	g_Players[client].AccountID = 0;
	g_Players[client].LoadState = KickCount_Uninitialized;
	g_Players[client].RequestId = 0;
}

int CountLocalKickEvents(int accountId, int now, bool sqlOverlay)
{
	if (g_hPassedKickEvents == null || accountId <= 0)
		return 0;
	int count;
	PassedKickEvent event;
	for (int index = 0; index < g_hPassedKickEvents.Length; index++)
	{
		g_hPassedKickEvents.GetArray(index, event, sizeof(event));
		if (event.AccountId == accountId && event.Timestamp > now - CVKL_WINDOW_SECONDS && event.Timestamp <= now
			&& (!sqlOverlay || !StrEqual(event.AbsorbedConfig, g_sConnectedConfig)))
			count++;
	}
	return count;
}

void PruneExpiredLocalKickEvents(int now)
{
	if (g_hPassedKickEvents == null)
		return;
	PassedKickEvent event;
	for (int index = g_hPassedKickEvents.Length - 1; index >= 0; index--)
	{
		g_hPassedKickEvents.GetArray(index, event, sizeof(event));
		if (event.Timestamp <= now - CVKL_WINDOW_SECONDS || event.Timestamp > now)
			g_hPassedKickEvents.Erase(index);
	}
}

int FindLocalEventRevision(int revision)
{
	PassedKickEvent event;
	for (int index = 0; index < g_hPassedKickEvents.Length; index++)
	{
		g_hPassedKickEvents.GetArray(index, event, sizeof(event));
		if (event.Revision == revision)
			return index;
	}
	return -1;
}

void RecordPassedKickVote(int callerAccountId, int targetAccountId, int now)
{
	if (callerAccountId <= 0)
		return;
	PruneExpiredLocalKickEvents(now);
	PassedKickEvent event;
	event.AccountId = callerAccountId;
	event.Timestamp = now;
	event.Revision = ++g_iNextKickRevision;
	event.InsertConfirmed = false;
	event.InsertConfig[0] = '\0';
	event.AbsorbedConfig[0] = '\0';
	g_hPassedKickEvents.PushArray(event, sizeof(event));
	MarkConnectedKickCountReady(callerAccountId);
	if (CanUseKickLimitSQL())
		InsertKickRecordSQL(event.Revision, callerAccountId, targetAccountId, now);
}

bool CanUseKickLimitSQL()
{
	return g_cvarSQL != null && g_cvarSQL.BoolValue && g_bSQLConnected && g_bSQLTableExists && g_db != null;
}

bool IsCurrentDatabaseCallback(Database db)
{
	return g_db != null && db != null && g_db.IsSameConnection(db);
}

void ChangePendingInsertCount(int accountId, int delta)
{
	char key[ACCOUNTID_LENGTH];
	IntToString(accountId, key, sizeof(key));
	SQLKickState state;
	g_SQLKickStates.GetArray(key, state, sizeof(state));
	state.pendingInserts += delta;
	if (delta < 0)
		state.expiresAt = 0;
	g_SQLKickStates.SetArray(key, state, sizeof(state));
}

void MarkConnectedKickCountReady(int accountId)
{
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!IsLiveIdentity(client, accountId))
			continue;
		if (!g_cvarSQL.BoolValue || CanUseKickLimitSQL())
			g_Players[client].LoadState = KickCount_Ready;
	}
}

void SetSessionKickCountSnapshot(int sessionId, int kickCount)
{
	if (sessionId <= 0 || g_hSessionKickCounts == null)
		return;
	char key[16];
	IntToString(sessionId, key, sizeof(key));
	g_hSessionKickCounts.SetValue(key, kickCount);
}

bool TryGetSessionKickCountSnapshot(int sessionId, int &kickCount)
{
	if (sessionId <= 0 || g_hSessionKickCounts == null)
		return false;
	char key[16];
	IntToString(sessionId, key, sizeof(key));
	return g_hSessionKickCounts.GetValue(key, kickCount);
}

void ClearSessionKickCountSnapshot(int sessionId)
{
	if (sessionId <= 0 || g_hSessionKickCounts == null)
		return;
	char key[16];
	IntToString(sessionId, key, sizeof(key));
	g_hSessionKickCounts.Remove(key);
}

void ClearSessionSnapshots()
{
	if (g_hSessionKickCounts != null)
		g_hSessionKickCounts.Clear();
}

void InitializeClient(int client)
{
	if (!g_cvarEnable.BoolValue || !IsValidClient(client))
	{
		if (client > 0 && client <= MaxClients)
			ResetClientState(client);
		return;
	}
	int accountId = GetClientAccountID(client);
	ResetClientState(client);
	if (accountId <= 0)
		return;
	g_Players[client].AccountID = accountId;
	int count;
	TryGetKickCount(client, accountId, count);
}

void ReconcileConnectedClients()
{
	g_bReconcilePending = false;
	if (!g_cvarEnable.BoolValue)
	{
		for (int client = 1; client <= MaxClients; client++)
			ResetClientState(client);
		return;
	}
	for (int client = 1; client <= MaxClients; client++)
		if (IsValidClient(client))
			InitializeClient(client);
}

bool g_KickFrameQueued;

void QueueKickFrame()
{
	if (g_KickFrameQueued)
		return;
	g_KickFrameQueued = true;
	RequestFrame(RunKickFrame);
}

public void RunKickFrame(any data)
{
	g_KickFrameQueued = false;
	if (g_bCoreRemovedCleanup)
	{
		g_bCoreRemovedCleanup = false;
		g_iMapGeneration++;
		ClearSessionSnapshots();
	}
	if (g_bReconcilePending)
		ReconcileConnectedClients();
}

void RequestReconcile()
{
	g_bReconcilePending = true;
	QueueKickFrame();
}

void InvalidateSQLState(bool closeDatabase)
{
	g_iDatabaseGeneration++;
	g_bSQLConnected = false;
	g_bSQLTableExists = false;
	g_bSQLConnecting = false;
	if (g_hRetryTimer != null)
	{
		delete g_hRetryTimer;
		g_hRetryTimer = null;
	}
	if (closeDatabase && g_db != null)
	{
		delete g_db;
		g_db = null;
	}
	if (g_SQLKickStates != null)
		g_SQLKickStates.Clear();
	for (int client = 1; client <= MaxClients; client++)
	{
		if (g_Players[client].AccountID > 0)
		{
			g_Players[client].LoadState = KickCount_Uninitialized;
			g_Players[client].RequestId = 0;
		}
	}
}

void ScheduleSQLRetry()
{
	if (g_hRetryTimer == null && g_cvarSQL != null && g_cvarSQL.BoolValue)
		g_hRetryTimer = CreateTimer(CVKL_RETRY_SECONDS, Timer_SQLRetry, g_iDatabaseGeneration);
}

void TryConnectSQL()
{
	if (g_cvarSQL == null || !g_cvarSQL.BoolValue || g_db != null || g_bSQLConnecting)
		return;
	char configName[64];
	g_cvarSQLConfig.GetString(configName, sizeof(configName));
	if (!SQL_CheckConfig(configName))
	{
		g_Log.Error(CVLogMask_SQL, "SQL", "[ConnectDB] Missing database config '%s'; retry in %.0f seconds", configName, CVKL_RETRY_SECONDS);
		ScheduleSQLRetry();
		return;
	}
	g_bSQLConnecting = true;
	g_Log.Debug(CVLogMask_SQL, "SQL", "[ConnectDB] Connecting to database config '%s'", configName);
	Database.Connect(ConnectCallback, configName, g_iDatabaseGeneration);
}

public Action Timer_SQLRetry(Handle timer, any generation)
{
	g_hRetryTimer = null;
	if (generation == g_iDatabaseGeneration)
		TryConnectSQL();
	return Plugin_Stop;
}

void OnConfigsExecuted_SQL()
{
	if (!g_cvarSQL.BoolValue)
	{
		InvalidateSQLState(true);
		return;
	}
	TryConnectSQL();
}

void CreateSQLiteSchema()
{
	if (g_db == null || g_SQLDriver != SourceDB_SQLite)
		return;
	char query[512];
	g_db.Format(query, sizeof(query), "CREATE TABLE IF NOT EXISTS %s (id INTEGER PRIMARY KEY AUTOINCREMENT, caller_account_id INTEGER NOT NULL DEFAULT 0, created INTEGER NOT NULL DEFAULT 0, target_account_id INTEGER NOT NULL DEFAULT 0)", g_sTable);
	g_db.Query(SQLiteTableCreatedCallback, query, g_iDatabaseGeneration);
}

public void SQLiteTableCreatedCallback(Database db, DBResultSet results, const char[] error, any generation)
{
	if (generation != g_iDatabaseGeneration || !IsCurrentDatabaseCallback(db))
		return;
	if (results == null)
	{
		g_Log.Error(CVLogMask_SQL, "SQL", "[SQLSQLiteSchema] Table creation failed: %s", error);
		InvalidateSQLState(true);
		ScheduleSQLRetry();
		return;
	}
	char query[512];
	g_db.Format(query, sizeof(query), "CREATE INDEX IF NOT EXISTS idx_callvote_kicklimit_caller_created ON %s (caller_account_id, created)", g_sTable);
	g_db.Query(SQLiteIndexCreatedCallback, query, generation);
}

public void SQLiteIndexCreatedCallback(Database db, DBResultSet results, const char[] error, any generation)
{
	if (generation != g_iDatabaseGeneration || !IsCurrentDatabaseCallback(db))
		return;
	if (results == null)
	{
		g_Log.Error(CVLogMask_SQL, "SQL", "[SQLSQLiteSchema] Index creation failed: %s", error);
		InvalidateSQLState(true);
		ScheduleSQLRetry();
		return;
	}
	CheckTableExists();
}

void CheckTableExists()
{
	if (!g_bSQLConnected || g_db == null)
		return;
	char query[256];
	FormatEx(query, sizeof(query), "SELECT caller_account_id, created, target_account_id%s FROM %s LIMIT 0",
		g_SQLDriver == SourceDB_SQLite ? "" : ", caller_steamid64, target_steamid64", g_sTable);
	g_db.Query(CheckTableCallback, query, g_iDatabaseGeneration);
}

public void CheckTableCallback(Database db, DBResultSet results, const char[] error, any generation)
{
	if (generation != g_iDatabaseGeneration || !IsCurrentDatabaseCallback(db))
		return;
	g_bSQLTableExists = results != null;
	if (!g_bSQLTableExists)
	{
		g_Log.Error(CVLogMask_SQL, "SQL", "[CheckTable] Cannot use %s: %s", g_sTable, error);
		InvalidateSQLState(true);
		ScheduleSQLRetry();
		return;
	}
	RequestReconcile();
}

public void ConnectCallback(Database database, const char[] error, any generation)
{
	if (generation != g_iDatabaseGeneration)
	{
		if (database != null)
			delete database;
		return;
	}
	g_bSQLConnecting = false;
	if (database == null)
	{
		g_Log.Error(CVLogMask_SQL, "SQL", "[ConnectCallback] Connection failed: %s", error);
		ScheduleSQLRetry();
		return;
	}
	g_db = database;
	g_cvarSQLConfig.GetString(g_sConnectedConfig, sizeof(g_sConnectedConfig));
	g_SQLDriver = CallVoteDatabaseDriver(database);
	if (g_SQLDriver == SourceDB_Unknown)
	{
		g_Log.Error(CVLogMask_SQL, "SQL", "[ConnectCallback] Unsupported database driver");
		InvalidateSQLState(true);
		ScheduleSQLRetry();
		return;
	}
	g_bSQLConnected = true;
	if (g_SQLDriver == SourceDB_SQLite)
		CreateSQLiteSchema();
	else
		CheckTableExists();
}

void RequestKickCountLoad(int client, int accountId)
{
	char query[384];
	// Use the same clock as the saved event and the in-memory 24-hour window.
	FormatEx(query, sizeof(query),
		"SELECT COUNT(*), COALESCE(MIN(created), 0) FROM %s WHERE created > %d AND caller_account_id = %d",
		g_sTable, GetTime() - CVKL_WINDOW_SECONDS, accountId);
	KickCountRequestContext context;
	context.UserId = GetClientUserId(client);
	context.AccountId = accountId;
	context.RequestId = ++g_iNextRequestId;
	context.DatabaseGeneration = g_iDatabaseGeneration;
	context.MapGeneration = g_iMapGeneration;
	context.QueryRevision = g_iNextKickRevision;
	g_Players[client].RequestId = context.RequestId;
	g_Players[client].LoadState = KickCount_Pending;
	g_db.Query(GetKickCountCallback, query, CreateKickCountRequestDataPack(context));
}

DataPack CreateKickCountRequestDataPack(KickCountRequestContext context)
{
	DataPack pack = new DataPack();
	pack.WriteCell(context.UserId);
	pack.WriteCell(context.AccountId);
	pack.WriteCell(context.RequestId);
	pack.WriteCell(context.DatabaseGeneration);
	pack.WriteCell(context.MapGeneration);
	pack.WriteCell(context.QueryRevision);
	return pack;
}

KickCountRequestContext ReadKickCountRequestDataPack(DataPack pack)
{
	KickCountRequestContext context;
	pack.Reset();
	context.UserId = pack.ReadCell();
	context.AccountId = pack.ReadCell();
	context.RequestId = pack.ReadCell();
	context.DatabaseGeneration = pack.ReadCell();
	context.MapGeneration = pack.ReadCell();
	context.QueryRevision = pack.ReadCell();
	return context;
}

void StoreSQLKickCount(int accountId, int dbCount, int oldestTimestamp, int now)
{
	char key[ACCOUNTID_LENGTH];
	IntToString(accountId, key, sizeof(key));
	SQLKickState state;
	g_SQLKickStates.GetArray(key, state, sizeof(state));
	state.count = dbCount;
	int expiresAt = now + CVKL_CACHE_MAX_SECONDS;
	if (dbCount > 0 && oldestTimestamp > 0)
	{
		int oldestExpiry = oldestTimestamp + CVKL_WINDOW_SECONDS;
		if (oldestExpiry < expiresAt)
			expiresAt = oldestExpiry;
	}
	state.expiresAt = expiresAt;
	g_SQLKickStates.SetArray(key, state, sizeof(state));
}

void RemoveConfirmedEventsThrough(int accountId, int revision)
{
	PassedKickEvent event;
	for (int index = g_hPassedKickEvents.Length - 1; index >= 0; index--)
	{
		g_hPassedKickEvents.GetArray(index, event, sizeof(event));
		if (event.AccountId == accountId && event.InsertConfirmed && event.Revision <= revision
			&& StrEqual(event.InsertConfig, g_sConnectedConfig))
		{
			strcopy(event.AbsorbedConfig, sizeof(event.AbsorbedConfig), g_sConnectedConfig);
			g_hPassedKickEvents.SetArray(index, event, sizeof(event));
		}
	}
}

bool ApplyKickCountQueryResult(int accountId, int queryRevision, int dbCount, int oldestTimestamp, int now)
{
	if (queryRevision != g_iNextKickRevision || accountId <= 0 || dbCount < 0)
		return false;
	StoreSQLKickCount(accountId, dbCount, oldestTimestamp, now);
	RemoveConfirmedEventsThrough(accountId, queryRevision);
	return true;
}

void ConfirmKickInsert(int revision)
{
	int index = FindLocalEventRevision(revision);
	if (index < 0)
		return;
	PassedKickEvent event;
	g_hPassedKickEvents.GetArray(index, event, sizeof(event));
	event.InsertConfirmed = true;
	g_cvarSQLConfig.GetString(event.InsertConfig, sizeof(event.InsertConfig));
	g_hPassedKickEvents.SetArray(index, event, sizeof(event));
}

public void GetKickCountCallback(Database db, DBResultSet results, const char[] error, any data)
{
	DataPack pack = view_as<DataPack>(data);
	KickCountRequestContext context;
	context = ReadKickCountRequestDataPack(pack);
	delete pack;
	if (context.DatabaseGeneration != g_iDatabaseGeneration || context.MapGeneration != g_iMapGeneration
		|| !g_Runtime.hasCore || !IsCurrentDatabaseCallback(db))
		return;
	int client = GetClientOfUserId(context.UserId);
	if (client <= 0 || !IsLiveIdentity(client, context.AccountId) || g_Players[client].RequestId != context.RequestId)
		return;
	if (results == null || !results.FetchRow())
	{
		g_Players[client].LoadState = KickCount_Uninitialized;
		g_Log.Error(CVLogMask_Core, "Core", "[GetKickCountCallback] Query failed for AID %d: %s", context.AccountId, error);
		InvalidateSQLState(true);
		ScheduleSQLRetry();
		return;
	}
	int dbCount = results.FetchInt(0);
	int oldestTimestamp = results.FetchInt(1);
	int now = GetTime();
	if (!ApplyKickCountQueryResult(context.AccountId, context.QueryRevision, dbCount, oldestTimestamp, now))
	{
		g_Players[client].LoadState = KickCount_Uninitialized;
		int count;
		TryGetKickCount(client, context.AccountId, count);
		return;
	}
	g_Players[client].LoadState = KickCount_Ready;
}

DataPack CreateInsertContextDataPack(SQLCallbackContext context)
{
	DataPack pack = new DataPack();
	pack.WriteCell(context.DatabaseGeneration);
	pack.WriteCell(context.Revision);
	pack.WriteCell(context.CallerAccountId);
	return pack;
}

SQLCallbackContext ReadInsertContextDataPack(DataPack pack)
{
	SQLCallbackContext context;
	pack.Reset();
	context.DatabaseGeneration = pack.ReadCell();
	context.Revision = pack.ReadCell();
	context.CallerAccountId = pack.ReadCell();
	return context;
}

void InsertKickRecordSQL(int revision, int callerAccountId, int targetAccountId, int createdAt)
{
	if (!CanUseKickLimitSQL())
		return;
	char query[CVKL_SQL_QUERY_LENGTH];
	if (g_SQLDriver != SourceDB_SQLite)
	{
		if (!BuildRemoteKickInsertQuery(callerAccountId, targetAccountId, createdAt, query, sizeof(query)))
		{
			g_Log.Error(CVLogMask_Core, "Core", "[InsertKickRecordSQL] Failed to convert captured caller/target AccountIDs (revision %d)", revision);
			return;
		}
	}
	else
		g_db.Format(query, sizeof(query), "INSERT INTO %s (caller_account_id, created, target_account_id) VALUES (%d, %d, %d)", g_sTable, callerAccountId, createdAt, targetAccountId);
	SQLCallbackContext context;
	context.DatabaseGeneration = g_iDatabaseGeneration;
	context.Revision = revision;
	context.CallerAccountId = callerAccountId;
	ChangePendingInsertCount(callerAccountId, 1);
	g_db.Query(SQLInsertCallback, query, CreateInsertContextDataPack(context));
}

public void SQLInsertCallback(Database db, DBResultSet results, const char[] error, any data)
{
	DataPack pack = view_as<DataPack>(data);
	SQLCallbackContext context;
	context = ReadInsertContextDataPack(pack);
	delete pack;
	if (context.DatabaseGeneration != g_iDatabaseGeneration || !IsCurrentDatabaseCallback(db))
		return;
	ChangePendingInsertCount(context.CallerAccountId, -1);
	if (results == null)
	{
		g_Log.Error(CVLogMask_SQL, "SQL", "[SQLInsertCallback] INSERT failed for revision %d (no automatic retry): %s", context.Revision, error);
	}
	else
		ConfirmKickInsert(context.Revision);
	int client = FindLiveClientByAccountID(context.CallerAccountId);
	if (client > 0)
	{
		g_Players[client].LoadState = KickCount_Uninitialized;
		g_Players[client].RequestId = 0;
		int count;
		TryGetKickCount(client, context.CallerAccountId, count);
	}
}

int FindLiveClientByAccountID(int accountId)
{
	for (int client = 1; client <= MaxClients; client++)
		if (IsLiveIdentity(client, accountId))
			return client;
	return 0;
}

public void OnPluginStart()
{
	static const char translations[][] = { "callvote_kicklimit.phrases", "callvote_common.phrases", "common.phrases" };
	char path[PLATFORM_MAX_PATH];
	for (int i = 0; i < sizeof(translations); i++)
	{
		BuildPath(Path_SM, path, sizeof(path), "translations/%s.txt", translations[i]);
		if (!FileExists(path))
			SetFailState("Missing translation file %s.txt", translations[i]);

		LoadTranslations(translations[i]);
	}

	HookEvent("player_team", Event_PlayerTeam);
	g_cvarEnable = CreateConVar("sm_cvkl_enable", "1", "Enable plugin", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	ConVar logMode = CreateConVar("sm_cv_log_mode", "0", "CallVote suite log mode. 0=off, 1=normal, 2=debug.", FCVAR_NONE, true, 0.0, true, 2.0);
	ConVar debugMask = CreateConVar("sm_cvkl_debug_mask", "0", "Debug mask for callvote_kicklimit. Core=1 SQL=2 All=255.", FCVAR_NONE, true, 0.0, true, 255.0);
	g_Log.Init("CVKL", "callvote_kicklimit.log", logMode, debugMask);
	g_cvarKickLimit = CreateConVar("sm_cvkl_kicklimit", "1", "Kick limit", FCVAR_NOTIFY, true, 0.0);
	g_cvarSQL = CreateConVar("sm_cvkl_sql", "0", "Enables kick counter registration to the database, if disabled it uses local memory.", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvarSQLConfig = CreateConVar("sm_cvkl_sql_config", "callvote", "Database config name from databases.cfg for callvote_kicklimit", FCVAR_NONE);
	HookConVarChange(g_cvarEnable, OnKickLimitSettingsChanged);
	HookConVarChange(g_cvarSQL, OnKickLimitSettingsChanged);
	HookConVarChange(g_cvarSQLConfig, OnKickLimitSettingsChanged);
	RegAdminCmd("sm_cvkl_show", Command_KickShow, ADMFLAG_KICK, "Shows in-memory kick records for connected players");
	RegConsoleCmd("sm_cvkl_count", Command_KickCount, "Shows the current kick count for a player");
	g_hSessionKickCounts = new StringMap();
	g_SQLKickStates = new StringMap();
	g_hPassedKickEvents = new ArrayList(sizeof(PassedKickEvent));
	AutoExecConfig(false, "callvote_kicklimit");
	if (g_Runtime.lateLoad)
		RequestReconcile();
}

void OnKickLimitSettingsChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	if (convar == g_cvarEnable)
		ClearSessionSnapshots();
	if (convar == g_cvarSQL || convar == g_cvarSQLConfig)
		InvalidateSQLState(true);
	if (g_cvarSQL.BoolValue)
		TryConnectSQL();
	RequestReconcile();
}

void CVKL_RefreshLibraryState()
{
	g_Runtime.DetectLibraries();
}

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
	g_Runtime.Reset();
	g_Runtime.lateLoad = late;
	return APLRes_Success;
}

public void OnAllPluginsLoaded()
{
	CVKL_RefreshLibraryState();
}

public void OnLibraryRemoved(const char[] name)
{
	if (StrEqual(name, CALLVOTE_CORE_LIBRARY))
	{
		g_Runtime.SetLibraryAvailability(name, false);
		g_bCoreRemovedCleanup = true;
		QueueKickFrame();
	}
}

public void OnLibraryAdded(const char[] name)
{
	if (StrEqual(name, CALLVOTE_CORE_LIBRARY))
	{
		g_Runtime.SetLibraryAvailability(name, true);
		RequestReconcile();
	}
}

public void OnConfigsExecuted()
{
	OnConfigsExecuted_SQL();
	RequestReconcile();
}

public void OnMapStart()
{
	g_iMapGeneration++;
	ClearSessionSnapshots();
	RequestReconcile();
	if (g_cvarSQL != null && g_cvarSQL.BoolValue)
		TryConnectSQL();
}

public void OnMapEnd()
{
	g_iMapGeneration++;
	ClearSessionSnapshots();
}

public void OnPluginEnd()
{
	if (g_hRetryTimer != null)
		delete g_hRetryTimer;
	if (g_db != null)
		delete g_db;
}

public void OnClientPostAdminCheck(int client)
{
	InitializeClient(client);
}

public void OnClientDisconnect(int client)
{
	ResetClientState(client);
}

public void Event_PlayerTeam(Event event, const char[] name, bool dontBroadcast)
{
	if (!event.GetBool("disconnect", false))
		return;
	int client = GetClientOfUserId(event.GetInt("userid", 0));
	if (client > 0 && client <= MaxClients && !IsFakeClient(client))
		ResetClientState(client);
}

Action Command_KickCount(int client, int args)
{
	if (!g_cvarEnable.BoolValue)
	{
		CReplyToCommand(client, "%t %t", "Tag", "PluginDisabled");
		return Plugin_Handled;
	}
	if (args < 1)
	{
		CReplyToCommand(client, "%t %t sm_cvkl_count <#userid|name>", "Tag", "Usage");
		return Plugin_Handled;
	}
	char arguments[256], arg[65], targetName[MAX_TARGET_LENGTH];
	GetCmdArgString(arguments, sizeof(arguments));
	BreakString(arguments, arg, sizeof(arg));
	int targets[MAXPLAYERS], targetCount;
	bool targetNameIsMl;
	int flags = COMMAND_FILTER_CONNECTED | COMMAND_FILTER_NO_BOTS | COMMAND_FILTER_NO_MULTI;
	targetCount = ProcessTargetString(arg, client, targets, MAXPLAYERS, flags, targetName, sizeof(targetName), targetNameIsMl);
	if (targetCount > 0)
	{
		for (int i = 0; i < targetCount; i++)
		{
			int target = targets[i], count;
			if (!TryGetKickCount(target, g_Players[target].AccountID, count))
			{
				CReplyToCommand(client, "%t %t", "Tag", IsKickCountLoadPending(target, g_Players[target].AccountID) ? "KickDataPending" : "KickDataUnavailable");
				continue;
			}
			if (client == target)
				CReplyToCommand(client, "%t %t", "Tag", "KickLimit", count, g_cvarKickLimit.IntValue);
			else
				CReplyToCommand(client, "%t %t", "Tag", "KickLimitTarget", targetName, count, g_cvarKickLimit.IntValue);
		}
	}
	else
		ReplyToTargetError(client, targetCount);
	return Plugin_Handled;
}

Action Command_KickShow(int client, int args)
{
	if (!g_cvarEnable.BoolValue)
	{
		CReplyToCommand(client, "%t %t", "Tag", "PluginDisabled");
		return Plugin_Handled;
	}
	if (client == SERVER_INDEX)
	{
		CReplyToCommand(client, "%t %t", "Tag", "BlockUserConsole");
		return Plugin_Handled;
	}
	int found, pending, unavailable;
	for (int target = 1; target <= MaxClients; target++)
	{
		if (!IsClientInGame(target) || IsFakeClient(target) || g_Players[target].AccountID <= 0)
			continue;
		int count;
		if (!TryGetKickCount(target, g_Players[target].AccountID, count))
		{
			if (IsKickCountLoadPending(target, g_Players[target].AccountID))
				pending++;
			else
				unavailable++;
			continue;
		}
		if (count <= 0)
			continue;
		char steamId2[MAX_AUTHID_LENGTH], name[MAX_NAME_LENGTH];
		FormatAccountIDAsSteamID2(g_Players[target].AccountID, steamId2, sizeof(steamId2));
		GetClientName(target, name, sizeof(name));
		found++;
		CPrintToChat(client, "%t %t", "Tag", "KickShow", name, steamId2, count);
	}
	if (pending > 0)
		CPrintToChat(client, "%t %t", "Tag", "KickRecordsPending");
	if (unavailable > 0)
		CPrintToChat(client, "%t %t", "Tag", "KickRecordsUnavailable");
	if (!found && !pending && !unavailable)
		CPrintToChat(client, "%t %t", "Tag", "NoKickRecords");
	return Plugin_Handled;
}

public Action CallVoteCore_OnRequest_Pre(int sessionId)
{
	if (!g_cvarEnable.BoolValue)
		return Plugin_Continue;

	CallVoteCoreRequest request;
	if (!CallVoteCore_GetRequest(sessionId, request) || request.type != Kick)
		return Plugin_Continue;
	int count;
	if (!TryGetKickCount(request.caller, request.callerAccountId, count))
	{
		if (IsLiveIdentity(request.caller, request.callerAccountId))
			CPrintToChat(request.caller, "%t %t", "Tag", IsKickCountLoadPending(request.caller, request.callerAccountId) ? "KickDataPending" : "KickDataUnavailable");
		return Plugin_Handled;
	}
	if (IsLiveIdentity(request.caller, request.callerAccountId))
		g_Log.Debug(CVLogMask_Core, "Core", "[CallVoteCore_OnRequest_Pre] Request:%d CallerAID:%d TargetAID:%d Kicks:%d/%d Arg:%s", sessionId, request.callerAccountId, request.targetAccountId, count, g_cvarKickLimit.IntValue, request.argument);
	SetSessionKickCountSnapshot(sessionId, count);
	if (g_cvarKickLimit.IntValue <= count)
	{
		if (IsLiveIdentity(request.caller, request.callerAccountId))
		{
			char buffer[128];
			Format(buffer, sizeof(buffer), "%t", "KickReached", count, g_cvarKickLimit.IntValue);
			CPrintToChat(request.caller, "%t %s", "Tag", buffer);
			g_Log.Normal("KickBlocked", "Blocked kick vote from AID %d to AID %d (%d/%d)", request.callerAccountId, request.targetAccountId, count, g_cvarKickLimit.IntValue);
		}
		return Plugin_Handled;
	}
	return Plugin_Continue;
}

bool TryGetKickCount(int client, int accountId, int &count)
{
	if (!IsLiveIdentity(client, accountId))
		return false;

	int now = GetTime();
	if (!g_cvarSQL.BoolValue)
		count = CountLocalKickEvents(accountId, now, false);
	else
	{
		if (!CanUseKickLimitSQL())
			return false;

		char key[ACCOUNTID_LENGTH];
		IntToString(accountId, key, sizeof(key));
		SQLKickState state;
		g_SQLKickStates.GetArray(key, state, sizeof(state));
		if (now >= state.expiresAt)
		{
			if (state.pendingInserts > 0)
				g_Players[client].LoadState = KickCount_Pending;
			else if (g_Players[client].LoadState != KickCount_Pending)
				RequestKickCountLoad(client, accountId);
			return false;
		}
		count = state.count + CountLocalKickEvents(accountId, now, true);
	}
	g_Players[client].LoadState = KickCount_Ready;
	return true;
}

bool IsKickCountLoadPending(int client, int accountId)
{
	return client > 0 && client <= MaxClients && g_Players[client].AccountID == accountId && g_Players[client].LoadState == KickCount_Pending;
}

public void CallVoteCore_OnEnded_Post(int voteId, CallVoteCoreResult result, int yesCount, int noCount, int potentialVotes)
{
	if (!g_cvarEnable.BoolValue || !g_Runtime.hasCore)
		return;
	CallVoteCoreInfo vote;
	if (!CallVoteCore_GetVote(voteId, vote) || vote.type != Kick || vote.requestId == 0)
		return;
	if (result != CallVoteCore_Passed)
	{
		ClearSessionKickCountSnapshot(vote.requestId);
		return;
	}
	int previousCount;
	if (!TryGetSessionKickCountSnapshot(vote.requestId, previousCount))
	{
		ClearSessionKickCountSnapshot(vote.requestId);
		return;
	}
	int now = GetTime();
	RecordPassedKickVote(vote.callerAccountId, vote.targetAccountId, now);
	int count = previousCount + 1;
	char callerSteamId2[MAX_AUTHID_LENGTH], targetSteamId2[MAX_AUTHID_LENGTH];
	FormatAccountIDAsSteamID2(vote.callerAccountId, callerSteamId2, sizeof(callerSteamId2));
	FormatAccountIDAsSteamID2(vote.targetAccountId, targetSteamId2, sizeof(targetSteamId2));
	g_Log.Debug(CVLogMask_Core, "Core", "[CallVoteCore_OnEnded_Post] Passed request %d from %s to %s (%d/%d)", vote.requestId, callerSteamId2, targetSteamId2, count, g_cvarKickLimit.IntValue);
	g_Log.Normal("Kick", "Kick vote passed from %s to %s (%d/%d)", callerSteamId2, targetSteamId2, count, g_cvarKickLimit.IntValue);
	if (IsLiveIdentity(vote.caller, vote.callerAccountId))
	{
		DataPack timerData = new DataPack();
		timerData.WriteCell(GetClientUserId(vote.caller));
		timerData.WriteCell(vote.callerAccountId);
		CreateTimer(1.0, Timer_KickLimit, timerData, TIMER_FLAG_NO_MAPCHANGE | TIMER_DATA_HNDL_CLOSE);
	}
	ClearSessionKickCountSnapshot(vote.requestId);
}

public void CallVoteCore_OnRequest_Post(int sessionId, CallVoteCoreRequestResult result, int voteId)
{
	if (result != CallVoteCoreRequest_Accepted)
		ClearSessionKickCountSnapshot(sessionId);
}

public Action Timer_KickLimit(Handle timer, DataPack data)
{
	data.Reset();
	int client = GetClientOfUserId(data.ReadCell());
	int accountId = data.ReadCell();
	int count;
	if (g_cvarEnable.BoolValue && IsLiveIdentity(client, accountId) && TryGetKickCount(client, accountId, count))
		CPrintToChat(client, "%t %t", "Tag", "KickLimit", count, g_cvarKickLimit.IntValue);
	return Plugin_Stop;
}

// Existing log settings and folder helper are shared by the CallVote suite.
