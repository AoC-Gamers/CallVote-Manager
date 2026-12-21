// The Core and the diagnostic probe must bind the same CVoteController ABI.
enum
{
	VoteHook_Create,
	VoteHook_Cast,
	VoteHook_Rejected,
	VoteHook_Cancel,
	VoteHook_Reset,
	VoteHook_Think
};

static const char g_VoteHookKeys[][] = {
	"CallVoteCore_TryCreateVote", "CallVoteCore_TryCastVote", "CallVoteCore_SendVoteFailedMessage",
	"CallVoteCore_CancelCurrentVote", "CallVoteCore_ResetData", "CallVoteCore_VoteControllerThink"
};

static Address g_VoteTargets[sizeof(g_VoteHookKeys)];
static DynamicDetour g_VoteDetours[sizeof(g_VoteHookKeys)];
static DHookCallback g_VotePreCallbacks[sizeof(g_VoteHookKeys)];
static DHookCallback g_VotePostCallbacks[sizeof(g_VoteHookKeys)];
static bool g_VotePreEnabled[sizeof(g_VoteHookKeys)], g_VotePostEnabled[sizeof(g_VoteHookKeys)];

bool ResolveVoteSignatures(char[] error, int errorLen)
{
	GameData config = new GameData(VOTE_GAMEDATA);
	if (config == null)
	{
		FormatEx(error, errorLen, "Could not load %s.txt", VOTE_GAMEDATA);
		return false;
	}
	for (int i = 0; i < sizeof(g_VoteTargets); i++)
		g_VoteTargets[i] = config.GetMemSig(g_VoteHookKeys[i]);
	delete config;

	for (int i = 0; i < sizeof(g_VoteTargets); i++)
	{
		if (g_VoteTargets[i] == Address_Null)
		{
			FormatEx(error, errorLen, "%s.txt: unresolved server signature %s", VOTE_GAMEDATA, g_VoteHookKeys[i]);
			return false;
		}
		for (int j = 0; j < i; j++)
		{
			if (g_VoteTargets[i] == g_VoteTargets[j])
			{
				FormatEx(error, errorLen, "%s.txt: %s and %s resolve to the same address",
					VOTE_GAMEDATA, g_VoteHookKeys[i], g_VoteHookKeys[j]);
				return false;
			}
		}
	}
	return true;
}

void SetVoteCallbacks(int index, DHookCallback pre, DHookCallback post = INVALID_FUNCTION)
{
	g_VotePreCallbacks[index] = pre;
	g_VotePostCallbacks[index] = post;
}

// Bind the validated address directly. The parameter layout belongs to the callbacks.
static DynamicDetour CreateVoteDetour(int index)
{
	ReturnType result = ReturnType_Void;
	switch (index)
	{
		case VoteHook_Create: result = ReturnType_Bool;
		case VoteHook_Cast: result = ReturnType_Int;
	}
	DynamicDetour detour = new DynamicDetour(g_VoteTargets[index], CallConv_THISCALL, result, ThisPointer_CBaseEntity);
	if (detour == null)
		return null;

	switch (index)
	{
		case VoteHook_Create, VoteHook_Cast:
		{
			detour.AddParam(HookParamType_Int);
			detour.AddParam(HookParamType_CharPtr);
			if (index == VoteHook_Create)
				detour.AddParam(HookParamType_CharPtr);
		}
		case VoteHook_Rejected:
		{
			detour.AddParam(HookParamType_CBaseEntity);
			detour.AddParam(HookParamType_Int);
		}
	}
	return detour;
}

bool EnableVoteDetours(char[] error, int errorLen)
{
	// These fields are read as integers by callbacks on the hooked controller.
	static const char fields[][] = {
		"m_activeIssueIndex", "m_onlyTeamToVote", "m_votesYes", "m_votesNo", "m_potentialVotes"
	};
	for (int i = 0; i < sizeof(fields); i++)
	{
		PropFieldType type;
		if (FindSendPropInfo("CVoteController", fields[i], type) < 0 || type != PropField_Integer)
		{
			FormatEx(error, errorLen, "Expected integer sendprop CVoteController::%s", fields[i]);
			return false;
		}
	}

	for (int i = 0; i < sizeof(g_VoteDetours); i++)
	{
		g_VoteDetours[i] = CreateVoteDetour(i);
		if (g_VoteDetours[i] == null || g_VotePreCallbacks[i] == INVALID_FUNCTION)
		{
			FormatEx(error, errorLen, "Could not prepare detour for %s", g_VoteHookKeys[i]);
			RemoveVoteDetours();
			return false;
		}
	}

	for (int i = 0; i < sizeof(g_VoteDetours); i++)
	{
		g_VotePreEnabled[i] = g_VoteDetours[i].Enable(Hook_Pre, g_VotePreCallbacks[i]);
		if (g_VotePreEnabled[i])
		{
			if (g_VotePostCallbacks[i] == INVALID_FUNCTION)
				continue;
			g_VotePostEnabled[i] = g_VoteDetours[i].Enable(Hook_Post, g_VotePostCallbacks[i]);
			if (g_VotePostEnabled[i])
				continue;
		}
		FormatEx(error, errorLen, "Could not enable %s hook for %s", g_VotePreEnabled[i] ? "post" : "pre", g_VoteHookKeys[i]);
		RemoveVoteDetours();
		return false;
	}
	return true;
}

void RemoveVoteDetours()
{
	for (int i = sizeof(g_VoteDetours) - 1; i >= 0; i--)
	{
		if (g_VotePostEnabled[i])
		{
			if (!g_VoteDetours[i].Disable(Hook_Post, g_VotePostCallbacks[i]))
				LogError("[CVoteController] Could not remove post hook: %s", g_VoteHookKeys[i]);
			g_VotePostEnabled[i] = false;
		}
		if (g_VotePreEnabled[i])
		{
			if (!g_VoteDetours[i].Disable(Hook_Pre, g_VotePreCallbacks[i]))
				LogError("[CVoteController] Could not remove pre hook: %s", g_VoteHookKeys[i]);
			g_VotePreEnabled[i] = false;
		}
		delete g_VoteDetours[i];
	}
}
