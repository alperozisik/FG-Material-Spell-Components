local HISTORY_PATH = "spellcomponentsledger.consumption";
local LINK_PATH = "spellcomponentschat";
local ROPE_LENGTH = 25;
local ROPE_FIELDS = { name = "string", sc_ropefeet = "number", sc_value = "number", cost = "string", weight = "number" };
local COMPARABLE_FIELDS = { "name", "type", "subtype", "rarity", "cost", "weight", "properties", "description", "sc_key", "sc_kind", "sc_value", "sc_ropefeet" };

local function matchStock(a, b)
  if not a or not b then return false; end
  for _, field in ipairs(COMPARABLE_FIELDS) do
    if DB.getValue(a, field, "") ~= DB.getValue(b, field, "") then return false; end
  end
  return true;
end

local function stockCount(node)
  return DB.getValue(node, "count", 1);
end

local function deduct(txn, node, count, backup)
  local remaining = stockCount(node) - count;
  assert(remaining >= 0, "Inventory quantity changed before commit");
  if remaining == 0 then txn.delete(node, backup);
  else txn.set(node, "count", "number", remaining); end
end

local function ropeData(row, length)
  local proportion = length / row.ropeFeet;
  return string.format("%s (%s feet)", row.ropeName or row.name, tostring(length)), math.floor(row.value * proportion),
    DB.getValue(row.node, "weight", 0) * proportion;
end

local function ropePiece(txn, item, node, length)
  local name, copper, weight = ropeData(item.row, length);
  txn.set(node, "name", "string", name);
  txn.set(node, "sc_ropefeet", "number", length);
  txn.set(node, "sc_value", "number", copper);
  txn.set(node, "cost", "string", SpellComponentsRules.money(copper));
  txn.set(node, "weight", "number", weight);
  txn.set(node, "count", "number", item.qty);
end

local function openReceipt(txn, char, actor, spell, owner)
  local receipt = txn.create(DB.createNode(HISTORY_PATH));
  txn.set(receipt, "character", "string", DB.getPath(char));
  txn.set(receipt, "actor", "string", actor);
  txn.set(receipt, "spell", "string", spell);
  txn.set(receipt, "owner", "string", owner or "");
  return DB.createChild(receipt, "items");
end

local function removeItem(txn, char, history, item)
  local row = item.row;
  local change = txn.create(history);
  local source = txn.create(change, row.node);
  txn.set(change, "source", "string", DB.getName(source));
  txn.set(change, "inventoryid", "string", DB.getName(row.node));
  txn.set(change, "quantity", "number", item.qty);

  if item.rope and row.ropeFeet > ROPE_LENGTH then
    local consumed = txn.create(change, source);
    ropePiece(txn, item, consumed, ROPE_LENGTH);
    local inPlace = stockCount(row.node) == item.qty;
    local remainder = row.node;
    if not inPlace then remainder = txn.create(DB.createChild(char, "inventorylist"), source); end
    ropePiece(txn, item, remainder, row.ropeFeet - ROPE_LENGTH);
    local tailBackup = txn.create(change, remainder);
    txn.set(change, "remainder", "string", DB.getName(remainder));
    txn.set(change, "tail", "string", DB.getName(tailBackup));
    txn.set(change, "cut", "string", DB.getName(consumed));
    if inPlace then return; end
  end
  deduct(txn, row.node, item.qty, source);
end

local function nameAndValue(item)
  local row = item.row;
  if item.rope then return ropeData(row, ROPE_LENGTH); end
  return row.name, row.value, DB.getValue(row.node, "weight", 0);
end

local function addLink(txn, links, item, name, copper, weight)
  local row = item.row;
  local category = DB.getValue(row.node, "type", "");
  local subtype = DB.getValue(row.node, "subtype", "");
  local key = table.concat({ name, copper, weight, category, subtype, DB.getValue(row.node, "properties", "") }, "|");
  if not links[key] then
    local record = txn.create(DB.createNode(LINK_PATH));
    txn.set(record, "name", "string", name);
    txn.set(record, "type", "string", category);
    txn.set(record, "subtype", "string", subtype);
    txn.set(record, "cost", "string", SpellComponentsRules.money(copper));
    txn.set(record, "weight", "number", weight);
    txn.set(record, "count", "number", 1);
    txn.set(record, "locked", "number", 1);
    if item.rope then txn.set(record, "sc_ropefeet", "number", ROPE_LENGTH); end
    txn.set(record, "sc_value", "number", copper);
    links[key] = { record = record, name = name, copper = copper, count = 0 };
    table.insert(links, links[key]);
  end
  links[key].count = links[key].count + item.qty;
end

local function join(list)
  if #list < 2 then return list[1] or ""; end
  return table.concat(list, ", ", 1, #list - 1) .. " and " .. list[#list];
end

local function describeItem(name, copper, quantity)
  local label = quantity > 1 and (quantity .. " × " .. name) or name;
  if copper > 0 and SpellComponentsRules.currencyValue(name) == 0 then
    label = label .. " (" .. SpellComponentsRules.money(copper) .. (quantity > 1 and " each)" or ")");
  end
  return label;
end

local function addClause(group, item, name, copper)
  local list = item.consume and group.consumed or (item.delayed and group.delayed or group.reusable);
  table.insert(list, describeItem(name, item.consume and copper or 0, item.qty));
  if item.consume then group.spent = group.spent + item.qty * copper; end
end

local function summary(actor, spell, groups, removed)
  local clauses = {};
  for _, group in ipairs(groups) do
    local suffix = " for the " .. group.name .. " requirement";
    if #group.reusable > 0 then table.insert(clauses, "using " .. join(group.reusable) .. suffix); end
    if #group.delayed > 0 then table.insert(clauses, "setting aside " .. join(group.delayed) .. suffix); end
    if #group.consumed > 0 then
      local clause = "consuming " .. join(group.consumed) .. suffix;
      if group.minimum > 0 and group.spent > group.minimum then
        clause = clause .. string.format(" (%s above the %s minimum)",
          SpellComponentsRules.money(group.spent - group.minimum), SpellComponentsRules.money(group.minimum));
      end
      table.insert(clauses, clause);
    end
  end
  local text = actor .. " cast " .. spell .. ", " .. join(clauses) .. ".";
  if not removed then text = text .. " Inventory removal was disabled."; end
  return text;
end

function apply(txn, char, power, items, context, request)
  if #items == 0 then return nil; end
  local actor = DB.getValue(char, "name", "The caster");
  local spell = DB.getValue(power, "name", "the spell");
  local groups, links, hadConsumption, history = {}, {}, false, nil;
  local remove = request.removeConsumed ~= false;
  table.sort(items, function(a, b)
    if a.group ~= b.group then return a.group < b.group; end
    return a.row.id < b.row.id;
  end);
  for _, item in ipairs(items) do
    local term = item.term;
    local group = groups[item.group];
    if not group then
      local count, copper = SpellComponentsSelection.termAmounts(term, context.units);
      local minimum = term.flags:find("p", 1, true) and copper or copper * count;
      local name = term.label or (item.rope and "25 feet of rope" or term.kind:gsub("%-", " "));
      group = { name = name:gsub("^an? ", ""), minimum = minimum, spent = 0, reusable = {}, delayed = {}, consumed = {} };
      groups[item.group] = group;
    end
    local name, copper, weight = nameAndValue(item);
    addClause(group, item, name, copper);
    if item.consume then
      hadConsumption = true;
      addLink(txn, links, item, name, copper, weight);
      if remove then
        history = history or openReceipt(txn, char, actor, spell, request.owner);
        removeItem(txn, char, history, item);
      end
    elseif item.delayed then
      local entry = txn.create(DB.createChild(char, "spellcomponents.delayed"));
      txn.set(entry, "power", "string", DB.getName(power));
      txn.set(entry, "item", "string", DB.getName(item.row.node));
      txn.set(entry, "label", "string", item.row.name);
      txn.set(entry, "amount", "number", item.qty);
      txn.set(entry, "keep", "number", remove and 0 or 1);
      txn.set(entry, "done", "number", 0);
    end
  end
  return { text = summary(actor, spell, groups, remove or not hadConsumption), links = links, replacesCast = true };
end

function applyDelayed(txn, char, power, row, count, remove, owner)
  local actor = DB.getValue(char, "name", "The caster");
  local spell = DB.getValue(power, "name", "the spell");
  local item = { row = row, qty = count };
  local links = {};
  local name, copper, weight = nameAndValue(item);
  addLink(txn, links, item, name, copper, weight);
  if remove then removeItem(txn, char, openReceipt(txn, char, actor, spell, owner), item); end
  local text = actor .. " consumed " .. describeItem(name, copper, count) .. " for " .. spell .. ".";
  if not remove then text = text .. " Inventory removal was disabled."; end
  return { text = text, links = links };
end

function publish(report)
  if not report then return; end
  Comm.deliverChatMessage({ font = "systemfont", text = report.text });
  for _, link in ipairs(report.links) do
    DB.setPublic(link.record, true);
    Comm.deliverChatMessage({
      font = "systemfont",
      text = "Consumed: " .. describeItem(link.name, link.copper, link.count),
      shortcuts = { { class = "item", recordname = DB.getPath(link.record), description = link.name } },
    });
  end
end

function lastReceipt(owner)
  local last, sequence;
  for _, entry in ipairs(DB.getChildList(HISTORY_PATH)) do
    if DB.getValue(entry, "restored", 0) == 0 and (not owner or DB.getValue(entry, "owner", "") == owner) then
      local number = tonumber(DB.getName(entry):match("^id%-(%d+)$")) or 0;
      if not sequence or number > sequence then last, sequence = entry, number; end
    end
  end
  return last;
end

local function isEmptyInventoryRow(node)
  if not node then return true; end
  -- A linked player sheet can recreate the carry and attunement defaults after deletion.
  for _, field in ipairs(DB.getChildList(node)) do
    local name = DB.getName(field);
    if name ~= "carried" and name ~= "attune" then return false; end
  end
  return true;
end

local function replaceStock(txn, inventory, id, snapshot, count)
  if count == 0 then return; end
  local original = id and DB.getChild(inventory, id);
  if matchStock(original, snapshot)
      and DB.getValue(original, "location", "") == DB.getValue(snapshot, "location", "")
      and DB.getValue(original, "carried", 0) == DB.getValue(snapshot, "carried", 0) then
    txn.set(original, "count", "number", stockCount(original) + count);
  else
    local node;
    if id and isEmptyInventoryRow(original) then
      node = txn.restoreInventoryItem(inventory, id, snapshot);
    else
      node = txn.create(inventory, snapshot);
    end
    txn.set(node, "count", "number", count);
  end
end

local function restoreCut(txn, inventory, change, id, source, cutName, count)
  local remainderId = DB.getValue(change, "remainder", "");
  local remainder = DB.getChild(inventory, remainderId);
  local tail = DB.getChild(change, DB.getValue(change, "tail", ""));
  local reclaim = 0;
  if matchStock(remainder, tail) then
    local remaining = stockCount(remainder);
    if remainderId == id and remaining == count then
      -- A shortened inventory row can be restored without touching its current equipment or location.
      for field, kind in pairs(ROPE_FIELDS) do
        local value = DB.getValue(source, field, nil);
        if value == nil then txn.unset(remainder, field, kind);
        else txn.set(remainder, field, kind, value); end
      end
      return;
    end
    reclaim = math.min(count, remaining);
    if reclaim > 0 then deduct(txn, remainder, reclaim, txn.create(change, remainder)); end
  end
  local cut = assert(DB.getChild(change, cutName), "Missing rope snapshot");
  replaceStock(txn, inventory, id, source, reclaim);
  replaceStock(txn, inventory, nil, cut, count - reclaim);
end

function restore(txn, char, receipt)
  local inventory = DB.createChild(char, "inventorylist");
  local restored = 0;
  for _, change in ipairs(DB.getChildList(receipt, "items")) do
    local count = DB.getValue(change, "quantity", 0);
    local source = assert(DB.getChild(change, DB.getValue(change, "source", "")), "Missing consumption snapshot");
    local id = DB.getValue(change, "inventoryid", "");
    if id == "" then id = nil; end;
    local cutName = DB.getValue(change, "cut", "");
    if cutName ~= "" then
      restoreCut(txn, inventory, change, id, source, cutName, count);
    else
      replaceStock(txn, inventory, id, source, count);
    end
    restored = restored + count;
  end
  txn.set(receipt, "restored", "number", 1);
  return string.format("Restored %d × materials for %s (%s).", restored,
    DB.getValue(receipt, "actor", "the caster"), DB.getValue(receipt, "spell", "the spell"));
end
