"""D415 cross-table checks that also run without the resource submodule."""

from collections import Counter
import json
import sys

import pytest

from tools import extract_gacha_config as gacha


def _by_id(rows, count):
    indexed = {row["id"]: row for row in rows}
    assert len(indexed) == len(rows) == count
    return indexed


def test_content_and_card_stars():
    snapshot = json.loads(gacha.POOLS.read_bytes())
    stars = snapshot["BaseCardStar"]
    pools = _by_id(snapshot["BaseGacha"], 101)
    assert sorted(pools) == list(range(24000001, 24000102))
    seen = set()
    for pool in pools.values():
        content = pool["content"]
        assert len(content) == 11
        assert content[0].startswith("C,806140")
        assert content[1] == ("A,4,80614006" if pool["id"] == 24000001 else "A,4,80614001")
        assert [content[i] for i in (4, 7, 9)] == ["D,3,80614002", "B,2,80614003", "B,1,80614004"]
        groups = [content[i].split(":") for i in (2, 5, 8, 10)]
        for ids, expected in zip(groups, ({5}, {4}, {3}, {1, 2})):
            assert {stars[key] for key in ids} == expected
            seen.update(ids)
        for index in (3, 6):
            assert set(content[index].split(":")) <= {"0", "80614005"}
        assert len(groups[2]) == 9
        assert Counter(stars[key] for key in groups[3]) == {1: 3, 2: 9}
    assert seen == set(stars) and len(seen) == 108
    regular = pools[24000002]["content"]
    assert [len(regular[i].split(":")) for i in (2, 5, 8, 10)] == [47, 30, 9, 12]
    assert pools[24000003]["content"][3] == "80614005:0:0:0:0:0:0:0"
    assert pools[24000003]["content"][6] == "0"
    for key in (24000017, 24000020):
        content = pools[key]["content"]
        assert [len(content[i].split(":")) for i in (5, 6)] == [22, 24]


def test_drop_groups_modes_and_bottom_references():
    snapshot = json.loads(gacha.POOLS.read_bytes())
    pools = _by_id(snapshot["BaseGacha"], 101)
    modes = _by_id(snapshot["BaseGachaMode"], 201)
    bottom = _by_id(json.loads(gacha.BOTTOM.read_bytes()), 201)
    ups = _by_id(snapshot["BaseGachaBottomUp"], 100)
    assert {key for pool in pools.values() for key in pool["gacha_mode"]} == set(modes)
    assert {key for pool in pools.values() for key in pool["bottom_pool"]} == set(bottom)
    assert {pool["bottom_up"] for pool in pools.values() if "bottom_up" in pool} == set(ups)
    assert Counter(row["bottom_num"] for row in bottom.values()) == {70: 100, 10: 101}
    for key, pool in pools.items():
        drops = [entry.split(":") for entry in pool["drop_pool"]]
        assert [int(weight) for _, weight in drops] == [200, 1000, 3000, 5800]
        group_ids = [int(group) for group, _ in drops]
        assert len(set(group_ids)) == 4
        rows = [bottom[num] for num in pool["bottom_pool"]]
        mode_rows = [modes[num] for num in pool["gacha_mode"]]
        if key == 24000001:
            assert "bottom_up" not in pool
            assert mode_rows[0]["cost"] == ["1:21100001:8"]
            assert mode_rows[0]["max_num"] == 3
            expected = [(10, 2, group_ids[1])]
        else:
            if key == 24000002:
                first, up_type = 3, 101
            elif pool.get("limit_type") == 1:
                first, up_type = 21, 301
            else:
                first, up_type = 11, 201
            expected = [(70, first, group_ids[0]), (10, first + 1, group_ids[1])]
            up = ups[pool["bottom_up"]]
            assert (up["bottom_type"], up["up_pool"]) == (up_type, group_ids[0])
            assert (up["up_add"][0], up["up_add"][-1]) == ("61:61:500", "70:70:9850")
        assert [(r["bottom_num"], r["bottom_type"], r["drop_pool"]) for r in rows] == expected
        assert [r["gacha_time"] for r in mode_rows] == ([10] if key == 24000001 else [1, 10])

    # IDs are scoped to a table. 24002012 also names the departure pool's bottom row.
    assert pools[24000001]["bottom_pool"] == [24002012]
    for key, mode, hard, soft in ((24000100, 24002001, 24003001, 24004001),
                                   (24000101, 24002011, 24003011, 24004011)):
        assert pools[key]["gacha_mode"] == [mode, mode + 1]
        assert pools[key]["bottom_pool"] == [hard, hard + 1]
        assert pools[key]["bottom_up"] == soft


def test_check_reports_drift_without_overwriting_files(monkeypatch, tmp_path, capsys):
    pools = tmp_path / gacha.POOLS.name
    bottom = tmp_path / gacha.BOTTOM.name
    snapshots = {pools: b"pools", bottom: b"bottom"}
    monkeypatch.setattr(gacha, "extract", lambda: snapshots)
    monkeypatch.setattr(sys, "argv", ["extract_gacha_config", "--write"])
    gacha.main()
    assert {path: path.read_bytes() for path in snapshots} == snapshots

    monkeypatch.setattr(sys, "argv", ["extract_gacha_config", "--check"])
    gacha.main()
    bottom.write_bytes(b"changed")
    with pytest.raises(SystemExit) as error:
        gacha.main()
    assert error.value.code != 0
    assert bottom.name in capsys.readouterr().err
    assert bottom.read_bytes() == b"changed"
