#if defined _cvb_notification_included
	#endinput
#endif
#define _cvb_notification_included

static void CVB_ResolveNotificationAdminIdentifier(int admin, const char[] adminIdentifier, char[] buffer, int maxlen)
{
	if (adminIdentifier[0] != '\0')
	{
		strcopy(buffer, maxlen, adminIdentifier);
		return;
	}

	if (admin == SERVER_INDEX)
	{
		strcopy(buffer, maxlen, "CONSOLE");
		return;
	}

	if (IsValidClient(admin))
	{
		GetClientName(admin, buffer, maxlen);
		return;
	}

	strcopy(buffer, maxlen, "Unknown");
}

static void CVB_PrintBanApplicationDetails(int target, const char[] adminIdentifier, const char[] banTypes, const char[] durationText, int durationMinutes)
{
	if (!IsValidClient(target))
		return;

	PrintToConsole(target, "=====================================");
	PrintToConsole(target, "%T", "RestrictionDetailsHeader", target);
	PrintToConsole(target, "=====================================");
	PrintToConsole(target, "%T", "RestrictionDetailsTypes", target, banTypes);
	PrintToConsole(target, "%T", "RestrictionDetailsDuration", target, durationText);
	PrintToConsole(target, "%T", "RestrictionDetailsAdmin", target, adminIdentifier);

	if (durationMinutes > 0)
	{
		char expirationTime[64];
		int expiresTimestamp = GetTime() + (durationMinutes * 60);
		FormatTime(expirationTime, sizeof(expirationTime), "%Y-%m-%d %H:%M:%S", expiresTimestamp);
		PrintToConsole(target, "%T", "RestrictionDetailsExpiration", target, expirationTime);
	}

	PrintToConsole(target, "=====================================");
}

void NotifyPlayerRestrictionApplied(int target, int admin, const char[] adminIdentifier, const char[] banTypes, const char[] durationText, int durationMinutes)
{
	if (!IsValidClient(target))
		return;

	char resolvedAdminIdentifier[MAX_NAME_LENGTH];
	CVB_ResolveNotificationAdminIdentifier(admin, adminIdentifier, resolvedAdminIdentifier, sizeof(resolvedAdminIdentifier));

	CPrintToChat(target, "%t %t", "Tag", "PlayerRestrictionApplied");
	CPrintToChat(target, "%t %t", "Tag", "CheckConsoleForDetails");
	CVB_PrintBanApplicationDetails(target, resolvedAdminIdentifier, banTypes, durationText, durationMinutes);
}

static void CVB_GetVoteTypeName(TypeVotes voteType, int client, char[] output, int maxlen)
{
	// Indexed by TypeVotes. Restart and mission use plugin phrases directly.
	static const char valveKeys[][] = {
		"#GameUI_Difficulty", "", "#L4D360UI_Kick", "",
		"#L4D360UI_ReturnToLobby", "#Valve_Chapter", "#L4D360UI_ChangeAllTalk"
	};
	static const char phrases[][] = {
		"VoteTypeDifficulty", "VoteTypeRestart", "VoteTypeKick", "VoteTypeMission",
		"VoteTypeLobby", "VoteTypeChapter", "VoteTypeAllTalk"
	};

	int index = view_as<int>(voteType);
	if (index < 0 || index >= sizeof(phrases) || index >= sizeof(valveKeys))
	{
		Format(output, maxlen, "%T", "VoteTypeUnknown", client, index);
		return;
	}

	if (valveKeys[index][0] && g_loc != null && Lang_GetValveTranslation(client, valveKeys[index], output, maxlen, g_loc))
		return;

	Format(output, maxlen, "%T", phrases[index], client);
}

void ShowVoteBlockedMessage(int client, TypeVotes voteType, PlayerRestrictionInfo restrictionInfo)
{
	if (!IsValidClient(client))
		return;

	char consoleMessage[32];
	Format(consoleMessage, sizeof(consoleMessage), "%T", "CheckConsoleForDetails", client);
	bool hasLoadedBanState = restrictionInfo.IsBanned();

	switch (voteType)
	{
		case ChangeDifficulty:
			CPrintToChat(client, "%t %t", "Tag", "VoteBlockedDifficulty", hasLoadedBanState ? consoleMessage : "");
		case RestartGame:
			CPrintToChat(client, "%t %t", "Tag", "VoteBlockedRestart", hasLoadedBanState ? consoleMessage : "");
		case Kick:
			CPrintToChat(client, "%t %t", "Tag", "VoteBlockedKick", hasLoadedBanState ? consoleMessage : "");
		case ChangeMission:
			CPrintToChat(client, "%t %t", "Tag", "VoteBlockedMission", hasLoadedBanState ? consoleMessage : "");
		case ReturnToLobby:
			CPrintToChat(client, "%t %t", "Tag", "VoteBlockedLobby", hasLoadedBanState ? consoleMessage : "");
		case ChangeChapter:
			CPrintToChat(client, "%t %t", "Tag", "VoteBlockedChapter", hasLoadedBanState ? consoleMessage : "");
		case ChangeAllTalk:
			CPrintToChat(client, "%t %t", "Tag", "VoteBlockedAllTalk", hasLoadedBanState ? consoleMessage : "");
		default:
		{
			char voteTypeName[64];
			CVB_GetVoteTypeName(voteType, client, voteTypeName, sizeof(voteTypeName));
			CPrintToChat(client, "%t %t", "Tag", "VoteBlockedGeneric", voteTypeName, hasLoadedBanState ? consoleMessage : "");
		}
	}

	if (hasLoadedBanState)
		ShowVoteBlockedDetailsInConsole(client, restrictionInfo);
}

void ShowVoteBlockedValidationMessage(int client)
{
	if (!IsValidClient(client))
		return;

	CPrintToChat(client, "%t %t", "Tag", "VoteBlockedValidation");
	PrintToConsole(client, "========================================");
	PrintToConsole(client, "%T", "ConsoleVoteBlockedValidation", client);
	PrintToConsole(client, "========================================");
}

void ShowVoteBlockedDetailsInConsole(int client, PlayerRestrictionInfo restrictionInfo)
{
	if (!IsValidClient(client) || !restrictionInfo.IsBanned())
		return;

	int banType = restrictionInfo.RestrictionMask;
	int expiresTimestamp = restrictionInfo.ExpiresTimestamp;
	int createdTimestamp = restrictionInfo.CreatedTimestamp;

	PrintToConsole(client, "========================================");
	PrintToConsole(client, "%T", "ConsoleVoteBlockedTitle", client);
	PrintToConsole(client, "========================================");
	PrintToConsole(client, "%T", "ConsoleVoteBlockedExplanation", client);
	PrintToConsole(client, "");

	char restrictedVotes[256];
	GetRestrictedVoteTypes(banType, restrictedVotes, sizeof(restrictedVotes), client);
	PrintToConsole(client, "%T", "ConsoleBanRestrictedVotes", client, restrictedVotes);

	if (expiresTimestamp == 0)
	{
		char permanentText[64];
		FormatDurationLocalized(client, 0, permanentText, sizeof(permanentText));
		PrintToConsole(client, "%T", "ConsoleBanDuration", client, permanentText);
	}
	else
	{
		int timeLeft = expiresTimestamp - GetTime();
		if (timeLeft <= 0)
		{
			PrintToConsole(client, "%T", "ConsoleBanExpired", client);
		}
		else
		{
 			char timeLeftText[64];
			FormatDurationLocalized(client, timeLeft, timeLeftText, sizeof(timeLeftText));
 			PrintToConsole(client, "%T", "ConsoleBanTimeLeft", client, timeLeftText);
 		}
	}

	char dateCreated[64];
	FormatTime(dateCreated, sizeof(dateCreated), "%Y-%m-%d %H:%M:%S", createdTimestamp);
	PrintToConsole(client, "%T", "ConsoleBanCreated", client, dateCreated);
	PrintToConsole(client, "========================================");
}

void GetRestrictedVoteTypes(int banType, char[] output, int maxlen, int client)
{
	output[0] = '\0';

	char voteTypeName[64];
	for (int i = 0; i < view_as<int>(TypeVotes_Size); i++)
	{
		TypeVotes voteType = view_as<TypeVotes>(i);
		if (!(banType & view_as<int>(GetVoteFlag(voteType))))
			continue;

		CVB_GetVoteTypeName(voteType, client, voteTypeName, sizeof(voteTypeName));
		if (output[0])
			StrCat(output, maxlen, ", ");
		StrCat(output, maxlen, voteTypeName);
	}
}
