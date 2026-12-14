enum struct VoteContext
{
	int id;
	int requestId;
	int controller;
	int issueIndex;
	int callerUserId;
	int callerAccountId;
	int targetUserId;
	int targetAccountId;
	int team;
	int engineReason;
	TypeVotes type;
	char argument[128];
	int yes;
	int no;
	int eligible;
	bool closed;
}

enum VoteNoticeType
{
	VoteNotice_Request,
	VoteNotice_Started,
	VoteNotice_Ballot,
	VoteNotice_Ended
}

enum struct VoteNotice
{
	VoteNoticeType type;
	int id;
	int linkedId;
	int result;
	int voterUserId;
	int voterAccountId;
	int yes;
	int no;
	int eligible;
}

ArrayList g_Requests, g_Votes, g_Notices, g_InitialBallots;
ArrayStack g_CastCalls;
GlobalForward g_RequestPost, g_Started, g_Ballot, g_Ended;
int g_NextId = 1;
int g_PendingRequestId;
bool g_DispatchQueued;
bool g_Dispatching, g_DeliveringNotice;
VoteNotice g_CurrentNotice;

bool IsLiveVoteClient(int client)
{
	return client >= 1 && client <= MaxClients && IsClientInGame(client);
}

int CaptureVoteAccountId(int client)
{
	return IsLiveVoteClient(client) && !IsFakeClient(client) ? GetSteamAccountID(client) : 0;
}

int ResolveVoteClient(int userId, int accountId)
{
	int client = GetClientOfUserId(userId);
	return IsLiveVoteClient(client) && CaptureVoteAccountId(client) == accountId ? client : 0;
}

TypeVotes ReadVoteKind(const char[] name)
{
	static const char names[][] = {
		"ChangeDifficulty", "RestartGame", "Kick", "ChangeMission",
		"ReturnToLobby", "ChangeChapter", "ChangeAllTalk"
	};
	for (int i = 0; i < sizeof(names); i++)
	{
		if (StrEqual(name, names[i], false))
			return view_as<TypeVotes>(i);
	}
	return TypeVotes_Size;
}

void FillVoteContext(VoteContext context, int controller, int client, TypeVotes type, const char[] argument)
{
	context.controller = EntIndexToEntRef(controller);
	context.issueIndex = -1;
	context.callerUserId = IsLiveVoteClient(client) ? GetClientUserId(client) : 0;
	context.callerAccountId = CaptureVoteAccountId(client);
	context.team = -2;
	context.engineReason = -1;
	context.type = type;
	context.yes = -1;
	context.no = -1;
	context.eligible = -1;
	strcopy(context.argument, sizeof(context.argument), argument);

	if (type == Kick)
	{
		int target = GetClientOfUserId(StringToInt(argument));
		context.targetUserId = IsLiveVoteClient(target) ? GetClientUserId(target) : 0;
		context.targetAccountId = CaptureVoteAccountId(target);
	}
}

int VoteProperty(int controller, const char[] name, int fallback = -1)
{
	return controller != INVALID_ENT_REFERENCE && IsValidEntity(controller) && HasEntProp(controller, Prop_Send, name)
		? GetEntProp(controller, Prop_Send, name) : fallback;
}

int VoteTeam(int controller)
{
	int team = VoteProperty(controller, "m_onlyTeamToVote", -2);
	return team == 255 ? -1 : team;
}

void UpdateTally(VoteContext context, int controller)
{
	if (context.issueIndex < 0 || VoteProperty(controller, "m_activeIssueIndex") != context.issueIndex)
		return;
	context.yes = VoteProperty(controller, "m_votesYes");
	context.no = VoteProperty(controller, "m_votesNo");
	context.eligible = VoteProperty(controller, "m_potentialVotes");
}

int FindControllerVote(int reference)
{
	VoteContext vote;
	for (int i = g_Votes.Length - 1; i >= 0; i--)
	{
		g_Votes.GetArray(i, vote, sizeof(vote));
		if (vote.controller == reference && !vote.closed)
			return i;
	}
	return -1;
}

void QueueVoteNotice(VoteNotice notice)
{
	g_Notices.PushArray(notice, sizeof(notice));
	if (!g_DispatchQueued && !g_Dispatching)
	{
		g_DispatchQueued = true;
		RequestFrame(DispatchVoteNotices);
	}
}

void QueueRequestResult(int requestId, L4D2VoteRequestResult result, int voteId = 0)
{
	VoteNotice notice;
	notice.type = VoteNotice_Request;
	notice.id = requestId;
	notice.result = view_as<int>(result);
	notice.linkedId = voteId;
	QueueVoteNotice(notice);
}

void QueueVoteState(VoteNoticeType type, VoteContext context, L4D2VoteResult result = L4D2Vote_Unknown)
{
	VoteNotice notice;
	notice.type = type;
	notice.id = context.id;
	notice.linkedId = context.requestId;
	notice.result = view_as<int>(result);
	notice.yes = context.yes;
	notice.no = context.no;
	notice.eligible = context.eligible;
	QueueVoteNotice(notice);
}

void CloseVote(int index, VoteContext vote, L4D2VoteResult result)
{
	if (vote.closed)
		return;
	UpdateTally(vote, vote.controller);
	vote.closed = true;
	g_Votes.SetArray(index, vote, sizeof(vote));
	QueueVoteState(VoteNotice_Ended, vote, result);
}

public void DispatchVoteNotices(any unused)
{
	if (g_Dispatching)
		return;
	g_DispatchQueued = false;
	g_Dispatching = true;
	g_DeliveringNotice = true;
	for (int i = 0; i < g_Notices.Length; i++)
	{
		g_Notices.GetArray(i, g_CurrentNotice, sizeof(g_CurrentNotice));
		int id = g_CurrentNotice.id;
		switch (g_CurrentNotice.type)
		{
			case VoteNotice_Request:
			{
				Call_StartForward(g_RequestPost);
				Call_PushCell(id);
				Call_PushCell(g_CurrentNotice.result);
				Call_PushCell(g_CurrentNotice.linkedId);
				Call_Finish();
				g_Requests.Erase(g_Requests.FindValue(id));
			}
			case VoteNotice_Started:
			{
				Call_StartForward(g_Started);
				Call_PushCell(id);
				Call_PushCell(g_CurrentNotice.linkedId);
				Call_Finish();
			}
			case VoteNotice_Ballot:
			{
				Call_StartForward(g_Ballot);
				Call_PushCell(id);
				Call_PushCell(ResolveVoteClient(g_CurrentNotice.voterUserId, g_CurrentNotice.voterAccountId));
				Call_PushCell(g_CurrentNotice.voterAccountId);
				Call_PushCell(g_CurrentNotice.result);
				Call_Finish();
			}
			case VoteNotice_Ended:
			{
				Call_StartForward(g_Ended);
				Call_PushCell(id);
				Call_PushCell(g_CurrentNotice.result);
				Call_PushCell(g_CurrentNotice.yes);
				Call_PushCell(g_CurrentNotice.no);
				Call_PushCell(g_CurrentNotice.eligible);
				Call_Finish();
				g_Votes.Erase(g_Votes.FindValue(id));
			}
		}
	}
	g_Notices.Clear();
	g_DeliveringNotice = false;
	g_Dispatching = false;
}

bool ShouldVetoRequest(int requestId)
{
	Handle plugins = GetPluginIterator();
	bool veto = false;
	g_Dispatching = true;
	while (MorePlugins(plugins))
	{
		Handle consumer = ReadPlugin(plugins);
		if (GetPluginStatus(consumer) != Plugin_Running || consumer == GetMyHandle())
			continue;
		Function callback = GetFunctionByName(consumer, "L4D2Votes_OnRequest_Pre");
		if (callback == INVALID_FUNCTION)
			continue;
		Action action = Plugin_Continue;
		Call_StartFunction(consumer, callback);
		Call_PushCell(requestId);
		int error = Call_Finish(action);
		if (error != SP_ERROR_NONE)
		{
			char filename[PLATFORM_MAX_PATH];
			GetPluginFilename(consumer, filename, sizeof(filename));
			LogError("[Call Vote Core] Pre callback failed in %s (error %d)", filename, error);
		}
		if (error != SP_ERROR_NONE || action >= Plugin_Handled)
		{
			veto = true;
			break;
		}
	}
	g_Dispatching = false;
	delete plugins;
	return veto;
}

bool ReadVoteContext(ArrayList source, int id, VoteContext context)
{
	int index = source.FindValue(id);
	if (index < 0)
		return false;
	source.GetArray(index, context, sizeof(context));
	return true;
}

public any Native_GetRequest(Handle plugin, int numParams)
{
	VoteContext request;
	if (!ReadVoteContext(g_Requests, GetNativeCell(1), request))
		return false;
	SetNativeCellRef(2, ResolveVoteClient(request.callerUserId, request.callerAccountId));
	SetNativeCellRef(3, request.callerAccountId);
	SetNativeCellRef(4, request.type);
	SetNativeCellRef(5, ResolveVoteClient(request.targetUserId, request.targetAccountId));
	SetNativeCellRef(6, request.targetAccountId);
	SetNativeString(7, request.argument, GetNativeCell(8), true);
	SetNativeCellRef(9, request.engineReason);
	return true;
}

public any Native_GetVote(Handle plugin, int numParams)
{
	VoteContext vote;
	if (!ReadVoteContext(g_Votes, GetNativeCell(1), vote))
		return false;
	SetNativeCellRef(2, vote.requestId);
	SetNativeCellRef(3, ResolveVoteClient(vote.callerUserId, vote.callerAccountId));
	SetNativeCellRef(4, vote.callerAccountId);
	SetNativeCellRef(5, vote.type);
	SetNativeCellRef(6, ResolveVoteClient(vote.targetUserId, vote.targetAccountId));
	SetNativeCellRef(7, vote.targetAccountId);
	SetNativeString(8, vote.argument, GetNativeCell(9), true);
	SetNativeCellRef(10, vote.team);
	return true;
}

public any Native_GetTally(Handle plugin, int numParams)
{
	VoteContext vote;
	if (!ReadVoteContext(g_Votes, GetNativeCell(1), vote))
		return false;
	bool dispatchTally = g_DeliveringNotice && g_CurrentNotice.type != VoteNotice_Request && g_CurrentNotice.id == vote.id;
	SetNativeCellRef(2, dispatchTally ? g_CurrentNotice.yes : vote.yes);
	SetNativeCellRef(3, dispatchTally ? g_CurrentNotice.no : vote.no);
	SetNativeCellRef(4, dispatchTally ? g_CurrentNotice.eligible : vote.eligible);
	return true;
}

public any Native_FindNextActiveVote(Handle plugin, int numParams)
{
	int id = GetNativeCell(1);
	VoteContext vote;
	for (int i = 0; i < g_Votes.Length; i++)
	{
		g_Votes.GetArray(i, vote, sizeof(vote));
		if (vote.id > id && !vote.closed)
			return vote.id;
	}
	return 0;
}
