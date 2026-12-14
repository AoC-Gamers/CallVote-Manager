#if defined _l4d2_votes_included
	#endinput
#endif
#define _l4d2_votes_included

#include <callvote_stock>

#define L4D2VOTES_LIBRARY "l4d2_votes"

enum L4D2VoteRequestResult
{
	L4D2VoteRequest_Accepted,
	L4D2VoteRequest_RejectedByGame,
	L4D2VoteRequest_BlockedByPlugin,
	L4D2VoteRequest_Unconfirmed
}

enum L4D2VoteResult
{
	L4D2Vote_Passed,
	L4D2Vote_Failed,
	L4D2Vote_Cancelled,
	L4D2Vote_Interrupted,
	L4D2Vote_Unknown
}

enum L4D2VoteChoice
{
	L4D2VoteChoice_No,
	L4D2VoteChoice_Yes
}

/** Return Plugin_Handled or Plugin_Stop to veto the request. */
forward Action L4D2Votes_OnRequest_Pre(int requestId);
/** Exactly once per request delivered in _Pre. voteId is zero outside Accepted. */
forward void L4D2Votes_OnRequest_Post(int requestId, L4D2VoteRequestResult result, int voteId);
/** Before the first ballot. requestId can be zero for votes initiated by the game. */
forward void L4D2Votes_OnStarted_Post(int voteId, int requestId);
/** Only an engine-accepted ballot. Client indices are resolved at dispatch. */
forward void L4D2Votes_OnBallot_Post(int voteId, int client, int accountId, L4D2VoteChoice choice);
/** Exactly once per started vote. Unknown tally fields are -1. */
forward void L4D2Votes_OnEnded_Post(int voteId, L4D2VoteResult result, int yes, int no, int eligible);

/** Live through Request_Post. Engine reason is -1 when unavailable. */
native bool L4D2Votes_GetRequest(int requestId, int &caller, int &callerAccountId, TypeVotes &type,
	int &target, int &targetAccountId, char[] argument, int argumentLen, int &engineReason);
/** Live from the first forward with this vote ID through Ended_Post. */
native bool L4D2Votes_GetVote(int voteId, int &requestId, int &caller, int &callerAccountId, TypeVotes &type,
	int &target, int &targetAccountId, char[] argument, int argumentLen, int &team);
/** Tally at the dispatched vote observation, or latest known tally outside a forward. */
native bool L4D2Votes_GetTally(int voteId, int &yes, int &no, int &eligible);
/** Return the next active vote ID greater than afterVoteId, or zero. */
native int L4D2Votes_FindNextActiveVote(int afterVoteId = 0);

#if !defined L4D2_VOTES_PROVIDER
public SharedPlugin __pl_l4d2_votes =
{
	name = L4D2VOTES_LIBRARY,
	file = "callvote/callvote_core.smx",
#if defined REQUIRE_PLUGIN
	required = 1,
#else
	required = 0,
#endif
};

#if !defined REQUIRE_PLUGIN
public void __pl_l4d2_votes_SetNTVOptional()
{
	MarkNativeAsOptional("L4D2Votes_GetRequest");
	MarkNativeAsOptional("L4D2Votes_GetVote");
	MarkNativeAsOptional("L4D2Votes_GetTally");
	MarkNativeAsOptional("L4D2Votes_FindNextActiveVote");
}
#endif
#endif
