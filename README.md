# guojiang_compat

「果酱的3v3血战服」专属轻量兼容与模式裁剪扩展包（FreeKill / LunarLTK `SpecialPack`）。

## 功能

1. **国战依赖解绑垫片（`packages.hegemony.util`）**
   - 当服务器上未安装或已禁用 `hegemony` 包时，向 `package.preload["packages.hegemony.util"]` 注册等价的轻量 `compareKingdomWith` 实现；
   - 让 `offline_new/pkg/piracy_s/skills/fubo.lua` 在**零改动**的前提下正常加载运行，避免后续 `upgrade offline_new` 产生 git 冲突；
   - 若环境中存在且启用了真实 `hegemony/util.lua`，本垫片不会抢占。

2. **创房游戏模式列表裁剪**
   - **游戏模式（`gamemode`）**：仅保留 `欢乐斗地主`（`m_1v2_mode`）与 `2v2`（`m_2v2_mode`），隐藏其余 11 个子模式；
   - **线下游戏模式（`ofl__gamemode`）**：全部隐藏；
   - **OL游戏模式（`ol_gamemode`）**：全部隐藏；
   - 仅从各包的 `game_modes` 数组移除，**保留 `Fk.game_modes[mode]` 引用不置 `nil`**，防止客户端因缓存的 `preferedMode` 触发弹窗报错。

## 目录名与加载顺序

- 服务端安装目录名须保持为字母序排在 `offline_new` 之前的名称（推荐使用 `guojiang_compat`）。
- 仓库默认分支为 **`master`**，以兼容 `freekill-asio` 的 `upgrade` 逻辑。

## 安装示例（freekill-asio 控制台）

```text
install https://cnb.cool/guojiang-fk/guojiang_compat.git
```

## 许可

[GPL-3.0-or-later](https://www.gnu.org/licenses/gpl-3.0.html)
