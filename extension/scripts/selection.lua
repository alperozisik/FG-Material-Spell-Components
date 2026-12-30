local function flags(term, flag)
  return term.flags:find(flag, 1, true) ~= nil;
end

local function materialName(value)
  local text = tostring(value or ""):lower();
  text = text:gsub("^%s+", ""):gsub("^an? ", ""):gsub("^some ", "");
  for _, prefix in ipairs({ "bit", "drop", "pinch", "sprig", "ball", "handful", "piece", "small piece" }) do
    text = text:gsub("^" .. prefix .. " of ", "");
  end
  return SpellComponentsRules.normalize(text);
end

local function freeGroups(raw)
  local groups = {};
  if raw ~= "" and not raw:find("%f[%a]or%f[%A]") and not raw:find("[;()]")
      and not raw:find(" contain") and not raw:find(" inside ")
      and not raw:find(" worth ") then
    local cleaned = raw;
    if raw:find(" and ", 1, true) then
      cleaned = raw:gsub(", and ", "|"):gsub(" and ", "|"):gsub(", ", "|");
    end
    for part in cleaned:gmatch("[^|]+") do
      table.insert(groups, { { kind = "free", cp = 0, qty = 1, flags = "", label = part, name = materialName(part) } });
    end
  end
  if #groups == 0 then groups = { { { kind = "free", cp = 0, qty = 1, flags = "", label = raw, name = materialName(raw) } } }; end
  return groups;
end

local function matchingFocus(row, focus, version)
  local choices = {
    arcane = "arcane-focus", holy = "holy-symbol", druid = "druidic-focus",
    instrument = "instrument-focus", ranger = version == "2024" and "druidic-focus" or nil,
  };
  local kind = choices[focus];
  return focus ~= "unknown" and (kind == row.kind or (kind and row.kinds and row.kinds[kind]) or row.focus == focus);
end

local function relation(context, term, row)
  if term.kind == "free" then
    if row.kind == "component-pouch" or matchingFocus(row, context.focus, context.spell.version)
        or row.forSpell == context.spellKey or (context.fullMaterial ~= "" and row.normalName == context.fullMaterial)
        or row.normalName == "spellcomponents" .. context.spellKey
        or row.normalName == "spellcomponent" .. context.spellKey then
      return true, true;
    end
    return term.name ~= "" and (row.normalName == term.name or (row.kinds and row.kinds[term.name] == true)), false;
  end
  if term.kind == "tools-focus" then
    return row.kind == "artisan-tools" or row.focus == "tools", false;
  end
  return SpellComponentsRules.compatible(term, row), false;
end

local function accessReason(context, row, options)
  local opts = options or context.options;
  if row.identification == 0 then return "Unidentified item."; end
  if row.count < 1 then return "Out of stock in inventory."; end
  if not opts.ignoreAll then
    local pouch = row.locationParent;
    local carriedInEquippedPouch = row.carried == 1 and pouch and pouch.kind == "component-pouch"
      and pouch.carried == 2 and pouch.identification ~= 0;
    if row.carried ~= nil and row.carried ~= 2 and not carriedInEquippedPouch then
      return "Must be Equipped. " .. row.reason .. ".";
    end
    if not opts.ignoreLocation and row.access ~= 0 then return row.reason .. "."; end
    if not opts.ignoreHands and not context.warCasterWithShield and context.occupied >= 2 and not row.held then
      return "Both hands are occupied. Free one hand or use an eligible material already in hand.";
    end
  end
end

function termAmounts(term, units)
  local quantity = term.qty * (flags(term, "t") and units or 1);
  local value = term.cp * (flags(term, "h") and units or 1);
  return quantity, value;
end

function materialMatch(ctx, term, row)
  local match, shared = relation(ctx, term, row);
  if not match then return false; end
  if term.kind == "free" and shared and row.emblem and ctx.spell.version == "2024" and not row.mountedOnShield then
    return true, shared, "To use this Emblem on a shield, set its Location to the shield's inventory name.";
  end
  local _, value = termAmounts(term, ctx.units);
  if term.kind == "rope" and (row.ropeFeet or 0) < 25 then
    return true, shared, "This requirement needs 25 feet of rope in one piece.";
  end
  if flags(term, "p") then
    if row.value <= 0 then return true, shared, "This item has no component value."; end
  elseif row.value < value then
    return true, shared, "Value too low. This alternative needs " .. SpellComponentsRules.money(value) .. " per item.";
  end
  return true, shared;
end

function termText(term, units)
  local quantity, value = termAmounts(term, units);
  local label = term.label or (term.kind == "rope" and "25 feet of rope") or term.kind:gsub("%-", " ");
  if label == "" then label = "specific material"; end
  if quantity > 1 then label = quantity .. " × " .. label; end
  if value > 0 then label = label .. " / " .. SpellComponentsRules.money(value) .. (flags(term, "p") and " total" or " each"); end
  if flags(term, "c") then label = label .. " (consumed)"; end
  if flags(term, "d") then label = label .. " (consumed later)"; end
  if flags(term, "o") then label = label .. " (optional consumption)"; end
  return label;
end

local function needText(group, units)
  local descriptions = {};
  for _, term in ipairs(group) do table.insert(descriptions, termText(term, units)); end
  return table.concat(descriptions, " or ");
end

local function hasWarCaster(char)
  for _, feat in ipairs(DB.getChildList(char, "featlist")) do
    local name = DB.getValue(feat, "name", ""):gsub("%s*%b()%s*$", "");
    if SpellComponentsRules.normalize(name) == "warcaster" then return true; end
  end
  return false;
end

function build(power, char, options)
  local spell, message = SpellComponentsInventory.getSpell(power);
  local ctx = { inventory = SpellComponentsInventory.snapshot(char), options = options or {},
    spell = spell, groups = {}, candidates = {}, units = math.max(1, math.min(100, math.floor(tonumber(options and options.units) or 1))) };
  if not spell then ctx.problem = message; return ctx; end
  ctx.focus = SpellComponentsInventory.focusType(power, char);
  ctx.spellKey = SpellComponentsRules.normalize(DB.getValue(power, "name", ""));
  local components = DB.getValue(power, "components", "");
  local raw = SpellComponentsRules.material(components) or "";
  ctx.fullMaterial = materialName(raw);
  ctx.occupied = 0;
  local shieldHands = 0;
  for _, row in ipairs(ctx.inventory) do
    ctx.occupied = ctx.occupied + (row.hands or 0);
    if row.equippedShield then shieldHands = shieldHands + row.hands; end
  end
  local shieldMode = OptionsManager.getOption("SCMP_WAR_CASTER_SHIELD");
  if ctx.occupied >= 2 and shieldHands > 0 and shieldMode == "freehand" and hasWarCaster(char) then
    ctx.occupied = ctx.occupied - shieldHands;
  elseif ctx.occupied >= 2 and shieldHands > 0 and shieldMode == "onlyms" and spell.hasM then
    local hasSomatic = SpellComponentsRules.hasSomatic(components) or (components == "" and spell.hasS);
    ctx.warCasterWithShield = hasSomatic and hasWarCaster(char);
  end
  if DB.getValue(power, "spellcomponents.exempt", 0) ~= 1 then
    for _, group in ipairs(spell.terms) do table.insert(ctx.groups, group); end
    if #ctx.groups == 0 and spell.hasM and ctx.focus ~= "tools" then
      ctx.groups = freeGroups(raw:lower());
    end
    if ctx.focus == "tools" then
      table.insert(ctx.groups, { { kind = "tools-focus", cp = 0, qty = 1, flags = "", label = "Artificer spellcasting tools" } });
    end
  end
  ctx.spellIdentity = table.concat({ DB.getValue(power, "name", ""), spell.version, spell.source or "",
    spell.recipe or "", SpellComponentsRules.key(raw), ctx.focus }, "|");
  for index, group in ipairs(ctx.groups) do
    local candidates = {};
    ctx.candidates[index] = { label = needText(group, ctx.units), rows = candidates, byId = {} };
    for _, term in ipairs(group) do
      ctx.variable = ctx.variable or flags(term, "t") or flags(term, "h");
      ctx.optional = ctx.optional or flags(term, "o");
    end
    for _, row in ipairs(ctx.inventory) do
      local matches, invalid, relevant = {}, nil, false;
      for alternative, term in ipairs(group) do
        local match, shared, problem = materialMatch(ctx, term, row);
        if match then
          relevant = true;
          if problem then invalid = problem;
          else matches[alternative] = { shared = shared }; end
        end
      end
      if relevant then
        local reason, override = invalid, nil;
        local available = row.assembledCount or row.count;
        if next(matches) then
          reason = accessReason(ctx, row);
          if row.assembledCount == 0 and row.count > 0 then
            reason = "Put the required ingredients inside " .. row.name .. " before casting.";
          end
          if not reason and (ctx.options.ignoreAll or ctx.options.ignoreHands or ctx.options.ignoreLocation) then
            override = accessReason(ctx, row, {});
          end
        end
        local candidate = { row = row, matches = matches, available = available, eligible = next(matches) ~= nil and not reason,
          override = override ~= nil, reason = reason or (override and ("Availability override. " .. override)) or row.reason };
        table.insert(candidates, candidate);
        ctx.candidates[index].byId[row.id] = candidate;
      end
    end
    table.sort(candidates, function(a, b)
      if a.eligible ~= b.eligible then return a.eligible; end
      if a.row.name ~= b.row.name then return a.row.name:lower() < b.row.name:lower(); end
      return a.row.id < b.row.id;
    end);
  end
  return ctx;
end

local function groupPlan(ctx, index, picks, reserved)
  local candidates = ctx.candidates[index];
  local message;
  for alternative, term in ipairs(ctx.groups[index]) do
    local quantity, value = termAmounts(term, ctx.units);
    local count, total, items = 0, 0, {};
    local issue;
    for id, amount in pairs(picks or {}) do
      local candidate = candidates.byId[id];
      local match = candidate and candidate.matches[alternative];
      if not candidate or not candidate.eligible or not match then
        issue = candidate and candidate.reason or "An inventory item changed. Refresh the selection.";
        break;
      end
      local row = candidate.row;
      local available = candidate.available - (match.shared and 0 or reserved[id] or 0);
      if amount < 1 or amount > available then issue = "Insufficient quantity of " .. row.name .. "."; break; end
      count, total = count + amount, total + amount * row.value;
      table.insert(items, { row = row, qty = amount, shared = match.shared,
        term = term, group = index, rope = term.kind == "rope", consume = flags(term, "c") or (ctx.options.optional and flags(term, "o")), delayed = flags(term, "d") });
    end
    if not issue and ((flags(term, "p") and total >= value and count > 0) or (not flags(term, "p") and count == quantity)) then
      return items;
    end
    message = message or issue;
  end
  return nil, message or "Choose matching items for " .. candidates.label .. ".";
end

function validate(ctx, picks)
  if ctx.problem then return nil, ctx.problem; end
  local items, reserved = {}, {};
  for index in pairs(picks) do
    if not ctx.groups[index] then return nil, "The spell requirements changed. Refresh the selection."; end
  end
  for index = 1, #ctx.groups do
    local group, problem = groupPlan(ctx, index, picks[index], reserved);
    if not group then return nil, problem; end
    for _, item in ipairs(group) do
      if not item.shared then reserved[item.row.id] = (reserved[item.row.id] or 0) + item.qty; end
      table.insert(items, item);
    end
  end
  return items;
end

function progress(ctx, picks)
  local status, reserved = {}, {};
  for index, group in ipairs(ctx.candidates) do
    local items, reason = groupPlan(ctx, index, picks[index], reserved);
    status[index] = { ready = items ~= nil, reason = reason, reserved = reserved };
    if items then
      local nextReserved = {};
      for id, quantity in pairs(reserved) do nextReserved[id] = quantity; end
      for _, item in ipairs(items) do
        if not item.shared then nextReserved[item.row.id] = (nextReserved[item.row.id] or 0) + item.qty; end
      end
      reserved = nextReserved;
    end
  end
  return status;
end

function quantityLimit(ctx, index, candidate, picks, reserved)
  if not candidate.eligible then return 0; end
  local limit = 0;
  for alternative, match in pairs(candidate.matches) do
    local term = ctx.groups[index][alternative];
    local quantity, value = termAmounts(term, ctx.units);
    local pooled = flags(term, "p");
    local needed = pooled and value or quantity;
    for id, count in pairs(picks or {}) do
      if id ~= candidate.row.id then
        local other = ctx.candidates[index].byId[id];
        if not (other and other.eligible and other.matches[alternative]) then needed = 0; break; end
        needed = needed - count * (pooled and other.row.value or 1);
      end
    end
    local stock = candidate.available - (match.shared and 0 or reserved[candidate.row.id] or 0);
    local usable = pooled and math.ceil(needed / candidate.row.value) or needed;
    limit = math.max(limit, math.min(stock, usable));
  end
  return math.min(limit, 10000);
end

function validGroup(ctx, index, picks)
  return groupPlan(ctx, index, picks, {}) ~= nil;
end

function rememberable(ctx, index, picks)
  local items = groupPlan(ctx, index, picks, {});
  if not items then return false; end
  for _, item in ipairs(items) do if item.consume or item.delayed then return false; end end
  return true;
end

function autoSelect(ctx)
  local picks, reserved = {}, {};
  for index, group in ipairs(ctx.groups) do
    local best, score;
    for alternative, term in ipairs(group) do
      local rows = {};
      for _, candidate in ipairs(ctx.candidates[index].rows) do
        local relationForRow = candidate.matches[alternative];
        if candidate.eligible and relationForRow then
          local original = candidate.row;
          table.insert(rows, { id = original.id, kind = term.kind, value = original.value, access = 0,
            count = candidate.available - (relationForRow.shared and 0 or reserved[original.id] or 0) });
        end
      end
      local plan = SpellComponentsRules.plan({ { term } }, rows, { units = ctx.units, optional = ctx.options.optional });
      if #plan.missing == 0 then
        local total, count = 0, 0;
        for _, item in ipairs(plan.items) do
          total = total + item.row.value * item.qty;
          count = count + item.qty;
        end
        if not score or total < score.value or (total == score.value and count < score.count) then
          best, score = plan.items, { value = total, count = count };
        end
      end
    end
    if best then
      picks[index] = {};
      for _, item in ipairs(best) do
        local id = item.row.id;
        picks[index][id] = item.qty;
        for _, match in pairs(ctx.candidates[index].byId[id].matches) do
          if not match.shared then reserved[id] = (reserved[id] or 0) + item.qty; break; end
        end
      end
    end
  end
  return picks;
end

function assess(power, char, options)
  local ctx = build(power, char, options);
  local items, reason = validate(ctx, autoSelect(ctx));
  if ctx.problem then
    local symbols = DB.getValue(power, "components", ""):upper():match("^%s*([VSM,%s]+)") or "";
    return { state = "review", reason = ctx.problem, hasMaterial = symbols:find("M", 1, true) ~= nil };
  end
  if not items then return { state = "missing", reason = reason, spell = ctx.spell, hasMaterial = #ctx.groups > 0 }; end
  if #items == 0 then return { state = "none", reason = "No material component", spell = ctx.spell, hasMaterial = false }; end
  return { state = "ready", reason = "Required materials are ready.", spell = ctx.spell, items = items, hasMaterial = true };
end
