"""Package a private LAN campaign for a second Fantasy Grounds client."""
import xml.etree.ElementTree as ET
import zipfile

from fixture import MODULE, NAME, OUT, PACKAGE, PRODUCT, QA_MODULE, ROOT, field, main as make_base, write

CLIENT = "ZZ_Material_Components_Client_Test"


def main():
    make_base()
    original = OUT / NAME
    campaign = OUT / CLIENT
    campaign.mkdir(exist_ok=True)
    root = ET.parse(original / "db.xml").getroot()
    char = root.find("./charsheet/id-00001")
    char.find("./name").text = "Component LAN Test Cleric"
    root.remove(root.find("spellcomponents_test"))
    field(ET.SubElement(char, "spellcomponents"), "clientqa", "Waiting for a player")
    inventory = ET.SubElement(char, "inventorylist")
    for number, name, category, sub, properties, location in (
        (1, "Backpack", "Adventuring Gear", "", "", ""),
        (2, "Greatsword", "Weapon", "Martial Melee", "Heavy, Two-Handed", ""),
        (3, "Component Pouch", "Adventuring Gear", "", "", "Belt"),
        (4, "Filled Gilded Acorn (200 gp)", "Material Component", "", "", "Component Pouch"),
    ):
        node = ET.SubElement(inventory, f"id-{number:05d}")
        for key, value in (("name", name), ("type", category), ("subtype", sub),
                           ("properties", properties), ("location", location), ("count", 1), ("carried", 2)):
            field(node, key, value)
        if number == 4:
            field(node, "sc_kind", "gilded-acorn")
            field(node, "sc_value", 20000)
    write(root, campaign / "db.xml")
    setup = ET.parse(original / "campaign.xml").getroot()
    setup.find("port").text = "1802"
    write(setup, campaign / "campaign.xml")
    exts = ET.parse(original / "extensionstate.xml").getroot()
    exts.find(f"./extension[@name='{PACKAGE}QA']").set("name", f"{PACKAGE}ClientQA")
    write(exts, campaign / "extensionstate.xml")
    write(ET.parse(original / "modulestate.xml").getroot(), campaign / "modulestate.xml")
    with zipfile.ZipFile(ROOT / "release" / f"{PACKAGE}.ext") as source, \
            zipfile.ZipFile(OUT / f"{PACKAGE}ClientQA.ext", "w", zipfile.ZIP_DEFLATED) as qa:
        for name in source.namelist():
            content = source.read(name)
            if name == "extension.xml":
                content = content.replace(f"<name>{PRODUCT}</name>".encode(), f"<name>{PRODUCT} Client QA</name>".encode())
                content = content.replace(b"</base>", b'<script name="SpellComponentsClientQA" file="scripts/client_qa.lua" /></base>')
            if name == "scripts/data.lua":
                content = content.replace(f'moduleName = "{MODULE}"'.encode(), f'moduleName = "{QA_MODULE}"'.encode())
            qa.writestr(name, content)
        qa.write(ROOT / "tests" / "client_qa.lua", "scripts/client_qa.lua")
    print(campaign)


if __name__ == "__main__":
    main()
