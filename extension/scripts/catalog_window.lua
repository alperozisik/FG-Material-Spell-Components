local PAGE_SIZE = 50;
local catalogue, matches = {}, {};
local page = 1;
local sortColumn, descending;
local initialized = false;

function onInit()
  Module.addEventHandler("onModuleLoad", refresh);
  Module.addEventHandler("onModuleUnload", refresh);
  initialized = true;
  refresh();
end

function onClose()
  Module.removeEventHandler("onModuleLoad", refresh);
  Module.removeEventHandler("onModuleUnload", refresh);
end

function refresh()
  catalogue = SpellComponentsCatalog.build();
  filter();
end

function filter()
  if not initialized then return; end
  matches = SpellComponentsCatalog.filterRows(catalogue, search.getAppliedQuery(), nil, sortColumn, descending);
  page = 1;
  render();
end

function sortBy(column)
  descending = sortColumn == column and not descending;
  sortColumn = column;
  filter();
end

function handlePageStart() page = 1; render(); end
function handlePagePrev() page = page - 1; render(); end
function handlePageNext() page = page + 1; render(); end
function handlePageEnd() page = math.ceil(#matches / PAGE_SIZE); render(); end

function render()
  local pages = math.max(1, math.ceil(#matches / PAGE_SIZE));
  page = math.max(1, math.min(page, pages));
  for _, row in ipairs(results.getWindows()) do row.close(); end
  for index = 1 + (page - 1) * PAGE_SIZE, math.min(#matches, page * PAGE_SIZE) do
    local entry = matches[index];
    local row = results.createWindow();
    row.item_name.setValue(entry.name);
    row.item_name.setTooltipText(entry.name .. (entry.source ~= "" and ("\n" .. entry.source) or ""));
    row.spell_name.setValue(entry.spell);
    local source = entry.spellSource;
    row.spell_name.setTooltipText(entry.spell .. (source ~= "" and ("\n" .. source) or ""));
    row.item_link.setValue("item", entry.path);
    row.spell_link.setValue(entry.spellClass, entry.spellPath);
    row.item_price.setValue(SpellComponentsCatalog.gpText(entry.price));
    row.item_weight.setValue(SpellComponentsCatalog.weightText(entry.weight));
  end
  local title = SpellComponentsTable.heading;
  item_heading.setValue(title("Item", "name", sortColumn, descending));
  price_heading.setValue(title("Price (gp)", "price", sortColumn, descending));
  weight_heading.setValue(title("Weight", "weight", sortColumn, descending));
  spell_heading.setValue(title("Spell", "spell", sortColumn, descending));
  SpellComponentsTable.updatePaging(self, page, pages);
  table_panel.setAnchor("bottom", nil, "bottom", "absolute", pages > 1 and -85 or -55);
  results.setAnchor("bottom", nil, "bottom", "absolute", pages > 1 and -94 or -64);
end
