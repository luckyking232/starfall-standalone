"""Offline mail delivery uses the production store, send and claim handlers."""

import json
from pathlib import Path
import subprocess
import sys

import pytest

from tools.make_progress_slot import build
from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.send_slot_mail import send
from tools.toolchain import lua_command


pytestmark = pytest.mark.skipif(
    not (REFERENCE_ROOT / "BaseItem.lua").is_file(),
    reason="Run python -m tools.prepare_resources to prepare D415",
)
NOW = 1797338100
NOTE = {"title": "通知", "content": "无需领取"}
GIFT = {"title": "补给", "content": "第一行\n第二行", "attachment": "1:21000001:3|1:21100004:5"}


def write(path: Path, data):
    path.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    return path


@pytest.fixture
def source(tmp_path):
    p = json.loads((ROOT / "config/local-seed.json").read_bytes())
    p["clock"] = dict(seen=NOW, day=20802, week=2972, month=24323, timezone=28800)
    p["mail"] = dict(schema=1, mailSeq=3, nextUid=10, usedCodes=["STARFALL"], mails=[
        dict(mailUid=8, globalSeq=3, sendStamp=NOW-100, expireStamp=0, read=True, fetched=True,
             canDelete=True, attachment="1:21000001:1", title="已领取"),
    ])
    p["_store"] = dict(schema=1, lastUid=9007199254740993, lastAction=1, slotName="全进度测试",
                       receipts={"local:1": dict(key="local:1", revision=2, params={}, result={"ok": True})})
    return write(tmp_path / "input.json", dict(schema=1, revision=5, session=17, profile=p))


def test_mail_preserves_save_and_replays_after_restart(tmp_path, source):
    before = source.read_bytes()
    letters = write(tmp_path / "letters.json", [NOTE, GIFT, dict(GIFT, attachment="1:21000001:7")])
    target = tmp_path / "新档/profile.json"
    run = subprocess.run([
        sys.executable, "-m", "tools.send_slot_mail", "--input", str(source),
        "--letters", str(letters), "--output", str(target), "--key", "supply-1", "--now", str(NOW-20),
    ], cwd=ROOT, capture_output=True, timeout=90)
    assert run.returncode == 0, run.stderr
    result = json.loads(run.stdout)
    assert not result["replayed"] and result["revision"] == 6 and result["session"] == 17
    assert result["mailUids"] == [10, 11, 12] and result["sendStamp"] == NOW
    assert result["attachmentMails"] == 2 and result["stacks"] == 2
    assert source.read_bytes() == before
    new = json.loads(target.read_bytes())["profile"]
    old = json.loads(before)["profile"]
    added = new["_store"]["receipts"].pop(result["operationKey"])
    assert added["revision"] == 6 and added["result"]["mailUids"] == [10, 11, 12]
    mail, prior = new.pop("mail"), old.pop("mail")
    assert new == old  # Includes all balances, identity, asset UID floor and previous receipts.
    assert mail["mails"][:1] == prior["mails"] and mail["usedCodes"] == prior["usedCodes"]
    assert mail["mailSeq"] == 6 and mail["nextUid"] == 13
    assert [m["globalSeq"] for m in mail["mails"][1:]] == [4, 5, 6]
    assert all(not m["read"] and not m["fetched"] for m in mail["mails"][1:])
    assert mail["mails"][2]["content"] == GIFT["content"] and mail["mails"][1]["attachment"] == ""
    repeated = tmp_path / "second.json"
    retry = send(target, letters, repeated, key=result["key"], now=NOW+500)
    assert retry == dict(result, replayed=True) and repeated.read_bytes() == target.read_bytes()
    write(letters, [NOTE])
    other = tmp_path / "conflict.json"
    with pytest.raises(ValueError, match="OPERATION_CONFLICT"):
        send(repeated, letters, other, key=result["key"])
    assert not other.exists()
    with pytest.raises(FileExistsError):
        send(source, letters, source)
    assert source.read_bytes() == before


def test_default_key_survives_json_reformat_and_deletion(tmp_path, source):
    letters = write(tmp_path / "letters.json", [NOTE])
    first = tmp_path / "first.json"
    sent = send(source, letters, first)
    # Simulate a later slot revision in which the player deleted the letter.
    data = json.loads(first.read_bytes())
    data["revision"] += 1
    data["profile"]["mail"]["mails"].pop()
    data["profile"]["mail"]["mailSeq"] += 1
    later = write(tmp_path / "later.json", data)
    letters.write_text(json.dumps([dict(attachment="", **NOTE)], indent=4), encoding="utf-8-sig")
    repeated = tmp_path / "repeated.json"
    result = send(later, letters, repeated)
    assert result["key"] == sent["key"] and result["replayed"] and result["revision"] == 7
    assert repeated.read_bytes() == later.read_bytes()


@pytest.mark.parametrize("bad", [
    [], {}, [dict(NOTE, title="  ")], [dict(NOTE, content=None)], [dict(NOTE, read=True)],
    [GIFT, dict(NOTE, attachment="9:10000101:1")], [GIFT, dict(NOTE, attachment="1:1:1")],
    [GIFT, dict(NOTE, attachment="2:10000199:1")], [GIFT, dict(NOTE, attachment="4:12002024:1")],
    [GIFT, dict(NOTE, attachment="1:21000001:10|")], [GIFT, dict(NOTE, attachment="1:21000001:0")],
    [GIFT, dict(NOTE, attachment="1:21000004:1650")], [GIFT, dict(NOTE, attachment="1:21000001:2147483647")],
])
def test_invalid_mail_batch_leaves_no_output(tmp_path, source, bad):
    before = source.read_bytes()
    output = tmp_path / "invalid.json"
    with pytest.raises(ValueError):
        send(source, write(tmp_path / "letters.json", bad), output)
    assert not output.exists() and source.read_bytes() == before


def test_mail_refuses_newer_source_and_exhausted_counters(tmp_path, source):
    letters = write(tmp_path / "letters.json", [NOTE, GIFT])
    original = source.read_bytes()
    output = tmp_path / "unchanged.json"
    for issue in ("newer", "mail", "asset"):
        data = json.loads(original)
        if issue == "newer":
            data["schema"] = 2
        elif issue == "mail":
            # One UID remains, insufficient for both letters.
            data["profile"]["mail"]["nextUid"] = 2**63 - 2
        else:
            data["profile"]["_store"]["lastUid"] = 2**63 - 1
        template = write(tmp_path / f"{issue}.json", data)
        with pytest.raises(ValueError):
            send(template, letters, output)
        assert not output.exists() and json.loads(template.read_bytes()) == data


def test_every_d415_item_can_be_mailed_and_claimed_on_draft(tmp_path, source):
    # Distinguish BaseItem delivery from whether a later gameplay system can
    # use the resource. Send one of each into an isolated offline slot.
    lookup = """
    package.path=".local/reference/?.lua;"..package.path
    for id,row in pairs(require("TableData").GetTable("BaseItem")) do print(id,row.type) end
    """
    run = subprocess.run([lua_command(), "-e", lookup], cwd=ROOT, check=True, capture_output=True, timeout=60)
    catalog = sorted(tuple(map(int, line.split())) for line in run.stdout.splitlines())
    assert len(catalog) == 727
    rows = [dict(NOTE, attachment="|".join(f"1:{item}:1" for item, _ in catalog[i:i+5]))
            for i in range(0, len(catalog), 5)]
    output = tmp_path / "resources.json"
    result = send(source, write(tmp_path / "letters.json", rows), output)
    assert result["stacks"] == len(catalog) and result["attachmentMails"] == len(rows)
    profile = json.loads(output.read_bytes())["profile"]
    assert profile["items"] == json.loads(source.read_bytes())["profile"]["items"]
    assert len(profile["mail"]["mails"]) == 1+len(rows)


def test_mail_member_badge_and_outfit_preview_leaves_assets_unclaimed(tmp_path, source):
    rows = [GIFT, dict(NOTE, attachment="2:10000131:1"), dict(NOTE, attachment="3:21080011:2"),
            dict(NOTE, attachment="4:12001313:1")]
    output = tmp_path / "special.json"
    letters = write(tmp_path / "letters.json", rows)
    result = send(source, letters, output)
    assert result["attachmentMails"] == 4 and result["stacks"] == 6
    before = json.loads(source.read_bytes())["profile"]
    after = json.loads(output.read_bytes())["profile"]
    assert all(after[k] == before[k] for k in ("cards", "badges", "items"))
    assert "unboundFashions" not in after
    assert all(not row["fetched"] and not row["read"] for row in after["mail"]["mails"][1:])
    for fashion in ("12001313", "12001011"):  # pending, already owned
        write(letters, [GIFT, dict(NOTE, attachment=f"4:{fashion}:1")])
        target = tmp_path / f"conflict-{fashion}.json"
        with pytest.raises(ValueError, match="FASHION"):
            send(output, letters, target)
        assert not target.exists()


def test_full_progress_duplicate_member_and_owned_outfit(tmp_path):
    data = build(ROOT / "config/local-seed.json", "all")["envelope"]
    slot = write(tmp_path / "full.json", data)
    letters = tmp_path / "letters.json"
    target = tmp_path / "out.json"
    for attachment, reason in [
        ("4:12001313:1", "FASHION_OWNED"), ("3:21080011:1500", "BADGE_FULL"),
    ]:
        write(letters, [GIFT, dict(NOTE, attachment=attachment)])
        with pytest.raises(ValueError, match=reason):
            send(slot, letters, target)
        assert not target.exists()
    # This slot already owns 10000131. Its duplicate yields two stacks
    # (a fragment and star currency), not a second copy of the character.
    write(letters, [dict(NOTE, attachment="2:10000131:1")])
    result = send(slot, letters, target)
    assert result["stacks"] == 2 and result["attachmentMails"] == 1
    profile = json.loads(target.read_bytes())["profile"]
    assert profile["cards"] == data["profile"]["cards"] and profile["items"] == data["profile"]["items"]
