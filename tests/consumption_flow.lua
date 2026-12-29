local hostCharacter = DB.findNode("charsheet.id-00001");
local function actor(number, name, owner)
  local node = DB.createNode(string.format("charsheet.id-%05d", number));
  node.owner = owner;
  DB.setValue(node, "name", "string", name);
  return node;
end
local function spell(char, number)
  local id = string.format("id-%05d", number);
  local source = DB.getChild(hostCharacter, "powers." .. id);
  local node = DB.createNode(DB.getPath(char, "powers." .. id));
  DB.copyNode(source, node);
  return node;
end
local function item(char, name, category, subtype, cost, count)
  local node = DB.createChild(DB.createChild(char, "inventorylist"));
  DB.setValue(node, "name", "string", name);
  DB.setValue(node, "type", "string", category);
  DB.setValue(node, "subtype", "string", subtype);
  DB.setValue(node, "cost", "string", cost);
  DB.setValue(node, "count", "number", count);
  DB.setValue(node, "carried", "number", 2);
  return node;
end
local function quantity(node)
  return DB.getValue(node, "count", 0);
end
local function countItem(char, name)
  local count = 0;
  for _, row in ipairs(SpellComponentsInventory.snapshot(char)) do
    if row.name == name then count = count + row.count; end
  end
  return count;
end
local function messages()
  return #Comm.testMessages;
end
local function fromPlayer(char, nonce, power, payload)
  local id = power and DB.getName(power) or "";
  local operation = power and "use" or "unconsume";
  DB.setValue(char, "spellcomponents.request", "string",
    table.concat({ nonce, operation, id, "", "1", "1", "0", "0", "0", "0", payload or "" }, "|"));
  return DB.getValue(char, "spellcomponents.response", "");
end
local function submit(char, request)
  local answered = false;
  SpellComponents.submit(char, request, function(ok, reason)
    assert(ok, reason);
    answered = true;
  end);
  assert(answered);
end
local function consumedLink(index)
  local message = assert(Comm.testMessages[index]);
  assert(not message.icon and not message.assets and #message.shortcuts == 1);
  local record = assert(DB.findNode(message.shortcuts[1].recordname));
  assert(message.shortcuts[1].class == "item" and record.public and quantity(record) == 1);
  assert(not DB.getChild(record, "private_note") and not DB.getChild(record, "location"));
  return message.text, record;
end

local alice = actor(501, "Mira", "alice");
local legacy = spell(alice, 1);
local diamond = item(alice, "Diamond", "Treasure", "Gemstone", "1 gp", 500);
DB.setValue(diamond, "private_note", "string", "Private inventory note");
local smallPath = DB.getPath(diamond);
local wire = "1," .. smallPath .. ",300";
local baseline = messages();
assert(fromPlayer(alice, "testkeep", legacy, "0|" .. wire):find("|ok|", 1, true));
assert(quantity(diamond) == 500 and not SpellComponentsConsumption.lastReceipt("alice"));
assert(Comm.testMessages[baseline+1].text:find("Inventory removal was disabled", 1, true));
local label = consumedLink(baseline+2);
assert(label:find("300 × Diamond (1 gp each)", 1, true) and messages() == baseline + 2);

baseline = messages();
assert(fromPlayer(alice, "testspend", legacy, "1|" .. wire):find("|ok|", 1, true));
assert(quantity(diamond) == 200 and messages() == baseline + 2);
assert(Comm.testMessages[baseline+1].text:find("Mira cast Revivify", 1, true));
local _, smallLink = consumedLink(baseline+2);
assert(DB.getValue(smallLink, "cost", "") == "1 gp");
DB.setValue(alice, "spellcomponents.request", "string", "");
fromPlayer(alice, "testspend", legacy, "1|" .. wire);
assert(quantity(diamond) == 200 and messages() == baseline + 2, "Same request was applied twice");

local bob = actor(502, "Varis", "bob");
local modern = spell(bob, 2);
local large = item(bob, "Diamond", "Treasure", "Gemstone", "500 gp", 1);
DB.setValue(large, "location", "string", "Left Hand");
local largePath = DB.getPath(large);
baseline = messages();
assert(fromPlayer(bob, "testoverspend", modern, "1|1," .. largePath .. ",1"):find("|ok|", 1, true));
assert(not DB.findNode(largePath) and messages() == baseline + 2);
local report = Comm.testMessages[baseline+1].text;
assert(report:find("Diamond (500 gp)", 1, true) and report:find("200 gp above the 300 gp minimum", 1, true));
local _, largeLink = consumedLink(baseline+2);
assert(DB.getValue(largeLink, "cost", "") == "500 gp");

-- A player can issue the command without selecting an active character. The host scopes it to the request owner.
local previousUser, previousSet = User, DB.setValue;
User = { getCurrentIdentity = function() return ""; end, getOwnedIdentities = function() return { DB.getName(alice) }; end };
DB.isOwner = function(node) return node == alice; end;
DB.setValue = function(node, field, ...)
  if not Session.IsHost and field == "spellcomponents.request" then
    Session.IsHost = true;
    local ok, err = pcall(previousSet, node, field, ...);
    Session.IsHost = false;
    assert(ok, err);
    return;
  end
  return previousSet(node, field, ...);
end;
DB.setValue(diamond, "count", "number", 205);
Session.IsHost = false;
Comm.testCommand("msc", "unconsume");
Comm.testCommand("msc", "unconsume");
Session.IsHost = true;
User, DB.setValue = previousUser, previousSet;
DB.isOwner = nil;
assert(quantity(diamond) == 505 and countItem(bob, "Diamond") == 0);
assert(DB.findNode(DB.getPath(largeLink)));
local emptyInventoryRow = DB.createNode(largePath);
DB.setValue(emptyInventoryRow, "carried", "number", 1);
DB.setValue(emptyInventoryRow, "attune", "number", 0);
Comm.testCommand("msc", "unconsume");
assert(countItem(bob, "Diamond") == 1 and DB.getValue(largeLink, "cost", "") == "500 gp");
local restoredDiamond = assert(DB.findNode(largePath));
assert(DB.getValue(restoredDiamond, "carried", 0) == 2 and DB.getValue(restoredDiamond, "location", "") == "Left Hand");

local ranger = actor(503, "Kael", "ranger");
local snare = spell(ranger, 8);
local rope = item(ranger, "Rope (50 feet)", "Adventuring Gear", "", "1 gp", 2);
DB.setValue(rope, "weight", "number", 10);
local function spendRope()
  submit(ranger, { op = "use", power = DB.getName(snare), picks = { { [DB.getPath(rope)] = 1 } } });
end
spendRope();
assert(quantity(rope) == 1 and countItem(ranger, "Rope (25 feet)") == 1);
Comm.testCommand("msc", "unconsume");
assert(quantity(rope) == 2 and countItem(ranger, "Rope (25 feet)") == 0);
spendRope();
for _, row in ipairs(SpellComponentsInventory.snapshot(ranger)) do
  if row.ropeFeet == 25 then DB.deleteNode(row.node); break; end
end
Comm.testCommand("msc", "unconsume");
assert(quantity(rope) == 1 and countItem(ranger, "Rope (25 feet)") == 1, "Spent rope remainder must not be recreated by undo");

local ropeCaster = actor(506, "Orin");
local ropeSpell = spell(ropeCaster, 8);
local function useRope(path, remove)
  submit(ropeCaster, { op = "use", power = DB.getName(ropeSpell), picks = { { [path] = 1 } }, removeConsumed = remove });
end
for _, sample in ipairs({
  { "Rope", 5, "Rope (25 feet)", 2.5 },
  { "Rope, Hempen", 10, "Rope, Hempen (25 feet)", 5 },
  { "Rope, Silk, 50 ft.", 5, "Rope, Silk (25 feet)", 2.5 },
}) do
  local originalName, weight, newName, newWeight = unpack(sample);
  local coil = item(ropeCaster, originalName, "Adventuring Gear", "", "1 gp", 1);
  DB.setValue(coil, "weight", "number", weight);
  DB.setValue(coil, "location", "string", "Right Hand");
  local path = DB.getPath(coil);
  baseline = messages();
  useRope(path, false);
  assert(DB.getValue(coil, "name", "") == originalName and DB.getValue(coil, "weight", 0) == weight);
  local _, cutLink = consumedLink(baseline + 2);
  assert(DB.getValue(cutLink, "sc_ropefeet", 0) == 25 and DB.getValue(cutLink, "weight", 0) == newWeight);
  useRope(path);
  local tail = assert(DB.findNode(path), "A single coil should retain its inventory record");
  assert(quantity(tail) == 1 and #DB.getChildList(ropeCaster, "inventorylist") == 1);
  assert(DB.getValue(tail, "name", "") == newName and DB.getValue(tail, "weight", 0) == newWeight);
  assert(DB.getValue(tail, "location", "") == "Right Hand" and DB.getValue(tail, "carried", 0) == 2);
  useRope(path);
  assert(not DB.findNode(path), "An exact 25-foot piece should be removed");
  Comm.testCommand("msc", "unconsume");
  assert(DB.getValue(DB.findNode(path), "weight", 0) == newWeight);
  DB.setValue(DB.findNode(path), "location", "string", "Belt");
  Comm.testCommand("msc", "unconsume");
  local restored = assert(DB.findNode(path));
  assert(DB.getValue(restored, "name", "") == originalName and DB.getValue(restored, "weight", 0) == weight);
  assert(DB.getValue(restored, "location", "") == "Belt" and not DB.getChild(restored, "sc_ropefeet"));
  DB.deleteNode(restored);
end

local measured = item(ropeCaster, "Rope, Hempen (Kesik 40ft)", "Adventuring Gear", "", "1 gp", 1);
DB.setValue(measured, "weight", "number", 8);
useRope(DB.getPath(measured));
assert(DB.getValue(measured, "name", "") == "Rope, Hempen (Kesik) (15 feet)");
assert(DB.getValue(measured, "weight", 0) == 3);
item(ropeCaster, "Rope (Silk, 15 feet)", "Adventuring Gear", "", "", 1);
assert(SpellComponentsSelection.assess(ropeSpell, ropeCaster).state == "missing", "Two short pieces cannot satisfy Snare");

local pooledActor = actor(504, "Lira", "lira");
local pooledPower = spell(pooledActor, 1);
local first = item(pooledActor, "Diamond", "Treasure", "Gemstone", "1 gp", 150);
local second = item(pooledActor, "Diamond", "Treasure", "Gemstone", "1 gp", 150);
local firstPath, secondPath = DB.getPath(first), DB.getPath(second);
local split = "1|1," .. firstPath .. ",150;1," .. secondPath .. ",150";
local previousDelete = DB.deleteNode;
DB.deleteNode = function(node)
  previousDelete(node);
  if DB.getPath(node) == secondPath then error("simulated failure after an inventory deletion"); end
end;
baseline = messages();
assert(fromPlayer(pooledActor, "testrollback", pooledPower, split):find("|error|", 1, true));
DB.deleteNode = previousDelete;
assert(quantity(DB.findNode(firstPath)) == 150 and quantity(DB.findNode(secondPath)) == 150);
assert(messages() == baseline and not SpellComponentsConsumption.lastReceipt("lira"));
assert(fromPlayer(pooledActor, "testsplitsuccess", pooledPower, split):find("|ok|", 1, true));
assert(not DB.findNode(firstPath) and not DB.findNode(secondPath));
assert(messages() == baseline + 2 and consumedLink(baseline+2):find("300 × Diamond", 1, true));
Comm.testCommand("msc", "unconsume");
assert(countItem(pooledActor, "Diamond") == 300);

local wizard = actor(505, "Varis");
local clone = DB.createNode(DB.getPath(wizard, "powers.id-00001"));
DB.setValue(clone, "name", "string", "Clone");
DB.setValue(clone, "version", "string", "2024");
DB.setValue(clone, "level", "number", 8);
local diamondForClone = item(wizard, "Diamond", "Treasure", "Gemstone", "1,000 gp", 1);
local vessel = item(wizard, "Sealable vessel", "Material Component", "", "2,000 gp", 1);
DB.setValue(vessel, "sc_kind", "string", "clone-vessel");
local cloneContext = SpellComponentsSelection.build(clone, wizard, {});
local cloneChoices = SpellComponentsSelection.autoSelect(cloneContext);
local clonePath = DB.getPath(diamondForClone);
baseline = messages();
submit(wizard, { op = "use", power = DB.getName(clone), picks = cloneChoices });
assert(not DB.findNode(clonePath) and quantity(vessel) == 1 and messages() == baseline + 2);
assert(Comm.testMessages[baseline+1].text:find("consuming Diamond", 1, true));
assert(Comm.testMessages[baseline+1].text:find("using Sealable vessel", 1, true));

local blade = spell(ranger, 7);
local sword = item(ranger, "Greatsword", "Weapon", "Martial Melee", "50 gp", 1);
local pouch = item(ranger, "Component Pouch", "Adventuring Gear", "", "25 gp", 1);
local focus = item(ranger, "Holy Symbol", "Adventuring Gear", "Holy Symbol", "5 gp", 1);
local ctx = SpellComponentsSelection.build(blade, ranger, { ignoreAll = true });
assert(ctx.candidates[1].byId[DB.getPath(sword)]);
assert(not ctx.candidates[1].byId[DB.getPath(pouch)] and not ctx.candidates[1].byId[DB.getPath(focus)]);
local pooled = SpellComponentsSelection.build(legacy, alice, {});
assert(SpellComponentsSelection.quantityLimit(pooled, 1, pooled.candidates[1].byId[smallPath], {}, {}) == 300);
print("Public material messages, overspend, counted removal, durable links and player/GM undo passed.");
