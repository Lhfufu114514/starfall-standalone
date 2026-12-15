from html import escape, unescape
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

import pytest


ROOT = Path(__file__).resolve().parents[1]
COPIED_FILES = {"index.html", "style.css", "app.js", "tasks.js", "progress.json"}
PUBLIC_FILES = COPIED_FILES | {"LICENSE", "tasks.html"}
TASK_SOURCE = ROOT / "docs" / "development-tasks.md"


def test_cli_builds_the_real_site_without_packaging_other_files(tmp_path):
    output = tmp_path / "preview" / "starfall-standalone"
    run = subprocess.run(
        [sys.executable, "-m", "tools.build_site", "--output-dir", str(output)],
        cwd=ROOT, capture_output=True, text=True,
    )
    assert run.returncode == 0, run.stderr
    assert {p.relative_to(output).as_posix() for p in output.rglob("*")} == PUBLIC_FILES
    for name in COPIED_FILES:
        assert (output / name).read_bytes() == (ROOT / "site" / name).read_bytes()
    assert (output / "LICENSE").read_bytes() == (ROOT / "LICENSE").read_bytes()
    assert 'href="tasks.html"' in (output / "index.html").read_text(encoding="utf-8")


def test_tasks_are_readable_in_the_static_page(tmp_path):
    from tools.build_site import build_site

    output = build_site(tmp_path / "preview")
    page = (output / "tasks.html").read_text(encoding="utf-8")
    markdown = TASK_SOURCE.read_text(encoding="utf-8")
    stages = re.findall(r"^## (\d，[^\n]+)\n(.*?)(?=^## |\Z)", markdown, re.M | re.S)
    assert len(stages) == len(re.findall(r"<section [^>]*data-task-phase=", page)) == 7
    assert sorted(re.findall(r'<article [^>]*id="task-(T\d{2})"', page)) == [
        f"T{number:02d}" for number in range(45)
    ]
    for phase, phase_body in stages:
        phase_html = re.search(rf'<section [^>]*data-task-phase="{phase[0]}"[^>]*>(.*?)</section>', page, re.S)[1]
        assert escape(phase) in phase_html
        for identity, title, task_body in re.findall(
            r"^### (T\d{2}) ([^\n]+)\n(.*?)(?=^### |\Z)", phase_body, re.M | re.S,
        ):
            card_html = re.search(rf'<article [^>]*id="task-{identity}"[^>]*>(.*?)</article>', phase_html, re.S)[1]
            card_text = unescape(re.sub(r"<[^>]+>", "", card_html))
            assert title in card_text
            dependency = re.search(r"^依赖：(.+)$", task_body, re.M)[1]
            assert dependency in card_text
            for reference in set(re.findall(r"T\d{2}", dependency)):
                assert f'href="#task-{reference}"' in card_html
            subitems = re.findall(r"^- \[ \] (.+)$", task_body, re.M)
            assert card_html.count("<li>") == len(subitems)
            assert "<details>" in card_html
            for subitem in subitems:
                assert subitem.replace("`", "") in card_text
    assert 'href="index.html"' in page
    assert 'src="tasks.js"' in page
    assert "显示 45 / 45 项任务" in page
    assert "当前 APK 已验收的功能见开发进度" in page
    assert "前置按已验收的最小子项交付" in page
    assert "https://github.com/luckyking232/starfall-standalone/issues" in page
    assert "https://github.com/luckyking232/starfall-standalone/pulls" in page


def test_task_filters_and_hidden_dependency_navigation():
    node = shutil.which("node")
    if node is None:
        pytest.skip("this environment cannot run Node.js")
    script = """
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
function element(fields = {}) {
  return {
    hidden: false, handlers: {},
    addEventListener(name, handler) { this.handlers[name] = handler; },
    ...fields,
  };
}
function card(identity, textContent) {
  const details = {open: false};
  return element({
    id: "task-" + identity, textContent, details,
    querySelector(selector) { assert.equal(selector, "details"); return details; },
    scrollIntoView() { this.scrolled = true; },
  });
}
function phase(id, cards) {
  return element({
    dataset: {taskPhase: id},
    querySelectorAll(selector) { assert.equal(selector, ".task-card"); return cards; },
  });
}
const t00 = card("T00", "原版取证 资料登记");
const t01 = card("T01", "共享存档 依赖 T00");
const t08 = card("T08", "战斗结算 依赖 T01");
const phases = [phase("0", [t00, t01]), phase("2", [t08])];
const elements = Object.fromEntries([t00, t01, t08].map(item => [item.id, item]));
for (const name of ["controls", "phase", "search", "count", "empty", "clear"]) {
  elements["task-" + name] = element();
}
const search = elements["task-search"];
const select = elements["task-phase"];
search.value = "";
search.focus = () => {};
select.value = "all";
elements["task-controls"].hidden = true;
const location = {hash: "#task-T08"};
const window = element();
const document = element({
  getElementById(id) { return elements[id]; },
  querySelectorAll(selector) { assert.equal(selector, "[data-task-phase]"); return phases; },
});
vm.runInNewContext(fs.readFileSync("site/tasks.js", "utf8"), {document, location, window});
assert.equal(elements["task-controls"].hidden, false);
assert.ok(t08.details.open && t08.scrolled);
assert.equal(elements["task-count"].textContent, "显示 3 / 3 项任务");

select.value = "2";
select.handlers.change();
assert.ok(phases[0].hidden && !phases[1].hidden);
search.value = "资料";
search.handlers.input();
assert.ok(elements["task-empty"].hidden === false);
assert.equal(elements["task-count"].textContent, "显示 0 / 3 项任务");
elements["task-clear"].handlers.click();
assert.ok(!t00.hidden && !t01.hidden && !t08.hidden);
search.value = "存档";
search.handlers.input();
assert.ok(t00.hidden && !t01.hidden && t08.hidden);
search.value = "ｔ００";
search.handlers.input();
assert.ok(!t00.hidden && t01.hidden && t08.hidden);

// Navigation reveals a dependency even when a filter hid its card and phase.
location.hash = "#task-T08";
window.handlers.hashchange();
assert.ok(!t08.hidden && t08.details.open && t08.scrolled);
assert.equal(search.value, "");
select.value = "2";
select.handlers.change();
const link = {getAttribute: () => "#task-T01"};
document.handlers.click({button: 0, target: {closest: () => link}});
assert.ok(!t01.hidden && t01.details.open);
assert.equal(select.value, "all");
"""
    run = subprocess.run([node, "-e", script], cwd=ROOT, capture_output=True, text=True, encoding="utf-8")
    assert run.returncode == 0, run.stderr


def test_real_ledger_distinguishes_scope_and_historical_artefacts():
    from tools.build_site import validate_progress

    data = json.loads((ROOT / "site/progress.json").read_bytes())
    validate_progress(data)
    features = {item["id"]: item for item in data["features"]}
    records = {item["id"]: item for item in data["evidence"]}
    assert features["RUN-02"]["device"]["outcome"] == "verified"
    assert features["RUN-06"]["device"]["records"] == ["members-device"]
    for identity in ("GAME-01", "GAME-02"):
        assert features[identity]["implementation"] == "planned"
    for identity in ("GAME-03", "GAME-05", "GAME-06", "GAME-07"):
        assert features[identity]["implementation"] == "available"
        assert features[identity]["host"]["records"] == ["systems-host"]
        assert features[identity]["device"]["records"] == ["systems-device"]
    assert features["GAME-08"]["implementation"] == "available"
    assert features["GAME-08"]["host"]["records"] == ["systems-host"]
    assert features["GAME-08"]["device"]["records"] == ["seal-device"]
    assert features["GAME-09"]["implementation"] == "available"
    assert features["GAME-09"]["host"]["records"] == ["mail-host"]
    assert features["GAME-09"]["device"]["records"] == ["mail-device"]
    assert records["mumu-navigation"]["result"] == "verified"
    assert records["mumu-early"]["result"] == "withdrawn"
    assert records["migration-build"]["kind"] == "build"


@pytest.fixture
def progress():
    evidence = [{
        "id": "test-device", "kind": "device", "result": "verified", "title": "Example device",
        "date": "2026-12-11", "summary": "Original navigation tapped on the installed build.",
        "details": [], "links": [{"label": "Acceptance", "url": "https://example.org/acceptance"}],
    }]
    features = [{
        "id": "RUN-02", "area": "client", "title": "Navigation", "implementation": "available",
        "summary": "Return to home", "keywords": ["castle"], "boundary": "Original navigation only.",
        "host": {"outcome": "pending", "summary": "Host replay pending.", "records": []},
        "device": {"outcome": "verified", "summary": "MuMu on Android 15.", "records": ["test-device"]},
    }]
    return {
        "schema_version": 1, "as_of": "2026-12-12",
        "milestone": {"summary": "Original home works", "boundary": "Home only", "resource_version": "X.1",
                      "package_name": "test.package"},
        "evidence": evidence, "features": features,
    }


@pytest.mark.parametrize("key", ["features", "evidence"])
def test_duplicate_ids_are_rejected(progress, key):
    from tools.build_site import validate_progress

    progress[key].append(progress[key][0])
    with pytest.raises(ValueError, match="duplicate"):
        validate_progress(progress)


@pytest.mark.parametrize("bad_url", [
    None, "", "javascript:alert(1)", "//example.org", "https://user:pass@example.org",
    "https://example.org\\@evil.org", "https://example.org\n/path", "https://example.org:foo",
    "https://example.org%20/path", "https://example.org</path", "https://1.2.3.999/path",
    "https://xn--a.example/path", "https://[fe80::1%25eth0]/path",
])
def test_unsafe_evidence_urls_are_rejected(progress, bad_url):
    from tools.build_site import validate_progress

    progress["evidence"][0]["links"][0]["url"] = bad_url
    with pytest.raises(ValueError, match="HTTPS URL"):
        validate_progress(progress)


@pytest.mark.parametrize("url", [
    "https://docs.example.org:8443/路径%20example?q=x%20y#示例",
    "https://192.0.2.1/path", "https://[2001:db8::1]/path",
])
def test_ordinary_https_evidence_urls_validate(progress, url):
    from tools.build_site import validate_progress

    progress["evidence"][0]["links"][0]["url"] = url
    validate_progress(progress)


def test_unparseable_evidence_link_keeps_the_card_readable(progress):
    node = shutil.which("node")
    if node is None:
        pytest.skip("this environment cannot run Node.js")
    evidence = progress["evidence"][0]
    evidence["links"].insert(0, {"label": "Malformed URL", "url": "https://example.org%20/path"})
    evidence["links"].insert(1, {"label": "Unsupported URL", "url": "javascript:alert(1)"})
    script = """
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const document = {
  getElementById: () => ({}),
  createElement: tag => ({tag, children: [], append(...nodes) { this.children.push(...nodes); }}),
};
const context = vm.createContext({
  document, URL, location: {hostname: "localhost"},
  fetch: () => new Promise(() => {}),
  record: JSON.parse(process.argv[1]),
});
vm.runInContext(fs.readFileSync("site/app.js", "utf8"), context);
const card = vm.runInContext("evidenceCard(record)", context);
assert.ok(card.children.some(node => node.textContent === context.record.title));
const links = card.children.find(node => node.className === "evidence-links").children;
assert.deepEqual(Array.from(links, node => [node.tag, node.textContent, node.href]), [
  ["span", "Malformed URL", undefined],
  ["span", "Unsupported URL", undefined],
  ["a", "Acceptance", "https://example.org/acceptance"],
]);
"""
    run = subprocess.run([node, "-e", script, json.dumps(evidence)], cwd=ROOT, capture_output=True, text=True)
    assert run.returncode == 0, run.stderr


@pytest.mark.parametrize("defect", ["missing", "unknown", "wrong_scope", "withdrawn", "missing_link"])
def test_verified_claim_needs_live_evidence_for_its_scope(progress, defect):
    from tools.build_site import validate_progress

    if defect == "missing":
        progress["features"][0]["device"]["records"] = []
    elif defect == "unknown":
        progress["features"][0]["device"]["records"] = ["unpublished"]
    elif defect == "wrong_scope":
        progress["evidence"][0]["kind"] = "host"
    elif defect == "withdrawn":
        progress["evidence"][0]["result"] = "withdrawn"
    elif defect == "missing_link":
        progress["evidence"][0]["links"] = []
    with pytest.raises(ValueError, match="evidence"):
        validate_progress(progress)


@pytest.mark.parametrize(("path", "value"), [
    (("schema_version",), True), (("as_of",), "2026-13-01"), (("features",), {}),
    (("features", 0, "area"), []), (("features", 0, "implementation"), "complete"),
    (("features", 0, "keywords"), "home"), (("features", 0, "boundary"), " "),
    (("features", 0, "host", "outcome"), {}), (("features", 0, "device", "records"), [True]),
])
def test_invalid_progress_fields_report_validation_failure(progress, path, value):
    from tools.build_site import validate_progress

    item = progress
    for component in path[:-1]:
        item = item[component]
    item[path[-1]] = value
    with pytest.raises(ValueError):
        validate_progress(progress)


@pytest.fixture
def source(tmp_path, progress):
    root = tmp_path / "checkout"
    (root / "site").mkdir(parents=True)
    for name in COPIED_FILES - {"progress.json"}:
        (root / "site" / name).write_text("example", encoding="utf-8")
    (root / "site" / "progress.json").write_text(json.dumps(progress), encoding="utf-8")
    (root / "site" / "extra.log").write_text("private", encoding="utf-8")
    (root / "LICENSE").write_text("MIT", encoding="utf-8")
    (root / "docs").mkdir()
    shutil.copyfile(TASK_SOURCE, root / "docs" / TASK_SOURCE.name)
    for name in ("system-acceptance.md", "system-evidence.md"):
        (root / "docs" / name).write_text("Example public guide", encoding="utf-8")
    (root / "docs" / "extra.log").write_text("private", encoding="utf-8")
    return root


def test_builder_validates_before_creating_output(source, tmp_path):
    from tools.build_site import build_site

    (source / "site/progress.json").write_text("{}", encoding="utf-8")
    output = tmp_path / "site-output"
    with pytest.raises(ValueError):
        build_site(output, root=source)
    assert not output.exists()


@pytest.mark.parametrize("relative", [
    ".", "site", "site/generated", "docs", "docs/generated", "docs/development-tasks.md",
    "LICENSE", "resources/game", ".git/demo", "base", "base/official-build23", "base/official-build23/generated",
])
def test_builder_refuses_to_write_over_inputs(source, relative):
    from tools.build_site import build_site

    with pytest.raises(ValueError, match="overlap"):
        build_site(source / relative, root=source)
    assert not (source / "site/deployment.json").exists()


@pytest.mark.skipif(os.name != "nt", reason="uses Windows case-insensitive paths")
def test_builder_refuses_alias_of_source_directory(source):
    from tools.build_site import build_site

    with pytest.raises(ValueError, match="overlap"):
        build_site(source / "SITE" / "generated", root=source)
    assert not (source / "site/generated").exists()


def test_builder_refuses_redirect_into_source_tree(source, tmp_path):
    from tools.build_site import build_site

    redirect = tmp_path / "redirect"
    try:
        redirect.symlink_to(source / "site", target_is_directory=True)
    except OSError:
        pytest.skip("this environment cannot create directory symlinks")
    with pytest.raises(ValueError, match="redirected path"):
        build_site(redirect / "generated", root=source)
    assert not (source / "site/generated").exists()


def test_builder_refuses_preexisting_output_and_keeps_its_files(source, tmp_path):
    from tools.build_site import build_site

    output = tmp_path / "already-present"
    output.mkdir()
    previous = output / "some-private-file"
    previous.write_bytes(b"keep this")
    with pytest.raises(ValueError, match="already exists"):
        build_site(output, root=source)
    assert list(output.iterdir()) == [previous]
    assert previous.read_bytes() == b"keep this"


def test_builder_emits_only_explicit_deployment_metadata(source, tmp_path):
    from tools.build_site import build_site

    sha = "0123456789abcdef" * 2 + "01234567"
    output = tmp_path / "artifact"
    build_site(output, root=source, source_sha=sha, run_id="1234")
    assert {p.name for p in output.iterdir()} == PUBLIC_FILES | {"deployment.json"}
    assert json.loads((output / "deployment.json").read_bytes()) == {
        "source_sha": sha, "run_url": "https://github.com/luckyking232/starfall-standalone/actions/runs/1234",
    }
    page = (output / "tasks.html").read_text(encoding="utf-8")
    for name in ("development-tasks", "system-acceptance", "system-evidence"):
        assert f'href="https://github.com/luckyking232/starfall-standalone/blob/{sha}/docs/{name}.md"' in page


@pytest.mark.parametrize(("sha", "run_id"), [("bad", "1234"), ("a" * 40, "not numeric"), ("a" * 40, None)])
def test_builder_does_not_publish_untrusted_deployment_metadata(source, tmp_path, sha, run_id):
    from tools.build_site import build_site

    output = tmp_path / "artifact"
    with pytest.raises(ValueError, match="deployment metadata"):
        build_site(output, root=source, source_sha=sha, run_id=run_id)
    assert not output.exists()


@pytest.mark.parametrize(("pattern", "replacement", "reason"), [
    (None, "", "missing site input"),
    (r"^### T01 ", "### T00 ", "duplicate task"),
    (r"^### T00 .+?(?=^### T01 )", "", "missing tasks"),
    (r"^## 6，[^\n]+", "## 7，最后阶段", "task phases"),
    (r"^依赖：[^\n]+\n", "", "dependency"),
    (r"^### T00 ([^\n]+)\n\n(依赖：[^\n]+)\n.+?(?=^### T01 )", r"### T00 \1\n\n\2\n\n", "subitems"),
    (r"^依赖：当前", "依赖：T99、当前", "unknown task reference"),
])
def test_invalid_task_document_does_not_create_output(source, tmp_path, pattern, replacement, reason):
    from tools.build_site import build_site

    document = source / "docs" / TASK_SOURCE.name
    if pattern is None:
        document.unlink()
    else:
        markdown = document.read_text(encoding="utf-8")
        document.write_text(re.sub(pattern, replacement, markdown, count=1, flags=re.M | re.S), encoding="utf-8")
    output = tmp_path / "new-parent" / "artifact"
    with pytest.raises(ValueError, match=reason):
        build_site(output, root=source)
    assert not output.parent.exists()


@pytest.mark.parametrize("name", ["system-acceptance.md", "system-evidence.md"])
def test_missing_task_guide_does_not_create_output(source, tmp_path, name):
    from tools.build_site import build_site

    (source / "docs" / name).unlink()
    output = tmp_path / "new-parent" / "artifact"
    with pytest.raises(ValueError, match=rf"missing site input: .*{re.escape(name)}"):
        build_site(output, root=source)
    assert not output.parent.exists()


def test_task_markdown_text_is_escaped(source, tmp_path):
    from tools.build_site import build_site

    document = source / "docs" / TASK_SOURCE.name
    payload = '<img src=x onerror="alert(1)"> & 示例'
    markdown = document.read_text(encoding="utf-8")
    document.write_text(
        markdown.replace("### T00 ", f"### T00 {payload} ")
        .replace("依赖：当前", f"依赖：{payload} 当前")
        .replace("- [ ] 将功能", f"- [ ] {payload} 将功能"),
        encoding="utf-8",
    )
    output = build_site(tmp_path / "artifact", root=source)
    page = (output / "tasks.html").read_text(encoding="utf-8")
    assert payload not in page
    assert page.count(escape(payload)) == 3
