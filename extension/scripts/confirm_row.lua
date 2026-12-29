local itemId;
local selected, maximum = 0, 0;
local editing, locked = false, false;

function setup(candidate)
  local row = candidate.row;
  itemId = row.id;
  name_label.setValue(row.name);
  local details = row.count .. " in inventory";
  if row.value > 0 then details = details .. " · " .. SpellComponentsRules.money(row.value); end
  if not candidate.eligible then details = details .. " · Unavailable"; end
  item_detail.setValue(details);
  name_label.setTooltipText(candidate.reason);
  item_detail.setTooltipText(candidate.reason);
end

function updateQuantity(count, limit, busy)
  selected, maximum, locked = count, limit, busy;
  chosen.setValue(string.format("%d / %d", count, math.max(count, limit)));
  chosen.setTooltipText(string.format("Double click to manually edit\n%d selected. Up to %d can be used for this requirement.", count, limit));
  less.setEnabled(not busy and count > 0);
  more.setEnabled(not busy and count < limit);
end

function adjust(delta)
  if editing then finishEdit(false); end
  windowlist.window.setQuantity(itemId, math.max(0, selected + delta));
end

function beginEdit()
  if editing or locked or math.max(selected, maximum) == 0 then return; end
  editing = true;
  chosen.setVisible(false);
  edit_quantity.setValue(tostring(selected));
  edit_quantity.setVisible(true);
  edit_quantity.setFocus(true);
  edit_quantity.setCursorPosition(#edit_quantity.getValue() + 1);
  edit_quantity.setSelectionPosition(1);
end

function finishEdit(apply)
  if not editing then return; end
  local value = edit_quantity.getValue():match("^%s*(%d+)%s*$");
  editing = false;
  edit_quantity.setVisible(false);
  chosen.setVisible(true);
  if apply then windowlist.window.setQuantity(itemId, tonumber(value)); end
end
