local COINS = { pp = 500, gp = 100, ep = 50, sp = 10, cp = 1 };
local GEM_PATTERN = {
  diamond = "diamond", agate = "agate", moonstone = "moonstone", jacinth = "jacinth",
  opal = "opal", onyx = "onyx", ruby = "ruby", sapphire = "sapphire", pearl = "pearl",
};
local COMMON_ITEMS = {
  componentpouch = "component-pouch", spellcomponentpouch = "component-pouch",
  holywater = "holy-water", brassbrazier = "brass-brazier", quiver = "quiver",
  holywaterflask = "holy-water", owlfeather = "owl-feather", mistletoe = "mistletoe",
  book = "book", ink = "ink", ink1ouncebottle = "ink", incense = "incense", incenseoneblock = "incense", incense1block = "incense",
  bandedagate = "agate", eyeagate = "agate", mossagate = "agate", blackopal = "opal",
  bluesapphire = "sapphire", blacksapphire = "sapphire", yellowsapphire = "sapphire", starsapphire = "sapphire",
  starruby = "ruby", fireopal = "opal", blackpearl = "pearl",
  jeweleddagger = "gem-dagger", brazier = "brass-brazier", glassbead = "crystal-bead", crystalbead = "crystal-bead",
};
local EMBLEMS = { emblem = true, holysymbolemblem = true, emblemholysymbol = true };
local CLASSES = {
  artificer = "tools", bard = "instrument", cleric = "holy", druid = "druid",
  paladin = "holy", ranger = "ranger", sorcerer = "arcane", warlock = "arcane", wizard = "arcane",
};

function versionFor(power)
  return DB.getValue(power, "spellcomponents.version", DB.getValue(power, "version", ""));
end

function getSpell(power)
  local source = DB.getValue(power, "spellcomponents.source", "");
  local _, linkRecord = DB.getValue(power, "sourcelink", "", "");
  if source == "" then
    local record = DB.getValue(power, "spellcomponents.record", "");
    if record == "" then record = linkRecord; end
    if not record or record == "" then record = DB.getPath(power); end
    source = ((record or ""):match("@(.+)$") or "");
  end
  local components = DB.getValue(power, "components", "");
  local hasCharacterRecord = DB.getPath(power):match("^charsheet%..-%.powers%.") ~= nil;
  return SpellComponentsRules.resolve(DB.getValue(power, "name", ""), components, versionFor(power),
    DB.getValue(power, "level", -1), source,
    (not hasCharacterRecord or components == "") and DB.getValue(power, "spellcomponents.version", "") ~= "");
end

function isSpell(power)
  return SpellComponentsRules.isSpell(DB.getValue(power, "name", ""), DB.getValue(power, "components", ""),
    DB.getValue(power, "level", -1));
end

function hasMaterial(power)
  local components = DB.getValue(power, "components", "");
  if components ~= "" then return SpellComponentsRules.material(components) ~= nil; end
  local spell = getSpell(power);
  return spell ~= nil and spell.hasM;
end

local function lower(value)
  return (tostring(value or ""):lower():match("^%s*(.-)%s*$"));
end

-- Base values in cp from the 5E equipment tables, for native variants with no cost.
local MELEE_WEAPONS = {
  club = 10, dagger = 200, greatclub = 20, handaxe = 500, javelin = 50,
  lighthammer = 200, mace = 500, quarterstaff = 20, sickle = 100, spear = 100,
  battleaxe = 1000, flail = 1000, glaive = 2000, greataxe = 3000, greatsword = 5000,
  halberd = 2000, lance = 1000, longsword = 1500, maul = 1000, morningstar = 1500,
  pike = 500, rapier = 2500, scimitar = 2500, shortsword = 1000, trident = 500,
  warpick = 500, warhammer = 1500, whip = 200,
};
local RANGED_WEAPONS = {
  crossbowlight = 2500, lightcrossbow = 2500, dart = 5, shortbow = 2500, sling = 10,
  blowgun = 1000, crossbowhand = 7500, handcrossbow = 7500, crossbowheavy = 5000,
  heavycrossbow = 5000, longbow = 5000, net = 100, musket = 50000, pistol = 25000,
};

local function weaponBase(item, name)
  for _, value in ipairs({ DB.getValue(item, "baseitem", ""), DB.getValue(item, "subtype", ""), name }) do
    local label = lower(value):gsub(",%s*%+%d+.*$", ""):gsub("%s+%+%d+.*$", "")
      :gsub("%s+of%s+.+$", ""):gsub("%s*%([^()]*%)%s*$", ""):gsub("%s*%[[^%]]+%]%s*$", "");
    local key = SpellComponentsRules.normalize(label);
    if MELEE_WEAPONS[key] then return "melee-weapon", MELEE_WEAPONS[key]; end
    if RANGED_WEAPONS[key] then return "ranged-weapon", RANGED_WEAPONS[key]; end
  end
end

local STANDARD_ROPE = {
  rope = true, ropehempen = true, ropesilk = true, hempenrope = true, silkrope = true,
  ropehemp = true, hemprope = true,
};
local LENGTH_UNITS = { feet = true, foot = true, ft = true, ["'"] = true };

local function splitRopeLength(label)
  local base, amount, unit = label:match("^(.-)(%d+%.?%d*)[%s%-]*([%a']+)%.?%s*$");
  if unit and LENGTH_UNITS[unit:lower()] then
    return base:gsub("[%s,%-]+$", ""), tonumber(amount);
  end
  return label;
end

local function ropeDetails(item, name)
  local stored = DB.getValue(item, "sc_ropefeet", 0);
  local asNamed = lower(name);
  if stored <= 0 and not asNamed:match("^rope%f[^%w]") and not asNamed:match("^hempen%s+rope%f[^%w]")
      and not asNamed:match("^hemp%s+rope%f[^%w]") and not asNamed:match("^silk%s+rope%f[^%w]") then return; end

  local feet;
  local base = name:gsub("%s*%(([^()]*)%)", function(label)
    local detail, length = splitRopeLength(label);
    if not length then return nil; end
    feet = length;
    return detail == "" and "" or (" (" .. detail .. ")");
  end);
  local outside, length = splitRopeLength(base);
  if length then base, feet = outside, length; end
  base = base:match("^%s*(.-)%s*$");
  if feet then return feet, base; end
  if stored > 0 then return stored, base; end
  if STANDARD_ROPE[SpellComponentsRules.normalize(base)] then return 50, base; end
end

local function materialBase(name)
  local base = name:gsub("%s*%-%>%s*.+$", ""):gsub("%s*→%s*.+$", "");
  local empty = base:match("^empty%s+") ~= nil or base:match("%s*%(empty%)%s*$") ~= nil;
  base = base:gsub("^empty%s+", ""):gsub("%s*%(empty%)%s*$", "");
  base = base:gsub("%s*%([%d,.]+%s*[cgsep]p%)%s*$", ""):gsub("%s*%([%d,.]+%s*gb%)%s*$", "");
  return SpellComponentsRules.normalize(base), empty;
end

local function kindFor(item, name, feet, materialName)
  local kind = DB.getValue(item, "sc_kind", "");
  local category = lower(DB.getValue(item, "type", "") .. " " .. DB.getValue(item, "subtype", ""));
  local properties = lower(DB.getValue(item, "properties", ""));
  if kind ~= "" then return kind; end
  if feet then return "rope"; end
  local compact = SpellComponentsRules.normalize(name);
  if COMMON_ITEMS[compact] then return COMMON_ITEMS[compact]; end
  if name:match("^component%s+pouch%f[^%w]") or name:match("^spell%s+component%s+pouch%f[^%w]") then
    return "component-pouch";
  end
  if compact:find("^holywater") then return "holy-water"; end
  if EMBLEMS[compact] or compact:find("^holysymbol") or category:find("holy symbol", 1, true)
      or properties:find("holy symbol", 1, true) then return "holy-symbol"; end
  if compact:find("^arcanefocus") or category:find("arcane focus", 1, true) then return "arcane-focus"; end
  if compact:find("^druidicfocus") or category:find("druidic focus", 1, true) then return "druidic-focus"; end
  if category:find("instrument") or properties:find("musical instrument", 1, true) then return "instrument-focus"; end
  if category:find("artisan") or category:find("thieves' tools", 1, true) then return "artisan-tools"; end
  local weapon = weaponBase(item, name);
  if category:find("weapon", 1, true) then
    local subtype = lower(DB.getValue(item, "subtype", ""));
    if weapon then return weapon; end
    if category:find("ranged", 1, true) then return "ranged-weapon"; end
    if category:find("melee", 1, true) then return "melee-weapon"; end
    if not name:match("^weapon[%s,]") and subtype ~= "any" and subtype ~= "any simple or martial" then return "weapon"; end
  elseif category == "" and weapon then
    return weapon;
  end
  if compact:find("^crystalball") or compact == "silvermirror" or compact == "holywaterfont" then return "scrying-focus"; end
  if name:match("^book of ") or name:match("^tome of ") or name:match("^manual of ") then return "book"; end
  local known = SpellComponentsData.kinds[materialName] or SpellComponentsData.containerAliases[materialName];
  if known then return known; end
  if compact:find("^whitepearl") then return "white-pearl"; end
  if compact:find("^blackonyx") then return "black-onyx"; end
  if compact:find("^platinumring") then return "platinum-ring"; end
  for _, gem in pairs(GEM_PATTERN) do
    if name:match("^" .. gem .. "$") or name:match("^" .. gem .. "%s*[%(%-%d]") then return gem; end
  end
  if category:find("gemstone") or lower(DB.getValue(item, "subtype", "")) == "gem" then return "gem"; end
  return "";
end

local function valueFor(item, name)
  local cp = DB.getValue(item, "sc_value", -1);
  if cp >= 0 then return cp; end
  local value = SpellComponentsRules.currencyValue(DB.getValue(item, "cost", ""));
  if value > 0 then return value; end
  value = SpellComponentsRules.currencyValue(name);
  if value > 0 then return value; end
  local _, baseValue = weaponBase(item, name);
  return baseValue or 0;
end

local function handsAtLocation(location)
  if location:find("%f[%w_]both[%s%-]+hands%f[^%w_]") then return 2; end
  if location:find("%f[%w_]hands?%f[^%w_]") then return 1; end
  return 0;
end

local function waistLocation(location)
  return location == "" or location == "belt" or location == "at belt"
    or location == "waist" or location == "at waist" or location == "around waist";
end

local BELT_SLOTS = {
  belt = true, waist = true, torso = true, belly = true, chest = true, hip = true, hips = true,
  shoulder = true, shoulders = true, body = true, worn = true,
};
local BELT_POSITION_PREFIXES = { at = true, on = true, around = true, across = true, over = true };

local function beltWornLocation(location)
  if waistLocation(location) then return true; end
  local prefix, slot = location:match("^(%a+)%s+(.+)$");
  if BELT_POSITION_PREFIXES[prefix] then location = slot:gsub("^the%s+", ""); end
  return BELT_SLOTS[location] == true;
end

local function accessThrough(item, parent, parentAccess, support)
  if item.emblem and parent.shield then
    if not parent.equippedShield then return 2, "Shield must be Equipped: " .. parent.name, nil, true; end
    if parentAccess ~= 0 or parent.identification == 0 then return 3, "Inaccessible shield: " .. parent.name, nil, true; end
    return item.carried == 2 and 0 or 1, "Mounted on " .. parent.name, nil, true;
  end
  if parentAccess == 3 then return 3, "Inaccessible: " .. parent.name; end
  local type = SpellComponentsRules.normalize(parent.name);
  local quick = parent.kind == "component-pouch";
  local extradimensional = type:find("bagofholding", 1, true) or type:find("handyhaversack", 1, true)
    or type:find("portablehole", 1, true);
  local label = parent.name;
  if parent.location ~= "" then label = label .. " / " .. parent.location; end
  if item.kind == "component-pouch" and parent.wearableBelt and parentAccess == 0 and beltWornLocation(parent.location) then
    return item.carried == 2 and 0 or 1, label;
  end
  local worn = waistLocation(parent.location) or (support and support.wearableBelt and beltWornLocation(support.location));
  if quick and parentAccess == 0 and worn then return item.carried == 2 and 0 or 1, label; end
  if quick and not worn and parentAccess == 0 then return 2, label .. " (pouch is not worn)"; end
  if extradimensional then return 2, label .. " (retrieval action)"; end
  if quick then return math.max(1, parentAccess), label; end
  return 2, label .. " (retrieval action)";
end

local function locationAccess(item, byName, visited)
  if visited[item.id] then return 3, "Container loop"; end
  if item.identification == 0 then return 3, "Unidentified item"; end
  if item.carried == 0 then return 3, "Not carried"; end
  if item.location == "" then
    if item.carried == 2 then return 0, "Equipped"; end
    return 1, "Carried, unequipped";
  end
  local containers = byName[item.location];
  local hands = not containers and handsAtLocation(item.location) or 0;
  if waistLocation(item.location) or (not containers and item.wearableBelt and beltWornLocation(item.location)) or hands > 0 then
    return item.carried == 2 and 0 or 1, item.location, hands;
  end
  if not containers then return 3, "Container location needs review: " .. item.location; end
  if #containers > 1 then
    -- FG records only the container name. Resolve material access through an available
    -- pouch, but require a distinct name to store one pouch inside another.
    if item.kind == "component-pouch" then return 3, "Container location needs review: " .. item.location; end
    for _, parent in ipairs(containers) do
      if parent.kind ~= "component-pouch" then return 3, "Container location needs review: " .. item.location; end
    end
  end
  local bestAccess, bestReason, bestHands, bestMounted, bestParent, bestParentAccess;
  visited[item.id] = true;
  for _, parent in ipairs(containers) do
    local access, _, _, _, support = locationAccess(parent, byName, visited);
    local available, reason, handSlots, mounted = accessThrough(item, parent, access, support);
    if not bestAccess or available < bestAccess or (available == bestAccess and
        (access < bestParentAccess or (access == bestParentAccess and parent.id < bestParent.id))) then
      bestAccess, bestReason, bestHands, bestMounted, bestParent = available, reason, handSlots, mounted, parent;
      bestParentAccess = access;
    end
  end
  visited[item.id] = nil;
  return bestAccess, bestReason, bestHands, bestMounted, bestParent;
end

local function locationTrail(row, byName, visited, nodes)
  if visited[row.id] then return "cycle"; end
  visited[row.id] = true;
  nodes[row.id] = true;
  local path = row.id .. "=" .. row.location;
  local parents = byName[row.location];
  if row.locationParent then
    for _, parent in ipairs(parents) do nodes[parent.id] = true; end
    path = path .. ">" .. locationTrail(row.locationParent, byName, visited, nodes);
  end
  return path;
end

local function wallet(char)
  local result = {};
  local paths = ItemManager.getCurrencyPaths("charsheet") or {};
  if #paths == 0 then paths = { "coins" }; end
  local field = ItemManager.getCurrencyNameField("charsheet") or "name";
  local seen = {};
  for _, path in ipairs(paths) do
    for _, node in ipairs(DB.getChildList(char, path)) do
      local id = DB.getPath(node);
      local denomination = lower(DB.getValue(node, field, ""));
      local count = DB.getValue(node, "amount", 0);
      if not seen[id] and COINS[denomination] and count >= 0 and count == math.floor(count) then
        local row = { id = id, node = node, amountField = "amount", denomination = denomination,
          kind = "coin-" .. denomination, value = COINS[denomination], count = count,
          name = denomination:upper(), access = 0, reason = "Currency ledger" };
        table.insert(result, row);
        seen[id] = true;
      end
    end
  end
  return result, paths[1], field;
end

local HANDHELD_FOCI = { ["arcane-focus"] = true, ["druidic-focus"] = true,
  ["instrument-focus"] = true, ["artisan-tools"] = true };

local function assignHands(row, locationHands)
  row.hands = 0;
  row.held = false;
  if row.carried ~= 2 or row.count < 1 then return; end
  if row.equippedShield then
    row.hands = 1;
    row.held = true;
    return;
  end
  if row.access ~= 0 then return; end
  if row.mountedOnShield then
    row.held = true;
    return;
  end

  local node = row.node;
  local kind = row.kind;
  local weapon = row.category == "weapon" or kind == "melee-weapon" or kind == "ranged-weapon"
    or kind == "gem-dagger" or kind == "weapon";
  local inHand = (locationHands or 0) > 0;
  if weapon and row.location ~= "" and not inHand then return; end

  local explicit = DB.getValue(node, "sc_hands", -1);
  if locationHands == 2 then
    row.hands = 2;
  elseif explicit >= 0 then
    row.hands = math.min(2, explicit);
  elseif inHand or (row.location == "" and (weapon or HANDHELD_FOCI[kind] or row.focus ~= "")) then
    local props = lower(DB.getValue(node, "properties", ""));
    row.hands = (props:find("two-handed", 1, true) or props:find("two handed", 1, true)) and 2 or 1;
  end
  row.held = row.hands > 0 or (kind == "holy-symbol" and not row.emblem
    and (row.location == "" or row.location == "belt" or row.location == "at belt"));
end

function describeItem(node)
  local name = DB.getValue(node, "name", "");
  local short = lower(name);
  local feet, ropeName = ropeDetails(node, name);
  local materialName, empty = materialBase(short);
  local row = {
    id = DB.getPath(node), node = node, name = name, key = DB.getValue(node, "sc_key", ""),
    kind = kindFor(node, short, feet, materialName), value = valueFor(node, name), ropeFeet = feet, ropeName = ropeName,
    normalName = SpellComponentsRules.normalize(name), materialName = materialName,
    focus = DB.getValue(node, "sc_focus", ""),
    forSpell = SpellComponentsRules.normalize(DB.getValue(node, "sc_for", "")),
  };
  if row.normalName == "sprigofmistletoe" or row.normalName == "druidicfocusmistletoe" then row.kinds = { mistletoe = true }; end
  if row.kind == "gem-dagger" then row.kinds = { ["melee-weapon"] = true, weapon = true }; end
  if row.normalName:match("^quarterstaff.*focus$") then
    row.kinds = row.kinds or {};
    if row.normalName:find("druidic", 1, true) then row.kinds["druidic-focus"] = true; end
    if row.normalName:find("arcane", 1, true) then row.kinds["arcane-focus"] = true; end
  end
  local assemblyName = SpellComponentsData.assemblyContainers[row.kind];
  if assemblyName then
    local storedAssembly = DB.getValue(node, "sc_assembled", -1);
    local catalogItem = SpellComponentsData.items[row.key];
    row.preassembled = not empty and (storedAssembly == 1 or (storedAssembly == -1
      and (materialName == assemblyName or catalogItem and catalogItem.kind == row.kind))) or false;
  end
  return row;
end

function matchesIngredient(row, ingredient)
  local name = SpellComponentsRules.normalize(ingredient);
  local aliases = SpellComponentsData.ingredientAliases[ingredient];
  return row.materialName == name or SpellComponentsRules.normalize(row.kind) == name
    or (aliases and aliases[row.materialName]) == true;
end

local function countContents(rows, byName)
  for _, row in ipairs(rows) do
    local parents = byName[row.location];
    local parent = parents and #parents == 1 and parents[1];
    local ingredients = parent and SpellComponentsData.reportContents[parent.kind];
    if ingredients and parent ~= row and parent.count > 0 and parent.identification ~= 0
        and row.identification ~= 0 and row.carried ~= 0 and row.count > 0 then
      for _, ingredient in ipairs(ingredients) do
        if matchesIngredient(row, ingredient) then
          parent.contents = parent.contents or {};
          parent.contents[ingredient] = (parent.contents[ingredient] or 0) + row.count;
          row.componentContainer = parent;
          if parent.preassembled == false then
            parent.locationNodes[row.id] = true;
            parent.locationTrail = parent.locationTrail .. "|" .. row.id;
          end
        end
      end
    end
  end
  for _, row in ipairs(rows) do
    if row.preassembled ~= nil then
      row.assembledCount = row.count;
      if not row.preassembled then
        for _, ingredient in ipairs(SpellComponentsData.reportContents[row.kind]) do
          row.assembledCount = math.min(row.assembledCount, row.contents and row.contents[ingredient] or 0);
        end
      end
    end
  end
end

function snapshot(char)
  local result = {};
  local byName = {};
  for _, node in ipairs(DB.getChildList(char, "inventorylist")) do
    local row = describeItem(node);
    local short = lower(row.name);
    row.amountField = "count";
    row.count = math.max(0, math.floor(DB.getValue(node, "count", 1)));
    row.carried = DB.getValue(node, "carried", 0);
    row.location = lower(DB.getValue(node, "location", ""));
    row.identification = DB.getValue(node, "isidentified", 1);
    row.category = lower(DB.getValue(node, "type", ""));
    row.wearableBelt = short:match("^belt%f[^%w]") ~= nil and not short:match("^belt%s+pouch%f[^%w]");
    row.shield = row.category == "shield" or lower(DB.getValue(node, "subtype", "")) == "shield" or row.normalName == "shield";
    row.equippedShield = row.shield and row.carried == 2 and row.count > 0;
    row.emblem = row.kind == "holy-symbol" and EMBLEMS[row.normalName] == true;

    if row.count > 0 then
      byName[short] = byName[short] or {};
      table.insert(byName[short], row);
    end
    table.insert(result, row);
  end
  for _, row in ipairs(result) do
    local access, reason, locationHands, mountedOnShield, parent = locationAccess(row, byName, {});
    row.access, row.reason, row.mountedOnShield, row.locationParent = access, reason, mountedOnShield, parent;
    assignHands(row, locationHands);
  end
  for _, row in ipairs(result) do
    row.locationNodes = {};
    row.locationTrail = locationTrail(row, byName, {}, row.locationNodes);
  end
  countContents(result, byName);
  local coins = wallet(char);
  for _, row in ipairs(coins) do table.insert(result, row); end
  return result;
end

function focusType(power, char)
  local setting = DB.getValue(power, "spellcomponents.focus", "");
  if setting ~= "" and setting ~= "auto" then return setting; end
  local group = SpellComponentsRules.normalize(DB.getValue(power, "group", ""));
  for class, focus in pairs(CLASSES) do
    if group == class or group:find("^spells" .. class) or group:find("^" .. class .. "spells") then
      return focus;
    end
  end
  local found;
  for _, node in ipairs(DB.getChildList(char, "classes")) do
    local class = SpellComponentsRules.normalize(DB.getValue(node, "name", ""));
    if CLASSES[class] then
      if found and found ~= CLASSES[class] then return "unknown"; end
      found = CLASSES[class];
    end
  end
  return found or "unknown";
end

function changePlan(char, cost)
  local rows, path, field = wallet(char);
  table.sort(rows, function(a, b)
    if a.value == b.value then return a.id < b.id; end
    return a.value > b.value;
  end);
  local remaining, debit = cost, {};
  for _, row in ipairs(rows) do
    local count = math.min(row.count, math.floor(remaining / row.value));
    if count > 0 then
      debit[row.id] = count;
      remaining = remaining - count * row.value;
    end
  end
  local change = 0;
  if remaining > 0 then
    local larger;
    for _, row in ipairs(rows) do
      if row.value >= remaining and row.count > (debit[row.id] or 0) then larger = row; end
    end
    if not larger then return nil, "Insufficient standard coinage."; end
    debit[larger.id] = (debit[larger.id] or 0) + 1;
    change = larger.value - remaining;
  end
  local credit = {};
  for _, denomination in ipairs({ "gp", "sp", "cp" }) do
    local number = math.floor(change / COINS[denomination]);
    if number > 0 then
      credit[denomination] = number;
      change = change - number * COINS[denomination];
    end
  end
  return { rows = rows, debit = debit, credit = credit, path = path, nameField = field };
end

function pay(char, plan, txn)
  local first = {};
  for _, row in ipairs(plan.rows) do
    first[row.denomination] = first[row.denomination] or row.node;
    local debit = plan.debit[row.id] or 0;
    if debit > 0 then txn.set(row.node, "amount", "number", row.count - debit); end
  end
  for denomination, amount in pairs(plan.credit) do
    local node = first[denomination];
    if not node then
      node = txn.create(DB.createChild(char, plan.path));
      txn.set(node, plan.nameField, "string", denomination);
    end
    txn.set(node, "amount", "number", DB.getValue(node, "amount", 0) + amount);
  end
end

local CORE_TREASURE = { WOTC50DMG = true, ["DD Dungeon Masters Guide"] = true,
  ["DD Dungeon Masters Guide - Players"] = true };

function findStockRecord(data)
  if not data.native then return nil; end
  local best;
  for _, mapping in ipairs(RecordDataManager.getDataPaths("item")) do
    for _, node in ipairs(DB.getChildrenGlobal(mapping)) do
      if CORE_TREASURE[DB.getModule(node) or ""] then
        local row = describeItem(node);
        if row.kind == data.kind and row.value == data.value and (not best or row.id < best.id) then best = row; end
      end
    end
  end
  return best and best.node;
end

function addItem(char, key, amount, txn, native)
  local data = SpellComponentsData.items[key];
  assert(data, "Catalog record is unavailable.");
  for _, row in ipairs(DB.getChildList(char, "inventorylist")) do
    if DB.getValue(row, "sc_key", "") == key and DB.getValue(row, "carried", 0) == 1
        and DB.getValue(row, "location", "") == "" then
      txn.set(row, "count", "number", DB.getValue(row, "count", 1) + amount);
      return;
    end
  end
  local row = txn.create(DB.createChild(char, "inventorylist"));
  if native then
    DB.copyNode(native, row);
    txn.set(row, "sc_key", "string", key);
    txn.set(row, "count", "number", amount);
    txn.set(row, "carried", "number", 1);
    txn.set(row, "isidentified", "number", 1);
    return;
  end
  local module = DB.findNode("item.sc_" .. key .. "@" .. SpellComponentsData.moduleName);
  if module then DB.copyNode(module, row); end
  for field, value in pairs({ name = data.name, subtype = data.subtype, cost = SpellComponentsRules.money(data.price),
      sc_key = key, sc_kind = data.kind, type = data.type }) do
    txn.set(row, field, "string", value);
  end
  for field, value in pairs({ count = amount, weight = data.weight, sc_value = data.value, carried = 1,
      isidentified = 1, locked = 1 }) do
    txn.set(row, field, "number", value);
  end
end

function addOriginal(char, original, amount, txn)
  local node = txn.create(DB.createChild(char, "inventorylist"));
  DB.copyNode(original, node);
  txn.set(node, "count", "number", amount);
  txn.set(node, "carried", "number", 1);
  txn.set(node, "location", "string", "");
  txn.set(node, "isidentified", "number", 1);
end
