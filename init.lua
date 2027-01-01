-- SPDX-License-Identifier: GPL-3.0-or-later

-- 果酱的3v3血战服专属兼容与模式裁剪扩展包（guojiang_compat）
-- 功能：
--   1. 无侵入拦截 require("packages.hegemony.util")（仅在 hegemony 包被移除/缺失时生效），
--      适配 FreeKill 沙盒（全局 package 已被置 nil），解除 offline_new/pkg/piracy_s/skills/fubo.lua
--      对国战包的硬依赖，避免直接修改 offline_new 源码导致后续 upgrade 冲突。
--   2. 在 Fk:addPostLoadFunc 中裁剪创房界面的游戏模式列表（只从 pkg.game_modes 移除，
--      保留 Fk.game_modes[mode] 引用不置 nil，防止客户端缓存 preferedMode 报错）并调整顺序。
--   3. 缺失技能无侵入兜底（仅当对应技能骨架不存在时补注册，若上游恢复则自动退让）：
--      - ol__dujin（独进）：兜底 bloodybattle 王战·凌操（king_btl__lingcao），因 ol 包已移除 ol__dujin；
--      - zhendu（鸩毒）：兜底 sp 何太后（hetaihou），因该技能原本定义在已卸载的 hegemony 国战包中。
--   4. 统率模式与连续开局视角安全修复（同时保护血战3v3、推副将及全服所有控AI模式）：
--      - 客户端 Client:changeSelf 判空保护，严禁将全局 Self 置 nil；未完成排座前禁止触发
--        notifyUI("ChangeSelf") 防止 RoomModel.qml 将座位写进 order[-1] 导致桌面少一个座位；
--      - 客户端 Client:startGame / gameOver 自动将残留 AI 视角归位回真身，防止连续开局或
--        RemovePlayer(旧AI) 错位；服务端 Room:gameOver 前归位 _observers。
--   5. xdfamily 无侵入隔离补丁（保留「小弟家族乐园」5 个特色模式，保持原版血战3v3与称号纯净）：
--      - 还原原版「血战3v3」（hx__3v3_mode）的 ui_settings / logic / getWinner，并恢复其
--        3v3NewCards 与 3v3thegeneralsNum 原生设置读取，阻断默认删乐不思蜀与私服规则入侵；
--      - 移除强行注入到推副将/游戏模式/标准身份等非 xdfamily 模式的借刀通用设置组；
--      - 屏蔽 xdfamily 的 rainbow_titles 假称号外观、HX_BroadcastRoomTitles 广播与
--        TaskClass.resume 自动推送钩子，防止覆盖本服原生 guojiang_titles 称号系统；
--      - 完整保留 xdfamily 5 个特色模式（双锋鏖鼎/44竞技/龙虎问鼎/三将竞技/四将局）自身功能。
-- 注意：本包目录名以 g 开头，按字母序先于 offline_new 与 xdfamily 加载。

local extension = Package:new("guojiang_compat", Package.SpecialPack)

-- ---------------------------------------------------------------------------
-- 0. xdfamily 加载前预快照与假称号推送预阻断（本包 g 开头，早于 xdfamily 加载）
-- ---------------------------------------------------------------------------
local XDFAMILY_FEATURE_MODES = {
  ["sf__blood_mode"] = true,       -- 双锋鏖鼎·双将血战
  ["bp__competition_mode"] = true, -- 44竞技
  ["lhwd__mode"] = true,           -- 龙虎问鼎
  ["sj__competition_mode"] = true, -- 三将竞技
  ["sj__four_mode"] = true,        -- 四将局
}

local XD_BLOCKED_BOOL_KEYS = {
  ["3v3signatureDeputy"] = true,
  ["hx3v3oddComp"] = true,
  ["hx3v3endTurnOnDeath"] = true,
  ["hx3v3swapSkillFix"] = true,
  ["hx3v3competitionFullWin"] = true,
  ["hx3v3doubleBan"] = true,
  ["hx3v3doubleBanScheme"] = true,
  ["hx3v3dualPool"] = true,
  ["hx3v3globalBan"] = true,
  ["hx3v3globalBanCount"] = true,
  ["hx3v3noPair"] = true,
  ["hx3v3pairScheme"] = true,
  ["hxJiedaoNameLen"] = true,
  ["3v3deputyExtraArmor"] = true,
}

local function deepCopyValue(val, seen)
  if type(val) ~= "table" then
    return val
  end
  seen = seen or {}
  if seen[val] then
    return seen[val]
  end
  local copy = {}
  seen[val] = copy
  for k, v in pairs(val) do
    copy[deepCopyValue(k, seen)] = deepCopyValue(v, seen)
  end
  local mt = getmetatable(val)
  if mt ~= nil then
    setmetatable(copy, mt)
  end
  return copy
end

local function findRoomBaseClass()
  if type(Fk) == "table" and type(Fk.Base) == "table" and type(Fk.Base.RoomBase) == "table" then
    return Fk.Base.RoomBase
  end
  local okRB, rb = pcall(require, "core.roombase")
  if okRB and type(rb) == "table" then
    return rb
  end
  local gRB = rawget(_G, "RoomBase")
  if type(gRB) == "table" then
    return gRB
  end
  return nil
end

-- 在 bloodybattle（b）已加载、xdfamily（x）尚未加载的窗口期拍下原版血战3v3干净快照
local hx3v3OrigSnapshot = nil
do
  local m = Fk and Fk.game_modes and Fk.game_modes["hx__3v3_mode"]
  if type(m) == "table" and not m.__hx_extra_rules_patched then
    hx3v3OrigSnapshot = {
      ui_settings = type(m.ui_settings) == "table" and deepCopyValue(m.ui_settings) or nil,
      logic = m.logic,
      getWinner = m.getWinner,
      winner_getter = m.winner_getter,
    }
  end
end

-- 拍下未被 xdfamily 包装前的 RoomBase.getSettings 原始函数引用
local origRoomBaseGetSettings = nil
do
  local RB = findRoomBaseClass()
  if type(RB) == "table" and type(RB.getSettings) == "function"
      and not rawget(RB, "__hx_signature_deputy_patched") then
    origRoomBaseGetSettings = RB.getSettings
  end
end

-- 提前占坑阻止 xdfamily 包装 server.task 的 TaskClass.resume（防止每次 LobbyTask 强推假 TitleProfile 覆盖真称号）
do
  local okTask, TaskClass = pcall(require, "server.task")
  if okTask and type(TaskClass) == "table" and not rawget(TaskClass, "__hx_title_autopush") then
    rawset(TaskClass, "__hx_title_autopush", true)
    if fk and fk.qInfo then
      fk.qInfo("[guojiang_compat] Pre-blocked xdfamily TaskClass.resume title auto-push hook.")
    end
  end
end

-- ---------------------------------------------------------------------------
-- 1. packages.hegemony.util 轻量垫片（适配 FreeKill 沙盒：package = nil）
-- ---------------------------------------------------------------------------
local function shouldInstallHegShim()
  if _G and _G.__guojiang_compat_require_wrapped then
    return false
  end
  -- 若本地仍存在真实的国战包 util.lua，且 hegemony 未被禁用，则不抢占
  if FileIO and FileIO.exists and FileIO.exists("packages/hegemony/util.lua") then
    local disabled = {}
    if fk and fk.GetDisabledPacks and json and json.decode then
      local ok, decoded = pcall(function()
        return json.decode(fk.GetDisabledPacks())
      end)
      if ok and type(decoded) == "table" then
        disabled = decoded
      end
    end
    local hegDisabled = false
    for _, name in ipairs(disabled) do
      if name == "hegemony" then
        hegDisabled = true
        break
      end
    end
    if not hegDisabled then
      return false
    end
  end
  return true
end

local function createHegUtilShim()
  local HegUtil = {}

  function HegUtil.getKingdom(player)
    return player and player.kingdom or "unknown"
  end

  --- 与原版 hegemony/util.lua compareKingdomWith 等价的非国战轻量实现
  ---@param from Player
  ---@param to Player
  ---@param diff? boolean
  ---@param ignore_gouni? boolean
  ---@return boolean
  function HegUtil.compareKingdomWith(from, to, diff, ignore_gouni)
    if from == to then
      return not diff
    end
    if not from or not to then
      return false
    end
    if from.kingdom == "unknown" or to.kingdom == "unknown" then
      return false
    end
    if not ignore_gouni and from.getTableMark and to.getTableMark then
      local fg = from:getTableMark("heg__gouni")
      local tg = to:getTableMark("heg__gouni")
      if table and table.contains then
        if table.contains(fg, to) or table.contains(tg, from) then
          return false
        end
      end
    end
    local ret = HegUtil.getKingdom(from) == HegUtil.getKingdom(to)
    if diff then
      ret = not ret
    end
    return ret
  end

  return HegUtil
end

if shouldInstallHegShim() then
  local hegShim = createHegUtilShim()
  local origRequire = require
  if _G then
    _G.__guojiang_compat_require_wrapped = true
  end
  require = function(modname, ...)
    if modname == "packages.hegemony.util" then
      return hegShim
    end
    return origRequire(modname, ...)
  end
  if fk and fk.qInfo then
    fk.qInfo("[guojiang_compat] Wrapped require for packages.hegemony.util shim.")
  end
end

-- ---------------------------------------------------------------------------
-- 2. 创房模式列表裁剪配置
-- ---------------------------------------------------------------------------
-- gamemode（游戏模式）：仅保留 欢乐斗地主(m_1v2_mode) 与 2v2(m_2v2_mode)
local GAMEMODE_KEEP = {
  ["m_1v2_mode"] = true,
  ["m_2v2_mode"] = true,
}

-- 整组隐藏的模式包名（保留 Fk.game_modes[mode] 引用不置 nil）
local HIDE_ALL_MODE_PACKAGES = {
  "ofl__gamemode", -- 线下游戏模式
  "ol_gamemode",   -- OL游戏模式
}

local function filterPackageModes(pkgName, keepMap)
  local pkg = Fk and Fk.packages and Fk.packages[pkgName]
  if not pkg or type(pkg.game_modes) ~= "table" then
    return 0, 0
  end
  local newList = {}
  local hiddenCount = 0
  for _, gm in ipairs(pkg.game_modes) do
    if keepMap and keepMap[gm.name] then
      table.insert(newList, gm)
    else
      hiddenCount = hiddenCount + 1
    end
  end
  pkg.game_modes = newList
  return #newList, hiddenCount
end

-- ---------------------------------------------------------------------------
-- 3. 缺失技能无侵入兜底（仅在 Fk.skill_skels[name] == nil 时按标准流程注册）
-- ---------------------------------------------------------------------------
local function registerFallbackSkill(name, buildSkel, translations)
  if not Fk or type(Fk.skill_skels) ~= "table" or Fk.skill_skels[name] ~= nil then
    return false
  end
  if not fk or type(fk.CreateSkill) ~= "function" then
    return false
  end

  local skel = buildSkel()
  if not skel then
    return false
  end

  local skill = skel:createSkill()
  skill.package = extension
  extension.related_skills = extension.related_skills or {}
  table.insert(extension.related_skills, skill)
  Fk.skill_skels[skel.name] = skel

  for _, s in ipairs(skill.related_skills or {}) do
    s.package = extension
  end

  local toAdd = { skill }
  if skel.createAuxSkills then
    for _, sk in ipairs(skel:createAuxSkills() or {}) do
      sk.package = extension
      table.insert(extension.related_skills, sk)
      table.insert(toAdd, sk)
    end
  end

  if Fk.addSkills then
    Fk:addSkills(toAdd)
  elseif Fk.addSkill then
    for _, sk in ipairs(toAdd) do
      Fk:addSkill(sk)
    end
  end

  if translations and Fk.loadTranslationTable then
    Fk:loadTranslationTable(translations)
  end
  return true
end

local function installMissingFallbackSkills()
  local registered = {}

  -- 3.1 ol__dujin（原 ol/pkg/xinghe/skills/dujin.lua，兜底 bloodybattle 王战·凌操）
  if registerFallbackSkill("ol__dujin", function()
    local dujin = fk.CreateSkill {
      name = "ol__dujin",
    }
    dujin:addEffect(fk.DrawNCards, {
      anim_type = "drawcard",
      on_use = function(self, event, target, player, data)
        data.n = data.n + 1 + (1 + #player:getCardIds("e")) // 2
      end,
    })
    if dujin.addAI and Fk.Ltk and Fk.Ltk.AI and Fk.Ltk.AI.newInvokeStrategy and Util then
      dujin:addAI(Fk.Ltk.AI.newInvokeStrategy {
        think = Util.TrueFunc,
      })
    end
    return dujin
  end, {
    ["ol__dujin"] = "独进",
    [":ol__dujin"] = "摸牌阶段，你可以多摸X+1张牌（X为装备区里的牌数的一半且向上取整）。",
    ["$ol__dujin1"] = "轻舟独进，看我先登破城！",
    ["$ol__dujin2"] = "身先于众将，独揽此大功！",
  }) then
    table.insert(registered, "ol__dujin")
  end

  -- 3.2 zhendu（原 hegemony/pkg/formation/skills/zhendu.lua，兜底 sp 何太后）
  if registerFallbackSkill("zhendu", function()
    local zhendu = fk.CreateSkill {
      name = "zhendu",
    }
    zhendu:addEffect(fk.EventPhaseStart, {
      anim_type = "offensive",
      can_trigger = function(self, event, target, player, data)
        return target.phase == Player.Play and player:hasSkill(zhendu.name) and target ~= player
          and not player:isKongcheng() and not target.dead
      end,
      on_cost = function(self, event, target, player, data)
        local card = player.room:askToDiscard(player, {
          min_num = 1,
          max_num = 1,
          include_equip = false,
          skill_name = zhendu.name,
          cancelable = true,
          pattern = ".|.|.|hand",
          prompt = "#zhendu-invoke::" .. target.id,
          skip = true,
        })
        if #card > 0 then
          event:setCostData(self, { tos = { target }, cards = card })
          return true
        end
      end,
      on_use = function(self, event, target, player, data)
        local room = player.room
        room:throwCard(event:getCostData(self).cards, zhendu.name, player, player)
        if not target.dead and target:canUseTo(Fk:cloneCard("analeptic"), target) then
          room:useVirtualCard("analeptic", nil, target, target, zhendu.name, false)
          if target.dead then return end
          room:damage {
            from = player,
            to = target,
            damage = 1,
            skillName = zhendu.name,
          }
        end
      end,
    })
    return zhendu
  end, {
    ["zhendu"] = "鸩毒",
    ["#zhendu-invoke"] = "鸩毒：你可以弃置一张手牌视为 %dest 使用一张【酒】，然后你对其造成1点伤害",
    [":zhendu"] = "其他角色的出牌阶段开始时，你可弃置一张手牌，其视为使用一张【酒】，然后你对其造成1点伤害。",
    ["$zhendu1"] = "怪只怪你，不该生有皇子！",
    ["$zhendu2"] = "后宫之中，岂有你的位置！",
  }) then
    table.insert(registered, "zhendu")
  end

  if #registered > 0 and fk and fk.qInfo then
    fk.qInfo("[guojiang_compat] Registered fallback skills: " .. table.concat(registered, ", "))
  end
end

-- ---------------------------------------------------------------------------
-- 4. 统率模式与连续开局视角/座位安全修复（无侵入包装 Client & Room 类方法）
-- ---------------------------------------------------------------------------
local function resolveValidClientSelf(client, preferId)
  if type(client.getPlayerById) ~= "function" then
    return nil
  end
  if preferId then
    local p = client:getPlayerById(preferId)
    if p then return p end
  end
  if client._guojiang_real_self_id then
    local p = client:getPlayerById(client._guojiang_real_self_id)
    if p then return p end
  end
  if Self and Self.id then
    local p = client:getPlayerById(Self.id)
    if p then return p end
  end
  if client.client and type(client.client.getSelf) == "function" then
    local sp = client.client:getSelf()
    if sp and type(sp.getId) == "function" then
      local p = client:getPlayerById(sp:getId())
      if p then return p end
    end
  end
  return nil
end

local function hasAllSeatsArranged(client)
  if type(client.players) ~= "table" or #client.players == 0 then
    return false
  end
  for _, p in ipairs(client.players) do
    if not p.seat or p.seat <= 0 then
      return false
    end
  end
  return true
end

local function isPassiveViewer(client)
  return type(client) == "table" and (client.observing == true or client.replaying == true)
end

local function rememberRealSelfId(client)
  if not client or client._guojiang_real_self_id or isPassiveViewer(client) then
    return
  end
  if Self and type(Self.id) == "number" and Self.id > 0 then
    client._guojiang_real_self_id = Self.id
    return
  end
  if client.client and type(client.client.getSelf) == "function" then
    local sp = client.client:getSelf()
    if sp and type(sp.getId) == "function" then
      local sid = sp:getId()
      if type(sid) == "number" and sid > 0 then
        client._guojiang_real_self_id = sid
      end
    end
  end
end

local function patchClientClass(clientKlass)
  if type(clientKlass) ~= "table" or clientKlass._guojiang_changeself_patched then
    return false
  end
  clientKlass._guojiang_changeself_patched = true

  -- 4.1 包装 enterRoom & changeRoom：进房及房主改配置重建 ClientInstance 时记录/继承真实真人 ID
  if type(clientKlass.enterRoom) == "function" then
    local origEnterRoom = clientKlass.enterRoom
    clientKlass.enterRoom = function(self, _data)
      local ret = origEnterRoom(self, _data)
      local cur = rawget(_G, "ClientInstance") or self
      rememberRealSelfId(cur)
      return ret
    end
  end

  if type(clientKlass.changeRoom) == "function" then
    local origChangeRoom = clientKlass.changeRoom
    clientKlass.changeRoom = function(self, _data)
      local prevRealId = (type(self) == "table" and not isPassiveViewer(self)) and self._guojiang_real_self_id or nil
      local ret = origChangeRoom(self, _data)
      local cur = rawget(_G, "ClientInstance") or self
      if type(cur) == "table" and not isPassiveViewer(cur) then
        if prevRealId and not cur._guojiang_real_self_id then
          cur._guojiang_real_self_id = prevRealId
        end
        rememberRealSelfId(cur)
      end
      return ret
    end
  end

  -- 4.2 包装 changeSelf：严禁 Self 变 nil；未排座时跳过 notifyUI("ChangeSelf") 防炸座位表
  if type(clientKlass.changeSelf) == "function" then
    local origChangeSelf = clientKlass.changeSelf
    clientKlass.changeSelf = function(self, data)
      rememberRealSelfId(self)
      local pid = tonumber(data)
      local target = (pid and type(self.getPlayerById) == "function") and self:getPlayerById(pid) or nil

      if not target then
        if fk and fk.qWarning then
          fk.qWarning(string.format("[guojiang_compat] Ignored invalid ChangeSelf(pid=%s): player not found.", tostring(data)))
        end
        if not Self or (not isPassiveViewer(self) and not self:getPlayerById(Self.id)) then
          local fallback = resolveValidClientSelf(self, nil)
          if fallback then
            if self.client and type(self.client.changeSelf) == "function" then
              self.client:changeSelf(fallback.id)
            end
            Self = fallback
          end
        end
        return
      end

      -- 旁观或录像回放且目标有效时直接放行，不干预旁观自由切换视角
      if isPassiveViewer(self) then
        return origChangeSelf(self, data)
      end

      -- 未开局或座位号尚未通过 ArrangeSeats 排好时，只同步底层 Self 不触发 QML changeSelf
      -- 避免 RoomModel.qml 用 seatNumber==0 写 order[-1] 导致桌面少一个座位
      if not self.gameStarted or not hasAllSeatsArranged(self) then
        if self.client and type(self.client.changeSelf) == "function" then
          self.client:changeSelf(pid)
        end
        Self = target
        return
      end

      -- 已处于目标视角且 C++ 层一致时直接幂等返回，减少冗余重排
      local cppSelfId = nil
      if self.client and type(self.client.getSelf) == "function" then
        local sp = self.client:getSelf()
        if sp and type(sp.getId) == "function" then
          cppSelfId = sp:getId()
        end
      end
      if Self == target and cppSelfId == pid then
        return
      end

      return origChangeSelf(self, data)
    end
  end

  -- 4.3 包装 startGame：同一房间连续开局时，若 Self 残留为旧 AI 或失效，立即归位回真身（旁观/回放除外）
  if type(clientKlass.startGame) == "function" then
    local origStartGame = clientKlass.startGame
    clientKlass.startGame = function(self, data, played_time)
      if isPassiveViewer(self) then
        if Self == nil then
          local fallback = resolveValidClientSelf(self, nil)
          if fallback then Self = fallback end
        end
        return origStartGame(self, data, played_time)
      end
      rememberRealSelfId(self)
      local needRestore = (Self == nil)
        or (type(Self.id) == "number" and Self.id < 0)
        or (type(self.getPlayerById) == "function" and not self:getPlayerById(Self.id))
      if needRestore then
        local realSelf = resolveValidClientSelf(self, self._guojiang_real_self_id)
        if realSelf then
          if self.client and type(self.client.changeSelf) == "function" then
            self.client:changeSelf(realSelf.id)
          end
          Self = realSelf
          if fk and fk.qInfo then
            fk.qInfo(string.format("[guojiang_compat] Restored Self to real player %s on StartGame.", tostring(realSelf.id)))
          end
        end
      end
      return origStartGame(self, data, played_time)
    end
  end

  -- 4.4 包装 gameOver：结算前若 Self 仍停留在 AI 视角，先安全归位回真身（旁观/回放除外）
  if type(clientKlass.gameOver) == "function" then
    local origGameOver = clientKlass.gameOver
    clientKlass.gameOver = function(self, jsonData)
      if isPassiveViewer(self) then
        if Self == nil then
          local fallback = resolveValidClientSelf(self, nil)
          if fallback then Self = fallback end
        end
        return origGameOver(self, jsonData)
      end
      rememberRealSelfId(self)
      if not Self or (type(Self.id) == "number" and Self.id < 0) then
        local realSelf = resolveValidClientSelf(self, self._guojiang_real_self_id)
        if realSelf then
          if self.client and type(self.client.changeSelf) == "function" then
            self.client:changeSelf(realSelf.id)
          end
          Self = realSelf
        end
      end
      return origGameOver(self, jsonData)
    end
  end

  return true
end

local function patchRoomClass(roomKlass)
  if type(roomKlass) ~= "table" or roomKlass._guojiang_gameover_patched then
    return false
  end
  if type(roomKlass.gameOver) ~= "function" then
    return false
  end
  roomKlass._guojiang_gameover_patched = true

  local origRoomGameOver = roomKlass.gameOver
  roomKlass.gameOver = function(self, winners)
    -- 对局结束前先归位全部玩家的 _observers，防止统率视角串台残留到下一局
    if type(self.players) == "table" then
      for _, p in ipairs(self.players) do
        if p and p._splayer then
          p._observers = { p._splayer }
        end
      end
    end
    return origRoomGameOver(self, winners)
  end
  return true
end

local function installControllerSafetyPatches()
  if not Fk or type(Fk.boardgames) ~= "table" then
    return
  end
  local clientPatched, roomPatched = 0, 0
  for _, bg in pairs(Fk.boardgames) do
    if type(bg) == "table" then
      if bg.client_klass and patchClientClass(bg.client_klass) then
        clientPatched = clientPatched + 1
      end
      if bg.room_klass and patchRoomClass(bg.room_klass) then
        roomPatched = roomPatched + 1
      end
    end
  end
  if (clientPatched > 0 or roomPatched > 0) and fk and fk.qInfo then
    fk.qInfo(string.format("[guojiang_compat] Installed ChangeSelf/continuous-match safety patches (client=%d, room=%d).",
      clientPatched, roomPatched))
  end
end

-- ---------------------------------------------------------------------------
-- 5. xdfamily 无侵入隔离补丁（在全部包加载后的 postLoad 队尾执行）
-- ---------------------------------------------------------------------------
local function rawRoomSetting(room, key)
  local t = type(room) == "table" and rawget(room, "settings") or nil
  if type(t) ~= "table" then
    return nil
  end
  if type(t._mode) == "table" and t._mode[key] ~= nil then
    return t._mode[key]
  end
  if type(t._game) == "table" and t._game[key] ~= nil then
    return t._game[key]
  end
  return t[key]
end

local function sanitizeHx3v3RoomSettings(room)
  if type(room) ~= "table" or rawget(room, "__guojiang_hx3v3_sanitized") then
    return
  end
  local t = rawget(room, "settings")
  if type(t) ~= "table" then
    return
  end
  rawset(room, "__guojiang_hx3v3_sanitized", true)
  local buckets = { t }
  if type(t._mode) == "table" then table.insert(buckets, t._mode) end
  if type(t._game) == "table" then table.insert(buckets, t._game) end
  for _, b in ipairs(buckets) do
    for k in pairs(XD_BLOCKED_BOOL_KEYS) do
      if b[k] ~= nil then
        b[k] = nil
      end
    end
    if b["hxIndulgenceEffect"] ~= nil then
      b["hxIndulgenceEffect"] = nil
    end
    if b["hxIndulgenceCount"] ~= nil then
      b["hxIndulgenceCount"] = nil
    end
    if b["hxIndulgenceCountNum"] ~= nil then
      b["hxIndulgenceCountNum"] = 0
    end
  end
end

local function stripSettingsGroupByTitle(uiSettings, targetTitle)
  if type(uiSettings) ~= "table" then
    return 0
  end
  local removed = 0
  for i = #uiSettings, 1, -1 do
    local grp = uiSettings[i]
    if type(grp) == "table" and grp.title == targetTitle then
      table.remove(uiSettings, i)
      removed = removed + 1
    end
  end
  return removed
end

local function installXdfamilyGetSettingsIsolation()
  local RB = findRoomBaseClass()
  if type(RB) ~= "table" or type(RB.getSettings) ~= "function" then
    return false
  end
  if rawget(RB, "__guojiang_xd_getsettings_isolated") then
    return false
  end
  if not rawget(RB, "__hx_signature_deputy_patched") then
    return false
  end
  rawset(RB, "__guojiang_xd_getsettings_isolated", true)

  local xdGetSettings = RB.getSettings
  local cleanOrigGet = origRoomBaseGetSettings
  RB.getSettings = function(self, key)
    if type(rawget(self, "settings")) ~= "table" then
      return nil
    end
    local gm = rawRoomSetting(self, "gameMode")
    if gm == "hx__3v3_mode" then
      sanitizeHx3v3RoomSettings(self)
      if key == "hxIndulgenceCountNum" or key == "hxIndulgenceCount" then
        return 0
      end
      if key == "hxIndulgenceEffect" then
        return nil
      end
      if XD_BLOCKED_BOOL_KEYS[key] then
        return false
      end
      if type(cleanOrigGet) == "function" then
        return cleanOrigGet(self, key)
      end
      return rawRoomSetting(self, key)
    end
    if gm and not XDFAMILY_FEATURE_MODES[gm] then
      if key == "hxJiedaoNameLen" then
        return false
      end
    end
    return xdGetSettings(self, key)
  end
  return true
end

local function isolateXdfamilySideEffects()
  if not Fk then
    return
  end

  local xdDetected = (type(Fk.packages) == "table" and (Fk.packages["xdfamily_feature_pack"] ~= nil or Fk.packages["rainbow_titles"] ~= nil))
    or Fk.__hx_settings_hook_installed == true
    or type(rawget(_G, "HX_BroadcastRoomTitles")) == "function"
  if not xdDetected then
    return
  end

  local restoredHx3v3 = false
  local cleanedCommonModes = 0
  local removedTitleStyles = 0
  local removedTasks = 0

  -- 5.1 完整还原原版「血战3v3」（hx__3v3_mode），并保留防重入占坑标记阻断 tryLatePatches 再次注入
  local hxMode = type(Fk.game_modes) == "table" and Fk.game_modes["hx__3v3_mode"] or nil
  if type(hxMode) == "table" then
    if hx3v3OrigSnapshot then
      hxMode.ui_settings = hx3v3OrigSnapshot.ui_settings and deepCopyValue(hx3v3OrigSnapshot.ui_settings) or hxMode.ui_settings
      hxMode.logic = hx3v3OrigSnapshot.logic
      hxMode.getWinner = hx3v3OrigSnapshot.getWinner
      hxMode.winner_getter = hx3v3OrigSnapshot.winner_getter
    else
      stripSettingsGroupByTitle(hxMode.ui_settings, "hx_settings_common_group_title")
      stripSettingsGroupByTitle(hxMode.ui_settings, "hx_settings_extra_rules_group_title")
    end
    -- 占坑防重入：阻止 xdfamily 运行期 tryLatePatches() 再次调用 onAnyModeRegistered / onHxModeRegistered
    hxMode.__hx_common_group_patched = true
    hxMode.__hx_extra_rules_patched = true
    hxMode.__hx_logic_patched = true
    hxMode.__hx_fullwin_patched = true
    restoredHx3v3 = true
  end

  -- 5.2 清理非 xdfamily 模式被强行塞入的借刀通用设置组（保留 5 个特色模式自身全部设置）
  if type(Fk.game_modes) == "table" then
    for modeName, mode in pairs(Fk.game_modes) do
      if type(mode) == "table" and not XDFAMILY_FEATURE_MODES[modeName] then
        local n = stripSettingsGroupByTitle(mode.ui_settings, "hx_settings_common_group_title")
        if n > 0 then
          cleanedCommonModes = cleanedCommonModes + 1
        end
        mode.__hx_common_group_patched = true
      end
    end
  end

  -- 5.3 彻底屏蔽 xdfamily 假称号外观与房间广播逻辑，避免干扰本服原生 guojiang_titles
  if type(Fk.title_styles) == "table" then
    local toRemove = {}
    for id in pairs(Fk.title_styles) do
      if type(id) == "string" and id:sub(1, 15) == "rainbow_titles." then
        table.insert(toRemove, id)
      end
    end
    for _, id in ipairs(toRemove) do
      Fk.title_styles[id] = nil
      removedTitleStyles = removedTitleStyles + 1
    end
  end
  Fk.title_local_enabled = false
  Fk.title_test_enabled = false

  if rawget(_G, "HX_BroadcastRoomTitles") ~= nil then
    rawset(_G, "HX_BroadcastRoomTitles", function() end)
  end
  if rawget(_G, "HX_TitleSnapshotArray") ~= nil then
    rawset(_G, "HX_TitleSnapshotArray", function() return {} end)
  end
  if rawget(_G, "HX_TITLE_EQUIPPED") ~= nil then
    rawset(_G, "HX_TITLE_EQUIPPED", {})
  end

  for _, field in ipairs({ "task_defs", "_task_defs" }) do
    local tbl = Fk[field]
    if type(tbl) == "table" and tbl["hx_title"] ~= nil then
      tbl["hx_title"] = nil
      removedTasks = removedTasks + 1
    end
  end

  -- 5.4 最外层 RoomBase.getSettings 隔离守卫：恢复原版血战3v3全部原生设置，阻断默认减乐不思蜀
  local isolatedGetSettings = installXdfamilyGetSettingsIsolation()

  if fk and fk.qInfo then
    fk.qInfo(string.format(
      "[guojiang_compat] xdfamily isolated (option 2): hx3v3_restored=%s, cleaned_common_modes=%d, removed_title_styles=%d, removed_tasks=%d, getsettings_isolated=%s",
      tostring(restoredHx3v3), cleanedCommonModes, removedTitleStyles, removedTasks, tostring(isolatedGetSettings)
    ))
  end
end

if Fk and Fk.addPostLoadFunc then
  Fk:addPostLoadFunc(function()
    local totalHidden = 0
    local kept, hidden = filterPackageModes("gamemode", GAMEMODE_KEEP)
    totalHidden = totalHidden + hidden

    local details = { string.format("gamemode(kept=%d,hidden=%d)", kept, hidden) }
    for _, pkgName in ipairs(HIDE_ALL_MODE_PACKAGES) do
      local k, h = filterPackageModes(pkgName, nil)
      totalHidden = totalHidden + h
      table.insert(details, string.format("%s(kept=%d,hidden=%d)", pkgName, k, h))
    end

    if fk and fk.qInfo then
      fk.qInfo(string.format("[guojiang_compat] Mode filter applied: total hidden=%d [%s]",
        totalHidden, table.concat(details, ", ")))
    end

    -- 调整创房模式分组显示顺序：将 22血战·推副将（tuifujiang）排在 游戏模式（gamemode）之前
    if Fk.package_names and type(Fk.package_names) == "table" then
      local tfjIdx, gmIdx
      for i, name in ipairs(Fk.package_names) do
        if name == "tuifujiang" then tfjIdx = i end
        if name == "gamemode" then gmIdx = i end
      end
      if tfjIdx and gmIdx and tfjIdx > gmIdx then
        table.remove(Fk.package_names, tfjIdx)
        table.insert(Fk.package_names, gmIdx, "tuifujiang")
        if fk and fk.qInfo then
          fk.qInfo("[guojiang_compat] Reordered Fk.package_names: tuifujiang placed before gamemode.")
        end
      end
    end

    -- 补注册缺失技能（仅当上游包未提供时生效）
    installMissingFallbackSkills()

    -- 统率模式与连续开局视角/座位安全修复（全局生效于血战3v3、推副将及所有模式）
    installControllerSafetyPatches()

    -- 将 xdfamily 隔离清理追加到 post_load_func 队尾，确保晚于 xdfamily 自身加载及回调执行
    if type(Fk.post_load_func) == "table" then
      table.insert(Fk.post_load_func, isolateXdfamilySideEffects)
    else
      isolateXdfamilySideEffects()
    end
  end)
end

Fk:loadTranslationTable {
  ["guojiang_compat"] = "果酱服兼容包",
}

return extension
