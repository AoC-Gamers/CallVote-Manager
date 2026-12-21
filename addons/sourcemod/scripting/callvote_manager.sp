#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <colors>
#include <left4dhooks>
#include <callvote_core>
#include <language_manager>
#include <campaign_manager>

#undef REQUIRE_EXTENSIONS
#include <builtinvotes>
#define REQUIRE_EXTENSIONS

#define PLUGIN_VERSION "2.2.4"
#define CALLVOTE_BUILTINVOTES_LIBRARY "builtinvotes"

ConVar
	g_cvarEnable,
	g_cvarAnnouncer,
	g_cvarProgress,
	g_cvarProgressAnonymous,
	g_cvarBuiltinVote,
	g_cvarLobby,
	g_cvarChapter,
	g_cvarAllTalk,
	g_cvarAdminImmunity,
	g_cvarSTVImmunity,
	g_cvarSelfImmunity,
	g_cvarBotImmunity,
	sv_alltalk,
	sv_vote_creation_timer,
	sv_vote_issue_change_difficulty_allowed,
	sv_vote_issue_restart_game_allowed,
	sv_vote_issue_kick_allowed,
	sv_vote_issue_change_mission_allowed,
	z_difficulty;

enum VoteRestrictionType
{
	VoteRestriction_None = 0,
	VoteRestriction_InvalidCaller,
	VoteRestriction_ClientState,
	VoteRestriction_Cooldown,
	VoteRestriction_ConVar,
	VoteRestriction_GameMode,
	VoteRestriction_SameState,
	VoteRestriction_Immunity,
	VoteRestriction_Team,
	VoteRestriction_Target,
	VoteRestriction_Plugin
}

Localizer g_loc;
CallVoteLogger g_Log;
int g_iFlagsAdmin;
bool g_bHasBuiltinVotes;
float g_fLastVote = -1.0;
enum struct CVMRejection
{
	int requestId;
	int callerSerial;
	int targetSerial;
	int cooldown;
	VoteRestrictionType restriction;
}

enum struct CVMVoteProgress
{
	int voteId;
	int initialYesCallerSerial;
}

ArrayList g_Rejections, g_VoteProgress;

bool CVM_IsLiveClient(int client)
{
	return client >= 1 && client <= MaxClients && IsClientInGame(client);
}

bool CVM_MatchesSnapshotClient(int client, int accountId)
{
	if (!CVM_IsLiveClient(client))
		return false;
	if (IsFakeClient(client))
		return accountId == 0;
	return accountId != 0 && GetSteamAccountID(client) == accountId;
}

void CVM_ClearVoteState()
{
	g_VoteProgress.Clear();
	g_Rejections.Clear();
}

#include "callvote_manager/printlocalized.sp"
#include "callvote_manager/policy.sp"

public Plugin myinfo =
{
	name = "Call Vote Manager",
	author = "AoC-gamers",
	description = "Policy and announcements for Call Vote Core",
	version = PLUGIN_VERSION,
	url = "https://github.com/AoC-Gamers/CallVote-Manager"
};

public void OnPluginStart()
{
	g_loc = new Localizer();

	static const char translations[][] = { "callvote_manager.phrases", "callvote_common.phrases" };
	char path[PLATFORM_MAX_PATH];
	for (int i = 0; i < sizeof(translations); i++)
	{
		BuildPath(Path_SM, path, sizeof(path), "translations/%s.txt", translations[i]);
		if (!FileExists(path))
			SetFailState("Missing translation file %s.txt", translations[i]);

		LoadTranslations(translations[i]);
	}

	g_cvarEnable = CreateConVar("sm_cvm_enable", "1", "Enable callvote_manager default policy and UX", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	ConVar logMode = CreateConVar("sm_cv_log_mode", "0", "CallVote suite log mode. 0=off, 1=normal, 2=debug.", FCVAR_NONE, true, 0.0, true, 2.0);
	ConVar debugMask = CreateConVar("sm_cvm_debug_mask", "0", "Debug mask for callvote_manager. Core=1 Localization=128 All=129.", FCVAR_NONE, true, 0.0, true, 129.0);
	g_Log.Init("CVM", "callvote_manager.log", logMode, debugMask);

	g_cvarAnnouncer = CreateConVar("sm_cvm_announcer", "1", "Announce voting calls", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvarProgress = CreateConVar("sm_cvm_progress", "1", "Show voting progress", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvarProgressAnonymous = CreateConVar("sm_cvm_progress_anonymous", "0", "Show voting progress anonymously", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvarBuiltinVote = CreateConVar("sm_cvm_builtin_vote", "1", "<builtinvotes> support in default manager policy", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvarLobby = CreateConVar("sm_cvm_lobby", "1", "Enable vote ReturnToLobby", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvarChapter = CreateConVar("sm_cvm_chapter", "1", "Enable vote ChangeChapter", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvarAllTalk = CreateConVar("sm_cvm_all_talk", "1", "Enable vote ChangeAllTalk", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvarAdminImmunity = CreateConVar("sm_cvm_admin_immunity", "", "Admins are immune to kick votes. Specify admin flags or blank.", FCVAR_NOTIFY);
	g_cvarSTVImmunity = CreateConVar("sm_cvm_stv_immunity", "1", "SourceTV is immune to votekick", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvarSelfImmunity = CreateConVar("sm_cvm_self_immunity", "1", "Immunity to self-kick", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvarBotImmunity = CreateConVar("sm_cvm_bot_immunity", "1", "Immunity to bots", FCVAR_NOTIFY, true, 0.0, true, 1.0);

	sv_vote_issue_change_difficulty_allowed = FindConVar("sv_vote_issue_change_difficulty_allowed");
	sv_vote_issue_restart_game_allowed = FindConVar("sv_vote_issue_restart_game_allowed");
	sv_vote_issue_kick_allowed = FindConVar("sv_vote_issue_kick_allowed");
	sv_vote_issue_change_mission_allowed = FindConVar("sv_vote_issue_change_mission_allowed");
	sv_vote_creation_timer = FindConVar("sv_vote_creation_timer");
	sv_alltalk = FindConVar("sv_alltalk");
	z_difficulty = FindConVar("z_difficulty");

	char sTempAdmin[32];
	g_cvarAdminImmunity.AddChangeHook(ConVarChanged_AdminImmunity);
	g_cvarAdminImmunity.GetString(sTempAdmin, sizeof(sTempAdmin));
	g_iFlagsAdmin = ReadFlagString(sTempAdmin);

	g_cvarEnable.AddChangeHook(ConVarChanged_Enable);

	g_Rejections = new ArrayList(sizeof(CVMRejection));
	g_VoteProgress = new ArrayList(sizeof(CVMVoteProgress));
	AutoExecConfig(false, "callvote_manager");
	g_fLastVote = -1.0;
	CVM_ClearVoteState();
}

public void OnPluginEnd()
{
	if (g_loc != null)
	{
		g_loc.Close();
		g_loc = null;
	}
}

public void OnAllPluginsLoaded()
{
	g_bHasBuiltinVotes = LibraryExists(CALLVOTE_BUILTINVOTES_LIBRARY);
}

public void OnLibraryRemoved(const char[] name)
{
	if (StrEqual(name, CALLVOTE_BUILTINVOTES_LIBRARY, false))
		g_bHasBuiltinVotes = false;
}

public void OnLibraryAdded(const char[] name)
{
	if (StrEqual(name, CALLVOTE_BUILTINVOTES_LIBRARY, false))
		g_bHasBuiltinVotes = true;
}

public void OnMapStart()
{
	g_fLastVote = -1.0;
	CVM_ClearVoteState();
}

public void OnMapEnd()
{
	CVM_ClearVoteState();
}

public void ConVarChanged_Enable(ConVar convar, const char[] oldValue, const char[] newValue)
{
	CVM_ClearVoteState();
}

public void OnConfigsExecuted()
{
	g_Log.Debug(CVLogMask_Core, "Core",
		"[OnConfigsExecuted] mode=%d mask=%d announcer=%d path=%s",
		g_Log.mode.IntValue,
		g_Log.mask.IntValue,
		g_cvarAnnouncer != null && g_cvarAnnouncer.BoolValue ? 1 : 0,
		g_Log.debugPath
	);
}

public void ConVarChanged_AdminImmunity(Handle hConVar, const char[] sOldValue, const char[] sNewValue)
{
	char sTempAdmin[32];
	g_cvarAdminImmunity.GetString(sTempAdmin, sizeof(sTempAdmin));
	g_iFlagsAdmin = ReadFlagString(sTempAdmin);
}

public Action CallVoteCore_OnRequest_Pre(int requestId)
{
	if (!g_cvarEnable.BoolValue)
		return Plugin_Continue;

	CallVoteCoreRequest request;
	if (!CallVoteCore_GetRequest(requestId, request)
		|| request.type == TypeVotes_Size)
		return Plugin_Continue;

	int cooldownSeconds;
	VoteRestrictionType restriction = ValidateCallerState(request.caller, request.callerAccountId, cooldownSeconds);
	if (restriction == VoteRestriction_None)
		restriction = request.type == Kick && !CVM_MatchesSnapshotClient(request.target, request.targetAccountId)
			? VoteRestriction_Target : ValidateVote(request.caller, request.type, request.target, request.argument);
	if (restriction == VoteRestriction_None)
		return Plugin_Continue;

	CVMRejection pending;
	pending.requestId = requestId;
	pending.callerSerial = CVM_IsLiveClient(request.caller) ? GetClientSerial(request.caller) : 0;
	pending.targetSerial = CVM_IsLiveClient(request.target) ? GetClientSerial(request.target) : 0;
	pending.cooldown = cooldownSeconds;
	pending.restriction = restriction;
	g_Rejections.PushArray(pending, sizeof(pending));
	return Plugin_Handled;
}

public void CallVoteCore_OnRequest_Post(int requestId, CallVoteCoreRequestResult result, int voteId)
{
	int index = g_Rejections.FindValue(requestId);
	if (index < 0)
		return;

	CVMRejection pending;
	g_Rejections.GetArray(index, pending, sizeof(pending));
	g_Rejections.Erase(index);
	if (!g_cvarEnable.BoolValue || result != CallVoteCoreRequest_BlockedByPlugin || pending.callerSerial == 0)
		return;

	CallVoteCoreRequest request;
	if (!CallVoteCore_GetRequest(requestId, request)
		|| GetClientFromSerial(pending.callerSerial) != request.caller || !CVM_MatchesSnapshotClient(request.caller, request.callerAccountId))
		return;

	int feedbackTarget = pending.targetSerial != 0 ? GetClientFromSerial(pending.targetSerial) : 0;
	if (!CVM_MatchesSnapshotClient(feedbackTarget, request.targetAccountId))
		feedbackTarget = 0;
	SendRestrictionFeedback(request.caller, pending.restriction, request.type, feedbackTarget, pending.cooldown);
}

public void CallVoteCore_OnStarted_Post(int sessionId, int requestId)
{
	if (!g_cvarEnable.BoolValue)
		return;

	CallVoteCoreInfo vote;
	if (!CallVoteCore_GetVote(sessionId, vote))
		return;

	g_fLastVote = GetEngineTime();
	CVMVoteProgress progress;
	progress.voteId = sessionId;
	bool validCaller = CVM_MatchesSnapshotClient(vote.caller, vote.callerAccountId);
	progress.initialYesCallerSerial = validCaller ? GetClientSerial(vote.caller) : 0;
	g_VoteProgress.PushArray(progress, sizeof(progress));

	if (!g_cvarAnnouncer.BoolValue || !validCaller)
		return;

	switch (vote.type)
	{
		case ChangeDifficulty: PrintLocalizedDifficulty(vote.argument, vote.caller);
		case RestartGame: PrintLocalizedRestartGame(vote.caller);
		case Kick:
		{
			if (CVM_MatchesSnapshotClient(vote.target, vote.targetAccountId))
				PrintLocalizedKick(vote.caller, vote.target);
		}
		case ChangeMission: PrintLocalizedMissionName(vote.argument, vote.caller);
		case ReturnToLobby: PrintLocalizedReturnToLobby(vote.caller);
		case ChangeChapter: PrintLocalizedChapterName(vote.argument, vote.caller);
		case ChangeAllTalk: PrintLocalizedAllTalk(vote.caller);
	}
}

public void CallVoteCore_OnBallot_Post(int sessionId, int client, int accountId, CallVoteCoreChoice choice)
{
	int index = g_VoteProgress.FindValue(sessionId);
	if (!g_cvarEnable.BoolValue || index < 0 || !CVM_MatchesSnapshotClient(client, accountId))
		return;

	CVMVoteProgress progress;
	g_VoteProgress.GetArray(index, progress, sizeof(progress));
	bool votedYes = choice == CallVoteCoreChoice_Yes;
	// The engine's initial Yes is covered by the announcement, even when progress is disabled.
	if (votedYes && progress.initialYesCallerSerial != 0 && GetClientSerial(client) == progress.initialYesCallerSerial)
	{
		progress.initialYesCallerSerial = 0;
		g_VoteProgress.SetArray(index, progress, sizeof(progress));
		return;
	}
	if (!g_cvarProgress.BoolValue)
		return;

	// The displayed team belongs to the live voter.
	L4DTeam voterTeam = L4D_GetClientTeam(client);
	char teamName[64];
	bool anonymous = g_cvarProgressAnonymous.BoolValue;
	for (int recipient = 1; recipient <= MaxClients; recipient++)
	{
		if (!IsValidClient(recipient))
			continue;
		if (!Lang_GetLocalizedTeamName(voterTeam, recipient, teamName, sizeof(teamName), g_loc))
		{
			char phrase[32];
			switch (voterTeam)
			{
				case L4DTeam_Survivor: strcopy(phrase, sizeof(phrase), "TeamSurvivor");
				case L4DTeam_Infected: strcopy(phrase, sizeof(phrase), "TeamInfected");
				default: strcopy(phrase, sizeof(phrase), "TeamSpectator");
			}
			Format(teamName, sizeof(teamName), "%T", phrase, recipient);
		}
		if (anonymous)
			CPrintToChat(recipient, "%t %t", "Tag", "VoteCastAnon", teamName, votedYes ? "{olive}F1{default}" : "{green}F2{default}");
		else
			CPrintToChat(recipient, "%t %t", "Tag", "VoteCast", client, teamName, votedYes ? "{olive}F1{default}" : "{green}F2{default}");
	}
}

public void CallVoteCore_OnEnded_Post(int sessionId, CallVoteCoreResult result, int yesCount, int noCount, int potentialVotes)
{
	int index = g_VoteProgress.FindValue(sessionId);
	if (index >= 0)
		g_VoteProgress.Erase(index);
}

bool HasAdminFlags(int client, int flags = 0)
{
	if (client < 1 || client > MaxClients || !IsClientInGame(client))
		return false;

	int clientFlags = GetUserFlagBits(client);
	if (clientFlags & ADMFLAG_ROOT)
		return true;

	if (flags == 0)
		return (clientFlags != 0);

	return (clientFlags & flags) != 0;
}

bool IsAdmin(int client)
{
	g_Log.Debug(CVLogMask_Core, "Core", "[IsAdmin] Checking client=%d for admin immunity flags: %d", client, g_iFlagsAdmin);
	return HasAdminFlags(client, g_iFlagsAdmin);
}

bool CanKick(int client)
{
	return HasAdminFlags(client, FlagToBit(Admin_Kick));
}

public void OnClientDisconnect(int client)
{
}
