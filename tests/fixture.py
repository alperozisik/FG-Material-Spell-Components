"""Generate a private FG campaign and a test-only package from synthetic data."""
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "local-qa"
PACKAGE = "MaterialComponents"
with zipfile.ZipFile(ROOT / "release" / f"{PACKAGE}.mod") as release:
    definition = ET.fromstring(release.read("definition.xml"))
    MODULE = definition.findtext("name")
    PRODUCT = definition.findtext("displayname")
NAME = "ZZ_Material_Components_Test"
QA_MODULE = MODULE + " QA catalog"


def field(node, key, value, kind=None):
    child = ET.SubElement(node, key, type=kind or ("number" if isinstance(value, int) else "string"))
    child.text = str(value)
    return child


def write(node, path):
    ET.indent(node, space="  ")
    ET.ElementTree(node).write(path, encoding="utf-8", xml_declaration=True)


def spell(node, serial, name, level, version, components, casting="1 action", ritual=0):
    power = ET.SubElement(node, serial)
    for k, v in (("name", name), ("level", level), ("version", version), ("components", components),
                 ("castingtime", casting), ("ritual", ritual), ("group", "Spells"), ("locked", 1)):
        field(power, k, v)
    action = ET.SubElement(ET.SubElement(power, "actions"), "id-00001")
    field(action, "type", "cast")
    field(action, "order", 1)


def main():
    campaign = OUT / NAME
    campaign.mkdir(parents=True, exist_ok=True)
    root = ET.Element("root", version="5.1", dataversion="20260124", release="11|CoreRPG:8")
    character = ET.SubElement(ET.SubElement(root, "charsheet"), "id-00001")
    field(character, "name", "Component Test Cleric")
    field(character, "level", 13)
    abilities = ET.SubElement(character, "abilities")
    for ability in ("strength", "dexterity", "constitution", "intelligence", "wisdom", "charisma"):
        field(ET.SubElement(abilities, ability), "score", 10)
    coins = ET.SubElement(character, "coins")
    field(ET.SubElement(coins, "id-00001"), "name", "gp")
    field(coins[0], "amount", 2000)
    classes = ET.SubElement(character, "classes")
    field(ET.SubElement(classes, "id-00001"), "name", "Cleric")
    field(classes[0], "level", 13)
    powers = ET.SubElement(character, "powers")
    group = ET.SubElement(ET.SubElement(character, "powergroup"), "id-00001")
    field(group, "name", "Spells")
    field(group, "castertype", "memorization")
    field(group, "casterlevel", 13)
    meta = ET.SubElement(character, "powermeta")
    for level in (1, 2, 3, 5, 7):
        uses = ET.SubElement(meta, f"spellslots{level}")
        field(uses, "max", 3)
        field(uses, "used", 0)
    spell(powers, "id-00001", "Revivify", 3, "2014", "V, S, M (diamonds worth 300 gp, which the spell consumes)")
    spell(powers, "id-00002", "Revivify", 3, "2024", "V, S, M (a diamond worth 300+ GP, which the spell consumes)")
    spell(powers, "id-00003", "Raise Dead", 5, "2024", "V, S, M (a diamond worth 500+ GP, which the spell consumes)", "1 hour")
    spell(powers, "id-00004", "Identify", 1, "2024", "V, S, M (a pearl worth 100+ GP)", ritual=1)
    spell(powers, "id-00005", "Fireball", 3, "2024", "V, S, M (a ball of bat guano and sulfur)")
    spell(powers, "id-00006", "Summon Beast", 2, "2024", "V, S, M (a feather, tuft of fur, and fish tail inside a gilded acorn worth 200+ GP)")
    spell(powers, "id-00007", "Booming Blade", 0, "2014", "S, M (a melee weapon worth at least 1 sp)")
    spell(powers, "id-00008", "Snare", 1, "2014", "S, M (25 feet of rope, which the spell consumes)")
    spell(powers, "id-00009", "Find Familiar", 1, "2024", "V, S, M (burning incense worth 10+ GP, which the spell consumes)")
    spell(powers, "id-00010", "Fire Bolt", 0, "2024", "V, S")
    field(ET.SubElement(root, "spellcomponents_test"), "enabled", 1)
    opts = ET.SubElement(root, "options")
    field(opts, "SCMP_SHOP", "on")
    field(opts, "SCMP_MODE", "strict")
    write(root, campaign / "db.xml")
    setup = ET.Element("root", version="5.1", dataversion="20260124")
    ET.SubElement(setup, "ruleset").text = "5E"
    ET.SubElement(setup, "server").text = "lan"
    ET.SubElement(setup, "port").text = "1814"
    ET.SubElement(setup, "private").text = "true"
    write(setup, campaign / "campaign.xml")
    exts = ET.Element("extensionstate", version="5.1", dataversion="20260124")
    ET.SubElement(exts, "extension", name=f"{PACKAGE}QA")
    ET.SubElement(exts, "extension", name="QuickSummon")
    write(exts, campaign / "extensionstate.xml")
    mods = ET.Element("modulestate", version="5.1", dataversion="20260124")
    catalog = ET.SubElement(mods, "module", name=QA_MODULE)
    ET.SubElement(catalog, "loaded")
    ET.SubElement(catalog, "allow")
    write(mods, campaign / "modulestate.xml")
    with zipfile.ZipFile(ROOT / "release" / f"{PACKAGE}.ext") as source, \
            zipfile.ZipFile(OUT / f"{PACKAGE}QA.ext", "w", zipfile.ZIP_DEFLATED) as qa:
        for name in source.namelist():
            content = source.read(name)
            if name == "extension.xml":
                content = content.replace(f"<name>{PRODUCT}</name>".encode(), f"<name>{PRODUCT} QA</name>".encode())
                content = content.replace(b"</base>", b'<script name="SpellComponentsNativeQA" file="scripts/native_qa.lua" /></base>')
            if name == "scripts/data.lua":
                content = content.replace(f'moduleName = "{MODULE}"'.encode(), f'moduleName = "{QA_MODULE}"'.encode())
            qa.writestr(name, content)
        qa.write(ROOT / "tests" / "native_qa.lua", "scripts/native_qa.lua")
    with zipfile.ZipFile(ROOT / "release" / f"{PACKAGE}.mod") as source, \
            zipfile.ZipFile(OUT / f"{PACKAGE}QA.mod", "w", zipfile.ZIP_DEFLATED) as qa:
        for name in source.namelist():
            content = source.read(name)
            if name == "definition.xml":
                content = content.replace(f"<name>{MODULE}</name>".encode(), f"<name>{QA_MODULE}</name>".encode())
                content = content.replace(f"<displayname>{PRODUCT}</displayname>".encode(),
                                          f"<displayname>{PRODUCT} QA catalog</displayname>".encode())
            if name == "client.xml":
                content = content.replace(f'@{MODULE}"'.encode(), f'@{QA_MODULE}"'.encode())
                content = content.replace(f"@{MODULE}</picture>".encode(), f"@{QA_MODULE}</picture>".encode())
            qa.writestr(name, content)
    print(campaign)


if __name__ == "__main__":
    main()
