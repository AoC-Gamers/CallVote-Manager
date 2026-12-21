#if defined _cvb_adminmenu_included
	#endinput
#endif
#define _cvb_adminmenu_included

#define CALLVOTE_ADMINMENU_LIBRARY "adminmenu"
#define CALLVOTE_BANS_ADMINMENU_MAX_REASON_LENGTH 256

TopMenu g_hCVBAdminTopMenu;
bool g_bAdminMenuLibrary;
bool g_bL4D2CommCoreLibrary;

enum CVBAdminMenuPanelType
{
	CVBAdminMenuPanel_None = 0,
	CVBAdminMenuPanel_Ban,
	CVBAdminMenuPanel_Unban,
	CVBAdminMenuPanel_Check
}

enum CVBAdminMenuPromptStage
{
	CVBAdminMenuPrompt_None = 0,
	CVBAdminMenuPrompt_Reason
}

enum struct CVBAdminMenuState
{
	CVBAdminMenuPanelType panelType;
	CVBAdminMenuPromptStage promptStage;
	int targetUserId;
	int targetAccountId;
	int restrictionMask;
	int durationMinutes;
	char targetName[MAX_NAME_LENGTH];
}

CVBAdminMenuState g_eCVBAdminState[MAXPLAYERS + 1];

// The commands also work when SourceMod's admin menu is absent.
void RegisterPanelCommands()
{
	RegAdminCmd("sm_cvb_ban_panel", Command_CVBAdminBanPanel, ADMFLAG_BAN, "Open the CallVote restriction admin panel.");
	RegAdminCmd("sm_cvb_unban_panel", Command_CVBAdminUnbanPanel, ADMFLAG_UNBAN, "Open the CallVote restriction removal panel.");
	RegAdminCmd("sm_cvb_status_panel", Command_CVBAdminCheckPanel, ADMFLAG_GENERIC, "Open the CallVote restriction status panel.");
	RegAdminCmd("sm_cvb_panel_abort", Command_CVBAdminAbort, ADMFLAG_GENERIC, "Abort the current CallVote Bans panel prompt.");
	RegAdminCmd("sm_cvb_panel_status", Command_CVBAdminStatus, ADMFLAG_GENERIC, "Show CallVote Bans admin menu runtime status.");
	RegAdminCmd("sm_cvb_reason", Command_CVBAdminReason, ADMFLAG_BAN, "Submit the active CallVote restriction reason prompt without public chat.");
}

void CVBAdminMenu_TryBindAdminMenu(any data)
{
	if (!g_bAdminMenuLibrary || g_hCVBAdminTopMenu != null)
		return;

	TopMenu menu = GetAdminTopMenu();
	if (menu != null)
		OnAdminMenuReady(menu);
}

public Action OnClientSayCommand(int iClient, const char[] szCommand, const char[] szArgs)
{
	if (!CVBAdminMenu_HasActivePrompt(iClient))
		return Plugin_Continue;

	if (g_bL4D2CommCoreLibrary && L4D2Comm_IsCoreReady())
		return Plugin_Continue;

	CVBAdminMenu_ConsumeReasonInput(iClient, szArgs);
	return Plugin_Handled;
}

public Action L4D2Comm_OnChatMessage(int client, L4D2CommChannel channel, const char[] text)
{
	if (!CVBAdminMenu_HasActivePrompt(client))
		return Plugin_Continue;

	if (!g_bL4D2CommCoreLibrary || !L4D2Comm_IsCoreReady())
		return Plugin_Continue;

	g_Log.Debug(CVLogMask_Commands, "Commands", "Captured prompt reason through l4d2_commcore from client %d channel=%d", client, view_as<int>(channel));
	CVBAdminMenu_ConsumeReasonInput(client, text);
	return Plugin_Handled;
}

public void OnAdminMenuReady(Handle handle)
{
	TopMenu menu = TopMenu.FromHandle(handle);
	if (menu == null || menu == g_hCVBAdminTopMenu)
		return;

	TopMenuObject category = menu.AddCategory("callvote_bans_adminmenu", CVBAdminMenu_CategoryHandler);
	if (category == INVALID_TOPMENUOBJECT)
		return;

	g_hCVBAdminTopMenu = menu;
	menu.AddItem("callvote_bans_ban_panel", CVBAdminMenu_BanHandler, category, "sm_cvb_ban_panel", ADMFLAG_BAN);
	menu.AddItem("callvote_bans_unban_panel", CVBAdminMenu_UnbanHandler, category, "sm_cvb_unban_panel", ADMFLAG_UNBAN);
	menu.AddItem("callvote_bans_check_panel", CVBAdminMenu_CheckHandler, category, "sm_cvb_status_panel", ADMFLAG_GENERIC);
	g_Log.Debug(CVLogMask_Core, "Core", "Admin menu ready and category registered");
}

public void CVBAdminMenu_CategoryHandler(TopMenu hTopMenu, TopMenuAction eAction, TopMenuObject oObject, int iClient, char[] szBuffer, int iMaxLength)
{
	if (eAction == TopMenuAction_DisplayTitle || eAction == TopMenuAction_DisplayOption)
		FormatEx(szBuffer, iMaxLength, "%T", "CVBAdminMenuCategory", iClient);
}

public void CVBAdminMenu_BanHandler(TopMenu hTopMenu, TopMenuAction eAction, TopMenuObject oObject, int iClient, char[] szBuffer, int iMaxLength)
{
	CVBAdminMenu_HandleTopMenuItem(eAction, iClient, szBuffer, iMaxLength, "CVBAdminMenuRestrict", CVBAdminMenuPanel_Ban);
}

public void CVBAdminMenu_UnbanHandler(TopMenu hTopMenu, TopMenuAction eAction, TopMenuObject oObject, int iClient, char[] szBuffer, int iMaxLength)
{
	CVBAdminMenu_HandleTopMenuItem(eAction, iClient, szBuffer, iMaxLength, "CVBAdminMenuUnrestrict", CVBAdminMenuPanel_Unban);
}

public void CVBAdminMenu_CheckHandler(TopMenu hTopMenu, TopMenuAction eAction, TopMenuObject oObject, int iClient, char[] szBuffer, int iMaxLength)
{
	CVBAdminMenu_HandleTopMenuItem(eAction, iClient, szBuffer, iMaxLength, "CVBAdminMenuCheck", CVBAdminMenuPanel_Check);
}

static void CVBAdminMenu_HandleTopMenuItem(TopMenuAction action, int client, char[] buffer, int size, const char[] phrase, CVBAdminMenuPanelType panel)
{
	if (action == TopMenuAction_DisplayOption)
		FormatEx(buffer, size, "%T", phrase, client);
	else if (action == TopMenuAction_SelectOption)
		CVBAdminMenu_ShowTargetPanel(client, panel);
}

Action Command_CVBAdminBanPanel(int iClient, int iArgs)
{
	CVBAdminMenu_ShowTargetPanel(iClient, CVBAdminMenuPanel_Ban);
	return Plugin_Handled;
}

Action Command_CVBAdminUnbanPanel(int iClient, int iArgs)
{
	CVBAdminMenu_ShowTargetPanel(iClient, CVBAdminMenuPanel_Unban);
	return Plugin_Handled;
}

Action Command_CVBAdminCheckPanel(int iClient, int iArgs)
{
	CVBAdminMenu_ShowTargetPanel(iClient, CVBAdminMenuPanel_Check);
	return Plugin_Handled;
}

Action Command_CVBAdminAbort(int iClient, int iArgs)
{
	if (!CVBAdminMenu_HasActivePrompt(iClient))
	{
		CReplyToCommand(iClient, "%t %t", "Tag", "CVBAdminMenuNoActivePrompt");
		return Plugin_Handled;
	}

	CVBAdminMenu_ResetState(iClient);
	CReplyToCommand(iClient, "%t %t", "Tag", "CVBAdminMenuCancelled");
	return Plugin_Handled;
}

Action Command_CVBAdminReason(int iClient, int iArgs)
{
	if (!CVBAdminMenu_HasActivePrompt(iClient))
	{
		CReplyToCommand(iClient, "%t %t", "Tag", "CVBAdminMenuNoActivePrompt");
		return Plugin_Handled;
	}

	if (iArgs < 1)
	{
		CReplyToCommand(iClient, "%t %t sm_cvb_reason <text>", "Tag", "Usage");
		return Plugin_Handled;
	}

	char reason[CALLVOTE_BANS_ADMINMENU_MAX_REASON_LENGTH];
	GetCmdArgString(reason, sizeof(reason));
	TrimString(reason);
	StripQuotes(reason);

	g_Log.Debug(CVLogMask_Commands, "Commands", "Received prompt reason through sm_cvb_reason from client %d", iClient);
	CVBAdminMenu_ConsumeReasonInput(iClient, reason);
	return Plugin_Handled;
}

Action Command_CVBAdminStatus(int iClient, int iArgs)
{
	bool hasAdminMenu = g_bAdminMenuLibrary;
	bool hasBans = g_cvarEnable.BoolValue;
	bool hasCommCore = g_bL4D2CommCoreLibrary;
	bool hasPrompt = CVBAdminMenu_HasActivePrompt(iClient);

	CReplyToCommand(iClient, "[CVBAM] adminmenu=%s callvote_bans=%s commcore=%s topmenu=%s prompt=%s targetUserId=%d panelType=%d promptStage=%d",
		hasAdminMenu ? "yes" : "no",
		hasBans ? "yes" : "no",
		hasCommCore ? "yes" : "no",
		g_hCVBAdminTopMenu != null ? "ready" : "null",
		hasPrompt ? "yes" : "no",
		(iClient > 0 && iClient <= MaxClients) ? g_eCVBAdminState[iClient].targetUserId : 0,
		(iClient > 0 && iClient <= MaxClients) ? view_as<int>(g_eCVBAdminState[iClient].panelType) : 0,
		(iClient > 0 && iClient <= MaxClients) ? view_as<int>(g_eCVBAdminState[iClient].promptStage) : 0);

	g_Log.Debug(CVLogMask_Commands, "Commands", "Status requested by client %d (adminmenu=%d callvote_bans=%d commcore=%d topmenu=%d prompt=%d)",
		iClient,
		hasAdminMenu,
		hasBans,
		hasCommCore,
		g_hCVBAdminTopMenu != null,
		hasPrompt);
	return Plugin_Handled;
}

bool CVBAdminMenu_HasActivePrompt(int iClient)
{
	return iClient > 0
		&& iClient <= MaxClients
		&& IsClientInGame(iClient)
		&& g_eCVBAdminState[iClient].promptStage == CVBAdminMenuPrompt_Reason;
}

void CVBAdminMenu_ResetState(int iClient)
{
	if (iClient <= 0 || iClient > MaxClients)
		return;

	g_eCVBAdminState[iClient].panelType = CVBAdminMenuPanel_None;
	g_eCVBAdminState[iClient].promptStage = CVBAdminMenuPrompt_None;
	g_eCVBAdminState[iClient].targetUserId = 0;
	g_eCVBAdminState[iClient].targetAccountId = 0;
	g_eCVBAdminState[iClient].restrictionMask = 0;
	g_eCVBAdminState[iClient].durationMinutes = 0;
	g_eCVBAdminState[iClient].targetName[0] = '\0';
}

bool CVBAdminMenu_IsValidTarget(int iClient)
{
	return IsValidClient(iClient) && GetSteamAccountID(iClient) > 0;
}

void CVBAdminMenu_ResetAllStates()
{
	for (int client = 1; client <= MaxClients; client++)
		CVBAdminMenu_ResetState(client);
}

static int CVBAdminMenu_GetStoredTarget(int client)
{
	int target = GetClientOfUserId(g_eCVBAdminState[client].targetUserId);
	int accountId = g_eCVBAdminState[client].targetAccountId;
	return accountId > 0 && CVB_MatchesClientIdentity(target, accountId) ? target : 0;
}

static bool CVBAdminMenu_CheckAccess(int client, CVBAdminMenuPanelType panel)
{
	if (!IsValidClient(client))
		return false;
	if (!g_cvarEnable.BoolValue)
	{
		CVBAdminMenu_ResetState(client);
		CPrintToChat(client, "%t %t", "Tag", "PluginDisabled");
		return false;
	}

	char command[32];
	int flags;
	switch (panel)
	{
		case CVBAdminMenuPanel_Ban: { strcopy(command, sizeof(command), "sm_cvb_ban_panel"); flags = ADMFLAG_BAN; }
		case CVBAdminMenuPanel_Unban: { strcopy(command, sizeof(command), "sm_cvb_unban_panel"); flags = ADMFLAG_UNBAN; }
		case CVBAdminMenuPanel_Check: { strcopy(command, sizeof(command), "sm_cvb_status_panel"); flags = ADMFLAG_GENERIC; }
		default: return false;
	}
	if (!CheckCommandAccess(client, command, flags))
	{
		CVBAdminMenu_ResetState(client);
		CPrintToChat(client, "%t %t", "Tag", "CVBAdminMenuAccessDenied");
		return false;
	}
	return true;
}

void CVBAdminMenu_SetTargetState(int iClient, CVBAdminMenuPanelType ePanelType, int iTarget)
{
	g_eCVBAdminState[iClient].panelType = ePanelType;
	g_eCVBAdminState[iClient].targetUserId = GetClientUserId(iTarget);
	g_eCVBAdminState[iClient].targetAccountId = GetSteamAccountID(iTarget);
	GetClientName(iTarget, g_eCVBAdminState[iClient].targetName, sizeof(g_eCVBAdminState[].targetName));
}

static const char g_RestrictionPhrases[][] = {
	"MenuRestrictionTypeDifficulty", "MenuRestrictionTypeRestart", "MenuRestrictionTypeKick",
	"MenuRestrictionTypeMission", "MenuRestrictionTypeLobby", "MenuRestrictionTypeChapter",
	"MenuRestrictionTypeAllTalk", "MenuRestrictionTypeAll"
};

void FormatRestrictionTypes(int client, int mask, char[] text, int size)
{
	text[0] = 0;
	for (int i = 0; i < view_as<int>(TypeVotes_Size); i++)
	{
		if (!(mask & view_as<int>(GetVoteFlag(view_as<TypeVotes>(i)))))
			continue;
		char label[64];
		Format(label, sizeof(label), "%T", g_RestrictionPhrases[i], client);
		if (text[0])
			StrCat(text, size, ", ");
		StrCat(text, size, label);
	}
	if (!text[0])
		Format(text, size, "%T", "MenuRestrictionUnverified", client);
}

void CVBAdminMenu_ShowTargetPanel(int client, CVBAdminMenuPanelType panel)
{
	if (!CVBAdminMenu_CheckAccess(client, panel))
		return;

	CVBAdminMenu_ResetState(client);
	Menu menu = new Menu(CVBAdminMenu_MenuHandlerTarget);
	char title[128];
	switch (panel)
	{
		case CVBAdminMenuPanel_Ban: Format(title, sizeof(title), "%T", "MenuRestrictionManagementTitle", client);
		case CVBAdminMenuPanel_Unban: Format(title, sizeof(title), "%T", "MenuUnrestrictManagementTitle", client);
		case CVBAdminMenuPanel_Check: Format(title, sizeof(title), "%T", "MenuCheckRestrictionStatusTitle", client);
	}
	menu.SetTitle(title);
	bool unban = panel == CVBAdminMenuPanel_Unban;
	for (int target = 1; target <= MaxClients; target++)
	{
		int accountId;
		if (!TryGetConnectedAccountId(target, accountId))
			continue;

		PlayerRestrictionInfo restriction;
		CVBLookupStatus status = CVB_LoadRestrictionInfo(target, accountId, restriction);
		bool restricted = status != CVBLookup_NotFound;
		if (unban && !restricted)
			continue;

		char info[32], name[256];
		Format(info, sizeof(info), "%d:%d", panel, GetClientUserId(target));
		GetClientName(target, name, sizeof(name));
		if (restricted)
		{
			int mask = status == CVBLookup_Found ? restriction.RestrictionMask : 0;
			char types[192];
			FormatRestrictionTypes(client, mask, types, sizeof(types));
			Format(name, sizeof(name), "%T", unban ? "MenuUnrestrictPlayerFormat" : "MenuRestrictedPlayerFormat", client, name, types);
		}
		menu.AddItem(info, name);
	}
	if (!menu.ItemCount)
	{
		char empty[96];
		Format(empty, sizeof(empty), "%T", unban ? "MenuNoRestrictedPlayers" : "MenuNoPlayersConnected", client);
		menu.AddItem("", empty, ITEMDRAW_DISABLED);
	}
	menu.Display(client, MENU_TIME_FOREVER);
}

public int CVBAdminMenu_MenuHandlerTarget(Menu menu, MenuAction action, int client, int item)
{
	if (action == MenuAction_End)
		delete menu;
	if (action != MenuAction_Select)
		return 0;

	char info[32], parts[2][16];
	menu.GetItem(item, info, sizeof(info));
	if (ExplodeString(info, ":", parts, sizeof(parts), sizeof(parts[])) != 2)
		return 0;
	CVBAdminMenuPanelType panel = view_as<CVBAdminMenuPanelType>(StringToInt(parts[0]));
	if (!CVBAdminMenu_CheckAccess(client, panel))
		return 0;

	int userId = StringToInt(parts[1]);
	int target = GetClientOfUserId(userId);
	if (!CVBAdminMenu_IsValidTarget(target))
	{
		CPrintToChat(client, "%t %t", "Tag", "MenuPlayerDisconnected");
		CVBAdminMenu_ShowTargetPanel(client, panel);
	}
	else if (panel == CVBAdminMenuPanel_Check)
		FakeClientCommand(client, "sm_cvb_status #%d", userId);
	else
	{
		CVBAdminMenu_SetTargetState(client, panel, target);
		if (panel == CVBAdminMenuPanel_Ban)
			CVBAdminMenu_ShowRestrictionTypePanel(client);
		else
			CVBAdminMenu_ShowUnbanConfirmPanel(client, target);
	}
	return 0;
}

void CVBAdminMenu_ShowRestrictionTypePanel(int iClient)
{
	if (!CVBAdminMenu_CheckAccess(iClient, CVBAdminMenuPanel_Ban))
		return;

	Menu hMenu = new Menu(CVBAdminMenu_MenuHandlerRestrictionType, MENU_ACTIONS_DEFAULT);

	char szTitle[128];
	Format(szTitle, sizeof(szTitle), "%T", "MenuRestrictPlayerTitle", iClient, g_eCVBAdminState[iClient].targetName);
	hMenu.SetTitle(szTitle);
	hMenu.ExitBackButton = true;

	for (int i = 0; i < sizeof(g_RestrictionPhrases); i++)
	{
		char label[64], value[12];
		int mask = i == view_as<int>(TypeVotes_Size) ? view_as<int>(VOTE_ALL) : view_as<int>(GetVoteFlag(view_as<TypeVotes>(i)));
		IntToString(mask, value, sizeof(value));
		Format(label, sizeof(label), "%T", g_RestrictionPhrases[i], iClient);
		hMenu.AddItem(value, label);
	}

	hMenu.Display(iClient, MENU_TIME_FOREVER);
}

public int CVBAdminMenu_MenuHandlerRestrictionType(Menu hMenu, MenuAction eAction, int iClient, int iItem)
{
	if ((eAction == MenuAction_Select || eAction == MenuAction_Cancel)
		&& !CVBAdminMenu_CheckAccess(iClient, CVBAdminMenuPanel_Ban))
		return 0;

	switch (eAction)
	{
		case MenuAction_Select:
		{
			char szInfo[8];
			hMenu.GetItem(iItem, szInfo, sizeof(szInfo));
			g_eCVBAdminState[iClient].restrictionMask = StringToInt(szInfo);
			CVBAdminMenu_ShowRestrictionDurationPanel(iClient);
		}

		case MenuAction_Cancel:
		{
			if (iItem == MenuCancel_ExitBack)
				CVBAdminMenu_ShowTargetPanel(iClient, CVBAdminMenuPanel_Ban);
		}

		case MenuAction_End:
			delete hMenu;
	}

	return 0;
}

void CVBAdminMenu_ShowRestrictionDurationPanel(int iClient)
{
	if (!CVBAdminMenu_CheckAccess(iClient, CVBAdminMenuPanel_Ban))
		return;

	Menu hMenu = new Menu(CVBAdminMenu_MenuHandlerRestrictionDuration, MENU_ACTIONS_DEFAULT);

	char szRestrictionType[64];
	FormatRestrictionTypes(iClient, g_eCVBAdminState[iClient].restrictionMask, szRestrictionType, sizeof(szRestrictionType));

	char szTitle[128];
	Format(szTitle, sizeof(szTitle), "%T", "MenuRestrictionDurationTitle", iClient, g_eCVBAdminState[iClient].targetName, szRestrictionType);
	hMenu.SetTitle(szTitle);
	hMenu.ExitBackButton = true;

	static const char minutes[][] = { "0", "30", "60", "180", "360", "720", "1440", "4320", "10080" };
	static const char phrases[][] = {
		"MenuRestrictionDurationPermanent", "MenuRestrictionDuration30Min", "MenuRestrictionDuration1Hour",
		"MenuRestrictionDuration3Hours", "MenuRestrictionDuration6Hours", "MenuRestrictionDuration12Hours",
		"MenuRestrictionDuration1Day", "MenuRestrictionDuration3Days", "MenuRestrictionDuration1Week"
	};
	for (int i = 0; i < sizeof(minutes); i++)
	{
		char label[64];
		Format(label, sizeof(label), "%T", phrases[i], iClient);
		hMenu.AddItem(minutes[i], label);
	}

	hMenu.Display(iClient, MENU_TIME_FOREVER);
}

public int CVBAdminMenu_MenuHandlerRestrictionDuration(Menu hMenu, MenuAction eAction, int iClient, int iItem)
{
	if ((eAction == MenuAction_Select || eAction == MenuAction_Cancel)
		&& !CVBAdminMenu_CheckAccess(iClient, CVBAdminMenuPanel_Ban))
		return 0;

	switch (eAction)
	{
		case MenuAction_Select:
		{
			char szInfo[16];
			hMenu.GetItem(iItem, szInfo, sizeof(szInfo));
			g_eCVBAdminState[iClient].durationMinutes = StringToInt(szInfo);
			g_eCVBAdminState[iClient].promptStage = CVBAdminMenuPrompt_Reason;
			CVBAdminMenu_ShowReasonPrompt(iClient);
		}

		case MenuAction_Cancel:
		{
			if (iItem == MenuCancel_ExitBack)
				CVBAdminMenu_ShowRestrictionTypePanel(iClient);
		}

		case MenuAction_End:
			delete hMenu;
	}

	return 0;
}

void CVBAdminMenu_ShowReasonPrompt(int iClient)
{
	if (!CVBAdminMenu_CheckAccess(iClient, CVBAdminMenuPanel_Ban))
		return;

	CPrintToChat(iClient, "%t %t", "Tag", "CVBAdminMenuReasonPrompt", g_eCVBAdminState[iClient].targetName);
}

static bool CVBAdminMenu_ConsumeReasonInput(int iClient, const char[] input)
{
	if (!CVBAdminMenu_CheckAccess(iClient, CVBAdminMenuPanel_Ban))
		return false;

	char szReason[CALLVOTE_BANS_ADMINMENU_MAX_REASON_LENGTH];
	strcopy(szReason, sizeof(szReason), input);
	TrimString(szReason);
	StripQuotes(szReason);

	if (szReason[0] == '\0')
	{
		CPrintToChat(iClient, "%t %t", "Tag", "CVBAdminMenuReasonRequired");
		CVBAdminMenu_ShowReasonPrompt(iClient);
		return false;
	}

	if (StrEqual(szReason, "cancel", false) || StrEqual(szReason, "!cancel", false))
	{
		CVBAdminMenu_ResetState(iClient);
		CPrintToChat(iClient, "%t %t", "Tag", "CVBAdminMenuCancelled");
		return true;
	}

	int iTarget = CVBAdminMenu_GetStoredTarget(iClient);
	if (!iTarget)
	{
		CVBAdminMenu_ResetState(iClient);
		CPrintToChat(iClient, "%t %t", "Tag", "MenuPlayerDisconnected");
		return false;
	}

	if (g_eCVBAdminState[iClient].restrictionMask <= 0 || g_eCVBAdminState[iClient].restrictionMask > view_as<int>(VOTE_ALL)
		|| g_eCVBAdminState[iClient].durationMinutes < 0
		|| !ApplyBanToPlayer(iClient, iTarget, g_eCVBAdminState[iClient].restrictionMask, g_eCVBAdminState[iClient].durationMinutes, szReason))
	{
		CVBAdminMenu_ResetState(iClient);
		CPrintToChat(iClient, "%t %t", "Tag", "CVBAdminMenuActionFailed");
		return false;
	}

	CPrintToChat(iClient, "%t %t", "Tag", "CVBAdminMenuRestrictionRequested", g_eCVBAdminState[iClient].targetName);
	CVBAdminMenu_ResetState(iClient);
	return true;
}

void CVBAdminMenu_ShowUnbanConfirmPanel(int iClient, int iTarget)
{
	if (!CVBAdminMenu_CheckAccess(iClient, CVBAdminMenuPanel_Unban))
		return;

	Menu hMenu = new Menu(CVBAdminMenu_MenuHandlerUnbanConfirm, MENU_ACTIONS_DEFAULT);

	char szTargetName[MAX_NAME_LENGTH];
	char szSteamId2[MAX_AUTHID_LENGTH];
	GetClientName(iTarget, szTargetName, sizeof(szTargetName));
	GetClientAuthId(iTarget, AuthId_Steam2, szSteamId2, sizeof(szSteamId2));

	PlayerRestrictionInfo restriction;
	CVBLookupStatus status = CVB_LoadRestrictionInfo(iTarget, g_eCVBAdminState[iClient].targetAccountId, restriction);
	char szRestrictionTypes[192];
	FormatRestrictionTypes(iClient, status == CVBLookup_Found ? restriction.RestrictionMask : 0, szRestrictionTypes, sizeof(szRestrictionTypes));

	char szTitle[256];
	Format(szTitle, sizeof(szTitle), "%T", "MenuUnrestrictConfirmationTitle", iClient, szTargetName, szSteamId2, szRestrictionTypes);
	hMenu.SetTitle(szTitle);
	hMenu.ExitBackButton = true;

	char szConfirmYes[32], szConfirmCancel[32];
	Format(szConfirmYes, sizeof(szConfirmYes), "%T", "MenuUnrestrictConfirmYes", iClient);
	Format(szConfirmCancel, sizeof(szConfirmCancel), "%T", "MenuRestrictionConfirmCancel", iClient);
	hMenu.AddItem("confirm", szConfirmYes);
	hMenu.AddItem("cancel", szConfirmCancel);

	hMenu.Display(iClient, MENU_TIME_FOREVER);
}

public int CVBAdminMenu_MenuHandlerUnbanConfirm(Menu hMenu, MenuAction eAction, int iClient, int iItem)
{
	if ((eAction == MenuAction_Select || eAction == MenuAction_Cancel)
		&& !CVBAdminMenu_CheckAccess(iClient, CVBAdminMenuPanel_Unban))
		return 0;

	switch (eAction)
	{
		case MenuAction_Select:
		{
			char szInfo[16];
			hMenu.GetItem(iItem, szInfo, sizeof(szInfo));
			if (!StrEqual(szInfo, "confirm"))
				return 0;

			int iTarget = CVBAdminMenu_GetStoredTarget(iClient);
			if (!iTarget)
			{
				CPrintToChat(iClient, "%t %t", "Tag", "MenuPlayerDisconnected");
				CVBAdminMenu_ResetState(iClient);
				return 0;
			}

			if (!ApplyUnbanToPlayer(iClient, iTarget))
			{
				CPrintToChat(iClient, "%t %t", "Tag", "CVBAdminMenuActionFailed");
				CVBAdminMenu_ResetState(iClient);
				return 0;
			}

			CPrintToChat(iClient, "%t %t", "Tag", "CVBAdminMenuRemovalRequested", g_eCVBAdminState[iClient].targetName);
			CVBAdminMenu_ResetState(iClient);
		}

		case MenuAction_Cancel:
		{
			if (iItem == MenuCancel_ExitBack)
				CVBAdminMenu_ShowTargetPanel(iClient, CVBAdminMenuPanel_Unban);
		}

		case MenuAction_End:
			delete hMenu;
	}

	return 0;
}
