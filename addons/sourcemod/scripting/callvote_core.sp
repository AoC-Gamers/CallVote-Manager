#include <sourcemod>
#include <sdktools>
#include <dhooks>
#define L4D2_VOTES_PROVIDER
#include <callvote_core>

#pragma semicolon 1
#pragma newdecls required

#define VOTE_GAMEDATA "l4d2_votes.games"

public Plugin myinfo =
{
	name = "Call Vote Core",
	author = "lechuga",
	description = "Lifecycle and policy API for L4D2 game votes",
	version = "1.0.0"
};

ConVar g_Enable;
char g_VoteProfile[64];

#include "callvote_core/state.sp"
#include "callvote_core/hooks.sp"

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int maxlen)
{
	if (GetEngineVersion() != Engine_Left4Dead2 || !IsDedicatedServer())
	{
		strcopy(error, maxlen, "Call Vote Core requires a dedicated Left 4 Dead 2 server");
		return APLRes_Failure;
	}

	GameData profile = new GameData(VOTE_GAMEDATA);
	bool valid = ReadVoteProfile(profile, g_VoteProfile, sizeof(g_VoteProfile), error, maxlen);
	delete profile;
	if (!valid)
		return APLRes_Failure;

	CreateNative("L4D2Votes_GetRequest", Native_GetRequest);
	CreateNative("L4D2Votes_GetVote", Native_GetVote);
	CreateNative("L4D2Votes_GetTally", Native_GetTally);
	CreateNative("L4D2Votes_FindNextActiveVote", Native_FindNextActiveVote);
	// Register during the first load pass so required consumers can bind in any file order.
	RegPluginLibrary(L4D2VOTES_LIBRARY);
	return APLRes_Success;
}

public void OnPluginStart()
{
	g_Enable = CreateConVar("sm_l4d2_votes_enable", "1", "Enable new L4D2 vote observations and policy callbacks", FCVAR_NONE, true, 0.0, true, 1.0);
	g_Requests = new ArrayList(sizeof(VoteContext));
	g_Votes = new ArrayList(sizeof(VoteContext));
	g_Notices = new ArrayList(sizeof(VoteNotice));
	g_InitialBallots = new ArrayList(sizeof(VoteNotice));
	g_CastCalls = new ArrayStack(sizeof(VoteNotice));
	g_RequestPost = CreateGlobalForward("L4D2Votes_OnRequest_Post", ET_Ignore, Param_Cell, Param_Cell, Param_Cell);
	g_Started = CreateGlobalForward("L4D2Votes_OnStarted_Post", ET_Ignore, Param_Cell, Param_Cell);
	g_Ballot = CreateGlobalForward("L4D2Votes_OnBallot_Post", ET_Ignore, Param_Cell, Param_Cell, Param_Cell, Param_Cell);
	g_Ended = CreateGlobalForward("L4D2Votes_OnEnded_Post", ET_Ignore, Param_Cell, Param_Cell, Param_Cell, Param_Cell, Param_Cell);

	// DHooks registers its function parser after the first load pass.
	GameData config = new GameData(VOTE_GAMEDATA);
	InstallVoteHooks(config, g_VoteProfile);
	delete config;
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
		CloseVote(i, vote, L4D2Vote_Interrupted);
	}
	DispatchVoteNotices(0);
}
