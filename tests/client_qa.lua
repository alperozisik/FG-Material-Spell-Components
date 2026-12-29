local char;
local phase;
local tested = 0;
local viewSeen = {};
local handBefore;
local locationBefore;

local function report(line)
  Debug.console("SC CLIENT QA", line);
  if char then DB.setValue(char, "spellcomponents.clientqa", "string", line); end
end

local function expect(condition, label)
  assert(condition, label);
  tested = tested + 1;
  report("PASS " .. tostring(tested) .. " " .. label);
end

local function safe(callback)
  return function(...)
    if phase == "failed" or phase == "complete" then return; end
    local ok, err = pcall(callback, ...);
    if not ok then
      phase = "failed";
      if handBefore then OptionsManager.setOption("SCMP_HANDS", handBefore); end
      if locationBefore then OptionsManager.setOption("SCMP_LOCATION", locationBefore); end
      report("FAILED " .. tostring(err));
    end
  end;
end

local function power(i)
  return DB.getChild(char, string.format("powers.id-%05d", i));
end

local function item(name)
  for _, row in ipairs(SpellComponentsInventory.snapshot(char)) do
    if row.name == name then return row.node; end
  end
end

local function dialog()
  return Interface.findWindow("spellcomponents_confirm", char);
end

local function state()
  return SpellComponentsCast.getDialog(char);
end

local function selected()
  local s = state();
  return s and SpellComponentsSelection.validate(s.context, s.picks) ~= nil;
end

local function useRemembered()
  phase = "reuse";
  PowerManagerCore.usePower(power(6));
  expect(dialog() == nil, "valid Remember bypasses the player picker while awaiting the host");
end

local function checkView()
  if phase ~= "summon" and phase ~= "reuse" then return; end
  for _, view in ipairs(DB.getChildList("quicksummon_views")) do
    local cast = DB.getValue(view, "castid", "");
    if DB.getValue(view, "state", "") == "open" and DB.getValue(view, "character", "") == DB.getPath(char)
        and cast ~= "" and not viewSeen[cast] then
      viewSeen[cast] = true;
      if phase == "summon" then
        expect(not state(), "Quick Summon receives the player cast after approval");
        useRemembered();
      else
        expect(not state(), "remembered selection forwards through the host");
        local pouch = assert(item("Component Pouch"));
        DB.setValue(pouch, "location", "string", "");
        DB.setValue(pouch, "location", "string", "Belt");
        PowerManager5E.performPowerAction(DB.getChild(power(6), "actions.id-00001"));
        expect(dialog() ~= nil and not next(state().picks), "moving the container invalidates Remember from the player client");
        dialog().close();
        expect(DB.getValue(item("Filled Gilded Acorn (200 gp)"), "count", 0) == 1, "reusable material remains on the player");
        OptionsManager.setOption("SCMP_HANDS", handBefore);
        OptionsManager.setOption("SCMP_LOCATION", locationBefore);
        phase = "complete";
        report("SUCCESS " .. tostring(tested));
      end
      return;
    end
  end
end

local function confirmSummon()
  local sword = assert(item("Greatsword"));
  DB.setValue(sword, "carried", "number", 1);
  OptionsManager.setOption("SCMP_HANDS", "off");
  OptionsManager.setOption("SCMP_LOCATION", "off");
  PowerManagerCore.usePower(power(6));
  local open = dialog();
  expect(open ~= nil and #DB.getChildList("quicksummon_views") == 0, "player sees components before Quick Summon");
  open.autoSelect();
  expect(selected() and #DB.getChildList("quicksummon_views") == 0, "player Auto Select does not start Quick Summon");
  state().remember = true;
  SpellComponentsCast.confirmDialog(state(), safe(function(ok, message)
    expect(ok, "host approved reusable acorn: " .. tostring(message));
    open.close();
    phase = "summon";
  end));
end

local function buyDiamond()
  local balance = DB.getValue(char, "coins.id-00001.amount", 0);
  SpellComponents.submit(char, { op = "buy", key = "diamond_30000" }, safe(function(ok, message)
    expect(ok, "host approved player purchase: " .. tostring(message));
    local diamond = assert(item("Diamond (300 gp)"), "diamond not synchronized");
    DB.setValue(diamond, "carried", "number", 2);
    DB.setValue(diamond, "location", "string", "Backpack");
    expect(DB.getValue(char, "coins.id-00001.amount", 0) == balance - 300, "player balance synchronized after purchase");
    OptionsManager.setOption("SCMP_HANDS", "off");
    OptionsManager.setOption("SCMP_LOCATION", "off");
    PowerManagerCore.usePower(power(2));
    local open = dialog();
    expect(open ~= nil and not selected(), "Revivify picker waits for a valid selection");
    OptionsManager.setOption("SCMP_LOCATION", "on");
    open.refresh(); open.autoSelect();
    expect(not selected(), "ignoring location alone still requires a hand");
    OptionsManager.setOption("SCMP_LOCATION", "off");
    OptionsManager.setOption("SCMP_HANDS", "on");
    open.refresh(); open.autoSelect();
    expect(not selected(), "ignoring hands alone still requires accessible location");
    OptionsManager.setOption("SCMP_LOCATION", "on");
    open.refresh(); open.autoSelect();
    expect(selected() and DB.getValue(diamond, "count", 0) == 1, "both overrides allow selection without consuming the diamond");
    SpellComponentsCast.confirmDialog(state(), safe(function(approved, note)
      expect(approved, "host accepted the player's material approval: " .. tostring(note));
      expect(DB.getValue(diamond, "count", 0) == 0, "diamond consumption synchronized to the player");
      expect(DB.getValue(char, "powermeta.spellslots3.used", 0) == 0, "material approval leaves slots for the downstream cast");
      open.close();
      confirmSummon();
    end));
  end));
end

local function onActivation(identity, user, active)
  if phase or not active or user ~= User.getUsername() then return; end
  local node = DB.findNode("charsheet." .. identity);
  if not node or DB.getValue(node, "name", "") ~= "Component LAN Test Cleric" then return; end
  char = node;
  phase = "purchase";
  handBefore = OptionsManager.getOption("SCMP_HANDS");
  locationBefore = OptionsManager.getOption("SCMP_LOCATION");
  expect(not Session.IsHost, "player is a separate connected Fantasy Grounds client");
  local name = SpellComponentsData.moduleName;
  local module = Module.getModuleInfo(name);
  expect(module ~= nil, "shared material module is visible to the player");
  if not module.loaded then Module.activate(name); end
  local book = StoryIndexManager.getBookIndexNode(name);
  expect(book ~= nil, "shared material book is indexed for the player");
  expect(DB.findNode("reference.refmanualdata.component_catalogue@" .. name) ~= nil, "player can open catalogue page");
  buyDiamond();
end

local function hostReport(node)
  local line = DB.getValue(DB.getParent(node), "clientqa", "");
  Debug.console("SC CLIENT QA HOST", line);
  if line:find("both overrides allow selection", 1, true) then
    local localOptions = OptionsManager.getOption("SCMP_HANDS") == "off" and OptionsManager.getOption("SCMP_LOCATION") == "off";
    DB.setValue(DB.getParent(node), "clientqa_host", "string", localOptions and "PASS host options stayed off" or "FAILED host options changed");
    Debug.console("SC CLIENT QA HOST", localOptions and "PASS host options stayed off" or "FAILED host options changed");
  end
end

local function auditCoreItems()
  local available = {};
  local equivalents = {};
  for _, data in pairs(SpellComponentsData.items) do equivalents[data.kind .. "|" .. data.value] = data; end
  local stock = { ["diamond"] = true, ["ruby"] = true, ["pearl"] = true, ["opal"] = true, ["moonstone"] = true, ["sapphire"] = true };
  for _, mapping in ipairs(RecordDataManager.getDataPaths("item")) do
    for _, node in ipairs(DB.getChildrenGlobal(mapping)) do
      local module = DB.getModule(node) or "";
      if module == "WOTC50DMG" or module == "DD Dungeon Masters Guide" or module == "DD Dungeon Masters Guide - Players"
          or module == "WOTC50PHB" or module == "DD PHB Deluxe" then
        local row = SpellComponentsInventory.describeItem(node);
        if stock[row.kind] or row.normalName:match("^dagger") then
          Debug.console("SC CORE ITEM", module, row.name, row.kind, row.value);
        end
        local equivalent = equivalents[row.kind .. "|" .. row.value];
        if equivalent then Debug.console("SC STOCK MATCH", module, row.name, equivalent.name, equivalent.native); end
        available[row.normalName] = true;
      end
    end
  end
  local catalog = SpellComponentsCatalog.build();
  Debug.console("SC INDEX QA", "matching rows", #catalog);
  for _, entry in ipairs(catalog) do
    assert(DB.findNode(entry.spellPath), "Catalogue emitted an unresolved spell source link");
    assert(not entry.spell:find("Booming Blade", 1, true), "Generic weapon requirement leaked into the catalogue");
  end
  local module = SpellComponentsData.moduleName;
  Debug.console("SC BOOK QA", "book index", StoryIndexManager.getBookIndexNode(module) ~= nil);
  for _, data in pairs(SpellComponentsData.items) do
    if data.native then Debug.console("SC CORE STOCK", data.name, SpellComponentsInventory.findStockRecord(data) ~= nil); end
  end
end

local function showcaseCatalogue(picker, shopper)
  local baseline = #picker.results.getWindows();
  local pages = picker;
  assert(picker.page_info.isVisible() and pages.page_next.isVisible() and not pages.page_prev.isVisible());
  pages.page_end.onButtonPress();
  assert(not pages.page_next.isVisible() and pages.page_start.isVisible());
  pages.page_start.onButtonPress();
  assert(pages.page_next.isVisible() and not pages.page_prev.isVisible());
  picker.search.setValue("rOpE SnArE 1 gP");
  assert(picker.search.getAppliedQuery() == "" and #picker.results.getWindows() == baseline, "Typing applied the draft search");
  picker.search.onEnter();
  assert(picker.search.getAppliedQuery() == "rOpE SnArE 1 gP" and not picker.page_info.isVisible());

  local found;
  for _, row in ipairs(picker.results.getWindows()) do
    if row.item_name.getValue() == "Rope" and row.item_price.getValue() == "1" then found = row; break; end
  end
  assert(found and tonumber(found.item_weight.getValue()) == 5, "Catalogue search did not return the original Rope price and weight");
  local spellClass, spellPath = found.spell_link.getValue();
  local spell = assert(DB.findNode(spellPath), "Spell shortcut does not address a loaded source record");
  assert(DB.getValue(spell, "name", "") == "Snare" and not spellPath:find("charsheet", 1, true));
  found.spell_link.activate();
  local spellWindow = assert(Interface.findWindow(spellClass, spellPath), "The spell shortcut did not open its source window");
  spellWindow.close();
  picker.search.setValue("reViVify DiAmOnD");
  picker.search.onEnter();
  picker.price_heading.onButtonPress();
  local cheapest = tonumber(picker.results.getWindows()[1].item_price.getValue());
  picker.price_heading.onButtonPress();
  local highest = tonumber(picker.results.getWindows()[1].item_price.getValue());
  assert(cheapest and highest and highest > cheapest, "Unit price header did not reverse numeric ordering");
  Debug.console("SC TABLE QA", "PASS Enter-only catalogue query, native paging, weight, price sorting and loaded spell link", cheapest, highest);

  local power = DB.getChild(shopper, "powers.id-00007");
  SpellComponentsCatalog.openShop(shopper, power);
  local shop = assert(Interface.findWindow("material_components_spell_shop", ""), "Per-spell shop did not open");
  assert(shop.spell_choice.getValue() == DB.getName(power), "Per-spell shop did not select the current spell");
  shop.search.setValue("DaGgEr 2 GP");
  shop.search.onEnter();
  local dagger;
  for _, row in ipairs(shop.results.getWindows()) do
    if row.item_name.getValue() == "Dagger" and row.item_price.getValue() == "2 gp" then dagger = row; break; end
  end
  assert(dagger, "The original Dagger did not remain available for the named spell");
  shop.close();
  Debug.console("SC SHOP QA", "PASS separate per-spell shop uses the original item and price");
end

local function castDialogQA(shopper)
  local fireball = DB.getChild(shopper, "powers.id-00005");
  local characterPath = DB.getPath(shopper);
  local function openCast(power)
    PowerManager5E.performPowerAction(DB.getChild(power, "actions.id-00001"));
    return Interface.findWindow("spellcomponents_confirm", characterPath);
  end
  local picker = assert(openCast(fireball), "Ordinary spell Cast did not open the picker");
  local class, record = picker.spell_link.getValue();
  assert(class == "power" and record == DB.getPath(fireball), "Cast link does not address the character’s spell");
  local rows = picker.requirements.getWindows();
  assert(#rows == 2 and rows[1].marker.isVisible() and not picker.use_materials.isVisible());
  local function pouch()
    for _, row in ipairs(picker.material_rows.getWindows()) do
      if row.name_label.getValue() == "Component Pouch" then return row; end
    end
    error("The component pouch is absent from the free requirement");
  end
  -- This playtest character may have equipment in a bag or both hands occupied after manual testing.
  picker.ignore_availability.setValue(1);
  rows = picker.requirements.getWindows();
  pouch().more.onButtonPress();
  assert(rows[1].checked.isVisible() and not rows[2].checked.isVisible() and not picker.use_materials.isVisible());
  rows[2].activate();
  pouch().more.onButtonPress();
  assert(rows[2].checked.isVisible() and picker.use_materials.isVisible());
  pouch().less.onButtonPress();
  assert(not rows[2].checked.isVisible() and not picker.use_materials.isVisible());
  picker.autoSelect();
  assert(picker.use_materials.isVisible(), "Auto Select did not validate all material requirements");
  picker.close();
  Debug.console("SC CAST QA", "PASS Action spell link, two requirements, shared pouch, plus and minus, and Use Materials visibility");
end
local function inventoryReportQA(shopper)
  Interface.openWindow("charsheet", shopper);
  local report = SpellComponentsInventoryReport.open(shopper);
  local function snareRow()
    for _, row in ipairs(report.spells_list.getWindows()) do
      if row.spell_name.getValue():match("^Snare") then return row; end
    end
  end
  local snare = assert(snareRow(), "Snare is absent from the report");
  local before = tonumber(snare.casts.getValue());
  local row = snare.materials.getWindows()[1];
  local kind, class, record;
  local drag = {
    setType = function(value) kind = value; end,
    setDescription = function() end,
    setShortcutData = function(c, r) class, record = c, r; end,
    getType = function() return kind; end,
    getShortcutData = function() return class, record; end,
  };
  local text = row.material.isVisible() and row.material or row.stored_material.isVisible() and row.stored_material or row.missing_material;
  assert(text.onDragStart(1, 0, 0, drag), "The material row did not produce a drag shortcut");
  assert(class == "item" and DB.findNode(record), "Rope shortcut does not address an original item");
  assert(ItemManager.handleAnyDrop(shopper, drag), "FG Inventory rejected the material shortcut");
  report.refresh();
  local after = tonumber(snareRow().casts.getValue());
  assert(after == before + 2, string.format("Refresh did not find two more Snare casts (%s -> %s)", before, tostring(after)));
  Debug.console("SC INVENTORY QA", "PASS original item shortcut, native Inventory drop and Refresh", record, before, after);
  local previous = OptionsManager.getOption("SCMP_REPORT_LAYOUT");
  local ok, problem = pcall(function()
    assert(OptionsManager.getOptionLabel("SCMP_REPORT_LAYOUT") == "Check Material Components (Inventory)", "The Settings option is missing its label");
    assert(OptionsManager.getOptionValueLabel("SCMP_REPORT_LAYOUT", "compact") == "Compact", "The Compact option is missing its label");
    assert(OptionsManager.getOptionValueLabel("SCMP_REPORT_LAYOUT", "wide") == "Wide", "The Wide option is missing its label");
    OptionsManager.setOption("SCMP_REPORT_LAYOUT", "compact");
    report.search.setValue("rEvIvIfY DIAMOND (0)");
    report.search.onEnter();
    local rows = report.spells_list.getWindows();
    assert(#rows == 3 and not report.missing_heading.isVisible(), "Compact search did not narrow to the Revivify records");
    report.spell_heading.onButtonPress();
    local first = report.spells_list.getWindows()[2].spell_name.getValue();
    report.spell_heading.onButtonPress();
    assert(first ~= report.spells_list.getWindows()[2].spell_name.getValue(), "Spell heading did not reverse the sort");
    OptionsManager.setOption("SCMP_REPORT_LAYOUT", "wide");
    rows = report.spells_list.getWindows();
    assert(report.stored_heading.isVisible() and report.missing_heading.isVisible(), "Wide did not show all material headings");
    local material = rows[2].materials.getWindows()[1];
    assert(material.missing_material.isVisible() and not material.material.isVisible(), "Missing material was not in its Wide column");
    report.missing_heading.onButtonPress();
  end);
  OptionsManager.setOption("SCMP_REPORT_LAYOUT", previous);
  report.search.clearQuery();
  assert(ok, problem);
  Debug.console("SC TABLE QA", "PASS inventory query, sorting and live Compact / Wide switch");
end
function onTabletopInit()
  if Session.IsHost then
    DB.addHandler("charsheet.id-00001.spellcomponents.clientqa", "onUpdate", hostReport);
    for _, node in ipairs(DB.getChildrenGlobal("item")) do
      if DB.getModule(node) == SpellComponentsData.moduleName then
        assert(DB.getCategory(node) == "Material Components", "A module item has the wrong Items group");
      end
    end
    Debug.console("SC INDEX QA", "PASS module group name on loaded records and earlier campaign edits");
    auditCoreItems();
    local items = RecordManager.openRecordIndex("item");
    local buttons = items and items.sub_buttons and items.sub_buttons.subwindow;
    Debug.console("SC INDEX QA", "Items toolbar button", buttons and buttons.button_custom6 ~= nil);
    SpellComponentsCatalog.open();
    local picker = Interface.findWindow("material_components_catalog", "");
    Debug.console("SC INDEX QA", "catalogue window renders rows", picker and #picker.results.getWindows() > 0);
    local shopper = DB.findNode("charsheet.id-00001");
    showcaseCatalogue(picker, shopper);
    picker.close();
    castDialogQA(shopper);
    if SpellComponentsInventoryReport then
      local rows = SpellComponentsInventoryReport.build(shopper);
      Debug.console("SC INVENTORY QA", "material spell rows", #rows);
      inventoryReportQA(shopper);
    end
    return;
  end
  DB.addHandler("quicksummon_views.*", "onChildUpdate", safe(checkView));
  DB.addHandler("quicksummon_views.*", "onChildAdded", safe(checkView));
  User.addEventHandler("onIdentityActivation", safe(onActivation));
end
