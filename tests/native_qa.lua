local tested = 0;

local function expect(condition, label)
  assert(condition, label);
  tested = tested + 1;
  Debug.console("SC QA PASS", label);
end

local function request(char, data, expected, label)
  local received, answer, note;
  SpellComponents.submit(char, data, function(ok, message) received, answer, note = true, ok, message; end);
  expect(received and answer == expected, label .. " / " .. tostring(note));
end

local function actualItem(char, key)
  for _, row in ipairs(SpellComponentsInventory.snapshot(char)) do if row.key == key then return row.node; end end
end

local function item(char, name, category, subtype, location)
  local node = DB.createChild(DB.createChild(char, "inventorylist"));
  DB.setValue(node, "name", "string", name);
  DB.setValue(node, "type", "string", category);
  DB.setValue(node, "subtype", "string", subtype);
  DB.setValue(node, "count", "number", 1);
  DB.setValue(node, "carried", "number", 2);
  DB.setValue(node, "location", "string", location or "");
  return node;
end

function onTabletopInit()
  if not Session.IsHost or DB.getValue("spellcomponents_test.enabled", 0) ~= 1 then return; end
  local char = DB.findNode("charsheet.id-00001");
  if not char or DB.getValue(char, "name", "") ~= "Component Test Cleric" then return; end
  local function qty(node) return node and DB.getValue(node, "count", 0) or 0; end
  local function power(n) return DB.getChild(char, string.format("powers.id-%05d", n)); end
  local function equip(node, state) DB.setValue(node, "carried", "number", state or 2); end
  local function locate(node, text) DB.setValue(node, "location", "string", text); end
  local function setup(record, opts) return SpellComponentsSelection.build(record, char, opts or {}); end
  local function auto(ctx) return SpellComponentsSelection.autoSelect(ctx); end
  local function ready(record, opts)
    local ctx = setup(record, opts);
    return SpellComponentsSelection.validate(ctx, auto(ctx)) ~= nil;
  end
  local ok, err = pcall(function()
    if Module then
      local module = Module.getModuleInfo(SpellComponentsData.moduleName);
      expect(module and module.loaded, "player module loaded");
      local book = StoryIndexManager.getBookIndexNode(SpellComponentsData.moduleName);
      expect(book ~= nil, "module appears in the native Books index");
      local guide = DB.findNode("reference.refmanualdata.using_materials@" .. SpellComponentsData.moduleName);
      expect(guide ~= nil, "player guide opens from the module");
    end
    local legacy, modern, raise, identify, fire = power(1), power(2), power(3), power(4), power(5);
    expect(not ready(modern), "no diamond");
    request(char, { op = "buy", key = "diamond_10000", amount = 3 }, true, "buy small diamonds");
    local small = assert(actualItem(char, "diamond_10000"));
    expect(DB.getValue(small, "weight", 0) > 0, "positive FG item weight");
    equip(small);
    expect(ready(legacy), "legacy pooled diamond");
    expect(not ready(modern), "modern requires a single gemstone");
    request(char, { op = "use", power = DB.getName(modern), picks = auto(setup(legacy)) }, false, "host rejects wrong denomination");
    expect(qty(small) == 3, "invalid approval spends nothing");
    request(char, { op = "exchange", key = "diamond_30000" }, true, "exchange equal value");
    local diamond = assert(actualItem(char, "diamond_30000"));
    expect(qty(small) == 0 and qty(diamond) == 1, "exchange preserves 300 gp value");
    expect(not ready(modern) and ready(modern, { ignoreAll = true }), "availability override bypasses equipment");
    expect(not ready(modern, { ignoreLocation = true }), "location preference still enforces equipped");
    equip(diamond);
    local ds = setup(modern);
    local picked = auto(ds);
    expect(picked[1][DB.getPath(diamond)] == 1 and qty(diamond) == 1, "Auto Select prepares a choice without spending");
    local diamondPath = DB.getPath(diamond);
    request(char, { op = "use", power = DB.getName(modern), picks = picked }, true, "confirm diamond");
    expect(qty(DB.findNode(diamondPath)) == 0 and DB.getValue(char, "powermeta.spellslots3.used", 0) == 0, "material spent and level 3 slots untouched");
    request(char, { op = "buy", key = "diamond_50000" }, true, "buy large diamond");
    local large = assert(actualItem(char, "diamond_50000")); equip(large);
    local backpack = item(char, "Backpack", "Adventuring Gear", "");
    local bag = item(char, "Bag of Holding", "Wondrous item", "");
    locate(large, DB.getValue(backpack, "name", ""));
    expect(not ready(raise) and ready(raise, { ignoreLocation = true }), "backpack needs retrieval or a location override");
    locate(large, DB.getValue(bag, "name", ""));
    expect(not ready(raise), "Bag of Holding needs retrieval");
    request(char, { op = "buy", key = "componentpouch_2500" }, false, "standard pouch is omitted from the component shop");
    item(char, "Belt", "Adventuring Gear", "Standard", "Torso");
    local storedPouch = item(char, "Component Pouch", "Adventuring Gear", "Standard", "Bag of Holding");
    local pouch = item(char, "Component Pouch", "Adventuring Gear", "Standard", "Belt");
    locate(large, DB.getValue(pouch, "name", ""));
    expect(ready(raise), "same-name pouch in a bag does not obscure the worn pouch, even with an item named Belt");
    equip(large, 1);
    expect(ready(raise), "an equipped worn pouch makes its Carried materials ready");
    equip(large, 0);
    expect(not ready(raise), "a material marked None stays unavailable even if its location is an equipped pouch");
    equip(large, 1);
    locate(pouch, "Backpack");
    expect(not ready(raise), "same-name pouches in storage still require retrieval");
    expect(ready(raise, { ignoreLocation = true }), "a material in an equipped stored pouch is usable when retrieval is ignored");
    local belt = item(char, "Belt of Hill Giant Strength", "Wondrous item", "", "Waist");
    locate(pouch, DB.getValue(belt, "name", ""));
    expect(ready(raise), "an equipped component pouch on an equipped named belt stays reachable");
    for _, slot in ipairs({ "", "Torso", "Belly", "Hips", "Across the chest", "Over the shoulder" }) do
      locate(belt, slot);
      expect(ready(raise), "a pouch stays reachable on an equipped belt worn at " .. (slot == "" and "a blank location" or slot));
    end
    locate(belt, "Right Hand");
    expect(not ready(raise), "a belt held in a hand does not count as worn");
    item(char, "Chest", "Adventuring Gear", "");
    locate(belt, "Chest");
    expect(not ready(raise), "a named storage chest takes precedence over the body location");
    locate(belt, "Torso");
    equip(belt, 1);
    expect(not ready(raise), "an unequipped belt does not make its pouch reachable");
    equip(belt);
    locate(belt, "Backpack");
    expect(not ready(raise), "a belt inside a backpack is not worn");
    locate(belt, "Waist");
    DB.setValue(pouch, "name", "string", "Component Pouch (Worn)");
    locate(large, DB.getValue(pouch, "name", ""));
    expect(ready(raise), "renamed pouches keep component pouch behavior");
    DB.deleteNode(storedPouch);
    DB.setValue(pouch, "name", "string", "Component Pouch");
    locate(large, DB.getValue(pouch, "name", ""));
    locate(pouch, "Belt");
    equip(pouch, 1);
    expect(not ready(raise, { ignoreLocation = true }), "a Carried material still needs an equipped pouch");
    equip(pouch);
    local sword = item(char, "Longsword", "Weapon", "Martial Melee");
    local shield = item(char, "Shield", "Armor", "Shield");
    expect(not ready(raise) and ready(raise, { ignoreHands = true }), "both hands occupied unless hand preference overrides");

    local feat = DB.createChild(DB.createChild(char, "featlist"));
    DB.setValue(feat, "name", "string", "War Caster");
    local savedShieldMode = OptionsManager.getOption("SCMP_WAR_CASTER_SHIELD") or "default";
    OptionsManager.setOption("SCMP_WAR_CASTER_SHIELD", "default");
    expect(not ready(raise), "Default keeps the material hand check for War Caster");
    OptionsManager.setOption("SCMP_WAR_CASTER_SHIELD", "onlyms");
    expect(ready(raise), "Only M and S permits both hands occupied for War Caster with an equipped shield");
    request(char, { op = "use", power = DB.getName(raise), picks = auto(setup(raise)), removeConsumed = false }, true,
      "host accepts S and M with Only M and S");
    expect(qty(large) == 1, "disabling inventory removal still keeps the component when casting with War Caster");
    locate(large, "Backpack");
    expect(not ready(raise), "War Caster does not make a stored material accessible");
    locate(large, DB.getValue(pouch, "name", ""));
    equip(large, 1);
    expect(ready(raise), "War Caster can use a Carried material inside an equipped pouch");
    locate(large, "");
    expect(not ready(raise), "War Caster still requires a loose material to be equipped");
    locate(large, DB.getValue(pouch, "name", ""));
    equip(large);
    local diamondValue = DB.getValue(large, "sc_value", 0);
    DB.setValue(large, "sc_value", "number", 30000);
    expect(not ready(raise), "War Caster still requires a diamond of sufficient value");
    DB.setValue(large, "sc_value", "number", diamondValue);

    local feather = DB.createChild(DB.createChild(char, "powers"));
    DB.setValue(feather, "name", "string", "Feather Fall");
    DB.setValue(feather, "level", "number", 1);
    DB.setValue(feather, "version", "string", "2014");
    DB.setValue(feather, "components", "string", "V, M (a small feather or piece of down)");
    expect(not ready(feather), "Legacy Feather Fall requires access to M with both hands occupied");
    DB.setValue(feather, "version", "string", "2024");
    expect(not ready(feather) and ready(feather, { ignoreHands = true }), "2024 Feather Fall uses the normal hand check");
    request(char, { op = "use", power = DB.getName(feather), picks = auto(setup(feather, { ignoreHands = true })) }, false,
      "host enforces the normal hand check for a spell with M and no S");
    DB.setValue(feather, "components", "string", "V, S, M (a small feather or piece of down)");
    expect(ready(feather), "the edited Actions spell determines whether S is required");
    DB.setValue(feather, "components", "string", "V, M (a small feather or piece of down)");
    OptionsManager.setOption("SCMP_WAR_CASTER_SHIELD", "freehand");
    expect(ready(feather), "Free Hand counts the shield hand as available for M without S");
    request(char, { op = "use", power = DB.getName(feather), picks = auto(setup(feather)) }, true,
      "host accepts M without S with Free Hand");
    expect(ready(raise), "Free Hand also works for S and M with a valid material");
    locate(large, "Backpack");
    expect(not ready(raise), "Free Hand still checks component location");
    locate(large, DB.getValue(pouch, "name", ""));
    locate(sword, "Both Hands");
    expect(not ready(feather), "Free Hand removes shield occupancy only");
    OptionsManager.setOption("SCMP_WAR_CASTER_SHIELD", "onlyms");
    equip(shield, 1);
    expect(not ready(raise), "Only M and S requires an equipped shield");
    DB.deleteNode(feat);
    locate(sword, "");
    equip(shield);
    OptionsManager.setOption("SCMP_WAR_CASTER_SHIELD", "freehand");
    expect(not ready(feather), "Free Hand still requires the War Caster feat");
    DB.deleteNode(feather);

    OptionsManager.setOption("SCMP_WAR_CASTER_SHIELD", "default");
    local light = DB.createChild(DB.createChild(char, "powers"));
    DB.setValue(light, "name", "string", "Light");
    DB.setValue(light, "level", "number", 0);
    DB.setValue(light, "version", "string", "2024");
    DB.setValue(light, "components", "string", "V, M (a firefly or phosphorescent moss)");
    local emblem = item(char, "Emblem", "Adventuring Gear", "");
    local looseEmblem = setup(light).candidates[1].byId[DB.getPath(emblem)];
    expect(not ready(light) and looseEmblem.reason:find("Location", 1, true),
      "the picker shows the unmounted Emblem and explains how to mount it");
    locate(emblem, DB.getValue(shield, "name", ""));
    expect(ready(light), "a mounted Emblem serves as a Cleric focus for M without S, without War Caster");
    expect(ready(fire), "a mounted Emblem also serves as a Cleric focus for S and M");
    expect(not ready(raise), "an Emblem cannot supply a priced diamond");
    DB.setValue(light, "spellcomponents.focus", "string", "arcane");
    expect(not ready(light), "a shield Emblem is not an arcane focus");
    DB.setValue(light, "spellcomponents.focus", "string", "auto");
    equip(emblem, 1);
    expect(not ready(light), "a mounted Emblem must be Equipped");
    equip(emblem);
    equip(shield, 1);
    expect(not setup(light).candidates[1].byId[DB.getPath(emblem)].eligible, "a carried shield cannot provide its mounted focus");
    equip(shield);
    locate(shield, "Backpack");
    expect(not ready(light), "a shield stored in a backpack cannot provide its mounted focus");
    DB.deleteNode(emblem);
    DB.deleteNode(light);
    OptionsManager.setOption("SCMP_WAR_CASTER_SHIELD", savedShieldMode);
    locate(shield, "Back");
    locate(sword, " hAnD ");
    expect(not ready(raise), "unqualified Hand and shield with a non-hand location occupy both hands");
    locate(sword, "drawn in MAIN HaNd (ready)");
    expect(not ready(raise), "whole-word case-insensitive hand location is immediately accessible");
    locate(sword, "Belt");
    expect(ready(raise), "equipped weapon on a belt leaves a hand free");
    locate(sword, "Handhold");
    expect(ready(raise), "hand inside a longer word does not occupy a hand");
    local satchel = item(char, "Mage Hand Satchel", "Adventuring Gear", "");
    locate(sword, DB.getValue(satchel, "name", ""));
    expect(ready(raise), "an exact container name takes priority over a hand label");
    locate(sword, "BoTh HANDS (drawn)");
    equip(shield, 1);
    expect(not ready(raise), "Both Hands counts two for a versatile weapon");
    equip(sword, 0);
    expect(ready(raise), "a weapon marked None occupies no hands despite its location");
    equip(sword, 1);
    expect(ready(raise), "a Carried weapon occupies no hands despite its location");
    equip(shield);
    locate(shield, "");
    locate(large, "Right Hand");
    expect(ready(raise), "use the hand already holding the required material for somatic");
    local largePath = DB.getPath(large);
    request(char, { op = "use", power = DB.getName(raise), picks = auto(setup(raise)) }, true, "confirm Raise Dead material");
    expect(qty(DB.findNode(largePath)) == 0 and DB.getValue(char, "powermeta.spellslots5.used", 0) == 0, "level 5 slots untouched");
    local focus = item(char, "Holy Symbol", "Adventuring Gear", "Holy Symbol", "Left Hand");
    expect(ready(fire) and not ready(modern), "focus works for free components and cannot replace a priced stone");
    equip(shield, 1); equip(focus, 1); equip(pouch, 1);
    expect(not ready(fire), "missing free materials shown without focus or pouch");
    local bat = item(char, "Bat Guano", "Material Component", "");
    local sulfur = item(char, "Sulfur", "Material Component", "");
    local free = setup(fire);
    local ingredients = auto(free);
    expect(#free.groups == 2 and ingredients[1][DB.getPath(bat)] and ingredients[2][DB.getPath(sulfur)], "free ingredients match independently in one picker");
    local old = item(char, "Pearl (100 gp)", "Gemstone", "", "Belt");
    expect(ready(identify), "priced reusable pearl recognized");
    local ipicks = auto(setup(identify));
    request(char, { op = "use", power = DB.getName(identify), picks = ipicks }, true, "confirm reusable pearl");
    expect(qty(old) == 1, "reusable material remains");
    expect(DB.getValue(char, "coins.id-00001.amount", 0) == 1200, "component purchases cost 800 gp");
    local blade = power(7);
    local mundane = item(char, "Dagger", "Weapon", "Simple Melee Weapons");
    local magical = item(char, "Dagger of Venom", "Weapon", "Dagger");
    local magicPlus = item(char, "Dagger, +1", "Weapon", "Simple Melee Weapons");
    local bow = item(char, "Longbow", "Weapon", "Martial Ranged Weapons");
    DB.setValue(bow, "cost", "string", "50 gp"); equip(bow, 1);
    equip(magicPlus, 1); equip(magical, 1);
    expect(ready(blade), "ordinary untagged Dagger satisfies Booming Blade");
    equip(mundane, 1); equip(magical);
    expect(ready(blade), "magic dagger with Dagger subtype and no listed cost satisfies Booming Blade");
    equip(magical, 1); equip(magicPlus);
    expect(ready(blade), "magic Dagger +1 satisfies Booming Blade");
    equip(magicPlus, 1);
    for _, name in ipairs({ "Dagger, +2", "Dagger, +3", "Dagger of Warning", "Greatsword of Warning", "Club, +1", "Handaxe, +2" }) do
      local magic = item(char, name, "Weapon", "Martial Weapons");
      expect(ready(blade), name .. " qualifies without a price or a special component tag");
      equip(magic, 1);
    end
    equip(bow);
    expect(not ready(blade), "ranged weapon does not substitute for melee");
    equip(bow, 1);
    local rope = item(char, "Rope, Hempen (50 Feet)", "Adventuring Gear", "Standard");
    DB.setValue(rope, "cost", "string", "1 gp"); DB.setValue(rope, "count", "number", 2); DB.setValue(rope, "weight", "number", 10);
    local snare = power(8);
    request(char, { op = "use", power = DB.getName(snare), picks = auto(setup(snare)) }, true, "Snare takes 25 feet from native rope");
    local remainder;
    for _, row in ipairs(SpellComponentsInventory.snapshot(char)) do if row.ropeFeet == 25 then remainder = row.node; end end
    expect(qty(rope) == 1 and remainder and qty(remainder) == 1 and DB.getValue(remainder, "weight", 0) == 5,
      "rope stack retains one full coil and the 25-foot remainder");
    local silk = item(char, "Rope, Silk, 50 ft.", "Adventuring Gear", "Standard");
    DB.setValue(silk, "cost", "string", "10 gp"); DB.setValue(silk, "weight", "number", 5);
    local silkPath = DB.getPath(silk);
    local silkPick = { { [silkPath] = 1 } };
    request(char, { op = "use", power = DB.getName(snare), picks = silkPick }, true, "Snare accepts a silk rope coil");
    local shortened = DB.findNode(silkPath);
    expect(shortened and DB.getValue(shortened, "name", "") == "Rope, Silk (25 feet)"
      and DB.getValue(shortened, "weight", 0) == 2.5 and qty(shortened) == 1,
      "single silk coil is shortened in place and keeps half its weight");
    request(char, { op = "use", power = DB.getName(snare), picks = silkPick }, true, "Snare consumes the remaining 25 feet");
    expect(not DB.findNode(silkPath), "spent silk rope is gone");
    request(char, { op = "unconsume" }, true, "undo restores the exact piece");
    request(char, { op = "unconsume" }, true, "undo restores the original silk coil");
    local fullCoil = DB.findNode(silkPath);
    expect(fullCoil and DB.getValue(fullCoil, "name", "") == "Rope, Silk, 50 ft."
      and DB.getValue(fullCoil, "weight", 0) == 5 and not DB.getChild(fullCoil, "sc_ropefeet"),
      "undo restores the rope's original name, weight, and length metadata in place");
    local incense = item(char, "Incense (One Block)", "Adventuring Gear", "Standard");
    DB.setValue(incense, "cost", "string", "1 gp"); DB.setValue(incense, "count", "number", 10);
    expect(auto(setup(power(9)))[1][DB.getPath(incense)] == 10, "official incense blocks pool to the required value");
    if Module then
      local summon = power(6);
      equip(pouch);
      local vessel = item(char, "Gilded Acorn (200 gp) -> Summon Beast", "Adventuring Gear", "", "Component Pouch");
      DB.setValue(vessel, "cost", "string", "200 gp"); equip(vessel, 1);
      local ingredients = {};
      for _, name in ipairs({ "Feather", "Tuft of Fur", "Fish Tail" }) do
        local ingredient = item(char, name, "Material Component", "", "");
        equip(ingredient, 1);
        table.insert(ingredients, ingredient);
      end
      local function beastReport()
        for _, row in ipairs(SpellComponentsInventoryReport.build(char, {})) do
          if row.name == "Summon Beast" then return row; end
        end
      end
      local row = beastReport();
      expect(row and row.casts == 0 and #row.refs == 4 and row.refs[1].path == DB.getPath(vessel),
        "Summon Beast reports an incomplete owned vessel and all three ingredients");
      for index, ingredient in ipairs(ingredients) do
        expect(row.refs[index + 1].path == DB.getPath(ingredient) and row.refs[index + 1].count == 1,
          "Summon Beast links its ingredient independently: " .. DB.getValue(ingredient, "name", ""));
        locate(ingredient, DB.getValue(vessel, "name", ""));
      end
      row = beastReport();
      expect(row and row.casts == math.huge and row.refs[1].status == "ready" and ready(summon),
        "manually assembled vessel is ready in an equipped pouch");
      for _, ingredient in ipairs(ingredients) do DB.deleteNode(ingredient); end
      DB.deleteNode(vessel);

      equip(old, 1); locate(old, "Backpack");
      PowerManagerCore.usePower(identify);
      local dialog = Interface.findWindow("spellcomponents_confirm", char);
      expect(dialog ~= nil, "Use Power prompts for a stored reusable component");
      dialog.ignore_availability.setValue(1);
      dialog.refresh(); dialog.autoSelect();
      dialog.remember_choice.setValue(1);
      dialog.useMaterials();
      local saved = CampaignRegistry.spellComponentChoices[DB.getPath(identify)];
      expect(saved and saved.ignoreAll, "Use Materials remembers the explicit availability override");
      PowerManagerCore.usePower(identify);
      expect(SpellComponentsCast.getDialog(char) == nil, "unchanged stored material skips the picker with remembered override");
      locate(old, "Bag of Holding");
      PowerManagerCore.usePower(identify);
      dialog = Interface.findWindow("spellcomponents_confirm", char);
      expect(dialog and dialog.ignore_availability.getValue() == 0, "moving the remembered material prompts with override off");
      dialog.close();
    end
    if QuickSummon then
      local summon = power(6);
      if CampaignRegistry.spellComponentChoices then CampaignRegistry.spellComponentChoices[DB.getPath(summon)] = nil; end
      expect(QuickSummon.isManagedSpell(summon), "installed Quick Summon handles Summon Beast");
      request(char, { op = "buy", key = "gildedacorn_20000" }, true, "buy Summon Beast component");
      local acorn = assert(actualItem(char, "gildedacorn_20000"));
      equip(acorn);
      equip(pouch);
      locate(acorn, DB.getValue(pouch, "name", ""));
      PowerManagerCore.usePower(summon);
      local dialog = Interface.findWindow("spellcomponents_confirm", char);
      expect(dialog ~= nil, "Use Power opens the material picker first");
      expect(next(SpellComponentsCast.getDialog(char).picks) == nil, "picker opens without choosing an item");
      expect(#DB.getChildList("quicksummon_views") == 0, "Quick Summon has not opened before material approval");
      if dialog then dialog.refresh(); dialog.autoSelect(); end
      expect(SpellComponentsSelection.validate(SpellComponentsCast.getDialog(char).context,
        SpellComponentsCast.getDialog(char).picks) ~= nil, "native Refresh and Auto Select found inventory match");
      expect(#DB.getChildList("quicksummon_views") == 0, "Auto Select leaves Quick Summon waiting");
      if dialog then dialog.useMaterials(); end
      expect(SpellComponentsCast.getDialog(char) == nil, "native Use Materials closes the material picker");
      expect(#DB.getChildList("quicksummon_views") > 0, "native Use Materials continues into installed Quick Summon");
      local cast = DB.getChild(summon, "actions.id-00001");
      PowerManager5E.performPowerAction(cast);
      dialog = Interface.findWindow("spellcomponents_confirm", char);
      expect(dialog ~= nil, "Quick Summon mini Cast also opens a material picker before continuing");
      if dialog then
        dialog.autoSelect();
        dialog.remember_choice.setValue(1);
        dialog.useMaterials();
      end
      PowerManagerCore.usePower(summon);
      expect(SpellComponentsCast.getDialog(char) == nil, "unchanged reusable material skips the native picker");
      locate(pouch, ""); locate(pouch, "Belt");
      PowerManagerCore.usePower(summon);
      dialog = Interface.findWindow("spellcomponents_confirm", char);
      expect(dialog ~= nil, "moving the containing pouch and back invalidates Remember in FG");
      if dialog then
        dialog.autoSelect();
        dialog.remember_choice.setValue(1);
        dialog.useMaterials();
      end
      locate(acorn, "Right Hand");
      PowerManager5E.performPowerAction(cast);
      dialog = Interface.findWindow("spellcomponents_confirm", char);
      expect(dialog ~= nil, "moving the item to another eligible location also invalidates Remember in FG");
      if dialog then dialog.close(); end
      expect(qty(acorn) == 1, "native reusable material remains in inventory");
    end
    Debug.console("SC QA SUCCESS", tested);
  end);
  if not ok then
    Debug.console("SC QA FAILED", tested, err);
    if not Module then error(err); end
  end
end
