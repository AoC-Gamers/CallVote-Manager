#include <sourcemod>
#include <sdktools>
#include <dhooks>
#define CALLVOTE_CORE_PROVIDER
#include <callvote_core>

#pragma semicolon 1
#pragma newdecls required

#define VOTE_GAMEDATA "callvote_core.games"

public Plugin myinfo =
{
	name = "Call Vote Core",
	author = "AoC-gamers",
	description = "Lifecycle and policy API for L4D2 game votes",
	version = "2.0.0"
};

ConVar g_Enable;

#include "callvote_core/state.sp"
#include "callvote_core/detours.sp"
#include "callvote_core/hooks.sp"

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int maxlen)
{
	if (GetEngineVersion() != Engine_Left4Dead2 || !IsDedicatedServer())
	{
		strcopy(error, maxlen, "Call Vote Core requires a dedicated Left 4 Dead 2 server");
		return APLRes_Failure;
	}

	if (!ResolveVoteSignatures(error, maxlen))
		return APLRes_Failure;

	CreateNative("CallVoteCore_GetRequest", Native_GetRequest);
	CreateNative("CallVoteCore_GetVote", Native_GetVote);
	CreateNative("CallVoteCore_GetTally", Native_GetTally);
	CreateNative("CallVoteCore_FindNextActiveVote", Native_FindNextActiveVote);
	// Register during the first load pass so required consumers can bind in any file order.
	RegPluginLibrary(CALLVOTE_CORE_LIBRARY);
	return APLRes_Success;
}

public void OnPluginStart()
{
	g_Enable = CreateConVar("sm_callvote_core_enable", "1", "Enable Call Vote Core observations and policy callbacks", FCVAR_NONE, true, 0.0, true, 1.0);
	g_Requests = new ArrayList(sizeof(VoteContext));
	g_Votes = new ArrayList(sizeof(VoteContext));
	g_Notices = new ArrayList(sizeof(VoteNotice));
	g_InitialBallots = new ArrayList(sizeof(VoteNotice));
	g_CastCalls = new ArrayStack(sizeof(VoteNotice));
	g_Policies = new ArrayList(sizeof(VotePolicy));
	g_PolicyListeners = new GlobalForward("CallVoteCore_OnRequest_Pre", ET_Hook, Param_Cell);
	g_RequestPost = CreateGlobalForward("CallVoteCore_OnRequest_Post", ET_Ignore, Param_Cell, Param_Cell, Param_Cell);
	g_Started = CreateGlobalForward("CallVoteCore_OnStarted_Post", ET_Ignore, Param_Cell, Param_Cell);
	g_Ballot = CreateGlobalForward("CallVoteCore_OnBallot_Post", ET_Ignore, Param_Cell, Param_Cell, Param_Cell, Param_Cell);
	g_Ended = CreateGlobalForward("CallVoteCore_OnEnded_Post", ET_Ignore, Param_Cell, Param_Cell, Param_Cell, Param_Cell, Param_Cell);

	InstallVoteHooks();
}

public void OnPluginEnd()
{
	RemoveVoteDetours();
}

public void OnMapEnd()
{
	VoteContext vote;
	for (int i = 0; i < g_Votes.Length; i++)
	{
		g_Votes.GetArray(i, vote, sizeof(vote));
		CloseVote(i, vote, CallVoteCore_Interrupted);
	}
	DispatchVoteNotices(0);
}
