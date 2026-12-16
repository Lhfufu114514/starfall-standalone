"""Check D415 RaidBoss reward rows and the BOSS_CHALLENGE chapters and stages."""

from collections import Counter
import json
import sys

import pytest

from tools import extract_mainline_config as mainline


@pytest.fixture(scope="module")
def tables():
    data = (mainline.TOOLS / "BaseRaidBossReward.json").read_bytes()
    rewards = json.loads(data)
    assert len(rewards) == 396 and mainline.serialize(rewards) == data
    assert all(str(row["id"]) == key for key, row in rewards.items())
    result = {name: {row["id"]: row for row in json.loads(
        (mainline.TOOLS / f"{name}.json").read_bytes()).values()}
        for name in ("BaseChapter", "BaseStage", "BaseMonsterGroup", "BaseMap")}
    result["BaseRaidBossReward"] = {row["id"]: row for row in rewards.values()}
    return result


def test_reward_phases_and_rank_bands(tables):
    rewards = tables["BaseRaidBossReward"]
    assert sorted(rewards) == sorted(24020000 + phase * 100 + band
                                     for phase in range(1, 67) for band in range(1, 7))
    for phase in range(1, 67):
        rows = [rewards[24020000 + phase * 100 + band] for band in range(1, 7)]
        assert [row["phase"] for row in rows] == [phase] * 6
        assert [row["rank_type"] for row in rows] == [1, 1, 2, 2, 2, 2]
        assert [row["rank_high"] for row in rows] == [1, 6, 0, 0, 0, 0]
        assert [row["rank_low"] for row in rows] == [5, 50, 1000, 3000, 5000, 10000]
        assert [row["rank_text"] for row in rows] == ["5", "50", "10", "30", "50", "100"]


def test_reward_items(tables):
    rewards = tables["BaseRaidBossReward"]
    tokens = set()
    for key, row in rewards.items():
        items = [entry.split(":") for entry in row["reward"].values()]
        assert all(kind == "1" and int(count) > 0 for kind, _, count in items)
        ids = [item for _, item, _ in items]
        expected = Counter({"21000001": 1, "21000003": 1})
        if ids[0].startswith("21181"):
            expected[ids[0]] = 1
        assert Counter(ids) == expected
        band = int(key) % 100
        if band <= 4:
            assert len(items) == 3 and ids[1] == "21000001" and ids[2] == "21000003"
            tokens.add(ids[0])
        else:
            assert len(items) == 2 and ids[0] == "21000001" and ids[1] == "21000003"
    assert tokens == {f"21181{number:03d}" for number in range(1, 16)}


def test_chapter_chain_and_difficulty_ladder(tables):
    chapters = {key: row for key, row in tables["BaseChapter"].items() if row["type"] == 7}
    stages = {key: row for key, row in tables["BaseStage"].items() if row["chapter_type"] == 7}
    assert sorted(chapters) == list(range(50003001, 50003067))
    assert Counter(chapter["show_type"] for chapter in chapters.values()) == {1: 15, 2: 15, 3: 14, 4: 13, 5: 9}
    assert all(set(chapter) == {"id", "next", "open_condition", "pre", "show_type", "stages", "type"}
               for chapter in chapters.values())
    assert all(chapter["open_condition"] == "70020100:1" for chapter in chapters.values())
    for cid, chapter in chapters.items():
        assert chapter["pre"] == (cid - 1 if cid > 50003001 else 0)
        assert chapter["next"] == (cid + 1 if cid < 50003066 else 0)
        ladder = list(chapter["stages"].values())
        assert len(ladder) == 9
        assert [stages[sid]["difficulty_level"] for sid in ladder] == list(range(1, 10))
        for current, following in zip(ladder, ladder[1:]):
            assert stages[current]["next"] == {"1": following}
            assert stages[following]["pre"] == current
        assert "pre" not in stages[ladder[0]] and "next" not in stages[ladder[-1]]
    covered = [sid for chapter in chapters.values() for sid in chapter["stages"].values()]
    assert len(covered) == 594 and set(covered) == set(stages)


def test_stage_rows_shared_contract(tables):
    stages = {key: row for key, row in tables["BaseStage"].items() if row["chapter_type"] == 7}
    assert min(stages) == 50170011 and max(stages) == 50170669
    assert Counter(stage["type"] for stage in stages.values()) == {1: 594}
    assert Counter(stage["rounds"] for stage in stages.values()) == {1: 18, 2: 45, 3: 531}
    assert all(stage["challenge_num"] == -1 and stage["challenge_reset"] == 0 for stage in stages.values())
    assert all(stage["sweep_type"] == 0 and stage["win_condition"] == "1" for stage in stages.values())
    assert all(stage["map_id"] == 10710 and "cost" not in stage and "drop_reward" not in stage
               for stage in stages.values())
    assert all(set(stage["monster_group_list"]) == {"1"} for stage in stages.values())
    used = {stage["monster_group_list"]["1"] for stage in stages.values()}
    assert len(used) == 72 and min(used) == 50281001 and max(used) == 50281089
    assert all(group in tables["BaseMonsterGroup"] for group in used)
    assert 10710 in tables["BaseMap"]
    for stage in stages.values():
        if stage["difficulty_level"] == 9:
            assert stage["limit_frame"] == 5400 and "first_reward" not in stage
        else:
            assert stage["limit_frame"] == 3600
            assert stage["first_reward"] == {
                "1": f"1:21000402:{10 if stage['difficulty_level'] >= 7 else 5}",
                "2": "1:21000001:50"}


def test_raidboss_selector_isolated_from_mainline(monkeypatch, tmp_path):
    reward = tmp_path / "BaseRaidBossReward.json"
    stage = tmp_path / "BaseStage.json"
    stage.write_bytes(b"untouched")

    def extract(tables):
        assert tables == mainline.RAIDBOSS_TABLES
        return {reward: b"snapshot"}

    monkeypatch.setattr(mainline, "extract", extract)
    monkeypatch.setattr(sys, "argv", ["extract_mainline_config", "--raidboss", "--write"])
    mainline.main()
    assert reward.read_bytes() == b"snapshot"
    reward.write_bytes(b"drift")
    monkeypatch.setattr(sys, "argv", ["extract_mainline_config", "--raidboss", "--check"])
    with pytest.raises(SystemExit, match="2"):
        mainline.main()
    assert reward.read_bytes() == b"drift" and stage.read_bytes() == b"untouched"
