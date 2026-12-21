/*
	callvote_stocks.inc
	Copyright (C) 2023 Lechuga

	This program is free software: you can redistribute it and/or modify
	it under the terms of the GNU General Public License as published by
	the Free Software Foundation, version 3 of the License.

	This program is distributed in the hope that it will be useful,
	but WITHOUT ANY WARRANTY; without even the implied warranty of
	MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
	GNU General Public License for more details.

	You should have received a copy of the GNU General Public License
	along with this program.  If not, see <http://www.gnu.org/licenses/>.
*/

#if defined _callvote_stocks_included
	#endinput
#endif
#define _callvote_stocks_included

#include <sourcemod>

/*****************************************************************
			G L O B A L   V A R S
*****************************************************************/

enum CVLogMode
{
	CVLogMode_Off = 0,
	CVLogMode_Normal,
	CVLogMode_Debug
};

enum CVLogDebugMask
{
	CVLogMask_None         = 0,
	CVLogMask_Core         = (1 << 0),
	CVLogMask_SQL          = (1 << 1),
	CVLogMask_Cache        = (1 << 2),
	CVLogMask_Commands     = (1 << 3),
	// Keep bits 4 to 6 reserved for existing debug mask settings.
	CVLogMask_Localization = (1 << 7),

	CVLogMask_All          = 255
};

/**
 * @section Bitwise values definitions for vote types.
 * Unified enumeration for vote restrictions and type identification.
 */
enum VoteType
{
	VOTE_NONE           = 0,        // No restrictions
	VOTE_CHANGEDIFFICULTY = (1<<0), // 1 - Change difficulty
	VOTE_RESTARTGAME    = (1<<1),   // 2 - Restart game
	VOTE_KICK           = (1<<2),   // 4 - Kick players
	VOTE_CHANGEMISSION  = (1<<3),   // 8 - Change mission
	VOTE_RETURNTOLOBBY  = (1<<4),   // 16 - Return to lobby
	VOTE_CHANGECHAPTER  = (1<<5),   // 32 - Change chapter
	VOTE_CHANGEALLTALK  = (1<<6),   // 64 - Change alltalk
	VOTE_ALL            = 127       // All vote types
};


enum TypeVotes
{
	ChangeDifficulty = 0,
	RestartGame		 = 1,
	Kick			 = 2,
	ChangeMission	 = 3,
	ReturnToLobby	 = 4,
	ChangeChapter	 = 5,
	ChangeAllTalk	 = 6,

	TypeVotes_Size	 = 7
};

enum SourceDB
{
	SourceDB_Unknown = 0,
	SourceDB_SQLite = 1,
	SourceDB_MySQL = 2,
	SourceDB_PostgreSQL = 3
};

stock SourceDB CallVoteDatabaseDriver(Database database)
{
	DBDriver driver = database.Driver;
	if (driver == null)
		return SourceDB_Unknown;

	char name[64];
	driver.GetIdentifier(name, sizeof(name));
	if (StrEqual(name, "sqlite", false))
		return SourceDB_SQLite;

	SourceDB source;
	if (StrEqual(name, "mysql", false))
		source = SourceDB_MySQL;
	else if (StrEqual(name, "pgsql", false))
		source = SourceDB_PostgreSQL;
	else
	{
		LogError("Unsupported CallVote database driver: %s", name);
		return SourceDB_Unknown;
	}

	if (!database.SetCharset(source == SourceDB_MySQL ? "utf8mb4" : "UTF8"))
		LogError("Could not set UTF-8 for CallVote driver %s", name);
	return source;
}

enum struct CallVoteLogger
{
	char tag[32];
	char normalPath[PLATFORM_MAX_PATH];
	char debugPath[PLATFORM_MAX_PATH];
	ConVar mode;
	ConVar mask;

	void Init(const char[] tag, const char[] file, ConVar mode, ConVar mask = null)
	{
		strcopy(this.tag, sizeof(this.tag), tag);
		BuildPath(Path_SM, this.normalPath, sizeof(this.normalPath), "logs/callvote.log");
		BuildPath(Path_SM, this.debugPath, sizeof(this.debugPath), "logs/%s", file);
		this.mode = mode;
		this.mask = mask;
	}

	bool IsDebugEnabled(int flag)
	{
		return this.mode != null && this.mask != null
			&& this.mode.IntValue == view_as<int>(CVLogMode_Debug)
			&& (this.mask.IntValue & flag) != 0;
	}

	void Normal(const char[] eventTag, const char[] fmt, any ...)
	{
		if (this.mode == null || this.mode.IntValue != view_as<int>(CVLogMode_Normal))
			return;

		char buffer[1024];
		VFormat(buffer, sizeof(buffer), fmt, 4);
		this.Write(this.normalPath, eventTag, buffer);
	}

	void Debug(int flag, const char[] category, const char[] fmt, any ...)
	{
		if (!this.IsDebugEnabled(flag))
			return;

		char buffer[1024];
		VFormat(buffer, sizeof(buffer), fmt, 5);
		this.Write(this.debugPath, category, buffer);
	}

	void Error(int flag, const char[] category, const char[] fmt, any ...)
	{
		char buffer[1024];
		VFormat(buffer, sizeof(buffer), fmt, 5);
		LogError("%s", buffer);

		if (this.IsDebugEnabled(flag))
			this.Write(this.debugPath, category, buffer);
	}

	void Write(const char[] path, const char[] label, const char[] text)
	{
		LogToFileEx(path, "[%s][%s] %s", this.tag, label, text);
	}
}

/** True for in-game human clients. */
stock bool IsValidClient(int iClient)
{
	return (iClient > 0 && iClient <= MaxClients && IsClientInGame(iClient) && !IsFakeClient(iClient));
}

/**
 * Formats a duration using translation keys from callvote_common.phrases.
 *
 * @param client        Translation target client.
 * @param minutes       Duration in minutes. 0 means permanent.
 * @param buffer        Output buffer.
 * @param maxlen        Output buffer length.
 * @noreturn
 */
stock void FormatDurationLocalized(int client, int minutes, char[] buffer, int maxlen)
{
	if (minutes == 0)
	{
		Format(buffer, maxlen, "%T", "CallVoteDurationPermanent", client);
		return;
	}

	if (minutes < 60)
	{
		Format(buffer, maxlen, "%T", "CallVoteDurationMinutes", client, minutes);
		return;
	}

	if (minutes < 1440)
	{
		int hours = minutes / 60;
		int remainingMinutes = minutes % 60;

		if (remainingMinutes == 0)
		{
			Format(buffer, maxlen, "%T", "CallVoteDurationHours", client, hours);
		}
		else
		{
			Format(buffer, maxlen, "%T", "CallVoteDurationHoursMinutes", client, hours, remainingMinutes);
		}
		return;
	}

	int days = minutes / 1440;
	int remainingHours = (minutes % 1440) / 60;

	if (remainingHours == 0)
	{
		Format(buffer, maxlen, "%T", "CallVoteDurationDays", client, days);
	}
	else
	{
		Format(buffer, maxlen, "%T", "CallVoteDurationDaysHours", client, days, remainingHours);
	}
}

/**
 * Converts a vote enum to its bitmask flag representation.
 *
 * @param voteType      Vote enum value.
 * @return              Matching VoteType bitmask, or VOTE_NONE when unsupported.
 */
stock VoteType GetVoteFlag(TypeVotes voteType)
{
	int index = view_as<int>(voteType);
	if (index < 0 || index >= view_as<int>(TypeVotes_Size))
		return VOTE_NONE;

	return view_as<VoteType>(1 << index);
}
