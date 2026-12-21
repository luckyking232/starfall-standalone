"""D415 shop references. These checks need no client files or Lua interpreter."""
from collections import Counter
import json

from tools import extract_mainline_config as config


def table(name):
    raw = (config.TOOLS / f"{name}.json").read_bytes()
    rows = json.loads(raw)
    assert raw == config.serialize(rows)
    assert all(str(row["id"]) == key for key, row in rows.items())
    return {int(k): v for k, v in rows.items()}


def test_shelves_and_prices():
    shops = {s["type"]: s for s in table("BaseShop").values()}
    assert set(shops) == set(range(1, 8))
    assert {k for k, row in shops.items() if row["show_type"] == 1} == {1, 2, 7}
    grids = table("BaseShopGrid")
    assert Counter(g["shop_type"] for g in grids.values()) == {
        1: 17, 2: 96, 3: 6, 4: 7, 5: 12, 6: 5, 7: 28,
    }
    pools = table("BaseShopPool")
    assert Counter(p["grid_id"] for p in pools.values()) == Counter(grids.keys())
    assert {p["prob"] for p in pools.values()} == {10000}
    assert {p["id"] for p in pools.values() if not p.get("sell_price")} == {23150601}
    for p in pools.values():
        kind = grids[p["grid_id"]]["shop_type"]
        if "sell_price" not in p:
            assert kind == 3 and p["sell_price_type"] == 1
            continue
        category, currency, amount = map(int, p["sell_price"].split(":"))
        assert category == 1 and amount > 0
        assert currency in shops[kind]["bar_res"].values()
    ticket = pools[23110101]
    assert (ticket["grid_id"], ticket["item"], ticket["sell_price"]) == (
        23010101, "1:21100004:1", "1:21000201:60")
    assert grids[23010101]["sell_limit_time"] == 5


def test_rotation_windows_and_fixed_stock():
    grids = table("BaseShopGrid")
    pools = {p["grid_id"]: p for p in table("BaseShopPool").values()}
    windows = Counter()
    for gid, grid in grids.items():
        kind = grid["shop_type"]
        if kind in (3, 4):
            continue
        dated = "begin_time" in grid
        assert dated == ("end_time" in grid) == pools[gid]["item"].startswith("2:")
        if dated:
            assert kind in (2, 7) and grid["sell_limit_time"] == 1
            first, last = grid["begin_time"], grid["end_time"]
            day = "01" if kind == 2 else "05"
            assert first.endswith(day + "0500:MX0") and last.endswith(day + "0459:MX0")
            month = int(first[2:6]) * 12 + int(first[6:8])
            assert int(last[2:6]) * 12 + int(last[6:8]) == month + 1
            windows[kind, month] += 1
        if kind == 7 and dated:
            assert grid["reset_type"] == 0 and "reset_time" not in grid
        else:
            rule = {1: "3:010500:MX0", 2: "3:010500:MX0", 7: "3:050500:MX0"}.get(kind, "1:0500:MX0")
            assert grid["reset_type"] == 1 and grid["reset_time"] == {"1": rule}
    expected = {(2, 2024 * 12 + 8 + i): 2 for i in range(29)}
    expected.update({(7, 2026 * 12 + 6 + i): 1 for i in range(8)})
    assert windows == expected
