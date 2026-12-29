local nodes = {};
local serial = 0;
local listeners = {};
local settings = { SCMP_MODE = "strict", SCMP_SHOP = "on" };

local function pathOf(node, sub)
  local base = type(node) == "table" and node.path or (node or "");
  if not sub or sub == "" then return base; end
  if base == "" then return sub; end
  return base .. "." .. sub;
end

DB = {};
function DB.findNode(path) return nodes[path]; end
function DB.getPath(node, sub) return pathOf(node, sub); end
function DB.getName(node) return node.path:match("([^.]+)$"); end
function DB.getChild(node, sub) return nodes[pathOf(node, sub)]; end
function DB.getParent(node) return nodes[node.path:match("^(.*)%.")]; end
function DB.createNode(path)
  if nodes[path] then return nodes[path]; end
  local parent = path:match("^(.*)%.");
  if parent then DB.createNode(parent); end
  local result = { path = path };
  nodes[path] = result;
  return result;
end
function DB.getValue(node, sub, default, second)
  if type(node) == "string" and type(sub) ~= "string" then default, sub = sub, ""; end
  if node == nil then return default, second; end
  local v = nodes[pathOf(node, sub)];
  if v and v.value ~= nil then return v.value; end
  return default, second;
end
function DB.setValue(node, sub, kind, value)
  if type(node) == "string" and value == nil then
    value, kind, sub = kind, sub, "";
  end
  local entry = DB.createNode(pathOf(node, sub));
  entry.kind = kind;
  local old = entry.value;
  entry.value = value;
  if old ~= value then
    for _, handler in ipairs(listeners) do
      if handler[2] == "onUpdate" and entry.path:match(handler[1]) then handler[3](entry); end
    end
  end
end
function DB.createChild(node, sub)
  if sub then return DB.createNode(pathOf(node, sub)); end
  local p = node;
  serial = serial + 1;
  return DB.createNode(pathOf(p, string.format("id-%05d", serial)));
end
function DB.getChildList(node, sub)
  local path = pathOf(node, sub) .. ".";
  local list = {};
  for key, candidate in pairs(nodes) do
    if key:sub(1, #path) == path and not key:sub(#path + 1):find(".", 1, true) then
      table.insert(list, candidate);
    end
  end
  table.sort(list, function(a, b) return a.path < b.path; end);
  return list;
end
function DB.deleteNode(node)
  for key in pairs(nodes) do
    if key == node.path or key:sub(1, #node.path + 1) == node.path .. "." then nodes[key] = nil; end
  end
end
function DB.deleteChild(node, sub)
  local n = DB.getChild(node, sub);
  if n then DB.deleteNode(n); end
end
function DB.copyNode(source, target)
  if type(target) == "string" then target = DB.createNode(target); end
  for _, child in ipairs(DB.getChildList(source)) do
    if child.value ~= nil then DB.setValue(target, DB.getName(child), child.kind, child.value);
    else DB.copyNode(child, DB.createNode(DB.getPath(target, DB.getName(child)))); end
  end
  return target;
end
function DB.createChildAndCopy(parent, source)
  return DB.copyNode(source, DB.createChild(parent));
end
function DB.addHandler(path, event, callback)
  local pattern = path:gsub("%%", "%%%%"):gsub("%-", "%%-"):gsub("%.", "%%."):gsub("%*", "[^.]+");
  table.insert(listeners, { "^" .. pattern .. "$", event, callback });
end
function DB.setPublic(node, value) node.public = value; end
function DB.getOwner(node) return node.owner; end

Session = { IsHost = true };
ChatManager = { SystemMessage = function() end };
Debug = { console = function(...) print(...) end };
OptionsManager = {
  getOption = function(name) return settings[name]; end,
  setOption = function(name, value) settings[name] = value; end,
  registerOption2 = function() end,
};
local slashCommands, chatMessages = {}, {};
Comm = {
  registerSlashHandler = function(command, callback) slashCommands[command] = callback; end,
  deliverChatMessage = function(message) table.insert(chatMessages, message); end,
  testCommand = function(command, argument) return slashCommands[command](command, argument); end,
  testMessages = chatMessages,
};
ItemManager = { getCurrencyPaths = function() return { "coins" }; end, getCurrencyNameField = function() return "name"; end };
ActorManager = { resolveActor = function(v) return v; end, getCreatureNode = function(v) return v; end,
  isPC = function(v) return v ~= nil; end };
PowerManager = { getPowerGroupRecord = function() return { sCasterType = "memorization" }; end };
PowerManager5E = { getPowerUsageData = function() end, hasPowerUsesAvailable = function() return true; end };
ActionSave = { expireConcentrationEffects = function() end };
EffectManager = { addEffectByTable = function() end, removeEffectByNode = function(_, node) DB.deleteNode(node); end };
CombatManager = { setCustomTurnStart = function(cb) turnStart = cb; end };
Interface = { openWindow = function() end, findWindow = function() end };
CampaignRegistry = {};
