# 219 集市、兑换与商城：协议字段事实与配置对接

- 供数方：协议/数据组（Lenfoled）
- 对口：上游任务表 219（集市、兑换、NPC/商店）——协议字段 + 配置数据，reference-only
- 依据：PR-1 协议 schema（10201-10204 商店段）+ 固定版配置表导出（lua54vm 管线）
- 附件：`tools/` 3 张商店配置表 JSON

## 一、协议面

| 消息号 | 名称 | 请求 | 响应 |
| --- | --- | --- | --- |
| 10201 / 110201 | GetShopInfoReq / Rsp | `types(1)[]`（商店类型列表） | `repeated ShopShowInfo shopList(1)` |
| 10202 / 110202 | BuyShopGoodsReq / Rsp | `gridId(1)`, `num(2)` | `repeated ItemTuple goods(1)`（购买的商品）, `ShopShowInfo shop(2)` |
| 10203 / 110203 | RefreshShopGoodsReq / Rsp | `shopType(1)` | 刷新结果 |
| 10204 / 110204 | BuySealShopGoodsReq / Rsp | 刻印商店购买 | 购买结果 |

核心结构：

```
ShopGoodsInfo { gridId, goodsId, boughtNum（购买次数）, nextRefreshTime（下次刷新）, unlocked, unlockTime }
ShopGridInfo { gridId, goodsId, boughtNum, nextRefreshTime, unlocked, startTime }
```

## 二、配置表语义（3 表）

| 表 | 行数 | 语义 |
| --- | --- | --- |
| BaseShop | 7 | 商店（23000001）：type、open_condition（`70020100:1` 等级 1 解锁）、sort_index、show_type、bar_res（banner 资源） |
| BaseShopGrid | 171 | 商店格子（23010101）：shop_type、reset_type、reset_time（`3:010500:MX0` 周期刷新）、sell_limit_time、open_condition、sort_index |
| BaseShopPool | 171 | 商品池（23110101）：grid_id、item（`1:21100004:1`）、sell_price（`1:21000201:60`）、prob（万分比概率）、open_condition |

## 三、消费链路（离线投影建议）

```
10201 GetShopInfo(types) -> 按类型下发 shopList（各商店格子状态）
10202 BuyShopGoods(gridId, num) -> 校验限购/余额 -> 扣 sell_price -> goods 发放
10203 RefreshShopGoods(shopType) -> 按 reset_time 刷新商品池
10204 BuySealShopGoods -> 刻印商店专用购买
```

要点：
1. **三层结构**：BaseShop（商店）→ BaseShopGrid（格子）→ BaseShopPool（商品池）——格子挂商品池
2. **刷新机制**：BaseShopGrid.reset_type + reset_time（`3:010500:MX0`——3 日 05:00 重置）
3. **概率商品**：BaseShopPool.prob 万分比（随机商品池）
4. 限购：sell_limit_time + boughtNum（购买次数）
5. 与活动商店（10803/10815/10823）是不同系统——本商店为常驻商城

## 四、数据边界声明

1. 3 表为固定版导出；`类型:id:值` 格式与养成一致
2. ShopShowInfo 结构按 ShopGoodsInfo 惯例（格子状态快照）
3. 第六位成员参考实现（shop.py 48KB）覆盖批购/限购/余额/退回——「额外刷新需核对，避免重复开发」
4. 活动商店（BaseActivityShop 系）未在本次导出，按需补充
