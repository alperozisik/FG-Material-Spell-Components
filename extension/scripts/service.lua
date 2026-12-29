MATERIAL_CHAT_SENT = "materials-announced";

local callbacks = {};
local serial = 0;
local MAX_QUANTITY = 100;

local function charPath(node)
  return node and (DB.getPath(node) or ""):match("^charsheet%.(id%-%d+)$");
end

local function getPower(char, id)
  if not id or not id:match("^id%-%d+$") then return nil; end
  return DB.getChild(char, "powers." .. id);
end

local function nextNonce()
  serial = serial + 1;
  return string.format("r%d_%d_%d", os.time(), math.random(10000000), serial);
end

local function encodePicks(picks)
  local rows = {};
  for group, items in pairs(picks or {}) do
    for id, count in pairs(items) do table.insert(rows, string.format("%d,%s,%d", group, id, count)); end
  end
  table.sort(rows);
  return table.concat(rows, ";");
end

local function pack(request)
  local payload = encodePicks(request.picks);
  if request.op == "buyspell" then payload = tostring(request.unitPrice or 0) .. "|" .. tostring(request.record or ""); end
  if request.op == "use" then payload = (request.removeConsumed == false and "0|" or "1|") .. payload; end
  return table.concat({ request.nonce, request.op or "", request.power or "", request.key or "",
    tostring(request.amount or 1), tostring(request.units or 1),
    request.optional and "1" or "0", request.ignoreAll and "1" or "0",
    request.ignoreHands and "1" or "0", request.ignoreLocation and "1" or "0", payload }, "|");
end

local function unpackRequest(text)
  if #text > 7000 then return nil; end
  local nonce, op, power, key, amount, units, optional, ignoreAll, ignoreHands, ignoreLocation, raw =
    text:match("^([%w_]+)|(%a+)|([%w%-]*)|([%w_]*)|(%d+)|(%d+)|([01])|([01])|([01])|([01])|(.*)$");
  if not nonce or #nonce > 70 then return nil; end
  amount, units = tonumber(amount), tonumber(units);
  if amount < 1 or amount > MAX_QUANTITY or units < 1 or units > MAX_QUANTITY then return nil; end
  if op == "buyspell" then
    local expected, record = raw:match("^(%d+)|([^|%c]+)$");
    if not record or #record > 512 or tonumber(expected) < 1 or tonumber(expected) > 1000000000 then return nil; end
    return { nonce = nonce, op = op, power = power, amount = amount, units = units,
      record = record, unitPrice = tonumber(expected) };
  end
  local removeConsumed = true;
  if op == "use" then
    local remove, selection = raw:match("^([01])|(.*)$");
    if remove then removeConsumed, raw = remove == "1", selection; end
  end
  local picks = {};
  for entry in raw:gmatch("[^;]+") do
    local group, id, count = entry:match("^(%d+),([%w%.%-%_]+),(%d+)$");
    group, count = tonumber(group), tonumber(count);
    if not group or group < 1 or group > 40 or not count or count < 1 or count > 10000 then return nil; end
    picks[group] = picks[group] or {};
    if picks[group][id] then return nil; end
    picks[group][id] = count;
  end
  return { nonce = nonce, op = op, power = power, key = key, amount = amount, units = units,
    optional = optional == "1", ignoreAll = ignoreAll == "1", ignoreHands = ignoreHands == "1",
    ignoreLocation = ignoreLocation == "1", removeConsumed = removeConsumed, picks = picks };
end

local function atomic(run)
  local undo = {};
  local txn = {};
  function txn.set(node, field, kind, value)
    assert(node and kind and value ~= nil, "Invalid database update");
    local previous = DB.getValue(node, field, nil);
    table.insert(undo, function()
      if previous == nil then DB.deleteChild(node, field);
      else DB.setValue(node, field, kind, previous); end
    end);
    DB.setValue(node, field, kind, value);
  end
  function txn.unset(node, field, kind)
    local previous = DB.getValue(node, field, nil);
    if previous == nil then return; end
    table.insert(undo, function() DB.setValue(node, field, kind, previous); end);
    DB.deleteChild(node, field);
  end
  function txn.create(parent, source)
    local node;
    if source then
      -- Create the populated record in one operation so clients do not initialize an empty inventory row.
      node = DB.createChildAndCopy(parent, source);
    else
      node = DB.createChild(parent);
    end
    assert(node, "Could not create database entry");
    table.insert(undo, function() DB.deleteNode(node); end);
    return node;
  end
  function txn.restoreInventoryItem(inventory, id, source)
    local path = DB.getPath(inventory, id);
    local existing = DB.findNode(path);
    if existing then
      local previous = {};
      for _, field in ipairs(DB.getChildList(existing)) do
        local name = DB.getName(field);
        previous[name] = DB.getValue(existing, name, 0);
      end
      table.insert(undo, function()
        for _, field in ipairs(DB.getChildList(existing)) do
          local name = DB.getName(field);
          if previous[name] ~= nil then DB.setValue(existing, name, "number", previous[name]);
          else DB.deleteNode(field); end
        end
      end);
    else
      table.insert(undo, function()
        local node = DB.findNode(path);
        if node then DB.deleteNode(node); end
      end);
    end
    return assert(DB.copyNode(source, path), "Could not restore the inventory item");
  end
  function txn.delete(node, backup)
    local path = DB.getPath(node);
    table.insert(undo, function()
      if DB.findNode(path) then return; end
      assert(DB.copyNode(backup, path), "Could not restore the deleted inventory entry");
    end);
    DB.deleteNode(node);
    assert(not DB.findNode(path), "Could not delete the consumed inventory entry");
  end
  local ok, message, result = pcall(run, txn);
  if not ok then
    for index = #undo, 1, -1 do
      local reversed, reason = pcall(undo[index]);
      if not reversed then Debug.console("Material Components rollback", reason); end
    end
    Debug.console("Material Components transaction", message);
    return false, "The transaction failed. Check the FG console.";
  end
  return true, message, result;
end

local function stockRoot()
  return DB.createNode("spellcomponentsstock");
end

local function stock(key, rule)
  return DB.getValue(rule or stockRoot(), key, -1);
end

local function log(char, request, message)
  local node = DB.createNode("spellcomponentsledger.history." .. charPath(char) .. "." .. request.nonce);
  DB.setValue(node, "status", "string", "ok");
  DB.setValue(node, "summary", "string", message);
  DB.setValue(node, "kind", "string", request.op);
  DB.setValue(node, "time", "number", os.time());
end

function catalogStock(key)
  return DB.getValue("spellcomponentsstock." .. key, -1);
end

local function shopOpen()
  return OptionsManager.getOption("SCMP_SHOP") == "on";
end

function getShopState()
  return shopOpen();
end

local function changeQuantity(row, delta, txn)
  local before = DB.getValue(row.node, row.amountField, row.count);
  assert(before + delta >= 0, "Quantity changed before commit");
  txn.set(row.node, row.amountField, "number", before + delta);
end

local function purchase(char, request)
  if not shopOpen() then return false, "The GM has closed the component shop."; end
  local item = SpellComponentsData.items[request.key];
  if not item then return false, "Unknown catalog item."; end
  local native = SpellComponentsInventory.findStockRecord(item);
  if item.native and not native then return false, "The GM needs to load the Core Rules treasure record."; end
  local available = stock(request.key);
  if available >= 0 and available < request.amount then return false, "The shop has insufficient stock."; end
  local price = item.price * request.amount;
  local payment, reason = SpellComponentsInventory.changePlan(char, price);
  if not payment then return false, reason; end
  return atomic(function(txn)
    SpellComponentsInventory.pay(char, payment, txn);
    SpellComponentsInventory.addItem(char, request.key, request.amount, txn, native);
    if available >= 0 then txn.set(stockRoot(), request.key, "number", available - request.amount); end
    return string.format("Bought %d × %s for %s.", request.amount, item.name, SpellComponentsRules.money(price));
  end);
end

local function purchaseForSpell(char, power, request)
  if not shopOpen() then return false, "The GM has closed the component shop."; end
  local offer, reason = SpellComponentsCatalog.purchaseOffer(power, char, request);
  if not offer then return false, reason; end
  local available = offer.key and stock(offer.key) or -1;
  if available >= 0 and available < request.amount then return false, "The shop has insufficient stock."; end
  local total = offer.price * request.amount;
  local payment, issue = SpellComponentsInventory.changePlan(char, total);
  if not payment then return false, issue; end
  return atomic(function(txn)
    SpellComponentsInventory.pay(char, payment, txn);
    if offer.item.module == SpellComponentsData.moduleName and offer.key then
      SpellComponentsInventory.addItem(char, offer.key, request.amount, txn);
    else
      SpellComponentsInventory.addOriginal(char, offer.item.node, request.amount, txn);
    end
    if available >= 0 then txn.set(stockRoot(), offer.key, "number", available - request.amount); end
    return string.format("Bought %d × %s for %s.", request.amount, offer.item.name, SpellComponentsRules.money(total));
  end);
end

local function exchange(char, request)
  if not shopOpen() then return false, "The GM has closed the component shop."; end
  local wanted = SpellComponentsData.items[request.key];
  if not wanted or wanted.kind ~= "diamond" then return false, "Select a diamond denomination."; end
  local native = SpellComponentsInventory.findStockRecord(wanted);
  if wanted.native and not native then return false, "The GM needs to load the Core Rules treasure record."; end
  local available = stock(request.key);
  if available >= 0 and available < request.amount then return false, "The shop has insufficient stock."; end
  local candidates = {};
  for _, row in ipairs(SpellComponentsInventory.snapshot(char)) do
    if row.kind == "diamond" and row.value ~= wanted.value and row.value > 0 then
      table.insert(candidates, row);
    end
  end
  local total = wanted.value * request.amount;
  local result = SpellComponentsRules.plan({ { { kind = "diamond", cp = total, flags = "p", qty = 1 } } }, candidates);
  -- An accessible exact-value group may include carried but unequipped stones.
  if #result.missing == 0 then
    local actual = 0;
    for _, selected in ipairs(result.items) do actual = actual + selected.row.value * selected.qty; end
    if actual ~= total then
      for _, row in ipairs(candidates) do if row.access <= 2 then row.access = 0; end end
      result = SpellComponentsRules.plan({ { { kind = "diamond", cp = total, flags = "p", qty = 1 } } }, candidates);
    end
  end
  if #result.missing > 0 then return false, "No carried diamonds match the exchange value."; end
  local actual = 0;
  for _, selected in ipairs(result.items) do actual = actual + selected.row.value * selected.qty; end
  if actual ~= total then return false, "An exchange requires exactly " .. SpellComponentsRules.money(total) .. " in other denominations."; end
  return atomic(function(txn)
    for _, selected in ipairs(result.items) do
      changeQuantity(selected.row, -selected.qty, txn);
      local key = selected.row.key;
      local count = stock(key);
      if key ~= "" and count >= 0 then txn.set(stockRoot(), key, "number", count + selected.qty); end
    end
    SpellComponentsInventory.addItem(char, request.key, request.amount, txn, native);
    if available >= 0 then txn.set(stockRoot(), request.key, "number", available - request.amount); end
    return string.format("Exchanged diamonds worth %s for %d × %s.", SpellComponentsRules.money(total), request.amount, wanted.name);
  end);
end

local function useMaterials(char, power, request)
  if not SpellComponentsInventory.isSpell(power) then return false, "This record is not a spell."; end
  local context = SpellComponentsSelection.build(power, char, request);
  local items, reason = SpellComponentsSelection.validate(context, request.picks);
  if not items then return false, reason; end
  return atomic(function(txn)
    return "", SpellComponentsConsumption.apply(txn, char, power, items, context, request);
  end);
end

local function delayed(char, power, request)
  for _, entry in ipairs(DB.getChildList(char, "spellcomponents.delayed")) do
    if DB.getValue(entry, "done", 0) == 0 and DB.getValue(entry, "power", "") == DB.getName(power) then
      local item = DB.getChild(char, "inventorylist." .. DB.getValue(entry, "item", ""));
      local count = DB.getValue(item, "count", 0);
      local quantity = DB.getValue(entry, "amount", 0);
      if not item or quantity < 1 or count < quantity then return false, "The recorded material is no longer available."; end
      return atomic(function(txn)
        local report = SpellComponentsConsumption.applyDelayed(txn, char, power, SpellComponentsInventory.describeItem(item),
          quantity, DB.getValue(entry, "keep", 0) == 0, request.owner);
        txn.set(entry, "done", "number", 1);
        return "Reported delayed consumption.", report;
      end);
    end
  end
  return false, "No delayed consumption is recorded for this spell.";
end

local function unconsume(owner)
  local receipt = SpellComponentsConsumption.lastReceipt(owner);
  if not receipt then return false, "No material consumption to restore."; end
  local character = DB.findNode(DB.getValue(receipt, "character", ""));
  if not charPath(character) then return false, "The character who consumed the materials is unavailable."; end
  if owner and DB.getOwner(character) ~= owner then return false, "Ask the GM to restore materials for that character."; end
  return atomic(function(txn) return SpellComponentsConsumption.restore(txn, character, receipt); end);
end

local function execute(char, request)
  if not Session.IsHost or not charPath(char) then return false, "Host character processing is unavailable."; end
  if request.op == "buy" then return purchase(char, request); end
  if request.op == "exchange" then return exchange(char, request); end
  if request.remote then
    request.owner = DB.getOwner(char) or "";
    if request.owner == "" then return false, "The requesting player does not own this character."; end
  end
  if request.op == "unconsume" then return unconsume(request.owner); end
  local power = getPower(char, request.power);
  if not power then return false, "The selected spell is unavailable."; end
  if request.op == "buyspell" then return purchaseForSpell(char, power, request); end
  if request.op == "use" then return useMaterials(char, power, request); end
  if request.op == "delayed" then return delayed(char, power, request); end
  return false, "Unknown transaction.";
end

local function runOnce(char, request)
  local entry = DB.createNode("spellcomponentsledger.history." .. charPath(char) .. "." .. request.nonce);
  local previous = DB.getValue(entry, "status", "");
  if previous ~= "" then return previous == "ok", DB.getValue(entry, "summary", "Already processed."); end
  DB.setValue(entry, "status", "string", "processing");
  local called, ok, reason, report = pcall(execute, char, request);
  if not called then
    Debug.console("Material Components host request", ok);
    ok, reason = false, "Host could not process the request. Check the FG console.";
  end
  if ok then
    log(char, request, reason);
    if report then
      local published, errorMessage = pcall(SpellComponentsConsumption.publish, report);
      if not published then
        Debug.console("Material Components chat", errorMessage);
      elseif report.replacesCast then
        reason = MATERIAL_CHAT_SENT;
        DB.setValue(entry, "summary", "string", reason);
      end
    end
  else
    DB.setValue(entry, "status", "string", "error");
    DB.setValue(entry, "summary", "string", reason or "Request failed.");
  end
  return ok, reason;
end

local function onRequest(node)
  local request = unpackRequest(DB.getValue(DB.getParent(node), "request", ""));
  local char = DB.getParent(DB.getParent(node));
  if not request or not charPath(char) then return; end
  request.remote = true;
  local ok, message = runOnce(char, request);
  DB.setValue(char, "spellcomponents.response", "string",
    request.nonce .. "|" .. (ok and "ok" or "error") .. "|" .. (message or ""));
end

local function onResponse(node)
  local value = DB.getValue(DB.getParent(node), "response", "");
  local nonce, status, message = value:match("^([%w_]+)|(%a+)|(.*)$");
  local callback = nonce and callbacks[nonce];
  if not callback then return; end
  callbacks[nonce] = nil;
  callback(status == "ok", message);
end

function submit(char, request, callback)
  if not charPath(char) then callback(false, "Select a character first."); return; end
  request.nonce = nextNonce();
  local encoded = pack(request);
  request = unpackRequest(encoded);
  if not request then callback(false, "Invalid quantity or operation."); return; end
  if Session.IsHost then
    local ok, note = runOnce(char, request);
    callback(ok, note);
    return;
  end
  if not DB.getChild(char, "spellcomponents.request") then
    callback(false, "Component service has not synchronized from the host."); return;
  end
  callbacks[request.nonce] = callback;
  DB.setValue(char, "spellcomponents.request", "string", encoded);
end

function open(char, power)
  if not char then return; end
  local window = Interface.openWindow("spellcomponents_window", char);
  if window and power then window.selectPower(power); end
end

function refresh(char)
  local window = Interface.findWindow("spellcomponents_window", char);
  if window then window.refresh(); end
end

function status(message)
  ChatManager.SystemMessage("Material Components | " .. message);
end

local function initCharacter(char)
  if not charPath(char) then return; end
  for _, name in ipairs({ "request", "response" }) do
    local path = "spellcomponents." .. name;
    if not DB.getChild(char, path) then DB.setValue(char, path, "string", ""); end
  end
end

local function onCharacterAdded(_, child)
  initCharacter(child);
end

local function slash(_, argument)
  local identity = User.getCurrentIdentity();
  local char = identity and DB.findNode("charsheet." .. identity);
  local requested = (argument or ""):match("^%s*(.-)%s*$");
  if Session.IsHost and requested ~= "" then
    char = nil;
    for _, node in ipairs(DB.getChildList("charsheet")) do
      if DB.getValue(node, "name", ""):lower() == requested:lower() or DB.getName(node) == requested then
        if char then status("More than one character has that name."); return; end
        char = node;
      end
    end
  end
  if char then open(char); else status("Open a character's Actions tab and click Components."); end
end

local function stockCommand(_, argument)
  if not Session.IsHost then return; end
  local key, number = (argument or ""):match("^%s*([%w_]+)%s+(-?%d+)%s*$");
  local item = key and SpellComponentsData.items[key];
  number = tonumber(number);
  if not item or not number or number < -1 or number > 10000 then
    status("Usage: /msc stock <catalog key> <-1 for unlimited or stock quantity>.");
    return;
  end
  DB.setValue(stockRoot(), key, "number", number);
  status(item.name .. " stock: " .. (number == -1 and "unlimited" or tostring(number)));
end

local function mscCommand(command, argument)
  local subcommand, rest = (argument or ""):match("^%s*(%S*)%s*(.-)%s*$");
  subcommand = subcommand:lower();
  if subcommand == "forget" and rest == "" then
    SpellComponentsCast.forget();
    status("Forgot all remembered material selections.");
    return;
  end
  if subcommand == "unconsume" and rest == "" then
    if Session.IsHost then
      local _, message = unconsume();
      status(message);
      return;
    end
    local identity = User.getCurrentIdentity();
    local char = identity and DB.findNode("charsheet." .. identity);
    if not char or not DB.isOwner(char) then
      char = nil;
      for _, id in ipairs(User.getOwnedIdentities()) do
        local owned = DB.findNode("charsheet." .. id);
        if owned and DB.isOwner(owned) then char = owned; break; end
      end
    end
    submit(char, { op = "unconsume" }, function(_, message) status(message); end);
    return;
  end
  if subcommand == "stock" then stockCommand(command, rest); return; end
  status("Usage: /msc forget | /msc unconsume | /msc stock <key> <quantity>");
end

function onInit()
  OptionsManager.registerOption2("SCMP_MODE", false, "option_header_spellcomponents", "option_label_spellcomponents_mode",
    "option_entry_cycler", { labels = "option_val_off", values = "off", baselabel = "option_val_on", baseval = "strict", default = "strict" });
  for _, option in ipairs({ { "SCMP_HANDS", "option_label_spellcomponents_hands" },
      { "SCMP_LOCATION", "option_label_spellcomponents_location" } }) do
    OptionsManager.registerOption2(option[1], true, "option_header_spellcomponents", option[2],
      "option_entry_cycler", { labels = "option_val_on", values = "on", baselabel = "option_val_off", baseval = "off", default = "off" });
  end
  OptionsManager.registerOption2("SCMP_WAR_CASTER_SHIELD", false, "option_header_spellcomponents",
    "option_label_spellcomponents_war_caster_shield", "option_entry_cycler", {
      labels = "option_val_spellcomponents_only_ms|option_val_spellcomponents_free_hand", values = "onlyms|freehand",
      baselabel = "option_val_spellcomponents_default", baseval = "default", default = "default" });
  OptionsManager.registerOption2("SCMP_REPORT_LAYOUT", true, "option_header_spellcomponents", "option_label_spellcomponents_report_layout",
    "option_entry_cycler", { labels = "option_val_spellcomponents_wide", values = "wide",
      baselabel = "option_val_spellcomponents_compact", baseval = "compact", default = "compact" });
  OptionsManager.registerOption2("SCMP_SHOP", false, "option_header_spellcomponents", "option_label_spellcomponents_shop",
    "option_entry_cycler", { labels = "option_val_on", values = "on", baselabel = "option_val_off", baseval = "off", default = "off" });
  Comm.registerSlashHandler("msc", mscCommand);
  Comm.registerSlashHandler("components", slash);
  Comm.registerSlashHandler("scstock", stockCommand);
  DB.addHandler("charsheet.*.spellcomponents.response", "onUpdate", onResponse);
  if Session.IsHost then
    DB.addHandler("charsheet.*.spellcomponents.request", "onUpdate", onRequest);
    DB.addHandler("charsheet", "onChildAdded", onCharacterAdded);
  end
end

function onTabletopInit()
  if not Session.IsHost then return; end
  DB.setPublic(stockRoot(), true);
  for _, char in ipairs(DB.getChildList("charsheet")) do initCharacter(char); end
end
