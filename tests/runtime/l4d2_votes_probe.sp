#include <sourcemod>
#include <sdktools>
#include <dhooks>

#pragma semicolon 1
#pragma newdecls required

#define PROBE_GAMEDATA "l4d2_votes_probe.games"

public Plugin myinfo =
{
	name = "L4D2 Votes Engine Probe",
	author = "AoC-Gamers",
	description = "Trace L4D2 vote controller calls and their observable signals",
	version = "0.1.0"
};

static const char g_HookKeys[][] =
{
	"VoteProbe_TryCreateVote",
	"VoteProbe_TryCastVote",
	"VoteProbe_SendVoteFailedMessage",
	"VoteProbe_CancelCurrentVote",
	"VoteProbe_ResetData"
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

DynamicDetour g_Detours[sizeof(g_HookKeys)];
DHookCallback g_PreCallbacks[sizeof(g_HookKeys)];
DHookCallback g_PostCallbacks[sizeof(g_HookKeys)];
bool g_PreEnabled[sizeof(g_HookKeys)];
bool g_PostEnabled[sizeof(g_HookKeys)];
int g_Sequence;

public void OnPluginStart()
{
	if (GetEngineVersion() != Engine_Left4Dead2 || !IsDedicatedServer())
	{
		SetFailState("[L4D2 Votes Probe] A dedicated Left 4 Dead 2 server is required");
		return;
	}

	GameData config = new GameData(PROBE_GAMEDATA);
	if (config == null)
	{
		SetFailState("[L4D2 Votes Probe] Could not load %s.txt", PROBE_GAMEDATA);
		return;
	}

	char profile[64];
	if (!config.GetKeyValue("VoteProbe_Profile", profile, sizeof(profile)))
	{
		delete config;
		SetFailState("[L4D2 Votes Probe] %s.txt CRC server: no verified Linux x86 profile matched", PROBE_GAMEDATA);
		return;
	}

	for (int i = 0; i < sizeof(g_Detours); i++)
	{
		g_Detours[i] = DynamicDetour.FromConf(config, g_HookKeys[i]);
		if (g_Detours[i] == null)
		{
			delete config;
			RemoveDetours();
			SetFailState("[L4D2 Votes Probe] %s.txt Functions '%s' [server, %s]: could not resolve detour",
				PROBE_GAMEDATA, g_HookKeys[i], profile);
			return;
		}
	}
	delete config;

	g_PreCallbacks[0] = CreatePre;
	g_PreCallbacks[1] = CastPre;
	g_PreCallbacks[2] = RejectedPre;
	g_PreCallbacks[3] = CancelPre;
	g_PreCallbacks[4] = ResetPre;
	g_PostCallbacks[0] = CreatePost;
	g_PostCallbacks[1] = CastPost;
	g_PostCallbacks[2] = INVALID_FUNCTION;
	g_PostCallbacks[3] = INVALID_FUNCTION;
	g_PostCallbacks[4] = ResetPost;

	for (int i = 0; i < sizeof(g_Detours); i++)
	{
		g_PreEnabled[i] = g_Detours[i].Enable(Hook_Pre, g_PreCallbacks[i]);
		if (!g_PreEnabled[i])
		{
			FailEnable(i, "pre", profile);
			return;
		}

		if (g_PostCallbacks[i] == INVALID_FUNCTION)
			continue;
		g_PostEnabled[i] = g_Detours[i].Enable(Hook_Post, g_PostCallbacks[i]);
		if (!g_PostEnabled[i])
		{
			FailEnable(i, "post", profile);
			return;
		}
	}

	for (int i = 0; i < sizeof(g_EventNames); i++)
	{
		if (!HookEventEx(g_EventNames[i], TraceEvent, EventHookMode_Post))
			PrintToServer("[L4D2 Votes Probe] event unavailable: %s", g_EventNames[i]);
	}
	for (int i = 0; i < sizeof(g_MessageNames); i++)
	{
		UserMsg id = GetUserMessageId(g_MessageNames[i]);
		if (id != INVALID_MESSAGE_ID)
			HookUserMessage(id, TraceMessage);
		else
			PrintToServer("[L4D2 Votes Probe] usermessage unavailable: %s", g_MessageNames[i]);
	}
	PrintToServer("[L4D2 Votes Probe] profile=%s hooks=%d", profile, sizeof(g_Detours));
}

static void FailEnable(int index, const char[] phase, const char[] profile)
{
	RemoveDetours();
	SetFailState("[L4D2 Votes Probe] %s.txt Functions '%s' [server, %s]: could not enable %s hook",
		PROBE_GAMEDATA, g_HookKeys[index], profile, phase);
}

public void OnPluginEnd()
{
	RemoveDetours();
}

static void RemoveDetours()
{
	for (int i = sizeof(g_Detours) - 1; i >= 0; i--)
	{
		if (g_PostEnabled[i])
		{
			if (!g_Detours[i].Disable(Hook_Post, g_PostCallbacks[i]))
				LogError("[L4D2 Votes Probe] could not remove post hook: %s", g_HookKeys[i]);
			g_PostEnabled[i] = false;
		}
		if (g_PreEnabled[i])
		{
			if (!g_Detours[i].Disable(Hook_Pre, g_PreCallbacks[i]))
				LogError("[L4D2 Votes Probe] could not remove pre hook: %s", g_HookKeys[i]);
			g_PreEnabled[i] = false;
		}
		delete g_Detours[i];
	}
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
	PrintToServer("[L4D2 Votes Probe] seq=%d tick=%d source=event signal=%s team=%d voter=%d yes=%d no=%d eligible=%d",
		++g_Sequence, GetGameTickCount(), name, event.GetInt("team", -1), event.GetInt("entityid", 0),
		event.GetInt("yesVotes", -1), event.GetInt("noVotes", -1), event.GetInt("potentialVotes", -1));
}

static Action TraceMessage(UserMsg id, BfRead message, const int[] recipients, int count, bool reliable, bool init)
{
	char name[32];
	if (GetUserMessageName(id, name, sizeof(name)))
	{
		int firstByte = message.BytesLeft > 0 ? message.ReadByte() : -1;
		PrintToServer("[L4D2 Votes Probe] seq=%d tick=%d source=usermessage signal=%s first_byte=%d recipients=%d",
			++g_Sequence, GetGameTickCount(), name, firstByte, count);
	}
	return Plugin_Continue;
}

static void TraceSignal(const char[] kind, const char[] name)
{
	PrintToServer("[L4D2 Votes Probe] seq=%d tick=%d source=%s signal=%s",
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
	PrintToServer("[L4D2 Votes Probe] seq=%d tick=%d source=controller phase=%s ref=%d client=%d code=%d issue=%d team=%d yes=%d no=%d eligible=%d",
		++g_Sequence, GetGameTickCount(), phase, ref, client, code, issue, team, yes, no, eligible);
}

static int ReadControllerProp(int controller, const char[] prop)
{
	return HasEntProp(controller, Prop_Send, prop) ? GetEntProp(controller, Prop_Send, prop) : -1;
}
