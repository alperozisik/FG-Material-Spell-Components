local ON_LIGHT = { ready = "FF176A36", stored = "FF805900", missing = "FFAD2121" };
local ON_DARK = { ready = "FF78DDA2", stored = "FFF2CB61", missing = "FFFF8C88" };
local MATERIAL_X = 365;
local LINE_HEIGHT = 25;
local COMPACT_WIDTH, WIDE_WIDTH = 840, 1220;
local CELL_CONTROLS = {
  { text = "material", link = "item_link" },
  { text = "stored_material", link = "stored_link" },
  { text = "missing_material", link = "missing_link" },
};
local spells;
local wide = false;
local sortColumn, descending;
local layOut;

local function themeColors()
  local fontColor = Interface.getFontColor("sheettext") or "";
  local r, g, b = fontColor:match("(%x%x)(%x%x)(%x%x)$");
  if not r then return ON_LIGHT; end
  local brightness = tonumber(r, 16) * 299 + tonumber(g, 16) * 587 + tonumber(b, 16) * 114;
  return brightness > 128000 and ON_DARK or ON_LIGHT;
end

local function setLeft(control, offset)
  control.setAnchor("left", nil, "left", "absolute", offset);
end

function layoutColumns()
  if not layOut then return; end
  local width = spells_list.getSize();
  local available = math.max(1, width - MATERIAL_X - 13);
  local columns = wide and 3 or 1;
  local cellWidth = math.floor(available / columns);
  local headings = { material_heading, stored_heading, missing_heading };
  for index = 1, columns do
    local left = MATERIAL_X + (index - 1) * cellWidth;
    setLeft(headings[index], left + 59);
    headings[index].setAnchoredWidth(math.max(1, math.min(200, cellWidth - 6)));
    local cell = CELL_CONTROLS[index];
    for _, spellRow in ipairs(spells_list.getWindows()) do
      for _, row in ipairs(spellRow.materials.getWindows()) do
        setLeft(row[cell.link], left - MATERIAL_X);
        setLeft(row[cell.text], left - MATERIAL_X + 24);
        row[cell.text].setAnchoredWidth(math.max(1, cellWidth - 28));
      end
    end
  end
end

local function changeLayout()
  local requested = OptionsManager.getOption("SCMP_REPORT_LAYOUT") == "wide";
  if wide ~= requested then
    wide = requested;
    if sortColumn == "material" or sortColumn == "ready" or sortColumn == "stored" or sortColumn == "missing" then
      sortColumn, descending = nil, false;
    end
    local width, height = getSize();
    if wide and width < WIDE_WIDTH then setSize(WIDE_WIDTH, height);
    elseif not wide and width == WIDE_WIDTH then setSize(COMPACT_WIDTH, height); end
  end
  filter();
end

function onInit()
  hide_zero_cost.setValue(SpellComponentsInventoryReport.getHideZeroCost() and 1 or 0);
  changeLayout();
  OptionsManager.registerCallback("SCMP_REPORT_LAYOUT", changeLayout);
  refresh();
end

function updateCostFilter()
  SpellComponentsInventoryReport.setHideZeroCost(hide_zero_cost.getValue() == 1);
  filter();
end

function onClose()
  OptionsManager.unregisterCallback("SCMP_REPORT_LAYOUT", changeLayout);
end

function refresh()
  local char = getDatabaseNode();
  if not char then return; end
  spells = SpellComponentsInventoryReport.build(char);
  character_name.setValue(DB.getValue(char, "name", ""));
  filter();
end

function sortBy(column)
  if column == "first" then column = wide and "ready" or "material"; end
  descending = sortColumn == column and not descending;
  sortColumn = column;
  filter();
end

local function renderHeadings()
  local title = SpellComponentsTable.heading;
  spell_heading.setValue(title("Spell", "spell", sortColumn, descending));
  casts_heading.setValue(title("Casts from stock", "casts", sortColumn, descending));
  material_heading.setValue(title(wide and "Ready" or "Material (quantity owned)", wide and "ready" or "material", sortColumn, descending));
  stored_heading.setValue(title("Retrieve or equip", "stored", sortColumn, descending));
  missing_heading.setValue(title("Missing", "missing", sortColumn, descending));
  stored_heading.setVisible(wide);
  missing_heading.setVisible(wide);
end

local function renderCells(row, materials, colors)
  for index, cell in ipairs(CELL_CONTROLS) do
    local material = materials[index];
    local label, link = row[cell.text], row[cell.link];
    label.setVisible(material ~= nil);
    link.setVisible(material ~= nil and material.path ~= nil);
    if material then
      if material.status then label.setColor(colors[material.status]); end
      label.setValue(SpellComponentsInventoryReport.materialText(material));
      label.setTooltipText(material.tooltip or material.label);
      label.setLink(link);
      if material.path then link.setValue("item", material.path); end
    end
  end
end

local function materialColumns(spell)
  if spell.problem then return { { { label = spell.problem } } }; end
  if not wide then return { spell.refs }; end
  local ready, stored, missing = {}, {}, {};
  local buckets = { ready = ready, stored = stored, missing = missing };
  for _, material in ipairs(spell.refs) do table.insert(buckets[material.status], material); end
  return { ready, stored, missing };
end

function filter()
  if not spells then return; end
  local query = search.getAppliedQuery();
  local hideFree = hide_zero_cost.getValue() == 1;
  local matches = SpellComponentsInventoryReport.filterRows(spells, query, sortColumn, descending, hideFree);
  local colors = themeColors();
  layOut = false;
  renderHeadings();
  for _, row in ipairs(spells_list.getWindows()) do row.close(); end
  local level;
  for _, spell in ipairs(matches) do
    if spell.level ~= level then
      level = spell.level;
      local heading = spells_list.createWindow();
      heading.group_title.setVisible(true);
      heading.group_title.setValue(level == 0 and "Cantrips" or (level < 0 and "Other" or ("Level " .. level)));
    end
    local columns = materialColumns(spell);
    local height = 0;
    for _, column in ipairs(columns) do height = math.max(height, #column); end
    local row = spells_list.createWindow();
    row.spell_name.setValue(SpellComponentsInventoryReport.spellText(spell));
    row.spell_link.setValue("power", spell.path);
    row.spell_link.setVisible(true);
    row.casts.setValue(SpellComponentsInventoryReport.castText(spell));
    if not spell.exact then row.casts.setTooltipText("At least this many casts can be made from these mixed stacks."); end
    if spell.casts == 0 then row.casts.setColor(colors.missing); end
    local offset = math.floor((height - 1) * LINE_HEIGHT / 2);
    row.spell_link.setAnchor("top", nil, "top", "absolute", offset + 2);
    row.spell_name.setAnchor("top", nil, "top", "absolute", offset + 3);
    row.casts.setAnchor("top", nil, "top", "absolute", offset + 3);
    row.materials.setAnchoredHeight(LINE_HEIGHT * height);
    row.materials.setVisible(true);
    for index = 1, height do
      local materials = {};
      for column, items in ipairs(columns) do materials[column] = items[index]; end
      renderCells(row.materials.createWindow(), materials, colors);
    end
  end
  layOut = true;
  layoutColumns();
  local message = wide and "Material quantities are shown in parentheses."
    or "Green = ready   ·   Yellow = retrieve or equip   ·   Red = insufficient stock";
  if #spells == 0 then message = "No spells with material components on this character.";
  elseif #matches == 0 and hideFree and query == "" then message = "No spells with priced material requirements.";
  elseif #matches == 0 then message = "No spells match the search."; end
  status.setValue(message);
end
