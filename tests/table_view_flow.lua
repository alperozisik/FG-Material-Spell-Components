local items = {
  { name = "Zinc", spell = "Alpha (2014)", source = "Guide", group = 2, price = 10000, requirement = "a diamond" },
  { name = "amber", spell = "Zulu (2024)", source = "Other", group = 1, price = 200, requirement = "a pearl" },
  { name = "Beryl", spell = "Alpha (2024)", source = "Guide", group = 2, requirement = "a diamond" },
};
local view = SpellComponentsCatalog.filterRows;
assert(view(items, "aMbEr PeArL 2 gP")[1] == items[2]);
assert(view(items, "ASK gm aLPha GUide")[1] == items[3]);
assert(#view(items, "alpha", 1) == 0);
assert(view(items, "", nil, "name")[1] == items[2]);
assert(view(items, "", nil, "spell", true)[1] == items[2]);
assert(view(items, "", nil, "requirement")[1] == items[1]);
assert(view(items, "", nil, "price")[1] == items[2]);
assert(view(items, "", nil, "price", true)[1] == items[1]);
assert(view(items, "", nil, "price", true)[3] == items[3]);

local function loadedSpell(name, version, path, components, level)
  return { name = name, recipe = assert(SpellComponentsRules.resolve(name, components, version, level, "", true)),
    path = path, class = "reference_spell", source = version .. " rules" };
end
local function loadedItem(name, kind, value, weight)
  local node = DB.createNode("cataloguetest." .. kind);
  DB.setValue(node, "cost", "string", SpellComponentsRules.money(value));
  DB.setValue(node, "weight", "number", weight);
  return { node = node, kind = kind, value = value, id = DB.getPath(node), name = name,
    key = "", module = "LoadedItems", source = "Equipment", signature = kind };
end
local components = {
  loadedItem("Diamond (300 gp)", "diamond", 30000, 0.02),
  loadedItem("Ordinary Dagger", "melee-weapon", 200, 1),
  loadedItem("Rope", "rope", 100, 5),
};
components[3].ropeFeet = 50;
local modern = loadedSpell("Revivify", "2024", "spell.modern", "V, S, M (a diamond worth 300+ GP, which the spell consumes)", 3);
local legacy = loadedSpell("Revivify", "2014", "spell.legacy", "V, S, M (diamonds worth 300 gp, which the spell consumes)", 3);
local weapon = loadedSpell("Booming Blade", "2014", "spell.blade", "S, M (a melee weapon worth at least 1 sp)", 0);
local snare = loadedSpell("Snare", "2014", "spell.snare", "S, M (25 feet of rope, which the spell consumes)", 1);
local catalogue = SpellComponentsCatalog.build(components, {}, { modern, weapon, snare });
assert(#catalogue == 2 and catalogue[1].spell == "Revivify");
assert(catalogue[1].price == 30000 and catalogue[1].weight == 0.02 and catalogue[1].spellPath == modern.path);
assert(view(catalogue, "DiAMonD 300 gP 0.02 rEviViFy")[1] == catalogue[1]);
assert(view(catalogue, "", nil, "weight", true)[1] == catalogue[2]);
assert(view(catalogue, "", nil, "price")[1] == catalogue[2]);
catalogue = SpellComponentsCatalog.build(components, {}, { modern, legacy });
assert(#catalogue == 2 and catalogue[1].spell == "Revivify (2014)" and catalogue[2].spell == "Revivify (2024)");
assert(catalogue[1].spellPath == legacy.path and catalogue[2].spellPath == modern.path);
assert(SpellComponentsCatalog.gpText(150) == "1.5" and SpellComponentsCatalog.gpText(2) == "0.02");

local spells = {
  { name = "Alpha", level = 1, casts = 2, exact = true, refs = {
    { label = "pearl", count = 2, status = "ready" }, { label = "incense", count = 0, status = "missing" },
  } },
  { name = "béryl", level = 1, casts = math.huge, exact = true, refs = {
    { label = "gilded earring", count = 1, status = "stored" },
  } },
  { name = "Wand", level = 2, casts = 0, exact = true, refs = {} },
};
local report = SpellComponentsInventoryReport.filterRows;
assert(report(spells, "BÉRYL INFINITY YELLOW")[1] == spells[2]);
assert(report(spells, "ALPHA LEVEL 1 RED INCENSE (0)")[1] == spells[1]);
assert(report(spells, "PEARL 2 READY")[1] == spells[1]);
assert(#report(spells, "MISSING") == 1);
assert(report(spells, "", "casts", true)[1] == spells[2]);
assert(report(spells, "", "spell", true)[3] == spells[3]);
assert(report(spells, "", "material")[1] == spells[2]);
assert(report(spells, "", "ready")[1] == spells[1]);
assert(report(spells, "", "stored")[1] == spells[2]);
assert(report(spells, "", "missing")[1] == spells[1]);
print("Case-insensitive searches span catalogue and report columns. Sorting preserves level groups and numeric ordering.");
