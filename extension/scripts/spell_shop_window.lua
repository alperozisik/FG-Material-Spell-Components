local PAGE_SIZE = 50;
local BROWSE = "browse";
local ALL = "all";
local records, signatures, catalogue;
local character, power, shopping, selected;
local matches = {};
local page = 1;
local updating = true;
local busy = false;
local sortColumn, descending;

local function setChoices(control, default, label, choices, previous)
  control.clear();
  control.add(default, label);
  local chosen = default;
  for _, choice in ipairs(choices) do
    control.add(choice.id, choice.name);
    if choice.id == previous then chosen = previous; end
  end
  control.setValue(chosen);
end

local function sortedChoices(choices)
  table.sort(choices, function(a, b)
    if a.name ~= b.name then return a.name:lower() < b.name:lower(); end
    return a.id < b.id;
  end);
  return choices;
end

local function activeCharacters()
  local choices = {};
  local identity = User.getCurrentIdentity();
  for _, node in ipairs(DB.getChildList("charsheet")) do
    local id = DB.getName(node);
    if Session.IsHost or id == identity or DB.isOwner(node) then
      table.insert(choices, { id = id, name = DB.getValue(node, "name", id) });
    end
  end
  return sortedChoices(choices), identity;
end

local function populateSpells(previous)
  local spells = {};
  if character then
    for _, node in ipairs(DB.getChildList(character, "powers")) do
      if SpellComponentsInventory.isSpell(node) then
        local id = DB.getName(node);
        local label = DB.getValue(node, "name", id);
        local spell = SpellComponentsInventory.getSpell(node);
        if spell then label = label .. " (" .. spell.version .. ")"; end
        table.insert(spells, { id = id, name = label });
      end
    end
  end
  setChoices(spell_choice, ALL, character and "All spells / browse items" or "Choose a character for My Spells",
    sortedChoices(spells), previous);
  spell_choice.setReadOnly(character == nil);
end

local function rebuild(resetGroup)
  updating = true;
  power = character and DB.getChild(character, "powers." .. spell_choice.getValue());
  shopping = power and SpellComponentsCatalog.shopping(power, character, units.getValue(), records);
  local options, lines = {}, {};
  if shopping then
    for index, requirement in ipairs(shopping.groups) do
      local availability = requirement.owned and "In inventory" or "Needed";
      if requirement.count == 0 then availability = availability .. " / no loaded item matches"; end
      table.insert(lines, string.format("%d. %s  [%s]", index, requirement.label, availability));
      table.insert(options, { id = tostring(index), name = tostring(index) .. ". " .. requirement.label });
    end
    if shopping.problem then table.insert(lines, shopping.problem); end
    if #lines == 0 then table.insert(lines, "This spell has no material requirements."); end
  else
    table.insert(lines, character and "Choose one of this character's spells to see its materials and shop."
      or "Browse materials from loaded modules. Choose a character to shop for their spells.");
    if not catalogue then catalogue = SpellComponentsCatalog.build(records, signatures); end
  end
  summary.setValue(table.concat(lines, "\n"));
  setChoices(component_choice, ALL, "All requirements", options, not resetGroup and component_choice.getValue());
  component_choice.setReadOnly(#options < 2);
  units.setVisible(shopping and shopping.variable == true or false);
  units_label.setVisible(units.isVisible());
  selected = nil;
  updating = false;
  filter();
end

function onInit()
  units.setValue(1);
  quantity.setValue(1);
  Module.addEventHandler("onModuleLoad", refresh);
  Module.addEventHandler("onModuleUnload", refresh);
  OptionsManager.registerCallback("SCMP_SHOP", updatePurchase);
  refresh();
end

function onClose()
  Module.removeEventHandler("onModuleLoad", refresh);
  Module.removeEventHandler("onModuleUnload", refresh);
  OptionsManager.unregisterCallback("SCMP_SHOP", updatePurchase);
end

function refresh()
  updating = true;
  local choices, identity = activeCharacters();
  local current = character_choice.getValue();
  if not current or current == "" then current = (identity and identity ~= "" and identity) or (#choices == 1 and choices[1].id); end
  setChoices(character_choice, BROWSE, "Browse catalogue", choices, current);
  local id = character_choice.getValue();
  character = id ~= BROWSE and DB.findNode("charsheet." .. id) or nil;
  populateSpells(spell_choice.getValue());
  records, signatures = SpellComponentsCatalog.loadedItems();
  catalogue = nil;
  rebuild(false);
end

function selectSpell(char, selectedPower)
  character_choice.setValue(DB.getName(char));
  changeCharacter();
  spell_choice.setValue(DB.getName(selectedPower));
  changeSpell();
end

function changeCharacter()
  if updating then return; end
  updating = true;
  local id = character_choice.getValue();
  character = id ~= BROWSE and DB.findNode("charsheet." .. id) or nil;
  populateSpells();
  units.setValue(1);
  search.clearQuery();
  notice.setValue("");
  rebuild(true);
end

function changeSpell()
  if updating then return; end
  updating = true;
  units.setValue(1);
  search.clearQuery();
  notice.setValue("");
  rebuild(true);
end

function changeUnits()
  if not updating then rebuild(false); end
end

function filter()
  if updating then return; end
  local group = shopping and tonumber(component_choice.getValue()) or nil;
  if (shopping and sortColumn == "spell") or (not shopping and (sortColumn == "requirement" or sortColumn == "price")) then
    sortColumn, descending = nil, false;
  end
  matches = SpellComponentsCatalog.filterRows(shopping and shopping.offers or catalogue, search.getAppliedQuery(),
    group, sortColumn, descending);
  if selected then
    local visible = false;
    for _, entry in ipairs(matches) do
      if entry == selected then visible = true; break; end
    end
    if not visible then selected = nil; end
  end
  page = 1;
  render();
end

function sortBy(column)
  if column == "detail" then column = shopping and "requirement" or "spell"; end
  descending = sortColumn == column and not descending;
  sortColumn = column;
  filter();
end

function handlePageStart() page = 1; render(); end
function handlePagePrev() page = page - 1; render(); end
function handlePageNext() page = page + 1; render(); end
function handlePageEnd() page = math.ceil(#matches / PAGE_SIZE); render(); end

function selectOffer(index)
  if busy then return; end
  selected = matches[index];
  if not selected or not shopping then return; end
  quantity.setValue(math.min(100, selected.quantity));
  notice.setValue("");
  render();
end

function updatePurchase()
  if updating then return; end
  local count = quantity.getValue();
  local open = SpellComponents.getShopState();
  local available = selected and selected.stockKey and SpellComponents.catalogStock(selected.stockKey) or -1;
  local shown = shopping ~= nil;
  buy.setVisible(shown);
  quantity.setVisible(shown);
  quantity_label.setVisible(shown);
  purchase_summary.setVisible(shown);
  local enabled = shown and selected and selected.price and open and not busy and count >= 1 and count <= 100
    and (available < 0 or count <= available);
  buy.setEnabled(not not enabled);
  if not shown then return; end
  if not selected then
    purchase_summary.setValue(open and "Select an item to buy." or "The component shop is closed.");
  else
    local detail = selected.price and SpellComponentsRules.money(selected.price * count) or "Ask GM for price";
    if not open then detail = detail .. " / Shop closed";
    elseif available >= 0 and count > available then detail = detail .. " / Stock: " .. available; end
    purchase_summary.setValue(selected.name .. "  |  " .. detail);
  end
end

function buySelection()
  if not shopping or not selected or not selected.price or busy or not SpellComponents.getShopState() then return; end
  busy = true;
  updatePurchase();
  local request = { op = "buyspell", power = DB.getName(power), record = selected.path,
    unitPrice = selected.price, units = units.getValue(), amount = quantity.getValue() };
  SpellComponents.submit(character, request, function(ok, message)
    busy = false;
    if ok then rebuild(false); end
    notice.setValue(message or "");
    updatePurchase();
  end);
end

function render()
  local pages = math.max(1, math.ceil(#matches / PAGE_SIZE));
  page = math.max(1, math.min(page, pages));
  for _, row in ipairs(results.getWindows()) do row.close(); end
  for index = 1 + (page - 1) * PAGE_SIZE, math.min(#matches, page * PAGE_SIZE) do
    local entry = matches[index];
    local row = results.createWindow();
    row.item_name.setValue(entry.name);
    row.item_name.setTooltipText(entry.source);
    row.spell_name.setValue(shopping and (entry.group .. ". " .. entry.requirement) or entry.spell);
    row.spell_name.setTooltipText(shopping and row.spell_name.getValue() or entry.spell);
    row.item_link.setValue("item", entry.path);
    row.item_price.setVisible(shopping ~= nil);
    row.pick.setVisible(shopping ~= nil);
    if shopping then
      row.item_price.setValue(SpellComponentsCatalog.priceText(entry.price));
      row.pick.setText(selected == entry and "Selected" or "Select");
      row.pick.setOffer(index);
    end
  end
  price_heading.setVisible(shopping ~= nil);
  local title = SpellComponentsTable.heading;
  item_heading.setValue(title("Item", "name", sortColumn, descending));
  spell_heading.setValue(title(shopping and "Material requirement" or "Spell", shopping and "requirement" or "spell", sortColumn, descending));
  price_heading.setValue(title("Unit price", "price", sortColumn, descending));
  SpellComponentsTable.updatePaging(self, page, pages);
  results.setAnchor("bottom", nil, "bottom", "absolute", pages > 1 and -152 or -121);
  updatePurchase();
end
