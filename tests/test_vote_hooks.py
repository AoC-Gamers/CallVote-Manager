"""Keep the shipped selectors aligned with the typed CVoteController detours."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
SM = ROOT / "addons/sourcemod"
# Position identifies both the detour ABI and the callback pair in each plugin.
METHODS = [
    ("Create", "TryCreateVote", "EiPKcS1_"),
    ("Cast", "TryCastVote", "EiPKc"),
    ("Rejected", "SendVoteFailedMessage", "EP11CBasePlayer20vote_create_failed_t"),
    ("Cancel", "CancelCurrentVote", "Ev"),
    ("Reset", "ResetData", "Ev"),
    ("Think", "VoteControllerThink", "Ev"),
]


class VoteHooks(unittest.TestCase):
    def test_core_library_and_public_api(self):
        header = (SM / "scripting/include/callvote_core.inc").read_text()
        provider = (SM / "scripting/callvote_core.sp").read_text()
        state = (SM / "scripting/callvote_core/state.sp").read_text()
        self.assertIn('#define CALLVOTE_CORE_LIBRARY "callvote_core"', header)
        self.assertIn('RegPluginLibrary(CALLVOTE_CORE_LIBRARY)', provider)
        self.assertIn('public SharedPlugin __pl_callvote_core =', header)
        self.assertIn('name = CALLVOTE_CORE_LIBRARY,', header)
        self.assertIn('file = "callvote_core.smx",', header)
        self.assertIn('public void __pl_callvote_core_SetNTVOptional()', header)
        self.assertIn('CreateConVar("sm_callvote_core_enable"', provider)
        self.assertIn('#define VOTE_GAMEDATA "callvote_core.games"', provider)
        natives = re.findall(r'^native \w+ (\w+)\(', header, re.M)
        forwards = re.findall(r'^forward \w+ (\w+)\(', header, re.M)
        self.assertEqual(len(natives), 4)
        self.assertEqual(len(forwards), 5)
        self.assertTrue(all(name.startswith('CallVoteCore_') for name in natives + forwards))
        self.assertCountEqual(natives, re.findall(r'CreateNative\("(\w+)"', provider))
        self.assertCountEqual(natives, re.findall(r'MarkNativeAsOptional\("(\w+)"', header))
        self.assertCountEqual(forwards, re.findall(r'(?:new GlobalForward|CreateGlobalForward)\("(\w+)"', provider))
        self.assertIn('GetFunctionByName(policy.plugin, "CallVoteCore_OnRequest_Pre")', state)

    def test_gamedata_only_selects_the_six_server_symbols(self):
        text = (SM / "gamedata/callvote_core.games.txt").read_text()
        tokens = re.findall(r'"([^"]*)"', re.sub(r'//.*', '', text))
        self.assertEqual(tokens[:3], ["Games", "left4dead2", "Signatures"])
        self.assertEqual(len(tokens), 3 + 7 * len(METHODS))
        patterns = set()
        for i, (_, method, args) in enumerate(METHODS):
            symbol = f"@_ZN15CVoteController{len(method)}{method}{args}"
            start = 3 + 7 * i
            self.assertEqual(tokens[start:start + 6],
                             [f"CallVoteCore_{method}", "library", "server", "linux", symbol, "windows"])
            pattern = tokens[start + 6]
            self.assertRegex(pattern, r"^(?:\\x[0-9A-Fa-f]{2})+$")
            signature = bytes.fromhex(pattern.replace(r"\x", ""))
            self.assertTrue(signature.strip(b"*"))
            self.assertNotIn(signature, patterns)
            patterns.add(signature)

    def test_indices_bind_the_expected_signatures(self):
        source = (SM / "scripting/callvote_core/detours.sp").read_text()
        indices = re.findall(r'\bVoteHook_(\w+)\b', source.split("};", 1)[0])
        keys = re.findall(r'"CallVoteCore_(\w+)"', source)
        self.assertEqual(indices, [index for index, _, _ in METHODS])
        self.assertEqual(keys, [method for _, method, _ in METHODS])

    def test_pre_and_post_coverage(self):
        for path, posts in (
            (SM / "scripting/callvote_core/hooks.sp", {"Create", "Cast", "Think"}),
            (ROOT / "tests/runtime/callvote_core_probe.sp", {"Create", "Cast", "Reset", "Think"}),
        ):
            with self.subTest(plugin=path.name):
                hooks = re.findall(r'SetVoteCallbacks\(VoteHook_(\w+),\s*(\w+)(?:,\s*(\w+))?\)', path.read_text())
                self.assertCountEqual([key for key, _, _ in hooks], [key for key, _, _ in METHODS])
                self.assertEqual({key for key, _, post in hooks if post}, posts)
                self.assertNotIn("INVALID_FUNCTION", [cb for _, pre, post in hooks for cb in (pre, post)])
