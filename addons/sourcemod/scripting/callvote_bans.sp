#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <colors>
#include <callvote_stock>
#include <language_manager>
#include <steamidtools/clients>
#include <steamidtools/commands>

#undef REQUIRE_PLUGIN
#include <callvote_core>
#include <adminmenu>
#include <l4d2_commcore>
#define REQUIRE_PLUGIN

#define PLUGIN_VERSION	 "2.2.0"

#define MAX_QUERY_LENGTH 2048

ConVar
	g_cvarEnable,
	g_cvarMemoryCache,
	g_cvarAnnounceJoin,
	g_cvarSQLConfig;

Database g_BansDB;
SourceDB g_BansSource;
bool g_UsingFallback;

bool
	g_bCallVoteCoreLibrary,
	g_bDBConnecting,
	g_bConfigsExecuted;

CallVoteLogger g_Log;
Localizer g_loc = null;


/*****************************************************************
			L I B R A R Y   I N C L U D E S
*****************************************************************/

#include "callvote_bans/api.sp"
#include "callvote_bans/helpers.sp"
#include "callvote_bans/db.sp"
#include "callvote_bans/model.sp"
#include "callvote_bans/detail.sp"
#include "callvote_bans/memory_cache.sp"
#include "callvote_bans/notification.sp"
#include "callvote_bans/mutations.sp"
#include "callvote_bans/commands.sp"
#include "callvote_bans/policy.sp"
#include "callvote_bans/adminmenu.sp"

/*****************************************************************
			P L U G I N   I N F O
*****************************************************************/
public Plugin myinfo =
{
	name		= "Call Vote Bans",
	author		= "lechuga",
	description = "Basic callvote restriction plugin",
	version		= PLUGIN_VERSION,
	url			= "https://github.com/lechuga16/callvote_manager"


}

/*****************************************************************
			F O R W A R D   P U B L I C S
*****************************************************************/

public APLRes AskPluginLoad2(Handle hMyself, bool bLate, char[] sError, int iErr_max)
{
	RegisterForwards();
	RegisterNatives();
	RegPluginLibrary("callvote_bans");

	return APLRes_Success;
}

public void OnAllPluginsLoaded()
{
	g_bCallVoteCoreLibrary = LibraryExists(CALLVOTE_CORE_LIBRARY);
	g_bAdminMenuLibrary = LibraryExists(CALLVOTE_ADMINMENU_LIBRARY);
	g_bL4D2CommCoreLibrary = LibraryExists(L4D2_COMMCORE_LIBRARY);
	CVBAdminMenu_TryBindAdminMenu(0);
}

public void OnLibraryRemoved(const char[] sName)
{
	if (StrEqual(sName, CALLVOTE_CORE_LIBRARY))
	{
		g_bCallVoteCoreLibrary = false;
		CVB_ClearVoteBlock();
	}
	else if (StrEqual(sName, CALLVOTE_ADMINMENU_LIBRARY, false))
	{
		g_bAdminMenuLibrary = false;
		g_hCVBAdminTopMenu = null;
	}
	else if (StrEqual(sName, L4D2_COMMCORE_LIBRARY, false))
		g_bL4D2CommCoreLibrary = false;
}

public void OnLibraryAdded(const char[] sName)
{
	if (StrEqual(sName, CALLVOTE_CORE_LIBRARY))
		g_bCallVoteCoreLibrary = true;
	else if (StrEqual(sName, CALLVOTE_ADMINMENU_LIBRARY, false))
	{
		g_bAdminMenuLibrary = true;
		RequestFrame(CVBAdminMenu_TryBindAdminMenu);
	}
	else if (StrEqual(sName, L4D2_COMMCORE_LIBRARY, false))
		g_bL4D2CommCoreLibrary = true;
}

public void OnPluginStart()
{
	g_VoteBlocks = new ArrayList(sizeof(CVBVoteBlockState));
	g_loc = new Localizer();

	LoadTranslations("callvote_bans.phrases");
	LoadTranslations("callvote_common.phrases");
	LoadTranslations("common.phrases");

	g_cvarEnable	   = CreateConVar("sm_cvb_enable", "1", "Enable plugin", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvarMemoryCache  = CreateConVar("sm_cvb_memory_cache", "1", "Reuse local SQLite restrictions. Remote policy snapshots always expire after two seconds.", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvarAnnounceJoin = CreateConVar("sm_cvb_announce_join", "1", "0=off, 1=admins, 2=everyone", FCVAR_NOTIFY, true, 0.0, true, 2.0);
	g_cvarSQLConfig	   = CreateConVar("sm_cvb_sql_config", "callvote", "Database config name from databases.cfg for MySQL, PostgreSQL or SQLite", FCVAR_NOTIFY);
	ConVar logMode = CreateConVar("sm_cv_log_mode", "0", "CallVote suite log mode. 0=off, 1=normal, 2=debug.", FCVAR_NONE, true, 0.0, true, 2.0);
	ConVar debugMask = CreateConVar("sm_cvb_debug_mask", "0", "Debug mask for callvote_bans. Core=1 SQL=2 Cache=4 Commands=8 All=255.", FCVAR_NONE, true, 0.0, true, 255.0);
	g_Log.Init("CVB", "callvote_bans.log", logMode, debugMask);

	AutoExecConfig(false, "callvote_bans");
	HookConVarChange(g_cvarEnable, CVB_OnEnableChanged);

	CreateTimer(CVB_REFRESH_INTERVAL, Timer_RefreshRestrictions, _, TIMER_REPEAT);
	RegisterCommands();
	RegisterPanelCommands();
}

public void OnConfigsExecuted()
{
	g_bConfigsExecuted = true;
	if (!g_cvarEnable.BoolValue)
		return;

	InitDatabase();
	QueueRestrictionRefresh();
}

public void OnPluginEnd()
{
	if (g_loc != null)
	{
		g_loc.Close();
		g_loc = null;
	}

	CloseDatabase();
	CloseForwards();
}

public void OnClientPostAdminCheck(int client)
{
	CheckJoiningPlayer(client);
}

void ResolvePendingSQLiteJoins()
{
	for (int client = 1; client <= MaxClients; client++)
		if (g_AnnounceAfterLookup[client])
			CheckJoiningPlayer(client);
}

void CheckJoiningPlayer(int client)
{
	if (!g_cvarEnable.BoolValue || !IsValidClient(client))
		return;

	int accountId;
	if (!TryGetConnectedAccountId(client, accountId))
		return;

	ClearClientRestrictionState(client);
	if (g_bDBConnecting || CVB_IsRemoteDatabase(g_BansSource))
	{
		g_AnnounceAfterLookup[client] = true;
		QueueRestrictionRefresh();
		return;
	}

	PlayerRestrictionInfo info;
	if (CVB_LoadRestrictionInfo(client, accountId, info) == CVBLookup_Found)
		AnnouncerJoin(client);
}

void AnnouncerJoin(int client)
{
	if (!g_cvarEnable.BoolValue || !g_bCallVoteCoreLibrary || g_cvarAnnounceJoin.IntValue == 0 || !IsValidClient(client))
		return;

	switch (g_cvarAnnounceJoin.IntValue)
	{
		case 1:
		{
			for (int i = 1; i <= MaxClients; i++)
			{
				if (!IsValidClient(i))
					continue;

				AdminId adminId = GetUserAdmin(i);
				if (adminId == INVALID_ADMIN_ID)
					continue;

				CPrintToChat(i, "%t %t", "Tag", "PlayerJoinedWithRestrictions", client);
			}
		}
		case 2:
		{
			CPrintToChatAll("%t %t", "Tag", "PlayerJoinedWithRestrictions", client);
		}
	}

	g_Log.Debug(CVLogMask_Core, "Core", "Anunciado jugador con restricciones: %N", client);
}

public void OnClientDisconnect(int client)
{
	CVBAdminMenu_ResetState(client);
	ClearClientRestrictionState(client);
}
