local selection;
local itemKey;
local optionalUse = false;
local updating = false;
local initialized = false;
local busy = false;

local STATES = { ready = "Ready", none = "No material", missing = "Missing", retrieve = "Retrieve / equip", review = "Needs review" };
local FILTERS = { ["All spells"] = true, ["Material required"] = true, ["No material"] = true,
  ["Needs attention"] = true, ["Shop catalog"] = true };

function onInit()
  updating = true;
  for _, name in ipairs({ "All spells", "Material required", "No material", "Needs attention", "Shop catalog" }) do
    view.add(name, name);
  end
  for _, name in ipairs({ "auto", "arcane", "holy", "druid", "ranger", "instrument", "tools" }) do
    tradition.add(name, name);
  end
  for _, name in ipairs({ "auto", "2014", "2024" }) do edition.add(name, name); end
  view.setValue("All spells");
  quantity.setValue(1);
  initialized = true;
  updating = false;
  refresh();
end

local function options()
  return { units = math.max(1, quantity.getValue()), optional = optionalUse,
    ignoreHands = OptionsManager.getOption("SCMP_HANDS") == "on",
    ignoreLocation = OptionsManager.getOption("SCMP_LOCATION") == "on" };
end

local function amount()
  return math.max(1, math.min(100, math.floor(tonumber(quantity.getValue()) or 1)));
end

local function include(mode, plan)
  if mode == "All spells" then return true; end
  if mode == "Material required" then return plan.hasMaterial; end
  if mode == "No material" then return not plan.hasMaterial; end
  return plan.state ~= "ready" and plan.state ~= "none";
end

function refresh()
  if not initialized or updating then return; end
  local char = getDatabaseNode();
  if not char then return; end
  local mode = view.getValue();
  if not FILTERS[mode] then mode = "All spells"; end
  local shop = mode == "Shop catalog";
  local filter = (search.getValue() or ""):lower();
  local list = {};
  if shop then
    for key, entry in pairs(SpellComponentsData.items) do
      if entry.name:lower():find(filter, 1, true) then
        table.insert(list, { name = entry.name, key = key, label = SpellComponentsRules.money(entry.price) .. "  |  " .. (entry.native and "Core Rules" or entry.weight .. " lb") });
      end
    end
  else
    for _, power in ipairs(DB.getChildList(char, "powers")) do
      local name = DB.getValue(power, "name", "");
      if SpellComponentsInventory.isSpell(power) and name:lower():find(filter, 1, true) then
        local plan = SpellComponentsSelection.assess(power, char, options());
        if include(mode, plan) then
          local label = STATES[plan.state] or plan.state;
          if plan.spell and plan.spell.version ~= "" then label = label .. "  |  " .. plan.spell.version; end
          table.insert(list, { name = name, power = power, label = label });
        end
      end
    end
  end
  table.sort(list, function(a, b)
    if a.name == b.name then return tostring(a.power or a.key) < tostring(b.power or b.key); end
    return a.name:lower() < b.name:lower();
  end);
  for _, row in ipairs(rows.getWindows()) do row.close(); end
  for _, entry in ipairs(list) do
    local row = rows.createWindow();
    row.label.setValue(entry.name);
    row.state.setValue(entry.label);
    row.scPower, row.scKey = entry.power, entry.key;
  end
  if shop then
    notice.setValue(SpellComponents.getShopState() and "Shop open. Exchange uses equal-value diamonds of other denominations."
      or "The GM can open the component shop in Options.");
  else
    notice.setValue("");
  end
  displaySelected();
end

function selectRow(row)
  selection = row.scPower;
  itemKey = row.scKey;
  displaySelected();
end

function selectPower(power)
  if not initialized then return; end
  selection, itemKey = power, nil;
  updating = true;
  view.setValue("All spells");
  updating = false;
  refresh();
end

function displaySelected()
  if not initialized or updating then return; end
  local char = getDatabaseNode();
  local shop = view.getValue() == "Shop catalog";
  local item = itemKey and SpellComponentsData.items[itemKey];
  local open = SpellComponents.getShopState();
  buy.setVisible(shop and open and item ~= nil);
  exchange.setVisible(shop and open and item ~= nil and item.kind == "diamond");
  for _, control in ipairs({ optional, tradition, edition, exempt, cast, delayed_button }) do
    control.setVisible(not shop and selection ~= nil);
  end
  shop_for_spell.setVisible(not shop and selection ~= nil and SpellComponentsInventory.hasMaterial(selection));
  selected.setValue("");
  detail.setValue("");
  if shop and item then
    selected.setValue(item.name);
    local available = SpellComponents.catalogStock(itemKey);
    local weight = item.native and "Weight from the Core Rules item." or ("Weight " .. item.weight .. " lb each.");
    detail.setValue(string.format("Price %s each. Component value %s. %s\nStock %s. Catalog key %s.",
      SpellComponentsRules.money(item.price), SpellComponentsRules.money(item.value), weight,
      available < 0 and "unlimited" or tostring(available), itemKey));
  elseif not shop and selection then
    local name = DB.getValue(selection, "name", "");
    local plan = SpellComponentsSelection.assess(selection, char, options());
    selected.setValue(name);
    detail.setValue(SpellComponentsCast.describe(plan));
    updating = true;
    local focus = DB.getValue(selection, "spellcomponents.focus", "");
    tradition.setValue(focus == "" and "auto" or focus);
    local explicit = DB.getValue(selection, "spellcomponents.version", "");
    edition.setValue(explicit == "" and "auto" or explicit);
    updating = false;
    exempt.setText(DB.getValue(selection, "spellcomponents.exempt", 0) == 1 and "Item cast: On" or "Item cast: Off");
    delayed_button.setVisible(plan.spell ~= nil and (plan.spell.name == "Globe of Invulnerability"
      or plan.spell.name == "Drawmij's Instant Summons"));
  end
end

function toggleOptional()
  optionalUse = not optionalUse;
  optional.setText(optionalUse and "Optional use: On" or "Optional use: Off");
  displaySelected();
end

function changeFocus()
  if updating or not initialized or not selection then return; end
  local value = tradition.getValue();
  DB.setValue(selection, "spellcomponents.focus", "string", value);
  displaySelected();
end

function changeEdition()
  if updating or not initialized or not selection then return; end
  local value = edition.getValue();
  if value == "auto" then DB.deleteChild(selection, "spellcomponents.version");
  else DB.setValue(selection, "spellcomponents.version", "string", value); end
  displaySelected();
end

function toggleExempt()
  if not selection then return; end
  local on = DB.getValue(selection, "spellcomponents.exempt", 0) == 1;
  DB.setValue(selection, "spellcomponents.exempt", "number", on and 0 or 1);
  displaySelected();
end

function trade(mode)
  if not itemKey or busy then return; end
  busy = true;
  SpellComponents.submit(getDatabaseNode(), { op = mode, key = itemKey, amount = amount() }, function(ok, message)
    busy = false;
    notice.setValue(message);
    displaySelected();
  end);
end

function shopForSpell()
  if selection then SpellComponentsCatalog.openShop(getDatabaseNode(), selection); end
end

function castSpell()
  if selection then SpellComponentsCast.begin(selection, options()); end
end

function delayed()
  if not selection or busy then return; end
  busy = true;
  SpellComponents.submit(getDatabaseNode(), { op = "delayed", power = DB.getName(selection) }, function(ok, message)
    busy = false;
    notice.setValue(message);
  end);
end
