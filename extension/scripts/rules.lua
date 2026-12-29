local MAX_POOL_STATES = 20000;

function normalize(value)
  return (tostring(value or ""):lower():gsub("[^a-z0-9]", ""));
end

function key(text)
  text = tostring(text or ""):lower():gsub("worth at least", "worth"):gsub("costs", "worth");
  local hash = 0;
  text = normalize(text);
  for index = 1, #text do
    hash = (hash * 131 + text:byte(index)) % 2147483647;
  end
  return tostring(hash);
end

function material(components)
  components = tostring(components or "");
  local text = components:match("[Mm]%s*%((.*)%)");
  if text then
    return text;
  end
  if components:match("^%s*[Mm]%s*$") or components:match(",%s*[Mm]%s*$") then
    return "";
  end
  return nil;
end

function hasSomatic(components)
  local header = tostring(components or ""):match("^[^(]*");
  return header:find("%f[%a][Ss]%f[%A]") ~= nil;
end

function edition(version)
  local value = normalize(version);
  if value == "2024" or value == "55e" then return "2024"; end
  if value == "2014" or value == "legacy" then return "2014"; end
  return "";
end

local ALIASES = {
  arcanesword = "mordenkainenssword", instantsummons = "drawmijsinstantsummons",
  secretchest = "leomundssecretchest", magnificentmansion = "mordenkainensmagnificentmansion",
  freezingsphere = "otilukesfreezingsphere", resilientsphere = "otilukesresilientsphere",
};

local function spellKey(name)
  local key = normalize(name);
  return ALIASES[key] or key;
end

function isSpell(name, components, level)
  return SpellComponentsData.spells[spellKey(name)] ~= nil or (level >= 0 and components ~= "");
end

local function singleRecipe(records, preferred)
  if #records == 0 then return nil; end
  local first = records[1];
  for _, record in ipairs(records) do
    if record.recipe ~= first.recipe or record.hasM ~= first.hasM then
      return nil;
    end
  end
  for _, record in ipairs(records) do
    if record.version == preferred then return record; end
  end
  return first;
end

local function sourceMatches(record, source)
  local name = normalize(source);
  if name == "" then return false; end
  if name == normalize(record.source) then return true; end
  local aliases = {
    xphb = { wotc50phb = true, dndsrd521player = true, dnd2024freerules = true },
    phb = { ddphbdeluxe = true, wotc5ephbdeluxe = true, dd5esrddata = true, ddbasicrulesplayer = true },
    tce = { ddtashascauldronofeverything = true, ddtashascauldronofeverythingplayers = true, wotc5etce = true },
    xge = { ddxanatharsguidetoeverything = true, ddxanatharsguidetoeverythingplayers = true, wotc5exgte = true },
  };
  return aliases[normalize(record.source)] and aliases[normalize(record.source)][name] == true;
end

function resolve(name, components, version, level, source, force)
  local text = material(components);
  local variants = SpellComponentsData.spells[spellKey(name)] or {};
  local requested = edition(version);
  local matches = {};
  local fallback = {};
  for _, record in ipairs(variants) do
    if (level < 0 or record.level == level) and (requested == "" or record.version == requested) then
      table.insert(fallback, record);
      if text and text ~= "" then
        local fingerprint = key(text);
        for _, signature in ipairs(record.keys) do
          if signature == fingerprint then table.insert(matches, record); break; end
        end
      elseif text == nil and components ~= "" and not record.hasM then
        table.insert(matches, record);
      end
    end
  end

  for _, group in ipairs({ matches, fallback }) do
    local filtered = {};
    for _, record in ipairs(group) do
      if sourceMatches(record, source) then table.insert(filtered, record); end
    end
    local selected = singleRecipe(filtered, requested);
    if selected and (group == matches or force or components == "" or
        (selected.hasM == (text ~= nil) and not (text or ""):lower():match("%d[%d,%s]*%+?%s*[gscp]p") and #selected.terms == 0)) then
      return selected;
    end
    selected = singleRecipe(group, requested);
    if selected and group == matches then return selected; end
  end

  local selected = singleRecipe(fallback, requested);
  if selected and (force or components == "" or (selected.hasM == (text ~= nil) and #selected.terms == 0
      and not (text or ""):lower():match("%d[%d,%s]*%+?%s*[gscp]p"))) then
    return selected;
  end
  if text and (text == "" or #variants > 0 or text:lower():find("consum") or text:lower():find("worth")
      or text:lower():find("piece") or text:lower():find("cost")) then
    return nil, "Material requirements need review. Check the version and the spell record.";
  end
  if not text and #fallback > 0 then
    for _, record in ipairs(fallback) do
      if record.hasM then return nil, "Material requirements differ from the source record."; end
    end
  end
  return { name = name, version = requested, hasM = text ~= nil, terms = {}, note = "", text = text };
end

function money(copper)
  if copper > 0 and copper % 100 == 0 then return string.format("%d gp", copper / 100); end
  if copper > 0 and copper % 10 == 0 then return string.format("%d sp", copper / 10); end
  return string.format("%d cp", copper);
end

function currencyValue(text)
  local amount, currency = tostring(text or ""):lower():match("([%d,.]+)%s*([csegp]p)");
  local rates = { cp = 1, sp = 10, ep = 50, gp = 100, pp = 500 };
  if not amount or not rates[currency] then return 0; end
  return math.floor((tonumber((amount:gsub(",", ""))) or 0) * rates[currency] + 0.5);
end

function compatible(need, row)
  if row.kind == need.kind or (row.kinds and row.kinds[need.kind]) then return true; end
  if need.kind == "weapon" then return row.kind == "melee-weapon" or row.kind == "ranged-weapon"; end
  if need.kind == "pearl" then return row.kind == "white-pearl"; end
  if need.kind == "onyx" then return row.kind == "black-onyx"; end
  if need.kind == "gem" then
    return ({ diamond = true, pearl = true, ["white-pearl"] = true, agate = true, ruby = true, sapphire = true,
      moonstone = true, opal = true, onyx = true, ["black-onyx"] = true, jacinth = true })[row.kind] == true;
  end
  return false;
end

local function poolSelect(rows, minimum)
  local highest = 0;
  for _, row in ipairs(rows) do highest = math.max(highest, row.value); end
  local upper = minimum + highest - 1;
  local states = { [0] = { sum = 0, count = 0 } };
  local size = 1;
  for _, row in ipairs(rows) do
    local existing = {};
    for sum, state in pairs(states) do existing[sum] = state; end
    for sum, state in pairs(existing) do
      if sum < minimum and row.value > 0 then
        local limit = math.min(row.available, math.ceil((minimum - sum) / row.value));
        for count = 1, limit do
          local total = sum + count * row.value;
          local used = state.count + count;
          local previous = states[total];
          if total <= upper and (not previous or used < previous.count) then
            if not previous then size = size + 1; end
            if size > MAX_POOL_STATES then return nil; end
            states[total] = { sum = total, count = used, prior = state, row = row, qty = count };
          end
        end
      end
    end
  end
  local best;
  for sum, state in pairs(states) do
    if sum >= minimum and (not best or sum < best.sum) then best = state; end
  end
  if not best then return nil; end
  local selected = {};
  while best.row do
    table.insert(selected, { row = best.row, qty = best.qty });
    best = best.prior;
  end
  return selected;
end

local function selectTerm(need, inventory, reserved, options, maxAccess)
  local candidates = {};
  local qty = need.qty;
  local threshold = need.cp;
  if need.flags:find("t", 1, true) then qty = qty * options.units; end
  if need.flags:find("h", 1, true) then threshold = threshold * options.units; end
  local pooled = need.flags:find("p", 1, true) ~= nil;
  for _, row in ipairs(inventory) do
    local count = row.count - (reserved[row.id] or 0);
    if row.access <= maxAccess and count > 0 and compatible(need, row)
        and (pooled or row.value >= threshold) then
      local candidate = {};
      for field, value in pairs(row) do candidate[field] = value; end
      candidate.available = count;
      table.insert(candidates, candidate);
    end
  end
  table.sort(candidates, function(a, b)
    if a.access ~= b.access then return a.access < b.access; end
    if a.value ~= b.value then return a.value < b.value; end
    return a.id < b.id;
  end);
  if pooled then return poolSelect(candidates, threshold); end
  local chosen = {};
  for _, row in ipairs(candidates) do
    local take = math.min(qty, row.available);
    table.insert(chosen, { row = row, qty = take });
    qty = qty - take;
    if qty == 0 then return chosen; end
  end
  return nil;
end

local function bestGroup(group, inventory, reserved, options, maxAccess)
  local best, bestCost, bestAccess, bestNeed;
  for _, need in ipairs(group) do
    local picked = selectTerm(need, inventory, reserved, options, maxAccess);
    if picked then
      local cost, access = 0, 0;
      for _, selection in ipairs(picked) do
        cost = cost + selection.row.value * selection.qty;
        access = math.max(access, selection.row.access);
      end
      if not best or access < bestAccess or (access == bestAccess and cost < bestCost) then
        best, bestCost, bestAccess, bestNeed = picked, cost, access, need;
      end
    end
  end
  return best, bestNeed;
end

function plan(requirements, inventory, config)
  local options = config or {};
  options.units = math.max(1, math.min(100, math.floor(tonumber(options.units) or 1)));
  local output = { items = {}, missing = {}, access = 0, overage = 0 };
  local reserved = {};
  for _, group in ipairs(requirements) do
    local chosen, need = bestGroup(group, inventory, reserved, options, 0);
    if not chosen then chosen, need = bestGroup(group, inventory, reserved, options, 2); end
    if not chosen then
      table.insert(output.missing, group);
    else
      local total, use = 0, false;
      for _, result in ipairs(chosen) do
        local row = result.row;
        reserved[row.id] = (reserved[row.id] or 0) + result.qty;
        result.consume = need.flags:find("c", 1, true) ~= nil
          or (options.optional and need.flags:find("o", 1, true) ~= nil);
        result.delayed = need.flags:find("d", 1, true) ~= nil;
        result.kind = need.kind;
        total = total + row.value * result.qty;
        use = use or result.consume;
        output.access = math.max(output.access, row.access);
        table.insert(output.items, result);
      end
      if use and need.cp > 0 then
        local per = need.flags:find("[th]") and options.units or 1;
        output.overage = output.overage + math.max(0, total - need.cp * need.qty * per);
      end
    end
  end
  return output;
end

