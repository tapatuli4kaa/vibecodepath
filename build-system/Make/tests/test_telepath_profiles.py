"""a settings profile holds every option of telepath's, with the default the option itself has.

the options are declared in TelegramCore's `TelepathFlags*.swift` and TelegramUIPreferences' `TelepathSettings.swift`,
the profile's list in SettingsUI's `TelepathProfileOptions.swift`. run with
`python3 -m unittest discover -s build-system/Make/tests`.
"""

from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[3]
FLAGS = ROOT / "submodules" / "TelegramCore" / "Sources" / "Telepath"
SETTINGS = ROOT / "submodules" / "TelegramUIPreferences" / "Sources" / "TelepathSettings.swift"
PROFILE = ROOT / "submodules" / "SettingsUI" / "Sources" / "TelepathProfileOptions.swift"
STRINGS = ROOT / "submodules" / "TelegramPresentationData" / "Sources"

# what belongs to one account or device, or is bookkeeping, and so stays out of profiles.
LEFT_OUT = {
    "appIcon",
    "defaultSendAsPeerId",
    "mediaOriginTargetId",
    "notificationsDisabledAccounts",
    "roundVideoOriginTargetId",
    "secondsInTimesRevision",
    "voiceOriginTargetId",
}
ENUM_DEFAULTS = {"AllChatsTitle.automatic.rawValue": "0", "MenuLanguage.automatic.rawValue": "0"}


def declared():
    result = {}
    for path in sorted(FLAGS.glob("TelepathFlags*.swift")):
        for kind, name, default in re.findall(r'\b(bool|int|string)\("([A-Za-z0-9]+)", ([^)]+)\)', path.read_text(encoding="utf-8")):
            result[name] = (kind, ENUM_DEFAULTS.get(default, default))
    for name in LEFT_OUT:
        result.pop(name, None)
    for name, default in re.findall(r'Key\(name: "(telepath\.[A-Za-z]+)", defaultValue: (\w+)\)', SETTINGS.read_text(encoding="utf-8")):
        result[name] = ("bool", default)
    result["telepath.showMessageSeconds"] = ("bool", "false")
    return result


def listed():
    text = PROFILE.read_text(encoding="utf-8")
    text = text[text.index("func telepathProfileOptions("):text.index("// MARK: - Values")]
    return re.findall(r'b\.(bool|int|string)\((?:key: )?"([A-Za-z0-9.]+)", ("[^"]*"|\w+), ', text), text


class TelepathProfilesTest(unittest.TestCase):
    def test_every_option_is_listed_with_its_default(self):
        entries, _ = listed()
        names = [name for _, name, _ in entries]
        self.assertEqual(len(names), len(set(names)), "an option is listed twice")
        self.assertEqual({name: (kind, default) for kind, name, default in entries}, declared())

    def test_titles_exist(self):
        _, text = listed()
        strings = "".join(path.read_text(encoding="utf-8") for path in STRINGS.glob("TelepathStrings*.swift"))
        properties = set(re.findall(r"public var (\w+): String\b", strings))
        self.assertEqual(set(re.findall(r"\bstrings\.(\w+)", text)) - properties, set(), "no such texts")


if __name__ == "__main__":
    unittest.main()
