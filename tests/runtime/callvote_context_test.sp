// SPDX-License-Identifier: GPL-3.0-only
// Load manually on an empty, isolated cooperative server with only Core enabled.
#include <sourcemod>
#include <sdktools>
#include <callvote_core>

#pragma semicolon 1
#pragma newdecls required

int g_Voter, g_Blocked, g_Request, g_Vote;
bool g_VetoConfirmed;

public void OnPluginStart()
{
	if (!LibraryExists(CALLVOTE_CORE_LIBRARY) || FindConVar("sm_callvote_core_enable") == null)
		SetFailState("Call Vote Core library or enable ConVar is unavailable");
	CreateTimer(0.4, TryVotes, _, TIMER_FLAG_NO_MAPCHANGE);
}

public Action TryVotes(Handle timer)
{
	if (GetClientCount(false) != 0)
		SetFailState("This test requires an empty server");

	g_Voter = CreateFakeClient("VoteAPIFixture");
	if (!g_Voter)
		SetFailState("Failed to create the test client");
	ChangeClientTeam(g_Voter, 2);
	FakeClientCommand(g_Voter, "callvote ChangeDifficulty Hard");
	FakeClientCommand(g_Voter, "callvote ChangeDifficulty Hard");
	FakeClientCommand(g_Voter, "Vote Yes");
	return Plugin_Stop;
}

public Action CallVoteCore_OnRequest_Pre(int requestId)
{
	CallVoteCoreRequest request;
	request.caller = -1;
	if (CallVoteCore_GetRequest(requestId, request, sizeof(request) - 1)
		|| CallVoteCore_GetRequest(requestId, request, sizeof(request) + 1) || request.caller != -1)
		SetFailState("Invalid request size accepted or output overwritten");
	if (!CallVoteCore_GetRequest(requestId, request) || request.caller != g_Voter
		|| request.type != ChangeDifficulty || !StrEqual(request.argument, "Hard", false))
		SetFailState("Wrong request context");

	if (!g_Blocked)
	{
		g_Blocked = requestId;
		return Plugin_Handled;
	}
	g_Request = requestId;
	return Plugin_Continue;
}

public void CallVoteCore_OnRequest_Post(int requestId, CallVoteCoreRequestResult result, int voteId)
{
	CallVoteCoreRequest request;
	if (!CallVoteCore_GetRequest(requestId, request) || request.caller != g_Voter)
		SetFailState("Request unavailable in post");
	if (requestId == g_Blocked)
		g_VetoConfirmed = result == CallVoteCoreRequest_BlockedByPlugin && voteId == 0;
	else if (requestId == g_Request && result == CallVoteCoreRequest_Accepted)
		g_Vote = voteId;
	else
		SetFailState("Unexpected request result");
}

public void CallVoteCore_OnStarted_Post(int voteId, int requestId)
{
	CallVoteCoreInfo vote;
	vote.requestId = -1;
	if (CallVoteCore_GetVote(voteId, vote, sizeof(vote) - 1)
		|| CallVoteCore_GetVote(voteId, vote, sizeof(vote) + 1) || vote.requestId != -1)
		SetFailState("Invalid vote size accepted or output overwritten");
	if (!g_VetoConfirmed || voteId != g_Vote || requestId != g_Request || !CallVoteCore_GetVote(voteId, vote)
		|| vote.requestId != requestId || vote.caller != g_Voter || vote.type != ChangeDifficulty
		|| !StrEqual(vote.argument, "Hard", false))
		SetFailState("Wrong vote context or missing veto");
}

public void CallVoteCore_OnEnded_Post(int voteId, CallVoteCoreResult result, int yes, int no, int eligible)
{
	CallVoteCoreInfo vote;
	if (voteId != g_Vote || result != CallVoteCore_Passed || yes != 1 || no != 0
		|| !CallVoteCore_GetVote(voteId, vote) || vote.requestId != g_Request)
		SetFailState("Unexpected vote result or expired context");
	RequestFrame(CheckExpired);
}

public void CheckExpired(any unused)
{
	CallVoteCoreRequest request;
	CallVoteCoreInfo vote;
	request.caller = -1;
	vote.caller = -1;
	if (CallVoteCore_GetRequest(g_Request, request) || CallVoteCore_GetVote(g_Vote, vote)
		|| request.caller != -1 || vote.caller != -1)
		SetFailState("Expired ID accepted or output overwritten");
	PrintToServer("CALLVOTE_CONTEXT_PASS veto=%d request=%d vote=%d", g_Blocked, g_Request, g_Vote);
}
