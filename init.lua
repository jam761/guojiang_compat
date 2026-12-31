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
-- 注意：本包目录名以 g 开头，按字母序先于 offline_new 加载。

local extension = Package:new("guojiang_compat", Package.SpecialPack)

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
  end)
end

Fk:loadTranslationTable {
  ["guojiang_compat"] = "果酱服兼容包",
}

return extension
