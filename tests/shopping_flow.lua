DB.getChildrenGlobal = DB.getChildList;
DB.getModule = function(node) return DB.getPath(node):match("@(.+)$"); end;
DB.isPublic = function(node) return DB.getValue(node, "qa_public", 0) > 0; end;
RecordDataManager = { getDataPaths = function() return { "item" }; end };
Module = { getModuleInfo = function() return { displayname = "QA Source", permission = "allow" }; end };

local char = DB.findNode("charsheet.id-00001");
local function nativeItem(id, name, category, subtype, cost, weight)
  local node = DB.createNode("item." .. id);
  for field, value in pairs({ name = name, type = category, subtype = subtype, cost = cost }) do
    DB.setValue(node, field, "string", value);
  end
  DB.setValue(node, "weight", "number", weight or 1);
  return node;
end
local dagger = nativeItem("id-00001", "Dagger", "Weapon", "Simple Melee", "2 gp");
local warning = nativeItem("id-00002", "Dagger of Warning", "Weapon", "Dagger", "");
local longbow = nativeItem("id-00003", "Longbow", "Weapon", "Martial Ranged", "50 gp");
local diamond = nativeItem("id-00004", "Diamond (100 gp)", "Treasure", "Gemstone", "100 gp", 0.01);
local spell = DB.getChild(char, "powers.id-00007");
local state = SpellComponentsCatalog.shopping(spell, char, 1);
local available = {};
for _, offer in ipairs(state.offers) do available[offer.path] = offer; end
assert(available[DB.getPath(dagger)].price == 200 and available[DB.getPath(dagger)].quantity == 1);
assert(available[DB.getPath(warning)] and not available[DB.getPath(warning)].price);
assert(not available[DB.getPath(longbow)]);

local legacy = SpellComponentsCatalog.shopping(DB.getChild(char, "powers.id-00001"), char, 1);
local modern = SpellComponentsCatalog.shopping(DB.getChild(char, "powers.id-00002"), char, 1);
assert(#legacy.offers == 1 and legacy.offers[1].quantity == 3 and #modern.offers == 0);

local clone = DB.createChild(char, "powers.id-00999");
DB.setValue(clone, "name", "string", "Clone");
DB.setValue(clone, "level", "number", 8);
DB.setValue(clone, "version", "string", "2024");
DB.setValue(clone, "spellcomponents.source", "string", "WOTC50PHB");
local groups = SpellComponentsCatalog.shopping(clone, char, 1).groups;
assert(#groups == 2 and groups[1].label:find("consumed") and not groups[2].label:find("consumed"));

local coin = "coins.id-00001.amount";
local before = DB.getValue(char, coin, 0);
local function buy(record, spellId, cost, expected)
  local called = false;
  SpellComponents.submit(char, { op = "buyspell", power = spellId, record = DB.getPath(record), unitPrice = cost, amount = 2 },
    function(ok, message) assert(ok == expected, message); called = true; end);
  assert(called);
end
buy(dagger, "id-00002", 200, false);
buy(dagger, "id-00007", 100, false);
buy(warning, "id-00007", 200, false);
buy(longbow, "id-00007", 5000, false);
assert(DB.getValue(char, coin, 0) == before);
buy(dagger, "id-00007", 200, true);
assert(DB.getValue(char, coin, 0) == before - 4);
local bought;
for _, row in ipairs(SpellComponentsInventory.snapshot(char)) do
  if row.name == "Dagger" and row.count == 2 then bought = row; end
end
assert(bought and bought.kind == "melee-weapon" and bought.carried == 1);
assert(DB.getValue(bought.node, "type", "") == "Weapon" and DB.getValue(bought.node, "weight", 0) == 1);
local denied = SpellComponentsCatalog.purchaseOffer(spell, char,
  { remote = true, record = DB.getPath(dagger), units = 1, unitPrice = 200 });
assert(not denied);
DB.setValue(dagger, "qa_public", "number", 1);
assert(SpellComponentsCatalog.purchaseOffer(spell, char,
  { remote = true, record = DB.getPath(dagger), units = 1, unitPrice = 200 }));

local key = "diamond_30000";
assert(SpellComponents.catalogStock(key) == -1);
Comm.testCommand("msc", "stock " .. key .. " 3");
assert(SpellComponents.catalogStock(key) == 3);
Comm.testCommand("msc", "stock " .. key .. " 0");
assert(SpellComponents.catalogStock(key) == 0);
Session.IsHost = false;
Comm.testCommand("msc", "stock " .. key .. " 3");
assert(SpellComponents.catalogStock(key) == 0);
Session.IsHost = true;
Comm.testCommand("msc", "stock " .. key .. " -1");
assert(SpellComponents.catalogStock(key) == -1);

local oldMessage = ChatManager.SystemMessage;
local usage;
ChatManager.SystemMessage = function(message) usage = message; end;
Comm.testCommand("msc", "open");
assert(usage and usage:find("Usage:", 1, true) and not usage:find("/msc open", 1, true));
usage = nil;
Comm.testCommand("msc", "");
assert(usage and usage:find("Usage:", 1, true));
ChatManager.SystemMessage = oldMessage;

print("Per-spell shop matched regular and magic weapons, multi-material requirements and pooled gems, validated prices and preserved original items");
