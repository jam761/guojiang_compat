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
local mockModules = {}
local MockTaskClass = {
  resume = function(self, reason) return "orig_resume:" .. tostring(reason) end,
}
local MockRoomBase = {
  getSettings = function(self, key)
    local s = self.settings or {}
    if type(s._mode) == "table" and s._mode[key] ~= nil then return s._mode[key] end
    if type(s._game) == "table" and s._game[key] ~= nil then return s._game[key] end
    return s[key]
  end,
}
mockModules["server.task"] = MockTaskClass
mockModules["core.roombase"] = MockRoomBase
require = function(modname, ...)
  if mockModules[modname] ~= nil then
    return mockModules[modname]
  end
  return savedRequire(modname, ...)
end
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
  qWarning = function(msg) table.insert(logs, "[WARN] " .. msg) end,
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

local uiNotifies = {}
local MockClientKlass = {
  enterRoom = function(self) return true end,
  changeRoom = function(self)
    -- 模拟 ClientBase:changeRoom 重建 ClientInstance
    local rebuilt = setmetatable({
      observing = self.observing,
      replaying = self.replaying,
      players = self.players,
      client = self.client,
      getPlayerById = self.getPlayerById,
      notifyUI = self.notifyUI,
    }, { __index = getmetatable(self).__index })
    ClientInstance = rebuilt
    return true
  end,
  changeSelf = function(self, data)
    local pid = tonumber(data)
    self.client:changeSelf(pid)
    Self = self:getPlayerById(pid)
    self:notifyUI("ChangeSelf", pid)
  end,
  startGame = function(self, data)
    self.gameStarted = true
    self:notifyUI("StartGame", data)
  end,
  gameOver = function(self, data)
    self.gameStarted = false
    self:notifyUI("GameOver", data)
  end,
}

local MockRoomKlass = {
  gameOver = function(self, winners)
    self.over_winners = winners
  end,
}

Fk = {
  packages = {},
  package_names = { "standard", "bloodybattle", "gamemode", "ofl__gamemode", "ol_gamemode", "tuifujiang" },
  game_modes = {},
  skill_skels = {},
  skills = {},
  title_styles = {
    ["guojiang_titles.gold"] = { title = "先行纪念" },
  },
  task_defs = {},
  Base = {
    RoomBase = MockRoomBase,
  },
  post_load_func = postLoadFuncs,
  boardgames = {
    card_game = {
      client_klass = MockClientKlass,
      room_klass = MockRoomKlass,
    },
  },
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

local origHx3v3Logic = function() return "orig_hx3v3_logic" end
local origHx3v3Winner = function() return "orig_hx3v3_winner" end
local hx3v3Mode = {
  name = "hx__3v3_mode",
  ui_settings = {
    {
      title = "3v3_orig_group",
      _children = {
        { _settingsKey = "3v3NewCards", title = "应用村规卡牌" },
        { _settingsKey = "3v3competition", title = "比赛规则" },
      },
    },
  },
  logic = origHx3v3Logic,
  getWinner = origHx3v3Winner,
  winner_getter = origHx3v3Winner,
}
Fk.game_modes["hx__3v3_mode"] = hx3v3Mode
Fk.packages["bloodybattle"] = { game_modes = { hx3v3Mode } }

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

-- 模拟 xdfamily（字母 x）在 guojiang_compat（字母 g）之后加载并注入原版血战/其他模式/假称号
local xdModes = makeModes({
  "sf__blood_mode", "bp__competition_mode", "lhwd__mode",
  "sj__competition_mode", "sj__four_mode",
})
Fk.packages["xdfamily_feature_pack"] = { game_modes = xdModes }
Fk.packages["rainbow_titles"] = { game_modes = {} }
Fk.__hx_settings_hook_installed = true

-- 1) xdfamily 往所有模式第 1 位塞借刀组
for _, gm in pairs(Fk.game_modes) do
  gm.ui_settings = gm.ui_settings or {}
  table.insert(gm.ui_settings, 1, { title = "hx_settings_common_group_title", _children = { { _settingsKey = "hxJiedaoNameLen" } } })
  gm.__hx_common_group_patched = true
end
-- 2) xdfamily 篡改原版血战 3v3：删 3v3NewCards、塞 15 项私服设置组、改 logic 与 getWinner
table.remove(hx3v3Mode.ui_settings[2]._children, 1)
table.insert(hx3v3Mode.ui_settings, { title = "hx_settings_extra_rules_group_title", _children = { { _settingsKey = "hxIndulgenceCountNum" } } })
hx3v3Mode.logic = function() return "xd_wrapped_logic" end
hx3v3Mode.getWinner = function() return "xd_wrapped_winner" end
hx3v3Mode.__hx_extra_rules_patched = true
hx3v3Mode.__hx_logic_patched = true
hx3v3Mode.__hx_fullwin_patched = true
-- 3) xdfamily 注入假称号样式与全局广播
Fk.title_styles["rainbow_titles.rainbowfamily"] = { title = "彩虹家族" }
Fk.title_styles["rainbow_titles.dreamingsaint"] = { title = "大梦仙尊" }
Fk.title_local_enabled = true
Fk.task_defs["hx_title"] = { type = "hx_title" }
local fakeBroadcastCalled = false
HX_BroadcastRoomTitles = function() fakeBroadcastCalled = true end
HX_TitleSnapshotArray = function() return { { id = "rainbow_titles.rainbowfamily" } } end
HX_TITLE_EQUIPPED = { [44] = { id = "rainbow_titles.rainbowfamily" } }
-- 4) xdfamily 包装 RoomBase.getSettings，篡改 hx__3v3_mode 的 3v3NewCards 和 3v3thegeneralsNum
do
  local xdOrigGet = MockRoomBase.getSettings
  MockRoomBase.__hx_signature_deputy_patched = true
  MockRoomBase.getSettings = function(self, key)
    local gm = self.settings and self.settings.gameMode
    if key == "3v3NewCards" and (gm == "hx__3v3_mode" or gm == "sj__four_mode" or gm == "sf__blood_mode") then
      return false
    end
    if key == "3v3thegeneralsNum" then
      return 0
    end
    if key == "enableDeputy" and gm == "sj__four_mode" then
      return true
    end
    return xdOrigGet(self, key)
  end
end

local function runAllPostLoadFuncs()
  local i = 1
  while i <= #postLoadFuncs do
    postLoadFuncs[i]()
    i = i + 1
  end
end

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
  assertEq(#postLoadFuncs, 1, "initial postLoad count")
  runAllPostLoadFuncs()
  assertEq(#postLoadFuncs, 2, "xdfamily isolation appended to post_load_func tail")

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

test("ChangeSelf & continuous-match safety patches protect Self and seats", function()
  assertEq(MockClientKlass._guojiang_changeself_patched, true, "Client patched")
  assertEq(MockRoomKlass._guojiang_gameover_patched, true, "Room patched")

  uiNotifies = {}
  local cppId = 1183
  local pHuman = { id = 1183, seat = 0 }
  local pBot = { id = -1, seat = 0 }
  local cli = setmetatable({
    gameStarted = false,
    players = { pHuman, pBot },
    client = {
      getSelf = function() return { getId = function() return cppId end } end,
      changeSelf = function(_, id) cppId = id end,
    },
    getPlayerById = function(self, id)
      for _, p in ipairs(self.players) do
        if p.id == id then return p end
      end
      return nil
    end,
    notifyUI = function(_, cmd, data)
      table.insert(uiNotifies, { cmd = cmd, data = data })
    end,
  }, { __index = MockClientKlass })

  Self = pHuman
  cli:enterRoom({})
  assertEq(cli._guojiang_real_self_id, 1183, "real self id recorded")

  -- 1. 收到已销毁旧 AI(-99) 的 ChangeSelf：绝不把 Self 置 nil，也不发 notifyUI
  cli:changeSelf(-99)
  assertEq(Self, pHuman, "Self must NOT become nil on invalid pid")
  assertEq(cppId, 1183, "cppId unchanged on invalid pid")
  assertEq(#uiNotifies, 0, "no UI notify on invalid ChangeSelf")

  -- 2. 未排座（seat == 0）时收到有效 ChangeSelf(-1)：同步底层但不发 notifyUI 防炸座位表
  cli.gameStarted = true
  cli:changeSelf(-1)
  assertEq(Self, pBot, "Self updated internally")
  assertEq(cppId, -1, "cppId updated internally")
  assertEq(#uiNotifies, 0, "must skip notifyUI('ChangeSelf') before ArrangeSeats")

  -- 3. 连续开局 StartGame 时若 Self 残留为旧 AI(-1)，立即归位回真身 1183
  cli.gameStarted = false
  cli:startGame({})
  assertEq(Self, pHuman, "StartGame restored Self from stale AI to human")
  assertEq(cppId, 1183, "StartGame restored cppId to human")
  assertEq(uiNotifies[1].cmd, "StartGame", "StartGame UI notify delivered")

  -- 4. 排完座且对局中正常切视角：应当正常触发 notifyUI('ChangeSelf', -1)
  pHuman.seat = 1
  pBot.seat = 3
  cli:changeSelf(-1)
  assertEq(Self, pBot, "normal in-game ChangeSelf switches to bot")
  assertEq(uiNotifies[#uiNotifies].cmd, "ChangeSelf", "normal ChangeSelf notifies UI")
  assertEq(uiNotifies[#uiNotifies].data, -1)

  -- 5. 结算 GameOver 时客户端自动把 AI 视角归位回真身
  cli:gameOver("1183")
  assertEq(Self, pHuman, "GameOver restored Self to human")
  assertEq(cppId, 1183, "GameOver restored cppId to human")

  -- 6. 房主改配置触发 changeRoom 重建 ClientInstance 时，真身 ID 仍被完整继承
  Self = pBot
  ClientInstance = cli
  cli:changeRoom({})
  assertEq(ClientInstance ~= cli, true, "changeRoom rebuilt ClientInstance")
  assertEq(ClientInstance._guojiang_real_self_id, 1183, "rebuilt ClientInstance inherited real self id")
  ClientInstance:startGame({})
  assertEq(Self, pHuman, "StartGame after changeRoom still restores Self to human")
  ClientInstance = nil

  -- 7. 旁观者（observing=true）自由旁观 AI 视角时，结算与开局绝不误篡改旁观视角，但仍拦截无效 pid
  local obsSelf = { id = 9999, seat = 0 } -- 开局前旁观者本人不在 players 中
  local obsCli = setmetatable({
    observing = true,
    gameStarted = false,
    players = { pHuman, pBot },
    client = cli.client,
    getPlayerById = cli.getPlayerById,
    notifyUI = cli.notifyUI,
  }, { __index = MockClientKlass })
  Self = obsSelf
  obsCli:enterRoom({})
  assertEq(obsCli._guojiang_real_self_id, nil, "observer must not record fake real_self_id")
  obsCli:startGame({})
  assertEq(Self, obsSelf, "pre-game observer Self (absent from players) untouched on StartGame")
  obsCli:changeSelf(-1)
  assertEq(Self, pBot, "observer can freely switch to bot perspective")
  obsCli:gameOver("1183")
  assertEq(Self, pBot, "observer watching bot untouched on GameOver")
  obsCli:changeSelf(-999)
  assertEq(Self, pBot, "observer still protected against nil Self on invalid pid")

  -- 8. 服务端 Room:gameOver 前自动归位 _observers
  local sp1, sp2 = { id = 1183 }, { id = -1 }
  local r = setmetatable({
    players = {
      { id = 1183, _splayer = sp1, _observers = {} },
      { id = -1, _splayer = sp2, _observers = { sp2, sp1 } },
    },
  }, { __index = MockRoomKlass })
  r:gameOver("1183")
  assertEq(#r.players[1]._observers, 1, "human observer restored")
  assertEq(r.players[1]._observers[1], sp1, "human observer is self")
  assertEq(#r.players[2]._observers, 1, "bot observer cleaned")
  assertEq(r.players[2]._observers[1], sp2, "bot observer is self")
  assertEq(r.over_winners, "1183", "orig Room:gameOver ran")
end)

test("xdfamily isolation (option 2): restores hx__3v3_mode, strips fake titles, preserves 5 new modes", function()
  -- 1. TaskClass.resume 提前占坑阻止假称号自动推送
  assertEq(MockTaskClass.__hx_title_autopush, true, "TaskClass.__hx_title_autopush pre-blocked")

  -- 2. 原版血战 3v3 完全还原且保留防重入占坑标记
  assertEq(#hx3v3Mode.ui_settings, 1, "hx3v3 ui_settings restored to 1 group")
  assertEq(hx3v3Mode.ui_settings[1].title, "3v3_orig_group", "hx3v3 orig group kept")
  assertEq(#hx3v3Mode.ui_settings[1]._children, 2, "hx3v3 3v3NewCards restored")
  assertEq(hx3v3Mode.ui_settings[1]._children[1]._settingsKey, "3v3NewCards", "3v3NewCards key restored")
  assertEq(hx3v3Mode.logic, origHx3v3Logic, "hx3v3 logic restored")
  assertEq(hx3v3Mode.getWinner, origHx3v3Winner, "hx3v3 getWinner restored")
  assertEq(hx3v3Mode.__hx_extra_rules_patched, true, "hx3v3 re-entry guard kept")
  assertEq(hx3v3Mode.__hx_common_group_patched, true, "hx3v3 common re-entry guard kept")

  -- 3. 非 xdfamily 模式的借刀设置组已移除，5 个 xdfamily 新模式完整保留
  assertEq(#Fk.game_modes["tuifujiang"].ui_settings, 0, "tuifujiang jiedao group stripped")
  assertEq(#Fk.game_modes["m_2v2_mode"].ui_settings, 0, "m_2v2_mode jiedao group stripped")
  for _, name in ipairs({ "sf__blood_mode", "bp__competition_mode", "lhwd__mode", "sj__competition_mode", "sj__four_mode" }) do
    assertEq(#Fk.game_modes[name].ui_settings, 1, name .. " kept its own settings")
    assertEq(Fk.game_modes[name].ui_settings[1].title, "hx_settings_common_group_title", name .. " common group kept")
  end

  -- 4. 假称号体系彻底屏蔽，本服 guojiang_titles 完好保留
  assertEq(Fk.title_styles["rainbow_titles.rainbowfamily"], nil, "rainbowfamily removed")
  assertEq(Fk.title_styles["rainbow_titles.dreamingsaint"], nil, "dreamingsaint removed")
  assertEq(Fk.title_styles["guojiang_titles.gold"] ~= nil, true, "guojiang_titles preserved")
  assertEq(Fk.title_local_enabled, false, "title_local_enabled reset")
  assertEq(Fk.task_defs["hx_title"], nil, "hx_title task removed")
  HX_BroadcastRoomTitles({})
  assertEq(fakeBroadcastCalled, false, "HX_BroadcastRoomTitles neutralized")
  assertEq(#HX_TitleSnapshotArray(), 0, "HX_TitleSnapshotArray empty")

  -- 5. RoomBase.getSettings 隔离验证
  local hxRoom = setmetatable({
    settings = {
      gameMode = "hx__3v3_mode",
      ["3v3NewCards"] = true,
      ["3v3thegeneralsNum"] = 2,
      ["3v3signatureDeputy"] = true,
      ["hx3v3globalBan"] = true,
      ["hxIndulgenceEffect"] = "hx_indulgence_effect_self",
      ["hxJiedaoNameLen"] = true,
    },
  }, { __index = MockRoomBase })
  assertEq(hxRoom:getSettings("3v3NewCards"), true, "hx3v3 3v3NewCards restored")
  assertEq(hxRoom:getSettings("3v3thegeneralsNum"), 2, "hx3v3 3v3thegeneralsNum restored")
  assertEq(hxRoom:getSettings("hxIndulgenceCountNum"), 0, "hx3v3 indulgence count forced 0")
  assertEq(hxRoom:getSettings("hxIndulgenceEffect"), nil, "hx3v3 indulgence effect blocked")
  assertEq(hxRoom:getSettings("3v3signatureDeputy"), false, "hx3v3 signatureDeputy blocked")
  assertEq(hxRoom:getSettings("hx3v3globalBan"), false, "hx3v3 globalBan blocked")
  assertEq(hxRoom:getSettings("hxJiedaoNameLen"), false, "hx3v3 jiedao blocked")
  assertEq(hxRoom.settings["3v3signatureDeputy"], nil, "hx3v3 stale setting sanitized")
  assertEq(hxRoom.settings["hx3v3globalBan"], nil, "hx3v3 stale globalBan sanitized")

  -- 非 xdfamily 模式（如推副将）借刀开关返回 false
  local tfjRoom = setmetatable({
    settings = { gameMode = "tuifujiang", hxJiedaoNameLen = true },
  }, { __index = MockRoomBase })
  assertEq(tfjRoom:getSettings("hxJiedaoNameLen"), false, "tuifujiang jiedao blocked")

  -- xdfamily 5 个特色模式完整走 xdfamily 自己的 getSettings
  local sj4Room = setmetatable({
    settings = { gameMode = "sj__four_mode", ["3v3NewCards"] = true, hxIndulgenceCountNum = 2 },
  }, { __index = MockRoomBase })
  assertEq(sj4Room:getSettings("enableDeputy"), true, "sj__four_mode keeps xdfamily enableDeputy=true")
  assertEq(sj4Room:getSettings("3v3NewCards"), false, "sj__four_mode keeps xdfamily 3v3NewCards=false")
  assertEq(sj4Room:getSettings("hxIndulgenceCountNum"), 2, "sj__four_mode keeps indulgence setting")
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
