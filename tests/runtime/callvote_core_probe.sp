#include <sourcemod>
#include <sdktools>
#include <dhooks>

#pragma semicolon 1
#pragma newdecls required

#define VOTE_GAMEDATA "callvote_core_probe.games"
#include "callvote_core/detours.sp"

public Plugin myinfo =
{
	name = "Call Vote Core Engine Probe",
	author = "lechuga",
	description = "Trace L4D2 vote controller calls and their observable signals",
	version = "0.1.0"
};

static const char g_EventNames[][] =
{
	"vote_started", "vote_changed", "vote_cast_yes", "vote_cast_no",
	"vote_passed", "vote_failed", "vote_ended"
};

static const char g_MessageNames[][] =
{
	"VoteStart", "VoteRegistered", "VotePass", "VoteFail", "CallVoteFailed"
};

int g_Sequence;
bool g_TraceThink;

public void OnPluginStart()
{
	if (GetEngineVersion() != Engine_Left4Dead2 || !IsDedicatedServer())
	{
		SetFailState("[Call Vote Core Probe] A dedicated Left 4 Dead 2 server is required");
		return;
	}

	SetVoteCallbacks(VoteHook_Create, CreatePre, CreatePost);
	SetVoteCallbacks(VoteHook_Cast, CastPre, CastPost);
	SetVoteCallbacks(VoteHook_Rejected, RejectedPre);
	SetVoteCallbacks(VoteHook_Cancel, CancelPre);
	SetVoteCallbacks(VoteHook_Reset, ResetPre, ResetPost);
	SetVoteCallbacks(VoteHook_Think, ThinkPre, ThinkPost);

	char error[256];
	if (GetUserMessageType() != UM_BitBuf)
	{
		SetFailState("[Call Vote Core Probe] Expected BitBuf messages");
		return;
	}
	if (!ResolveVoteSignatures(error, sizeof(error)) || !EnableVoteDetours(error, sizeof(error)))
	{
		SetFailState("[Call Vote Core Probe] %s", error);
		return;
	}

	for (int i = 0; i < sizeof(g_EventNames); i++)
	{
		if (!HookEventEx(g_EventNames[i], TraceEvent, EventHookMode_Post))
			PrintToServer("[Call Vote Core Probe] event unavailable: %s", g_EventNames[i]);
	}
	for (int i = 0; i < sizeof(g_MessageNames); i++)
	{
		UserMsg id = GetUserMessageId(g_MessageNames[i]);
		if (id != INVALID_MESSAGE_ID)
			HookUserMessage(id, TraceMessage);
		else
			PrintToServer("[Call Vote Core Probe] usermessage unavailable: %s", g_MessageNames[i]);
	}
	PrintToServer("[Call Vote Core Probe] hooks=6");
}

public void OnPluginEnd()
{
	RemoveVoteDetours();
}

public void OnMapStart()
{
	TraceSignal("map", "start");
}

public void OnMapEnd()
{
	TraceSignal("map", "end");
}

static MRESReturn CreatePre(int controller, DHookReturn result, DHookParam params)
{
	TraceController("request.pre", controller, params.Get(1));
	return MRES_Ignored;
}

static MRESReturn CreatePost(int controller, DHookReturn result, DHookParam params)
{
	TraceController("request.post", controller, params.Get(1), result.Value);
	return MRES_Ignored;
}

static MRESReturn CastPre(int controller, DHookReturn result, DHookParam params)
{
	TraceController("ballot.pre", controller, params.Get(1));
	return MRES_Ignored;
}

static MRESReturn CastPost(int controller, DHookReturn result, DHookParam params)
{
	TraceController("ballot.post", controller, params.Get(1), result.Value);
	return MRES_Ignored;
}

static MRESReturn RejectedPre(int controller, DHookParam params)
{
	TraceController("request.rejected", controller, params.Get(1), params.Get(2));
	return MRES_Ignored;
}

static MRESReturn CancelPre(int controller)
{
	TraceController("cancel.pre", controller);
	return MRES_Ignored;
}

static MRESReturn ThinkPre(int controller)
{
	g_TraceThink = IsValidEntity(controller) && ReadControllerProp(controller, "m_activeIssueIndex") >= 0;
	if (g_TraceThink)
		TraceController("think.pre", controller);
	return MRES_Ignored;
}

static MRESReturn ThinkPost(int controller)
{
	if (g_TraceThink)
		TraceController("think.post", controller);
	return MRES_Ignored;
}

static MRESReturn ResetPre(int controller)
{
	TraceController("reset.pre", controller);
	return MRES_Ignored;
}

static MRESReturn ResetPost(int controller)
{
	TraceController("reset.post", controller);
	return MRES_Ignored;
}

static void TraceEvent(Event event, const char[] name, bool dontBroadcast)
{
	PrintToServer("[Call Vote Core Probe] seq=%d tick=%d source=event signal=%s team=%d voter=%d yes=%d no=%d eligible=%d",
		++g_Sequence, GetGameTickCount(), name, event.GetInt("team", -1), event.GetInt("entityid", 0),
		event.GetInt("yesVotes", -1), event.GetInt("noVotes", -1), event.GetInt("potentialVotes", -1));
}

static Action TraceMessage(UserMsg id, BfRead message, const int[] recipients, int count, bool reliable, bool init)
{
	char name[32];
	if (GetUserMessageName(id, name, sizeof(name)))
	{
		int firstByte = message.BytesLeft > 0 ? message.ReadByte() : -1;
		PrintToServer("[Call Vote Core Probe] seq=%d tick=%d source=usermessage signal=%s first_byte=%d recipients=%d",
			++g_Sequence, GetGameTickCount(), name, firstByte, count);
	}
	return Plugin_Continue;
}

static void TraceSignal(const char[] kind, const char[] name)
{
	PrintToServer("[Call Vote Core Probe] seq=%d tick=%d source=%s signal=%s",
		++g_Sequence, GetGameTickCount(), kind, name);
}

static void TraceController(const char[] phase, int controller, int client = 0, int code = -1)
{
	int ref = INVALID_ENT_REFERENCE;
	int issue = -1, team = -1, yes = -1, no = -1, eligible = -1;
	if (controller != INVALID_ENT_REFERENCE && IsValidEntity(controller))
	{
		ref = EntIndexToEntRef(controller);
		issue = ReadControllerProp(controller, "m_activeIssueIndex");
		team = ReadControllerProp(controller, "m_onlyTeamToVote");
		yes = ReadControllerProp(controller, "m_votesYes");
		no = ReadControllerProp(controller, "m_votesNo");
		eligible = ReadControllerProp(controller, "m_potentialVotes");
	}
	PrintToServer("[Call Vote Core Probe] seq=%d tick=%d source=controller phase=%s ref=%d client=%d code=%d issue=%d team=%d yes=%d no=%d eligible=%d",
		++g_Sequence, GetGameTickCount(), phase, ref, client, code, issue, team, yes, no, eligible);
}

static int ReadControllerProp(int controller, const char[] prop)
{
	return HasEntProp(controller, Prop_Send, prop) ? GetEntProp(controller, Prop_Send, prop) : -1;
}
