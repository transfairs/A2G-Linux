"""a2v101build.py: the prebuilt src/a2v101.json, src/a2slide.json and src/a2rotate.json against fresh builds of their
.S files."""

import json
import runpy
import shutil
import struct
import sys

import pytest

import a2patch as p
import a2v101build as b

needs_binutils = pytest.mark.skipif(
    not all(shutil.which(t) for t in ("as", "ld", "objcopy", "nm")), reason="GNU binutils missing"
)


def prebuilt():
    with open(b.OUTPUT) as f:
        return json.load(f)


def test_relocate_moves_only_the_listed_places():
    data = prebuilt()
    code, symbols = b.relocate(data, data["base"])
    assert code == bytes.fromhex("".join(data["code"]))
    assert symbols["fix_412dd0"] == data["base"] + data["symbols"]["fix_412dd0"]
    moved, _ = b.relocate(data, data["base"] + 0x1000)
    changed = {i for i in range(len(code)) if code[i] != moved[i]}
    assert changed <= {at + k for at in data["absolute"] + data["relative"] for k in range(4)}


def test_every_hook_has_its_symbol():
    names = prebuilt()["symbols"]
    assert all(symbol in names for _, _, symbol, _ in p.V101_HOOKS if symbol)


@needs_binutils
@pytest.mark.parametrize("source, output", b.TARGETS)
def test_prebuilt_is_up_to_date(source, output):
    assert b.dumps(b.build(source)) == open(output).read()


def test_slide_code_calls_the_game_through_its_table():
    """The code of --slide has no address of the game in it: it moves as a whole and reaches the game
    through the table at its end, which a2patch.py fills."""
    with open(b.SLIDE_OUTPUT) as f:
        data = json.load(f)
    code = bytes.fromhex("".join(data["code"]))
    assert not data["relative"] and len(code) <= p.SLIDE_UNUSED_SIZE
    assert data["symbols"]["end"] == len(code) == data["symbols"]["table"] + 4 * 14
    table = data["base"] + data["symbols"]["table"]
    assert all(table <= struct.unpack_from("<I", code, at)[0] < data["base"] + len(code) for at in data["absolute"])


def test_rotate_code_calls_the_game_through_its_table():
    """The code of --headings, likewise: only the table's five entries are addresses of the game."""
    with open(b.ROTATE_OUTPUT) as f:
        data = json.load(f)
    code = bytes.fromhex("".join(data["code"]))
    assert not data["relative"] and len(code) <= p.HEADINGS_SIZE
    assert data["symbols"]["end"] == len(code) == data["symbols"]["table"] + 4 * len(p.HEADINGS_TABLE)
    assert [data["symbols"][name] for name in p.HEADINGS_TABLE] == list(range(data["symbols"]["table"], len(code), 4))
    table = data["base"] + data["symbols"]["table"]
    assert all(table <= struct.unpack_from("<I", code, at)[0] < data["base"] + len(code) for at in data["absolute"])


@needs_binutils
@pytest.mark.parametrize("address", [0x401000 + 0x8CA000, 0x7FFF0000])
def test_relocate_matches_as_and_ld(address):
    assert b.relocate(prebuilt(), address) == b.assemble(b.SOURCE, address)


# --- build and main on a small synthetic source ------------------------------------------------

TINY = """\
.text
.globl _start
_start:
    movl $data, %eax
    call 0x401000
other:
    ret
data:
    .long _start
"""


@pytest.fixture
def tiny(tmp_path):
    source = tmp_path / "tiny.S"
    source.write_text(TINY)
    return str(source)


@needs_binutils
def test_build_finds_absolute_and_relative_places(tiny):
    data = b.build(tiny)
    code = bytes.fromhex("".join(data["code"]))
    assert data["base"] == b.BASE and len(code) == 15
    assert data["absolute"] == [1, 11]  # movl $data / .long _start
    assert data["relative"] == [6]  # call into the game
    assert data["symbols"].items() >= {"_start": 0, "other": 10, "data": 11}.items()  # plus ld's own (_end, ...)
    assert b.relocate(data, 0x500000) == b.assemble(tiny, 0x500000)


def test_assemble_needs_binutils(monkeypatch):
    monkeypatch.setattr(b.shutil, "which", lambda tool: None if tool == "nm" else "/usr/bin/" + tool)
    with pytest.raises(SystemExit, match="nm .GNU binutils. is missing"):
        b.assemble("unused.S", b.BASE)


def test_build_code_that_changes_its_size(monkeypatch):
    monkeypatch.setattr(b, "assemble", lambda source, address: (bytes(4 if address == b.BASE else 8), {}))
    with pytest.raises(SystemExit, match="changes its size or layout"):
        b.build("unused.S")


def test_build_code_that_moves_its_symbols(monkeypatch):
    monkeypatch.setattr(b, "assemble", lambda source, address: (bytes(4), {"f": address + (address - b.BASE)}))
    with pytest.raises(SystemExit, match="changes its size or layout"):
        b.build("unused.S")


def test_build_code_that_relocates_differently(monkeypatch):
    def assemble(source, address):
        # moves with the address at BASE and BASE + DELTA only, so the third address shows it
        value = address if address in (b.BASE, b.BASE + b.DELTA) else 0
        return struct.pack("<I", value), {"_start": address}

    monkeypatch.setattr(b, "assemble", assemble)
    with pytest.raises(SystemExit, match="relocating the code does not give"):
        b.build("unused.S")


@pytest.fixture
def output(tmp_path, monkeypatch, tiny):
    path = tmp_path / "a2v101.json"
    monkeypatch.setattr(b, "TARGETS", [(tiny, str(path))])
    return path


def run_main(monkeypatch, *args):
    monkeypatch.setattr(sys, "argv", ["a2v101build.py", *args])
    b.main()


@needs_binutils
def test_main_writes_and_checks(output, tiny, monkeypatch, capsys):
    run_main(monkeypatch)
    assert output.read_text() == b.dumps(b.build(tiny))
    assert json.loads(output.read_text())["relative"] == [6]
    assert "written" in capsys.readouterr().out
    run_main(monkeypatch, "--check")
    assert "is up to date" in capsys.readouterr().out
    output.write_text("{}\n")
    with pytest.raises(SystemExit, match="is out of date"):
        run_main(monkeypatch, "--check")
    assert output.read_text() == "{}\n"


def test_main_usage(output, monkeypatch):
    with pytest.raises(SystemExit) as e:
        run_main(monkeypatch, "--bogus")
    assert e.value.code == b.__doc__ and not output.exists()


def test_runs_as_a_script(monkeypatch):
    monkeypatch.setattr(sys, "argv", ["a2v101build.py", "--bogus"])
    with pytest.raises(SystemExit) as e:
        runpy.run_path(b.__file__, run_name="__main__")
    assert e.value.code == b.__doc__
