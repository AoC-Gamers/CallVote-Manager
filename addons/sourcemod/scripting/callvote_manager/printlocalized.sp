// Each recipient gets a Valve translation or a plugin-owned fallback.
void PrintLocalizedMissionName(const char[] missionCode, int caller)
{
	g_Log.Debug(CVLogMask_Localization, "Localization", "[PrintLocalizedMissionName] Preparing per-recipient announcement");
	char campaign[8], key[64];
	Campaign_RemoveMapPrefix(missionCode, campaign, sizeof(campaign));
	Format(key, sizeof(key), "#L4D360UI_CampaignName_%s", campaign);
	for (int recipient = 1; recipient <= MaxClients; recipient++)
	{
		if (!IsValidClient(recipient))
			continue;
		char label[LC_MAX_TRANSLATION_LENGTH];
		if (g_loc == null || !Lang_GetValveTranslation(recipient, key, label, sizeof(label), g_loc))
			strcopy(label, sizeof(label), missionCode);
		CPrintToChat(recipient, "%t %t", "Tag", "ChangeMission", caller, label);
	}
}

void PrintLocalizedChapterName(const char[] mapName, int caller)
{
	g_Log.Debug(CVLogMask_Localization, "Localization", "[PrintLocalizedChapterName] Preparing per-recipient announcement");
	char mapCode[16];
	bool knownMap = Campaign_ExtractMapCode(mapName, mapCode, sizeof(mapCode));
	if (knownMap)
		StrUpper(mapCode);
	for (int recipient = 1; recipient <= MaxClients; recipient++)
	{
		if (!IsValidClient(recipient))
			continue;
		char chapter[LC_MAX_TRANSLATION_LENGTH], campaign[LC_MAX_TRANSLATION_LENGTH], label[256];
		strcopy(label, sizeof(label), mapName);
		if (knownMap && Chapter_GetLocalizedName(mapCode, recipient, chapter, sizeof(chapter), g_loc))
		{
			if (Campaign_GetLocalizedNameFromMapCode(mapCode, recipient, campaign, sizeof(campaign), g_loc))
				Format(label, sizeof(label), "%s - %s", campaign, chapter);
			else
				strcopy(label, sizeof(label), chapter);
		}
		CPrintToChat(recipient, "%t %t", "Tag", "ChangeChapter", caller, label);
	}
}

void PrintLocalizedAllTalk(int caller)
{
	g_Log.Debug(CVLogMask_Localization, "Localization", "[PrintLocalizedAllTalk] Preparing per-recipient announcement");
	bool newState = !sv_alltalk.BoolValue;
	for (int recipient = 1; recipient <= MaxClients; recipient++)
	{
		if (!IsValidClient(recipient))
			continue;
		char label[LC_MAX_TRANSLATION_LENGTH], state[LC_MAX_TRANSLATION_LENGTH];
		if (g_loc == null || !Lang_GetValveTranslation(recipient, "#L4D360UI_ChangeAllTalk", label, sizeof(label), g_loc))
			Format(label, sizeof(label), "%T", "AllTalkLabel", recipient);
		if (g_loc == null || !Lang_GetValveTranslation(recipient, newState ? "#GameUI_Enabled" : "#GameUI_Disabled", state, sizeof(state), g_loc))
			Format(state, sizeof(state), "%T", newState ? "StateEnabled" : "StateDisabled", recipient);
		CPrintToChat(recipient, "%t %t", "Tag", "ChangeAllTalk", caller, label, state);
	}
}

void PrintLocalizedDifficulty(const char[] argument, int caller)
{
	g_Log.Debug(CVLogMask_Localization, "Localization", "[PrintLocalizedDifficulty] Preparing per-recipient announcement");
	char key[32] = "";
	if (StrEqual(argument, "Easy", false))
		strcopy(key, sizeof(key), "#L4D_DifficultyEasy");
	else if (StrEqual(argument, "Normal", false))
		strcopy(key, sizeof(key), "#L4D_DifficultyNormal");
	else if (StrEqual(argument, "Hard", false))
		strcopy(key, sizeof(key), "#L4D_DifficultyHard");
	else if (StrEqual(argument, "Impossible", false))
		strcopy(key, sizeof(key), "#L4D_DifficultyImpossible");

	for (int recipient = 1; recipient <= MaxClients; recipient++)
	{
		if (!IsValidClient(recipient))
			continue;
		char label[LC_MAX_TRANSLATION_LENGTH];
		if (!key[0] || g_loc == null || !Lang_GetValveTranslation(recipient, key, label, sizeof(label), g_loc))
			strcopy(label, sizeof(label), argument);
		CPrintToChat(recipient, "%t %t", "Tag", "ChangeDifficulty", caller, label);
	}
}

void PrintLocalizedKick(int caller, int target)
{
	g_Log.Debug(CVLogMask_Localization, "Localization", "[PrintLocalizedKick] Preparing per-recipient announcement");
	for (int recipient = 1; recipient <= MaxClients; recipient++)
	{
		if (!IsValidClient(recipient))
			continue;
		CPrintToChat(recipient, "%t %t", "Tag", "KickVote", caller, target);
	}
}

void PrintLocalizedRestartGame(int caller)
{
	g_Log.Debug(CVLogMask_Localization, "Localization", "[PrintLocalizedRestartGame] Preparing per-recipient announcement");
	char key[64] = "#L4D360UI_RestartScenario";
	char fallback[32] = "RestartGameLabel";
	switch (L4D_GetGameModeType())
	{
		case GAMEMODE_COOP: strcopy(fallback, sizeof(fallback), "RestartCampaignLabel");
		case GAMEMODE_SURVIVAL:
		{
			strcopy(key, sizeof(key), "#L4D360UI_RestartChapter");
			strcopy(fallback, sizeof(fallback), "RestartRoundLabel");
		}
		case GAMEMODE_VERSUS:
		{
			strcopy(key, sizeof(key), "#L4D360UI_VersusRestartLevel");
			strcopy(fallback, sizeof(fallback), "RestartChapterLabel");
		}
	}

	for (int recipient = 1; recipient <= MaxClients; recipient++)
	{
		if (!IsValidClient(recipient))
			continue;
		char label[LC_MAX_TRANSLATION_LENGTH];
		if (g_loc == null || !Lang_GetValveTranslation(recipient, key, label, sizeof(label), g_loc))
			Format(label, sizeof(label), "%T", fallback, recipient);
		CPrintToChat(recipient, "%t %t", "Tag", "RestartVote", caller, label);
	}
}

void PrintLocalizedReturnToLobby(int caller)
{
	g_Log.Debug(CVLogMask_Localization, "Localization", "[PrintLocalizedReturnToLobby] Preparing per-recipient announcement");
	for (int recipient = 1; recipient <= MaxClients; recipient++)
	{
		if (!IsValidClient(recipient))
			continue;
		CPrintToChat(recipient, "%t %t", "Tag", "LobbyVote", caller);
	}
}
