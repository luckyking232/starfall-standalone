-- Resource-free checks for the runtime Chinese word-table overrides.
package.path = "runtime/?.lua;" .. package.path

local function hasKana(text)
  for _, code in utf8.codes(text) do
    if (code >= 0x3040 and code <= 0x30ff) or (code >= 0xff66 and code <= 0xff9d) then
      return true
    end
  end
  return false
end

local originalWord = {
  [1935] = {name = "クエスト", extra = 5},
  [1939] = {name = "異世界の旅"},
  [20721] = {name = "謎解きを1回する %s/1"},
  [20726] = {name = "現在の進捗：%s%%"},
  [80101199] = {name = "雪拉シェラ", sub_name = "keep", extra = "x"},
  [80101200] = {name = "蕾姆レム"},
  [86110274] = {name = "シェラ"},
  [86110275] = {name = "レム"},
  [80613021] = {name = "精灵族王女"},
}
local originalPlot = {
  [30104] = {name = "鏡の謎", extra = true},
  [30103010015] = {name = "シェラ"},
  [30103010035] = {name = "レム"},
  [301031] = {name = "闇夜村に着くと、そこはまるでおとぎ話の世界のようだった。"},
}
local tables = {BaseWord_cn = originalWord, BasePlotWord_cn = originalPlot, BaseItem = {[1] = {name = "体力"}}}
local cache = {}
TableData = {
  GetTable = function(name)
    if not cache[name] then cache[name] = tables[name] end
    return cache[name]
  end,
}
TableData.GetConfig = function(id, name)
  local config = TableData.GetTable(name)
  return config and config[id]
end

local module = require("StandaloneLocalization")
assert(module.counts.BaseWord_cn == 517 and module.counts.BasePlotWord_cn == 804,
  "override table sizes changed unexpectedly")
local events = {}
assert(module.install(function(message) events[#events + 1] = message end) == 0)
assert(events[1] == "loc-install", "missing install trace")

local words = TableData.GetTable("BaseWord_cn")
assert(words == originalWord, "GetTable must keep returning the original cached table")
assert(words[80101199].name == "雪拉")
assert(words[80101200].name == "蕾姆")
assert(words[86110274].name == "雪拉")
assert(words[86110275].name == "蕾姆")
assert(words[80101199].sub_name == "keep" and words[80101199].extra == "x", "other fields must stay intact")
assert(words[1935].extra == 5)
assert(not hasKana(words[1935].name) and #words[1935].name > 0)
assert(not hasKana(words[80101199].name) and not hasKana(words[80101200].name))
assert(words[80613021].name == "精灵族王女", "rows outside the override map must stay unchanged")
assert(TableData.GetConfig(80101199, "BaseWord_cn").name == "雪拉")
assert(TableData.GetConfig(1939, "BaseWord_cn").name == "异世界之旅" or
  not hasKana(TableData.GetConfig(1939, "BaseWord_cn").name))
assert(words[20721].name:find("%s/1", 1, true), "format token %s/1 must be preserved")
assert(words[20726].name:find("%s%%", 1, true), "format token %s%% must be preserved")

local plots = TableData.GetTable("BasePlotWord_cn")
assert(plots == originalPlot)
assert(not hasKana(plots[30104].name) and plots[30104].extra == true)
assert(plots[30103010015].name == "雪拉" and plots[30103010035].name == "蕾姆")
assert(not hasKana(plots[301031].name) and #plots[301031].name > 0)
assert(TableData.GetConfig(30103010015, "BasePlotWord_cn").name == "雪拉")

assert(TableData.GetTable("BaseItem")[1].name == "体力", "unrelated tables must not be touched")
assert(events[2] and events[2]:match("^loc%-table BaseWord_cn changed="), "expected BaseWord_cn trace")
assert(events[3] and events[3]:match("^loc%-table BasePlotWord_cn changed="), "expected BasePlotWord trace")

-- Repeated lookups and repeated installs are idempotent.
local before = #events
assert(words[80101199].name == "雪拉")
assert(module.install(nil) == 0)
assert(#events == before, "lookups must not repeat trace lines")

-- A cache clear returns fresh tables; the wrapper must apply again.
cache = {}
local reloaded = TableData.GetTable("BaseWord_cn")
assert(reloaded == originalWord)
assert(reloaded[80101199].name == "雪拉" and reloaded[20721].name:find("%s/1", 1, true))

-- Missing rows are never invented, and the wrapper skips absent TableData without locking itself out.
local fresh = dofile("runtime/StandaloneLocalization.lua")
local saved = _G.TableData
_G.TableData = nil
local skipEvents = {}
assert(fresh.install(function(message) skipEvents[#skipEvents + 1] = message end) == nil)
assert(skipEvents[1] == "loc-install-skip")
local partial = {BaseWord_cn = {[80101199] = {name = "雪拉シェラ"}}}
fresh.overrides = {BaseWord_cn = {[80101199] = "雪拉", [1935] = "任务"}}
_G.TableData = {GetTable = function(name) return partial[name] end}
assert(fresh.install(nil) == 0)
assert(_G.TableData.GetTable("BaseWord_cn") == partial.BaseWord_cn)
assert(partial.BaseWord_cn[80101199].name == "雪拉")
assert(partial.BaseWord_cn[1935] == nil, "override must not add rows missing from the config table")
_G.TableData = saved

print("LOCALIZATION_OK")