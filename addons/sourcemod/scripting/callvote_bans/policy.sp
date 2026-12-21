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

bool CVB_MatchesClientIdentity(int client, int accountId)
{
	return IsValidClient(client) && GetSteamAccountID(client) == accountId;
}

static Action CVB_VetoVote(int sessionId, const CallVoteCoreRequest request, bool validationFailed, PlayerRestrictionInfo info)
{
	CVBVoteBlockState pending;
	pending.sessionId = sessionId;
	pending.callerSerial = CVB_MatchesClientIdentity(request.caller, request.callerAccountId) ? GetClientSerial(request.caller) : 0;
	pending.callerAccountId = request.callerAccountId;
	pending.targetSerial = CVB_MatchesClientIdentity(request.target, request.targetAccountId) ? GetClientSerial(request.target) : 0;
	pending.validationFailed = validationFailed;
	pending.info = info;
	g_VoteBlocks.PushArray(pending, sizeof(pending));
	return Plugin_Handled;
}

public Action CallVoteCore_OnRequest_Pre(int sessionId)
{
	if (!g_cvarEnable.BoolValue)
		return Plugin_Continue;

	CallVoteCoreRequest request;
	if (!CallVoteCore_GetRequest(sessionId, request))
		return Plugin_Continue;

	VoteType voteFlag = GetVoteFlag(request.type);
	if (voteFlag == VOTE_NONE)
		return Plugin_Continue;

	PlayerRestrictionInfo info;
	info.Reset(request.callerAccountId);
	if (request.callerAccountId == 0 || !CVB_MatchesClientIdentity(request.caller, request.callerAccountId))
		return CVB_VetoVote(sessionId, request, true, info);

	CVBLookupStatus status = CVB_LoadRestrictionInfo(request.caller, request.callerAccountId, info);
	g_Log.Debug(CVLogMask_Core, "Core", "PreStart session=%d callerAccountId=%d type=%d status=%d mask=%d argument=%s",
		sessionId, request.callerAccountId, request.type, status, info.RestrictionMask, request.argument);

	if (status == CVBLookup_Error)
		return CVB_VetoVote(sessionId, request, true, info);
	if (status == CVBLookup_Found && (info.RestrictionMask & view_as<int>(voteFlag)))
		return CVB_VetoVote(sessionId, request, false, info);
	return Plugin_Continue;
}

public void CallVoteCore_OnRequest_Post(int sessionId, CallVoteCoreRequestResult result, int voteId)
{
	int index = g_VoteBlocks.FindValue(sessionId);
	if (index < 0)
		return;

	CVBVoteBlockState pending;
	g_VoteBlocks.GetArray(index, pending, sizeof(pending));
	g_VoteBlocks.Erase(index);
	if (!g_cvarEnable.BoolValue || result != CallVoteCoreRequest_BlockedByPlugin)
		return;

	CallVoteCoreRequest request;
	if (!CallVoteCore_GetRequest(sessionId, request) || pending.callerAccountId != request.callerAccountId)
		return;

	int liveCaller = GetClientFromSerial(pending.callerSerial);
	int liveTarget = GetClientFromSerial(pending.targetSerial);
	if (!CVB_MatchesClientIdentity(liveTarget, request.targetAccountId))
		liveTarget = 0;
	if (!CVB_MatchesClientIdentity(liveCaller, request.callerAccountId))
		liveCaller = 0;

	if (liveCaller > 0)
	{
		if (pending.validationFailed)
			ShowVoteBlockedValidationMessage(liveCaller);
		else
			ShowVoteBlockedMessage(liveCaller, request.type, pending.info);
	}
	g_Log.Normal("VoteBlocked", "session=%d callerAccountId=%d targetAccountId=%d type=%d validationFailed=%d mask=%d argument=%s",
		sessionId, request.callerAccountId, request.targetAccountId, request.type, pending.validationFailed, pending.info.RestrictionMask, request.argument);
	if (g_gfBlocked != null)
	{
		Call_StartForward(g_gfBlocked);
		Call_PushCell(liveCaller);
		Call_PushCell(view_as<int>(request.type));
		Call_PushCell(liveTarget);
		Call_PushCell(pending.validationFailed ? 0 : pending.info.RestrictionMask);
		Call_Finish();
	}
}

public void OnMapEnd()
{
	g_bConfigsExecuted = false;
	CVB_ClearVoteBlock();
	InvalidateRestrictionSnapshots();
	CVBAdminMenu_ResetAllStates();
}

void CVB_OnEnableChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	#pragma unused convar
	#pragma unused oldValue
	#pragma unused newValue
	CVB_ClearVoteBlock();
	InvalidateRestrictionSnapshots();
	CVBAdminMenu_ResetAllStates();
	if (g_bConfigsExecuted && g_cvarEnable.BoolValue)
	{
		InitDatabase();
		QueueRestrictionRefresh();
	}
}
