# 星落单机版原主页基座验收

本文保留当时的 3 级种子验收记录。当前新档从 1 级开始，导航独立开放，详见[旅程与团队成长](mainline.md)。

2026-12-11，MuMu 实例 0，Android 15，ARM64，经 MuMu 的 ARM 转译执行原 Unity 2021.3.32f1c1 客户端。测试范围是独立安装、包内资源自动准备、本地账号、原主页与基础成员浏览及导航。战斗、抽卡、完整养成等业务另行实现。

## 当前产物

| 项目 | 内容 |
| --- | --- |
| 名称 / 包名 | 星落单机版 / `dev.fallstar.standalone` |
| 文件 | `dist/starfall-standalone-home.apk` |
| 大小 | 4,194,765,980 B |
| SHA-256 | `0e499ae3670150723c5f2e9d94fa276d02b716acbddaa19b7a9967c65e64b043` |
| 签名 | APK v1/v2/v3；证书 SHA-256 `d5d906cdb88be4220b71b8561bcf3fbf76b23f2182b3d8d46e402829423db0e2` |
| 资源 | `134405862109014364` / `A162.D415.O170.V6` |
| 本地身份 | UID 10001 / 单机玩家；初始账号 3 级、初始菲尼斯 1 级 |
| 权限 | 无 `INTERNET`、`READ_PHONE_STATE` 声明 |

原官方 APK 的六个 DEX、38 个原生库及普通成员的压缩载荷逐项保持。原资源卷前缀保持，7,523 个冻结增量纳入同一包内卷。原 xasset 自动准备四份 catalog，游戏资源从 APK 加载；验收没有用 ADB 预置游戏资源。登录入口只替换原 LoginScriptList 的 193 B 槽，保留其余 13,718 个 Lua 资产，包内 Lua 从签名后固定的第 128 字节读取。源输入、索引、卷和每项校验见本地 `.local/packed-build/inventory.json`。

## 设备轨迹

| 条件 | 已有实测证据 | 结论 |
| --- | --- | --- |
| 独立身份与官方版并存 | 桌面同时显示“星落”和“星落单机版”；官方 APK SHA 仍为 `ab9a6977a701aa6e7c4bef8777d47f0dde18910cfff21d8bc88c73908cdeb7ad`，安装更新时间仍为 2026-12-10 22:34:13 | 通过 |
| 物理断网清数据首次启动 | 旧权限完整候选 6e27…：18:14:42–18:15:41；飞行模式 1、Wi-Fi/移动数据 0，起止均 `Active default network: none`；实际原主页、成员与详情，profile revision 3/session 1 | 资源自含与首次本地身份通过；该候选因导航问题撤回 |
| 物理断网强停冷启动 | 同候选 18:17:48–18:18:29；同样无默认网络；profile 全部业务字段保持，revision 4/session 2、相同 UID 与创建时间 1796984121 | 持久性通过 |
| 最近任务冷进程恢复 | 原进程 49108 在不清数据、不清任务的后台终止后，实点 Task 47 恢复原 Unity Activity，PID 52004；原主页可见，revision 5/session 3、相同身份 | 通过 |
| 导航修复覆盖升级 | PID 55121；旧档账号 1→3，profile 除账号等级外与升级前逐字段相等；UID 10001/createStamp 1796984121 保持，revision 5/session 3→7/session 4 | 通过 |
| 原返回/主页/快捷菜单 | 18:46–18:49 实点主页→成员→详情→返回成员→返回主页、详情城堡直达、成员快捷菜单展开并用返回收起后保留成员页 | 通过 |
| 修复版物理断网冷启 | 18:49:45–18:50:25，PID 57654；起止无默认网络，实际原主页、带三项原导航的成员与详情；完整 profile 保持，revision 7/session 4→8/session 5 | 通过 |

断网测试在模拟器内独立运行控制脚本，带自动恢复。Wi-Fi 切换会使 ADB 的旧连接失效，恢复后只重建本实例的连接。最终网络需核对回原状态：飞行模式 0、Wi-Fi 1、移动数据 1。三个临时诊断夹具包已移除，官方 App、既有星落本地服务端与当前单机 App 保留。

## 导航问题与修复

早期种子在跳过新手流程后仍使用账号 1 级。原公共组件按 `BaseFeature` 的 JUMP_HOME/DETAIL/BACK 三项 3 级门槛静默隐藏按钮。原教程前五关的 25 点账号经验恰好升到 3 级，账号等级与角色等级不同。原 CommonResource 和 Card 的 FUI/图集逐字节核查完整，原同版实机及录像都有三项导航。

修复采用三项原配置的最低账号起点，通过现有 CAS 存档接口迁移低等级旧档，保留 UID、创建时间、经验、角色、道具和关卡等其他字段；不发奖励、不标记通关、不改按钮显隐或原返回回调。保存失败会停止登录，不推进 session。源码、原窗口消费者与断点测试见 `eb6c4c1`。完整宿主测试为 133 passed、55 subtests，独立导航复审通过。设备验收须包含实际点击闭环。

## 当前业务边界

可进入原主页并浏览初始成员和普通详情。账号 3 级会依原规则显示更多入口；这些入口的业务完成度需各自验收。现阶段未实现请求有明确失败响应；已见 `GetLimitChallengeInfoReq`、`ClickCardStoryEventReportReq`、`GetAllShowFashionReq`。后者在旧候选换装页产生过原 Lua 空数据异常，换装不属于已验收能力。当前产物是原主页基座，不能宣称全游戏系统已完成。

本地详细证据位于 `.local/device/physical-offline-fresh/`、`physical-offline-cold/`、`packed-full/recent-cold-complete/`、`navigation-fix/`、`navigation-offline-cold/` 及 `packed-full/navigation-*`。同版截图、录像时间点及资源核查见 `.local/ui-reference-audit/REPORT.md`，源码门槛与原回调见 `.local/ui-navigation-source/REPORT.md`。交付 APK 为复制后重新计算 SHA-256 的独立文件，散列与上述实际安装的签名候选一致。
