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
    def test_gamedata_only_selects_the_six_server_symbols(self):
        text = (SM / "gamedata/l4d2_votes.games.txt").read_text()
        tokens = re.findall(r'"([^"]*)"', re.sub(r'//.*', '', text))
        expected = ["Games", "left4dead2", "Signatures"]
        for _, method, args in METHODS:
            symbol = f"@_ZN15CVoteController{len(method)}{method}{args}"
            expected.extend([f"L4D2Votes_{method}", "library", "server", "linux", symbol])
        self.assertEqual(tokens, expected)

    def test_indices_bind_the_expected_signatures(self):
        source = (SM / "scripting/callvote_core/detours.sp").read_text()
        indices = re.findall(r'\bVoteHook_(\w+)\b', source.split("};", 1)[0])
        keys = re.findall(r'"L4D2Votes_(\w+)"', source)
        self.assertEqual(indices, [index for index, _, _ in METHODS])
        self.assertEqual(keys, [method for _, method, _ in METHODS])

    def test_pre_and_post_coverage(self):
        for path, posts in (
            (SM / "scripting/callvote_core/hooks.sp", {"Create", "Cast", "Think"}),
            (ROOT / "tests/runtime/l4d2_votes_probe.sp", {"Create", "Cast", "Reset", "Think"}),
        ):
            with self.subTest(plugin=path.name):
                hooks = re.findall(r'SetVoteCallbacks\(VoteHook_(\w+),\s*(\w+)(?:,\s*(\w+))?\)', path.read_text())
                self.assertCountEqual([key for key, _, _ in hooks], [key for key, _, _ in METHODS])
                self.assertEqual({key for key, _, post in hooks if post}, posts)
                self.assertNotIn("INVALID_FUNCTION", [cb for _, pre, post in hooks for cb in (pre, post)])
