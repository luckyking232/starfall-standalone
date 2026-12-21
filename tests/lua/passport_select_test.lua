-- Manual passport phase selection: one snapshot per phase, 42-day window.
local root, reference = table.unpack(arg)
package.path = "runtime/?.lua;" .. reference .. "/?.lua;" .. package.path
local json, Clock = require("StandaloneJson"), require("StandaloneClock")
local Passport, Bootstrap = require("StandalonePassport"), require("StandaloneBootstrap")
local Purchase = require("StandalonePurchase")
local shared = {passport=Passport, clock=Clock.new(), clockModule=Clock, json=json,
  rewards=require("StandaloneRewards"), members=require("StandaloneMembers"), badges=require("StandaloneBadges"),
  story=require("StandaloneStory"), growth=require("StandaloneGrowth"),
  wallet=require("StandaloneWallet"), items=require("StandaloneItems"), energy={settle=function() return true end}}
Passport.install(nil, shared)
local pb, protoc = dofile("tests/lua/music_host_pb.lua")(require("Protoc").new())
package.loaded.pb, package.loaded.Protoc = pb, protoc
Proto, TableData = require("Proto"), require("TableData")
protoc:load(Proto.Schema)
pb.option("use_default_values")
-- BaseFashion.name() reads the localized text through T. A stable stub keeps
-- the catalog assertions independent from UI translation tables.
function T(id) return "F" .. tostring(id) end

local file = assert(io.open("config/local-seed.json", "rb"))
local seed = json.decode(file:read("a"))
seed.actor.level = 3
file:close()
local function validate(profile, codec)
  return Passport.valid(profile, codec) and shared.items.valid(profile, codec)
    and Purchase.valid(profile, codec) and shared.rewards.valid(profile, codec)
    and shared.growth.valid(profile, codec)
end
local store = assert(require("PackedStore").new(root, json, seed, nil, validate))
-- Windows cannot rename over an existing file; mirror the other slot tests.
if package.config:sub(1,1) == "\\" then
  local rename, serial = os.rename, 0
  os.rename = function(src, dst)
    if rename(src, dst) then return true end
    serial = serial + 1
    assert(rename(dst, root.."/select"..serial))
    return rename(src, dst)
  end
end
local snapshot = assert(store:load())
local session, sequence, now = {}, 0, 1797282000
function session:transact(key, params, apply)
  return store:transact(snapshot.revision, key, params, apply, snapshot.session)
end
local replies
local function bind()
  replies = {}
  Bootstrap.bind(replies, snapshot, json,
    {Passport, Purchase, shared.wallet, shared.badges, (require("StandalonePackages"))}, shared)
end
local function send(name, request, failure, retry)
  bind()
  sequence = sequence + 1
  local result, reason, after, saved = assert(replies[name], name)(request or {},
    {session=session, sequence=retry or sequence, now=now})
  if failure then
    assert(not result and reason == failure, name .. " got " .. tostring(reason))
    return
  end
  assert(result, name .. " got " .. tostring(reason))
  if saved then snapshot = saved end
  if after then after() end
  return result
end
local function change(apply)
  local saved = assert(session:transact(nil, {}, function(p, allocate)
    assert(Clock.settle(p, shared.clock, now))
    return apply(p, allocate)
  end))
  snapshot = saved
end
local function info()
  return send("GetBattlePassInfoReq").info[1]
end
local function state(id, start, level, tier)
  return {schema=1, id=id, start=start, tier=tier or 0, level=level or 0, exp=0,
    free=0, paid=0, week=0, weekExp=0, tasks={}}
end

-- 1. All 28 regular phases are listed newest first with their wardrobe names.
local rows = Passport.catalog(snapshot.profile, now)
assert(#rows == 28)
assert(rows[1].id == 70040280 and rows[28].id == 70040010)
assert(rows[1].name == "F80131734" and rows[28].name == "F80131073")
assert(rows[1].active and not rows[2].active and rows[1].level == nil)
assert(Passport.unlocked(snapshot.profile))

-- 2. The picker is gated by the same level as the passport window.
change(function(p) p.actor.level = 2; return {} end)
assert(not Passport.unlocked(snapshot.profile))
assert(send("PassportSelectPhase", {phaseId=70040010}, "PASSPORT_LOCKED") == nil)
change(function(p) p.actor.level = 3; return {} end)
send("PassportSelectPhase", {phaseId=12345678}, "INVALID_PASSPORT_PHASE")

-- 3. Choosing a phase keeps its own progress; switching back restores it.
change(function(p) p.passport = state(70040280, Passport.replayFrom, 7, 1); return {} end)
now = Passport.replayFrom + 14 * 86400
local base = now
assert(info().passPortId == 70040280 and info().lv == 7)
assert(send("PassportSelectPhase", {phaseId=70040010}).phaseId == 70040010)
-- Every commit publishes a new profile table, so read it back each time.
local function passport() return snapshot.profile.passport end
local function archive() return snapshot.profile.passportArchive or {} end
assert(passport().id == 70040010 and passport().level == 0)
assert(passport().start == base, "a manual phase starts at the 05:00 boundary")
assert(archive()["70040280"].level == 7)
assert(archive()["70040280"].tier == 1)
local selected = info()
assert(selected.passPortId == 70040010 and selected.lv == 0)
assert(selected.endStamp == base + 42 * 86400)
-- The old phase id no longer answers, so stale windows cannot claim rewards.
send("BattlePassGetRewardReq", {phaseId=70040280, passId=70040281, rewardLv=6}, "PASSPORT_EXPIRED")
send("PassportSelectPhase", {phaseId=70040280})
assert(passport().id == 70040280 and passport().level == 7)
assert(passport().tier == 1 and passport().start == Passport.replayFrom)
assert(archive()["70040010"] ~= nil)
-- Selecting the phase that is already active never resets it.
send("PassportSelectPhase", {phaseId=70040280})
assert(passport().level == 7 and passport().tier == 1)
-- A third phase keeps its own empty snapshot while the first stays archived.
send("PassportSelectPhase", {phaseId=70040260})
assert(passport().id == 70040260 and passport().level == 0)
assert(archive()["70040280"].level == 7 and archive()["70040010"].level == 0)
send("PassportSelectPhase", {phaseId=70040280})
assert(passport().level == 7)
assert(archive()["70040260"].level == 0 and archive()["70040010"].level == 0)

-- 4. The archive survives a fresh read of the slot file.
send("PassportSelectPhase", {phaseId=70040010})
local reopened = assert(require("PackedStore").new(root, json, seed, nil, validate):load())
assert(reopened.profile.passport.id == 70040010)
assert(reopened.profile.passportArchive["70040280"].level == 7)
send("PassportSelectPhase", {phaseId=70040280})
assert(passport().level == 7)

-- 5. Shop products follow the selected phase.
local function product()
  local list = send("GetPurchaseProductsReq",
    {productTypes={ProtoEnum.PRODUCT_TYPE.PT_BATTLE_PASS}}).list
  assert(#list == 1, "one silver pass product")
  local row = assert(TableData.GetConfig(list[1].id, "BasePayProduct", true))
  return row.passport_id
end
assert(product() == 70040280)
send("PassportSelectPhase", {phaseId=70040010})
assert(product() == 70040010)
assert(send("PassportSelectPhase", {phaseId=70040280}).phaseId == 70040280)
assert(product() == 70040280)

-- 6. Expiry hands the slot back to the automatic rotation.
now = base + 42 * 86400 + 10
local expired = info()
assert(expired.passPortId == 70040270 and expired.lv == 0)
assert(snapshot.profile.passport.id == 70040280, "reads never rewrite the stored snapshot")
send("PassportSelectPhase", {phaseId=70040280})
-- Re-opening an expired phase is allowed, but it starts a new 42-day cycle:
-- the old level and claims are gone and the window restarts today at 05:00.
assert(snapshot.profile.passport.start == shared.clock:start("day", now))
assert(snapshot.profile.passport.level == 0 and snapshot.profile.passport.tier == 0)
assert(snapshot.profile.passportArchive == nil, "expired snapshots are dropped")
assert(info().passPortId == 70040280 and info().lv == 0)

-- 7. Archive validation rejects malformed or duplicated snapshots.
local function clone(value) return json.decode(json.encode(value)) end
local bad = clone(snapshot.profile)
bad.passport = nil
bad.passportArchive = clone({["70040280"] = state(70040280, Passport.replayFrom, 3, 0)})
assert(Passport.valid(bad, json))
bad.passportArchive = clone({["70040010"] = state(70040280, Passport.replayFrom, 3, 0)})
assert(not Passport.valid(bad, json))
bad.passportArchive = clone({state(70040280, Passport.replayFrom, 3, 0)})
assert(not Passport.valid(bad, json))
bad.passport = state(70040280, Passport.replayFrom, 3, 0)
bad.passportArchive = clone({["70040280"] = state(70040280, Passport.replayFrom, 3, 0)})
assert(not Passport.valid(bad, json), "the active phase cannot own an archive copy")
bad.passportArchive = clone({})
assert(Passport.valid(bad, json))

-- 8. A manual run of next month's automatic phase may still be live at
-- rollover or may expire exactly on the boundary. Reopen the slot before
-- the first read, and again after the first write has consumed the archive.
local function restart()
  store = assert(require("PackedStore").new(root, json, seed, nil, validate))
  snapshot = assert(store:beginSession(assert(store:load()).revision, now))
end
local function pick(id) send("PassportSelectPhase", {phaseId=id}) end
local day, duration = 86400, Passport.periodDays * 86400
local first, second = 70040280, 70040270
local claim = {phaseId=second, rewardAll=true}
local silver, black, upgrade = 25000379, 25000380, 25000381
for round, offset in ipairs({0, 14}) do
  local start = Passport.replayFrom + round * 28 * duration
  now = start
  send("BattlePassGetRewardReq", {phaseId=first, rewardAll=true})
  now = start + offset * day
  pick(second)
  send("PurchaseBuyReq", {id=silver})
  send("BattlePassGetRewardReq", claim)
  pick(first)
  assert(archive()[tostring(second)].free == 1 and archive()[tostring(second)].paid == 1)
  now = start + duration
  restart()
  local live = offset > 0
  local expectedStart = live and start + offset * day or now
  local current = info()
  assert(current.passPortId == second and current.endStamp == expectedStart + duration)
  assert(current.isUnLock == live)
  local row = Passport.catalog(snapshot.profile, now)[2]
  assert(row.active and row.finish == current.endStamp and (row.level ~= nil) == live)
  assert((send("PurchaseGetReq").limitRecord[silver] == 1) == live)
  assert(passport().id == first and archive()[tostring(second)], "reads cannot consume the archive")
  if live then
    send("BattlePassGetRewardReq", claim, "PASSPORT_EMPTY")
    send("PurchaseBuyReq", {id=silver}, "PURCHASE_LIMIT")
    change(function(p) Passport.recordDraws(p, now, 1); return {} end)
  else
    send("BattlePassGetRewardReq", claim)
  end
  restart()
  assert(passport().id == second and passport().start == expectedStart)
  assert(not archive()[tostring(second)] and passport().free == 1)
  assert(passport().paid == (live and 1 or 0))
  send("BattlePassGetRewardReq", claim, "PASSPORT_EMPTY")
  if live then
    -- 9. Buy an upgrade after the automatic start. Its timestamp lies
    -- inside BOTH runs, but it must not exclude a new black pass later.
    now = now + day
    send("PurchaseBuyReq", {id=upgrade})
    assert(send("PurchaseGetReq").limitRecord[upgrade] == 1)
    now = expectedStart + duration
    restart()
    assert(info().passPortId == second and not info().isUnLock)
    local limits = send("PurchaseGetReq").limitRecord
    assert(not limits[silver] and not limits[upgrade])
    send("PurchaseBuyReq", {id=black})
    send("PurchaseBuyReq", {id=black}, "PURCHASE_LIMIT")
    -- Purchases saved by the original automatic-only version have no
    -- explicit run key. Keep their limits until the automatic phase ends.
    change(function(p) p.purchase.products[tostring(black)].passStart = nil; return {} end)
    restart()
    send("PurchaseBuyReq", {id=black}, "PURCHASE_LIMIT")
    now = start + 2 * duration
    assert(not send("PurchaseGetReq").limitRecord[black])
  end
end

-- 10. An active festival can coexist with a selected regular phase. Switching
-- the regular pass must not drop the festival or reset either reward mask.
local events = require("StandaloneFestivals")
shared.festivals = events
change(function(p)
  p.actor.createStamp = now - day
  p.festivalId = 70060502
  p.passport, p.passportArchive = nil, nil
  Passport.recordEvent(p, shared, now, nil, 70441002)
  return {}
end)
local eventId = events.current(snapshot.profile).config.pass_port_id
local eventKey = tostring(eventId)
local eventOnly = clone(snapshot.profile)
assert(eventOnly.passport == nil and Passport.valid(eventOnly, json))
eventOnly.eventPassports[eventKey].level = 11
assert(not Passport.valid(eventOnly, json), "event data must be checked even without a regular pass")
change(function(p)
  p.eventPassports[eventKey].level = 1
  return {}
end)
local eventClaim = {phaseId=eventId, rewardAll=true}
local earned = send("BattlePassGetRewardReq", eventClaim)
assert(earned.info.passPortId == eventId and #earned.goods > 0)
pick(first)
send("BattlePassGetRewardReq", {phaseId=first, rewardAll=true})
pick(second)
restart()
local both = send("GetBattlePassInfoReq").info
assert(#both == 2 and both[1].passPortId == second and both[2].passPortId == eventId)
assert(both[2].lv == 1 and both[2].rewards[1].rewardLvs[1] == 1 and both[2].rewards[2].rewardLvs[1] == 1)
send("BattlePassGetRewardReq", eventClaim, "PASSPORT_EMPTY")
send("PassportSelectPhase", {phaseId=eventId}, "INVALID_PASSPORT_PHASE")
pick(first)
restart()
send("BattlePassGetRewardReq", {phaseId=first, rewardAll=true}, "PASSPORT_EMPTY")
send("BattlePassGetRewardReq", eventClaim, "PASSPORT_EMPTY")

print("PASSPORT_SELECT_OK")
