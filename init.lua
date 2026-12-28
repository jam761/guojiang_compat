-- SPDX-License-Identifier: GPL-3.0-or-later

-- 果酱的3v3血战服专属兼容与模式裁剪扩展包（guojiang_compat）
-- 功能：
--   1. 无侵入拦截 require("packages.hegemony.util")（仅在 hegemony 包被移除/缺失时生效），
--      适配 FreeKill 沙盒（全局 package 已被置 nil），解除 offline_new/pkg/piracy_s/skills/fubo.lua
--      对国战包的硬依赖，避免直接修改 offline_new 源码导致后续 upgrade 冲突。
--   2. 在 Fk:addPostLoadFunc 中裁剪创房界面的游戏模式列表（只从 pkg.game_modes 移除，
--      保留 Fk.game_modes[mode] 引用不置 nil，防止客户端缓存 preferedMode 报错）。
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
  end)
end

Fk:loadTranslationTable {
  ["guojiang_compat"] = "果酱服兼容包",
}

return extension
