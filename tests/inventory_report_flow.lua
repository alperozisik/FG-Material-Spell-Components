local char = DB.createNode("charsheet.id-00999");
local function power(id, name, edition, level, components)
  local node = DB.createChild(char, "powers." .. id);
  DB.setValue(node, "name", "string", name);
  DB.setValue(node, "version", "string", edition);
  DB.setValue(node, "level", "number", level);
  DB.setValue(node, "components", "string", components);
end
local function item(path, name, kind, value, count)
  local node = DB.createNode(path);
  DB.setValue(node, "name", "string", name);
  DB.setValue(node, "sc_kind", "string", kind);
  DB.setValue(node, "sc_value", "number", value or 0);
  DB.setValue(node, "count", "number", count or 1);
  return node;
end
local function owned(id, name, kind, value, count)
  return item(DB.getPath(char) .. ".inventorylist." .. id, name, kind, value, count);
end

power("id-00001", "Revivify", "2014", 3, "V, S, M (diamonds worth 300 gp, which the spell consumes)");
power("id-00002", "Revivify", "2024", 3, "V, S, M (a diamond worth 300+ GP, which the spell consumes)");
power("id-00003", "Booming Blade", "2014", 0, "S, M (a melee weapon worth at least 1 sp)");
power("id-00004", "Fire Bolt", "2024", 0, "V, S");
power("id-00005", "Snare", "2014", 1, "S, M (25 feet of rope, which the spell consumes)");
power("id-00006", "Clone", "2024", 8, "");
power("id-00007", "Fireball", "2024", 3, "V, S, M (a ball of bat guano and sulfur)");
power("id-00008", "Identify", "2014", 1, "");
local dagger = owned("dagger", "Dagger", "melee-weapon", 200, 1);
local diamond200 = owned("diamond200", "Diamond (200 gp)", "diamond", 20000, 3);
owned("diamond300", "Diamond (300 gp)", "diamond", 30000, 1);
local rope = owned("rope", "Rope (50 feet)", "rope", 100, 2);
DB.setValue(rope, "sc_ropefeet", "number", 50);
local pouch = item("item.id-09981", "Component Pouch", "component-pouch", 2500);
local vessel = item("item.id-09982", "Sealable Cloning Vessel", "clone-vessel", 200000);
local feather = item("reference.componentitems.owl_feather@" .. SpellComponentsData.moduleName,
  "Owl Feather", "owl-feather", 0);
local records = SpellComponentsCatalog.loadedItems();

local function report()
  local ordered = SpellComponentsInventoryReport.build(char, records);
  local byName = {};
  for _, row in ipairs(ordered) do byName[row.name .. " " .. row.version] = row; end
  return ordered, byName;
end
local ordered, rows = report();
assert(#ordered == 7 and ordered[1].name == "Booming Blade" and ordered[#ordered].name == "Clone");
for i = 2, #ordered do assert(ordered[i - 1].level <= ordered[i].level); end
assert(rows["Booming Blade 2014"].casts == math.huge);
assert(rows["Booming Blade 2014"].refs[1].path == "item.id-00001");
assert(rows["Fireball 2024"].casts == 0 and rows["Fireball 2024"].refs[1].count == 0);
assert(rows["Fireball 2024"].refs[1].path == DB.getPath(pouch));
assert(rows["Identify 2014"].refs[2].path == DB.getPath(feather));
assert(rows["Snare 2014"].casts == 4 and rows["Snare 2014"].refs[1].count == 2);
assert(rows["Revivify 2014"].casts == 2 and rows["Revivify 2014"].exact);
assert(rows["Revivify 2024"].casts == 1 and rows["Revivify 2024"].refs[1].count == 1);
assert(rows["Revivify 2014"].path == DB.getPath(char, "powers.id-00001"));
assert(rows["Revivify 2024"].path == DB.getPath(char, "powers.id-00002"));
assert(SpellComponentsInventoryReport.filterRows(ordered, "revivify 2024", "spell")[1].path == rows["Revivify 2024"].path);
assert(#rows["Clone 2024"].refs == 2 and rows["Clone 2024"].casts == 0);
assert(rows["Clone 2024"].refs[2].count == 0 and rows["Clone 2024"].refs[2].path == DB.getPath(vessel));

owned("pouch", "Component Pouch", "component-pouch", 2500, 1);
owned("vessel", "Sealable Cloning Vessel", "clone-vessel", 200000, 1);
owned("diamond1000", "Diamond (1,000 gp)", "diamond", 100000, 2);
DB.setValue(diamond200, "count", "number", 2);
owned("diamond100", "Diamond (100 gp)", "diamond", 10000, 2);
ordered, rows = report();
assert(rows["Fireball 2024"].casts == math.huge);
assert(rows["Clone 2024"].casts == 2);
assert(rows["Revivify 2014"].casts == 5 and rows["Revivify 2014"].exact);
assert(rows["Revivify 2024"].casts == 3);
assert(DB.getValue(dagger, "count", 0) == 1 and DB.getValue(rope, "count", 0) == 2);
print("Inventory report groups spell levels, links stock and missing items, and counts reusable, pooled and multi-ingredient materials");

-- Only the indicator changes when the same stock is equipped or moved.
local backpack = owned("backpack", "Backpack", "", 0, 1);
DB.setValue(backpack, "carried", "number", 2);
DB.setValue(rope, "carried", "number", 2);
DB.setValue(rope, "location", "string", "Backpack");
local componentPouch = DB.getChild(char, "inventorylist.pouch");
DB.setValue(componentPouch, "carried", "number", 2);
DB.setValue(componentPouch, "location", "string", "Belt");
local diamond300 = DB.getChild(char, "inventorylist.diamond300");
DB.setValue(diamond300, "carried", "number", 2);
ordered, rows = report();
assert(rows["Snare 2014"].casts == 4 and rows["Snare 2014"].refs[1].count == 2);
assert(rows["Snare 2014"].refs[1].status == "stored");
assert(rows["Snare 2014"].refs[1].tooltip:find("Backpack", 1, true));
assert(rows["Booming Blade 2014"].refs[1].status == "stored");
assert(rows["Fireball 2024"].refs[1].status == "ready");
assert(rows["Revivify 2024"].casts == 3 and rows["Revivify 2024"].refs[1].status == "ready");
assert(rows["Revivify 2024"].refs[1].tooltip:find("In inventory: 3. Accessible: 1.", 1, true));
assert(rows["Identify 2014"].refs[1].status == "missing");
local diamond1000 = DB.getChild(char, "inventorylist.diamond1000");
local diamond100 = DB.getChild(char, "inventorylist.diamond100");
DB.setValue(diamond300, "carried", "number", 1);
DB.setValue(diamond1000, "carried", "number", 1);
DB.setValue(diamond200, "carried", "number", 2);
DB.setValue(diamond200, "count", "number", 1);
ordered, rows = report();
assert(rows["Revivify 2014"].refs[1].status == "stored");
DB.setValue(diamond100, "carried", "number", 2);
DB.setValue(diamond100, "location", "string", "Component Pouch");
DB.setValue(rope, "location", "string", "");
ordered, rows = report();
assert(rows["Revivify 2014"].refs[1].status == "ready");
assert(rows["Revivify 2024"].refs[1].status == "stored");
assert(rows["Snare 2014"].casts == 4 and rows["Snare 2014"].refs[1].status == "ready");
DB.setValue(rope, "count", "number", 0);
ordered, rows = report();
assert(rows["Snare 2014"].casts == 0 and rows["Snare 2014"].refs[1].status == "missing");
for _, node in ipairs({ diamond200, diamond300, diamond1000 }) do DB.setValue(node, "count", "number", 0); end
ordered, rows = report();
local partial = rows["Revivify 2014"];
assert(partial.casts == 0 and partial.refs[1].count == 2 and partial.refs[1].status == "missing");
print("Traffic lights distinguish stocked, accessible and insufficient materials, including mixed-value diamonds");

power("id-00009", "Summon Beast", "2014", 2, "V, S, M (a feather, tuft of fur, and fish tail inside a gilded acorn worth at least 200 gp)");
power("id-00010", "Summon Beast", "2024", 2, "V, S, M (a feather, tuft of fur, and fish tail inside a gilded acorn worth 200+ GP)");
power("id-00011", "Hold Person", "2014", 2, "V, S, M (a small, straight piece of iron)");
power("id-00012", "Gentle Repose", "2024", 2, "V, S, M (2 Copper Pieces, which the spell consumes)");
power("id-00013", "Summon Elemental", "2014", 4, "V, S, M (air, a pebble, ash, and water inside a gold-inlaid vial worth at least 400 gp)");
power("id-00014", "Summon Fey", "2014", 3, "V, S, M (a gilded flower worth at least 300 gp)");
local featherStack = owned("feather", "Feather", "", 0, 3);
local customAcorn = owned("customacorn", "Gilded Acorn (200 gp) -> Summon Beast", "", 20000, 1);
local customVial = owned("customvial", "Gold-inlaid Vial (400 gp) -> Summon Elemental", "", 40000, 1);
local customFlower = owned("customflower", "Gilded Flower (300 gb) -> Summon Fey", "", 30000, 1);
for _, node in ipairs({ customAcorn, customVial, customFlower }) do
  DB.setValue(node, "carried", "number", 1);
  DB.setValue(node, "location", "string", "Component Pouch");
end
ordered, rows = report();
local beast = rows["Summon Beast 2014"];
assert(#beast.refs == 4 and beast.casts == 0 and beast.refs[1].count == 1 and beast.refs[1].status == "stored");
assert(beast.refs[1].path == DB.getPath(customAcorn) and beast.refs[1].tooltip:find("needs assembly", 1, true));
assert(beast.refs[2].label == "feather" and beast.refs[2].count == 3 and beast.refs[2].status == "stored");
assert(beast.refs[2].path == DB.getPath(featherStack));
assert(beast.refs[3].count == 0 and beast.refs[3].status == "missing" and not beast.refs[3].path);
local elemental = rows["Summon Elemental 2014"];
assert(elemental.casts == 0 and #elemental.refs == 5 and elemental.refs[1].count == 1);
assert(elemental.refs[1].status == "stored" and elemental.refs[1].path == DB.getPath(customVial));
assert(rows["Summon Fey 2014"].refs[1].status == "stored" and rows["Summon Fey 2014"].refs[1].count == 1);
assert(rows["Hold Person 2014"].refs[1].label == "a small, straight piece of iron");
local contents = {};
for index, name in ipairs({ "Air", "Small Pebble", "Ashes", "Vial of Water" }) do
  local node = owned("elemental" .. index, name, "", 0, 1);
  DB.setValue(node, "carried", "number", 1);
  contents[index] = node;
end
ordered, rows = report();
elemental = rows["Summon Elemental 2014"];
assert(elemental.casts == 0);
for index, node in ipairs(contents) do
  local ref = elemental.refs[index + 1];
  assert(ref.count == 1 and ref.status == "stored" and ref.path == DB.getPath(node));
  DB.setValue(node, "location", "string", DB.getValue(customVial, "name", ""));
end
local elementalPower = DB.getChild(char, "powers.id-00013");
local function canCast(options)
  local ctx = SpellComponentsSelection.build(elementalPower, char, options);
  return SpellComponentsSelection.validate(ctx, SpellComponentsSelection.autoSelect(ctx)) ~= nil;
end
ordered, rows = report();
assert(rows["Summon Elemental 2014"].casts == math.huge and rows["Summon Elemental 2014"].refs[1].status == "stored");
assert(not canCast({}) and canCast({ ignoreAll = true }));
DB.setValue(customVial, "carried", "number", 2);
ordered, rows = report();
assert(canCast({}) and rows["Summon Elemental 2014"].refs[1].status == "ready");
assert(rows["Summon Elemental 2014"].refs[5].status == "ready");
DB.setValue(contents[4], "carried", "number", 0);
assert(not canCast({ ignoreAll = true }));
DB.setValue(contents[4], "carried", "number", 1);
DB.setValue(contents[4], "location", "string", "Component Pouch");
assert(not canCast({ ignoreAll = true }));
ordered, rows = report();
assert(rows["Summon Elemental 2014"].casts == 0 and rows["Summon Elemental 2014"].refs[5].count == 1);
local acorn = owned("acorn", "Filled Gilded Acorn", "gilded-acorn", 20000, 2);
DB.setValue(acorn, "carried", "number", 2);
ordered, rows = report();
for _, version in ipairs({ "2014", "2024" }) do
  beast = rows["Summon Beast " .. version];
  assert(beast.casts == math.huge and #beast.refs == 4 and beast.refs[1].priced and beast.refs[1].count == 3);
  for index, ingredient in ipairs({ "feather", "tuft of fur", "fish tail" }) do
    local ref = beast.refs[index + 1];
    assert(ref.label == ingredient and ref.count == (index == 1 and 5 or 2) and ref.status == "ready" and not ref.priced);
    assert(ref.path == (index == 1 and DB.getPath(featherStack) or nil));
    assert(ref.tooltip:find("prepared components: 2", 1, true));
  end
end
-- An ingredient recorded inside a prefilled item is still counted only once.
DB.setValue(featherStack, "location", "string", DB.getValue(acorn, "name", ""));
DB.setValue(featherStack, "carried", "number", 1);
ordered, rows = report();
assert(rows["Summon Beast 2024"].refs[2].count == 3);
local function search(query, hidden)
  return SpellComponentsInventoryReport.filterRows(ordered, query, "spell", false, hidden);
end
assert(#search("fish tail", false) == 2 and #search("fish tail", true) == 0);
assert(#search("Fireball", false) == 1 and #search("Fireball", true) == 0);
assert(#search("gentle repose", true) == 1);
local visible = search("summon beast", true);
assert(#visible == 2 and #visible[1].refs == 1 and visible[1].casts == math.huge);
assert(#search("summon beast", false)[1].refs == 4);
assert(#search("clone", true)[1].refs == 2 and search("clone", true)[1].casts == rows["Clone 2024"].casts);
GlobalRegistry = {};
assert(not SpellComponentsInventoryReport.getHideZeroCost());
SpellComponentsInventoryReport.setHideZeroCost(true);
Session.IsHost = false;
assert(not SpellComponentsInventoryReport.getHideZeroCost());
SpellComponentsInventoryReport.setHideZeroCost(false);
Session.IsHost = true;
assert(SpellComponentsInventoryReport.getHideZeroCost());
GlobalRegistry = nil;
print("Custom containers, independent ingredient stock and links, assembly, and the local cost filter passed");
