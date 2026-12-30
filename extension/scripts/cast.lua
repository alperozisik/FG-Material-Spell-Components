local windows = {};
local busy = {};
local forwarding = {};
local installed = false;
local originalAddPower;
local downstreamUse;
local downstreamAction;
local announcedPower;
local forgetVersion = 0;

local function character(power)
  if not power or not DB.getPath(power):match("^charsheet%.id%-%d+%.powers%.id%-%d+$") then return nil; end
  return DB.getParent(DB.getParent(power));
end

local function options(state)
  return {
    units = state.units, optional = state.optional, ignoreAll = state.ignoreAll,
    ignoreHands = OptionsManager.getOption("SCMP_HANDS") == "on",
    ignoreLocation = OptionsManager.getOption("SCMP_LOCATION") == "on",
  };
end

local function withAnnouncedPower(power, callback)
  local previous = announcedPower;
  announcedPower = power;
  local ok, result = pcall(callback);
  announcedPower = previous;
  if not ok then error(result, 0); end
  return result;
end

-- Some extensions route Use Power through the mini Cast action.
local function forwardCast(power, callback, announced)
  local path = DB.getPath(power);
  forwarding[path] = true;
  local ok, result = pcall(withAnnouncedPower, announced and power or nil, callback);
  forwarding[path] = nil;
  if not ok then error(result, 0); end
  return result;
end

local function isAnnounced(power)
  return power and announcedPower and DB.getPath(power) == DB.getPath(announcedPower);
end

local function installCastOutput()
  if not ActionsManager or not ActionCast then return; end
  local defaultResult = ActionsManager.getResultHandler("cast");
  local getRoll = ActionCast.getRoll;
  local build = PowerManager5E.buildPerformPowerData;
  local perform = PowerManager5E.performPowerInternal;
  local send = ChatManager.sendMessage;

  -- Carry the presentation choice through any native slot or spell-choice dialog.
  PowerManager5E.buildPerformPowerData = function(actor, power, ...)
    local data = build(actor, power, ...);
    if data and isAnnounced(power) then data.scAnnouncedMaterials = true; end
    return data;
  end;
  PowerManager5E.performPowerInternal = function(actor, data)
    if data and data.scAnnouncedMaterials then
      return withAnnouncedPower(data.nodePower, function() return perform(actor, data); end);
    end
    return perform(actor, data);
  end;
  ChatManager.sendMessage = function(text, data)
    if announcedPower and data and data.sIcon == "action_cast" and data.rActor
        and text == PowerManagerCore.getPowerOutput(announcedPower)
        and ActorManager.getCreatureNodeName(data.rActor) == DB.getPath(character(announcedPower)) then return; end
    return send(text, data);
  end;

  -- The stock result only posts the cast card. Preserve other extensions' result handlers.
  if defaultResult ~= ActionCast.onCast then return; end
  ActionCast.getRoll = function(actor, action)
    local roll = getRoll(actor, action);
    local parent = action and action.nodeAction and DB.getParent(action.nodeAction);
    if roll and parent and isAnnounced(DB.getParent(parent)) then roll.scAnnouncedMaterials = "1"; end
    return roll;
  end;
  ActionsManager.registerResultHandler("cast", function(source, target, roll)
    if roll.scAnnouncedMaterials ~= "1" then return defaultResult(source, target, roll); end
  end);
end

function describe(plan)
  local lines = { plan.reason };
  for _, item in ipairs(plan.items or {}) do
    local suffix = item.consume and " (consumed)" or (item.delayed and " (consumed later)" or "");
    table.insert(lines, string.format("%s x %d. %s%s", item.row.name, item.qty, item.row.reason, suffix));
  end
  if plan.spell and plan.spell.note ~= "" then table.insert(lines, plan.spell.note); end
  return table.concat(lines, "\n");
end

local function registry()
  CampaignRegistry.spellComponentChoices = CampaignRegistry.spellComponentChoices or {};
  return CampaignRegistry.spellComponentChoices;
end

function forget()
  CampaignRegistry.spellComponentChoices = {};
  forgetVersion = forgetVersion + 1;
  for _, state in pairs(windows) do
    state.remember = false;
    local dialog = Interface.findWindow("spellcomponents_confirm", state.char);
    if dialog then dialog.remember_choice.setValue(0); end
  end
end

local function copyPicks(items)
  local copy = {};
  for id, quantity in pairs(items) do copy[id] = quantity; end
  return copy;
end

function rebuild(state)
  local previous = state.context and state.context.spellIdentity;
  state.context = SpellComponentsSelection.build(state.power, state.char, options(state));
  if previous and previous ~= state.context.spellIdentity then state.picks = {}; end
  local preserved = {};
  for index, choices in pairs(state.picks) do
    local group = state.context.candidates[index];
    if group then
      for id, quantity in pairs(choices) do
        local candidate = group.byId[id];
        if candidate and candidate.eligible and quantity <= candidate.available then
          preserved[index] = preserved[index] or {};
          preserved[index][id] = quantity;
        end
      end
    end
  end
  state.picks = preserved;
end

local function remembered(state)
  local saved = registry()[DB.getPath(state.power)];
  if state.context.problem or not saved or saved.identity ~= state.context.spellIdentity or saved.units ~= state.context.units then
    return false;
  end
  local ctx = state.context;
  if saved.ignoreAll then
    local rememberedOptions = options(state);
    rememberedOptions.ignoreAll = true;
    ctx = SpellComponentsSelection.build(state.power, state.char, rememberedOptions);
  end
  local all = true;
  for index = 1, #ctx.groups do
    local group = saved.picks[tostring(index)];
    local matches = group ~= nil;
    if group then
      for id, trail in pairs(group.locations) do
        local candidate = ctx.candidates[index].byId[id];
        if not candidate or (candidate.row.locationTrail or id) ~= trail then matches = false; break; end
      end
    end
    if matches and SpellComponentsSelection.rememberable(ctx, index, group.quantities) then
      state.picks[index] = copyPicks(group.quantities);
      state.remember = true;
    else
      saved.picks[tostring(index)] = nil;
      all = false;
    end
  end
  if all and SpellComponentsSelection.validate(ctx, state.picks) then
    state.context, state.ignoreAll = ctx, saved.ignoreAll;
    return true;
  end
  if saved.ignoreAll then rebuild(state); end
  return false;
end

local function save(state)
  local key = DB.getPath(state.power);
  local saved = { identity = state.context.spellIdentity, units = state.context.units, ignoreAll = state.ignoreAll == true, picks = {} };
  if state.remember then
    local ctx = SpellComponentsSelection.build(state.power, state.char, options(state));
    for index, picks in pairs(state.picks) do
      if ctx.groups[index] and SpellComponentsSelection.rememberable(ctx, index, picks) then
        local group = { quantities = copyPicks(picks), locations = {}, inventory = {} };
        for id in pairs(picks) do
          local row = ctx.candidates[index].byId[id].row;
          group.locations[id] = row.locationTrail or id;
          for nodePath in pairs(row.locationNodes or {}) do group.inventory[nodePath] = true; end
        end
        saved.picks[tostring(index)] = group;
      end
    end
  end
  registry()[key] = next(saved.picks) and saved or nil;
end

local function confirm(state, done)
  local opts = options(state);
  local items, reason = SpellComponentsSelection.validate(state.context, state.picks);
  if not items then done(false, reason); return; end
  local request = { op = "use", power = DB.getName(state.power), units = opts.units, optional = opts.optional,
    ignoreAll = opts.ignoreAll, ignoreHands = opts.ignoreHands, ignoreLocation = opts.ignoreLocation,
    picks = state.picks, removeConsumed = state.removeConsumed };
  local generation = forgetVersion;
  local id = DB.getPath(state.char);
  busy[id] = true;
  SpellComponents.submit(state.char, request, function(ok, message)
    busy[id] = nil;
    if ok then
      if generation == forgetVersion then save(state); end
      windows[id] = nil;
    end
    done(ok, message);
    if not ok then return; end
    SpellComponents.refresh(state.char);
    state.forward(message == SpellComponents.MATERIAL_CHAT_SENT);
  end);
end

function confirmDialog(state, done)
  if windows[DB.getPath(state.char)] == state and not busy[DB.getPath(state.char)] then confirm(state, done); end
end

function getDialog(char)
  return windows[DB.getPath(char)];
end

function closeDialog(state)
  local id = DB.getPath(state.char);
  if windows[id] == state and not busy[id] then windows[id] = nil; end
end

local function intercept(power, forward, prefs)
  local char = character(power);
  if not char or forwarding[DB.getPath(power)] or not SpellComponentsInventory.isSpell(power)
      or not SpellComponentsInventory.hasMaterial(power) or OptionsManager.getOption("SCMP_MODE") == "off" then
    return forward();
  end
  local id = DB.getPath(char);
  if busy[id] then SpellComponents.status("Waiting for the previous material selection."); return; end
  if windows[id] then
    if DB.getPath(windows[id].power) == DB.getPath(power) then
      Interface.openWindow("spellcomponents_confirm", char);
      return;
    end
    local previous = Interface.findWindow("spellcomponents_confirm", char);
    if previous then previous.close(); end
  end
  local state = { power = power, char = char, forward = function(announced) return forwardCast(power, forward, announced); end,
    picks = {}, units = prefs and prefs.units or 1, optional = prefs and prefs.optional or false };
  rebuild(state);
  if not state.context.problem and #state.context.groups == 0
      and SpellComponentsSelection.validate(state.context, state.picks) then return state.forward(); end
  windows[id] = state;
  if remembered(state) then
    -- Every stored requirement is reusable. Revalidate it before forwarding.
    confirm(state, function(ok, message)
      if not ok then
        rebuild(state);
        state.error = message;
        Interface.openWindow("spellcomponents_confirm", char);
      end
    end);
  else
    Interface.openWindow("spellcomponents_confirm", char);
  end
end

function begin(power, prefs)
  intercept(power, function() downstreamUse(power); end, prefs);
end

local function onUse(power)
  intercept(power, function() downstreamUse(power); end);
end

local function onAction(action)
  if action and DB.getValue(action, "type", "") == "cast" then
    local parent = DB.getParent(action);
    local power = parent and DB.getParent(parent);
    return intercept(power, function() downstreamAction(action); end);
  end
  return downstreamAction(action);
end

local function onAddPower(class, source, creature, group)
  local power = originalAddPower(class, source, creature, group);
  local record = source and DB.getPath(source) or "";
  if power and record:find("@", 1, true) and SpellComponentsInventory.isSpell(power) then
    DB.setValue(power, "spellcomponents.record", "string", record);
  end
  return power;
end

local function forgetMoved(node)
  local item = DB.getPath(node):match("^(charsheet%.id%-%d+%.inventorylist%.id%-%d+)");
  if not item then return; end
  local char = item:match("^(charsheet%.id%-%d+)");
  for path, saved in pairs(registry()) do
    if path:sub(1, #char + 1) == char .. "." then
      for group, value in pairs(saved.picks) do
        if value.inventory[item] then saved.picks[group] = nil; end
      end
    end
  end
end

function onTabletopInit()
  if installed then return; end
  -- Quick Summon installs its handlers during onInit. Capture them after all extensions have initialized.
  downstreamUse = PowerManagerCore.usePower;
  downstreamAction = PowerManager5E.performPowerAction;
  originalAddPower = PowerManager.addPower;
  PowerManagerCore.usePower = onUse;
  PowerManager5E.performPowerAction = onAction;
  if originalAddPower then PowerManager.addPower = onAddPower; end
  installCastOutput();
  DB.addHandler("charsheet.*.inventorylist.*.location", "onUpdate", forgetMoved);
  DB.addHandler("charsheet.*.inventorylist.*.carried", "onUpdate", forgetMoved);
  DB.addHandler("charsheet.*.inventorylist.*", "onDelete", forgetMoved);
  installed = true;
end
