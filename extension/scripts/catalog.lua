local LEGACY_MODULE_CATEGORIES = {
  ["Spell Components"] = true,
  ["Material Spell Components"] = true,
};

local function updateModuleCategory(module)
  if module ~= SpellComponentsData.moduleName then return; end
  -- Campaign overrides can retain the category from the old module.
  for _, node in ipairs(DB.getChildrenGlobal("item")) do
    if DB.getModule(node) == module and LEGACY_MODULE_CATEGORIES[DB.getCategory(node)]
        and SpellComponentsData.items[DB.getValue(node, "sc_key", "")] then
      DB.setCategory(DB.getPath(node), "Material Components");
    end
  end
end

function onTabletopInit()
  if not Session.IsHost then return; end
  Module.addEventHandler("onModuleLoad", updateModuleCategory);
  updateModuleCategory(SpellComponentsData.moduleName);
end

function loadedItems()
  local seen, items, native = {}, {}, {};
  for _, mapping in ipairs(RecordDataManager.getDataPaths("item")) do
    for _, node in ipairs(DB.getChildrenGlobal(mapping)) do
      local path = DB.getPath(node);
      if not seen[path] then
        seen[path] = true;
        local row = SpellComponentsInventory.describeItem(node);
        if row.name ~= "" and (Session.IsHost or DB.getValue(node, "isidentified", 1) ~= 0) then
          row.module = DB.getModule(node) or "";
          local info = row.module ~= "" and Module.getModuleInfo(row.module);
          row.source = info and info.displayname or row.module;
          row.signature = row.kind .. "|" .. row.value .. "|" .. row.normalName;
          if row.kind ~= "" and row.value > 0 and row.key == "" and row.kind ~= "melee-weapon" and row.kind ~= "ranged-weapon" then
            native[row.kind .. "|" .. row.value] = true;
          end
          table.insert(items, row);
        end
      end
    end
  end
  return items, native;
end

local function price(row)
  if DB.getValue(row.node, "isidentified", 1) == 0 then return nil; end
  local data = SpellComponentsData.items[row.key];
  if data and row.module == SpellComponentsData.moduleName then return data.price, row.key; end

  local cost = DB.getValue(row.node, "cost", ""):lower();
  local amount = 0;
  if cost:match("^%s*[%d,.]+%s*[cgsep]p%s*$") then amount = SpellComponentsRules.currencyValue(cost); end
  if DB.getValue(row.node, "type", "") == "Treasure" then
    for key, stock in pairs(SpellComponentsData.items) do
      if stock.type == "Treasure" and stock.kind == row.kind and stock.value == row.value then
        if amount == 0 then amount = stock.price; end
        return amount, key;
      end
    end
  end
  if amount > 0 then return amount; end
end

local GENERIC_WEAPONS = { weapon = true, ["melee-weapon"] = true, ["ranged-weapon"] = true };

function loadedSpells()
  local seen, spells = {}, {};
  for _, mapping in ipairs(RecordDataManager.getDataPaths("spell")) do
    for _, node in ipairs(DB.getChildrenGlobal(mapping)) do
      local path = DB.getPath(node);
      if not seen[path] then
        seen[path] = true;
        local name = DB.getValue(node, "name", "");
        local recipe = name ~= "" and SpellComponentsInventory.getSpell(node);
        if recipe then
          local module = DB.getModule(node) or "";
          local info = module ~= "" and Module.getModuleInfo(module);
          table.insert(spells, { name = name, recipe = recipe, path = path, source = info and info.displayname or module,
            class = RecordDataManager.getRecordTypeDisplayClass("spell", node) });
        end
      end
    end
  end
  return spells;
end

local function spellRequirements(spells)
  local editions, entries, seen = {}, {}, {};
  table.sort(spells, function(a, b) return a.path < b.path; end);
  for _, spell in ipairs(spells) do
    local recipe = spell.recipe;
    local key = SpellComponentsRules.normalize(recipe.name);
    local identity = key .. "|" .. recipe.version;
    editions[key] = editions[key] or {};
    editions[key][recipe.version] = true;
    if not seen[identity] then
      seen[identity] = true;
      for _, group in ipairs(recipe.terms) do
        for _, term in ipairs(group) do
          if not GENERIC_WEAPONS[term.kind] then table.insert(entries, { spell = spell, term = term, identity = identity, key = key }); end
        end
      end
      for _, kind in ipairs(recipe.catalogMaterials or {}) do
        if not GENERIC_WEAPONS[kind] then
          table.insert(entries, { spell = spell, term = { kind = kind, cp = 0, flags = "", qty = 1 }, identity = identity, key = key });
        end
      end
    end
  end
  return entries, editions;
end

local function compatible(term, row)
  if term.kind == "rope" and (row.ropeFeet or 0) < 25 then return false; end
  if not SpellComponentsRules.compatible(term, row) then return false; end
  if term.flags:find("p", 1, true) then return row.value > 0; end
  return row.value >= term.cp;
end

function build(records, signatures, spells)
  local items, native = records, signatures;
  if not items then items, native = loadedItems(); end
  local requirements, editions = spellRequirements(spells or loadedSpells());
  local result, seen = {}, {};
  table.sort(items, function(a, b)
    if a.key ~= b.key and (a.key == "" or b.key == "") then return a.key == ""; end
    return a.id < b.id;
  end);
  for _, row in ipairs(items) do
    if row.kind ~= "" and not (row.key ~= "" and native[row.kind .. "|" .. row.value]) then
      for _, entry in ipairs(requirements) do
        local signature = row.signature .. "|" .. entry.identity;
        if not seen[signature] and compatible(entry.term, row) then
          seen[signature] = true;
          local spell = entry.spell;
          local variants = editions[entry.key];
          local label = spell.name;
          if variants["2014"] and variants["2024"] and spell.recipe.version ~= "" then
            label = label .. " (" .. spell.recipe.version .. ")";
          end
          local weight = DB.getValue(row.node, "weight", -1);
          table.insert(result, { name = row.name, spell = label, path = row.id, source = row.source,
            spellPath = spell.path, spellClass = spell.class, spellSource = spell.source,
            price = price(row), weight = weight >= 0 and weight or nil });
        end
      end
    end
  end
  table.sort(result, function(a, b)
    local before = SpellComponentsTable.comesBefore(a.name, b.name);
    if before ~= nil then return before; end
    before = SpellComponentsTable.comesBefore(a.spell, b.spell);
    if before ~= nil then return before; end
    if a.path ~= b.path then return a.path < b.path; end
    return a.spellPath < b.spellPath;
  end);
  return result;
end

function gpText(value)
  if value == nil then return "—"; end
  return (string.format("%.2f", value / 100):gsub("0+$", ""):gsub("[.,]$", ""):gsub(",", "."));
end

function weightText(value)
  return value == nil and "—" or tostring(value);
end

local function quantity(ctx, group, row)
  local best;
  for _, term in ipairs(group) do
    local match, _, problem = SpellComponentsSelection.materialMatch(ctx, term, row);
    if match and not problem then
      local count, value = SpellComponentsSelection.termAmounts(term, ctx.units);
      if term.flags:find("p", 1, true) then count = math.max(1, math.ceil(value / row.value)); end
      best = math.min(best or count, count);
    end
  end
  return best;
end

function shopping(power, char, units, items)
  local ctx = SpellComponentsSelection.build(power, char, { units = units, ignoreAll = true });
  local result = { problem = ctx.problem, variable = ctx.variable, groups = {}, offers = {} };
  if ctx.problem or #ctx.groups == 0 then return result; end
  local picks = SpellComponentsSelection.autoSelect(ctx);
  items = items or loadedItems();
  for index, group in ipairs(ctx.groups) do
    local requirement = { label = ctx.candidates[index].label, owned = SpellComponentsSelection.validGroup(ctx, index, picks[index]), count = 0 };
    result.groups[index] = requirement;
    local choices, seen = {}, {};
    for _, row in ipairs(items) do
      local count = quantity(ctx, group, row);
      if count then
        local unitPrice, key = price(row);
        table.insert(choices, {
          name = row.name, path = row.id, source = row.source, group = index, price = unitPrice, stockKey = key,
          spell = ctx.spell.name .. " (" .. ctx.spell.version .. ")", quantity = count,
          native = row.module ~= SpellComponentsData.moduleName, signature = row.signature .. "|" .. tostring(unitPrice),
          requirement = requirement.label,
        });
      end
    end
    table.sort(choices, function(a, b)
      if (a.price ~= nil) ~= (b.price ~= nil) then return a.price ~= nil; end
      local aTotal, bTotal = (a.price or 0) * a.quantity, (b.price or 0) * b.quantity;
      if aTotal ~= bTotal then return aTotal < bTotal; end
      if a.native ~= b.native then return a.native; end
      if a.name ~= b.name then return a.name:lower() < b.name:lower(); end
      return a.path < b.path;
    end);
    for _, offer in ipairs(choices) do
      if not seen[offer.signature] then
        seen[offer.signature] = true;
        requirement.count = requirement.count + 1;
        table.insert(result.offers, offer);
      end
    end
  end
  return result;
end

function priceText(price)
  return price and SpellComponentsRules.money(price) or "Ask GM";
end

function filterRows(entries, query, group, column, descending)
  local words = SpellComponentsTable.terms(query);
  local result = {};
  for index, entry in ipairs(entries) do
    if not group or group == entry.group then
      local fields = { entry.name, entry.spell, entry.source };
      if entry.group then
        table.insert(fields, entry.group .. ". " .. entry.requirement);
        table.insert(fields, priceText(entry.price));
      else
        local priceLabel, weightLabel = gpText(entry.price), weightText(entry.weight);
        table.insert(fields, priceLabel .. " gp");
        table.insert(fields, weightLabel .. " lb");
        table.insert(fields, entry.spellSource or "");
      end
      if SpellComponentsTable.matches(words, fields) then table.insert(result, { entry = entry, index = index }); end
    end
  end
  if column then
    table.sort(result, function(a, b)
      local before = SpellComponentsTable.comesBefore(a.entry[column], b.entry[column], descending);
      if before ~= nil then return before; end
      return a.index < b.index;
    end);
  end
  for index, row in ipairs(result) do result[index] = row.entry; end
  return result;
end

function purchaseOffer(power, char, request)
  if not SpellComponentsInventory.isSpell(power) then return nil, "This record is not a spell."; end
  local node = DB.findNode(request.record);
  if not node then return nil, "The original item is no longer loaded."; end
  local module = DB.getModule(node) or "";
  if request.remote then
    local info = module ~= "" and Module.getModuleInfo(module);
    local allowed = info and (info.permission == "allow" or info.permission == "autoload");
    if (module ~= "" and not allowed) or (module == "" and not DB.isPublic(node)) then
      return nil, "The GM has not shared this item.";
    end
  end
  local parent = DB.getParent(node);
  local source = parent and DB.getPath(parent):match("^[^@]+");
  local isItem = false;
  for _, mapping in ipairs(RecordDataManager.getDataPaths("item")) do
    if mapping == source then isItem = true; break; end
  end
  if not isItem or DB.getValue(node, "isidentified", 1) == 0 then return nil, "This item is unavailable."; end
  local row = SpellComponentsInventory.describeItem(node);
  row.module = module;
  local ctx = SpellComponentsSelection.build(power, char, { units = request.units, ignoreAll = true });
  for _, group in ipairs(ctx.groups) do
    if quantity(ctx, group, row) then
      local unitPrice, key = price(row);
      if not unitPrice then return nil, "Ask the GM for a price for this item."; end
      if unitPrice ~= request.unitPrice then return nil, "The price changed. Refresh the catalogue."; end
      return { item = row, price = unitPrice, key = key };
    end
  end
  return nil, "This item does not meet the selected spell's material requirements.";
end

function open()
  return Interface.openWindow("material_components_catalog", "");
end

function openShop(char, power)
  local picker = Interface.openWindow("material_components_spell_shop", "");
  if picker then picker.selectSpell(char, power); end
end
