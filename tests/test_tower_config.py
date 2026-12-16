"""Check D415 tower rows against the existing mainline snapshots."""

from collections import Counter
import json
import sys

import pytest

from tools import extract_mainline_config as mainline


@pytest.fixture(scope="module")
def tables():
    data = (mainline.TOOLS / "BaseTowerMap.json").read_bytes()
    maps = json.loads(data)
    assert len(maps) == 8 and mainline.serialize(maps) == data
    assert all(str(row["id"]) == key for key, row in maps.items())
    result = {name: {row["id"]: row for row in json.loads(
        (mainline.TOOLS / f"{name}.json").read_bytes()).values()}
        for name in ("BaseChapter", "BaseStage", "BaseMonsterGroup", "BaseMap")}
    result["BaseTowerMap"] = {row["id"]: row for row in maps.values()}
    return result


def tower_chapters(tables):
    return {key: row for key, row in tables["BaseChapter"].items() if row["type"] == 2}


def tower_stages(tables):
    return {key: row for key, row in tables["BaseStage"].items() if row["chapter_type"] == 2}


def test_map_chain_and_chapter_membership(tables):
    maps = tables["BaseTowerMap"]
    chapters = tower_chapters(tables)
    assert sorted(maps) == list(range(70072001, 70072009))
    assert [maps[key]["sort"] for key in sorted(maps)] == list(range(1, 9))
    covered = []
    for key in sorted(maps):
        row = maps[key]
        assert list(row["chapter_id"].values()) == list(
            range(50000201 + (key - 70072001) * 5, 50000206 + (key - 70072001) * 5))
        assert row["next"] == key + 1 if key < 70072008 else "next" not in row
        assert row.get("pre") == key - 1 if key > 70072001 else "pre" not in row
        covered += list(row["chapter_id"].values())
    assert sorted(covered) == sorted(chapters)
    assert len(covered) == len(set(covered)) == 40

    for key, chapter in chapters.items():
        assert chapter["type"] == 2
        assert chapter["next"] == (key + 1 if key < 50000240 else 0)
        assert chapter["pre"] == (key - 1 if key > 50000201 else 0)
        assert list(chapter["stages"].values()) == list(range(50120000 + (key - 50000200) * 100 + 1,
                                                              50120000 + (key - 50000200) * 100 + 6))


def test_stage_rows_links_and_references(tables):
    stages = tower_stages(tables)
    chapters = tower_chapters(tables)
    assert len(stages) == 200
    assert set(stages) == {v for c in chapters.values() for v in c["stages"].values()}
    assert Counter(s["type"] for s in stages.values()) == {1: 200}
    assert all(s["chapter_type"] == 2 and s["challenge_num"] == 1 for s in stages.values())
    assert all(s["challenge_reset"] == 0 and s["sweep_type"] == 0 for s in stages.values())
    assert all(s["win_condition"] == "1" for s in stages.values())
    assert all("cost" not in s and "drop_reward" not in s for s in stages.values())
    assert all(s["map_id"] in tables["BaseMap"] for s in stages.values())
    assert all(set(s["monster_group_list"]) == {"1"} and
               s["monster_group_list"]["1"] in tables["BaseMonsterGroup"] for s in stages.values())
    assert all(len(s["buff_list"]) == 1 for s in stages.values())

    missing_next = {key for key, s in stages.items() if "next" not in s}
    assert missing_next == {50120105 + i * 100 for i in range(40)}
    for chapter in chapters.values():
        ordered = list(chapter["stages"].values())
        for current, following in zip(ordered, ordered[1:]):
            assert stages[current]["next"] == {"1": following}
    missing_pre = {key for key, s in stages.items() if "pre" not in s}
    assert missing_pre == {50120101, 50122101}
    for chapter in chapters.values():
        ordered = list(chapter["stages"].values())
        for following, current in zip(ordered, ordered[1:]):
            assert stages[current]["pre"] == following


def test_open_conditions_and_rewards(tables):
    charts = tower_chapters(tables)
    levels = []
    for key in sorted(charts):
        chart = charts[key]
        parts = chart["open_condition"].split("|")
        assert parts[0].startswith("70020100:")
        levels.append(int(parts[0].split(":")[1]))
        if key == 50000201:
            assert len(parts) == 1
        else:
            assert parts[1] == f"70020200:{50120000 + (key - 50000200) * 100 - 100 + 5}"
        assert chart["chapter_reward"] == {"1": "1:21000001:600", "2": "1:21000003:10000",
                                           "3": "1:21010001:5000"}
        assert chart["chapter_reward_stage"] == 50120000 + (key - 50000200) * 100 + 5
    assert levels == [7, 8] + list(range(10, 37, 2)) + list(range(37, 61))

    stages = tower_stages(tables)
    groups = Counter(json.dumps(s["first_reward"], sort_keys=True) for s in stages.values())
    assert len(groups) == 8 and set(groups.values()) == {25}
    assert stages[50120101]["first_reward"] == {
        "1": "1:21000001:120", "2": "1:21000005:10",
        "3": "1:21010001:1000", "4": "1:21000003:1500"}
    assert stages[50124005]["first_reward"] == {
        "1": "1:21000001:120", "2": "1:21000005:10",
        "3": "1:21010001:2400", "4": "1:21000003:3600"}
    assert all(s["reward_show"] == {"1": "1:1:21000001:1", "2": "1:1:21010001:1",
                                    "3": "1:1:21000003:1"} for s in stages.values())
    assert stages[50120101]["name"] == {"__fn__": ["T", 80220001, "01"]}
    assert stages[50120101]["monster_group_list"] == {"1": 50220101}


def test_tower_selector_isolated_from_mainline(monkeypatch, tmp_path):
    tower = tmp_path / "BaseTowerMap.json"
    stage = tmp_path / "BaseStage.json"
    stage.write_bytes(b"untouched")

    def extract(tables):
        assert tables == mainline.TOWER_TABLES
        return {tower: b"snapshot"}

    monkeypatch.setattr(mainline, "extract", extract)
    monkeypatch.setattr(sys, "argv", ["extract_mainline_config", "--tower", "--write"])
    mainline.main()
    assert tower.read_bytes() == b"snapshot"
    tower.write_bytes(b"drift")
    monkeypatch.setattr(sys, "argv", ["extract_mainline_config", "--tower", "--check"])
    with pytest.raises(SystemExit, match="2"):
        mainline.main()
    assert tower.read_bytes() == b"drift" and stage.read_bytes() == b"untouched"
