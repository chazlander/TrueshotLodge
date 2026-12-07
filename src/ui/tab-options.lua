local _, Addon = ...
local Colors = Addon:GetModule("Colors")
local DB = Addon:GetModule("DB")
local Helpers = Addon:GetModule("Helpers")
local L = Addon:GetModule("Locale")
local Window = Addon:GetModule("Window")

-- The "Options" tab, in the same list and details layout as the other tabs: the settings by group on the left, the
-- selected one on the right with what it does and its control (a checkbox, the UI Scale slider, the Reset Tab Order
-- button).

local function Setting(key, label, description, icon, get, set)
  return { key = key, label = label, description = description, icon = icon, kind = "check", get = get, set = set }
end

local function GlobalSetting(key, label, description, icon, default)
  return Setting(key, label, description, icon,
    function()
      if DB.global[key] == nil then return default end
      return DB.global[key] == true
    end,
    function(value) DB.global[key] = value end)
end

-- A tooltip option's lines (Addon.TOOLTIP_FIELDS), each a checkbox under its Enabled one: the option turns the tooltip
-- lines on or off together, each checkbox one of them.
local function WithFields(setting)
  setting.fields = Addon.TOOLTIP_FIELDS[setting.key]
  return setting
end

-- The groups and their settings, in order.
local function Groups()
  return {
    { key = "options:general", name = L.GENERAL, settings = {
      Setting("minimap", L.MINIMAP_ICON, L.MINIMAP_ICON_TOOLTIP, "Interface\\Icons\\INV_Misc_Map_01",
        function() return not DB.global.minimapIcon.hide end,
        function() Addon:GetModule("MinimapIcon"):Toggle() end),
      GlobalSetting("sticky_selections", L.STICKY_SELECTIONS, L.STICKY_SELECTIONS_TOOLTIP,
        "Interface\\Icons\\INV_Misc_PocketWatch_02", true),
    } },
    { key = "options:tooltips", name = L.TOOLTIPS, settings = {
      WithFields(GlobalSetting("npc_tooltips", L.PET_TOOLTIPS, L.PET_TOOLTIPS_TOOLTIP,
        "Interface\\Icons\\Ability_Hunter_BeastTaming", true)),
      WithFields(GlobalSetting("ability_tooltips", L.PET_ABILITY_TOOLTIPS, L.PET_ABILITY_TOOLTIPS_TOOLTIP,
        "Interface\\Icons\\Ability_Hunter_BeastTraining", true)),
    } },
    { key = "options:visual", name = L.VISUAL, settings = {
      { key = "ui_scale", label = L.UI_SCALE, description = L.UI_SCALE_TOOLTIP, icon = "Interface\\Icons\\INV_Misc_Spyglass_02",
        kind = "scale" },
      { key = "tab_scale", label = L.TAB_SIZE, description = L.TAB_SIZE_TOOLTIP, icon = "Interface\\Icons\\INV_Misc_Spyglass_02",
        kind = "tabscale" },
      { key = "tab_order", label = L.TAB_ORDER, description = L.RESET_TAB_ORDER_TOOLTIP, icon = "Interface\\Icons\\INV_Misc_Gear_01",
        kind = "taborder" },
    } },
    { key = "options:collection", name = L.COLLECTION, settings = {
      Setting("collect", L.COLLECT_MODE, L.COLLECT_MODE_TOOLTIP, "Interface\\Icons\\INV_Misc_Note_02",
        function() return DB.global.collect == true end,
        function(value)
          DB.global.collect = value
          DB.char.tab_hidden.COLLECTOR = nil -- a new character's default (db.lua); your own choice from here on
          Addon:GetModule("Collector"):SetEnabled(value)
          Window:OnCollectChanged() -- the Collected Data tab appears and disappears with it
        end),
      -- Off (the default): tames are recorded without a name. Turning it off also takes the name off those collected.
      -- Its example badge shows today's date and your character's name.
      Setting("send_name", L.SEND_NAME,
        function() return L.SEND_NAME_TOOLTIP:format(date("%Y-%m-%d"), Addon:PlayerName() or "?") end,
        "Interface\\Icons\\INV_Misc_Note_06",
        function() return DB.global.send_name == true end,
        function(value)
          DB.global.send_name = value
          if not value then Addon:GetModule("Collector"):RemoveNames() end
        end),
    } },
    { key = "options:integrations", name = L.INTEGRATIONS, settings = {
      { key = "integration_dungeon_journal", label = L.DUNGEON_JOURNAL, description = L.DUNGEON_JOURNAL_TOOLTIP,
        icon = "Interface\\Icons\\INV_Misc_Map_01", kind = "status", get = function() return Addon:HasDungeonJournal() end },
    } },
    { key = "options:sharing", name = L.DATA_SHARING, settings = {
      GlobalSetting("share_shard", L.SHARE_SHARD, L.SHARE_SHARD_TOOLTIP, "Interface\\Icons\\INV_Letter_15", true),
      GlobalSetting("share_zone", L.SHARE_ZONE, L.SHARE_ZONE_TOOLTIP, "Interface\\Icons\\INV_Letter_15", true),
      GlobalSetting("share_group", L.SHARE_GROUP, L.SHARE_GROUP_TOOLTIP, "Interface\\Icons\\INV_Letter_15", true),
      GlobalSetting("share_moderators", L.SHARE_MODERATORS, L.SHARE_MODERATORS_TOOLTIP, "Interface\\Icons\\INV_Letter_15", true),
      GlobalSetting("receive_shared", L.RECEIVE_DATA, L.RECEIVE_SHARED_TOOLTIP, "Interface\\Icons\\INV_Letter_15", false),
    } },
    -- Last, for development.
    { key = "options:advanced", name = L.ADVANCED, settings = {
      -- Known Ability Edit: a click on an ability's icon marks the rank known by hand (tab-abilities.lua). Never
      -- saved: it is on for this session only, and off again after logging out (or a /reload).
      Setting("known_edit", L.KNOWN_EDIT, L.KNOWN_EDIT_TOOLTIP, "Interface\\Icons\\Ability_Hunter_BeastTraining",
        function() return Window.knownEdit == true end,
        function(value) Window.knownEdit = value or nil end),
      GlobalSetting("debug", L.DEBUG_MODE, L.DEBUG_MODE_TOOLTIP, "Interface\\Icons\\INV_Misc_Wrench_01", false),
    } },
  }
end

-- What a setting is now, as shown on its row and in its details: "On" (green), "Off" (grey), "100%".
local function StateText(setting)
  if setting.kind == "check" then
    local on = setting.get()
    return on and L.ON or L.OFF, Colors.State[on and "Available" or "Unavailable"]
  elseif setting.kind == "scale" then
    return ("%d%%"):format(math.floor(Window:SavedScale() * 100 + 0.5)), Colors.State.Default
  elseif setting.kind == "tabscale" then
    return ("%d%%"):format(math.floor(Window:SavedTabScale() * 100 + 0.5)), Colors.State.Default
  elseif setting.kind == "status" then
    local on = setting.get()
    return on and L.INTEGRATION_DETECTED or L.INTEGRATION_NOT_FOUND, Colors.State[on and "Available" or "Unavailable"]
  end
  return "", Colors.State.Default
end

-- ----------------------------------------------------------------------------
-- The list
-- ----------------------------------------------------------------------------

local function OptionOnClick(button)
  Window:SelectOption(button.ftSetting.key)
end

function Window:InitOptionButton(button, setting)
  button.Label:SetText(setting.label)
  button.Label:SetVertexColor(Colors.State.Default:GetRGB())
  self:SetRowCount(button, StateText(setting)) -- "On" (green), "Off" (grey), "100%"
  self:SetRowSelected(button, self.selectedOption == setting.key)

  button.ftSetting = setting
  button:RegisterForClicks("LeftButtonUp")
  button:SetScript("OnClick", OptionOnClick)
  button:SetScript("OnEnter", nil)
  button:SetScript("OnLeave", nil)
end

function Window:RefreshOptions()
  local search = self.search or ""
  local provider = CreateTreeDataProvider()
  self.listKeys = {}
  self.optionByKey = {}
  self.sectionsSeen = self.sectionsSeen or {}
  local first
  for _, group in ipairs(Groups()) do
    local listed = {}
    for _, setting in ipairs(group.settings) do
      if search == "" or setting.label:lower():find(search, 1, true) or group.name:lower():find(search, 1, true) then
        setting.group = group.name
        listed[#listed + 1] = setting
      end
    end
    if #listed > 0 then
      self.listKeys[#self.listKeys + 1] = group.key
      -- A group starts open the first time it is listed.
      if not self.sectionsSeen[group.key] then
        self.sectionsSeen[group.key] = true
        self.expanded[group.key] = true
      end
      local category = provider:Insert({ categoryInfo = { name = group.name }, key = group.key })
      self:SetCollapsed(category, group.key)
      for _, setting in ipairs(listed) do
        category:Insert({ setting = setting })
        self.optionByKey[setting.key] = setting
        first = first or setting.key
      end
    end
  end
  if not (self.selectedOption and self.optionByKey[self.selectedOption]) then
    local saved = self:Sticky() and DB.global.selections.OPTIONS
    self.selectedOption = (saved and self.optionByKey[saved] and saved) or first
  end

  self.scrollBox:SetDataProvider(provider, true)
  self.noResults:SetShown(first == nil)
  self.headerCount:SetText("")
  self:UpdateToggleButton()
  self:UpdateOptionDetails()
end

function Window:SelectOption(key)
  self.selectedOption = key
  self:Remember()
  self.scrollBox:ForEachFrame(function(button, node)
    local setting = node:GetData().setting
    if setting then
      button.SelectedOverlay:SetShown(setting.key == key)
      button.HighlightOverlay:SetShown(setting.key ~= key)
    end
  end)
  self:UpdateOptionDetails()
end

-- ----------------------------------------------------------------------------
-- The details
-- ----------------------------------------------------------------------------

-- The controls under a setting's description: a checkbox, the UI Scale slider, Tab Organization's reset button and
-- tab checkboxes. Made the
-- first time the tab is shown.
function Window:GetOptionControls()
  if self.optionControls then return self.optionControls end
  local controls = CreateFrame("Frame", nil, self.details)
  controls:SetSize(320, 40)

  local check = CreateFrame("CheckButton", nil, controls, "CheckboxWithLabelTemplate")
  check:SetPoint("TOPLEFT", -4, 0)
  check.Text:SetFontObject("GameFontHighlight")
  check.Text:SetText(L.ENABLED)
  check:SetScript("OnClick", function(this)
    local setting = self.optionByKey and self.optionByKey[self.selectedOption]
    if setting and setting.set then setting.set(this:GetChecked() and true or false) end
    if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
    self:RefreshOptions() -- the row's On / Off
  end)
  controls.Check = check

  -- A small Reset button under a scale slider, back to its saved value's default. `slider` not yet shown/placed when
  -- this runs, so the button anchors to it directly rather than waiting on layout.
  local function SliderReset(slider, label, onReset)
    local button = CreateFrame("Button", nil, controls, "UIPanelButtonTemplate")
    button:SetSize(70, 22)
    button:SetText(label)
    button:SetScript("OnClick", onReset)
    button:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", 0, -6)
    return button
  end

  controls.Slider = self:CreateScaleSlider(controls, function() self:RefreshOptions() end)
  if controls.Slider then
    controls.Slider:SetPoint("TOPLEFT", 0, -4)
    controls.ScaleReset = SliderReset(controls.Slider, L.RESET_UI_SCALE, function()
      DB.global.ui_scale = nil -- back to db.lua's default (1)
      local scale = self:SavedScale()
      self:ApplyScale(scale)
      controls.Slider:SetValue(scale)
      self:RefreshOptions()
    end)
  end

  controls.TabScaleSlider = self:CreateTabScaleSlider(controls, function() self:RefreshOptions() end)
  if controls.TabScaleSlider then
    controls.TabScaleSlider:SetPoint("TOPLEFT", 0, -4)
    controls.TabScaleReset = SliderReset(controls.TabScaleSlider, L.RESET_TAB_SIZE, function()
      DB.global.tab_scale = nil -- back to db.lua's default (0.9)
      local scale = self:SavedTabScale()
      self:ApplyTabScale(scale)
      controls.TabScaleSlider:SetValue(scale)
      self:RefreshOptions()
    end)
  end

  local reset = CreateFrame("Button", nil, controls, "UIPanelButtonTemplate")
  reset:SetHeight(22)
  reset:SetPoint("TOPLEFT", 0, -2) -- (across the whole pane: the controls reach its right edge)
  reset:SetPoint("TOPRIGHT", 0, -2)
  reset:SetText(L.RESET_TAB_ORDER)
  reset:SetScript("OnClick", function() self:ResetTabOrder() end)
  controls.Reset = reset

  -- Tab Organization: a checkbox per side tab to show or hide it, in two columns under the reset button (Collected
  -- Data's own checkbox only matters while Collect Mode is on; see OrganizableTabs).
  local tabChecks = CreateFrame("Frame", nil, controls)
  tabChecks:SetPoint("TOPLEFT", reset, "BOTTOMLEFT", 0, -14)
  tabChecks:SetPoint("TOPRIGHT", reset, "BOTTOMRIGHT", 0, -14)
  tabChecks:SetHeight(10)
  tabChecks.boxes = {}
  for i, info in ipairs(self:OrganizableTabs()) do
    local box = CreateFrame("CheckButton", nil, tabChecks, "CheckboxWithLabelTemplate")
    local column, row = (i - 1) % 2, math.floor((i - 1) / 2)
    -- The first column at the left, the second from the middle of the pane on (room for the longest name).
    if column == 0 then
      box:SetPoint("TOPLEFT", tabChecks, "TOPLEFT", -4, -row * 26)
    else
      box:SetPoint("TOPLEFT", tabChecks, "TOP", 16, -row * 26)
    end
    box.Text:SetFontObject("GameFontHighlight")
    box.Text:SetText(("|T%s:16:16:0:0|t %s"):format(info.icon, info.label))
    box.key = info.key
    box:SetScript("OnClick", function(this)
      if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
      if not self:SetTabShown(this.key, this:GetChecked() and true or false) then
        this:SetChecked(true) -- (the last tab showing stays)
      end
    end)
    tabChecks.boxes[#tabChecks.boxes + 1] = box
  end
  controls.TabChecks = tabChecks

  -- Debug Mode: a checkbox per area of debug messages (collector, share, ...), to silence the noisy ones. Under the
  -- Enabled checkbox, in two columns.
  local debugChecks = CreateFrame("Frame", nil, controls)
  debugChecks:SetPoint("TOPLEFT", check, "BOTTOMLEFT", 4, -12)
  debugChecks:SetPoint("RIGHT", controls, "RIGHT")
  debugChecks:SetHeight(10)
  local heading = debugChecks:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  heading:SetPoint("TOPLEFT", 0, 0)
  heading:SetText(L.DEBUG_MESSAGES)
  debugChecks.boxes = {}
  for i, area in ipairs(Addon.DEBUG_AREAS) do
    local box = CreateFrame("CheckButton", nil, debugChecks, "CheckboxWithLabelTemplate")
    local column, row = (i - 1) % 2, math.floor((i - 1) / 2)
    if column == 0 then
      box:SetPoint("TOPLEFT", debugChecks, "TOPLEFT", -4, -20 - row * 26)
    else
      box:SetPoint("TOPLEFT", debugChecks, "TOP", 16, -20 - row * 26)
    end
    box.Text:SetFontObject("GameFontHighlight")
    box.Text:SetText(L["DEBUG_AREA_" .. area:upper()] or area)
    box.area = area
    box:SetScript("OnClick", function(this)
      if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
      DB.global.debug_on = DB.global.debug_on or {}
      DB.global.debug_on[this.area] = this:GetChecked() and true or nil
    end)
    debugChecks.boxes[#debugChecks.boxes + 1] = box
  end
  controls.DebugChecks = debugChecks

  -- A tooltip option's lines: a checkbox per line under Enabled, in two columns, made for the option shown (the boxes
  -- are reused). Greyed out while the option is off.
  local fieldChecks = CreateFrame("Frame", nil, controls)
  fieldChecks:SetPoint("TOPLEFT", check, "BOTTOMLEFT", 4, -12)
  fieldChecks:SetPoint("RIGHT", controls, "RIGHT")
  fieldChecks:SetHeight(10)
  local fieldHeading = fieldChecks:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fieldHeading:SetPoint("TOPLEFT", 0, 0)
  fieldHeading:SetText(L.TOOLTIP_LINES)
  fieldChecks.boxes = {}
  -- Shows the checkboxes for `fields`, greyed out unless `enabled` (the option is on).
  function fieldChecks.ShowFields(fields, enabled)
    for i, field in ipairs(fields) do
      local box = fieldChecks.boxes[i]
      if not box then
        box = CreateFrame("CheckButton", nil, fieldChecks, "CheckboxWithLabelTemplate")
        local column, row = (i - 1) % 2, math.floor((i - 1) / 2)
        if column == 0 then
          box:SetPoint("TOPLEFT", fieldChecks, "TOPLEFT", -4, -20 - row * 26)
        else
          box:SetPoint("TOPLEFT", fieldChecks, "TOP", 16, -20 - row * 26)
        end
        box:SetScript("OnClick", function(this)
          if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
          DB.global.tooltip_off = DB.global.tooltip_off or {}
          DB.global.tooltip_off[this.field] = not this:GetChecked() or nil
          self:RefreshOptions() -- rebuilds the preview below (controls.Preview) with the line now on or off
        end)
        fieldChecks.boxes[i] = box
      end
      box.field = field
      box.Text:SetFontObject(enabled and "GameFontHighlight" or "GameFontDisable")
      box.Text:SetText(L["TOOLTIP_FIELD_" .. field:upper()] or field)
      box:SetChecked(Addon:TooltipShows(field))
      box:SetEnabled(enabled)
      box:Show()
    end
    for i = #fields + 1, #fieldChecks.boxes do fieldChecks.boxes[i]:Hide() end
    -- A real height (not fieldChecks's own nominal 10px), so the preview tooltip below it (controls.Preview) lands
    -- clear of however many rows of checkboxes this option has.
    fieldChecks:SetHeight(20 + math.ceil(#fields / 2) * 26)
    fieldChecks:Show()
  end
  controls.FieldChecks = fieldChecks

  -- The Tooltips options' live preview: drawn by hand (Window:RenderTooltipPreview below) from the same line data
  -- the real tooltip uses (Addon:TooltipShows), rather than a cloned GameTooltip -- a GameTooltip-type frame that
  -- isn't THE global GameTooltip doesn't reliably render as a plain child frame on this client (Helpers.TipLine
  -- never clones one either; it always uses the single global GameTooltip). Ticking a line's checkbox above updates
  -- it immediately, since both read the same Addon:TooltipShows. PREVIEW_BUILDERS below picks which sample tooltip
  -- a setting shows (nil: no preview, e.g. every other options row).
  local preview = Helpers.CreatePanel(controls)
  preview.Name = Helpers.NewText(preview, "GameFontNormal")
  preview.Name:SetPoint("TOPLEFT", 8, -8)
  preview.rows = {}
  controls.Preview = preview

  local previewHeading = Helpers.NewText(controls, "GameFontNormal")
  previewHeading:SetPoint("TOPLEFT", fieldChecks, "BOTTOMLEFT", -4, -12)
  previewHeading:SetText(L.TOOLTIP_PREVIEW)
  controls.PreviewHeading = previewHeading

  preview:SetPoint("TOPLEFT", previewHeading, "BOTTOMLEFT", 4, -6)
  preview:SetPoint("RIGHT", controls, "RIGHT")

  self.optionControls = controls
  return controls
end

-- Which sample tooltip a setting's Preview shows (Addon:PreviewNPCTooltip/PreviewAbilityTooltip, tooltips.lua); keyed
-- by the setting's own key, like Addon.TOOLTIP_FIELDS is. Every other setting shows no preview.
local PREVIEW_BUILDERS = {
  npc_tooltips = function() return Addon:PreviewNPCTooltip() end,
  ability_tooltips = function() return Addon:PreviewAbilityTooltip() end,
}

local PREVIEW_LINE_HEIGHT = 14

-- Draws `lines` (Addon:PreviewNPCTooltip/PreviewAbilityTooltip's NewLines() data) into `preview` by hand: a sample
-- unit/ability name (with its own green dot when tamed, MarkTamedName), then each line, a row of FontStrings reused
-- and hidden/shown as the count changes.
function Window:RenderTooltipPreview(preview, name, lines)
  preview.Name:SetText(name)

  local y = -(preview.Name:GetStringHeight() + 16)
  for i, line in ipairs(lines) do
    local row = preview.rows[i]
    if not row then
      row = { Left = Helpers.NewText(preview, "GameFontNormalSmall"), Right = Helpers.NewText(preview, "GameFontNormalSmall", "RIGHT") }
      preview.rows[i] = row
    end
    row.Left:ClearAllPoints()
    row.Left:SetPoint("TOPLEFT", preview, "TOPLEFT", 8, y)
    row.Right:ClearAllPoints()
    row.Right:SetPoint("TOPRIGHT", preview, "TOPRIGHT", -8, y)
    if line.text then
      row.Left:SetPoint("TOPRIGHT", preview, "TOPRIGHT", -8, y) -- a single line spans the row, like AddLine
      row.Left:SetText(line.text)
      row.Left:SetTextColor(line.r, line.g, line.b)
      row.Right:SetText("")
    else
      row.Left:SetText(line.label)
      row.Left:SetTextColor(1, 1, 1)
      row.Right:SetText(line.value)
      row.Right:SetTextColor(line.r, line.g, line.b)
    end
    row.Left:Show()
    row.Right:Show()
    y = y - PREVIEW_LINE_HEIGHT
  end
  for i = #lines + 1, #preview.rows do
    preview.rows[i].Left:Hide()
    preview.rows[i].Right:Hide()
  end
  preview:SetHeight(-y + 8)
end

function Window:UpdateOptionDetails()
  local controls = self:GetOptionControls()
  local setting = self.optionByKey and self.optionByKey[self.selectedOption]
  if not setting then
    self.details:Hide()
    controls:Hide()
    return
  end
  self.details:Show()
  self.npcLabel:Hide()
  self.npcBox:Hide()
  self.npcBar:Hide()
  self.mapButton:Hide()
  self.miniMap:Hide()

  self.icon:SetTexture(setting.icon)
  self.name:SetText(setting.label)
  self.subtitle:SetText(setting.group or "")
  local text, color = StateText(setting)
  self.facts:SetText(text ~= "" and ("%s: %s"):format(Colors.Label(L.STATUS), color(text)) or "")
  -- A description can be a function, worked out when it is shown (Send Name's example badge).
  local description = setting.description
  if type(description) == "function" then description = description() end
  self.description:SetText(description or "")
  self:PlaceDescription()

  controls:ClearAllPoints()
  controls:SetPoint("TOPLEFT", self.description, "BOTTOMLEFT", 0, -16)
  controls:SetPoint("RIGHT", self.details, "RIGHT", -20, 0) -- (the reset button and the tab checkboxes use the width)
  controls:Show()
  controls.Check:SetShown(setting.kind == "check")
  if setting.kind == "check" then controls.Check:SetChecked(setting.get() and true or false) end
  if controls.Slider then
    controls.Slider:SetShown(setting.kind == "scale")
    if setting.kind == "scale" then controls.Slider:SetValue(self:SavedScale()) end
  end
  if controls.ScaleReset then controls.ScaleReset:SetShown(setting.kind == "scale") end
  if controls.TabScaleSlider then
    controls.TabScaleSlider:SetShown(setting.kind == "tabscale")
    if setting.kind == "tabscale" then controls.TabScaleSlider:SetValue(self:SavedTabScale()) end
  end
  if controls.TabScaleReset then controls.TabScaleReset:SetShown(setting.kind == "tabscale") end
  controls.Reset:SetShown(setting.kind == "taborder")
  controls.TabChecks:SetShown(setting.kind == "taborder")
  controls.DebugChecks:SetShown(setting.key == "debug")
  if setting.fields then
    controls.FieldChecks.ShowFields(setting.fields, setting.get() and true or false)
  else
    controls.FieldChecks:Hide()
  end
  -- No preview while the setting itself is off: the real tooltip would show nothing either.
  local buildPreview = PREVIEW_BUILDERS[setting.key]
  local showPreview = buildPreview ~= nil and setting.get() and true or false
  controls.PreviewHeading:SetShown(showPreview)
  controls.Preview:SetShown(showPreview)
  if showPreview then
    local name, lines = buildPreview()
    self:RenderTooltipPreview(controls.Preview, name, lines)
  end
  if setting.key == "debug" then
    for _, box in ipairs(controls.DebugChecks.boxes) do
      box:SetChecked((DB.global.debug_on or {})[box.area] == true)
    end
  end
  if setting.kind == "taborder" then
    for _, box in ipairs(controls.TabChecks.boxes) do box:SetChecked(self:TabShown(box.key)) end
  end
end
