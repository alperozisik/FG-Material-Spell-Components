local function hasFlag(term, flag)
  return term.flags:find(flag, 1, true) ~= nil;
end

-- A large piece can cover its own cast. Smaller pieces have to be
-- partitioned between casts, so their total value alone can overstate stock.
local function pooledCapacity(stacks, minimum)
  local singles, byValue = 0, {};
  for _, row in ipairs(stacks) do
    if row.value >= minimum then singles = singles + row.count;
    elseif row.value > 0 then byValue[row.value] = (byValue[row.value] or 0) + row.count; end
  end
  local values, counts = {}, {};
  for value in pairs(byValue) do table.insert(values, value); end
  table.sort(values, function(a, b) return a > b; end);
  for index, value in ipairs(values) do counts[index] = byValue[value]; end
  local remainingSteps, memo = 4000, {};

  local function search(depth)
    local first, total, lower = nil, 0, 0;
    for index, value in ipairs(values) do
      if counts[index] > 0 then first = first or index; end
      total = total + value * counts[index];
      lower = lower + math.floor(counts[index] / math.ceil(minimum / value));
    end
    local upper = math.floor(total / minimum);
    if lower == upper or upper == 1 then return upper, true; end
    if depth > 80 or #values > 24 or remainingSteps <= 0 then return lower, false; end
    local key = table.concat(counts, ",");
    if memo[key] then return memo[key], true; end

    local best, exact = lower, true;
    local function fill(index, needed)
      if best == upper then return; end
      if remainingSteps <= 0 then exact = false; return; end
      remainingSteps = remainingSteps - 1;
      if needed <= 0 then
        local count, proven = search(depth + 1);
        best = math.max(best, 1 + count);
        exact = exact and proven;
      elseif index <= #values then
        local value = values[index];
        local before = counts[index];
        for take = math.min(before, math.ceil(needed / value)), 0, -1 do
          counts[index] = before - take;
          fill(index + 1, needed - take * value);
          if best == upper then break; end
          if remainingSteps <= 0 then exact = false; break; end
        end
        counts[index] = before;
      end
    end
    counts[first] = counts[first] - 1;
    fill(first, minimum - values[first]);
    counts[first] = counts[first] + 1;
    exact = exact or best == upper;
    if exact then memo[key] = best; end
    return best, exact;
  end

  local count, exact = search(0);
  return singles + count, exact;
end

local function capacity(ctx, term, owned)
  local required, minimum = SpellComponentsSelection.termAmounts(term, ctx.units);
  local stock = { count = 0, value = 0, readyCount = 0, readyValue = 0 };
  local rope = 0;
  local pooled = hasFlag(term, "p");
  local function enough(count, value)
    if pooled then return count > 0 and value >= minimum; end
    return count >= required;
  end
  for _, row in ipairs(owned) do
    stock.count = stock.count + row.count;
    stock.value = stock.value + row.count * row.value;
    local assembled = row.assembledCount or row.count;
    if row.access == 0 then
      stock.readyCount = stock.readyCount + assembled;
      stock.readyValue = stock.readyValue + assembled * row.value;
    end
    if row.access ~= 0 or assembled < row.count then
      local reason = assembled < row.count and "needs assembly" or row.reason;
      stock.blocked = stock.blocked or (row.name .. " (" .. reason .. ")");
    end
    if term.kind == "rope" then rope = rope + row.count * math.floor(row.ropeFeet / 25); end
  end
  stock.pooled = pooled;
  if not enough(stock.count, stock.value) then stock.status = "missing"; return 0, true, stock; end
  stock.status = enough(stock.readyCount, stock.readyValue) and "ready" or "stored";

  local consumed = hasFlag(term, "c") or hasFlag(term, "d");
  if not consumed then return math.huge, true, stock; end
  if pooled and minimum > 0 then
    local casts, exact = pooledCapacity(owned, minimum);
    return casts, exact, stock;
  end
  return math.floor((term.kind == "rope" and rope or stock.count) / required), true, stock;
end

local function referenceFor(ctx, term, records, owned)
  if SpellComponentsData.assemblyContainers[term.kind] and owned[1] then return owned[1]; end
  local best, score;
  for _, row in ipairs(records) do
    local match, shared, problem = SpellComponentsSelection.materialMatch(ctx, term, row);
    if match and not problem then
      local _, minimum = SpellComponentsSelection.termAmounts(term, ctx.units);
      local needed = hasFlag(term, "p") and math.max(1, math.ceil(minimum / row.value)) or 1;
      local offer = { shared = shared and 1 or 0, total = row.value * needed, units = needed, id = row.id };
      if not score or offer.shared < score.shared
          or (offer.shared == score.shared and (offer.total < score.total
          or (offer.total == score.total and (offer.units < score.units
          or (offer.units == score.units and offer.id < score.id))))) then
        best, score = row, offer;
      end
    end
  end
  if best then return best; end

  local module = SpellComponentsData.moduleName;
  local path = "reference.componentitems." .. term.kind:gsub("%-", "_") .. "@" .. module;
  local node = DB.findNode(path);
  if node then return SpellComponentsInventory.describeItem(node); end
  return owned[1];
end

local function referenceHint(reference)
  return reference and ("Item reference: " .. reference.name .. ". Drag to Inventory.")
    or "Load an item source with the matching equipment to get a reference.";
end

local function ingredientReport(ctx, term, ingredient, records)
  local count, ready, implicit, owned = 0, 0, 0, nil;
  local assembly = SpellComponentsData.assemblyContainers[term.kind];
  local heading = SpellComponentsSelection.termText(term, ctx.units);
  local _, minimum = SpellComponentsSelection.termAmounts(term, ctx.units);
  for _, row in ipairs(ctx.inventory) do
    if row.identification ~= 0 and row.count > 0 then
      if SpellComponentsInventory.matchesIngredient(row, ingredient) then
        count = count + row.count;
        owned = owned or row;
        local container = row.componentContainer;
        local inComponent = container and container.kind == term.kind;
        if (inComponent and container.access == 0 and container.value >= minimum) or (not assembly and row.access == 0) then
          ready = ready + row.count;
        end
      elseif row.kind == term.kind and (not assembly or row.preassembled) then
        -- A prepared item supplies any content that is not already tracked as a separate stack.
        local unlisted = math.max(0, row.count - (row.contents and row.contents[ingredient] or 0));
        count, implicit = count + unlisted, implicit + unlisted;
        if row.access == 0 and row.value >= minimum then ready = ready + unlisted; end
      end
    end
  end
  local reference = owned;
  if not reference then
    for _, row in ipairs(records) do
      if SpellComponentsInventory.matchesIngredient(row, ingredient) then reference = row; break; end
    end
  end
  local details = string.format("In inventory: %d. Included in prepared components: %d. ", count, implicit);
  if assembly then
    details = details .. "Place loose ingredients inside the required container (" .. heading .. "). ";
  else
    details = details .. "Listed as part of " .. heading .. ". ";
  end
  local status = count == 0 and "missing" or (ready > 0 and "ready" or "stored");
  return { label = ingredient, count = count, status = status, path = reference and reference.id, priced = false,
    tooltip = details .. (reference and referenceHint(reference) or "No separate item reference is available.") };
end

local function appendMaterial(refs, ctx, term, stock, reference, label, details, records)
  local priced = term.cp > 0 or term.kind == "coin-cp" or term.kind == "coin-gp";
  table.insert(refs, { label = label, count = stock.count, status = stock.status, path = reference and reference.id, priced = priced,
    tooltip = details .. referenceHint(reference) });
  for _, ingredient in ipairs(SpellComponentsData.reportContents[term.kind] or {}) do
    table.insert(refs, ingredientReport(ctx, term, ingredient, records));
  end
end

local function spellReport(power, char, records, name, level)
  local ctx = SpellComponentsSelection.build(power, char, { units = 1, ignoreAll = true });
  local result = { name = name, path = DB.getPath(power), level = level, refs = {}, casts = math.huge, exact = true };
  if ctx.problem then
    local components = DB.getValue(power, "components", "");
    if not SpellComponentsRules.material(components) then return nil; end
    result.problem = ctx.problem;
    return result;
  end
  if not ctx.spell.hasM or #ctx.groups == 0 then return nil; end
  result.version = ctx.spell.version;
  if level < 0 and ctx.spell.level then result.level = ctx.spell.level; end
  for groupIndex, group in ipairs(ctx.groups) do
    local groupCasts, exact = 0, true;
    for alternative, term in ipairs(group) do
      local owned = {};
      for _, candidate in ipairs(ctx.candidates[groupIndex].rows) do
        local row = candidate.row;
        local hasContainer = row.assembledCount ~= nil and row.count > 0 and row.identification ~= 0;
        if candidate.matches[alternative] and (candidate.eligible or hasContainer) then table.insert(owned, row); end
      end
      local casts, proven, stock = capacity(ctx, term, owned);
      groupCasts = groupCasts + casts;
      exact = exact and proven;
      local reference = referenceFor(ctx, term, records, owned);
      local label = SpellComponentsSelection.termText(term, ctx.units);
      if alternative > 1 then label = "or " .. label; end
      local details = string.format("In inventory: %d. Accessible: %d. ", stock.count, stock.readyCount);
      if stock.pooled then
        local money = SpellComponentsRules.money;
        details = details .. string.format("Value in inventory: %s. Accessible value: %s. ", money(stock.value), money(stock.readyValue));
      end
      if stock.status == "stored" and stock.blocked then
        details = details .. "Retrieve or equip: " .. stock.blocked .. ". ";
      end
      appendMaterial(result.refs, ctx, term, stock, reference, label, details, records);
    end
    result.casts = math.min(result.casts, groupCasts);
    result.exact = result.exact and exact;
  end
  if result.casts > 0 and not SpellComponentsSelection.validate(ctx, SpellComponentsSelection.autoSelect(ctx)) then result.casts = 0; end
  if result.casts == 0 then result.exact = true; end
  return result;
end

function build(char, records)
  records = records or SpellComponentsCatalog.loadedItems();
  local rows = {};
  for _, power in ipairs(DB.getChildList(char, "powers")) do
    if SpellComponentsInventory.isSpell(power) then
      local name = DB.getValue(power, "name", "");
      local level = DB.getValue(power, "level", -1);
      local row = spellReport(power, char, records, name, level);
      if row then table.insert(rows, row); end
    end
  end
  table.sort(rows, function(a, b)
    if a.level ~= b.level then return a.level < b.level; end
    local before = SpellComponentsTable.comesBefore(a.name, b.name);
    if before ~= nil then return before; end
    return (a.version or "") < (b.version or "");
  end);
  return rows;
end

local STATUS_WORDS = {
  ready = "green ready accessible equipped",
  stored = "yellow stored retrieve equip",
  missing = "red missing insufficient",
};

function spellText(spell)
  if spell.version and spell.version ~= "" then return spell.name .. " (" .. spell.version .. ")"; end
  return spell.name;
end

function castText(spell)
  if spell.problem then return "?"; end
  if spell.casts == math.huge then return "∞"; end
  return tostring(spell.casts) .. (spell.exact and "" or "+");
end

function materialText(material)
  return material.label .. (material.count and (" (" .. material.count .. ")") or "");
end

local function sortValue(spell, column)
  if column == "spell" then return spellText(spell); end
  if column == "casts" then
    if not spell.problem then return spell.casts; end
    return nil;
  end
  local first;
  for _, material in ipairs(spell.refs) do
    if column == "material" or column == material.status then
      local text = materialText(material);
      if SpellComponentsTable.comesBefore(text, first, false) then first = text; end
    end
  end
  return first;
end

local function pricedView(spell)
  if spell.problem then return spell; end
  local refs = {};
  for _, material in ipairs(spell.refs) do
    if material.priced then table.insert(refs, material); end
  end
  if #refs == 0 then return nil; end
  local filtered = {};
  for key, value in pairs(spell) do filtered[key] = value; end
  filtered.refs = refs;
  return filtered;
end

function filterRows(spells, query, column, descending, hideZeroCost)
  local words = SpellComponentsTable.terms(query);
  local result = {};
  for index, spell in ipairs(spells) do
    if hideZeroCost then spell = pricedView(spell); end
    if spell then
      local fields = { spellText(spell), castText(spell), "level " .. spell.level, spell.problem or "" };
      if spell.level == 0 then table.insert(fields, "cantrip"); end
      if not spell.problem and spell.casts == math.huge then table.insert(fields, "unlimited infinity"); end
      for _, material in ipairs(spell.refs) do
        table.insert(fields, materialText(material));
        table.insert(fields, STATUS_WORDS[material.status] or "");
      end
      if SpellComponentsTable.matches(words, fields) then
        table.insert(result, { spell = spell, index = index, key = sortValue(spell, column) });
      end
    end
  end
  if column then
    table.sort(result, function(a, b)
      if a.spell.level ~= b.spell.level then return a.spell.level < b.spell.level; end
      local before = SpellComponentsTable.comesBefore(a.key, b.key, descending);
      if before ~= nil then return before; end
      return a.index < b.index;
    end);
  end
  for index, row in ipairs(result) do result[index] = row.spell; end
  return result;
end

function getHideZeroCost()
  local preferences = GlobalRegistry and GlobalRegistry.materialComponentsHideZeroCost;
  return preferences ~= nil and preferences[Session.IsHost and "gm" or "player"] == 1;
end

function setHideZeroCost(checked)
  if not GlobalRegistry then return; end
  local preferences = GlobalRegistry.materialComponentsHideZeroCost or {};
  preferences[Session.IsHost and "gm" or "player"] = checked and 1 or 0;
  GlobalRegistry.materialComponentsHideZeroCost = preferences;
end

function open(char)
  if not char then return; end
  local class = "material_components_inventory";
  local alreadyOpen = Interface.findWindow(class, char);
  local report = Interface.openWindow(class, char);
  local sheet = Interface.findWindow("charsheet", char);
  if report and sheet and not alreadyOpen then
    local x, y = report.getPosition();
    local sheetX, sheetY = sheet.getPosition();
    local width, height = report.getSize();
    local sheetWidth, sheetHeight = sheet.getSize();
    local aboveOrBelow = y + height <= sheetY or sheetY + sheetHeight <= y;
    if not aboveOrBelow and x < sheetX + sheetWidth and x + width > sheetX then
      local left = math.max(0, sheetX - width - 12);
      if left + width < sheetX + sheetWidth - 60 then report.setPosition(left, y); end
    end
  end
  return report;
end
