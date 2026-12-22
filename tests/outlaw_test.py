"""Outlaw out of the game: its Lua runs in a real Lua 5.1 (lupa) against a stand-in of the WoW API.

    python tests/outlaw_test.py
"""
import os
import unittest

from lupa import lua51

ADDON = os.environ.get("OUTLAW_DIR") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
FILES = ("Locales.lua", "Outlaw.lua")

API = r"""
W = { locale = "frFR", chat = {}, addon = {}, frames = {}, group = {}, now = 1000,
      levels = { player = 12, party1 = 12, party2 = 13 }, classes = { player = "MAGE", party1 = "PRIEST", party2 = "HUNTER" } }
local Wd = W
function GetLocale() return Wd.locale end
function GetTime() return Wd.now end
time, date = os.time, os.date
strsub, strlower = string.sub, string.lower
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function strsplit(sep, s)
  local out = {}
  for part in (s .. sep):gmatch("(.-)%" .. sep) do out[#out + 1] = part end
  return unpack(out)
end
function Ambiguate(name) return (name:gsub("%-.*$", "")) end
function UnitName(unit)
  if unit == "player" then return "Moi" end
  local n = unit:match("^party(%d)$")
  return n and Wd.group[tonumber(n)] or nil
end
function UnitExists(unit) return UnitName(unit) ~= nil end
function UnitIsPlayer(unit) return UnitExists(unit) end
function UnitGUID(unit) local n = UnitName(unit); return n and ("Player-" .. n) or nil end
function UnitLevel(unit) return Wd.levels[unit] or 10 end
function UnitClass(unit) local c = Wd.classes[unit] or "MAGE"; return c, c end
function UnitHealth() return 90 end
function UnitHealthMax() return 100 end
function UnitIsDeadOrGhost() return false end
function UnitIsConnected() return true end
function UnitPowerType() return Wd.power or 0 end
function UnitXP() return 50 end
function UnitXPMax() return 100 end
function UnitCanAttack() return false end
function UnitIsEnemy() return false end
function GetMoney() return 12345 end
function GetNumUnspentTalents() return 0 end
function GetSubZoneText() return "Mine de Goldshire" end
function GetZoneText() return "Forêt d'Elwynn" end
function GetInventoryItemCount() return 0 end
function GetInventoryItemDurability() return 50, 100 end
function GetNumGroupMembers() return #Wd.group + (#Wd.group > 0 and 1 or 0) end
function IsInGroup() return #Wd.group > 0 end
function IsInRaid() return false end
function PlaySound() Wd.sounds = (Wd.sounds or 0) + 1 end
function IsInInstance() return Wd.instance ~= nil, Wd.instance or "none" end
C_Container = { GetContainerNumSlots = function() return 0 end }
C_Item = { GetItemCount = function() return 0 end }
C_QuestLog = { GetNumQuestWatches = function() return 0 end, GetQuestIDForQuestWatchIndex = function() end,
               GetNumQuestLogEntries = function() return 0 end, GetInfo = function() end,
               GetQuestObjectives = function() return {} end, GetTitleForQuestID = function() end }
C_ChatInfo = {
  RegisterAddonMessagePrefix = function() return true end,
  SendAddonMessage = function(prefix, text, channel) Wd.addon[#Wd.addon + 1] = text end,
}
C_Timer = { After = function() end, NewTicker = function() end }
RAID_CLASS_COLORS = setmetatable({}, { __index = function() return { r = 1, g = 1, b = 1 } end })
DEFAULT_CHAT_FRAME = { AddMessage = function(_, s) Wd.chat[#Wd.chat + 1] = s end }
local function frame(name)
  local f = { scripts = {}, shown = true }
  setmetatable(f, { __index = function(t, k)
    return function(self, ...)
      local called = rawget(self, "called") or {}
      rawset(self, "called", called)
      called[k] = select("#", ...) > 0 and (...) or true
      if k == "SetScript" then local what, fn = ...; self.scripts[what] = fn
      elseif k == "Show" then self.shown = true
      elseif k == "Hide" then
        self.shown = false
        if self.scripts.OnHide then self.scripts.OnHide(self) end
      elseif k == "SetShown" then self.shown = (...) and true or false
      elseif k == "IsShown" then return self.shown
      elseif k == "SetText" then self.text = (...)
      elseif k == "GetText" then return self.text
      elseif k == "GetStringHeight" then return Wd.textH or 12
      elseif k == "GetPoint" then return "CENTER", nil, "CENTER", 0, 0
      elseif k == "CreateFontString" or k == "CreateTexture" then return frame()
      end
    end
  end })
  if name then _G[name] = f end
  Wd.frames[#Wd.frames + 1] = f
  return f
end
function CreateFrame(kind, name, parent, tpl) local f = frame(name); f.tpl = tpl; f.parent = parent; return f end
UISpecialFrames = {}
UIParent = frame()
GameTooltip = frame()
SlashCmdList = {}
function fire(event, ...)
  for _, f in ipairs(Wd.frames) do
    if f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end
-- the group window's rows, in order (each has its own name/gold/warn/zone texts)
function rows()
  local out = {}
  for _, f in ipairs(Wd.frames) do if rawget(f, "warn") then out[#out + 1] = f end end
  return out
end
function rowText(i, field) local r = rows()[i]; local fs = rawget(r, field); return fs.text or "" end
"""


def load(before=None):
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(API)
    if before:
        lua.execute(before)
    ns = lua.table()  # one namespace for all files, like the game
    for name in FILES:
        with open(os.path.join(ADDON, name), encoding="utf-8") as f:
            chunk = lua.eval("function(src, name) return assert(loadstring(src, name)) end")(f.read(), name)
        chunk("Outlaw", ns)
    g = lua.globals()
    g.OutlawDB = lua.table_from({"splashSeen": True})
    g.fire("ADDON_LOADED", "Outlaw")
    g.fire("PLAYER_ENTERING_WORLD")
    return lua


class Outlaw(unittest.TestCase):
    def setUp(self, locale="frFR"):
        self.lua = load('W.locale = "%s"; W.group[1] = "Grum"' % locale)
        self.g = self.lua.globals()

    def tearDown(self):
        # Safe() swallows Lua errors into one chat line: a test must never hide one
        self.assertFalse([s for s in self.chat() if "Erreur interne" in s])

    def later(self, seconds):
        self.g.W.now = self.g.W.now + seconds
        self.g.fire("GROUP_ROSTER_UPDATE")  # redraws the window, like its 0.5 s ticker

    def row(self, i):
        return {k: self.g.rowText(i, k) for k in ("name", "level", "gold", "talent", "deaths", "warn", "zone")}

    def chat(self):
        return list(self.g.W.chat.values())

    def test_member_without_outlaw_says_so_instead_of_question_marks(self):
        self.later(11)
        grum = self.row(2)
        self.assertIn("Pas d'Outlaw", grum["warn"])
        self.assertIn("|cff9d9d9d", grum["warn"])  # grey, not the orange of a real warning
        self.assertEqual(grum["gold"], "")
        self.assertEqual(grum["zone"], "")
        self.assertNotIn("?", "".join(grum.values()))
        self.assertIn("Lvl 12", grum["level"])  # native, still shown

    def test_told_once_that_each_member_needs_the_addon(self):
        self.later(11)
        self.later(5)
        self.g.W.group[2] = "Lyra"
        self.later(11)
        notices = [s for s in self.chat() if "Sans Outlaw" in s]
        self.assertEqual(len(notices), 1)
        self.assertIn("Grum", notices[0])
        self.assertIn("membres qui ont l'addon", notices[0])

    def test_no_verdict_before_the_grace_period(self):
        self.later(2)
        self.assertNotIn("Outlaw", self.row(2)["warn"])
        self.assertFalse([s for s in self.chat() if "Sans Outlaw" in s])

    def test_member_with_outlaw_keeps_gold_zone_and_supplies(self):
        self.g.fire("CHAT_MSG_ADDON", "OUTLAW", "S^12^40^50000^0^1^PRIEST^Mine de Goldshire^Forêt d'Elwynn", "PARTY", "Grum")
        self.g.fire("CHAT_MSG_ADDON", "OUTLAW", "R^9^2^-1^-1^80", "PARTY", "Grum")
        self.later(11)
        grum = self.row(2)
        self.assertNotIn("Outlaw", grum["warn"])
        self.assertIn("Eau 2", grum["warn"])
        self.assertIn("5", grum["gold"])
        self.assertIn("Mine de Goldshire", grum["zone"])
        self.assertIn("Lvl 12 - 40%", grum["level"])

    def test_english_client(self):
        self.setUp("enUS")
        self.later(11)
        self.assertIn("No Outlaw", self.row(2)["warn"])
        self.assertTrue([s for s in self.chat() if "No Outlaw: Grum" in s and "members who have the addon" in s])

    def test_simulated_group_shows_a_member_without_outlaw(self):
        self.g.SlashCmdList.OUTLAW("test")
        names = [self.row(i)["name"] for i in range(1, 6)]
        self.assertTrue(any("Grum" in n for n in names))
        grum = self.row([i for i, n in enumerate(names, 1) if "Grum" in n][0])
        self.assertIn("Pas d'Outlaw", grum["warn"])

    # --- 1.2.0 -------------------------------------------------------------

    def test_every_locale_has_every_key_with_the_same_format_codes(self):
        import re
        codes = lambda s: re.findall(r"%[sd]", s.replace("%%", ""))

        def table(locale):
            lua = lua51.LuaRuntime()
            lua.execute('function GetLocale() return "%s" end' % locale)
            ns = lua.table()
            with open(os.path.join(ADDON, "Locales.lua"), encoding="utf-8") as fh:
                src = fh.read()
            lua.eval("function(src) return assert(loadstring(src, 'Locales.lua')) end")(src)("Outlaw", ns)
            return {k: v for k, v in ns.L.items()}  # raw keys only: the metatable fallback is not iterated

        base = table("enUS")
        self.assertGreater(len(base), 60)
        for loc in ("frFR", "deDE", "esES", "esMX", "itIT", "ptBR", "ruRU", "koKR", "zhCN", "zhTW"):
            t = table(loc)
            self.assertEqual(sorted(set(base) - set(t)), [], loc + " lacks keys")
            for k, v in base.items():
                self.assertEqual(codes(v), codes(t[k]), "%s.%s" % (loc, k))
                self.assertTrue(t[k].strip(), "%s.%s empty" % (loc, k))

    def test_each_client_language_reads_its_own_text(self):
        for loc, word in (("deDE", "Kein Outlaw"), ("esMX", "Sin Outlaw"), ("koKR", "Outlaw 없음"),
                          ("zhTW", "無 Outlaw"), ("ruRU", "Нет Outlaw"), ("xxXX", "No Outlaw")):
            self.setUp(loc)
            self.later(11)
            self.assertIn(word, self.row(2)["warn"], loc)

    def test_mute_silences_the_sound_not_the_banner(self):
        self.g.SlashCmdList.OUTLAW("mute")
        self.g.W.sounds = 0
        self.g.SlashCmdList.OUTLAW("test")  # fires a PvP alert
        self.assertEqual(self.g.W.sounds, 0)
        self.assertTrue(self.g.OutlawBanner.shown)
        self.assertTrue(self.g.OutlawDB.mute)
        self.g.SlashCmdList.OUTLAW("mute")  # sounds back on
        self.g.SlashCmdList.OUTLAW("test")  # leaves the test mode
        self.g.SlashCmdList.OUTLAW("test")  # enters it again: one more alert
        self.assertGreater(self.g.W.sounds, 0)

    def test_no_pvp_alert_in_a_battleground_or_arena(self):
        for kind, alerts in (("pvp", 0), ("arena", 0), ("party", 1), (None, 1)):
            self.setUp()
            self.g.W.instance = kind
            self.g.fire("CHAT_MSG_ADDON", "OUTLAW", "PVP^Grum^Mine", "PARTY", "Grum")
            self.assertEqual(len([s for s in self.chat() if "ALERTE PVP" in s]), alerts, kind)

    def test_quest_line_is_cut_on_a_character_boundary(self):
        # "é" is 2 bytes: a 250-byte cut lands inside one when the prefix is odd-length
        for title in ("é" * 200, "a" + "é" * 200, "日本語" * 60):
            self.lua = load("""W.group[1] = "Grum"; W.locale = "frFR"
                C_Timer.After = function(_, fn) fn() end
                C_QuestLog.GetNumQuestWatches = function() return 1 end
                C_QuestLog.GetQuestIDForQuestWatchIndex = function() return 7 end
                C_QuestLog.GetTitleForQuestID = function() return "%s" end""" % title)
            self.g = self.lua.globals()
            lines = [s for s in self.g.W.addon.values() if s.startswith("Q^")]
            self.assertEqual(len(lines), 1)
            raw = lines[0].encode("utf-8")  # a split character would not even have decoded
            self.assertLessEqual(len(raw), 250)
            self.assertGreaterEqual(len(raw), 247)

    def test_druid_in_a_form_keeps_the_drink_warning(self):
        for cls, power, drink in (("DRUID", 1, "0"), ("DRUID", 3, "0"), ("MAGE", 0, "0"), ("WARRIOR", 1, "-1"), ("ROGUE", 3, "-1")):
            self.lua = load("""W.group[1] = "Grum"; W.classes.player = "%s"; W.power = %d
                C_Timer.After = function(_, fn) fn() end""" % (cls, power))
            self.g = self.lua.globals()
            res = [s for s in self.g.W.addon.values() if s.startswith("R^")]
            self.assertTrue(res, cls)
            self.assertEqual(res[-1].split("^")[2], drink, "%s power %d" % (cls, power))

    def test_splash_closes_with_esc_and_the_x_and_is_not_shown_again(self):
        self.g.OutlawDB.splashSeen = None
        self.g.SlashCmdList.OUTLAW("splash")
        splash = self.g.OutlawSplash
        self.assertTrue(splash.shown)
        self.assertIn("OutlawSplash", list(self.g.UISpecialFrames.values()))  # Esc
        same = self.lua.eval("function(a, b) return a == b end")  # python proxies are not identical
        x = [f for f in self.g.W.frames.values() if f.tpl == "UIPanelCloseButton" and same(f.parent, splash)]
        self.assertEqual(len(x), 1)
        x[0].scripts["OnClick"](x[0])
        self.assertFalse(splash.shown)
        self.assertTrue(self.g.OutlawDB.splashSeen)

    def test_long_alert_grows_the_banner_and_stays_on_screen(self):
        self.g.W.textH = 60  # three wrapped lines
        self.g.SlashCmdList.OUTLAW("test")
        banner = self.g.OutlawBanner
        self.assertEqual(banner.called.SetHeight, 72)
        self.assertTrue(banner.called.SetClampedToScreen)
        self.g.W.textH = 12
        self.g.SlashCmdList.OUTLAW("test")
        self.g.SlashCmdList.OUTLAW("test")
        self.assertEqual(banner.called.SetHeight, 24)

    def test_one_hello_line_at_the_first_login_only(self):
        self.lua = load("W.group = {}; C_Timer.After = function(_, fn) fn() end")
        self.g = self.lua.globals()
        self.assertEqual(len([s for s in self.chat() if "/outlaw mu" in s]), 1)
        self.assertTrue(self.g.OutlawDB.hinted)

    # --- 1.3.0 -------------------------------------------------------------

    def test_squad_summary_footer_and_lock(self):
        self.g.fire("CHAT_MSG_ADDON", "OUTLAW", "S^14^40^50000^0^2^PRIEST^Mine^Elwynn", "PARTY", "Grum")
        footer = self.g.OutlawFrame.footerText.text
        self.assertIn("12.0", footer)  # player=12, party1=12 (native UnitLevel)
        self.assertIn("6", footer)     # 1g 23s 45c + 5g = 6g 23s 45c
        self.assertIn("2", footer)     # 2 total deaths
        self.g.SlashCmdList.OUTLAW("lock")
        self.assertTrue(self.g.OutlawDB.locked)
        self.g.SlashCmdList.OUTLAW("lock")
        self.assertFalse(self.g.OutlawDB.locked)

    def test_interactive_kos_window_add_and_remove(self):
        self.g.SlashCmdList.OUTLAW("kos add Ragnaros")
        self.g.SlashCmdList.OUTLAW("kos ui")
        kos = self.g.OutlawKOSFrame
        self.assertTrue(kos.shown)
        self.assertIn("OutlawKOSFrame", list(self.g.UISpecialFrames.values()))
        self.assertIn("Ragnaros", kos.entries[1].name.text)
        # Clicking X removes the entry and updates the window.
        del_btn = kos.entries[1]["del"]
        del_btn.scripts["OnClick"](del_btn)
        self.assertIsNone(self.g.OutlawDB.kos["Ragnaros"])
        self.assertTrue(kos.empty.shown)

    def test_toc_compartment_and_author(self):
        lua = load("""
          AddonCompartmentFrame = setmetatable({}, { __index = function(_, k) error("taint:" .. k) end })
        """)
        with open(os.path.join(ADDON, "Outlaw.toc"), encoding="utf-8") as f:
            toc = dict(l[3:].strip().split(": ", 1) for l in f if l.startswith("## ") and ": " in l)
        self.assertEqual(toc["Author"], "Ludus")
        g = lua.globals()
        click = g[toc["AddonCompartmentFunc"]]
        enter = g[toc["AddonCompartmentFuncOnEnter"]]
        leave = g[toc["AddonCompartmentFuncOnLeave"]]
        self.assertTrue(click and enter and leave)
        self.assertFalse(g.OutlawFrame.shown)
        click("Outlaw", "LeftButton")
        self.assertTrue(g.OutlawFrame.shown)
        click("Outlaw", "RightButton")
        self.assertTrue(g.OutlawDB.mute)
        enter("Outlaw", g.UIParent)
        self.assertTrue(g.GameTooltip.shown)
        leave("Outlaw", g.UIParent)
        self.assertFalse(g.GameTooltip.shown)


if __name__ == "__main__":
    unittest.main()
