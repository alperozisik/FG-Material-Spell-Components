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

