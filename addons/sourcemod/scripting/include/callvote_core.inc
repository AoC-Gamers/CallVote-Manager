// SPDX-License-Identifier: GPL-3.0-only
/**
 * @file callvote_core.inc
 * @brief Request policies and vote notifications from Call Vote Core.
 *
 * Request and vote IDs are local to the running provider. Copy any data
 * needed after the corresponding final callback. Client indices are resolved
 * at lookup or dispatch time. Account IDs retain all 32 bits.
 *
 * @author AoC-gamers
 */

#if defined _callvote_core_included
	#endinput
#endif
#define _callvote_core_included

#include <callvote_stock>

/** Library name for LibraryExists() and library change callbacks. */
#define CALLVOTE_CORE_LIBRARY "callvote_core"

/** Vote argument capacity in bytes, including the null terminator. */
#define CALLVOTE_CORE_ARGUMENT_LENGTH 128

/** Request snapshot. Field order and capacity are part of the native ABI. */
enum struct CallVoteCoreRequest
{
	int caller;           /**< Client index or 0 if unavailable. */
	int callerAccountId;  /**< Steam account ID or 0 if unknown. */
	TypeVotes type;       /**< TypeVotes_Size if unrecognized. */
	int target;           /**< Client index or 0 if unavailable. */
	int targetAccountId;  /**< Steam account ID or 0 if unknown. */
	char argument[CALLVOTE_CORE_ARGUMENT_LENGTH];
	int engineReason;     /**< Game rejection reason or -1 if unavailable. */
}

/** Vote snapshot. Field order and capacity are part of the native ABI. */
enum struct CallVoteCoreInfo
{
	int requestId;        /**< Original request ID or 0 if unobserved. */
	int caller;           /**< Client index or 0 if unavailable. */
	int callerAccountId;  /**< Steam account ID or 0 if unknown. */
	TypeVotes type;       /**< TypeVotes_Size if unrecognized. */
	int target;           /**< Client index or 0 if unavailable. */
	int targetAccountId;  /**< Steam account ID or 0 if unknown. */
	char argument[CALLVOTE_CORE_ARGUMENT_LENGTH];
	int team;             /**< Voting team, -1 for all teams or -2 if unknown. */
}

/** Outcome of a request to start a vote. */
enum CallVoteCoreRequestResult
{
	CallVoteCoreRequest_Accepted,        /**< The controller confirmed an active vote. */
	CallVoteCoreRequest_RejectedByGame,  /**< The game rejected the request. */
	CallVoteCoreRequest_BlockedByPlugin, /**< A policy callback vetoed the request or failed. */
	CallVoteCoreRequest_Unconfirmed      /**< The game returned success without an active issue. */
}

/** Reason an observed vote ended. */
enum CallVoteCoreResult
{
	CallVoteCore_Passed,      /**< The game reported a successful vote. */
	CallVoteCore_Failed,      /**< The game reported a failed vote. */
	CallVoteCore_Cancelled,   /**< The controller cancelled the vote. */
	CallVoteCore_Interrupted, /**< The map ended while the vote was active. */
	CallVoteCore_Unknown      /**< No definitive result was observed. */
}

/** Ballot accepted by the game. */
enum CallVoteCoreChoice
{
	CallVoteCoreChoice_No,
	CallVoteCoreChoice_Yes
}

/**
 * Called before the game processes a vote request.
 *
 * Use CallVoteCore_GetRequest() to inspect the request. The first veto or
 * callback error stops further policy callbacks for this request.
 *
 * @param requestId     ID of the pending request.
 * @return              Plugin_Continue to allow processing, or Plugin_Handled
 *                      or Plugin_Stop to veto the request.
 */
forward Action CallVoteCore_OnRequest_Pre(int requestId);

/**
 * Called once when a request has been resolved.
 *
 * @note This is the last opportunity to call CallVoteCore_GetRequest() for this ID.
 *
 * @param requestId     ID passed to CallVoteCore_OnRequest_Pre().
 * @param result        Outcome of the request.
 * @param voteId        Confirmed vote ID for CallVoteCoreRequest_Accepted, otherwise 0.
 */
forward void CallVoteCore_OnRequest_Post(int requestId, CallVoteCoreRequestResult result, int voteId);

/**
 * Called when a vote starts, before any ballot notifications for that vote.
 *
 * @param voteId        ID of the confirmed vote.
 * @param requestId     Originating request ID, or 0 if no request was observed.
 */
forward void CallVoteCore_OnStarted_Post(int voteId, int requestId);

/**
 * Called after the game accepts a ballot, including the caller's initial
 * ballot if the controller records one.
 *
 * @param voteId        ID of the vote receiving the ballot.
 * @param client        Voter's client index, or 0 if no longer available.
 * @param accountId     Captured Steam account ID, or 0 if unavailable.
 * @param choice        Ballot accepted by the game.
 */
forward void CallVoteCore_OnBallot_Post(int voteId, int client, int accountId, CallVoteCoreChoice choice);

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
forward void CallVoteCore_OnEnded_Post(int voteId, CallVoteCoreResult result, int yes, int no, int eligible);

/**
 * Retrieves a request from OnRequest_Pre through OnRequest_Post.
 *
 * @param requestId    Request ID to look up.
 * @param request      Receives a snapshot on success. Unchanged on failure.
 * @param size         Structure size in cells. Use the compiler default.
 * @return             False for an unknown or expired ID or an incompatible size.
 */
native bool CallVoteCore_GetRequest(int requestId, CallVoteCoreRequest request, int size = sizeof(CallVoteCoreRequest));

/**
 * Retrieves a vote from the first notification carrying its ID through OnEnded_Post.
 *
 * @param voteId       Vote ID to look up.
 * @param vote         Receives a snapshot on success. Unchanged on failure.
 * @param size         Structure size in cells. Use the compiler default.
 * @return             False for an unknown or expired ID or an incompatible size.
 */
native bool CallVoteCore_GetVote(int voteId, CallVoteCoreInfo vote, int size = sizeof(CallVoteCoreInfo));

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
native bool CallVoteCore_GetTally(int voteId, int &yes, int &no, int &eligible);

/**
 * Enumerates active votes in ascending ID order.
 *
 * @param afterVoteId   Previous vote ID, or 0 to begin enumeration.
 * @return              Next active vote ID, or 0 when no more votes remain.
 */
native int CallVoteCore_FindNextActiveVote(int afterVoteId = 0);

#if !defined CALLVOTE_CORE_PROVIDER
public SharedPlugin __pl_callvote_core =
{
	name = CALLVOTE_CORE_LIBRARY,
	file = "callvote_core.smx",
#if defined REQUIRE_PLUGIN
	required = 1,
#else
	required = 0,
#endif
};

#if !defined REQUIRE_PLUGIN
public void __pl_callvote_core_SetNTVOptional()
{
	MarkNativeAsOptional("CallVoteCore_GetRequest");
	MarkNativeAsOptional("CallVoteCore_GetVote");
	MarkNativeAsOptional("CallVoteCore_GetTally");
	MarkNativeAsOptional("CallVoteCore_FindNextActiveVote");
}
#endif
#endif
