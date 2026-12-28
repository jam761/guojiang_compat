-- 本地 Lua 5.4 单元测试：验证 guojiang_compat 垫片与模式裁剪逻辑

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

-- 准备最小 FreeKill 模拟环境
table.contains = function(tbl, val)
  if type(tbl) ~= "table" then return false end
  for _, v in ipairs(tbl) do
    if v == val then return true end
  end
  return false
end

local postLoadFuncs = {}
local logs = {}

fk = {
  qInfo = function(msg) table.insert(logs, msg) end,
  GetDisabledPacks = function() return '["hegemony"]' end,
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
    return { name = name, type = ptype, game_modes = {} }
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
  game_modes = {},
  addPostLoadFunc = function(_, fn) table.insert(postLoadFuncs, fn) end,
  loadTranslationTable = function(_, _) end,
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

test("returns SpecialPack named guojiang_compat", function()
  assertEq(ext.name, "guojiang_compat")
  assertEq(ext.type, Package.SpecialPack)
end)

test("registers packages.hegemony.util shim and compareKingdomWith works", function()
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
  local p1, p2
  p2 = { kingdom = "wei", getTableMark = function() return {} end }
  p1 = { kingdom = "wei", getTableMark = function(_, k) return k == "heg__gouni" and { p2 } or {} end }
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

  -- 关键：Fk.game_modes 引用仍保留，防客户端 preferedMode 报错
  assertEq(Fk.game_modes["m_3v3_mode"] ~= nil, true, "m_3v3_mode ref preserved")
  assertEq(Fk.game_modes["sgsh_mode"] ~= nil, true, "sgsh_mode ref preserved")
  assertEq(Fk.game_modes["rougelike1v1"] ~= nil, true, "rougelike1v1 ref preserved")
end)

test("does not shadow real packages/hegemony/util.lua when enabled", function()
  package.loaded["packages.hegemony.util"] = nil
  package.preload["packages.hegemony.util"] = nil
  FileIO.exists = function(p) return p == "packages/hegemony/util.lua" end
  json.decode = function() return {} end
  dofile("init.lua")
  assertEq(package.preload["packages.hegemony.util"], nil, "preload should stay nil")
end)

print(string.format("\nSummary: %d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
