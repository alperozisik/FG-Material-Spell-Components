"""Compile the packaged Lua and exercise the catalogue and host transaction paths."""
import hashlib
import pathlib
import sys
import xml.etree.ElementTree as ET
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT / "local-tools"), str(ROOT / "build")]
from lupa.lua51 import LuaRuntime

from build import MODULE, PACKAGE, PRODUCT, STANDARD_GEAR, compile_data
from fixture import NAME, OUT, main as make_fixture

runtime = LuaRuntime(unpack_returned_tuples=True)
runtime.execute((ROOT / "tests" / "mock_fg.lua").read_text(encoding="utf-8"))
loader = runtime.eval("function(code) local env = setmetatable({}, {__index=_G}); "
                      "setfenv(assert(loadstring(code)),env)(); return env; end")
globals_ = runtime.globals()


def load_scripts():
    script_names = {"data": "SpellComponentsData", "rules": "SpellComponentsRules",
                    "inventory": "SpellComponentsInventory", "selection": "SpellComponentsSelection",
                    "consumption": "SpellComponentsConsumption", "service": "SpellComponents",
                    "cast": "SpellComponentsCast", "catalog": "SpellComponentsCatalog",
                    "inventory_report": "SpellComponentsInventoryReport", "table_view": "SpellComponentsTable"}
    ext = ROOT / "release" / f"{PACKAGE}.ext"
    with zipfile.ZipFile(ext) as archive:
        assert archive.testzip() is None
        for filename in archive.namelist():
            if not filename.endswith((".lua", ".xml")):
                continue
            content = archive.read(filename).decode("utf-8")
            if filename.endswith(".lua"):
                runtime.compile(content, name=filename)
                stem = pathlib.Path(filename).stem
                if stem in script_names:
                    globals_[script_names[stem]] = loader(content)
            if filename.endswith(".xml"):
                for node in ET.fromstring(content).findall(".//script"):
                    if node.text and node.text.strip():
                        runtime.compile(node.text, name=filename)
    print("Release extension XML and Lua 5.1 syntax passed")



def test_search_control():
    with zipfile.ZipFile(ROOT / "release" / f"{PACKAGE}.ext") as archive:
        table = ET.fromstring(archive.read("windows/table.xml"))
        script = table.find("./template[@name='sc_table_search']/stringcontrol/script").text
        for filename in ("catalog", "inventory_report", "spell_shop"):
            view = ET.fromstring(archive.read(f"windows/{filename}.xml"))
            anchor = view.find(".//sc_table_search/anchored")
            assert anchor.get("height") == "20" and anchor.find("bottom") is not None

    runtime.execute(r"""
      function testSearchControl(controlScript)
        local text, frame, changes = "", "search", 0;
        local env = setmetatable({
          window = {filter = function() changes = changes + 1; end},
          getValue = function() return text; end, setValue = function(value) text = value; end,
          setFrame = function(value) frame = value; end,
          setCursorPosition = function() end, setSelectionPosition = function() end,
        }, {__index = _G});
        setfenv(assert(loadstring(controlScript)), env)();
        env.setValue("rAiSe");
        env.onLoseFocus();
        assert(env.getAppliedQuery() == "" and frame == "search" and changes == 0);
        env.onEnter();
        assert(env.getAppliedQuery() == "rAiSe" and frame == "search_active" and changes == 1);
        env.setValue("diamond");
        assert(env.getAppliedQuery() == "rAiSe" and changes == 1);
        env.onEnter();
        assert(env.getAppliedQuery() == "diamond" and changes == 2);
        env.onClickRelease(2);
        assert(env.getAppliedQuery() == "" and text == "" and frame == "search" and changes == 3);
      end
    """)
    globals_.testSearchControl(script)
    print("Items-style search applies only on Enter and resets its active frame when cleared.")


def test_quantity_editor():
    with zipfile.ZipFile(ROOT / "release" / f"{PACKAGE}.ext") as archive:
        source = archive.read("scripts/confirm_row.lua").decode("utf-8")
        ui = ET.fromstring(archive.read("windows/components.xml"))
        editor = ui.find(".//stringcontrol[@name='edit_quantity']/script").text

    runtime.execute(r"""
      function testQuantityEditor(rowScript, editorScript)
        local edited = {};
        local function control()
          return {
            setValue = function(value) edited.input = value; end,
            getValue = function() return edited.input; end,
            setVisible = function(value) edited.visible = value; end,
            setFocus = function() end,
            setCursorPosition = function() end,
            setSelectionPosition = function() end,
            setTooltipText = function() end,
          };
        end
        local row = setmetatable({
          chosen = { setValue = function() end, setVisible = function() end, setTooltipText = function() end },
          edit_quantity = control(),
          less = { setEnabled = function() end },
          more = { setEnabled = function() end },
          windowlist = { window = { setQuantity = function(_, amount) edited.accepted = amount; end } },
        }, { __index = _G });
        setfenv(assert(loadstring(rowScript)), row)();
        local field = setmetatable({ window = row }, { __index = _G });
        setfenv(assert(loadstring(editorScript)), field)();
        row.updateQuantity(7, 300, false);
        row.beginEdit();
        assert(edited.visible and edited.input == "7");
        row.edit_quantity.setValue("300");
        assert(field.onEnter() and not edited.visible and edited.accepted == 300);
        row.updateQuantity(300, 300, false);
        row.beginEdit();
        row.edit_quantity.setValue("12");
        assert(field.onChar(27) and not edited.visible and edited.accepted == 300);
        row.beginEdit();
        assert(edited.input == "300");
        field.onLoseFocus();
        assert(not edited.visible and edited.accepted == 300);
      end
    """)
    globals_.testQuantityEditor(source, editor)
    print("Manual quantity editing accepts 300 on Enter and preserves the previous value on Escape.")

def test_catalogue():
    spells, catalog, report = compile_data()
    assert len(report) >= 180 and len(catalog) >= 115 and len(spells) > 500
    assert all(item["kind"] not in STANDARD_GEAR for item in catalog.values())
    for value in catalog.values():
        assert value["weight"] > 0 and value["price"] > 0
    with zipfile.ZipFile(ROOT / "release" / f"{PACKAGE}.mod") as archive:
        assert archive.testzip() is None
        definition = ET.fromstring(archive.read("definition.xml"))
        assert definition.findtext("name") == MODULE
        assert definition.findtext("displayname") == PRODUCT
        with zipfile.ZipFile(ROOT / "release" / f"{PACKAGE}.ext") as ext:
            assert ET.fromstring(ext.read("extension.xml")).findtext("properties/name") == PRODUCT
            assert ext.read("thumbnail.png") == archive.read("thumbnail.png")
        root = ET.fromstring(archive.read("client.xml"))
        stock = root.findall("./item/category/*")
        assert len(stock) == sum(not row["native"] for row in catalog.values())
        paths_by_kind = {}
        for item in stock + root.findall("./reference/componentitems/*"):
            paragraphs = item.findall("description/p")
            assert item.find("description").get("type") == "formattedtext", item.tag
            assert len(paragraphs) == 2 and all(p.text and p.text.strip() for p in paragraphs), item.tag
            picture = item.find("picture")
            assert picture is not None and picture.get("type") == "token", item.tag
            path, module = picture.text.rsplit("@", 1)
            assert module == MODULE and path.startswith("images/material-components/"), item.tag
            kind = item.findtext("sc_kind")
            assert paths_by_kind.setdefault(kind, path) == path, item.tag
        pictures = set(paths_by_kind.values())
        assert set(archive.namelist()) == {"definition.xml", "client.xml", "thumbnail.png"} | pictures
        assert all(archive.read(path).startswith(b"\xff\xd8") for path in pictures)
        assert paths_by_kind["diamond"] != paths_by_kind["diamond-dust"]
        assert root.find("./item/category/sc_diamond_500000") is None
        assert root.findtext("./item/category/sc_diamond_30000/type") == "Treasure"
        acorn = root.find("./item/category/sc_gildedacorn_20000")
        assert acorn.findtext("type") == "Material Component"
        assert acorn.findtext("sc_assembled") == "1"
        assert root.findtext("./item/category/sc_elementalvial_40000/sc_assembled") == "1"
        assert all(word in acorn.findtext("description/p") for word in ("gold", "feather", "fur", "fish"))
        diamonds = sorted((item for item in stock if item.findtext("sc_kind") == "diamond"),
                          key=lambda item: int(item.findtext("sc_value")))
        sizes = [item.findall("description/p")[1].text for item in diamonds]
        weights = [float(item.findtext("weight")) for item in diamonds]
        assert len(set(sizes)) == len(diamonds)
        assert all(small < large for small, large in zip(weights, weights[1:]))
        assert "dried pea" in root.find("./item/category/sc_diamond_10000").findall("description/p")[1].text
        assert "walnut" in root.find("./item/category/sc_diamond_1000000").findall("description/p")[1].text
        assert root.find("./item/category").attrib["name"] == PRODUCT
        assert root.findtext("./library/spellcomponents/name") == PRODUCT
        assert root.findtext("./reference/refmanualindex/chapters/catalogue/name") == PRODUCT
        assert not root.findall(".//spell")
        assert {x.tag for x in root} == {"item", "library", "reference"}
        assert len(root.findall("./reference/refmanualindex/chapters/*/subchapters/*/refpages/*")) == 2
        for link in root.findall("./reference/refmanualdata//link"):
            path, module = link.attrib["recordname"].split("@")
            assert module == MODULE and root.find("./item/category/" + path.split(".")[-1]) is not None
    print("Catalogue archive, category, prices, weights and item pictures passed")


def seed_data():
    make_fixture()
    root = ET.parse(OUT / NAME / "db.xml").getroot()
    def descend(node, path):
        globals_.DB.createNode(path)
        for child in node:
            key = path + "." + child.tag
            typ = child.attrib.get("type")
            if typ:
                val = int(child.text) if typ == "number" else child.text or ""
                globals_.DB.setValue(path, child.tag, typ, val)
            else:
                descend(child, key)
    for child in root:
        descend(child, child.tag)
    globals_.SpellComponents.onInit()
    globals_.SpellComponents.onTabletopInit()


def test_rules():
    runtime.execute(r"""
      local rules = SpellComponentsRules;
      local record = rules.resolve("Revivify", "V, S, M (diamonds worth 300 gp, which the spell consumes)", "", 3, "");
      assert(record.version == "2014");
      record = rules.resolve("Revivify", "V, S, M (a diamond worth 300+ GP, which the spell consumes)", "", 3, "");
      assert(record.version == "2024");
      assert(not rules.resolve("Revivify", "V, S, M (300 gp ruby)", "", 3, ""));
      assert(rules.resolve("Fire Bolt", "V, S", "2024", 0, "WOTC50PHB").hasM == false);
      assert(rules.hasSomatic(" s, M (a shield)"));
      assert(not rules.hasSomatic("V, M (a letter S on a token)"));
      assert(rules.resolve("Raise Dead", "", "2024", 5, "WOTC50PHB").hasS == true);
      assert(rules.resolve("Feather Fall", "", "2014", 1, "").hasS == false);
      assert(rules.resolve("Feather Fall", "", "2024", 1, "WOTC50PHB").hasS == false);
      assert(rules.currencyValue("1,000 GP") == 100000);
      local terms = rules.resolve("Clone", "", "2024", 8, "WOTC50PHB").terms;
      local rows = {
        {id="diamond", kind="diamond", count=1, value=100000, access=0},
        {id="vessel", kind="clone-vessel", count=1, value=200000, access=0},
      };
      local result = rules.plan(terms, rows, {units=1});
      assert(#result.missing == 0 and #result.items == 2);
      assert(result.items[1].consume and not result.items[2].consume);
    """)
    print("Spell identity, recipe selection and split consumption passed")


def test_host():
    env = loader((ROOT / "tests" / "native_qa.lua").read_text(encoding="utf-8"))
    env.onTabletopInit()
    assert globals_.DB.getValue("charsheet.id-00001.powermeta.spellslots5.used", 0) == 0
    assert globals_.DB.getValue("charsheet.id-00001.coins.id-00001.amount", 0) == 1200
    runtime.execute((ROOT / "tests" / "cast_flow.lua").read_text(encoding="utf-8"))
    print("Synthetic host transaction scenario passed")


if __name__ == "__main__":
    load_scripts()
    test_search_control()
    test_quantity_editor()
    test_catalogue()
    test_rules()
    seed_data()
    test_host()
    runtime.execute((ROOT / "tests" / "shopping_flow.lua").read_text(encoding="utf-8"))
    runtime.execute((ROOT / "tests" / "inventory_report_flow.lua").read_text(encoding="utf-8"))
    runtime.execute((ROOT / "tests" / "table_view_flow.lua").read_text(encoding="utf-8"))
    runtime.execute((ROOT / "tests" / "consumption_flow.lua").read_text(encoding="utf-8"))
