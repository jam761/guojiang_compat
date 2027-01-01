# guojiang_compat

「果酱的3v3血战服」专属轻量兼容与模式裁剪扩展包（FreeKill / LunarLTK `SpecialPack`）。

## 功能

1. **国战依赖解绑垫片（`packages.hegemony.util`）**
   - 当服务器上未安装或已禁用 `hegemony` 包时，包装全局 `require`（适配 FreeKill `package = nil` 沙盒）拦截 `require("packages.hegemony.util")` 并返回等价的轻量 `compareKingdomWith` 实现；
   - 让 `offline_new/pkg/piracy_s/skills/fubo.lua` 在**零改动**的前提下正常加载运行，避免后续 `upgrade offline_new` 产生 git 冲突；
   - 若环境中存在且启用了真实 `hegemony/util.lua`，本垫片不会抢占。

2. **创房游戏模式列表裁剪与排序调整**
   - **游戏模式（`gamemode`）**：仅保留 `欢乐斗地主`（`m_1v2_mode`）与 `2v2`（`m_2v2_mode`），隐藏其余 11 个子模式；
   - **线下游戏模式（`ofl__gamemode`）**：全部隐藏；
   - **OL游戏模式（`ol_gamemode`）**：全部隐藏；
   - 仅从各包的 `game_modes` 数组移除，**保留 `Fk.game_modes[mode]` 引用不置 `nil`**，防止客户端因缓存的 `preferedMode` 触发弹窗报错；
   - 调整 `Fk.package_names` 顺序，将 `tuifujiang`（`22血战·推副将`）排在 `gamemode` 之前。

3. **缺失技能无侵入兜底**
   - 在 `Fk:addPostLoadFunc` 中检查 `Fk.skill_skels`，仅当对应技能不存在时按标准流程补注册原版技能逻辑与翻译（若上游后续恢复则自动退让、不冲突）：
   - `ol__dujin`（独进）：兜底 `bloodybattle` 包王战·凌操（`king_btl__lingcao`），解决上游 `ol` 包移除 `ol__dujin` 导致点击详情/对局报错；
   - `zhendu`（鸩毒）：兜底 `sp` 包何太后（`hetaihou`），解决移除国战包 `hegemony` 后缺失基础版鸩毒技能的问题。

4. **统率模式与连续开局视角/座位安全修复**（全局保护 `血战3v3`、`22血战·推副将` 等所有控 AI 模式）
   - 包装客户端 `Client.changeSelf`：对不存在的目标 ID 进行空值拦截，**严禁将全局 `Self` 置空**；在未开局或座位号尚未通过 `ArrangeSeats` 排齐之前禁止触发 `notifyUI("ChangeSelf")`，彻底杜绝 `RoomModel.qml` 将座位写入 `order[-1]` 导致桌面少一个座位；
   - 包装客户端 `Client.startGame` 与 `Client.gameOver`：同房间连续开局或结算时自动将残留的 AI 视角归位回真人真身；
   - 包装服务端 `Room.gameOver`：结算前归位全部玩家的 `_observers`，防止控 AI 视角串台。

5. **`xdfamily` 无侵入隔离补丁（保留 5 个特色模式，保持原版「血战3v3」与本服称号纯净）**
   - 加载前自动对原版 `hx__3v3_mode` 与 `RoomBase.getSettings` 拍摄干净快照，并提前占坑阻止 `xdfamily` 包装 `server.task` 的 `TaskClass.resume` 假称号推送钩子；
   - 在 `postLoad` 队尾还原原版「血战3v3」的 `ui_settings`、`logic`、`getWinner` 及 `3v3NewCards` / `3v3thegeneralsNum` 原生设置读取，阻断其默认移除乐不思蜀及 15 个私服选项入侵；
   - 移除强行注入到 `tuifujiang`、`gamemode`、`standard` 等非 `xdfamily` 模式的借刀通用设置组；
   - 清除 `rainbow_titles.*` 假称号外观、`HX_BroadcastRoomTitles` 广播与 `hx_title` 任务，绝不干扰本服原生 `guojiang_titles` 称号体系；
   - 完整保留 `xdfamily_feature_pack` 下的 5 个特色模式（`双锋鏖鼎·双将血战`、`44竞技`、`龙虎问鼎`、`三将竞技`、`四将局`）及它们自身的设置与规则。

## 目录名与加载顺序

- 服务端安装目录名须保持为字母序排在 `offline_new` 之前的名称（推荐使用 `guojiang_compat`）。
- 仓库默认分支为 **`master`**，以兼容 `freekill-asio` 的 `upgrade` 逻辑。

## 安装示例（freekill-asio 控制台）

```text
install https://cnb.cool/guojiang-fk/guojiang_compat.git
```

## 许可

[GPL-3.0-or-later](https://www.gnu.org/licenses/gpl-3.0.html)
