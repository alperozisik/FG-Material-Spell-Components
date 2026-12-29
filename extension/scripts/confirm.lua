local state;
local rendering = false;
local busy = false;
local closed = false;
local groupIndex = 1;
local requirementRows, candidateRows = {}, {};

function onInit()
  state = SpellComponentsCast.getDialog(getDatabaseNode());
  if not state then close(); return; end
  rendering = true;
  spell_name.setValue(DB.getValue(state.power, "name", "Spell"));
  spell_link.setValue("power", DB.getPath(state.power));
  units.setValue(state.units);
  optional_use.setValue(state.optional and 1 or 0);
  remember_choice.setValue(state.remember and 1 or 0);
  remove_consumed.setValue(state.removeConsumed == false and 0 or 1);
  ignore_availability.setValue(state.ignoreAll and 1 or 0);
  render();
end

function onClose()
  closed = true;
  if state then SpellComponentsCast.closeDialog(state); end
end

function render()
  if not state then return; end
  rendering = true;
  local candidates = state.context.candidates;
  if not candidates[groupIndex] then groupIndex = 1; end
  for _, row in ipairs(requirements.getWindows()) do row.close(); end
  requirementRows = {};
  for index, group in ipairs(candidates) do
    local row = requirements.createWindow();
    row.setup(index, group.label);
    requirementRows[index] = row;
  end
  units.setVisible(state.context.variable == true);
  units_label.setVisible(state.context.variable == true);
  optional_use.setVisible(state.context.optional == true);
  optional_label.setVisible(state.context.optional == true);
  remember_choice.setVisible(#candidates > 0);
  remember_label.setVisible(#candidates > 0);
  local note = state.context.spell and state.context.spell.note or "";
  if state.context.problem then note = SpellComponentsRules.material(DB.getValue(state.power, "components", "")) or note; end
  spell_note.setValue(note);
  rendering = false;
  showRequirement(groupIndex);
end

function showRequirement(index)
  if busy then return; end
  groupIndex = index;
  for _, row in ipairs(material_rows.getWindows()) do row.close(); end
  candidateRows = {};
  local group = state.context.candidates[index];
  if group then
    for _, candidate in ipairs(group.rows) do
      local row = material_rows.createWindow();
      row.setup(candidate);
      candidateRows[candidate.row.id] = row;
    end
  end
  updateReady();
end

local function setSummary(group, picks, ready)
  if not group then
    material_status.setValue("");
    return;
  end
  local selected, total = 0, 0;
  for id, quantity in pairs(picks or {}) do
    local candidate = group.byId[id];
    if candidate then
      selected = selected + quantity;
      total = total + quantity * candidate.row.value;
    end
  end
  local pooled = false;
  for _, term in ipairs(state.context.groups[groupIndex]) do
    if term.flags:find("p", 1, true) then pooled = true; break; end
  end
  local snapshot = selected .. " selected";
  if pooled then snapshot = snapshot .. " · " .. SpellComponentsRules.money(total); end
  if #group.rows == 0 then snapshot = "No matching inventory items";
  elseif ready then snapshot = snapshot .. " · Requirement met"; end
  material_status.setValue(snapshot);
end

function updateReady()
  if not state or rendering then return; end
  local progress = SpellComponentsSelection.progress(state.context, state.picks);
  for index, row in ipairs(requirementRows) do
    row.updateState(index == groupIndex, progress[index].ready);
  end
  local group = state.context.candidates[groupIndex];
  local picks = state.picks[groupIndex];
  local status = progress[groupIndex];
  if group then
    for _, candidate in ipairs(group.rows) do
      local id = candidate.row.id;
      local limit = SpellComponentsSelection.quantityLimit(state.context, groupIndex, candidate, picks, status.reserved);
      candidateRows[id].updateQuantity((picks or {})[id] or 0, limit, busy);
    end
  end
  setSummary(group, picks, status and status.ready);
  local items, reason = SpellComponentsSelection.validate(state.context, state.picks);
  local canUse = items ~= nil and #requirementRows > 0;
  use_materials.setVisible(canUse);
  use_materials.setEnabled(canUse and not busy);
  auto_select.setEnabled(not busy and #requirementRows > 0);
  refresh_list.setEnabled(not busy);
  selection_status.setValue(busy and "Waiting for host confirmation."
    or state.error or (canUse and "All requirements are met." or reason or ""));
end

function setQuantity(id, amount)
  if not state or rendering or busy then return false; end
  local group = state.context.candidates[groupIndex];
  local candidate = group and group.byId[id];
  if not candidate then return false; end
  local picks = state.picks[groupIndex] or {};
  local status = SpellComponentsSelection.progress(state.context, state.picks)[groupIndex];
  local limit = SpellComponentsSelection.quantityLimit(state.context, groupIndex, candidate, picks, status.reserved);
  if not amount or amount < 0 or amount ~= math.floor(amount) or amount > math.max(limit, picks[id] or 0) then
    state.error = string.format("Enter a whole quantity from 0 to %d.", limit);
    updateReady();
    return false;
  end
  state.error = nil;
  picks[id] = amount > 0 and amount or nil;
  state.picks[groupIndex] = next(picks) and picks or nil;
  updateReady();
  return true;
end

function refresh()
  if not state or rendering or busy then return; end
  state.error = nil;
  state.units = math.max(1, math.min(100, units.getValue()));
  state.ignoreAll = ignore_availability.getValue() == 1;
  state.optional = optional_use.getValue() == 1;
  SpellComponentsCast.rebuild(state);
  render();
end

function autoSelect()
  if not state or busy then return; end
  state.error = nil;
  SpellComponentsCast.rebuild(state);
  state.picks = SpellComponentsSelection.autoSelect(state.context);
  render();
end

function useMaterials()
  if not state or busy or #requirementRows == 0 or not SpellComponentsSelection.validate(state.context, state.picks) then return; end
  state.remember = remember_choice.getValue() == 1;
  state.removeConsumed = remove_consumed.getValue() == 1;
  busy = true;
  updateReady();
  SpellComponentsCast.confirmDialog(state, function(ok, message)
    if closed then return; end
    busy = false;
    if ok then close(); return; end
    state.error = message;
    SpellComponentsCast.rebuild(state);
    render();
  end);
end
