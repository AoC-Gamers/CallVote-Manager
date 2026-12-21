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
	char argument[CALLVOTE_CORE_ARGUMENT_LENGTH];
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
	if (!IsLiveVoteClient(client))
		return 0;
	return (IsFakeClient(client) ? 0 : GetSteamAccountID(client)) == accountId ? client : 0;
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

void QueueRequestResult(int requestId, CallVoteCoreRequestResult result, int voteId = 0)
{
	VoteNotice notice;
	notice.type = VoteNotice_Request;
	notice.id = requestId;
	notice.result = view_as<int>(result);
	notice.linkedId = voteId;
	QueueVoteNotice(notice);
}

void QueueVoteState(VoteNoticeType type, VoteContext context, CallVoteCoreResult result = CallVoteCore_Unknown)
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

void CloseVote(int index, VoteContext vote, CallVoteCoreResult result)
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

enum struct VotePolicy
{
	Handle plugin;
	Function callback;
}

ArrayList g_Policies;
GlobalForward g_PolicyListeners;
int g_ListenerCount = -1;

// The managed forward tracks registrations. Dispatch individually in plugin order
// because ET_Hook does not stop on Plugin_Handled or propagate callback errors.
void RefreshVotePolicies()
{
	int count = g_PolicyListeners.FunctionCount;
	if (count == g_ListenerCount)
		return;

	g_Policies.Clear();
	// Avoid reading past the last plugin with PluginIterator.Next() on SourceMod 1.12.
	Handle plugins = GetPluginIterator();
	while (MorePlugins(plugins))
	{
		VotePolicy policy;
		policy.plugin = ReadPlugin(plugins);
		if (policy.plugin == GetMyHandle())
			continue;
		PluginStatus status = GetPluginStatus(policy.plugin);
		if (status != Plugin_Running && status != Plugin_Paused)
			continue;
		policy.callback = GetFunctionByName(policy.plugin, "CallVoteCore_OnRequest_Pre");
		if (policy.callback != INVALID_FUNCTION)
			g_Policies.PushArray(policy, sizeof(policy));
	}
	delete plugins;
	g_ListenerCount = count;
}

// A replacement plugin can leave FunctionCount unchanged.
public void OnNotifyPluginUnloaded(Handle plugin)
{
	g_ListenerCount = -1;
}

public void OnPluginPauseChange(bool paused)
{
	g_ListenerCount = -1;
}

bool ShouldVetoRequest(int requestId)
{
	RefreshVotePolicies();
	bool veto = false;
	g_Dispatching = true;
	VotePolicy policy;
	for (int i = 0; i < g_Policies.Length; i++)
	{
		g_Policies.GetArray(i, policy, sizeof(policy));
		Handle consumer = policy.plugin;
		if (GetPluginStatus(consumer) != Plugin_Running)
			continue;
		Action action = Plugin_Continue;
		Call_StartFunction(consumer, policy.callback);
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
	if (numParams != 3 || GetNativeCell(3) != sizeof(CallVoteCoreRequest))
		return false;

	VoteContext context;
	if (!ReadVoteContext(g_Requests, GetNativeCell(1), context))
		return false;

	CallVoteCoreRequest request;
	request.caller = ResolveVoteClient(context.callerUserId, context.callerAccountId);
	request.callerAccountId = context.callerAccountId;
	request.type = context.type;
	request.target = ResolveVoteClient(context.targetUserId, context.targetAccountId);
	request.targetAccountId = context.targetAccountId;
	strcopy(request.argument, sizeof(request.argument), context.argument);
	request.engineReason = context.engineReason;
	return SetNativeArray(2, request, sizeof(request)) == SP_ERROR_NONE;
}

public any Native_GetVote(Handle plugin, int numParams)
{
	if (numParams != 3 || GetNativeCell(3) != sizeof(CallVoteCoreInfo))
		return false;

	VoteContext context;
	if (!ReadVoteContext(g_Votes, GetNativeCell(1), context))
		return false;

	CallVoteCoreInfo vote;
	vote.requestId = context.requestId;
	vote.caller = ResolveVoteClient(context.callerUserId, context.callerAccountId);
	vote.callerAccountId = context.callerAccountId;
	vote.type = context.type;
	vote.target = ResolveVoteClient(context.targetUserId, context.targetAccountId);
	vote.targetAccountId = context.targetAccountId;
	strcopy(vote.argument, sizeof(vote.argument), context.argument);
	vote.team = context.team;
	return SetNativeArray(2, vote, sizeof(vote)) == SP_ERROR_NONE;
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
