<h1 align="center">
  <img src="docs/showcase/title.svg" width="480" alt="星落单机版 · Starfall Standalone">
</h1>

<p align="center"><strong>队长，今天想从哪一章继续？</strong></p>

<p align="center">
  和四名初始成员一起，离线重游深渊。<br>
  也可导入在线角色，和老队友继续旅程。
</p>

<p align="center">
  <img src="docs/showcase/festival.jpg" width="800" alt="守伊之约活动实机画面，花谷远处是连绵的雪山">
</p>

<p align="center">
  <code>Android</code> <code>中日配音</code> <code>多存档</code> <code>离线游玩</code>
</p>

<p align="center">
  <a href="#游戏特色">特色</a> · <a href="#安装与开局">安装</a> · <a href="#常见问题">答疑</a> · <a href="docs/game-guide.md">玩法指南</a>
</p>

## 游戏特色

### 从第一次布阵到第 25 章

看清敌人的站位，把异刃调到能直取后排的位置。等总攻蓄满，再决定谁先出手。主线共有 **25 章、287 关**，在「事迹」里还可以重温已解锁的剧情和 CG。

<p align="center">
  <img src="docs/showcase/story.jpg" width="49%" alt="序章中的菲尼斯与蒂娜对话">
  <img src="docs/showcase/battle.jpg" width="49%" alt="四名初始成员在林间迎战魔物">
</p>

### 招募想见的人，重访喜欢的活动

在「五星自选」里为心仪的成员提高招募概率，换人也能保留保底进度。雪拉与蕾姆的两期日服联动招募常驻开放。想重玩活动，到「设置 → 账号 → 切换活动」选好，再点主页横幅出发。

<p align="center">
  <img src="docs/showcase/recruit.jpg" width="49%" alt="十连招募结果，十名成员依次亮相">
  <img src="docs/showcase/crossover.jpg" width="49%" alt="日服联动活动，雪拉和蕾姆在林间相遇">
</p>

### 给每支队伍留一份存档

留一档接着玩，再开一档从序章试试新阵容。成员、物资和活动进度各自保存。要换手机，在「存档管理」选中旧档点「导出文件」，把 JSON 文件复制到新设备后，用「文件导入」恢复。

<p align="center">
  <img src="docs/showcase/saves.jpg" width="49%" alt="选档页并列显示导入的 60 级队伍和刚刚新建的 1 级队伍">
  <img src="docs/showcase/import.jpg" width="49%" alt="在线导入页，选择官服、TapTap 或 B 服并确认本次授权">
</p>

## 安装与开局

1. 在 Android 设备上安装已签名的单机版 APK，可与官方版并存。首次启动时选择中文或日文配音，等待内置资源准备完成。
2. 在「选择存档」里点「新建存档」，选中后点「进入游戏」。已有备份可选「文件导入」，想接着玩自己的在线角色可选「在线导入」。
3. 两种导入都会先显示预览。核对角色、等级和成员后，点「新建并导入」。原有存档会保留。

第一次游玩可参考[序章教学](docs/onboarding.md)和[主线指南](docs/mainline.md)。需要自行生成安装包时，请看[构建手册](docs/build.md)。

## 常见问题

**不登录能玩吗？**<br>
可以。新建存档、读档、游玩和文件备份都能断网完成。单机版保留联网权限，原客户端的 SDK 也可以访问网络。

**在线导入会影响原角色吗？**<br>
你主动授权后才会读取进度，登录可能使其他设备上的游戏下线。此后进度保存在本机，不会同步或回写。

**哪些渠道可以导入？**<br>
官服通过官方页面登录，TapTap 与 B 站需相应客户端，B 站还需安装包内有对应配置。能否导入取决于渠道服务。请先看[授权与迁移范围](docs/save-import.md)，仅在可信网络操作。

**卸载后还能找回进度吗？**<br>
卸载前请先把每份存档[导出到应用目录之外](docs/save-manager.md#文件备份与恢复)。备份是明文文件，请妥善保管。误删的本机存档可在永久删除前从回收站恢复。

**集市会扣款吗？**<br>
集市中标人民币价格的商品不会实际扣款，使用游戏货币购买仍会消耗本档余额。

**能和其他玩家联机吗？**<br>
聊天、好友和竞技对手由本机模拟，无法与其他玩家联机。

---

<p align="center">
  <a href="docs/game-guide.md">玩法指南</a> · <a href="docs/save-manager.md">存档管理</a> · <a href="https://github.com/luckyking232/starfall-standalone/issues">问题反馈</a> · <a href="docs/developer-guide.md">参与开发</a>
</p>

<p align="center">
  本项目为非官方单机版。自有代码与文档采用 <a href="LICENSE">MIT 许可</a>，原游戏及素材归属见 <a href="NOTICE">版权说明</a>。
</p>
