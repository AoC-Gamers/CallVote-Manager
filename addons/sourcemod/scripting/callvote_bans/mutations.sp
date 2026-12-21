#if defined _cvb_mutations_included
	#endinput
#endif
#define _cvb_mutations_included

static const int CVB_ACTIVE_UNTIL_PERMANENT = 2147483647;

enum struct CVBAddRestrictionContext
{
	int AdminUserId;
	int AdminAccountId;
	ReplySource ReplySource;
	int TargetAccountId;
	int RequestedTargetClient;
	int RestrictionMask;
	int DurationMinutes;
	char TargetDisplay[MAX_NAME_LENGTH];
	char Reason[256];
}

enum struct CVBRemoveBanContext
{
	int AdminUserId;
	ReplySource ReplySource;
	int TargetAccountId;
	int RequestedTargetClient;
	char TargetDisplay[MAX_NAME_LENGTH];
}

static DataPack CVB_CreateAddBanContextPack(
	int adminUserId,
	int adminAccountId,
	ReplySource replySource,
	int targetAccountId,
	int requestedTargetClient,
	int banType,
	int durationMinutes,
	const char[] targetDisplay,
	const char[] reason
)
{
	DataPack pack = new DataPack();
	pack.WriteCell(adminUserId);
	pack.WriteCell(adminAccountId);
	pack.WriteCell(view_as<int>(replySource));
	pack.WriteCell(targetAccountId);
	pack.WriteCell(requestedTargetClient);
	pack.WriteCell(banType);
	pack.WriteCell(durationMinutes);
	pack.WriteString(targetDisplay);
	pack.WriteString(reason);
	return pack;
}

static void CVB_ReadAddBanContext(DataPack pack, CVBAddRestrictionContext context)
{
	pack.Reset();
	context.AdminUserId = pack.ReadCell();
	context.AdminAccountId = pack.ReadCell();
	context.ReplySource = view_as<ReplySource>(pack.ReadCell());
	context.TargetAccountId = pack.ReadCell();
	context.RequestedTargetClient = pack.ReadCell();
	context.RestrictionMask = pack.ReadCell();
	context.DurationMinutes = pack.ReadCell();
	pack.ReadString(context.TargetDisplay, sizeof(context.TargetDisplay));
	pack.ReadString(context.Reason, sizeof(context.Reason));
}

static DataPack CVB_CreateRemoveBanContextPack(
	int adminUserId,
	ReplySource replySource,
	int targetAccountId,
	int requestedTargetClient,
	const char[] targetDisplay
)
{
	DataPack pack = new DataPack();
	pack.WriteCell(adminUserId);
	pack.WriteCell(view_as<int>(replySource));
	pack.WriteCell(targetAccountId);
	pack.WriteCell(requestedTargetClient);
	pack.WriteString(targetDisplay);
	return pack;
}

static void CVB_ReadRemoveBanContext(DataPack pack, CVBRemoveBanContext context)
{
	pack.Reset();
	context.AdminUserId = pack.ReadCell();
	context.ReplySource = view_as<ReplySource>(pack.ReadCell());
	context.TargetAccountId = pack.ReadCell();
	context.RequestedTargetClient = pack.ReadCell();
	pack.ReadString(context.TargetDisplay, sizeof(context.TargetDisplay));
}

static bool CVB_TryResolveLiveTarget(int requestedTargetClient, int targetAccountId, int &liveTarget)
{
	liveTarget = NO_INDEX;

	if (requestedTargetClient > 0 && IsValidClient(requestedTargetClient) && GetSteamAccountID(requestedTargetClient) == targetAccountId)
	{
		liveTarget = requestedTargetClient;
		return true;
	}

	int resolvedTarget = FindClientByAccountID(targetAccountId);
	if (resolvedTarget > 0 && IsValidClient(resolvedTarget))
	{
		liveTarget = resolvedTarget;
		return true;
	}

	return false;
}

static void CVB_ReplyDatabaseErrorWithSource(int admin, ReplySource replySource)
{
	CVB_ReplyToCommandWithSource(admin, replySource, "%t %t", "Tag", "DatabaseError");
}

static bool CVB_ExecuteSQLiteAddBan(int targetAccountId, int banType, int durationMinutes, int adminAccountId, const char[] reasonText)
{
	if (g_BansDB == null)
		return false;

	int currentTime = GetTime();
	int expiresTimestamp = CVB_GetExpirationTimestamp(durationMinutes);

	char escapedReason[512];
	if (!g_BansDB.Escape(reasonText, escapedReason, sizeof(escapedReason)))
		return false;

	char deactivateQuery[256];
	FormatEx(
		deactivateQuery,
		sizeof(deactivateQuery),
		"UPDATE %s SET is_active = 0 WHERE account_id = %d AND is_active = 1",
		TABLE_BANS,
		targetAccountId
	);

	char insertQuery[MAX_QUERY_LENGTH];
	FormatEx(
		insertQuery,
		sizeof(insertQuery),
		"INSERT INTO %s (account_id, ban_type, created_timestamp, duration_minutes, expires_timestamp, admin_account_id, reason, is_active) "
		... "VALUES (%d, %d, %d, %d, %d, %d, '%s', 1)",
		TABLE_BANS,
		targetAccountId,
		banType,
		currentTime,
		durationMinutes,
		expiresTimestamp,
		adminAccountId,
		escapedReason
	);

	if (!SQL_FastQuery(g_BansDB, "BEGIN IMMEDIATE TRANSACTION"))
	{
		char error[256];
		SQL_GetError(g_BansDB, error, sizeof(error));
		g_Log.Debug(CVLogMask_SQL, "SQLite", "Error starting SQLite transaction for AccountID %d: %s", targetAccountId, error);
		return false;
	}

	bool hasError = false;
	char error[256];

	if (!SQL_FastQuery(g_BansDB, deactivateQuery))
	{
		SQL_GetError(g_BansDB, error, sizeof(error));
		g_Log.Debug(CVLogMask_SQL, "SQLite", "Error deactivating previous SQLite bans for AccountID %d: %s", targetAccountId, error);
		hasError = true;
	}

	if (!hasError && !SQL_FastQuery(g_BansDB, insertQuery))
	{
		SQL_GetError(g_BansDB, error, sizeof(error));
		g_Log.Debug(CVLogMask_SQL, "SQLite", "Error inserting SQLite ban for AccountID %d: %s", targetAccountId, error);
		hasError = true;
	}

	if (hasError)
	{
		if (!SQL_FastQuery(g_BansDB, "ROLLBACK TRANSACTION"))
		{
			char rollbackError[256];
			SQL_GetError(g_BansDB, rollbackError, sizeof(rollbackError));
			g_Log.Debug(CVLogMask_SQL, "SQLite", "Error rolling back SQLite transaction for AccountID %d: %s", targetAccountId, rollbackError);
		}

		return false;
	}

	if (!SQL_FastQuery(g_BansDB, "COMMIT TRANSACTION"))
	{
		SQL_GetError(g_BansDB, error, sizeof(error));
		g_Log.Debug(CVLogMask_SQL, "SQLite", "Error committing SQLite transaction for AccountID %d: %s", targetAccountId, error);

		if (!SQL_FastQuery(g_BansDB, "ROLLBACK TRANSACTION"))
		{
			char rollbackError[256];
			SQL_GetError(g_BansDB, rollbackError, sizeof(rollbackError));
			g_Log.Debug(CVLogMask_SQL, "SQLite", "Error rolling back failed SQLite commit for AccountID %d: %s", targetAccountId, rollbackError);
		}

		return false;
	}

	g_Log.Debug(CVLogMask_SQL, "SQLite", "Inserted SQLite ban for AccountID %d (type=%d duration=%d)", targetAccountId, banType, durationMinutes);
	return true;
}

static bool CVB_ExecuteSQLiteRemoveBan(int targetAccountId, int &affectedRows)
{
	affectedRows = 0;

	if (g_BansDB == null)
		return false;

	char query[512];
	FormatEx(
		query,
		sizeof(query),
		"UPDATE %s SET is_active = 0 WHERE account_id = %d AND is_active = 1 AND (expires_timestamp = 0 OR expires_timestamp > %d)",
		TABLE_BANS,
		targetAccountId,
		GetTime()
	);

	if (!SQL_FastQuery(g_BansDB, query))
	{
		char error[256];
		SQL_GetError(g_BansDB, error, sizeof(error));
		g_Log.Debug(CVLogMask_SQL, "SQLite", "Error removing SQLite ban for AccountID %d: %s", targetAccountId, error);
		return false;
	}

	affectedRows = SQL_GetAffectedRows(g_BansDB);
	return true;
}

static void CVB_FinalizeQueuedBanSuccess(
	int adminUserId,
	int adminAccountId,
	ReplySource replySource,
	int targetAccountId,
	int requestedTargetClient,
	int banType,
	int durationMinutes,
	const char[] targetDisplay,
	const char[] reason
)
{
	int admin;
	bool canReply = CVB_TryResolveCommandIssuer(adminUserId, admin);

	char adminSteamId2[MAX_AUTHID_LENGTH];
	if (adminAccountId > 0)
		AccountIDToSteamID2(adminAccountId, adminSteamId2, sizeof(adminSteamId2));
	else
		strcopy(adminSteamId2, sizeof(adminSteamId2), "CONSOLE");

	int liveTarget;
	bool targetOnline = CVB_TryResolveLiveTarget(requestedTargetClient, targetAccountId, liveTarget);
	int createdTimestamp = GetTime();
	int expiresTimestamp = CVB_GetExpirationTimestamp(durationMinutes);

	PlayerRestrictionInfo restrictionInfo;
	restrictionInfo.Reset(targetAccountId);
	restrictionInfo.RestrictionMask = banType;
	restrictionInfo.CreatedTimestamp = createdTimestamp;
	restrictionInfo.DurationMinutes = durationMinutes;
	restrictionInfo.ExpiresTimestamp = expiresTimestamp;
	restrictionInfo.AdminAccountId = adminAccountId;
	restrictionInfo.SetReason(reason);
	restrictionInfo.DbSource = CVB_GetActiveDatabase();
	if (targetOnline)
		PublishLocalRestriction(liveTarget, restrictionInfo);
	g_Log.Debug(CVLogMask_Cache, "Cache", "Restriction cache updated after persist for AccountID %d (type=%d duration=%d expires=%d)", targetAccountId, banType, durationMinutes, expiresTimestamp);

	char liveTargetDisplay[MAX_NAME_LENGTH];
	strcopy(liveTargetDisplay, sizeof(liveTargetDisplay), targetDisplay);
	if (targetOnline)
		GetClientName(liveTarget, liveTargetDisplay, sizeof(liveTargetDisplay));

	char banTypes[192], durationText[96];
	if (canReply)
	{
		GetRestrictedVoteTypes(banType, banTypes, sizeof(banTypes), admin);
		FormatDurationLocalized(admin, durationMinutes, durationText, sizeof(durationText));
		CVB_ReplyToCommandWithSource(admin, replySource, "%t %t", "Tag", "RestrictionApplied", liveTargetDisplay, banTypes, durationText);
	}

	g_Log.Normal("Restrict",
		"Applied vote restriction to AccountID %d (type=%d duration=%d adminAccountID=%d target=%s)",
		targetAccountId,
		banType,
		durationMinutes,
		adminAccountId,
		liveTargetDisplay
	);

	if (targetOnline)
	{
		GetRestrictedVoteTypes(banType, banTypes, sizeof(banTypes), liveTarget);
		FormatDurationLocalized(liveTarget, durationMinutes, durationText, sizeof(durationText));
		if (admin > 0 && IsValidClient(admin))
			NotifyPlayerRestrictionApplied(liveTarget, admin, "", banTypes, durationText, durationMinutes);
		else
			NotifyPlayerRestrictionApplied(liveTarget, SERVER_INDEX, adminSteamId2, banTypes, durationText, durationMinutes);

		FireOnPlayerRestricted(liveTarget, banType, durationMinutes, admin, reason);
	}

	g_Log.Debug(CVLogMask_Core, "Core",
		"Restriction persisted for AccountID %d (type=%d duration=%d adminUserId=%d liveTarget=%d)",
		targetAccountId,
		banType,
		durationMinutes,
		adminUserId,
		targetOnline ? liveTarget : 0
	);
}

static void CVB_FinalizeQueuedBanFailure(
	int adminUserId,
	ReplySource replySource,
	int targetAccountId,
	int banType,
	int durationMinutes,
	const char[] error
)
{
	int admin;
	if (CVB_TryResolveCommandIssuer(adminUserId, admin))
		CVB_ReplyDatabaseErrorWithSource(admin, replySource);

	g_Log.Normal("BanFailed",
		"Failed to apply vote restriction to AccountID %d (type=%d duration=%d adminUserId=%d error=%s)",
		targetAccountId,
		banType,
		durationMinutes,
		adminUserId,
		error
	);
	g_Log.Debug(CVLogMask_SQL, "SQL",
		"Restriction persist failed for AccountID %d (type=%d duration=%d adminUserId=%d): %s",
		targetAccountId,
		banType,
		durationMinutes,
		adminUserId,
		error
	);
}

static void CVB_FinalizeQueuedRemoveSuccess(
	int adminUserId,
	ReplySource replySource,
	int targetAccountId,
	int requestedTargetClient,
	const char[] targetDisplay,
	bool hadBan
)
{
	int admin;
	bool canReply = CVB_TryResolveCommandIssuer(adminUserId, admin);

	if (!hadBan)
	{
		if (canReply)
			CVB_ReplyToCommandWithSource(admin, replySource, "%t %t", "Tag", "NoRestrictionFound");

		g_Log.Debug(CVLogMask_SQL, "SQL", "No active restriction found for AccountID %d", targetAccountId);
		return;
	}

	int liveTarget;
	bool targetOnline = CVB_TryResolveLiveTarget(requestedTargetClient, targetAccountId, liveTarget);

	PlayerRestrictionInfo restrictionInfo;
	restrictionInfo.Reset(targetAccountId);
	restrictionInfo.DbSource = CVB_GetActiveDatabase();
	if (targetOnline)
		PublishLocalRestriction(liveTarget, restrictionInfo);
	g_Log.Debug(CVLogMask_Cache, "Cache", "Restriction cache cleared after unrestrict for AccountID %d", targetAccountId);

	if (targetOnline)
	{
		CPrintToChat(liveTarget, "%t %t", "Tag", "YourRestrictionRemoved");
	}

	char liveTargetDisplay[MAX_NAME_LENGTH];
	strcopy(liveTargetDisplay, sizeof(liveTargetDisplay), targetDisplay);
	if (targetOnline)
		GetClientName(liveTarget, liveTargetDisplay, sizeof(liveTargetDisplay));

	if (canReply)
		CVB_ReplyToCommandWithSource(admin, replySource, "%t %t", "Tag", "RestrictionRemovedSuccess", liveTargetDisplay);

	g_Log.Normal("Unrestrict",
		"Removed vote restriction for AccountID %d (target=%s)",
		targetAccountId,
		liveTargetDisplay
	);

	g_Log.Debug(CVLogMask_SQL, "SQL", "Restriction removed successfully for AccountID %d", targetAccountId);
}

static void CVB_FinalizeQueuedRemoveFailure(
	int adminUserId,
	ReplySource replySource,
	int targetAccountId,
	const char[] error
)
{
	int admin;
	if (CVB_TryResolveCommandIssuer(adminUserId, admin))
		CVB_ReplyDatabaseErrorWithSource(admin, replySource);

	g_Log.Normal("UnbanFailed",
		"Failed to remove vote restriction for AccountID %d (adminUserId=%d error=%s)",
		targetAccountId,
		adminUserId,
		error
	);
	g_Log.Debug(CVLogMask_SQL, "SQL", "Remove restriction failed for AccountID %d: %s", targetAccountId, error);
}

bool CVB_QueueAddBan(int admin, int targetAccountId, int requestedTargetClient, int banType, int durationMinutes, const char[] targetDisplay, const char[] reasonText, ReplySource replySource)
{
	SourceDB activeDb = CVB_GetActiveDatabase();
	if (activeDb == SourceDB_Unknown)
	{
		CVB_ReplyDatabaseErrorWithSource(admin, replySource);
		return false;
	}

	int adminAccountId;
	char adminSteamId2[MAX_AUTHID_LENGTH];
	if (!GetAdminInfo(admin, adminAccountId, adminSteamId2, sizeof(adminSteamId2)))
	{
		CReplyToCommand(admin, "%t %t", "Tag", "ErrorGettingAdminInfo");
		return false;
	}

	char normalizedReason[256];
	NormalizeBanReason(reasonText, normalizedReason, sizeof(normalizedReason));

	if (activeDb == SourceDB_SQLite)
	{
		if (!CVB_ExecuteSQLiteAddBan(targetAccountId, banType, durationMinutes, adminAccountId, normalizedReason))
		{
			CVB_ReplyDatabaseErrorWithSource(admin, replySource);
			return false;
		}

		CVB_FinalizeQueuedBanSuccess(CVB_GetCommandIssuerUserId(admin), adminAccountId, replySource, targetAccountId, requestedTargetClient, banType, durationMinutes, targetDisplay, normalizedReason);
		return true;
	}

	if (g_BansDB == null)
	{
		CVB_ReplyDatabaseErrorWithSource(admin, replySource);
		return false;
	}

	int currentTime = GetTime();
	int expiresTimestamp = CVB_GetExpirationTimestamp(durationMinutes);
	int activeUntilTimestamp = (expiresTimestamp == 0) ? CVB_ACTIVE_UNTIL_PERMANENT : expiresTimestamp;

	char escapedReason[512];
	char targetSteamID64[STEAMID64_EXACT_LENGTH + 1];
	char adminSteamID64[STEAMID64_EXACT_LENGTH + 1];
	if (!g_BansDB.Escape(normalizedReason, escapedReason, sizeof(escapedReason)))
	{
		CVB_ReplyDatabaseErrorWithSource(admin, replySource);
		return false;
	}

	if (!SteamIDTools_AccountIDToSteamID64(targetAccountId, targetSteamID64, sizeof(targetSteamID64)))
	{
		LogError("Failed to derive target SteamID64 for AccountID %d", targetAccountId);
		CVB_ReplyDatabaseErrorWithSource(admin, replySource);
		return false;
	}

	bool hasAdminSteamID64 = false;
	if (adminAccountId > 0)
		hasAdminSteamID64 = SteamIDTools_AccountIDToSteamID64(adminAccountId, adminSteamID64, sizeof(adminSteamID64));

	char deactivateQuery[256];
	FormatEx(
		deactivateQuery,
		sizeof(deactivateQuery),
		"UPDATE %s SET is_active = 0 WHERE account_id = %d AND is_active = 1",
		TABLE_BANS,
		targetAccountId
	);

	char insertQuery[MAX_QUERY_LENGTH];
	// Only digits produced by SteamIDTools or the SQL literal NULL enter this field.
	FormatEx(insertQuery, sizeof(insertQuery),
		"INSERT INTO %s (account_id, steamid64, ban_type, created_timestamp, duration_minutes, expires_timestamp, "
		... "active_until_timestamp, admin_account_id, admin_steamid64, reason, is_active) "
		... "VALUES (%d, '%s', %d, %d, %d, %d, %d, %d, %s, '%s', 1)",
		TABLE_BANS, targetAccountId, targetSteamID64, banType, currentTime, durationMinutes,
		expiresTimestamp, activeUntilTimestamp, adminAccountId, hasAdminSteamID64 ? adminSteamID64 : "NULL", escapedReason);

	DataPack context = CVB_CreateAddBanContextPack(
		CVB_GetCommandIssuerUserId(admin),
		adminAccountId,
		replySource,
		targetAccountId,
		requestedTargetClient,
		banType,
		durationMinutes,
		targetDisplay,
		normalizedReason
	);

	Transaction txn = SQL_CreateTransaction();
	txn.AddQuery(deactivateQuery);
	txn.AddQuery(insertQuery);

	g_Log.Debug(CVLogMask_SQL, "SQL", "Queue add ban deactivate query: %s", deactivateQuery);
	g_Log.Debug(CVLogMask_SQL, "SQL", "Queue add ban insert query: %s", insertQuery);
	SQL_ExecuteTransaction(g_BansDB, txn, CVB_OnAddBanTxnSuccess, CVB_OnAddBanTxnFailure, context, DBPrio_High);
	return true;
}

bool CVB_QueueRemoveBan(int admin, int targetAccountId, int requestedTargetClient, const char[] targetDisplay, ReplySource replySource)
{
	SourceDB activeDb = CVB_GetActiveDatabase();
	if (activeDb == SourceDB_Unknown)
	{
		CVB_ReplyDatabaseErrorWithSource(admin, replySource);
		return false;
	}

	if (activeDb == SourceDB_SQLite)
	{
		int affectedRows;
		if (!CVB_ExecuteSQLiteRemoveBan(targetAccountId, affectedRows))
		{
			CVB_ReplyDatabaseErrorWithSource(admin, replySource);
			return false;
		}

		CVB_FinalizeQueuedRemoveSuccess(CVB_GetCommandIssuerUserId(admin), replySource, targetAccountId, requestedTargetClient, targetDisplay, affectedRows > 0);
		return true;
	}

	if (g_BansDB == null)
	{
		CVB_ReplyDatabaseErrorWithSource(admin, replySource);
		return false;
	}

	char query[MAX_QUERY_LENGTH];
	FormatEx(
		query,
		sizeof(query),
		"UPDATE %s SET is_active = 0 WHERE account_id = %d AND is_active = 1 AND active_until_timestamp > %d",
		TABLE_BANS,
		targetAccountId,
		GetTime()
	);

	DataPack context = CVB_CreateRemoveBanContextPack(
		CVB_GetCommandIssuerUserId(admin),
		replySource,
		targetAccountId,
		requestedTargetClient,
		targetDisplay
	);

	g_Log.Debug(CVLogMask_SQL, "SQL", "Queue remove ban query: %s", query);
	SQL_TQuery(g_BansDB, CVB_OnRemoveBanCompleted, query, context, DBPrio_High);
	return true;
}

public void CVB_OnAddBanTxnSuccess(Database db, any data, int numQueries, DBResultSet[] results, any[] queryData)
{
	DataPack context = view_as<DataPack>(data);

	CVBAddRestrictionContext addContext;
	CVB_ReadAddBanContext(context, addContext);
	delete context;

	g_Log.Debug(CVLogMask_SQL, "SQL",
		"Restriction inserted successfully for AccountID %d (type=%d duration=%d queries=%d)",
		addContext.TargetAccountId,
		addContext.RestrictionMask,
		addContext.DurationMinutes,
		numQueries
	);

	CVB_FinalizeQueuedBanSuccess(
		addContext.AdminUserId,
		addContext.AdminAccountId,
		addContext.ReplySource,
		addContext.TargetAccountId,
		addContext.RequestedTargetClient,
		addContext.RestrictionMask,
		addContext.DurationMinutes,
		addContext.TargetDisplay,
		addContext.Reason
	);
}

public void CVB_OnAddBanTxnFailure(Database db, any data, int numQueries, const char[] error, int failIndex, any[] queryData)
{
	DataPack context = view_as<DataPack>(data);

	CVBAddRestrictionContext addContext;
	CVB_ReadAddBanContext(context, addContext);
	delete context;

	g_Log.Debug(CVLogMask_SQL, "SQL",
		"Insert ban transaction failed for AccountID %d (type=%d duration=%d failIndex=%d numQueries=%d): %s",
		addContext.TargetAccountId,
		addContext.RestrictionMask,
		addContext.DurationMinutes,
		failIndex,
		numQueries,
		error
	);

	CVB_FinalizeQueuedBanFailure(
		addContext.AdminUserId,
		addContext.ReplySource,
		addContext.TargetAccountId,
		addContext.RestrictionMask,
		addContext.DurationMinutes,
		error
	);
}

public void CVB_OnRemoveBanCompleted(Database db, DBResultSet results, const char[] error, any data)
{
	DataPack context = view_as<DataPack>(data);

	CVBRemoveBanContext removeContext;
	CVB_ReadRemoveBanContext(context, removeContext);
	delete context;

	if (results == null)
	{
		CVB_FinalizeQueuedRemoveFailure(removeContext.AdminUserId, removeContext.ReplySource, removeContext.TargetAccountId, error);
		return;
	}

	CVB_FinalizeQueuedRemoveSuccess(
		removeContext.AdminUserId,
		removeContext.ReplySource,
		removeContext.TargetAccountId,
		removeContext.RequestedTargetClient,
		removeContext.TargetDisplay,
		results.AffectedRows > 0
	);
}

bool ApplyBanToPlayer(int admin, int target, int banType, int durationMinutes, const char[] reason)
{
	char targetName[MAX_NAME_LENGTH];
	GetClientName(target, targetName, sizeof(targetName));

	return CVB_QueueAddBan(admin, GetSteamAccountID(target), target, banType, durationMinutes, targetName, reason, GetCmdReplySource());
}

bool ApplyUnbanToPlayer(int admin, int target)
{
	char targetName[MAX_NAME_LENGTH];
	GetClientName(target, targetName, sizeof(targetName));

	return CVB_QueueRemoveBan(admin, GetSteamAccountID(target), target, targetName, GetCmdReplySource());
}
