#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <colors>
#include <callvote_core>
#include <steamidtools>

#define PLUGIN_VERSION "1.1.0"

#define CVL_MASK_STORAGE (1 << 0)

CallVoteLogger g_Log;

#include "callvote_log/storage.sp"

public Plugin myinfo =
{
	name = "Call Vote Log",
	author = "lechuga",
	description = "Optional SQL persistence and administration for confirmed core votes",
	version = PLUGIN_VERSION,
	url = "https://github.com/AoC-Gamers/CallVote-Manager"
};

public void OnPluginStart()
{
	static const char translations[][] = { "callvote_log.phrases", "callvote_common.phrases" };
	char path[PLATFORM_MAX_PATH];
	for (int i = 0; i < sizeof(translations); i++)
	{
		BuildPath(Path_SM, path, sizeof(path), "translations/%s.txt", translations[i]);
		if (!FileExists(path))
			SetFailState("Missing translation file %s.txt", translations[i]);

		LoadTranslations(translations[i]);
	}

	ConVar logMode = CreateConVar("sm_cv_log_mode", "0", "CallVote suite log mode. 0=off, 1=normal, 2=debug.", FCVAR_NONE, true, 0.0, true, 2.0);
	ConVar debugMask = CreateConVar("sm_cvl_debug_mask", "0", "Call Vote Log debug: Storage=1 SQL=2 All=3.", FCVAR_NONE, true, 0.0, true, 3.0);
	g_Log.Init("CVL", "callvote_log.log", logMode, debugMask);

	g_cvarRegLogSQL = CreateConVar("sm_cvl_log_flags", "0", "Vote logging flags <difficulty:1, restartgame:2, kick:4, changemission:8, lobby:16, chapter:32, alltalk:64, ALL:127, NONE:0>", FCVAR_NOTIFY, true, 0.0, true, 127.0);
	g_cvarSQLConfig = CreateConVar("sm_cvl_config", "callvote", "Database config name from databases.cfg for callvote_log", FCVAR_NONE);

	g_cvarRegLogSQL.AddChangeHook(SQLSettingChanged);
	g_cvarSQLConfig.AddChangeHook(SQLSettingChanged);
	RegAdminCmd("sm_cvl_cleanup", Command_CleanupDB, ADMFLAG_ROOT, "Clean up database records");
	RegAdminCmd("sm_cvl_truncate", Command_TruncateDB, ADMFLAG_ROOT, "Completely clear database table");
	RegAdminCmd("sm_cvl_stats", Command_DBStats, ADMFLAG_GENERIC, "Show database statistics");
	AutoExecConfig(false, "callvote_log");
}

public void OnConfigsExecuted()
{
	g_bSQLConfigured = true;
	EnsureSQLConnection();
}

public void OnPluginEnd()
{
	CloseSQLConnection();
}

public void CallVoteCore_OnStarted_Post(int sessionId, int requestId)
{
	RecordSQLVote(sessionId);
}
