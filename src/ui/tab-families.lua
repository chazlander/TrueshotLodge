local _, Addon = ...
local Colors = Addon:GetModule("Colors")
local DB = Addon:GetModule("DB")
local Helpers = Addon:GetModule("Helpers")
local L = Addon:GetModule("Locale")
local Window = Addon:GetModule("Window")

-- The "Families" tab, as TrueshotLodge.com/families: the pet families by type (Cunning, Ferocity, Tenacity) on the left,
-- each with its number of tameable creatures; on the right the selected one: its unique ability, type and diet, the
-- common and passive abilities it learns, and its tameable creatures with their Map Location buttons. The title bar's
-- Zone Filter and Filter by Level narrow the creatures, as on the Bounties tab.

local Line, PlayClick, SetSpellTooltip = Helpers.Line, Helpers.PlayClick, Helpers.SetSpellTooltip
local QUESTION_MARK_ICON = Helpers.QUESTION_MARK_ICON
local TYPE_ORDER = { Cunning = 1, Ferocity = 2, Tenacity = 3 } -- then families without a type

-- Each family's tameable creatures (npc ids), worked out once: the data does not change while playing.
local creatureIds
local function FamilyCreatureIds(family)
  if not creatureIds then
    creatureIds = {}
    for id, npc in pairs(Addon.TameableNPCs or {}) do
      if npc.family and not Addon.IGNORED_NPC_IDS[id] then
        creatureIds[npc.family] = creatureIds[npc.family] or {}
        table.insert(creatureIds[npc.family], id)
      end
    end
  end
  return creatureIds[family] or {}
end

-- What a family learns, as the website lists it: its unique ability, then the common and the passive abilities (those
-- every family learns, and those of its own). The attack speed passives are not learned: they are left out.
local familyAbilities = {} -- family -> { unique, common, passive }: the data does not change while playing
local function FamilyAbilities(family)
  local cached = familyAbilities[family]
  if cached then return cached.unique, cached.common, cached.passive end
  local unique, common, passive = nil, {}, {}
  for _, ability in pairs(Addon.TameableAbilities or {}) do
    local tab = Addon:GetAbilityTab(ability)
    local forAll = #(ability.learned_by or {}) == 0
    local own = false
    for _, name in ipairs(ability.learned_by or {}) do
      if name == family then own = true end
    end
    if tab == "UNIQUE" and own then
      unique = ability
    elseif tab == "COMMON" and (forAll or own) then
      common[#common + 1] = ability
    elseif tab == "PASSIVE" and (forAll or own) then
      passive[#passive + 1] = ability
    end
  end
  local byName = function(a, b) return a.name < b.name end
  table.sort(common, byName)
  table.sort(passive, byName)
  familyAbilities[family] = { unique = unique, common = common, passive = passive }
  return unique, common, passive
end

-- ----------------------------------------------------------------------------
-- The ability icons of the details: each shows the game's own spell tooltip on hover
-- ----------------------------------------------------------------------------

-- One size throughout the details: the unique, common and passive ability icons, and Diet's own food icons (as the
-- family icon beside each row of the list, Window:InitFamilyButton).
local ICON_SIZE, ICON_GAP = 14, 2
-- Both columns' own rows (left: Type, Diet; right: Family, Common, Passive): the same fixed gap under each other,
-- so each column reads evenly regardless of a row's icons (see FillDietRow) -- used between every row, not only
-- the first, so the rhythm down a column never changes partway.
local FACTS_GAP = 8
-- How far left of Window.facts' own column the right column starts: clear of the longest ability names (as long as
-- "Demoralizing Screech"), so the two columns read as evenly spaced as the left column's own margin.
local RIGHT_COLUMN_SHIFT = 55
-- Both columns start this much further down than the name's own row, the same amount for each, so Type still lines
-- up with Family (and Diet with Common) even though they are now a few pixels lower than the name's top.
local COLUMN_Y_NUDGE = 4

local function AbilityOnEnter(button)
  if button.spellId then SetSpellTooltip(button, button.spellId) end
end

-- An icon button (a spell's icon with its tooltip), from the row's pool.
local function IconButton(row, index)
  row.icons = row.icons or {}
  local button = row.icons[index]
  if not button then
    button = CreateFrame("Button", nil, row)
    button:SetSize(ICON_SIZE, ICON_SIZE)
    button.texture = button:CreateTexture(nil, "ARTWORK")
    button.texture:SetAllPoints()
    button.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    button:SetScript("OnEnter", AbilityOnEnter)
    button:SetScript("OnLeave", GameTooltip_Hide)
    row.icons[index] = button
  end
  return button
end

-- "Common: [] [] []": a label, then the abilities' icons on the same line, never their names (Family and Passive
-- use the same row shape, stacked under each other: UpdateFamilyDetails). `emptyText`: shown instead of the icons
-- rather than hiding the row entirely (Family's "Family: None"); without it an empty row is hidden (Common,
-- Passive never show "None").
local function FillRow(row, label, abilities, emptyText)
  if #abilities == 0 and emptyText then
    row.label:SetText(Line(label, emptyText))
    for _, button in ipairs(row.icons or {}) do button:Hide() end
    row:Show()
    return
  end
  row.label:SetText(Colors.Label(label) .. ":")
  for index, ability in ipairs(abilities) do
    local button = IconButton(row, index)
    button.texture:SetTexture(ability.icon or QUESTION_MARK_ICON)
    button.spellId = ability.ranks[1] and ability.ranks[1].spell_id
    button:ClearAllPoints()
    if index == 1 then
      button:SetPoint("LEFT", row.label, "RIGHT", 8, 0)
    else
      button:SetPoint("LEFT", row.icons[index - 1], "RIGHT", ICON_GAP, 0)
    end
    button:Show()
  end
  for index = #abilities + 1, #(row.icons or {}) do row.icons[index]:Hide() end
  row:SetShown(#abilities > 0)
end

-- ----------------------------------------------------------------------------
-- The Diet row's icons: real icon frames (as tab-stable.lua's own FoodIcon row), not an icon embedded inside
-- Window.facts' text -- embedded there, an icon that size unbalances that fontstring's own line spacing (it
-- crowds the line above and leaves too much room before the one below it) instead of sitting evenly under Type.
-- ----------------------------------------------------------------------------

local function FoodIconOnEnter(button)
  GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
  GameTooltip:SetText(button.foodName, 1, 1, 1)
  GameTooltip:Show()
end

-- One of the Diet row's icons, pooled like the ability icons (IconButton): built once, repositioned as the
-- selected family's foods change.
local function FoodIcon(row, index)
  row.icons = row.icons or {}
  local button = row.icons[index]
  if not button then
    button = CreateFrame("Frame", nil, row)
    button:SetSize(ICON_SIZE, ICON_SIZE)
    button.texture = button:CreateTexture(nil, "ARTWORK")
    button.texture:SetAllPoints()
    button.texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    button:EnableMouse(true)
    button:SetScript("OnEnter", FoodIconOnEnter)
    button:SetScript("OnLeave", GameTooltip_Hide)
    row.icons[index] = button
  end
  return button
end

-- "Diet: [] [] []": the label, then one icon per food, packed left to right after it (as FillRow does for the
-- ability icons); "Diet: None" in plain text for a family with no foods.
local function FillDietRow(row, foods)
  local icons = Addon.TameableFoods or {}
  if not foods or #foods == 0 then
    row.label:SetText(Line(L.DIET, L.NONE))
    for _, button in ipairs(row.icons or {}) do button:Hide() end
    return
  end
  row.label:SetText(Colors.Label(L.DIET) .. ":")
  for index, food in ipairs(foods) do
    local button = FoodIcon(row, index)
    button.texture:SetTexture(icons[food] or QUESTION_MARK_ICON)
    button.foodName = food
    button:ClearAllPoints()
    if index == 1 then
      button:SetPoint("LEFT", row.label, "RIGHT", 8, 0)
    else
      button:SetPoint("LEFT", row.icons[index - 1], "RIGHT", ICON_GAP, 0)
    end
    button:Show()
  end
  for index = #foods + 1, #row.icons do row.icons[index]:Hide() end
end

-- The details' own parts (made once, shown only on this tab: Window:UpdateTabs), two columns under the name: Type
-- and Diet on the left, and Family (the unique ability), Common and Passive on the right.
function Window:FamilyWidgets()
  if self.familyWidgets then return self.familyWidgets end
  local details = self.details
  local widgets = CreateFrame("Frame", nil, details)
  widgets:SetSize(1, 1)

  -- Left column, under the name: Type, then Diet's own food icons (FillDietRow) the same fixed gap under it.
  local type_ = Helpers.NewText(widgets, "GameFontHighlightSmall")
  type_:SetPoint("TOPLEFT", self.name, "BOTTOMLEFT", 0, -4 - COLUMN_Y_NUDGE)
  -- Clear of the right column (as SetTopWide bounds name/subtitle), which itself starts RIGHT_COLUMN_SHIFT left of
  -- Window.facts' own column: keep the same margin between the columns as the right column moves.
  type_:SetPoint("RIGHT", self.facts, "LEFT", -12 - RIGHT_COLUMN_SHIFT, 0)
  widgets.type = type_

  local diet = CreateFrame("Frame", nil, widgets)
  diet:SetHeight(ICON_SIZE)
  diet.label = diet:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  diet.label:SetPoint("LEFT", 0, 0)
  widgets.diet = diet

  -- Right column, left of Window.facts' own column by RIGHT_COLUMN_SHIFT and the same few pixels below its own
  -- top as the left column is below the name (COLUMN_Y_NUDGE: its text stays blank on this tab; everything here
  -- anchors to its position instead, so this tab's layout never has to move the shared widget): Family (the
  -- unique ability, just its icon, no name), then Common and Passive, each the same row shape (FillRow), all
  -- three the same fixed gap apart so the column's rhythm never changes partway down it.
  local abilities = CreateFrame("Frame", nil, widgets)
  abilities:SetPoint("TOPLEFT", self.facts, "TOPLEFT", -RIGHT_COLUMN_SHIFT, -COLUMN_Y_NUDGE)
  abilities:SetPoint("RIGHT", self.details, "RIGHT", -20, 0)
  local function NewRow()
    local row = CreateFrame("Frame", nil, abilities)
    row:SetHeight(ICON_SIZE)
    -- The same font as Type and Diet's own labels (not a smaller one), so every row's label sits at the same
    -- baseline and the column reads as one even column, not a mix of sizes.
    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.label:SetPoint("LEFT", 0, 0)
    return row
  end
  abilities.family, abilities.common, abilities.passive = NewRow(), NewRow(), NewRow()
  widgets.abilities = abilities

  self.familyWidgets = widgets
  return widgets
end

-- ----------------------------------------------------------------------------
-- The list
-- ----------------------------------------------------------------------------

-- The types with their families: { { key, name, rows = { { key, family, info, count, creatures } } } }. With the Zone
-- or Level filter on, or a search (which looks for creatures), a family none of whose creatures are left is not
-- listed (as on the Looks and ability tabs), and neither is a type with no family left.
function Window:GetFamilyGroups()
  local zone, level = self:ZoneFilter(), UnitLevel("player") or 1
  local filtered = zone ~= nil or DB.global.filter_by_level or self:RaresOnly() or DB.global.filter_tamed
    or DB.global.filter_favorites or self:CreatureSearch() ~= nil
  local byType = {}
  for family, info in pairs(Addon.TameableFamilies or {}) do
    local named = self:HeadingMatches(family)
    local creatures = self:BountyCreatures(FamilyCreatureIds(family), zone, level, false, named) -- (the filters, the search)
    if #creatures > 0 or not filtered then
      local typeName = info.type or L.OTHER
      byType[typeName] = byType[typeName] or { key = "families:" .. typeName, name = typeName, rows = {} }
      table.insert(byType[typeName].rows, { key = family, family = family, info = info, count = #creatures,
        creatures = creatures })
    end
  end
  local groups = {}
  for _, group in pairs(byType) do
    table.sort(group.rows, function(a, b) return a.family < b.family end)
    groups[#groups + 1] = group
  end
  table.sort(groups, function(a, b)
    local x, y = TYPE_ORDER[a.name] or 99, TYPE_ORDER[b.name] or 99
    if x ~= y then return x < y end
    return a.name < b.name
  end)
  return groups
end

local function FamilyOnClick(button)
  PlayClick()
  Window:SelectFamily(button.ftFamily.key)
end

local function FamilyOnEnter(button)
  local row = button.ftFamily
  GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
  GameTooltip:SetText(Addon:FamilyLabel(row.family))
  if row.info.type then GameTooltip:AddLine(row.info.type, 1, 1, 1) end
  GameTooltip:Show()
end

function Window:InitFamilyButton(button, row)
  button.Label:SetText(("|T%s:16:16:0:0|t %s"):format(row.info.icon or QUESTION_MARK_ICON, Addon:FamilyLabel(row.family)))
  button.Label:SetVertexColor(Colors.Default:GetRGB())
  -- The number of tameable creatures, on the right like a badge (as on the Bounties tab).
  self:SetRowCount(button, row.count)
  self:SetRowSelected(button, self.selectedFamily == row.key)

  button.ftFamily = row
  button:RegisterForClicks("LeftButtonUp")
  button:SetScript("OnClick", FamilyOnClick)
  button:SetScript("OnEnter", FamilyOnEnter)
  button:SetScript("OnLeave", GameTooltip_Hide)
end

function Window:RefreshFamilies()
  local groups = self:GetFamilyGroups()
  local provider = CreateTreeDataProvider()
  self.listKeys = {}
  self.familyByKey = {}
  self.familyHeadersSeen = self.familyHeadersSeen or {}
  local first, families, creatures = nil, 0, 0
  for _, group in ipairs(groups) do
    self.listKeys[#self.listKeys + 1] = group.key
    -- A type starts open the first time it is shown; after that it stays as the player left it.
    if not self.familyHeadersSeen[group.key] then
      self.familyHeadersSeen[group.key] = true
      self.expanded[group.key] = true
    end
    local category = provider:Insert({ categoryInfo = { name = group.name }, key = group.key })
    self:SetCollapsed(category, group.key)
    for _, row in ipairs(group.rows) do
      category:Insert({ family = row })
      self.familyByKey[row.key] = row
      first = first or row.key
      families, creatures = families + 1, creatures + row.count
    end
  end
  -- The selection: the one shown before, else the one saved (sticky selections), else the first.
  if not (self.selectedFamily and self.familyByKey[self.selectedFamily]) then
    local saved = self:Sticky() and DB.global.selections.FAMILIES
    self.selectedFamily = (saved and self.familyByKey[saved]) and saved or first
  end

  self.scrollBox:SetDataProvider(provider)
  self.noResults:SetShown(first == nil)
  self.headerCount:SetFormattedText(L.FAMILY_COUNTS, families, creatures)
  self:UpdateToggleButton()
  self:UpdateFamilyDetails()
end

function Window:SelectFamily(key)
  self.selectedFamily = key
  self:Remember()
  self:MarkSelected("family", function(row) return row.key == key end)
  self:UpdateFamilyDetails()
end

-- ----------------------------------------------------------------------------
-- The details
-- ----------------------------------------------------------------------------

function Window:UpdateFamilyDetails()
  local row = self.selectedFamily and self.familyByKey and self.familyByKey[self.selectedFamily]
  if not row then
    self.details:Hide()
    return
  end
  self.details:Show()
  self.mapButton:Hide()
  self.miniMap:Hide()
  local widgets = self:FamilyWidgets()
  widgets:Show()

  local family, info = row.family, row.info
  local unique, common, passive = FamilyAbilities(family)
  self.icon:SetTexture(info.icon or QUESTION_MARK_ICON)
  self.name:SetText(Addon:FamilyLabel(family))
  self.subtitle:SetText("")
  self.facts:SetText("") -- the right column anchors to its position instead (FamilyWidgets); its own text stays blank

  -- Left column, under the name: Type, then Diet right under it, the same fixed gap below (not auto-flowed as one
  -- multi-line fontstring: see FillDietRow).
  widgets.type:SetText(Line(L.TYPE, info.type or L.NONE))
  local diet = widgets.diet
  FillDietRow(diet, info.foods)
  diet:ClearAllPoints()
  diet:SetPoint("TOPLEFT", widgets.type, "BOTTOMLEFT", 0, -FACTS_GAP)
  -- A plain Frame (unlike an auto-sizing FontString) needs its width resolved too, or its whole rect -- and
  -- everything anchored to it, like the label above -- never resolves and stays invisible though still "shown".
  diet:SetPoint("RIGHT", self.facts, "LEFT", -12 - RIGHT_COLUMN_SHIFT, 0)

  -- Right column: Family (just its icon, no name: FillRow never shows one), then Common and Passive, all three the
  -- same fixed gap apart (FACTS_GAP) so the column's rhythm never changes partway down it.
  self.description:SetText("")
  self:PlaceDescription()
  local abilities = widgets.abilities
  FillRow(abilities.family, L.FAMILY, unique and { unique } or {}, L.NONE)
  FillRow(abilities.common, L.COMMON, common)
  FillRow(abilities.passive, L.PASSIVE, passive)
  local y = 0
  for _, line in ipairs({ abilities.family, abilities.common, abilities.passive }) do
    line:ClearAllPoints()
    if line:IsShown() then
      line:SetPoint("TOPLEFT", abilities, "TOPLEFT", 0, -y)
      line:SetPoint("RIGHT", abilities, "RIGHT")
      y = y + ICON_SIZE + FACTS_GAP
    end
  end
  abilities:SetHeight(math.max(1, y))

  -- The creatures start under whichever column runs lower: the icon, the left column (Type, Diet), or the right
  -- column (Family, Common, Passive) -- worked out from the sizes, as the layout is not resolved yet.
  local top = Window.DETAILS_TOP
  local nameBottom = top + 6 + (self.name:GetStringHeight() or 0) + 4 + COLUMN_Y_NUDGE
  local leftBottom = nameBottom + (widgets.type:GetStringHeight() or 0) + FACTS_GAP + diet:GetHeight()
  local rightBottom = top + 4 + COLUMN_Y_NUDGE + y
  local iconBottom = top + self.iconButton:GetHeight()
  self.npcLabel:ClearAllPoints()
  self.npcLabel:SetPoint("TOPLEFT", self.details, "TOPLEFT", Window.DETAILS_LEFT,
    -(math.max(iconBottom, leftBottom, rightBottom) + 10))
  self.npcLabel:SetPoint("RIGHT", self.details, "RIGHT", -20, 0)

  -- The heading itself ("Tameable beasts (N)") is dropped: the count is already on the family's own row in the
  -- list (Window:InitFamilyButton); only an empty list's own explanation (no match for the filters, or none at
  -- all) is worth a line here.
  self:ShowBountyCreatures(row.creatures, L.FAMILY_CREATURES, L.FAMILY_NONE)
  if #row.creatures > 0 then self.npcLabel:SetText("") end
end
