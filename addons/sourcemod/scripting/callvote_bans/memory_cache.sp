#if defined _cvb_memory_cache_included
	#endinput
#endif
#define _cvb_memory_cache_included

#define CVB_REFRESH_INTERVAL 1.0
#define CVB_SNAPSHOT_TTL 2.0

// One in-flight batch per server. A slot can only consume the result if its
// connection and account still match and no newer local write replaced it.
PlayerRestrictionInfo g_Restriction[MAXPLAYERS + 1];
float g_ValidUntil[MAXPLAYERS + 1];
int g_QuerySerial[MAXPLAYERS + 1], g_QueryAccount[MAXPLAYERS + 1];
bool g_AnnounceAfterLookup[MAXPLAYERS + 1];
bool g_RefreshQueued, g_QueryPending;
float g_QueryStarted;
bool g_RefreshFailed;

void ClearClientRestrictionState(int client)
{
	g_Restriction[client].Reset();
	g_ValidUntil[client] = 0.0;
	g_QuerySerial[client] = 0;
	g_AnnounceAfterLookup[client] = false;
}

void InvalidateRestrictionSnapshots()
{
	for (int client = 1; client <= MaxClients; client++)
		ClearClientRestrictionState(client);
}

void PublishLocalRestriction(int client, PlayerRestrictionInfo info)
{
	g_QuerySerial[client] = 0;
	g_AnnounceAfterLookup[client] = false;
	g_Restriction[client] = info;
	g_ValidUntil[client] = GetEngineTime() + CVB_SNAPSHOT_TTL;
}

CVBLookupStatus CVB_LoadRestrictionInfo(int client, int accountId, PlayerRestrictionInfo info)
{
	info.Reset(accountId);
	if (accountId <= 0)
		return CVBLookup_Error;

	SourceDB source = CVB_GetActiveDatabase();
	bool matches = g_Restriction[client].AccountId == accountId && g_Restriction[client].DbSource == source;
	if (CVB_IsRemoteDatabase(source))
	{
		if (!matches || GetEngineTime() >= g_ValidUntil[client])
			return CVBLookup_Error;
		info = g_Restriction[client];
		return info.IsBanned() ? CVBLookup_Found : CVBLookup_NotFound;
	}
	if (source != SourceDB_SQLite)
		return CVBLookup_Error;

	if (g_cvarMemoryCache.BoolValue && matches && g_Restriction[client].IsBanned())
	{
		info = g_Restriction[client];
		return CVBLookup_Found;
	}
	CVBLookupStatus status = CVB_CheckSQLiteActiveRestriction(info);
	if (status != CVBLookup_Error)
		g_Restriction[client] = info;
	return status;
}

void QueueRestrictionRefresh()
{
	if (g_RefreshQueued || g_QueryPending || !g_bConfigsExecuted || !CVB_IsRemoteDatabase(g_BansSource) || !g_cvarEnable.BoolValue)
		return;
	g_RefreshQueued = true;
	RequestFrame(RefreshRestrictions);
}

public Action Timer_RefreshRestrictions(Handle timer)
{
	QueueRestrictionRefresh();
	return Plugin_Continue;
}

public void RefreshRestrictions(any data)
{
	g_RefreshQueued = false;
	if (g_QueryPending || !g_bConfigsExecuted || !CVB_IsRemoteDatabase(g_BansSource) || !g_cvarEnable.BoolValue)
		return;

	char ids[MAXPLAYERS * 12 + 1];
	int length;
	for (int client = 1; client <= MaxClients; client++)
	{
		g_QuerySerial[client] = 0;
		int accountId;
		if (!TryGetConnectedAccountId(client, accountId))
			continue;

		g_QuerySerial[client] = GetClientSerial(client);
		g_QueryAccount[client] = accountId;
		length += FormatEx(ids[length], sizeof(ids) - length, "%s%d", length ? "," : "", accountId);
	}
	if (!length)
		return;

	char query[MAXPLAYERS * 12 + 512];
	FormatEx(query, sizeof(query),
		"SELECT ban_type, expires_timestamp, created_timestamp, duration_minutes, COALESCE(admin_account_id,0), COALESCE(reason,''), account_id FROM %s WHERE account_id IN (%s) AND is_active = 1 AND active_until_timestamp > %d ORDER BY created_timestamp DESC, id DESC",
		TABLE_BANS, ids, GetTime());
	g_QueryPending = true;
	g_QueryStarted = GetEngineTime();
	g_BansDB.Query(OnRestrictionRefresh, query);
}

bool IsCurrentRestrictionLookup(int client)
{
	return g_QuerySerial[client] != 0
		&& GetClientFromSerial(g_QuerySerial[client]) == client
		&& CVB_MatchesClientIdentity(client, g_QueryAccount[client]);
}

public void OnRestrictionRefresh(Database db, DBResultSet results, const char[] error, any data)
{
	g_QueryPending = false;
	if (!g_bConfigsExecuted || !g_cvarEnable.BoolValue || !CVB_IsRemoteDatabase(g_BansSource) || (db != null && !db.IsSameConnection(g_BansDB)))
		return;

	float validUntil = g_QueryStarted + CVB_SNAPSHOT_TTL;
	if (db == null || results == null || GetEngineTime() >= validUntil)
	{
		for (int client = 1; client <= MaxClients; client++)
			if (g_QuerySerial[client])
				g_ValidUntil[client] = 0.0;
		if (!g_RefreshFailed)
			LogError("[CallVote Bans] Remote restriction refresh failed: %s", (db == null || results == null) ? error : "response expired");
		g_RefreshFailed = true;
		return;
	}

	g_RefreshFailed = false;
	// The first row for each account is its most recent active restriction.
	StringMap rows = new StringMap();
	char key[16];
	PlayerRestrictionInfo info;
	while (results.FetchRow())
	{
		info.Reset(results.FetchInt(6));
		CVB_ReadRestrictionRow(results, g_BansSource, info);
		IntToString(info.AccountId, key, sizeof(key));
		rows.SetArray(key, info, sizeof(info), false);
	}

	for (int client = 1; client <= MaxClients; client++)
	{
		int accountId = g_QueryAccount[client];
		if (!IsCurrentRestrictionLookup(client))
			continue;

		IntToString(accountId, key, sizeof(key));
		if (!rows.GetArray(key, info, sizeof(info)))
		{
			info.Reset(accountId);
			info.DbSource = g_BansSource;
		}
		g_Restriction[client] = info;
		g_ValidUntil[client] = validUntil;
		if (g_AnnounceAfterLookup[client] && info.IsBanned())
			AnnouncerJoin(client);
		g_AnnounceAfterLookup[client] = false;
	}
	delete rows;
}
