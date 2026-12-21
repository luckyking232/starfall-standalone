"""Compose the local account runtime as one plain APK resource."""
from __future__ import annotations

import argparse
import json
import math
import os
from pathlib import Path
import subprocess
import sys
import tempfile

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from tools import apk_directory, project_inputs

ROOT = Path(__file__).resolve().parents[1]


def literal(text: str) -> str:
    equals = ""
    while "]" + equals + "]" in text:
        equals += "="
    return "[" + equals + "[" + text + "]" + equals + "]"


def test_slot_seed() -> str:
    """Build from the repository seed and frozen tables only, never from device saves."""
    from tools.toolchain import lua_command
    data = b""
    for script, *args in (("max_roster", "max"), ("progress_slot", "keep"), ("full_test_slot",)):
        result = subprocess.run([lua_command(), "-E", f"tools/{script}.lua", *args],
                                cwd=ROOT, input=data, stdout=subprocess.PIPE)
        if result.returncode:
            raise ValueError(f"{script} failed. Check the prepared D415 reference tables.")
        data = result.stdout
    return data.decode("utf-8")


def compose(runtime: Path, seed: Path, story_text: Path | None = None, *,
            include_test_slot: bool = False, include_account_import: bool = False) -> bytes:
    seed_text = seed.read_text(encoding="utf-8")
    def integer(token: str) -> int:
        value = int(token)
        if not -(1 << 63) <= value < (1 << 63):
            raise ValueError("seed integer is outside signed 64-bit range")
        return value

    def real(token: str) -> float:
        value = float(token)
        if not math.isfinite(value):
            raise ValueError("seed real number must be finite")
        return value

    def constant(token: str):
        raise ValueError(f"invalid JSON constant: {token}")

    if not isinstance(json.loads(seed_text, parse_int=integer, parse_float=real, parse_constant=constant), dict):
        raise ValueError("local seed must be a JSON object")
    sources = {name: (runtime / (name + ".lua")).read_text(encoding="utf-8") for name in
               ("StandaloneJson", "StandaloneItems", "PackedStore", "StandaloneWallet", "StandaloneEnergy",
                "StandaloneClock", "StandaloneBootstrap",
                "StandaloneSlots", "StandaloneSaveMenu", "StandaloneSaveView", "StandaloneMembers", "StandaloneTeams",
                "StandaloneGrowth", "StandaloneBadges", "StandaloneStory", "StandaloneGuild",
                "StandaloneGuildBattle", "StandaloneMainline", "StandaloneDungeons", "StandaloneTutorial", "StandaloneTowers", "StandaloneCarnival", "StandaloneEncounters", "StandaloneSocial", "StandaloneOptions", "StandaloneSeals", "StandaloneSealSynthesis",
                "StandaloneMail", "StandaloneNotices", "StandaloneRewards", "StandaloneShop",
                "StandalonePassport", "StandalonePurchase", "StandaloneMarketView",
                "StandaloneGachaCatalog", "StandaloneGacha", "StandaloneDailySupply", "StandaloneInitialSign",
                "StandalonePlayer", "StandalonePackages", "StandaloneDailyTasks", "StandaloneTrials", "StandaloneActivities", "StandaloneFestivals", "StandaloneRogue", "StandaloneDepths",
                "StandaloneLocalization", "StandaloneJpScripts", "StandaloneActivityStage")}
    def module(name: str) -> str:
        return "(function()\n" + sources[name] + "\nend)()"
    source = '''local root = CS.UnityEngine.Application.persistentDataPath
local standalone = root .. "/StarfallStandalone/"
local function mkdir(path)
  return CS.System.IO.Directory.CreateDirectory(path) ~= nil
end
mkdir(standalone .. "diagnostics")
local function trace(message)
  local file = io.open(standalone .. "diagnostics/lua.log", "a")
  if file then file:write(message .. "\\n"); file:close() end
end
trace("entry packed")
local ok, failure = xpcall(function()
  CS.xasset.Assets.Updatable = false
  CS.SDKManager.Instance.UseSDK = false
  local JpScripts = ''' + module("StandaloneJpScripts") + '''
  JpScripts.install(trace)
  require("LoginMgr")
  require("LoginData")
  require("LoginService")
'''
    source += "  local json = " + module("StandaloneJson") + "\n"
    source += "  local seed = json.decode(" + literal(seed_text) + ")\n"
    source += "  local Store = " + module("PackedStore") + "\n"
    source += "  local Items = " + module("StandaloneItems") + "\n"
    source += "  local Wallet = " + module("StandaloneWallet") + "\n"
    source += "  local Energy = " + module("StandaloneEnergy") + "\n"
    source += "  local Supply = " + module("StandaloneDailySupply") + "\n"
    source += "  local InitialSign = " + module("StandaloneInitialSign") + "\n"
    source += "  local Player = " + module("StandalonePlayer") + "\n"
    source += "  local Packages = " + module("StandalonePackages") + "\n"
    source += "  local Daily = " + module("StandaloneDailyTasks") + "\n"
    source += "  local Trials = " + module("StandaloneTrials") + "\n"
    source += "  local Rogue = " + module("StandaloneRogue") + "\n  local Depths = " + module("StandaloneDepths") + "\n"
    source += "  local Festivals = " + module("StandaloneFestivals") + "\n"
    source += "  local Activities = " + module("StandaloneActivities") + "\n"
    source += "  local Clock = " + module("StandaloneClock") + "\n"
    source += "  local Bootstrap = " + module("StandaloneBootstrap") + "\n"
    source += "  local Slots = " + module("StandaloneSlots") + "\n"
    source += "  local Menu = " + module("StandaloneSaveMenu") + "\n"
    source += "  local View = " + module("StandaloneSaveView") + "\n  View.festivals=Festivals\n"
    if story_text is not None:
        from tools.story_reader import chapters
        source += "  View.parsePages = json.decode\n  View.books = {\n"
        for chapter in chapters(story_text):
            data = json.dumps(chapter["pages"], ensure_ascii=False, separators=(",", ":"))
            source += "    {" + literal(chapter["name"]) + "," + literal(data) + "},\n"
        source += "  }\n"
    source += "  local Members = " + module("StandaloneMembers") + "\n"
    source += "  local Teams = " + module("StandaloneTeams") + "\n"
    source += "  local Mail = " + module("StandaloneMail") + "\n"
    source += "  local Notices = " + module("StandaloneNotices") + "\n"
    source += "  local Rewards = " + module("StandaloneRewards") + "\n"
    source += "  local Shop = " + module("StandaloneShop") + "\n"
    source += "  local Passport = " + module("StandalonePassport") + "\n"
    source += "  local Purchase = " + module("StandalonePurchase") + "\n"
    source += "  local MarketView = " + module("StandaloneMarketView") + "\n"
    source += "  local Growth = " + module("StandaloneGrowth") + "\n"
    source += "  local Localization = " + module("StandaloneLocalization") + "\n"
    source += "  local GachaCatalog = " + module("StandaloneGachaCatalog") + "\n"
    source += "  local Gacha = " + module("StandaloneGacha") + "\n"
    source += "  local Badges = " + module("StandaloneBadges") + "\n"
    source += "  local Story = " + module("StandaloneStory") + "\n"
    source += "  local Guild = " + module("StandaloneGuild") + "\n"
    source += "  local GuildBattle = " + module("StandaloneGuildBattle") + "\n"
    source += "  local Mainline = " + module("StandaloneMainline") + "\n"
    source += "  local Dungeons = " + module("StandaloneDungeons") + "\n"
    source += "  local Tutorial = " + module("StandaloneTutorial") + "\n"
    source += "  local Towers = " + module("StandaloneTowers") + "\n"
    source += "  local Carnival = " + module("StandaloneCarnival") + "\n"
    source += "  local Encounters = " + module("StandaloneEncounters") + "\n"
    source += "  local Options = " + module("StandaloneOptions") + "\n"
    source += "  local Social = " + module("StandaloneSocial") + "\n"
    source += "  local Seals = " + module("StandaloneSeals") + "\n"
    source += "  local Synthesis = " + module("StandaloneSealSynthesis") + "\n"
    source += "  local ActivityStage = " + module("StandaloneActivityStage") + "\n"
    source += '''  local function validate(profile)
    return Bootstrap.validProfile(profile, json) and Members.valid(profile, json) and Teams.valid(profile, json)
      and Items.valid(profile, json) and Energy.valid(profile, json)
      and Growth.valid(profile, json) and Badges.valid(profile, json)
      and Story.valid(profile, json) and Guild.valid(profile, json)
      and GuildBattle.valid(profile, json) and Seals.valid(profile, json)
      and Mail.valid(profile, json) and Rewards.valid(profile, json)
      and Shop.valid(profile, json) and Passport.valid(profile, json) and Purchase.valid(profile, json)
      and Gacha.valid(profile, json, GachaCatalog)
      and Daily.valid(profile, json) and Dungeons.valid(profile, json)
      and Tutorial.valid(profile, json) and Towers.valid(profile, json) and Social.valid(profile, json)
      and Carnival.valid(profile, json) and Encounters.valid(profile, json) and Options.valid(profile, json)
      and Supply.valid(profile, json) and InitialSign.valid(profile, json) and Player.valid(profile, json)
      and ActivityStage.valid(profile, json)
  end
  local function factory(id)
    return Store.new(root, json, seed, mkdir, validate, Bootstrap.migrateLegacy, id, Tutorial.create)
  end
  local slots = Slots.new(factory)
  local clock = Clock.new()
'''
    sources["StandaloneImportAndroid"] = (runtime / "StandaloneImportAndroid.lua").read_text(encoding="utf-8")
    sources["StandaloneDocuments"] = (runtime / "StandaloneDocuments.lua").read_text(encoding="utf-8")
    source += "  local ImportAndroid = " + module("StandaloneImportAndroid") + "\n"
    source += "  local Documents = " + module("StandaloneDocuments") + "\n"
    source += "  slots.documents = Documents.new(standalone, function() ImportAndroid(trace, true) end)\n"
    if include_account_import:
        sources["StandaloneImport"] = (runtime / "StandaloneImport.lua").read_text(encoding="utf-8")
        source += "  local Import = " + module("StandaloneImport") + "\n"
        source += "  slots.importer = Import.new(standalone, json, seed, validate, function() ImportAndroid(trace) end)\n"
    if include_test_slot:
        source += "  slots.testProfile = function()\n    local p = json.decode(" + literal(test_slot_seed()) + ")\n"
        source += '''    local now = clock:now()
    p.actor.createStamp = now - 30 * 86400
    p.mountain.since, p.mountain.up = now - 14400, now - 15000
    p.mountain.reset = clock:start("day", now) + 86400
    Encounters.settle(p, {clock=clock, json=json}, now)
    p.encounters.raid.difficulty = 9
    local week = clock:start("week", now)
    p.abyssWeek.start, p.depths.period.start, p.rogue.week = week, week, week
    return p
  end
'''
    source += '''
  -- T04: one calendar shared by every system: the instance answers "what time
  -- is it" and the module turns that single reading into the period keys.
  local shared = {items=Items, wallet=Wallet, energy=Energy, clock=clock, clockModule=Clock,
    mail=Mail, notices=Notices, json=json, clearHomeStage=View.clearHomeStage,
    rewards=Rewards, shop=Shop, passport=Passport, purchase=Purchase, marketView=MarketView, trace=trace,
    gachaCatalog=GachaCatalog, supply=Supply, initialSign=InitialSign, stagePassed=Bootstrap.stagePassed,
    refreshActivity=Supply.refreshHome, player=Player, dailyTasks=Daily, battle=GuildBattle, mainline=Mainline,
    dungeons=Dungeons, tutorial=Tutorial, towers=Towers, social=Social,
    options=Options, carnival=Carnival, encounters=Encounters,
    activities=Activities, festivals=Festivals, rogue=Rogue, depths=Depths, trials=Trials,
    growth=Growth, members=Members, teams=Teams, badges=Badges, badgeRules=Badges.localRules,
    story=Story, guild=Guild, seals=Seals, sealSynthesis=Synthesis, sealRules=Synthesis.localRules,
    activityStage=ActivityStage, localization=Localization,
    limits={[Energy.ENERGY_ITEM]=Energy.overflow}}
  shared.card = function(profile, id) return Growth.card(profile, id, shared) end
  Bootstrap.install(factory(1), trace, Menu.new(slots, View, trace), json,
    {Members, Teams, Wallet, Energy, Growth, Badges, Story, Guild, Mainline, Dungeons, GuildBattle, Seals, Mail,
      Rewards, Shop, Passport, Purchase, Gacha, Supply, InitialSign, Player, Packages, Daily,
      Activities, Festivals, Rogue, Depths, Tutorial, Towers,
      Carnival, Encounters, Social, Options, ActivityStage}, shared)
end, debug.traceback)
if not ok then
  trace("entry-error " .. tostring(failure))
  error(failure, 0)
end
'''
    return source.encode("utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runtime", type=Path, default=ROOT / "runtime")
    parser.add_argument("--seed", type=Path, default=ROOT / "config/local-seed.json")
    parser.add_argument("--include-test-slot", action="store_true",
                        help="Include a separate full-progress QA slot (requires prepared D415 tables)")
    parser.add_argument("--with-account-import", action="store_true", help="Add the consent-based Android import entry")
    parser.add_argument("--story-text", type=Path, help="Optional local 30-chapter Chinese transcription")
    parser.add_argument("--output", type=Path, default=ROOT / ".local/packed-build/standalone.lua")
    args = parser.parse_args()
    roots = (project_inputs.base_root(), project_inputs.BASE_ROOT,
             project_inputs.resource_root(), ROOT / "resources/game")

    def runtime_output(path: Path) -> Path:
        for root in dict.fromkeys(roots):
            path = apk_directory.separate_output(apk_directory.checked_path(root), path, "runtime output")
        return path

    try:
        output = runtime_output(args.output)
        payload = compose(args.runtime, args.seed, args.story_text, include_test_slot=args.include_test_slot,
                          include_account_import=args.with_account_import)
        output = runtime_output(output)
        output.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix=".runtime-", dir=output.parent) as directory:
            temporary = Path(directory) / output.name
            temporary.write_bytes(payload)
            os.replace(temporary, runtime_output(output))
    except (OSError, ValueError) as error:
        parser.exit(1, f"{parser.prog}: {error}\n")
    print(f"Composed {len(payload)} bytes: {args.output}")


if __name__ == "__main__":
    main()
