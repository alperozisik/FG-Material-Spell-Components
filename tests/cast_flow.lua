local char = DB.findNode("charsheet.id-00001");
local power = DB.getChild(char, "powers.id-00004");
local action = DB.getChild(power, "actions.id-00001");
local pearl;
for _, row in ipairs(SpellComponentsInventory.snapshot(char)) do
  if row.name == "Pearl (100 gp)" then pearl = row.node; break; end
end
assert(pearl);
local events = {};
local function event(name) table.insert(events, name); end
QuickSummon = { isManagedSpell = function(node) return node == power; end };
local somatic = DB.getChild(char, "powers.id-00010");
local stockCards, delegatedCards = 0, 0;
local pending;
ActionCast = {
  onCast = function() stockCards = stockCards + 1; end,
  getRoll = function() return { sType = "cast" }; end,
};
local castResult = ActionCast.onCast;
ActionsManager = {
  getResultHandler = function() return castResult; end,
  registerResultHandler = function(_, callback) castResult = callback; end,
};
PowerManager5E.buildPerformPowerData = function(_, node) return {nodePower = node}; end;
PowerManager5E.performPowerInternal = function(actor, data)
  local subAction = DB.getChild(data.nodePower, "actions.id-00001");
  castResult(actor, nil, ActionCast.getRoll(actor, {nodeAction = subAction}));
end;
ActorManager.getCreatureNodeName = DB.getPath;
ChatManager.sendMessage = function() delegatedCards = delegatedCards + 1; end;
PowerManagerCore = {
  getPowerOutput = function(node) return DB.getValue(node, "name", ""); end,
  usePower = function(node)
    assert(node == power or node == somatic);
    event(node == somatic and "somatic-only forwarded" or "summon via Use Power");
    ChatManager.sendMessage(PowerManagerCore.getPowerOutput(node), { rActor = char, sIcon = "action_cast" });
    pending = PowerManager5E.buildPerformPowerData(char, node);
  end,
};
local other = DB.getChild(char, "powers.id-00008");
local otherAction = DB.getChild(other, "actions.id-00001");
local somaticAction = DB.getChild(somatic, "actions.id-00001");
PowerManager5E.performPowerAction = function(node)
  if node == somaticAction then event("somatic-only Cast");
  elseif node == otherAction then event("ordinary Cast");
  else assert(node == action); event("summon via Cast"); end
end;
Interface.openWindow = function(class, node)
  assert(class == "spellcomponents_confirm" and node == char);
  event("components");
end;
local function confirm(state)
  SpellComponentsCast.confirmDialog(state, function(ok, message)
    assert(ok, message);
    event("confirmed");
  end);
end
SpellComponentsCast.onTabletopInit();
PowerManagerCore.usePower(power);
local state = assert(SpellComponentsCast.getDialog(char));
assert(#events == 1 and events[1] == "components");
assert(not SpellComponentsSelection.validate(state.context, state.picks));
state.picks = SpellComponentsSelection.autoSelect(state.context);
assert(#events == 1 and DB.getValue(pearl, "count", 0) == 1);
state.remember = true;
confirm(state);
assert(#events == 3 and events[2] == "confirmed" and events[3] == "summon via Use Power");
assert(pending.scAnnouncedMaterials and delegatedCards == 0);
PowerManager5E.performPowerInternal(char, pending);
assert(stockCards == 0, "Asynchronous native Cast posted a duplicate card");
PowerManager5E.performPowerAction(action);
assert(#events == 4 and events[4] == "summon via Cast");
local function findItem(name)
  for _, row in ipairs(SpellComponentsInventory.snapshot(char)) do if row.name == name then return row.node; end end
end
DB.setValue(pearl, "location", "string", "");
PowerManager5E.performPowerAction(action);
assert(#events == 5 and events[5] == "components");
state = assert(SpellComponentsCast.getDialog(char));
assert(not next(state.picks));
SpellComponentsCast.closeDialog(state);
assert(#events == 5 and DB.getValue(pearl, "count", 0) == 1);
local pouch = findItem("Component Pouch") or findItem("Spell Component Pouch");
assert(pouch);
DB.setValue(pouch, "carried", "number", 2);
DB.setValue(pearl, "location", "string", DB.getValue(pouch, "name", ""));
PowerManagerCore.usePower(power);
state = assert(SpellComponentsCast.getDialog(char));
state.picks = SpellComponentsSelection.autoSelect(state.context);
state.remember = true;
confirm(state);
assert(CampaignRegistry.spellComponentChoices[DB.getPath(power)]);
Comm.testCommand("msc", "forget");
assert(next(CampaignRegistry.spellComponentChoices) == nil);
PowerManagerCore.usePower(power);
state = assert(SpellComponentsCast.getDialog(char));
state.picks = SpellComponentsSelection.autoSelect(state.context);
state.remember = true;
confirm(state);
DB.setValue(pouch, "location", "string", "");
DB.setValue(pouch, "location", "string", "Belt");
PowerManagerCore.usePower(power);
assert(events[#events] == "components");
state = assert(SpellComponentsCast.getDialog(char));
assert(not next(state.picks), "moving the container and back must clear Remember");
SpellComponentsCast.closeDialog(state);
DB.setValue(findItem("Longsword"), "carried", "number", 2);
DB.setValue(findItem("Shield"), "carried", "number", 2);
PowerManagerCore.usePower(somatic);
assert(events[#events] == "somatic-only forwarded" and SpellComponentsCast.getDialog(char) == nil);
PowerManager5E.performPowerInternal(char, pending);
assert(stockCards == 1 and delegatedCards == 1, "An ordinary Cast must still emit its native card");
PowerManager5E.performPowerAction(somaticAction);
assert(events[#events] == "somatic-only Cast" and SpellComponentsCast.getDialog(char) == nil);
PowerManager5E.performPowerAction(otherAction);
local ordinary = assert(SpellComponentsCast.getDialog(char));
assert(ordinary.power == other and events[#events] == "components");
SpellComponentsCast.closeDialog(ordinary);
DB.setValue(other, "components", "string", "S");
PowerManager5E.performPowerAction(otherAction);
assert(events[#events] == "ordinary Cast" and SpellComponentsCast.getDialog(char) == nil);
DB.setValue(other, "components", "string", "S, M (25 feet of rope, which the spell consumes)");
print("Cast ordering, duplicate-card suppression across continuations, /msc forget and location invalidation passed.");
