// SPDX-License-Identifier: GPL-3.0-only
/**
 * @file callvote_core.inc
 * @brief Request policies and vote notifications from Call Vote Core.
 *
 * Request and vote IDs are local to the running provider. Copy any data
 * needed after the corresponding final callback. Client indices are resolved
 * at lookup or dispatch time. Account IDs retain all 32 bits.
 *
 * @author lechuga
 */

#if defined _callvote_core_included
	#endinput
#endif
#define _callvote_core_included

#include <callvote_stock>

/** Library name for LibraryExists() and library change callbacks. */
#define L4D2VOTES_LIBRARY "l4d2_votes"

/** Outcome of a request to start a vote. */
enum L4D2VoteRequestResult
{
	L4D2VoteRequest_Accepted,        /**< The controller confirmed an active vote. */
	L4D2VoteRequest_RejectedByGame,  /**< The game rejected the request. */
	L4D2VoteRequest_BlockedByPlugin, /**< A policy callback vetoed the request or failed. */
	L4D2VoteRequest_Unconfirmed      /**< The game returned success without an active issue. */
}

/** Reason an observed vote ended. */
enum L4D2VoteResult
{
	L4D2Vote_Passed,      /**< The game reported a successful vote. */
	L4D2Vote_Failed,      /**< The game reported a failed vote. */
	L4D2Vote_Cancelled,   /**< The controller cancelled the vote. */
	L4D2Vote_Interrupted, /**< The map ended while the vote was active. */
	L4D2Vote_Unknown      /**< No definitive result was observed. */
}

/** Ballot accepted by the game. */
enum L4D2VoteChoice
{
	L4D2VoteChoice_No,
	L4D2VoteChoice_Yes
}

/**
 * Called before the game processes a vote request.
 *
 * Use L4D2Votes_GetRequest() to inspect the request. The first veto or
 * callback error stops further policy callbacks for this request.
 *
 * @param requestId     ID of the pending request.
 * @return              Plugin_Continue to allow processing, or Plugin_Handled
 *                      or Plugin_Stop to veto the request.
 */
forward Action L4D2Votes_OnRequest_Pre(int requestId);

/**
 * Called once when a request has been resolved.
 *
 * @note This is the last opportunity to call L4D2Votes_GetRequest() for this ID.
 *
 * @param requestId     ID passed to L4D2Votes_OnRequest_Pre().
 * @param result        Outcome of the request.
 * @param voteId        Confirmed vote ID for L4D2VoteRequest_Accepted, otherwise 0.
 */
forward void L4D2Votes_OnRequest_Post(int requestId, L4D2VoteRequestResult result, int voteId);

/**
 * Called when a vote starts, before any ballot notifications for that vote.
 *
 * @param voteId        ID of the confirmed vote.
 * @param requestId     Originating request ID, or 0 if no request was observed.
 */
forward void L4D2Votes_OnStarted_Post(int voteId, int requestId);

/**
 * Called after the game accepts a ballot, including the caller's initial
 * ballot if the controller records one.
 *
 * @param voteId        ID of the vote receiving the ballot.
 * @param client        Voter's client index, or 0 if no longer available.
 * @param accountId     Captured Steam account ID, or 0 if unavailable.
 * @param choice        Ballot accepted by the game.
 */
forward void L4D2Votes_OnBallot_Post(int voteId, int client, int accountId, L4D2VoteChoice choice);

/**
 * Called once when a started vote ends.
 *
 * @note The vote context expires after this forward returns.
 *
 * @param voteId        ID of the vote that ended.
 * @param result        Reason the vote ended.
 * @param yes           Final yes count, or -1 if unknown.
 * @param no            Final no count, or -1 if unknown.
 * @param eligible      Number of eligible voters, or -1 if unknown.
 */
forward void L4D2Votes_OnEnded_Post(int voteId, L4D2VoteResult result, int yes, int no, int eligible);

/**
 * Retrieves a request from OnRequest_Pre through OnRequest_Post.
 *
 * @param requestId       Request ID to look up.
 * @param caller          Receives the caller's client index, or 0 if unavailable.
 * @param callerAccountId Receives the caller's Steam account ID, or 0 if unknown.
 * @param type            Receives the vote type, or TypeVotes_Size if unrecognized.
 * @param target          Receives the target's client index, or 0 if unavailable.
 * @param targetAccountId Receives the target's Steam account ID, or 0 if unknown.
 * @param argument        Buffer for the vote argument.
 * @param argumentLen     Buffer size in bytes, including the null terminator.
 * @param engineReason    Receives the game's rejection reason, or -1 if unavailable.
 * @return                True on success, false if the request is unknown or expired.
 */
native bool L4D2Votes_GetRequest(int requestId, int &caller, int &callerAccountId, TypeVotes &type,
	int &target, int &targetAccountId, char[] argument, int argumentLen, int &engineReason);

/**
 * Retrieves a vote from the first notification carrying its ID through
 * L4D2Votes_OnEnded_Post().
 *
 * @param voteId          Vote ID to look up.
 * @param requestId       Receives the original request ID, or 0 if none was observed.
 * @param caller          Receives the caller's client index, or 0 if unavailable.
 * @param callerAccountId Receives the caller's Steam account ID, or 0 if unknown.
 * @param type            Receives the vote type, or TypeVotes_Size if unrecognized.
 * @param target          Receives the target's client index, or 0 if unavailable.
 * @param targetAccountId Receives the target's Steam account ID, or 0 if unknown.
 * @param argument        Buffer for the vote argument.
 * @param argumentLen     Buffer size in bytes, including the null terminator.
 * @param team            Receives the voting team, -1 for all teams or -2 if unknown.
 * @return                True on success, false if the vote is unknown or expired.
 */
native bool L4D2Votes_GetVote(int voteId, int &requestId, int &caller, int &callerAccountId, TypeVotes &type,
	int &target, int &targetAccountId, char[] argument, int argumentLen, int &team);

/**
 * Retrieves the tally captured for the current start, ballot or end
 * notification. Other calls return the most recent tally for that vote.
 *
 * @param voteId        Vote ID to look up.
 * @param yes           Receives the yes count, or -1 if unknown.
 * @param no            Receives the no count, or -1 if unknown.
 * @param eligible      Receives the number of eligible voters, or -1 if unknown.
 * @return              True on success, false if the vote is unknown or expired.
 */
native bool L4D2Votes_GetTally(int voteId, int &yes, int &no, int &eligible);

/**
 * Enumerates active votes in ascending ID order.
 *
 * @param afterVoteId   Previous vote ID, or 0 to begin enumeration.
 * @return              Next active vote ID, or 0 when no more votes remain.
 */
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
