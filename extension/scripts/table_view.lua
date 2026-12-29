local function fold(value)
  -- Fold ASCII without letting the OS locale rewrite individual UTF-8 bytes.
  return (tostring(value):gsub("[A-Z]", function(letter)
    return string.char(letter:byte() + 32);
  end):gsub("\195[\128-\150\152-\158]", function(letter)
    return string.char(195, letter:byte(2) + 32);
  end):gsub("İ", "i"):gsub("Ğ", "ğ"):gsub("Ş", "ş"):gsub("Œ", "œ"):gsub("Ÿ", "ÿ"));
end

function terms(query)
  local words = {};
  for word in fold(query or ""):gmatch("%S+") do table.insert(words, word); end
  return words;
end

function matches(words, fields)
  if #words == 0 then return true; end
  local text = fold(table.concat(fields, " "));
  for _, word in ipairs(words) do
    if not text:find(word, 1, true) then return false; end
  end
  return true;
end

-- Returns nil for a tie so callers can retain secondary sort keys.
function comesBefore(a, b, descending)
  if type(a) == "string" then a = fold(a); end
  if type(b) == "string" then b = fold(b); end
  if a == b then return nil; end
  if a == nil then return false; end
  if b == nil then return true; end
  if descending then return a > b; end
  return a < b;
end

function heading(label, column, active, descending)
  if column == active then return label .. (descending and " ↓" or " ↑"); end
  return label;
end

function updatePaging(window, page, pages)
  local visible = pages > 1;
  window.page_info.setVisible(visible);
  if visible then
    window.page_info.setValue(string.format(Interface.getString("label_page_info"), page, pages));
  end
  window.page_start.setVisible(visible and page > 1);
  window.page_prev.setVisible(visible and page > 1);
  window.page_next.setVisible(visible and page < pages);
  window.page_end.setVisible(visible and page < pages);
end
