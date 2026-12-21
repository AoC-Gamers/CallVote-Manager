"""Run production policy branches in SourcePawn with fake clocks, clients and SQL."""
from pathlib import Path
import subprocess
import tempfile
import unittest

from test_offline_identity import ROOT, TOOLKIT, function

SRC = ROOT / 'addons/sourcemod/scripting'


class VoteRuntime(unittest.TestCase):
    def run_vm(self, source):
        compiler = TOOLKIT / 'deps/sourcemod-linux/addons/sourcemod/scripting/spcomp'
        shell, = (TOOLKIT / 'deps/sourcepawn/objdir').glob('spshell/**/spshell')
        with tempfile.TemporaryDirectory() as tmp:
            sp = Path(tmp) / 'policy.sp'
            smx = sp.with_suffix('.smx')
            sp.write_text(source)
            commands = [
                [compiler, sp, '-i' + str(SRC / 'include'), '-i' + str(compiler.parent / 'include'), '-o' + str(smx)],
                [shell, smx], [shell, '--disable-jit', smx],
            ]
            for command in commands:
                result = subprocess.run(command, capture_output=True, text=True)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_vote_flags(self):
        self.run_vm("""
#pragma semicolon 1
#pragma newdecls required
#include <callvote_stock>

public int main()
{
    if (GetVoteFlag(ChangeDifficulty) != VOTE_CHANGEDIFFICULTY) return 1;
    if (GetVoteFlag(RestartGame) != VOTE_RESTARTGAME) return 2;
    if (GetVoteFlag(Kick) != VOTE_KICK) return 3;
    if (GetVoteFlag(ChangeMission) != VOTE_CHANGEMISSION) return 4;
    if (GetVoteFlag(ReturnToLobby) != VOTE_RETURNTOLOBBY) return 5;
    if (GetVoteFlag(ChangeChapter) != VOTE_CHANGECHAPTER) return 6;
    if (GetVoteFlag(ChangeAllTalk) != VOTE_CHANGEALLTALK) return 7;
    if (GetVoteFlag(view_as<TypeVotes>(-1)) != VOTE_NONE) return 8;
    if (GetVoteFlag(TypeVotes_Size) != VOTE_NONE) return 9;
    if (GetVoteFlag(view_as<TypeVotes>(32)) != VOTE_NONE) return 10;

    // These values are part of saved server configurations.
    CVLogDebugMask masks[] = {
        CVLogMask_None, CVLogMask_Core, CVLogMask_SQL, CVLogMask_Cache,
        CVLogMask_Commands, CVLogMask_Localization, CVLogMask_All
    };
    int expected[] = {0, 1, 2, 4, 8, 128, 255};
    for (int i = 0; i < sizeof(masks); i++)
        if (view_as<int>(masks[i]) != expected[i]) return 11 + i;
    return 0;
}
""")

    def test_restrictions(self):
        cache = (SRC / 'callvote_bans/memory_cache.sp').read_text()
        detail = (SRC / 'callvote_bans/detail.sp').read_text()
        source = """
#include <callvote_stock>
#define GetTime FakeTime
#define GetEngineTime FakeEngineTime
int FakeTime() { return 100; }
int clock;
int FakeEngineTime() { return clock; }
int serial, account;
int ResolveSerial(int value) { return value == serial ? 1 : 0; }
#define GetClientFromSerial ResolveSerial
bool CVB_MatchesClientIdentity(int client, int accountId) { return client == 1 && accountId == account; }
enum struct Setting {
    bool BoolValue;
}
Setting g_cvarMemoryCache;
SourceDB backend;
SourceDB CVB_GetActiveDatabase() { return backend; }
"""
        source += function((SRC / 'callvote_bans/db.sp').read_text(), 'CVB_IsRemoteDatabase') + '\n'
        source += (SRC / 'callvote_bans/model.sp').read_text()
        source += detail[detail.index('enum CVBLookupStatus'):detail.index('static void CVB_Build')]
        source += """
CVBLookupStatus CVB_CheckSQLiteActiveRestriction(PlayerRestrictionInfo info) {
    return CVBLookup_Error;
}
"""
        # spshell lacks SourceMod float operators. Simulate whole-second engine ticks.
        policy = cache[cache.index('#define CVB_SNAPSHOT_TTL'):cache.index('void QueueRestrictionRefresh')]
        source += policy.replace("float ", "int ").replace("2.0", "2").replace("0.0", "0")
        source += function(cache, 'IsCurrentRestrictionLookup')
        source += """
public int main() {
    backend = SourceDB_MySQL;
    PlayerRestrictionInfo info, result;
    if (CVB_LoadRestrictionInfo(1, 42, result) != CVBLookup_Error) return 1;
    info.Reset(42);
    info.DbSource = backend;
    g_QuerySerial[1] = 99;
    g_QueryAccount[1] = 42;
    account = 42;
    serial = 99;
    if (!IsCurrentRestrictionLookup(1)) return 9;
    serial = 12;
    if (IsCurrentRestrictionLookup(1)) return 10;
    serial = 99;
    account = 43;
    if (IsCurrentRestrictionLookup(1)) return 11;
    account = 42;
    PublishLocalRestriction(1, info);
    if (g_QuerySerial[1] || CVB_LoadRestrictionInfo(1, 42, result) != CVBLookup_NotFound) return 2;
    if (CVB_LoadRestrictionInfo(1, 43, result) != CVBLookup_Error) return 3;
    clock = CVB_SNAPSHOT_TTL;
    if (CVB_LoadRestrictionInfo(1, 42, result) != CVBLookup_Error) return 4;
    info.RestrictionMask = 4;
    PublishLocalRestriction(1, info);
    if (CVB_LoadRestrictionInfo(1, 42, result) != CVBLookup_Found || result.RestrictionMask != 4) return 5;
    backend = SourceDB_PostgreSQL;
    if (CVB_LoadRestrictionInfo(1, 42, result) != CVBLookup_Error) return 12;
    info.DbSource = backend;
    PublishLocalRestriction(1, info);
    if (CVB_LoadRestrictionInfo(1, 42, result) != CVBLookup_Found || result.DbSource != backend) return 13;
    clock += CVB_SNAPSHOT_TTL;
    if (CVB_LoadRestrictionInfo(1, 42, result) != CVBLookup_Error) return 14;
    backend = SourceDB_SQLite;
    g_cvarMemoryCache.BoolValue = true;
    if (CVB_LoadRestrictionInfo(1, 42, result) != CVBLookup_Error) return 6;
    backend = SourceDB_MySQL;
    info.DbSource = backend;
    info.ExpiresTimestamp = 100;
    PublishLocalRestriction(1, info);
    if (CVB_LoadRestrictionInfo(1, 42, result) != CVBLookup_NotFound) return 7;
    ClearClientRestrictionState(1);
    if (CVB_LoadRestrictionInfo(1, 42, result) != CVBLookup_Error) return 8;
    return 0;
}
"""
        self.run_vm(source)

    def test_first_veto(self):
        core = (SRC / 'callvote_core/state.sp').read_text()
        source = """
#include <sourcemod>
enum struct VotePolicy {
    Handle plugin;
    Function callback;
}
enum struct List {
    int Length;
    void GetArray(int i, VotePolicy policy, int size) {
        policy.plugin = view_as<Handle>(i+1);
    }
}
List g_Policies;
bool g_Dispatching;
int calls, failure;
Action decision;
void RefreshVotePolicies() {}
PluginStatus Status(Handle plugin) {
    return view_as<int>(plugin) == 1 ? Plugin_Paused : Plugin_Running;
}
void Start(Handle plugin, Function callback) {}
void Push(int id) {}
void Filename(Handle plugin, char[] name, int size) {}
void Report(const char[] fmt, any ...) {}
int Finish(Action &action) {
    calls++;
    action = decision;
    return failure;
}
#define GetPluginStatus Status
#define Call_StartFunction Start
#define Call_PushCell Push
#define Call_Finish Finish
#define GetPluginFilename Filename
#define LogError Report
"""
        source += function(core, 'ShouldVetoRequest')
        source += """
public int main() {
    g_Policies.Length = 3;
    if (ShouldVetoRequest(5) || calls != 2 || g_Dispatching) return 1;
    decision = Plugin_Handled;
    if (!ShouldVetoRequest(6) || calls != 3 || g_Dispatching) return 2;
    decision = Plugin_Continue;
    failure = 1;
    if (!ShouldVetoRequest(7) || calls != 4 || g_Dispatching) return 3;
    return 0;
}
"""
        self.run_vm(source)

    def test_kick_cache(self):
        kick = (SRC / 'callvote_kicklimit.sp').read_text()
        source = '#include <sourcemod>\n'
        source += kick[kick.index('#define CVKL_WINDOW_SECONDS'):kick.index('enum struct RuntimeState')]
        source += kick[kick.index('enum struct SQLKickState'):kick.index('StringMap g_hSessionKickCounts')]
        source += """
#define ACCOUNTID_LENGTH 16
#define GetTime Now
#define IntToString Key
int clock, loads;
int Now() { return clock; }
void Key(int account, char[] key, int len) { key[0] = account; }
enum struct Setting {
    bool BoolValue;
}
Setting g_cvarSQL;
PlayerInfo g_Players[2];
enum struct FakeMap {
    SQLKickState entry;
    void GetArray(char[] key, SQLKickState state, int size) { state = this.entry; }
    void SetArray(char[] key, SQLKickState state, int size) { this.entry = state; }
}
FakeMap g_SQLKickStates;
bool IsLiveIdentity(int client, int account) { return client == 1 && account == 42; }
bool CanUseKickLimitSQL() { return true; }
int CountLocalKickEvents(int account, int now, bool overlay) { return overlay ? 1 : 2; }
void RequestKickCountLoad(int client, int account) {
    loads++;
    g_Players[client].LoadState = KickCount_Pending;
}
"""
        for name in ('ChangePendingInsertCount', 'StoreSQLKickCount', 'TryGetKickCount'):
            source += function(kick, name) + '\n'
        source += """
public int main() {
    clock = 90000;
    int count;
    if (!TryGetKickCount(1, 42, count) || count != 2) return 1;
    if (TryGetKickCount(1, 43, count)) return 2;
    g_cvarSQL.BoolValue = true;
    ChangePendingInsertCount(42, 1);
    ChangePendingInsertCount(42, 1);
    StoreSQLKickCount(42, 3, 3605, clock);
    if (!TryGetKickCount(1, 42, count) || count != 4) return 3;
    clock += 5;
    if (TryGetKickCount(1, 42, count) || loads) return 4;
    ChangePendingInsertCount(42, -1);
    g_Players[1].LoadState = KickCount_Uninitialized;
    if (TryGetKickCount(1, 42, count) || loads) return 5;
    ChangePendingInsertCount(42, -1);
    g_Players[1].LoadState = KickCount_Uninitialized;
    if (TryGetKickCount(1, 42, count) || loads != 1) return 6;
    if (TryGetKickCount(1, 42, count) || loads != 1) return 7;
    StoreSQLKickCount(42, 0, 0, clock);
    if (!TryGetKickCount(1, 42, count) || count != 1) return 8;
    clock += CVKL_CACHE_MAX_SECONDS;
    if (TryGetKickCount(1, 42, count) || loads != 2) return 9;
    return 0;
}
"""
        self.run_vm(source)

    def test_integrated_admin_prompt(self):
        menu = (SRC / 'callvote_bans/adminmenu.sp').read_text()
        policy = (SRC / 'callvote_bans/policy.sp').read_text()
        source = """
#include <sourcemod>
#define MaxClients 2
#define VOTE_ALL 127
#define CVLogMask_Commands 8
enum L4D2CommChannel { PublicChat, TeamChat }
enum struct MockLog {
    int events;
    void Debug(int mask, const char[] area, const char[] fmt, any ...) { this.events++; }
}
MockLog g_Log;
enum struct Setting {
    bool BoolValue;
}
Setting g_cvarEnable;
bool g_bL4D2CommCoreLibrary, ready, allowed;
int account, calls, userId;
bool L4D2Comm_IsCoreReady() { return ready; }
bool IsValidClient(int client) { return client > 0 && client <= 2; }
int Account(int client) { return account; }
int Resolve(int id) { return id == userId ? 2 : 0; }
bool Access(int client, const char[] command, int flags) {
    return allowed && flags == ADMFLAG_BAN && StrEqual(command, "sm_cvb_ban_panel");
}
bool ApplyBanToPlayer(int admin, int target, int mask, int duration, const char[] reason) {
    if (admin != 1 || target != 2 || mask != 4 || duration != 30 || !StrEqual(reason, "test")) return false;
    calls++;
    return true;
}
void CPrintToChat(int client, const char[] fmt, any ...) {}
void AsTyped(char[] text) {}
#define TrimString AsTyped
#define StripQuotes AsTyped
#define GetClientOfUserId Resolve
#define GetSteamAccountID Account
#define IsClientInGame IsValidClient
#define CheckCommandAccess Access
"""
        source += menu[menu.index('#define CALLVOTE_BANS_ADMINMENU_MAX_REASON_LENGTH'):menu.index('TopMenu g_hCVBAdminTopMenu')]
        source += menu[menu.index('enum CVBAdminMenuPanelType'):menu.index('void RegisterPanelCommands')]
        source += function(policy, 'CVB_MatchesClientIdentity') + '\n'
        for name in ('ResetState', 'HasActivePrompt', 'GetStoredTarget', 'CheckAccess',
                     'ShowReasonPrompt', 'ConsumeReasonInput'):
            source += function(menu, 'CVBAdminMenu_' + name) + '\n'
        source += function(menu, 'OnClientSayCommand') + '\n'
        source += function(menu, 'L4D2Comm_OnChatMessage') + '\n'
        source += """
void Prompt() {
    g_eCVBAdminState[1].targetUserId = 17;
    g_eCVBAdminState[1].targetAccountId = 42;
    g_eCVBAdminState[1].restrictionMask = 4;
    g_eCVBAdminState[1].durationMinutes = 30;
    g_eCVBAdminState[1].promptStage = CVBAdminMenuPrompt_Reason;
}
public int main() {
    account = 42;
    userId = 17;
    g_cvarEnable.BoolValue = true;
    allowed = true;
    if (OnClientSayCommand(1, "say", "test") != Plugin_Continue) return 1;
    Prompt();
    if (OnClientSayCommand(1, "say", "") != Plugin_Handled || !CVBAdminMenu_HasActivePrompt(1)) return 2;
    if (OnClientSayCommand(1, "say", "test") != Plugin_Handled || calls != 1 || CVBAdminMenu_HasActivePrompt(1)) return 3;
    Prompt();
    g_bL4D2CommCoreLibrary = true;
    ready = true;
    if (OnClientSayCommand(1, "say_team", "test") != Plugin_Continue || calls != 1) return 4;
    if (L4D2Comm_OnChatMessage(1, TeamChat, "test") != Plugin_Handled || calls != 2) return 5;
    ready = false;
    Prompt();
    account = 43;
    if (OnClientSayCommand(1, "say", "test") != Plugin_Handled || calls != 2 || CVBAdminMenu_HasActivePrompt(1)) return 6;
    Prompt();
    account = 42;
    userId = 18;
    if (OnClientSayCommand(1, "say", "test") != Plugin_Handled || calls != 2) return 7;
    Prompt();
    userId = 17;
    allowed = false;
    if (OnClientSayCommand(1, "say", "test") != Plugin_Handled || calls != 2 || CVBAdminMenu_HasActivePrompt(1)) return 8;
    Prompt();
    allowed = true;
    if (OnClientSayCommand(1, "say", "!cancel") != Plugin_Handled || calls != 2 || CVBAdminMenu_HasActivePrompt(1)) return 9;
    Prompt();
    g_cvarEnable.BoolValue = false;
    if (OnClientSayCommand(1, "say", "test") != Plugin_Handled || calls != 2 || CVBAdminMenu_HasActivePrompt(1)) return 10;
    return 0;
}
"""
        self.run_vm(source)

    def test_manager_builtin_votes_library(self):
        manager = (SRC / 'callvote_manager.sp').read_text()
        source = """
#include <sourcemod>
bool hasDelay, hasVote;
void Optional(const char[] name) {
    if (StrEqual(name, "CheckBuiltinVoteDelay")) hasDelay = true;
    if (StrEqual(name, "IsBuiltinVoteInProgress")) hasVote = true;
}
#define MarkNativeAsOptional Optional
"""
        source += manager[manager.index('#undef REQUIRE_EXTENSIONS'):manager.index('#define PLUGIN_VERSION')]
        source += next(line for line in manager.splitlines()
                       if line.startswith('#define CALLVOTE_BUILTINVOTES_LIBRARY')) + '\n'
        source += """
bool g_bHasBuiltinVotes;
bool Available(const char[] name) { return StrEqual(name, "builtinvotes"); }
#define LibraryExists Available
"""
        for name in ('OnAllPluginsLoaded', 'OnLibraryRemoved', 'OnLibraryAdded'):
            source += function(manager, name) + '\n'
        source += """
public int main() {
    __ext_builtinvotes_SetNTVOptional();
    if (!hasDelay || !hasVote) return 1;
    OnAllPluginsLoaded();
    if (!g_bHasBuiltinVotes) return 2;
    OnLibraryRemoved("other");
    if (!g_bHasBuiltinVotes) return 3;
    OnLibraryRemoved("builtinvotes");
    if (g_bHasBuiltinVotes) return 4;
    OnLibraryAdded("other");
    if (g_bHasBuiltinVotes) return 5;
    OnLibraryAdded("builtinvotes");
    if (!g_bHasBuiltinVotes) return 6;
    return 0;
}
"""
        self.run_vm(source)

    def test_localizer_keys(self):
        localizer = (SRC / 'include/localizer.inc').read_text()
        source = """
#include <sourcemod>
// The offline VM does not implement the SDK's IsCharUpper native.
int LowerAscii(int ch) { return ch >= 'A' && ch <= 'Z' ? ch + 32 : ch; }
#define CharToLower LowerAscii
"""
        source += function(localizer, 'Loc_CacheKey')
        source += """
bool SameKey(const char[] input, const char[] expected) {
    int size = strlen(input) + 1;
    char[] key = new char[size];
    Loc_CacheKey(input, key, size);
    return key[size - 1] == 0 && StrEqual(key, expected);
}
public int main() {
    if (!SameKey("", "")) return 1;
    if (!SameKey("Vote", "vote")) return 2;
    if (!SameKey("L4D360UI", "l4d360ui")) return 3;
    if (!SameKey("L4D_DifficultyEasy", "l4d_difficultyeasy")) return 4;
    char file[] = "GameUI_English.txt";
    if (!SameKey(file, "gameui_english.txt") || !StrEqual(file, "GameUI_English.txt")) return 5;
    return 0;
}
"""
        self.run_vm(source)

    def test_localizer_only_removes_its_active_hook(self):
        localizer = (SRC / 'include/localizer.inc').read_text()
        source = """
#include <sourcemod>
bool g_bLcStateHooked;
int removals;
Handle g_hTimerLcState;
methodmap TestState {
    public void RemoveChangeHook(ConVarChanged callback) { removals++; }
}
TestState g_hCvarLcState;
public void Loc_StateChanged(ConVar convar, const char[] oldValue, const char[] newValue) {}
"""
        source += function(localizer, 'Loc_StopWaiting')
        source += """
public int main() {
    g_hCvarLcState = view_as<TestState>(1);
    Loc_StopWaiting();
    if (removals != 0) return 1;
    g_bLcStateHooked = true;
    Loc_StopWaiting();
    if (removals != 1 || g_bLcStateHooked) return 2;
    Loc_StopWaiting();
    if (removals != 1) return 3;
    return 0;
}
"""
        self.run_vm(source)
