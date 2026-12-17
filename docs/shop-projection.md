# 集市配置与消息

[认领 #104](https://github.com/luckyking232/starfall-standalone/issues/104) · Lenfoled 提供三张表和初稿。本文核对 D415 的 `Proto.Schema`、`ShopService`、`ShopData` 和 [单机实现](../runtime/StandaloneShop.lua)。上游资料编号为 219，仓库任务为 T18。操作流程和开放范围见[代币兑换与刻印货架](shop.md)。

## 查询、购买和刷新

消息名分别加 Req 和 Rsp。括号内为字段号，数组用 `[]` 表示。

| 请求 / 响应 | 消息名 | 请求 | 响应 |
| --- | --- | --- | --- |
| 10201 / 110201 | GetShopInfo | types(1)[] | ShopShowInfo[] shopList(1) |
| 10202 / 110202 | BuyShopGoods | gridId(1)、num(2) | ItemTuple[] goods(1)、ShopShowInfo shop(2) |
| 10203 / 110203 | RefreshShopGoods | shopType(1) | ShopShowInfo shop(1) |
| 10204 / 110204 | BuySealShopGoods | BuyInfo[] bought(1) | ItemTuple[] goods(1)、ShopShowInfo shop(2) |

- `ShopShowInfo` 依次包含 uin(1)、typeId(2)、refreshNum(3)、nextRefreshTime(4)、isOpen(5)、ShopGridInfo[] goods(6)、manorFreeCount(7)。uin 和 nextRefreshTime 为 int64，isOpen 为 bool。
- `ShopGridInfo` 的字段为 gridId(1)、goodsId(2)、boughtNum(3)、nextRefreshTime(4)、unlocked(5)、startTime(6)、endTime(7)、unlockTime(8)。时间为 int64，unlocked 为 bool。另一个结构 `ShopGoodsInfo` 的第 6 字段直接是 unlockTime，不能替代格位列表。
- `BuyInfo` 为 gridId(1)、num(2)。普通购买按格位结算，刻印批购只收 5 类货架的格位，重复格位或任意一项失败时整笔拒绝。购买响应的 goods 是奖励，shop.goods 才是新库存。
- 10203 有协议定义。当前客户端 `ShopService.Init` 和单机处理器只接入 10201、10202、10204。到刷新点后，单机按本地时钟重算已打开的货架，通过 10201 的应答更新缓存和界面。活动商店走各自的消息。

## 怎样从格位查到商品

`BaseShop.type` 对应 `BaseShopGrid.shop_type`，格位的 id 对应 `BaseShopPool.grid_id`。以奇迹留影为例，货架 1 的格位 23010101 指向商品 23110101。每张消耗 60 闪烁星辉，每月最多买 5 张。请求传格位编号和数量，价格由单机端读取。

- 固定表共 7 个商店、171 个格位和 171 条商品。每格恰有一条商品记录，prob 全为 10000。商品轮换由日期决定。`bar_res` 列的是货币编号。
- 单机目前覆盖 1、2、7、5、6 类的 158 个格位，含轮换商品。1、2 类的 `3:010500:MX0` 在每月 1 日 05:00 刷新。7 类常驻格在每月 5 日 05:00 刷新。5、6 类在每天 05:00 刷新。时间均取北京时间。
- 66 个成员格限购 1 次。2 类自 2024 年 8 月起共 29 期，每期 2 格。7 类自 2026 年 6 月起共 8 期，每期 1 格，这八格只有 begin_time 和 end_time 指定档期。档期用尽后重复轮换是单机规则。
- 3、4 类庄园店另有 13 格。商品 23150601 只有 sell_price_type，缺少 sell_price，不能按免费商品处理。

## 复验

```sh
python -m tools.extract_mainline_config --shop --check
python -m pytest -q tests/test_shop_config.py tests/test_shop.py
```

重导时将 `--check` 换成 `--write`。配置测试直接读取三张快照。原窗口及交易回归需要先按[构建手册](build.md)准备本地参考模块。
