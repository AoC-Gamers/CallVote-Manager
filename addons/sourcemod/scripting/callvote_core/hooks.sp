static const char g_VoteHookKeys[][] = {
	"L4D2Votes_TryCreateVote", "L4D2Votes_TryCastVote", "L4D2Votes_SendVoteFailedMessage",
	"L4D2Votes_CancelCurrentVote", "L4D2Votes_ResetData", "L4D2Votes_VoteControllerThink"
};

DynamicDetour g_VoteDetours[sizeof(g_VoteHookKeys)];
DHookCallback g_VotePreCallbacks[sizeof(g_VoteHookKeys)];
DHookCallback g_VotePostCallbacks[sizeof(g_VoteHookKeys)];
bool g_VotePreEnabled[sizeof(g_VoteHookKeys)], g_VotePostEnabled[sizeof(g_VoteHookKeys)];
int g_ThinkingController = INVALID_ENT_REFERENCE;
UserMsg g_VotePass, g_VoteFail, g_VoteStartMessage;

bool ReadVoteProfile(GameData config, char[] profile, int profileLen, char[] error, int errorLen)
{
	if (config == null || !config.GetKeyValue("L4D2Votes_Profile", profile, profileLen))
	{
		FormatEx(error, errorLen, "[Call Vote Core] %s.txt CRC server: no verified Linux x86 profile matched", VOTE_GAMEDATA);
		return false;
	}

	for (int i = 0; i < sizeof(g_VoteHookKeys); i++)
	{
		if (config.GetMemSig(g_VoteHookKeys[i]) == Address_Null)
		{
			FormatEx(error, errorLen, "[Call Vote Core] %s.txt Signatures '%s' [server, %s]: unresolved",
				VOTE_GAMEDATA, g_VoteHookKeys[i], profile);
			return false;
		}
	}
	return true;
}

void InstallVoteHooks(GameData config, const char[] profile)
{
	g_VotePass = GetUserMessageId("VotePass");
	g_VoteFail = GetUserMessageId("VoteFail");
	g_VoteStartMessage = GetUserMessageId("VoteStart");
	if (g_VotePass == INVALID_MESSAGE_ID || g_VoteFail == INVALID_MESSAGE_ID || g_VoteStartMessage == INVALID_MESSAGE_ID)
	{
		SetFailState("[Call Vote Core] Required vote usermessage unavailable");
		return;
	}

	for (int i = 0; i < sizeof(g_VoteDetours); i++)
	{
		g_VoteDetours[i] = DynamicDetour.FromConf(config, g_VoteHookKeys[i]);
		if (g_VoteDetours[i] == null)
		{
			RemoveVoteDetours();
			SetFailState("[Call Vote Core] %s.txt Functions '%s' [server, %s]: invalid detour",
				VOTE_GAMEDATA, g_VoteHookKeys[i], profile);
			return;
		}
	}

	g_VotePreCallbacks[0] = RequestPre;
	g_VotePreCallbacks[1] = BallotPre;
	g_VotePreCallbacks[2] = RequestRejected;
	g_VotePreCallbacks[3] = CancelVotePre;
	g_VotePreCallbacks[4] = ResetVotePre;
	g_VotePreCallbacks[5] = ThinkPre;
	g_VotePostCallbacks[0] = RequestPost;
	g_VotePostCallbacks[1] = BallotPost;
	g_VotePostCallbacks[2] = INVALID_FUNCTION;
	g_VotePostCallbacks[3] = INVALID_FUNCTION;
	g_VotePostCallbacks[4] = INVALID_FUNCTION;
	g_VotePostCallbacks[5] = ThinkPost;

	for (int i = 0; i < sizeof(g_VoteDetours); i++)
	{
		g_VotePreEnabled[i] = g_VoteDetours[i].Enable(Hook_Pre, g_VotePreCallbacks[i]);
		g_VotePostEnabled[i] = g_VotePreEnabled[i] && g_VotePostCallbacks[i] != INVALID_FUNCTION
			&& g_VoteDetours[i].Enable(Hook_Post, g_VotePostCallbacks[i]);
		if (!g_VotePreEnabled[i] || (g_VotePostCallbacks[i] != INVALID_FUNCTION && !g_VotePostEnabled[i]))
		{
			RemoveVoteDetours();
			SetFailState("[Call Vote Core] %s.txt Functions '%s' [server, %s]: could not enable detour",
				VOTE_GAMEDATA, g_VoteHookKeys[i], profile);
			return;
		}
	}
	HookUserMessage(g_VotePass, ObserveVoteResult);
	HookUserMessage(g_VoteFail, ObserveVoteResult);
	HookUserMessage(g_VoteStartMessage, ObserveGameStart);
	LogMessage("[Call Vote Core] Hook profile %s installed", profile);
}

void RemoveVoteDetours()
{
	for (int i = sizeof(g_VoteDetours) - 1; i >= 0; i--)
	{
		if (g_VotePostEnabled[i])
		{
			if (!g_VoteDetours[i].Disable(Hook_Post, g_VotePostCallbacks[i]))
				LogError("[Call Vote Core] Could not remove post hook: %s", g_VoteHookKeys[i]);
			g_VotePostEnabled[i] = false;
		}
		if (g_VotePreEnabled[i])
		{
			if (!g_VoteDetours[i].Disable(Hook_Pre, g_VotePreCallbacks[i]))
				LogError("[Call Vote Core] Could not remove pre hook: %s", g_VoteHookKeys[i]);
			g_VotePreEnabled[i] = false;
		}
		delete g_VoteDetours[i];
	}
}

static MRESReturn RequestPre(int controller, DHookReturn result, DHookParam params)
{
	if (g_Dispatching)
	{
		result.Value = false;
		return MRES_Supercede;
	}

	if (!g_Enable.BoolValue)
		return MRES_Ignored;

	char kind[32], argument[128];
	if (!params.IsNull(2))
		params.GetString(2, kind, sizeof(kind));
	if (!params.IsNull(3))
		params.GetString(3, argument, sizeof(argument));

	VoteContext request;
	request.id = g_NextId++;
	FillVoteContext(request, controller, params.Get(1), ReadVoteKind(kind), argument);
	g_Requests.PushArray(request, sizeof(request));
	g_PendingRequestId = request.id;
	g_InitialBallots.Clear();
	if (!ShouldVetoRequest(request.id))
		return MRES_Ignored;

	g_PendingRequestId = 0;
	QueueRequestResult(request.id, L4D2VoteRequest_BlockedByPlugin);
	result.Value = false;
	return MRES_Supercede;
}

static MRESReturn RequestPost(int controller, DHookReturn result, DHookParam params)
{
	VoteContext request;
	if (g_Dispatching || !ReadVoteContext(g_Requests, g_PendingRequestId, request))
		return MRES_Ignored;
	g_PendingRequestId = 0;

	if (!result.Value)
	{
		QueueRequestResult(request.id, L4D2VoteRequest_RejectedByGame);
		return MRES_Ignored;
	}
	int issueIndex = VoteProperty(controller, "m_activeIssueIndex");
	if (issueIndex < 0)
	{
		QueueRequestResult(request.id, L4D2VoteRequest_Unconfirmed);
		return MRES_Ignored;
	}
	VoteContext vote;
	vote = request;
	vote.id = g_NextId++;
	vote.requestId = request.id;
	vote.issueIndex = issueIndex;
	vote.team = VoteTeam(controller);
	UpdateTally(vote, controller);
	g_Votes.PushArray(vote, sizeof(vote));
	QueueRequestResult(request.id, L4D2VoteRequest_Accepted, vote.id);
	QueueVoteState(VoteNotice_Started, vote);

	VoteNotice ballot;
	for (int i = 0; i < g_InitialBallots.Length; i++)
	{
		g_InitialBallots.GetArray(i, ballot, sizeof(ballot));
		ballot.id = vote.id;
		QueueVoteNotice(ballot);
	}
	g_InitialBallots.Clear();
	return MRES_Ignored;
}

static MRESReturn RequestRejected(int controller, DHookParam params)
{
	int index = g_Requests.FindValue(g_PendingRequestId);
	if (index >= 0)
	{
		VoteContext request;
		g_Requests.GetArray(index, request, sizeof(request));
		if (request.controller == EntIndexToEntRef(controller))
		{
			request.engineReason = params.Get(2);
			g_Requests.SetArray(index, request, sizeof(request));
		}
	}
	return MRES_Ignored;
}

static MRESReturn BallotPre(int controller, DHookReturn result, DHookParam params)
{
	VoteNotice ballot;
	ballot.type = VoteNotice_Ballot;
	int client = params.Get(1);
	ballot.voterUserId = IsLiveVoteClient(client) ? GetClientUserId(client) : 0;
	ballot.voterAccountId = CaptureVoteAccountId(client);
	char choice[12];
	if (!params.IsNull(2))
		params.GetString(2, choice, sizeof(choice));
	ballot.result = view_as<int>(StrEqual(choice, "Yes", false) ? L4D2VoteChoice_Yes : L4D2VoteChoice_No);
	g_CastCalls.PushArray(ballot, sizeof(ballot));
	return MRES_Ignored;
}

static MRESReturn BallotPost(int controller, DHookReturn result, DHookParam params)
{
	if (g_CastCalls.Empty)
		return MRES_Ignored;
	VoteNotice ballot;
	g_CastCalls.PopArray(ballot, sizeof(ballot));
	if (result.Value != 0)
		return MRES_Ignored;
	int reference = EntIndexToEntRef(controller);
	int index = FindControllerVote(reference);
	if (index >= 0)
	{
		VoteContext vote;
		g_Votes.GetArray(index, vote, sizeof(vote));
		UpdateTally(vote, controller);
		g_Votes.SetArray(index, vote, sizeof(vote));
		ballot.id = vote.id;
		ballot.yes = vote.yes;
		ballot.no = vote.no;
		ballot.eligible = vote.eligible;
		QueueVoteNotice(ballot);
	}
	else if (g_PendingRequestId != 0)
	{
		ballot.yes = VoteProperty(controller, "m_votesYes");
		ballot.no = VoteProperty(controller, "m_votesNo");
		ballot.eligible = VoteProperty(controller, "m_potentialVotes");
		g_InitialBallots.PushArray(ballot, sizeof(ballot));
	}
	return MRES_Ignored;
}

static Action ObserveGameStart(UserMsg id, BfRead message, const int[] recipients, int count, bool reliable, bool init)
{
	if (!g_Enable.BoolValue || g_PendingRequestId != 0 || message.BytesLeft < 2)
		return Plugin_Continue;
	int team = message.ReadByte();
	if (team == 255)
		team = -1;
	int client = message.ReadByte();
	int controller = -1, matchingController = -1;
	while ((controller = FindEntityByClassname(controller, "vote_controller")) != -1)
	{
		if (VoteProperty(controller, "m_activeIssueIndex") < 0 || VoteTeam(controller) != team)
			continue;
		if (matchingController != -1)
			return Plugin_Continue;
		matchingController = controller;
	}
	if (matchingController == -1 || FindControllerVote(EntIndexToEntRef(matchingController)) >= 0)
		return Plugin_Continue;

	VoteContext vote;
	vote.id = g_NextId++;
	FillVoteContext(vote, matchingController, client, TypeVotes_Size, "");
	vote.issueIndex = VoteProperty(matchingController, "m_activeIssueIndex");
	vote.team = team;
	UpdateTally(vote, matchingController);
	g_Votes.PushArray(vote, sizeof(vote));
	QueueVoteState(VoteNotice_Started, vote);
	return Plugin_Continue;
}

static MRESReturn ThinkPre(int controller)
{
	g_ThinkingController = EntIndexToEntRef(controller);
	return MRES_Ignored;
}

static MRESReturn ThinkPost(int controller)
{
	g_ThinkingController = INVALID_ENT_REFERENCE;
	return MRES_Ignored;
}

static Action ObserveVoteResult(UserMsg id, BfRead message, const int[] recipients, int count, bool reliable, bool init)
{
	if (g_ThinkingController != INVALID_ENT_REFERENCE)
		CloseControllerVote(g_ThinkingController, id == g_VotePass ? L4D2Vote_Passed : L4D2Vote_Failed);
	return Plugin_Continue;
}

static MRESReturn CancelVotePre(int controller)
{
	CloseControllerVote(EntIndexToEntRef(controller), L4D2Vote_Cancelled);
	return MRES_Ignored;
}

static MRESReturn ResetVotePre(int controller)
{
	CloseControllerVote(EntIndexToEntRef(controller), L4D2Vote_Unknown);
	return MRES_Ignored;
}

static void CloseControllerVote(int reference, L4D2VoteResult result)
{
	int index = FindControllerVote(reference);
	if (index < 0)
		return;
	VoteContext vote;
	g_Votes.GetArray(index, vote, sizeof(vote));
	CloseVote(index, vote, result);
}
