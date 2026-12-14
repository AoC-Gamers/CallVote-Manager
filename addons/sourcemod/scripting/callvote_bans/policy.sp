#if defined _cvb_policy_included
	#endinput
#endif
#define _cvb_policy_included

// Only the pending veto belongs here; the Core owns the voting lifecycle.
enum struct CVBVoteBlockState
{
	int sessionId;
	int callerSerial;
	int callerAccountId;
	int targetSerial;
	bool validationFailed;
	PlayerRestrictionInfo info;
}

ArrayList g_VoteBlocks;

void CVB_ClearVoteBlock()
{
	g_VoteBlocks.Clear();
}

static bool CVB_MatchesClientIdentity(int client, int accountId)
{
	return IsValidClient(client) && GetSteamAccountID(client) == accountId;
}

static Action CVB_VetoVote(int sessionId, int client, int callerAccountId, int target, int targetAccountId,
	bool validationFailed, PlayerRestrictionInfo info)
{
	CVBVoteBlockState pending;
	pending.sessionId = sessionId;
	pending.callerSerial = CVB_MatchesClientIdentity(client, callerAccountId) ? GetClientSerial(client) : 0;
	pending.callerAccountId = callerAccountId;
	pending.targetSerial = CVB_MatchesClientIdentity(target, targetAccountId) ? GetClientSerial(target) : 0;
	pending.validationFailed = validationFailed;
	pending.info = info;
	g_VoteBlocks.PushArray(pending, sizeof(pending));
	return Plugin_Handled;
}

public Action L4D2Votes_OnRequest_Pre(int sessionId)
{
	if (!g_cvarEnable.BoolValue)
		return Plugin_Continue;

	int client, callerAccountId, target, targetAccountId, reason;
	TypeVotes voteType;
	char argument[128];
	if (!L4D2Votes_GetRequest(sessionId, client, callerAccountId, voteType, target, targetAccountId,
		argument, sizeof(argument), reason))
		return Plugin_Continue;

	VoteType voteFlag = GetVoteFlag(voteType);
	if (voteFlag == VOTE_NONE)
		return Plugin_Continue;

	PlayerRestrictionInfo info;
	info.Reset(callerAccountId);
	if (callerAccountId == 0 || !CVB_MatchesClientIdentity(client, callerAccountId))
		return CVB_VetoVote(sessionId, client, callerAccountId, target, targetAccountId,
			true, info);

	// Reuse active restrictions; otherwise validate once against the active backend.
	CVBLookupStatus status;
	if (CVB_GetActiveDatabase() == SourceDB_Unknown)
		status = CVBLookup_Error;
	else if (CVB_GetMemoryCache(info) && info.IsBanned())
		status = CVBLookup_Found;
	else
		status = CVB_LoadRestrictionInfo(info, true);
	SetClientLoadState(client, callerAccountId,
		status == CVBLookup_Error ? ClientBanLoad_Uninitialized : ClientBanLoad_Ready);
	CVBLog.Debug("PreStart session=%d callerAccountId=%d type=%d status=%d mask=%d argument=%s",
		sessionId, callerAccountId, voteType, status, info.RestrictionMask, argument);

	if (status == CVBLookup_Error)
		return CVB_VetoVote(sessionId, client, callerAccountId, target, targetAccountId,
			true, info);
	if (status == CVBLookup_Found && info.IsBanned() && (info.RestrictionMask & view_as<int>(voteFlag)))
		return CVB_VetoVote(sessionId, client, callerAccountId, target, targetAccountId,
			false, info);
	return Plugin_Continue;
}

public void L4D2Votes_OnRequest_Post(int sessionId, L4D2VoteRequestResult result, int voteId)
{
	int index = g_VoteBlocks.FindValue(sessionId);
	if (index < 0)
		return;

	CVBVoteBlockState pending;
	g_VoteBlocks.GetArray(index, pending, sizeof(pending));
	g_VoteBlocks.Erase(index);
	if (!g_cvarEnable.BoolValue || result != L4D2VoteRequest_BlockedByPlugin)
		return;

	int client, callerAccountId, target, targetAccountId, reason;
	TypeVotes voteType;
	char argument[128];
	if (!L4D2Votes_GetRequest(sessionId, client, callerAccountId, voteType, target, targetAccountId,
		argument, sizeof(argument), reason) || pending.callerAccountId != callerAccountId)
		return;

	int liveCaller = GetClientFromSerial(pending.callerSerial);
	int liveTarget = GetClientFromSerial(pending.targetSerial);
	if (!CVB_MatchesClientIdentity(liveTarget, targetAccountId))
		liveTarget = 0;
	if (!CVB_MatchesClientIdentity(liveCaller, callerAccountId))
		liveCaller = 0;

	if (liveCaller > 0)
	{
		if (pending.validationFailed)
			ShowVoteBlockedValidationMessage(liveCaller);
		else
			ShowVoteBlockedMessage(liveCaller, voteType, pending.info);
	}
	CVBLog.Event("VoteBlocked", "session=%d callerAccountId=%d targetAccountId=%d type=%d validationFailed=%d mask=%d argument=%s",
		sessionId, callerAccountId, targetAccountId, voteType, pending.validationFailed, pending.info.RestrictionMask, argument);
	if (g_gfBlocked != null)
	{
		Call_StartForward(g_gfBlocked);
		Call_PushCell(liveCaller);
		Call_PushCell(view_as<int>(voteType));
		Call_PushCell(liveTarget);
		Call_PushCell(pending.validationFailed ? 0 : pending.info.RestrictionMask);
		Call_Finish();
	}
}

public void OnMapEnd()
{
	CVB_ClearVoteBlock();
}

void CVB_OnEnableChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	#pragma unused convar
	#pragma unused oldValue
	#pragma unused newValue
	CVB_ClearVoteBlock();
}
