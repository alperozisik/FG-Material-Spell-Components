"""Build the FG extension and player module from reviewed mechanical data."""
import csv
import json
import re
import sys
import xml.etree.ElementTree as ET
import zipfile
from decimal import Decimal
from pathlib import Path

from recipes import (ASSEMBLY_CONTAINERS, DIAMONDS, INGREDIENT_ALIASES, ITEMS, LEGACY, NOTES, RECIPES,
                     REPORT_CONTENTS, STANDARD_GEAR)

ROOT = Path(__file__).resolve().parents[1]
PRODUCT = "Material Components"
PACKAGE = "MaterialComponents"
AUTHOR = "Alper Özışık"
# Fantasy Grounds uses this historical ID in saved module links and permissions.
MODULE = "Material Spell Components"
MODULE_FILES = ROOT / "module"
PICTURE_DIR = "images/material-components"
MODERN = {"XPHB", "AU", "EFA", "FRHoF", "WoW"}
GEMSTONES = {"diamond", "agate", "black-onyx", "onyx", "moonstone", "opal", "pearl",
             "white-pearl", "jacinth", "sapphire", "ruby", "gem"}
# Existing denominations confirmed in the native 2014 and 2024 FG Core Rules.
NATIVE_STOCK = {("diamond", 500000), ("pearl", 10000), ("moonstone", 5000),
                ("onyx", 5000), ("opal", 100000), ("sapphire", 100000),
                ("gem", 5000), ("gem", 10000), ("gem", 50000), ("gem", 100000)}
FREE_EQUIPMENT = {"mistletoe": r"\bmistletoe\b", "holy-water": r"\bholy water\b",
                  "owl-feather": r"\bowl feather\b", "incense": r"\bincense\b"}
COST = re.compile(r"\b\d[\d,]*\s*\+?\s*(?:gp|sp|cp|pp|(?:gold|silver|copper) pieces?)\b", re.I)


def norm(value):
    return re.sub(r"[^a-z0-9]", "", value.lower())


def material_key(text):
    text = text.lower().replace("worth at least", "worth").replace("costs", "worth")
    value = 0
    for char in norm(text):
        value = (value * 131 + ord(char)) % 2147483647
    return str(value)


def price_cp(value):
    return int(Decimal(value) * 100)


def money(cp):
    if cp and cp % 100 == 0:
        return f"{cp // 100} gp"
    if cp and cp % 10 == 0:
        return f"{cp // 10} sp"
    return f"{cp} cp"


def lua(value):
    if value is None:
        return "nil"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, str):
        return json.dumps(value, ensure_ascii=False)
    if isinstance(value, (int, float)):
        return str(value)
    if isinstance(value, list):
        return "{" + ",".join(lua(x) for x in value) + "}"
    return "{" + ",".join(f"[{lua(k)}]={lua(v)}" for k, v in value.items()) + "}"


def load_sources():
    records = {}
    for era in ("2014", "2024"):
        src = ROOT / "local-sources" / era
        index = json.loads((src / "index.json").read_text(encoding="utf-8-sig"))
        for code, filename in sorted(index.items()):
            document = json.loads((src / filename).read_text(encoding="utf-8-sig"))
            for entry in document["spell"]:
                key = (entry["name"], entry["source"])
                earlier = records.get(key, {})
                raw = entry.get("components", {}).get("m") or False
                text = raw if isinstance(raw, str) else (raw or {}).get("text", "")
                signatures = set(earlier.get("signatures", []))
                if text:
                    signatures.add(material_key(text))
                records[key] = {"entry": entry, "raw": raw, "signatures": sorted(signatures), "index": code}
    return records


def recipe_terms(value):
    if not value:
        return []
    terms = []
    for group in value.split(";"):
        alternatives = []
        for option in group.split("|"):
            kind, gp, *rest = option.split(":")
            flags, count = (rest + ["", ""])[:2]
            if kind not in ITEMS:
                raise ValueError(f"Unknown kind {kind}")
            alternatives.append({"kind": kind, "cp": price_cp(gp), "flags": flags, "qty": int(count or "1")})
        terms.append(alternatives)
    return terms


def catalog_add(catalog, kind, cp, name=None, weight=None, price=None):
    item_name, item_weight, _ = ITEMS.get(kind, (name, weight, True))
    display = name or item_name + (f" ({money(cp)})" if cp else "")
    key = norm(kind) + "_" + str(cp)
    catalog[key] = {"kind": kind, "name": display, "value": cp,
                    "price": cp if price is None else price, "weight": item_weight if weight is None else weight,
                    "type": "Treasure" if kind in GEMSTONES else "Material Component",
                    "subtype": "Gemstone" if kind in GEMSTONES else "",
                    "native": (kind, cp) in NATIVE_STOCK}
    return key


def compile_data():
    source_records = load_sources()
    spells, catalog, report = {}, {}, []
    for (name, source), doc in sorted(source_records.items()):
        spell, raw = doc["entry"], doc["raw"]
        modern = source in MODERN
        material = raw if isinstance(raw, str) else (raw or {}).get("text", "")
        flagged = bool(isinstance(raw, dict) and (raw.get("cost") or raw.get("consume"))) or bool(COST.search(material))
        recipe = (LEGACY if not modern else {}).get(name, RECIPES.get(name)) if flagged else None
        if flagged and not recipe:
            raise ValueError(f"Unreviewed material component: {source} {name} [{material}]")
        groups = recipe_terms(recipe)
        flags = "".join(term["flags"] for group in groups for term in group)
        if isinstance(raw, dict):
            if raw.get("consume") is True and not any(flag in flags for flag in "cd"):
                raise ValueError(f"No consumption specified for {source} {name}")
            if raw.get("consume") == "optional" and "o" not in flags:
                raise ValueError(f"No optional consumption specified for {source} {name}")
        for group in groups:
            for term in group:
                kind, cp = term["kind"], term["cp"]
                if kind in STANDARD_GEAR or not ITEMS[kind][2]:
                    continue
                if not cp:
                    catalog_add(catalog, kind, 0, price=100)
                elif kind not in {"diamond", "binding-component"}:
                    catalog_add(catalog, kind, cp)
                elif kind == "binding-component":
                    catalog_add(catalog, kind, cp, "Binding Component (Value per Hit Die)")
        row = {"name": name, "source": source, "version": "2024" if modern else "2014",
               "level": spell.get("level", 0), "hasM": bool(raw), "keys": doc["signatures"], "terms": groups,
               "note": NOTES.get(name, "") if groups else "", "recipe": recipe or "",
               "reprints": spell.get("reprintedAs", []), "page": spell.get("page", 0),
               "catalogMaterials": [kind for kind, pattern in FREE_EQUIPMENT.items()
                                    if not groups and re.search(pattern, material, re.I)]}
        if raw:
            row["hasS"] = bool(spell.get("components", {}).get("s"))
        spells.setdefault(norm(name), []).append(row)
        if flagged:
            report.append((source, row["version"], name, row["page"], recipe, row["note"], ", ".join(row["reprints"])))
    for gp, details in DIAMONDS.items():
        weight = details[1] if details else None
        catalog_add(catalog, "diamond", gp * 100, weight=weight)
    return spells, catalog, report


def value(parent, tag, data, kind="string"):
    elm = ET.SubElement(parent, tag, type=kind)
    elm.text = str(data)
    return elm


def xml_bytes(root):
    ET.indent(root, space="  ")
    return ET.tostring(root, encoding="utf-8", xml_declaration=True)


def window_link(parent, tag, window_class, record):
    link = ET.SubElement(parent, tag, type="windowreference")
    ET.SubElement(link, "class").text = window_class
    ET.SubElement(link, "recordname").text = record


def add_book(root, catalog):
    reference = ET.SubElement(root, "reference")
    index = ET.SubElement(reference, "refmanualindex")
    content = ET.SubElement(reference, "refmanualdata")
    chapter = ET.SubElement(ET.SubElement(index, "chapters"), "catalogue")
    value(chapter, "name", PRODUCT)
    value(chapter, "order", 1, "number")
    section = ET.SubElement(ET.SubElement(chapter, "subchapters"), "material_components")
    value(section, "name", "Player guide and catalogue")
    value(section, "order", 1, "number")
    index_pages = ET.SubElement(section, "refpages")
    pages = (("using_materials", "Using your inventory"), ("component_catalogue", "Component catalogue"))
    texts = {}
    for number, (key, label) in enumerate(pages, 1):
        page_ref = ET.SubElement(index_pages, key)
        value(page_ref, "name", label)
        value(page_ref, "order", number, "number")
        window_link(page_ref, "listlink", "story_book_page_advanced", "reference.refmanualdata." + key)
        page = ET.SubElement(content, key)
        value(page, "name", label)
        block = ET.SubElement(ET.SubElement(page, "blocks"), "main")
        value(block, "blocktype", "singletext")
        value(block, "order", 1, "number")
        texts[key] = ET.SubElement(block, "text", type="formattedtext")
    guide = texts["using_materials"]
    for paragraph in (
        "Use the equipment already on your character sheet. A qualifying ordinary or magic weapon can supply a weapon component.",
        "Get standard equipment such as weapons, books, ink, holy water, rope, quivers, foci and component pouches from your usual 5E equipment source.",
        "Equip a material before using it. To reach it without retrieving it from a backpack, equip a Component Pouch at your belt and set the item's Location to the pouch's inventory name.",
        "Open Actions > Components to check what you have. If your GM opens the shop, select Shop catalog to purchase components or exchange diamonds.",
        "Component entries describe typical examples. Hand and finger comparisons use an adult human. When choosing a gem for a spell, use its listed value.",
    ):
        ET.SubElement(guide, "p").text = paragraph
    links = ET.SubElement(texts["component_catalogue"], "linklist")
    for key, item in sorted(catalog.items(), key=lambda entry: (entry[1]["kind"], entry[1]["value"], entry[1]["name"])):
        ET.SubElement(links, "link", {"class": "item", "recordname": "item.sc_" + key + "@" + MODULE}).text = (
            f'{item["name"]} - {money(item["price"])} - {item["weight"]} lb'
        )


def module_xml(catalog, pictures, descriptions):
    def add_picture(row, kind):
        value(row, "picture", f"{PICTURE_DIR}/{pictures[kind]}@{MODULE}", "token")

    def add_description(row, kind, cp=0):
        description, size = descriptions[kind]
        if kind == "diamond":
            size = DIAMONDS[cp // 100][0]
        desc = ET.SubElement(row, "description", type="formattedtext")
        ET.SubElement(desc, "p").text = description
        ET.SubElement(desc, "p").text = size

    root = ET.Element("root", version="4.0")
    item_root = ET.SubElement(ET.SubElement(root, "item"), "category", name=PRODUCT)
    for key, item in sorted(catalog.items()):
        if item["native"]:
            continue
        row = ET.SubElement(item_root, "sc_" + key)
        value(row, "name", item["name"])
        value(row, "type", item["type"])
        value(row, "subtype", item["subtype"])
        value(row, "cost", money(item["price"]))
        value(row, "weight", item["weight"], "number")
        value(row, "locked", 1, "number")
        value(row, "sc_key", key)
        value(row, "sc_kind", item["kind"])
        if item["kind"] in ASSEMBLY_CONTAINERS:
            value(row, "sc_assembled", 1, "number")
        add_picture(row, item["kind"])
        value(row, "sc_value", item["value"], "number")
        add_description(row, item["kind"], item["value"])
    library = ET.SubElement(root, "library")
    lib = ET.SubElement(library, "spellcomponents", static="true")
    value(lib, "name", PRODUCT)
    value(lib, "categoryname", "Equipment")
    item = ET.SubElement(ET.SubElement(lib, "entries"), "catalog")
    window_link(item, "librarylink", "reference_manual", "reference.refmanualindex")
    value(item, "name", PRODUCT)
    add_book(root, {key: item for key, item in catalog.items() if not item["native"]})
    references = ET.SubElement(root.find("reference"), "componentitems")
    for kind, (name, weight, stocked) in sorted(ITEMS.items()):
        if stocked or kind in STANDARD_GEAR or kind == "artisan-tools":
            continue
        row = ET.SubElement(references, kind.replace("-", "_"))
        value(row, "name", name)
        value(row, "type", "Material Component")
        value(row, "weight", weight, "number")
        value(row, "locked", 1, "number")
        value(row, "sc_kind", kind)
        add_picture(row, kind)
        add_description(row, kind)
    return xml_bytes(root)


def definition_xml():
    root = ET.Element("root")
    for tag, text in (("name", MODULE), ("displayname", PRODUCT), ("category", "Equipment"),
                      ("author", AUTHOR), ("ruleset", "5E")):
        ET.SubElement(root, tag).text = text
    return xml_bytes(root)


def package():
    spells, catalog, report = compile_data()
    release = ROOT / "release"
    release.mkdir(exist_ok=True)
    data = ROOT / "extension" / "scripts" / "data.lua"
    data.parent.mkdir(parents=True, exist_ok=True)
    with data.open("w", encoding="utf-8", newline="\n") as out:
        out.write("-- Generated by build/build.py. Spell descriptions are not included.\n")
        out.write("moduleName = " + lua(MODULE) + "\n")
        out.write("spells = {\n")
        for key, records in sorted(spells.items()):
            out.write(f"  [{lua(key)}] = {lua(records)},\n")
        out.write("}\nitems = {\n")
        for key, record in sorted(catalog.items()):
            out.write(f"  [{lua(key)}] = {lua(record)},\n")
        out.write("}\n")
        out.write("kinds = " + lua({norm(info[0]): key for key, info in sorted(ITEMS.items())}) + "\n")
        out.write("reportContents = " + lua(REPORT_CONTENTS) + "\n")
        out.write("assemblyContainers = " + lua({kind: norm(ITEMS[kind][0]) for kind in ASSEMBLY_CONTAINERS}) + "\n")
        out.write("containerAliases = " + lua({norm(name): kind for kind, names in ASSEMBLY_CONTAINERS.items()
                                             for name in names}) + "\n")
        out.write("ingredientAliases = " + lua({name: {norm(alias): True for alias in aliases}
                                               for name, aliases in INGREDIENT_ALIASES.items()}) + "\n")
    with (release / "source-audit.csv").open("w", encoding="utf-8-sig", newline="") as out:
        w = csv.writer(out)
        w.writerow(("5e.tools Source", "Edition", "Spell", "Page", "Requirements", "GM Note", "Reprinted As"))
        w.writerows(report)
    pictures = json.loads((MODULE_FILES / "item-pictures.json").read_text(encoding="utf-8"))
    descriptions = json.loads((MODULE_FILES / "item-descriptions.json").read_text(encoding="utf-8"))
    with zipfile.ZipFile(release / f"{PACKAGE}.mod", "w", zipfile.ZIP_DEFLATED) as out:
        out.writestr("definition.xml", definition_xml())
        out.writestr("client.xml", module_xml(catalog, pictures, descriptions))
        for filename in sorted(set(pictures.values())):
            path = f"{PICTURE_DIR}/{filename}"
            out.write(MODULE_FILES / path, path)
        out.write(ROOT / "extension" / "thumbnail.png", "thumbnail.png")
    with zipfile.ZipFile(release / f"{PACKAGE}.ext", "w", zipfile.ZIP_DEFLATED) as out:
        for path in sorted((ROOT / "extension").rglob("*")):
            if path.is_file():
                out.write(path, path.relative_to(ROOT / "extension").as_posix())
    paid = sum(any(any(term["cp"] or term["kind"].startswith("coin-") for term in group)
                   for group in recipe_terms(row[4])) for row in report)
    print(f"{sum(map(len, spells.values()))} spell revisions, {len(report)} special recipes, "
          f"{paid} costed revisions, {sum(not item['native'] for item in catalog.values())} catalog items")


if __name__ == "__main__":
    package()
