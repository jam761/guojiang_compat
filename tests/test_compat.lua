-- 本地 Lua 5.4 单元测试：验证 guojiang_compat 沙盒（package = nil）垫片与模式裁剪逻辑

local passed = 0
local failed = 0

local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
    print("[PASS] " .. name)
  else
    failed = failed + 1
    print("[FAIL] " .. name .. ": " .. tostring(err))
  end
end

local function assertEq(a, b, msg)
  if a ~= b then
    error((msg or "assertEq failed") .. ": expected " .. tostring(b) .. ", got " .. tostring(a))
  end
end

-- 模拟 FreeKill 沙盒：置 nil 全局 package！
local savedRequire = require
local savedPackage = package
package = nil

table.contains = function(tbl, val)
  if type(tbl) ~= "table" then return false end
  for _, v in ipairs(tbl) do
    if v == val then return true end
  end
  return false
end

local postLoadFuncs = {}
local logs = {}
local translations = {}

Player = { Play = 4 }
Util = { TrueFunc = function() return true end }

fk = {
  DrawNCards = "DrawNCards",
  EventPhaseStart = "EventPhaseStart",
  qInfo = function(msg) table.insert(logs, msg) end,
  GetDisabledPacks = function() return '["hegemony"]' end,
  CreateSkill = function(spec)
    local skel = {
      name = spec.name,
      effects = {},
      related_skills = {},
      ai = nil,
    }
    function skel:addEffect(event, def)
      table.insert(self.effects, { event = event, def = def })
    end
    function skel:addAI(strategy)
      self.ai = strategy
    end
    function skel:createSkill()
      return { name = self.name, skeleton = self, related_skills = {} }
    end
    function skel:createAuxSkills()
      return {}
    end
    return skel
  end,
}

json = {
  decode = function(_) return { "hegemony" } end,
}

FileIO = {
  exists = function(_) return false end,
}

Package = {
  SpecialPack = 4,
  new = function(_, name, ptype)
    return { name = name, type = ptype, game_modes = {}, related_skills = {} }
  end,
}

local function makeModes(names)
  local arr = {}
  for _, n in ipairs(names) do
    local gm = { name = n }
    table.insert(arr, gm)
    Fk.game_modes[n] = gm
  end
  return arr
end

Fk = {
  packages = {},
  package_names = { "standard", "bloodybattle", "gamemode", "ofl__gamemode", "ol_gamemode", "tuifujiang" },
  game_modes = {},
  skill_skels = {},
  skills = {},
  Ltk = {
    AI = {
      newInvokeStrategy = function(cfg) return cfg end,
    },
  },
  addPostLoadFunc = function(_, fn) table.insert(postLoadFuncs, fn) end,
  addSkills = function(self, arr)
    for _, sk in ipairs(arr) do
      self.skills[sk.name] = sk
    end
  end,
  loadTranslationTable = function(_, tbl)
    for k, v in pairs(tbl) do
      translations[k] = v
    end
  end,
}

Fk.packages["gamemode"] = {
  game_modes = makeModes({
    "m_1v2_mode", "m_1v2_brawl_mode", "m_2v2_mode", "m_1v1_mode",
    "m_3v3_mode", "m_1v3_mode", "clone_mode", "chaos_mode",
    "espionage_mode", "variation", "vanished_dragon", "kangqin_mode", "jiange_mode",
  }),
}
Fk.packages["ofl__gamemode"] = {
  game_modes = makeModes({
    "sgsh_mode", "infernal_affairs", "insanity_mode", "loyal_traitor",
    "tyrannical_mode", "arrow_of_tactics", "alliance_vs_landlord", "each_scheming",
    "ofl_taixu_mode", "ofl_qugui_mode",
  }),
}
Fk.packages["ol_gamemode"] = {
  game_modes = makeModes({ "rougelike1v1", "longbench" }),
}
Fk.packages["tuifujiang"] = {
  game_modes = makeModes({ "tuifujiang" }),
}

local ext = dofile("init.lua")

test("works when global package is nil (FreeKill sandbox)", function()
  assertEq(package, nil, "global package must stay nil")
  assertEq(ext.name, "guojiang_compat")
  assertEq(ext.type, Package.SpecialPack)
  assertEq(_G.__guojiang_compat_require_wrapped, true)
end)

test("require('packages.hegemony.util') returns shim and compareKingdomWith works", function()
  local H = require("packages.hegemony.util")
  local p1 = { kingdom = "wei", getTableMark = function() return {} end }
  local p2 = { kingdom = "wei", getTableMark = function() return {} end }
  local p3 = { kingdom = "shu", getTableMark = function() return {} end }
  local pu = { kingdom = "unknown", getTableMark = function() return {} end }
  assertEq(H.compareKingdomWith(p1, p1), true, "self")
  assertEq(H.compareKingdomWith(p1, p1, true), false, "self diff")
  assertEq(H.compareKingdomWith(p1, p2), true, "same kingdom")
  assertEq(H.compareKingdomWith(p1, p2, true), false, "same kingdom diff")
  assertEq(H.compareKingdomWith(p1, p3), false, "diff kingdom")
  assertEq(H.compareKingdomWith(p1, p3, true), true, "diff kingdom diff=true")
  assertEq(H.compareKingdomWith(p1, pu), false, "unknown")
  assertEq(H.compareKingdomWith(pu, pu), true, "same unknown self")
end)

test("compareKingdomWith respects heg__gouni mark defensively", function()
  local H = require("packages.hegemony.util")
  local p2 = { kingdom = "wei", getTableMark = function() return {} end }
  local p1 = { kingdom = "wei", getTableMark = function(_, k) return k == "heg__gouni" and { p2 } or {} end }
  assertEq(H.compareKingdomWith(p1, p2), false, "gouni blocks same kingdom")
  assertEq(H.compareKingdomWith(p1, p2, false, true), true, "ignore_gouni bypasses")
end)

test("postLoad filters gamemode/ofl__gamemode/ol_gamemode and keeps Fk.game_modes refs", function()
  assertEq(#postLoadFuncs, 1, "postLoad count")
  postLoadFuncs[1]()

  local gm = Fk.packages["gamemode"].game_modes
  assertEq(#gm, 2, "gamemode kept count")
  assertEq(gm[1].name, "m_1v2_mode")
  assertEq(gm[2].name, "m_2v2_mode")

  assertEq(#Fk.packages["ofl__gamemode"].game_modes, 0, "ofl__gamemode emptied")
  assertEq(#Fk.packages["ol_gamemode"].game_modes, 0, "ol_gamemode emptied")
  assertEq(#Fk.packages["tuifujiang"].game_modes, 1, "tuifujiang untouched")

  assertEq(Fk.game_modes["m_3v3_mode"] ~= nil, true, "m_3v3_mode ref preserved")
  assertEq(Fk.game_modes["sgsh_mode"] ~= nil, true, "sgsh_mode ref preserved")
  assertEq(Fk.game_modes["rougelike1v1"] ~= nil, true, "rougelike1v1 ref preserved")

  -- 验证排序：tuifujiang 排在 gamemode 之前
  local order = table.concat(Fk.package_names, ",")
  assertEq(order, "standard,bloodybattle,tuifujiang,gamemode,ofl__gamemode,ol_gamemode", "package_names order")
end)

test("registers fallback skills ol__dujin and zhendu when missing", function()
  local dujinSkel = Fk.skill_skels["ol__dujin"]
  local zhenduSkel = Fk.skill_skels["zhendu"]
  assertEq(dujinSkel ~= nil, true, "ol__dujin skel registered")
  assertEq(zhenduSkel ~= nil, true, "zhendu skel registered")
  assertEq(type(dujinSkel.related_skills), "table", "ol__dujin related_skills table")
  assertEq(type(zhenduSkel.related_skills), "table", "zhendu related_skills table")
  assertEq(Fk.skills["ol__dujin"] ~= nil, true, "ol__dujin in Fk.skills")
  assertEq(Fk.skills["zhendu"] ~= nil, true, "zhendu in Fk.skills")
  assertEq(translations["ol__dujin"], "独进", "ol__dujin translation")
  assertEq(translations["zhendu"], "鸩毒", "zhendu translation")

  -- 验证 ol__dujin 摸牌数公式：+1 + ceil(equip/2) = +1 + (1 + #e) // 2
  local onUse = dujinSkel.effects[1].def.on_use
  local cases = { { 0, 1 }, { 1, 2 }, { 2, 2 }, { 3, 3 }, { 4, 3 } }
  for _, c in ipairs(cases) do
    local equips = {}
    for i = 1, c[1] do equips[i] = i end
    local data = { n = 2 }
    local fakePlayer = { getCardIds = function() return equips end }
    onUse(nil, nil, fakePlayer, fakePlayer, data)
    assertEq(data.n, 2 + c[2], "dujin draw with equips=" .. c[1])
  end

  -- 验证 zhendu 触发条件
  local canTrig = zhenduSkel.effects[1].def.can_trigger
  local me = {
    phase = Player.Play,
    dead = false,
    hasSkill = function(_, n) return n == "zhendu" end,
    isKongcheng = function() return false end,
  }
  local other = { phase = Player.Play, dead = false }
  assertEq(canTrig(nil, nil, other, me, nil), true, "zhendu triggers on other play phase")
  assertEq(canTrig(nil, nil, me, me, nil), false, "zhendu does not trigger on self")
end)

test("does not overwrite existing upstream skills", function()
  local sentinelDujin = { name = "ol__dujin", upstream = true, related_skills = {} }
  local sentinelZhendu = { name = "zhendu", upstream = true, related_skills = {} }
  Fk.skill_skels = {
    ["ol__dujin"] = sentinelDujin,
    ["zhendu"] = sentinelZhendu,
  }
  Fk.skills = {}
  postLoadFuncs[1]()
  assertEq(Fk.skill_skels["ol__dujin"], sentinelDujin, "existing ol__dujin kept")
  assertEq(Fk.skill_skels["zhendu"], sentinelZhendu, "existing zhendu kept")
  assertEq(Fk.skills["ol__dujin"], nil, "did not re-add ol__dujin")
  assertEq(Fk.skills["zhendu"], nil, "did not re-add zhendu")
end)

test("does not wrap require when real hegemony/util.lua is enabled", function()
  require = savedRequire
  package = savedPackage
  _G.__guojiang_compat_require_wrapped = nil
  FileIO.exists = function(p) return p == "packages/hegemony/util.lua" end
  json.decode = function() return {} end
  dofile("init.lua")
  assertEq(_G.__guojiang_compat_require_wrapped, nil, "should not wrap")
  assertEq(require, savedRequire, "require unchanged")
end)

print(string.format("\nSummary: %d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
