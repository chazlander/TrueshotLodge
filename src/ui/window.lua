local ADDON_NAME, Addon = ...
local Colors = Addon:GetModule("Colors")
local DB = Addon:GetModule("DB")
local L = Addon:GetModule("Locale")
local PinHelper = Addon:GetModule("PinHelper")
local UI = Addon:GetModule("UI")
local Window = Addon:GetModule("Window")
local Helpers = Addon:GetModule("Helpers")
local NewText, TemplateExists = Helpers.NewText, Helpers.TemplateExists
local SetSpellTooltip = Helpers.SetSpellTooltip

-- The tabs live in files of their own: window-tabs.lua (the column of tabs), tab-abilities.lua (Unique, Common,
-- Passive, Passive Attack Speed), tab-trainers.lua, tab-stable.lua, tab-options.lua, tab-collector.lua; the helpers
-- they share are in helpers.lua. This file is the window itself: the frame, the list and the details they fill.
--
-- The addon's window, styled after the profession window (Blacksmithing, ...): abilities as collapsible
-- headers with their ranks under them on the left, the selected rank on the right, and side tabs for
-- Unique, Common, Passive and Options. It reuses Blizzard's frame templates and art; Blizzard's
-- profession templates are loaded on demand. When anything it needs is missing, the window is not shown
-- and a message says why.

local TEMPLATES_ADDON = "Blizzard_ProfessionsTemplates"
local REQUIRED_TEMPLATES = {
  "PortraitFrameTemplate",
  "NineSlicePanelTemplate",
  "SearchBoxTemplate",
  "WowScrollBoxList",
  "MinimalScrollBar",
  "LargeSideTabButtonTemplate",
  "UIPanelButtonTemplate",
  "CheckboxWithLabelTemplate",
  "ProfessionsRecipeListCategoryTemplate",
  "ProfessionsRecipeListRecipeTemplate",
}

-- The frame is as wide as the profession background art (665 pixels) plus the 3 pixel frame edge on each side.
local WIDTH, HEIGHT = 671, 594
-- UI Scale on the Options tab: the window's own scale, in steps of 5%.
local MIN_SCALE, MAX_SCALE, SCALE_STEP = 0.5, 1.5, 0.05
local SEARCH_DELAY = 0.15 -- seconds of no typing before the list follows the search box
local LIST_WIDTH = Helpers.LIST_WIDTH
local HEADER_X = 84 -- where the tab's title and count start: clear of the logo, with some room
local DETAILS_TOP = 12 -- the room above the details pane's top row (the icon, name and facts)
local DETAILS_LEFT = 12 -- the room left of the details pane's content
local FACTS_X = 246 -- where the details start in the right-hand pane (right of the icon, name and rank)
Window.DETAILS_TOP, Window.DETAILS_LEFT = DETAILS_TOP, DETAILS_LEFT -- (the Families tab lays out its own top row)
local MINI_MAP_WIDTH = Helpers.MINI_MAP_WIDTH
-- The details icon: Blizzard's CircularGiantItemButtonTemplate (true), or a ring drawn here (false). Since October 2026
-- the client draws that template's ring wrong: a dark square over part of the icon, in Blizzard's own profession window
-- too. Set it back to true once a client update fixes it.
local BLIZZARD_ICON_RING = false

-- The Bounties tab's icon: the website's Bounties tab icon (a contract), or a scroll when this client lacks it.
Window.BOUNTY_ICON = (GetFileIDFromPath and GetFileIDFromPath("Interface\\Icons\\INV_Inscription_80_Contract_Embers"))
  or "Interface\\Icons\\INV_Scroll_03"

-- Each tab, in the side tabs' default order. Besides what the side tab shows (label, title, icon), a tab names the
-- Window functions that fill it, so the window itself never has to know which tabs exist:
--   refresh    fills the tab (the list and the details); the four ability tabs share RefreshAbilities
--   details    fills the details pane for what is selected
--   selection  the Window field that holds the tab's selection, which Sticky Selections saves
-- A new tab is one entry here and a file of its own with those functions (and, for a new kind of list row, an entry
-- in ROW_KINDS below); .tools/smoke.py checks that every tab's functions exist and are reached.
local TABS = {
  -- First, as on the website (which opens on it).
  { key = "FAMILIES", label = L.FAMILIES, title = L.PET_FAMILIES, icon = "Interface\\Icons\\Ability_Hunter_Pet_Wolf",
    refresh = "RefreshFamilies", details = "UpdateFamilyDetails", selection = "selectedFamily" },
  { key = "UNIQUE", label = L.UNIQUE, title = L.UNIQUE_ABILITIES, icon = "Interface\\Icons\\Ability_Hunter_BeastTaming" },
  { key = "COMMON", label = L.COMMON, title = L.COMMON_ABILITIES, icon = "Interface\\Icons\\Ability_Racial_Cannibalize" },
  { key = "PASSIVE", label = L.PASSIVE, title = L.PASSIVE_ABILITIES, icon = "Interface\\Icons\\Spell_Nature_UnyeildingStamina" },
  { key = "ATTACK", label = L.ATTACK_SPEEDS, title = L.ATTACK_SPEEDS, icon = "Interface\\Icons\\INV_Misc_PocketWatch_01" },
  { key = "TRAINERS", label = L.TRAINERS, title = L.TRAINERS, icon = "Interface\\Icons\\Ability_Hunter_BeastTraining",
    refresh = "RefreshTrainers", details = "UpdateTrainerDetails" }, -- (its selection is saved by id: Window:Remember)
  -- The website's Looks tab icon (Trade_Archaeology_HighborneSoulMirror), by file id.
  { key = "LOOKS", label = L.LOOKS, title = L.LOOKS, icon = 458243,
    refresh = "RefreshLooks", details = "UpdateLookDetails", selection = "selectedLook" },
  { key = "BOUNTIES", label = L.BOUNTIES, title = L.BOUNTIES, icon = Window.BOUNTY_ICON,
    refresh = "RefreshBounties", details = "UpdateBountyDetails", selection = "selectedBounty" },
  -- The website's Search icon (a bare FileDataID, as the Looks tab's): a creature link opens its profile,
  -- so there is no "selection" of its own to remember. Filters across the top as dropdowns, as on the website
  -- (tab-search.lua); an earlier layout with the filters as rows down the left shared that same file name, kept
  -- beside this one to compare in game, then deleted once this one won out (key "SEARCHTOP": a leftover from when
  -- this file was tab-search-top.lua, before the rename).
  { key = "SEARCHTOP", label = L.SEARCH, title = L.SEARCH, icon = 134442,
    refresh = "RefreshSearchTop", details = "UpdateSearchTopDetails" },
  { key = "STABLE", label = L.STABLE, title = L.STABLE, icon = "Interface\\Icons\\Ability_Hunter_BeastCall",
    refresh = "RefreshStable" },
  -- No side tabs: the gear and the "?" by the close button open these (Window:CreateTitleButtons).
  { key = "OPTIONS", label = L.OPTIONS, title = L.OPTIONS, icon = "Interface\\Icons\\INV_Misc_Gear_01", noSideTab = true,
    refresh = "RefreshOptions", details = "UpdateOptionDetails", selection = "selectedOption" },
  { key = "HELP", label = L.HELP, title = L.HELP, icon = "Interface\\Icons\\INV_Misc_QuestionMark", noSideTab = true,
    refresh = "RefreshHelp", details = "UpdateHelpDetails", selection = "selectedHelp" },
  -- No side tab: the window's own icon (top left, Window:CreatePortrait) opens it.
  { key = "HOME", label = L.HOME, title = L.HOME, icon = Addon.ICON, noSideTab = true, refresh = "RefreshHome" },
  -- No side tab either: a creature's name opens its profile (tab-pet.lua).
  { key = "PET", label = L.PET_PROFILE, title = L.PET_PROFILE, icon = "Interface\\Icons\\Ability_Hunter_BeastTaming", noSideTab = true,
    refresh = "RefreshPetProfile" },
  -- Last, so the tabs above never move: it is only shown while collecting is on.
  { key = "COLLECTOR", label = L.COLLECTED_DATA, title = L.COLLECTED_DATA, icon = "Interface\\Icons\\INV_Misc_Note_02",
    refresh = "RefreshCollector", details = "UpdateCollectedDetails" },
}
Window.TABS = TABS -- the side tabs (window-tabs.lua) are made from it
local TAB_BY_KEY = {}
for _, info in ipairs(TABS) do TAB_BY_KEY[info.key] = info end

-- ============================================================================
-- Availability
-- ============================================================================

-- Loads Blizzard's profession templates (once) and checks everything the window needs exists.
function Window:IsAvailable()
  if self.available ~= nil then return self.available end

  local loadAddOn = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
  if loadAddOn then
    local ok, loaded, reason = pcall(loadAddOn, TEMPLATES_ADDON)
    if not (ok and loaded) then Addon:Debug("window: could not load", TEMPLATES_ADDON, reason or loaded) end
  end

  local available = CreateScrollBoxListTreeListView and CreateScrollBoxListLinearView and CreateTreeDataProvider
    and CreateDataProvider and ScrollUtil and true or false
  for _, name in ipairs(REQUIRED_TEMPLATES) do
    if not TemplateExists(name) then
      Addon:Debug("window: missing template", name)
      available = false
    end
  end

  if available then
    local ok, err = pcall(self.Create, self)
    if not ok then
      Addon:Debug("window: could not be created:", err)
      if self.frame then self.frame:Hide() end
      available = false
    end
  end

  self.available = available
  return available
end

function Window:IsShown()
  return self.frame ~= nil and self.frame:IsShown()
end

function Window:Show()
  if not self:IsAvailable() then
    Addon:Print(L.WINDOW_UNAVAILABLE)
    return
  end
  self.frame:Show()
end

function Window:Hide()
  if self.frame then self.frame:Hide() end
end

-- The UI module (minimap icon, slash command) opens and closes this window.
function UI:IsShown() return Window:IsShown() end
function UI:Show() Window:Show() end
function UI:Hide() Window:Hide() end
function UI:Toggle()
  if Window:IsShown() then Window:Hide() else Window:Show() end
end

-- Opens the window on a section (`/tsl options`, `/tsl help`); the title bar's button then goes back to the tab before.
function UI:ShowSection(key)
  Window:Show()
  if not Window:IsShown() then return end
  if not (Window.titleSections or {})[Window.tab] then Window.tabBeforeTitle = Window.tab end
  Window:SelectTab(key)
end

-- ============================================================================
-- Helpers
-- ============================================================================

-- ============================================================================
-- Frame
-- ============================================================================

-- The portrait like the website's: the logo (the TrueshotLodge target) without the bronze ring, a little larger than
-- the round portrait was and centred where it was, over the frame's corner. false brings back the ringed portrait.
local BADGE_PORTRAIT = true
local BADGE_SCALE = 1.2 -- the target against the round portrait's size
local BADGE_PAD = 1.15 -- media/logo.tga's room around the target for its shadow (.tools/build/make_logo_icons.py)

-- The window's own icon, top left: clicking it opens Home (the banner and this version's changelog, tab-home.lua),
-- the same corner other addons' logos open an about page from.
local function OpenHome()
  Addon:GetModule("UI"):ShowSection("HOME")
end

function Window:CreatePortrait(frame)
  frame:SetPortraitToAsset(Addon.ICON)
  if not BADGE_PORTRAIT then
    local container = frame.PortraitContainer
    local portrait = (container and container.portrait) or frame.portrait
    if portrait then
      local clickable = container or portrait
      clickable:EnableMouse(true)
      clickable:SetScript("OnMouseUp", OpenHome)
    end
    return
  end
  local container = frame.PortraitContainer
  local portrait = (container and container.portrait) or frame.portrait
  if not portrait then return end

  local size = portrait:GetWidth()
  if not size or size <= 0 then size = 60 end
  local badge = CreateFrame("Button", nil, frame)
  badge:SetSize(size * BADGE_SCALE * BADGE_PAD, size * BADGE_SCALE * BADGE_PAD)
  badge:SetPoint("CENTER", portrait, "CENTER")
  -- Above the border art and anything the template layers over the corner.
  local level = frame:GetFrameLevel()
  if frame.NineSlice then level = math.max(level, frame.NineSlice:GetFrameLevel()) end
  if container then level = math.max(level, container:GetFrameLevel()) end
  badge:SetFrameLevel(level + 10)
  local texture = badge:CreateTexture(nil, "OVERLAY")
  texture:SetAllPoints()
  texture:SetTexture(Addon.LOGO)
  self.badge = badge

  local highlight = badge:CreateTexture(nil, "HIGHLIGHT")
  highlight:SetAllPoints()
  highlight:SetTexture(Addon.LOGO)
  highlight:SetBlendMode("ADD")
  highlight:SetAlpha(0.35)
  badge:SetScript("OnClick", OpenHome)
  badge:SetScript("OnEnter", function(this)
    GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
    GameTooltip:SetText(L.HOME)
    GameTooltip:Show()
  end)
  badge:SetScript("OnLeave", GameTooltip_Hide)

  -- No ring: hide the round portrait and give the border the plain corner of a frame without a portrait.
  local ring = container or portrait
  ring:Hide()
  if frame.NineSlice and NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
    local ok, err = pcall(NineSliceUtil.ApplyLayoutByName, frame.NineSlice, "ButtonFrameTemplateNoPortrait")
    if not ok then Addon:Debug("window: no portrait-less border:", err) end
  end
end

function Window:Create()
  local frameName = ADDON_NAME .. "Frame"
  local frame = CreateFrame("Frame", frameName, UIParent, "PortraitFrameTemplate")
  self.frame = frame
  frame:Hide()
  frame:SetSize(WIDTH, HEIGHT)
  frame:SetPoint("CENTER")
  frame:SetToplevel(true)
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  frame:SetTitle(("%s %s"):format(Addon.TITLE, Colors.Primary(Addon.VERSION or "")))
  self:CreatePortrait(frame)
  self:CreateTitleButtons(frame) -- the gear (Options) and "?" (Help) by the close button
  self:CreateFilterButtons(frame) -- Level, Zone, Pet (and Faction) at the right of the header
  self:CreateZoneFilter(frame) -- the Zone Filter follows you into a new zone (zone-filter.lua)
  frame:SetScale(self:SavedScale())
  frame:HookScript("OnShow", function() self:Refresh() end)
  frame:HookScript("OnHide", function() self:OnHide() end)
  self:HookCollectorPolling(frame)
  self:CreateClearButton(frame)
  self:CreateSearchTopBar(frame)
  self:CreateSearchTopList(frame)
  -- Filter by Pet follows the pet: relist when it is summoned, dismissed or replaced.
  -- The level filter and highlight follow the character's level.
  frame:RegisterEvent("UNIT_PET")
  frame:RegisterEvent("PLAYER_LEVEL_UP")
  frame:HookScript("OnEvent", function(_, event, unit)
    if not frame:IsShown() then return end
    if unit == "player" then self:UpdateFilterButtons() end -- the Pet button needs a pet
    if event == "PLAYER_LEVEL_UP" or (unit == "player" and DB.global.filter_by_pet) then self:Refresh() end
  end)
  tinsert(UISpecialFrames, frameName) -- Escape closes it.
  -- The close button hides its frame through HideUIPanel, which does nothing in combat. This window is
  -- not protected, so hide it directly; returning false tells the button not to call HideUIPanel.
  frame.onCloseCallback = function()
    frame:Hide()
    return false
  end

  -- The selected tab's title, and a count under it (like the profession window's skill bar): on the left, clear of
  -- the logo, with the filter buttons at the other end of the same band.
  self.header = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  self.header:SetPoint("TOPLEFT", HEADER_X, -32)
  self.header:SetJustifyH("LEFT")
  local font, size, flags = self.header:GetFont()
  if font and size then self.header:SetFont(font, size - 2, flags) end -- a size under the template's
  self.headerCount = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  self.headerCount:SetPoint("TOPLEFT", self.header, "BOTTOMLEFT", 0, -4)
  self.headerCount:SetJustifyH("LEFT")
  font, size, flags = self.headerCount:GetFont()
  if font and size then self.headerCount:SetFont(font, size - 1, flags) end

  local background = frame:CreateTexture(nil, "BACKGROUND", nil, -3)
  if background:SetAtlas("Profession-Background-Template2", true) == false then background:Hide() end
  background:SetPoint("TOPLEFT", 3, -21)

  self:CreateSideTabs(frame)
  self:CreateList(frame)
  self:CreateDetails(frame)
  self:CreateStable(frame)
  self:CreatePetProfile(frame)
  self:CreateHome(frame)

  -- The first time this version is seen (a fresh install too), Home leads with the changelog instead of wherever
  -- Sticky Selections would otherwise reopen -- once only: from the next login on, it is a tab like any other.
  if DB.global.last_seen_version ~= Addon.VERSION then
    DB.global.last_seen_version = Addon.VERSION
    self.tab = "HOME"
  else
    self.tab = self:Sticky() and self:KnownTab(DB.global.last_tab) or "UNIQUE"
  end
  self.expanded = {} -- ability -> true for headers the player opened
  self:UpdateTabs()
end

-- ----------------------------------------------------------------------------
-- Sticky selections: the ability (rank) or trainer selected on each tab, and the tab itself, are
-- remembered across tab switches and, in the saved settings, across closing and reopening.
-- ----------------------------------------------------------------------------

function Window:Sticky()
  return DB.global.sticky_selections ~= false
end

-- The tab to show for `key`: it, when it exists and shows (a title bar section always does), else the first that shows.
function Window:KnownTab(key)
  for _, info in ipairs(TABS) do
    if info.key == key and (info.noSideTab or self:TabShown(key)) then return key end
  end
  for _, key2 in ipairs(self.TabOrder and self:TabOrder() or {}) do
    if self:TabShown(key2) then return key2 end
  end
  return "UNIQUE"
end

-- Saves what is selected on the current tab.
function Window:Remember()
  if not self:Sticky() then return end
  local selections = DB.global.selections
  local info = TAB_BY_KEY[self.tab]
  if self.tab == "TRAINERS" then
    selections.TRAINERS = self.selectedTrainer and self.selectedTrainer.id or nil
  elseif info and info.selection then
    selections[self.tab] = self[info.selection]
  elseif self.selected then
    selections[self.tab] = {
      ability = self.selected.ability.key, -- the slug (set in data.lua)
      rank = self.selected.rankIndex,
    }
  end
end

function Window:SelectTab(key)
  if key == self.tab then return end
  -- A side tab forgets the way back from a pet profile; Options and Help keep it (their button returns to the profile).
  if key ~= "PET" and not (self.titleSections or {})[key] then self.petHistory = nil end
  self.tab = key
  if key ~= "PET" then DB.global.last_tab = key end -- (a profile is not where the window opens)
  self.selected = nil
  if not self:Sticky() then self.selectedTrainer = nil end
  self:UpdateTabs()
  self:Refresh()
end

-- The title bar's buttons left of the close button, as Baganator has them: square red buttons with a gold symbol.
-- The gear (next to the X) opens Options and the "?" opens Help, sections with no side tab. Clicked again (or while
-- the section shows), each goes back to the tab you were on; it stays lit while its section shows.
local TITLE_BUTTON_EXTRA = 1 -- how much taller than the close button's frame these are drawn (more and the red art stops staying square)
local TITLE_BUTTON_WIDER = 1 -- and how much wider than tall: the red art draws a little narrow, so this looks square
local TITLE_BUTTON_RAISE = 2 -- how far above the close button's middle they sit, to line up with its art
-- What is on them: the gear's margin inside the button and the "?"'s size over the large font, each with its offset
-- from the button's middle (x, y) to sit centered on the red art.
local GEAR_MARGIN, GEAR_OFFSET = 6, { 0, 0 }
local HELP_GROW, HELP_OFFSET = 2, { 0, -1 }
local TITLE_SECTIONS = {
  { key = "OPTIONS", title = L.OPTIONS, icon = "Interface\\WorldMap\\Gear_64Grey" },
  { key = "HELP", title = L.HELP, text = "?" },
}

function Window:CreateTitleButtons(frame)
  local close = frame.CloseButton
  -- As big as the close button looks: its art is drawn larger than its frame (TITLE_BUTTON_EXTRA over its height).
  local size = close and math.max(20, math.floor((close:GetHeight() or 24) + TITLE_BUTTON_EXTRA)) or 30
  local anchor = close
  self.titleButtons = {}
  for _, section in ipairs(TITLE_SECTIONS) do
    local button = CreateFrame("Button", nil, frame.TitleContainer or frame, "UIPanelButtonTemplate")
    button:SetSize(size + TITLE_BUTTON_WIDER, size)
    if anchor then
      button:SetPoint("RIGHT", anchor, "LEFT", anchor == close and -3 or -2, anchor == close and TITLE_BUTTON_RAISE or 0) -- (clear of the close button's larger art)
      button:SetFrameStrata(close:GetFrameStrata())
      button:SetFrameLevel(close:GetFrameLevel() + 1)
    else
      button:SetPoint("TOPRIGHT", -28, -2)
      button:SetFrameLevel(frame:GetFrameLevel() + 500)
    end
    anchor = button
    if section.icon then
      local icon = button:CreateTexture(nil, "OVERLAY")
      icon:SetPoint("CENTER", button, "CENTER", GEAR_OFFSET[1], GEAR_OFFSET[2])
      icon:SetSize(size - 2 * GEAR_MARGIN, size - 2 * GEAR_MARGIN)
      icon:SetTexture(section.icon)
      icon:SetVertexColor(Colors.Gold:GetRGB()) -- the gold of the game's button text
      button.icon = icon
    else
      -- Its own text, centered on the button (the button's own text is placed and padded by the template).
      local text = button:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
      local font, fontSize, flags = text:GetFont()
      if font and fontSize then text:SetFont(font, fontSize + HELP_GROW, flags) end
      text:SetPoint("CENTER", button, "CENTER", HELP_OFFSET[1], HELP_OFFSET[2])
      text:SetJustifyH("CENTER")
      text:SetText(section.text)
      button.label = text
    end
    button:SetScript("OnClick", function()
      if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
      if self.tab == section.key then
        self:SelectTab(self:KnownTab(self.tabBeforeTitle))
      else
        if not self.titleSections[self.tab] then self.tabBeforeTitle = self.tab end
        self:SelectTab(section.key)
      end
    end)
    button:SetScript("OnEnter", function(this)
      GameTooltip:SetOwner(this, "ANCHOR_BOTTOM")
      GameTooltip:SetText(section.title, 1, 1, 1)
      GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    button.section = section.key
    self.titleButtons[#self.titleButtons + 1] = button
  end
  self.titleSections = { OPTIONS = true, HELP = true }
end

-- The name and the line under it, right of the icon: up to the facts column, or with `wide` (no facts: a pet bounty,
-- Collected Data) across the whole pane. `white`: the line under it in white (a pet bounty's text) instead of gold.
function Window:SetTopWide(wide, white)
  for _, text in ipairs({ self.name, self.subtitle }) do
    text:ClearAllPoints()
    if text == self.name then
      text:SetPoint("TOPLEFT", self.iconButton, "TOPRIGHT", 12, -6)
    else
      text:SetPoint("TOPLEFT", self.name, "BOTTOMLEFT", 0, -6)
    end
    if wide then
      text:SetPoint("RIGHT", self.details, "RIGHT", -20, 0)
    else
      text:SetPoint("RIGHT", self.facts, "LEFT", -12, 0)
    end
  end
  self.subtitle:SetFontObject(white and "GameFontHighlight" or "GameFontNormal") -- white text, or the gold rank line
end

-- Without sticky selections the window starts over each time it is opened.
function Window:OnHide()
  if self:Sticky() then return end
  self.selected, self.selectedTrainer = nil, nil
  self.petHistory = nil
  self.tab = "UNIQUE"
  self:UpdateTabs()
end

-- The search row's plain place is pushed down by `drop` pixels while a tab has its own row above it (the Collected
-- Data tab's Clear Data button, the Search tab's Level boxes): 0 resets it. Whichever tab's own update
-- function applies calls this after the plain reset below, so only one of them ever wins.
function Window:SetSearchRowDrop(drop)
  local toggle, search, scrollBox = self.toggleButton, self.searchBox, self.scrollBox
  if not (toggle and search and scrollBox) then return end
  toggle:ClearAllPoints()
  toggle:SetPoint("TOPRIGHT", -8, -10 - drop)
  search:ClearAllPoints()
  search:SetPoint("TOPLEFT", 13, -11 - drop)
  search:SetPoint("RIGHT", toggle, "LEFT", -4, 0)
  scrollBox:ClearAllPoints()
  scrollBox:SetPoint("TOPLEFT", 8, -38 - drop)
  scrollBox:SetPoint("BOTTOMRIGHT", -20, 5)
end

function Window:UpdateTabs()
  for _, tab in ipairs(self.tabs) do
    tab:SetChecked(tab.key == self.tab)
    tab:SetShown(self:TabShown(tab.key)) -- (turned off, or Collected Data without Collect Mode: hidden)
  end
  -- The Families tab's own parts of the details (tab-families.lua): only there, with the creatures under its ability
  -- rows; on the other tabs the creatures go under the description.
  local families = self.tab == "FAMILIES"
  if self.iconButton then self:SetTopWide(false) end -- (a pet bounty widens it again)
  self:SetNameLink(nil) -- (Collected Data's creatures link their name again)
  self.descriptionBeside = nil -- (an ability's details set it again)
  if self.learnableRow then -- (an ability's details show it again)
    self.learnableRow:Hide()
    self:SetTopOffset(0)
  end
  if self.familyWidgets then self.familyWidgets:SetShown(families) end
  -- The Looks tab's model (tab-looks.lua): only there, at the top in place of the icon, name and facts, with the
  -- creatures under it (below its hint).
  local looks = self.tab == "LOOKS"
  if self.lookWidgets then self.lookWidgets:SetShown(looks) end
  if self.iconButton then
    for _, part in ipairs({ self.iconButton, self.name, self.subtitle, self.facts }) do part:SetShown(not looks) end
  end
  if self.npcLabel then
    self.npcLabel:ClearAllPoints()
    if families then
      self.npcLabel:SetPoint("TOPLEFT", self:FamilyWidgets().abilities, "BOTTOMLEFT", 0, -14)
    elseif looks then
      self.npcLabel:SetPoint("TOPLEFT", self:LookWidgets(), "BOTTOMLEFT", 0, -14)
    else
      self.npcLabel:SetPoint("TOPLEFT", self.description, "BOTTOMLEFT", 0, -14)
    end
    self.npcLabel:SetPoint("RIGHT", self.details, "RIGHT", -20, 0)
  end
  self:UpdateFilterButtons() -- the tab's own filters
  for _, button in ipairs(self.titleButtons or {}) do
    -- Lit while its section shows, as a side tab is checked.
    if button.section == self.tab then button:LockHighlight() else button:UnlockHighlight() end
  end
  if not self.dragTab then self:LayoutTabs() end -- (a tab being dragged is placed by the cursor)
  if TAB_BY_KEY[self.tab] then self.header:SetText(TAB_BY_KEY[self.tab].title) end
  self:SetSearchRowDrop(0) -- the plain place; a tab's own row above the search box pushes it down below
  self:UpdateClearButton()
  self:UpdateSearchTopBar()
  -- Stable and the pet profile fill the window beside the side tabs; the other tabs use the list and the details.
  -- Search has no list of its own (its filters are the dropdown bar instead, tab-search.lua): the list
  -- stays hidden and the details pane widens to the full window, as if the list were never there.
  local stable, profile, home, fullWidth = self.tab == "STABLE", self.tab == "PET", self.tab == "HOME", self.tab == "SEARCHTOP"
  self.stable:SetShown(stable)
  if self.profile then self.profile:SetShown(profile) end
  if self.home then self.home:SetShown(home) end
  self.list:SetShown(not (stable or profile or home or fullWidth))
  self.details:ClearAllPoints()
  if stable or profile or home then
    self.details:Hide()
    if home then
      local version, date = Addon.ChangelogVersion or Addon.VERSION, Addon.ChangelogDate
      self.headerCount:SetText(date and L.HOME_VERSION:format(version, date) or version)
    else
      self.headerCount:SetText("")
    end
  elseif fullWidth then
    self.details:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 5, -72)
    self.details:SetPoint("BOTTOMRIGHT", -5, 5)
    self.details:Show()
  else
    self.details:SetPoint("TOPLEFT", self.list, "TOPRIGHT", 2, 0)
    self.details:SetPoint("BOTTOMRIGHT", -5, 5)
    self.details:Show()
  end
  -- The Options tab's controls sit in the details: only on that tab.
  if self.optionControls and self.tab ~= "OPTIONS" then self.optionControls:Hide() end
end

-- ============================================================================
-- Ability list (left)
-- ============================================================================

-- The kinds of row the list shows: the field of a row's data that holds what it shows, and the Window function that
-- fills the row from it. Each tab's file has its own (InitRankButton is in tab-abilities.lua, and so on).
local ROW_KINDS = {
  { "rankInfo", "InitRankButton" }, { "setting", "InitOptionButton" }, { "trainer", "InitTrainerButton" },
  { "collected", "InitCollectedButton" }, { "bounty", "InitBountyButton" }, { "look", "InitLookButton" },
  { "family", "InitFamilyButton" }, { "help", "InitHelpButton" }, { "searchFilter", "InitSearchFilterButton" },
}
Window.ROW_KINDS = ROW_KINDS -- (.tools/smoke.py fills every row a tab lists through it)

-- The function that fills a row, and what it shows; nil for data no tab claims.
local function RowInit(data)
  for _, kind in ipairs(ROW_KINDS) do
    local value = data[kind[1]]
    -- (a header's `family` is a name, the unique abilities' tooltip: only a table is a Families row)
    if value and (kind[1] ~= "family" or type(value) == "table") then return kind[2], value end
  end
end

function Window:CreateList(frame)
  local list = CreateFrame("Frame", nil, frame)
  self.list = list
  list:SetPoint("TOPLEFT", 5, -72)
  list:SetPoint("BOTTOMLEFT", 5, 5)
  list:SetWidth(LIST_WIDTH)

  local background = list:CreateTexture(nil, "BACKGROUND")
  if background:SetAtlas("Professions-background-summarylist") == false then
    background:SetColorTexture(0, 0, 0, 0.4)
  end
  background:SetAllPoints()

  local border = CreateFrame("Frame", nil, list, "NineSlicePanelTemplate")
  border:SetAllPoints()
  if NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
    NineSliceUtil.ApplyLayoutByName(border, "InsetFrameTemplate")
  end

  local search = CreateFrame("EditBox", nil, list, "SearchBoxTemplate")
  search:SetAutoFocus(false)
  search:SetHeight(20)
  search:SetPoint("TOPLEFT", 13, -8)
  -- The list follows the search once typing pauses (SEARCH_DELAY), not on every key: each refresh rebuilds the whole
  -- list, and "tallstrider" would otherwise rebuild it eleven times. Clearing the box shows everything at once.
  local pending
  search:HookScript("OnTextChanged", function(box)
    local text = (box:GetText() or ""):lower()
    if pending then pending:Cancel() pending = nil end
    if text == "" or not (C_Timer and C_Timer.NewTimer) then
      self.search = text
      self:Refresh()
      return
    end
    pending = C_Timer.NewTimer(SEARCH_DELAY, function()
      pending = nil
      self.search = text
      self:Refresh()
    end)
  end)
  self.search = ""

  -- Collapses every header, or opens them all when none is open.
  local toggle = CreateFrame("Button", nil, list, "UIPanelButtonTemplate")
  toggle:SetSize(22, 22)
  toggle:SetPoint("TOPRIGHT", -8, -10)
  toggle:SetScript("OnClick", function() self:ToggleAll() end)
  toggle:SetScript("OnEnter", function(this)
    GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
    GameTooltip:SetText(self:AnyExpanded() and L.COLLAPSE_ALL or L.EXPAND_ALL)
    GameTooltip:Show()
  end)
  toggle:SetScript("OnLeave", GameTooltip_Hide)
  self.toggleButton = toggle

  -- (The filters are buttons in the header: Window:CreateFilterButtons.)
  search:ClearAllPoints()
  search:SetPoint("TOPLEFT", 13, -11)
  search:SetPoint("RIGHT", toggle, "LEFT", -4, 0)
  self.searchBox = search -- (the Collected Data tab moves the row under its Clear All Data button)

  local scrollBox = CreateFrame("Frame", nil, list, "WowScrollBoxList")
  scrollBox:SetPoint("TOPLEFT", 8, -38)
  scrollBox:SetPoint("BOTTOMRIGHT", -20, 5)
  local scrollBar = CreateFrame("EventFrame", nil, list, "MinimalScrollBar")
  scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 0, 0)
  scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 0, 0)
  self.scrollBox = scrollBox

  local noResults = NewText(list, "GameFontNormal", "CENTER")
  noResults:SetPoint("TOP", 0, -60)
  noResults:SetText(L.NONE)
  noResults:Hide()
  self.noResults = noResults

  -- Same spacing as the profession recipe list.
  local view = CreateScrollBoxListTreeListView(10, 5, 5, 0, 5, 1)

  view:SetElementFactory(function(factory, node)
    local data = node:GetData()
    if data.categoryInfo then
      factory("ProfessionsRecipeListCategoryTemplate", function(button)
        button:Init(node)
        button.tooltipText = data.family -- shown by ListHeaderMixin.OnEnter
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        button:SetScript("OnClick", function(_, mouseButton)
          -- Right-click: the Bounties tab's headings switch how their rows are sorted; other headings ignore it.
          if mouseButton == "RightButton" then
            if data.sortable then self:ToggleBountySort(data.key) end
            return
          end
          node:ToggleCollapsed()
          self.expanded[data.key] = not node:IsCollapsed() or nil
          button:UpdateCollapsedState(node:IsCollapsed())
          self:UpdateToggleButton()
        end)
        button:SetScript("OnEnter", function(this)
          ListHeaderMixin.OnEnter(this)
          if data.hint then -- how right-clicking sorts it
            GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
            GameTooltip:SetText(data.title or data.categoryInfo.name)
            Helpers.TipLine(data.hint, Colors.Muted)
            GameTooltip:Show()
          end
        end)
        button:SetScript("OnLeave", function(this)
          ListHeaderMixin.OnLeave(this)
          if data.hint then GameTooltip:Hide() end
        end)
      end)
    else
      local init, value = RowInit(data)
      if init then
        factory("ProfessionsRecipeListRecipeTemplate", function(button)
          self:ResetRowExtras(button)
          self[init](self, button, value)
        end)
      else
        factory("Frame")
      end
    end
  end)

  view:SetElementExtentCalculator(function(_, node)
    return node:GetData().categoryInfo and 25 or 20
  end)

  ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
end

-- The filter buttons at the right of the header, in the Filters box: Level, Zone, Pet (Faction on the Trainers tab)
-- and Tamed in a row, and Rares above Tamed (`top`), beside the box's label. Each shows on the tabs it applies to;
-- grey while off, red and glowing while on. The setting is DB.global[key]; the Zone Filter's own rules are in
-- zone-filter.lua.
local CREATURE_LISTS = { UNIQUE = true, COMMON = true, ATTACK = true, BOUNTIES = true, FAMILIES = true, LOOKS = true,
  SEARCHTOP = true }
local FILTER_BUTTONS = {
  { key = "filter_by_level", label = L.FILTER_LEVEL, title = L.FILTER_BY_LEVEL, slot = 1,
    tabs = { UNIQUE = true, COMMON = true, PASSIVE = true, ATTACK = true, BOUNTIES = true, FAMILIES = true, LOOKS = true,
      SEARCHTOP = true } },
  { key = "zone_filter", label = L.FILTER_ZONE, title = L.ZONE_FILTER_TITLE, slot = 2,
    tabs = { UNIQUE = true, COMMON = true, ATTACK = true, TRAINERS = true, BOUNTIES = true, FAMILIES = true, LOOKS = true,
      SEARCHTOP = true } },
  { key = "filter_by_pet", label = L.FILTER_PET, title = L.FILTER_BY_PET, slot = 3, tabs = { UNIQUE = true, COMMON = true } },
  -- (the Pet place: the two never show on the same tab)
  { key = "filter_by_faction", label = L.FILTER_FACTION, title = L.FILTER_BY_FACTION, slot = 3, tabs = { TRAINERS = true } },
  -- Tamed: only the creatures already tamed, wherever creatures are listed.
  { key = "filter_tamed", label = L.FILTER_TAMED, title = L.FILTER_BY_TAMED, tooltip = L.FILTER_TAMED_TOOLTIP, slot = 4,
    tabs = CREATURE_LISTS },
  -- Rares: only the rare creatures, wherever creatures are listed. In the row above, over Tamed.
  { key = "filter_rares", label = L.FILTER_RARES, title = L.FILTER_BY_RARES, tooltip = L.FILTER_RARES_TOOLTIP, slot = 4,
    top = true, tabs = CREATURE_LISTS },
  -- Favorites: only your favorites, wherever creatures are listed. Beside Rares, in the same top row: slot 3's
  -- bottom-row place (Pet/Faction) never shows on these tabs, so the two rows never collide here.
  { key = "filter_favorites", label = L.FILTER_FAVORITES, title = L.FILTER_BY_FAVORITES, tooltip = L.FILTER_FAVORITES_TOOLTIP,
    slot = 3, top = true, tabs = CREATURE_LISTS },
}
local FILTER_WIDTH, FILTER_HEIGHT, FILTER_GAP = 58, 22, 6
-- The Filters box: fixed at the top right, as wide as four buttons whichever show, from under the title bar down to
-- the top of the panes (the list's top, 72), with the window's own edge on its right.
local FILTER_SLOTS, FILTER_LEFT, FILTER_RIGHT = 4, 10, 8 -- the places; the room before the first and after the last
-- Two rows: the box's label with the Rares button at its right end (a little shorter than the others, to fit under the
-- title bar), then the row of buttons under them.
local FILTER_BOX_TOP, FILTER_BOX_BOTTOM = 26, 72
local FILTER_TOP_ROW, FILTER_TOP_HEIGHT = 0, 19 -- the top row's buttons: their top and their height
local FILTER_BUTTONS_TOP = 21 -- the row under it: its top
local FILTER_LABEL_SLOTS = 3 -- the label is centered over this many places from the left (clear of Rares)

-- Whether a creature is rare (its classification, as the data has it: "Rare", "Rare Elite").
function Window:NPCIsRare(npc)
  return (npc.class or ""):find("Rare", 1, true) ~= nil
end

-- Whether the Rares filter is on, on a tab that lists creatures: only the rare ones are then shown.
function Window:RaresOnly()
  return DB.global.filter_rares == true and CREATURE_LISTS[self.tab] == true
end

-- Whether a filter button can be used now: Pet needs a current pet (summoned or dismissed).
function Window:FilterUsable(filter)
  return filter.key ~= "filter_by_pet" or self:CurrentPetFamily() ~= nil
end

-- The glow of a filter that is on: a soft gold light around the button, pulsing (the addon's own: the game's proc glow
-- does not show on these buttons). Made the first time it is needed.
local function ShowGlow(button, on)
  local glow = button.ftGlow
  if not glow then
    if not on then return end
    glow = button:CreateTexture(nil, "OVERLAY")
    glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    glow:SetBlendMode("ADD")
    glow:SetVertexColor(1, 0.75, 0.3)
    -- The art's button square is 36 of its 64 pixels: it overhangs by 14/36 of the button on each side, so its bright
    -- edge falls on the button's own (a wide button needs a wider overhang than a tall one).
    local width, height = button:GetSize()
    local overX, overY = width * 14 / 36, height * 14 / 36
    glow:SetPoint("TOPLEFT", -overX, overY)
    glow:SetPoint("BOTTOMRIGHT", overX, -overY)
    local pulse = glow:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local fade = pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.35)
    fade:SetDuration(0.8)
    fade:SetSmoothing("IN_OUT")
    glow.pulse = pulse
    button.ftGlow = glow
  end
  glow:SetShown(on)
  if on then glow.pulse:Play() else glow.pulse:Stop() end
end

function Window:CreateFilterButtons(frame)
  self.filterButtons = {}
  for _, filter in ipairs(FILTER_BUTTONS) do
    local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    button:SetSize(FILTER_WIDTH, filter.top and FILTER_TOP_HEIGHT or FILTER_HEIGHT)
    button:SetText(filter.label)
    button:SetFrameLevel(frame:GetFrameLevel() + 20) -- over the window's background art
    button:SetMotionScriptsWhileDisabled(true) -- a Pet button without a pet still says why
    button.filter = filter
    button:SetScript("OnClick", function()
      DB.global[filter.key] = not DB.global[filter.key]
      if PlaySound and SOUNDKIT then
        PlaySound(DB.global[filter.key] and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
      end
      -- Search echoes the header's generic filters in its own Level, Zone and Favorites controls too, each
      -- way: turned on (tab-search.lua) sets the tab's own control to agree, so it stops silently disagreeing with
      -- the generic filter (still in force regardless); turned back off resets that control, rather than leaving it
      -- switched on with nothing left to explain why. Rares and Tamed have no equivalent control of their own on
      -- this tab (search-filters.lua's SearchNPCShown reads DB.global.filter_rares/filter_tamed directly), so there
      -- is nothing to echo for those two, either way.
      if self.tab == "SEARCHTOP" then
        if DB.global[filter.key] then
          if filter.key == "filter_by_level" then self:SearchTopUseCharacterLevel()
          elseif filter.key == "zone_filter" then self:SearchTopUseCurrentZone()
          elseif filter.key == "filter_favorites" then self:SearchTopUseFavorites() end
        else
          if filter.key == "filter_by_level" then self:SearchTopResetLevel()
          elseif filter.key == "zone_filter" then self:SearchTopResetZone()
          elseif filter.key == "filter_favorites" then self:SearchTopResetFavorites() end
        end
      end
      self:UpdateFilterButtons()
      self:Refresh()
    end)
    button:SetScript("OnEnter", function(this)
      GameTooltip:SetOwner(this, "ANCHOR_BOTTOM")
      GameTooltip:SetText(filter.title, 1, 1, 1)
      if filter.key == "zone_filter" then
        local zone = self:PlayerZone()
        if zone then Helpers.TipLine(zone.name, Colors.Gold) end
        GameTooltip:AddLine(L.ZONE_FILTER_TOOLTIP, nil, nil, nil, true)
      elseif filter.key == "filter_by_pet" then
        local family = self:CurrentPetFamily()
        Helpers.TipLine(family or L.NO_ACTIVE_PET, Colors.Gold)
      elseif filter.tooltip then
        GameTooltip:AddLine(filter.tooltip, nil, nil, nil, true)
      end
      Helpers.TipLine(DB.global[filter.key] and L.ON or L.OFF, Colors.Muted)
      GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    self.filterButtons[#self.filterButtons + 1] = button
  end

  -- The box: "Filters" over the first buttons (Rares sits at the right end of its row), and a line on the box's left
  -- down to the panes.
  local group = CreateFrame("Frame", nil, frame)
  group:SetFrameLevel(frame:GetFrameLevel() + 19)
  group:SetSize(FILTER_LEFT + FILTER_SLOTS * FILTER_WIDTH + (FILTER_SLOTS - 1) * FILTER_GAP + FILTER_RIGHT,
    FILTER_BOX_BOTTOM - FILTER_BOX_TOP)
  group:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -FILTER_BOX_TOP)
  local label = group:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  label:SetPoint("CENTER", group, "TOPLEFT",
    FILTER_LEFT + (FILTER_LABEL_SLOTS * FILTER_WIDTH + (FILTER_LABEL_SLOTS - 1) * FILTER_GAP) / 2,
    -(FILTER_TOP_ROW + FILTER_TOP_HEIGHT / 2))
  label:SetText(L.FILTERS)
  local line = group:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(Colors.Tan:GetRGBA(0.45)) -- the window's tan, faint
  line:SetWidth(1)
  line:SetPoint("TOPLEFT", 0, 0)
  line:SetPoint("BOTTOMLEFT", 0, 0)
  self.filterGroup = group
  -- Each button in its own place in the box: one that does not apply to the tab is hidden, the others stay put.
  for _, button in ipairs(self.filterButtons) do
    button:SetPoint("TOPLEFT", group, "TOPLEFT", FILTER_LEFT + (button.filter.slot - 1) * (FILTER_WIDTH + FILTER_GAP),
      -(button.filter.top and FILTER_TOP_ROW or FILTER_BUTTONS_TOP))
  end
end

-- Shows the filter buttons that apply to the current tab (each in its place), grey while off, red and glowing while on.
function Window:UpdateFilterButtons()
  if not self.filterButtons then return end
  local anyShown = false
  for _, button in ipairs(self.filterButtons) do
    local filter = button.filter
    local shown = filter.tabs[self.tab] == true
    button:SetShown(shown)
    if shown then anyShown = true end
    if shown then
      local usable = self:FilterUsable(filter)
      local on = DB.global[filter.key] == true and usable
      button:SetEnabled(usable)
      -- Grey while off: the red art without its color, and the label greyed.
      for _, part in ipairs({ button.Left, button.Middle, button.Right }) do
        if part and part.SetDesaturated then part:SetDesaturated(not on) end
      end
      local text = button:GetFontString()
      if text then
        if on then text:SetTextColor(Colors.Gold:GetRGB()) else text:SetTextColor(Colors.Muted:GetRGB()) end
      end
      ShowGlow(button, on)
    else
      ShowGlow(button, false)
    end
  end
  if self.filterGroup then self.filterGroup:SetShown(anyShown) end
end

-- The list rows are shared by every tab: what one tab adds to a row (the Collected Data tab's small NEW badge and
-- sparkles) is hidden before any tab fills it in again.
function Window:ResetRowExtras(button)
  if button.ftSmallBadge then button.ftSmallBadge:Hide() end
  if button.ftSparkles then button.ftSparkles:Hide() end
end

-- A row's badge at its right end: a count ("(12)", in the website's tan) or a word (Options: "On", in its state's
-- color). Without text the badge is hidden and the label gets the whole row.
function Window:SetRowCount(button, text, color)
  if text == nil or text == "" then
    button.Count:Hide()
    button.Label:SetWidth(button:GetWidth() - 20)
    return
  end
  button.Count:ClearAllPoints()
  button.Count:SetPoint("RIGHT", button, "RIGHT", -8, 0)
  button.Count:SetText(type(text) == "number" and ("(%d)"):format(text) or text)
  button.Count:SetTextColor((color or Colors.Tan):GetRGB())
  button.Count:Show()
  button.Label:SetWidth(button:GetWidth() - 60)
end

-- A row's plain parts, the same on every tab: none of the recipe row's own marks, and lit when it is the selection.
function Window:SetRowSelected(button, selected)
  button.SkillUps:Hide()
  button.LockedIcon:Hide()
  button.SelectedOverlay:SetShown(selected)
  button.HighlightOverlay:SetShown(not selected)
end

-- Lights the selected row among the rows on screen, after a click: `field` is the field of a row's data that holds
-- what it shows (as ROW_KINDS), and `isSelected(value)` says whether that is the selection.
function Window:MarkSelected(field, isSelected)
  self.scrollBox:ForEachFrame(function(button, node)
    local value = node:GetData()[field]
    if value then
      local selected = isSelected(value)
      button.SelectedOverlay:SetShown(selected)
      button.HighlightOverlay:SetShown(not selected)
    end
  end)
end

-- The search box searches creatures: on the tabs that list them, typing a name keeps the entries on the left that
-- have a creature whose name holds it (a rank, a family, a look, a bounty), and on the right only those creatures. The
-- other tabs have no creatures, so there it searches the list itself (the Passive tab's abilities, trainers, options,
-- help and collected data).
local CREATURE_TABS = { UNIQUE = true, COMMON = true, ATTACK = true, FAMILIES = true, LOOKS = true, BOUNTIES = true,
  SEARCHTOP = true }

-- Whether the search also matches the names on the left (an ability, a family, a look, a bounty), as it did before it
-- searched creatures. Off: it searches creature names only. Set it to true to have both: an entry whose own name
-- matches is then listed whole, with all its creatures, beside the entries that have a matching creature. Everything
-- it needs is in place (Window:HeadingMatches, and the tabs' lists ask it), and .tools/smoke.py tests it both ways.
Window.SEARCH_HEADINGS = false

-- The text to search creature names for on the current tab (lowercase), or nil: nothing typed, or a tab without
-- creatures.
function Window:CreatureSearch()
  local search = self.search
  if search == nil or search == "" or not CREATURE_TABS[self.tab] then return nil end
  return search
end

-- Whether an entry's own name holds the search text, with SEARCH_HEADINGS on (never, with it off): such an entry is
-- listed whole, its creatures not narrowed by the search.
function Window:HeadingMatches(...)
  local search = self.SEARCH_HEADINGS and self:CreatureSearch()
  if not search then return false end
  for index = 1, select("#", ...) do
    local name = select(index, ...)
    if type(name) == "string" and name:lower():find(search, 1, true) then return true end
  end
  return false
end

-- Whether a creature's name holds the search text (`search`, from CreatureSearch; always, without one).
function Window:NPCMatchesSearch(npc, search)
  if not search then return true end
  local name = npc.search_name
  if not name then
    name = (npc.name or ""):lower()
    npc.search_name = name -- (kept: a search looks at every creature)
  end
  return name:find(search, 1, true) ~= nil
end

-- Whether a header of the current list is open, and opening or closing them all.
function Window:AnyExpanded()
  for _, key in ipairs(self.listKeys or {}) do
    if self.expanded[key] then return true end
  end
  return false
end

function Window:ToggleAll()
  local open = not self:AnyExpanded()
  for _, key in ipairs(self.listKeys or {}) do
    self.expanded[key] = open or nil
  end
  self:Refresh()
end

function Window:UpdateToggleButton()
  if not self.toggleButton then return end
  local open = self:AnyExpanded()
  self.toggleButton:SetText(open and "-" or "+")
  self.toggleButton:SetShown(true)
end

-- Headers start collapsed; the ones opened stay open across refreshes (reopening the window). While searching for a
-- creature every header is open, so what was found shows; they go back to how they were when the search is cleared.
function Window:SetCollapsed(category, key)
  local collapse = not self.expanded[key] and not self:CreatureSearch()
  if category.SetCollapsed then
    category:SetCollapsed(collapse)
  elseif collapse and not category:IsCollapsed() then
    category:ToggleCollapsed() -- a new node starts expanded
  end
end

-- The shared details-pane widgets every tab but Search draws into (an icon, a name, a description, the
-- creature list, ...): shown by default, since every one of those tabs just fills in whichever ones it uses and
-- leaves the rest alone, the same way they always did -- Search (Top) is the only tab with no use for any
-- of them (its own dropdown bar and table fill the whole pane instead), so it is the only one that ever hides them.
-- Reset here, before the tab's own refresh runs (each tab's own refresh calls its own "details" function directly,
-- e.g. RefreshOptions calls UpdateOptionDetails itself -- Window:UpdateDetails below is a second, narrower entry
-- point tab-abilities.lua uses on its own, not the one every tab switch goes through), so leaving Search
-- does not leave every other tab missing pieces.
local SHARED_DETAILS_WIDGETS = { "iconButton", "name", "subtitle", "facts", "nameLink", "description", "mapButton",
  "miniMap", "npcLabel", "npcBox", "npcBar" }

-- Fills the current tab, with the function the tab names (TABS); the ability tabs share one (tab-abilities.lua).
function Window:Refresh()
  if not self.frame then return end
  if self.tab == "STABLE" then self:UpdateTabs() end -- (the Stable page shows in place of the list and details)
  for _, key in ipairs(SHARED_DETAILS_WIDGETS) do
    if self[key] then self[key]:Show() end
  end
  local info = TAB_BY_KEY[self.tab]
  self[info and info.refresh or "RefreshAbilities"](self)
end

-- ============================================================================
-- Details (right)
-- ============================================================================

function Window:CreateDetails(frame)
  local details = CreateFrame("Frame", nil, frame)
  self.details = details
  details:SetPoint("TOPLEFT", self.list, "TOPRIGHT", 2, 0)
  details:SetPoint("BOTTOMRIGHT", -5, 5)

  local background = details:CreateTexture(nil, "BACKGROUND")
  background:SetColorTexture(0, 0, 0, 0.35)
  background:SetAllPoints()
  local border = CreateFrame("Frame", nil, details, "NineSlicePanelTemplate")
  border:SetAllPoints()
  if NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
    NineSliceUtil.ApplyLayoutByName(border, "InsetFrameTemplate")
  end
  self.detailsBorder = border -- (the Learnable By row's line copies its top edge)

  -- Round icon in a bronze ring, like the profession recipe's output icon. See BLIZZARD_ICON_RING: while the client draws
  -- that template's ring wrong, the ring is drawn here: three circles, each masked round (the bronze ring, a dark gap,
  -- the icon).
  local iconButton, icon
  if BLIZZARD_ICON_RING and TemplateExists("CircularGiantItemButtonTemplate") then
    iconButton = CreateFrame("Button", nil, details, "CircularGiantItemButtonTemplate")
    icon = iconButton.Icon
    iconButton.IconBorder:SetVertexColor(Colors.Bronze:GetRGB()) -- bronze, like the profession window
    iconButton.IconBorder:Show()
  else
    iconButton = CreateFrame("Button", nil, details)
    iconButton:SetSize(58, 58)
    local function circle(layer, size)
      local texture = iconButton:CreateTexture(nil, layer)
      texture:SetSize(size, size)
      texture:SetPoint("CENTER")
      local mask = iconButton:CreateMaskTexture()
      mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
      mask:SetAllPoints(texture)
      texture:AddMaskTexture(mask)
      return texture
    end
    circle("BACKGROUND", 58):SetColorTexture(Colors.Bronze:GetRGB()) -- the ring: bronze, like the profession window
    circle("BORDER", 54):SetColorTexture(0.06, 0.05, 0.03)
    icon = circle("ARTWORK", 53) -- up to the ring, with a hairline of the dark circle between
    icon:SetTexCoord(0.06, 0.94, 0.06, 0.94) -- past the icon art's own dark edge, so the picture fills the circle
  end
  iconButton:SetPoint("TOPLEFT", DETAILS_LEFT, -DETAILS_TOP)
  -- On the ability tabs, with Known Ability Edit on (Options, Advanced: this session only), a click marks the rank
  -- known by hand or takes the mark back (Window:ToggleSelectedKnown), and its tooltip says so under the spell's own
  -- lines.
  iconButton:RegisterForClicks("LeftButtonUp")
  iconButton:SetScript("OnClick", function(this, button)
    if button == "LeftButton" and self:ToggleSelectedKnown() then this:GetScript("OnEnter")(this) end
  end)
  iconButton:SetScript("OnEnter", function(this)
    local sel = self.selected
    if not sel then return end
    SetSpellTooltip(this, sel.ability.ranks[sel.rankIndex].spell_id)
    if self:CanMarkKnown() then
      -- Verified by the game: known for good. Else, with Known Ability Edit on, the click marks it known or takes
      -- the mark back.
      local hint = Addon:IsRankVerified(sel.ability, sel.rankIndex) and L.KNOWN_VERIFIED_HINT
        or self.knownEdit and (Addon:IsRankKnown(sel.ability, sel.rankIndex) and L.MARK_UNKNOWN_HINT or L.MARK_KNOWN_HINT)
      if hint then
        Helpers.TipLine(hint, Colors.Muted, true)
        GameTooltip:Show()
      end
    end
  end)
  iconButton:SetScript("OnLeave", GameTooltip_Hide)
  self.icon = icon

  -- Top row: icon, then name and rank, then the details (pet level, training cost, families). The
  -- description goes under the row, and the tameable creatures get the rest of the pane.
  self.facts = NewText(details, "GameFontHighlightSmall")
  self.facts:SetPoint("TOPLEFT", details, "TOPLEFT", FACTS_X, -(DETAILS_TOP + 4))
  self.facts:SetPoint("RIGHT", -20, 0)
  -- A line's own default spacing reads as cramped for a multi-line facts block (the Abilities, Bounties, Help and
  -- Trainers tabs); the Families tab's Diet row has its own icons (tab-families.lua's FillDietRow), not embedded
  -- here, since an icon that tall inside this text would unbalance the gap to the lines around it.
  self.facts:SetSpacing(8)

  self.name = NewText(details, "GameFontHighlightLarge")

  self.subtitle = NewText(details, "GameFontNormal")
  self.iconButton = iconButton
  self:SetTopWide(false)

  -- Over the name when it is a creature the data has (Collected Data): clicking it opens its profile. Window:SetNameLink.
  local nameLink = CreateFrame("Button", nil, details)
  nameLink:SetPoint("TOPLEFT", self.name, "TOPLEFT")
  nameLink:SetScript("OnClick", function(this)
    Helpers.PlayClick()
    self:ShowPetProfile(this.npcId)
  end)
  nameLink:SetScript("OnEnter", function(this)
    GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
    GameTooltip:SetText(L.PROFILE_CLICK, 1, 1, 1)
    GameTooltip:Show()
  end)
  nameLink:SetScript("OnLeave", GameTooltip_Hide)
  local underline = nameLink:CreateTexture(nil, "HIGHLIGHT")
  underline:SetPoint("BOTTOMLEFT", 0, -1)
  underline:SetPoint("BOTTOMRIGHT", 0, -1)
  underline:SetHeight(1)
  underline:SetColorTexture(Colors.Gold:GetRGBA(0.8))
  nameLink:Hide()
  self.nameLink = nameLink

  self.description = NewText(details, "GameFontHighlight")
  -- Placed in UpdateDetails, under whichever part of the top row is taller.
  self.description:SetPoint("RIGHT", -20, 0)

  self.npcLabel = NewText(details, "GameFontNormal")
  self.npcLabel:SetPoint("TOPLEFT", self.description, "BOTTOMLEFT", 0, -14)
  self.npcLabel:SetPoint("RIGHT", -20, 0) -- long text (the passive abilities' note) wraps

  local npcBox = CreateFrame("Frame", nil, details, "WowScrollBoxList")
  npcBox:SetPoint("TOPLEFT", self.npcLabel, "BOTTOMLEFT", 0, -6)
  npcBox:SetPoint("BOTTOMRIGHT", -24, 10)
  local npcBar = CreateFrame("EventFrame", nil, details, "MinimalScrollBar")
  npcBar:SetPoint("TOPLEFT", npcBox, "TOPRIGHT", 4, 0)
  npcBar:SetPoint("BOTTOMLEFT", npcBox, "BOTTOMRIGHT", 4, 0)
  local npcView = CreateScrollBoxListLinearView(2, 2, 0, 0, 2)
  npcView:SetElementExtent(34)
  npcView:SetElementInitializer("Frame", function(row, npc) self:InitNPCRow(row, npc) end)
  ScrollUtil.InitScrollBoxListWithScrollBar(npcBox, npcBar, npcView)
  self.npcBox, self.npcBar = npcBox, npcBar

  -- Trainers tab: one "Map Location" button where the creature list would be. (The Abilities tab's empty unique
  -- ranks use it too, to lead to their bounty.)
  local mapButton = Helpers.NewOutlineButton(details)
  mapButton:SetSize(140, 22)
  mapButton:SetPoint("TOPLEFT", self.npcLabel, "TOPLEFT", 0, 0)
  mapButton:Hide()
  self.mapButton = mapButton

  -- Trainers tab: a small copy of the zone map with a pin on the trainer. Built from the game's own map
  -- art (the tiles the world map uses); clicking it opens the world map.
  local miniMap = CreateFrame("Frame", nil, details)
  miniMap:SetSize(MINI_MAP_WIDTH, MINI_MAP_WIDTH * 2 / 3)
  miniMap:SetClipsChildren(true)
  miniMap:EnableMouse(true)
  miniMap.tiles = {}
  local edge = miniMap:CreateTexture(nil, "BACKGROUND")
  edge:SetPoint("TOPLEFT", -1, 1)
  edge:SetPoint("BOTTOMRIGHT", 1, -1)
  edge:SetColorTexture(0, 0, 0, 0.8)
  miniMap.pin = miniMap:CreateTexture(nil, "OVERLAY")
  miniMap.pin:SetTexture(Addon.PIN_ICON)
  miniMap.pin:SetSize(18, 18)
  miniMap:SetScript("OnEnter", function(this)
    GameTooltip:SetOwner(this, "ANCHOR_CURSOR")
    GameTooltip:SetText(L.MAP_LOCATION)
    GameTooltip:Show()
  end)
  miniMap:SetScript("OnLeave", GameTooltip_Hide)
  miniMap:Hide()
  self.miniMap = miniMap
end

-- A creature's Map button, wherever one is shown (the creature rows, the pet profile): "Map" with its pins; the zone's
-- map without pins when no map points are known; greyed out without a zone (or a map). Sized to its word.
function Window:SetMapButton(button, npc)
  button.npc = npc
  if npc.ui_map_id and npc.coords and #npc.coords > 0 then
    button:SetText(L.MAP)
    button:SetEnabled(true)
    button.hint = nil
  elseif npc.ui_map_id then
    button:SetText(L.NO_COORDINATES)
    button:SetEnabled(true)
    button.hint = L.NO_COORDINATES_TOOLTIP
  elseif not npc.location then
    button:SetText(L.UNKNOWN_ZONE)
    button:SetEnabled(false)
    button.hint = L.UNKNOWN_ZONE_TOOLTIP
  else
    button:SetText(L.MAP_UNAVAILABLE)
    local hasJournal = Addon:HasDungeonJournal()
    button:SetEnabled(hasJournal)
    button.hint = hasJournal and L.MAP_UNAVAILABLE_JOURNAL_TOOLTIP or nil
  end
  button:SetWidth(math.max(44, math.ceil((button:GetTextWidth() or 60) + 24)))
end

function Window:InitNPCRow(row, npc)
  -- Rows are recycled by the scroll box: build their parts once.
  if not row.ftBuilt then
    row.ftBuilt = true
    row.NameText = NewText(row, "GameFontHighlight")
    row.NameText:SetPoint("TOPLEFT", 4, -3)
    row.NameText:SetPoint("RIGHT", -112, 0)
    row.NameText:SetWordWrap(false)
    row.InfoText = NewText(row, "GameFontDisableSmall")
    row.InfoText:SetPoint("TOPLEFT", 4, -18)
    row.InfoText:SetPoint("RIGHT", -112, 0)
    row.InfoText:SetWordWrap(false)
    row.MapButton = Helpers.NewOutlineButton(row)
    row.MapButton:SetSize(104, 22)
    row.MapButton:SetPoint("RIGHT", -2, 0)
    row.MapButton:RegisterForClicks("LeftButtonUp", "RightButtonUp") -- (right-click clears the pins)
    row.MapButton:SetScript("OnClick", function(button, mouseButton) PinHelper:MapClick(button.npc, mouseButton) end)
    row.MapButton:SetMotionScriptsWhileDisabled(true) -- the greyed-out button still says why
    row.MapButton:SetScript("OnEnter", function(button) PinHelper:ShowMapTooltip(button) end)
    row.MapButton:SetScript("OnLeave", GameTooltip_Hide)
    -- Hovering the row shows the creature's details, its attack speed among them; clicking it opens its profile
    -- (tab-pet.lua).
    row:EnableMouse(true)
    -- One of The Untamables (Bounties) has no profile: its tooltip says why it is listed instead.
    row:SetScript("OnEnter", function(this)
      if not this.npc then return end
      GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
      PinHelper:AddTooltipLines(this.npc)
      if this.npc.untamable then
        Helpers.TipLine(L.UNTAMABLE_TOOLTIP, Colors.Muted, true)
      else
        Helpers.TipLine(L.PROFILE_CLICK, Colors.Muted)
      end
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnMouseUp", function(this, button)
      if button == "LeftButton" and this.npc and not this.npc.untamable and this:IsMouseOver() then
        Helpers.PlayClick()
        self:ShowPetProfile(this.npc.id)
      end
    end)
    local stripe = row:CreateTexture(nil, "BACKGROUND")
    stripe:SetAllPoints()
    stripe:SetColorTexture(1, 1, 1, 0.04)
    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(Colors.Gold:GetRGBA(0.1))
    -- A rare creature: the row glows gold from the left, with a gold edge (as on the website).
    row.RareGlow = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.RareGlow:SetAllPoints()
    row.RareGlow:SetColorTexture(1, 1, 1, 1)
    local r, g, b = Colors.Gold:GetRGB()
    if CreateColor and not pcall(row.RareGlow.SetGradient, row.RareGlow, "HORIZONTAL",
        CreateColor(Colors.Gold:GetRGBA(0.18)), CreateColor(Colors.Gold:GetRGBA(0.02))) then
      pcall(row.RareGlow.SetGradientAlpha, row.RareGlow, "HORIZONTAL", r, g, b, 0.18, r, g, b, 0.02)
    end
    row.RareEdge = row:CreateTexture(nil, "BORDER")
    row.RareEdge:SetPoint("TOPLEFT")
    row.RareEdge:SetPoint("BOTTOMLEFT")
    row.RareEdge:SetWidth(2)
    row.RareEdge:SetColorTexture(Colors.Gold:GetRGBA(0.6))
    -- An elite creature: the skull raid marker before its name.
    row.EliteIcon = row:CreateTexture(nil, "ARTWORK")
    row.EliteIcon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_8")
    row.EliteIcon:SetSize(14, 14)
    -- A creature added in WoW Forever (patch 1.60 or later): the infinity mark first (as on the website), "New in
    -- Forever" on hover. A frame around the texture, so it can be hovered.
    row.ForeverIcon = CreateFrame("Frame", nil, row)
    row.ForeverIcon:SetSize(14, 14)
    row.ForeverIcon:SetPoint("TOPLEFT", 4, -2)
    row.ForeverIcon:EnableMouse(true)
    local infinity = row.ForeverIcon:CreateTexture(nil, "ARTWORK")
    infinity:SetAllPoints()
    infinity:SetTexture(Addon.FOREVER_ICON)
    row.ForeverIcon:SetScript("OnEnter", function(frame)
      GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
      GameTooltip:SetText(L.NEW_IN_FOREVER, 1, 1, 1)
      GameTooltip:Show()
    end)
    row.ForeverIcon:SetScript("OnLeave", GameTooltip_Hide)
    -- The mark after its name (Addon:NPCMark): a creature an addon user has tamed (`tamed` in the data, the day of
    -- the last tame; `tamed_by`, who) has a green dot, "Verified Tame: <date> by <hunter>" on hover; one only seen in
    -- the wild (`sighted`) a grey eye, "Seen in the wild" on hover. The frame is a little larger than the mark, to be
    -- easier to hover.
    local badge = CreateFrame("Frame", nil, row)
    badge:SetSize(14, 14)
    badge:EnableMouse(true)
    badge.icon = badge:CreateTexture(nil, "ARTWORK")
    badge.icon:SetAllPoints()
    badge:SetScript("OnEnter", function(frame)
      GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
      if frame.kind == "sighted" then
        GameTooltip:SetText(L.SIGHTED, 1, 1, 1)
        Helpers.TipLine(L.SIGHTED_TOOLTIP, Colors.Muted, true)
      else
        local text = frame.by and L.VERIFIED_TAME_BY:format(frame.date or "", frame.by) or L.VERIFIED_TAME:format(frame.date or "")
        GameTooltip:SetText(text, 1, 1, 1)
      end
      GameTooltip:Show()
    end)
    badge:SetScript("OnLeave", GameTooltip_Hide)
    row.TamedBadge = badge
  end

  local class = npc.class or ""
  local rare, elite = class:find("Rare", 1, true) ~= nil, class:find("Elite", 1, true) ~= nil
  local forever = npc.forever == true
  row.RareGlow:SetShown(rare)
  row.RareEdge:SetShown(rare)
  -- The marks before the name, left to right: infinity, then the skull; the name starts after them.
  local x = 4
  row.ForeverIcon:SetShown(forever)
  if forever then x = x + 17 end
  row.EliteIcon:ClearAllPoints()
  row.EliteIcon:SetPoint("TOPLEFT", x, -2)
  row.EliteIcon:SetShown(elite)
  if elite then x = x + 17 end
  -- The map button: the pins; the zone's map without pins (no map points); greyed out without a zone (or a map).
  local button = row.MapButton
  -- As wide as its word ("Map" is small); the name and the line under it get the rest of the row. One of The
  -- Untamables has no map button at all: the guide does not send hunters after it.
  self:SetMapButton(button, npc)
  button:SetShown(not npc.untamable)
  local reserve = npc.untamable and 8 or button:GetWidth() + 8
  row.InfoText:ClearAllPoints()
  row.InfoText:SetPoint("TOPLEFT", 4, -18)
  row.InfoText:SetPoint("RIGHT", -reserve, 0)
  local badge = row.TamedBadge
  local mark = Addon:NPCMark(npc) -- "tamed" (the green dot), "sighted" (the grey eye) or nil
  row.NameText:ClearAllPoints()
  row.NameText:SetPoint("TOPLEFT", x, -3)
  -- Room for the mark after the name, which is cut short before it when the row is narrow.
  row.NameText:SetPoint("RIGHT", mark and -(reserve + badge:GetWidth() + 6) or -reserve, 0)
  -- The name in the creatures' light blue (as on the website); "Not tameable" in red after it when the game refused
  -- to tame it (the website's red badge).
  row.NameText:SetText(Colors.NPC(npc.name)
    .. (npc.not_tameable and ("  " .. Colors.Bad(L.TAME_CHECK_NOT_TAMEABLE)) or ""))
  badge:SetShown(mark ~= nil)
  if mark then
    badge.kind = mark
    Addon:SetNPCMarkTexture(badge.icon, mark)
    badge.date = npc.tamed
    badge.by = type(npc.tamed_by) == "string" and npc.tamed_by ~= "" and npc.tamed_by or nil
    local width = row.NameText.GetUnboundedStringWidth and row.NameText:GetUnboundedStringWidth()
      or row.NameText:GetStringWidth()
    local room = row.NameText:GetWidth()
    if room and room > 0 then width = math.min(width, room) end
    badge:ClearAllPoints()
    badge:SetPoint("LEFT", row.NameText, "LEFT", width + 3, 0)
  end
  row.npc = npc
  -- "Level 5-6  Westfall"; in a list of mixed families (a bounty: self.npcShowFamily) the family comes between them,
  -- as on the website.
  local family = self.npcShowFamily and npc.family and (Addon:FamilyLabel(npc.family) .. "  ") or ""
  row.InfoText:SetText(("%s %s  %s%s"):format(L.LEVEL, npc.level_range or L.UNKNOWN, family,
    npc.location or L.UNKNOWN_ZONE))
end

-- Fills the details pane for the current tab's selection, with the function the tab names (TABS).
function Window:UpdateDetails()
  for _, key in ipairs(SHARED_DETAILS_WIDGETS) do
    if self[key] then self[key]:Show() end
  end
  local info = TAB_BY_KEY[self.tab]
  self[info and info.details or "UpdateAbilityDetails"](self)
end

-- `/tsl debug icon`: every part of the details icon and what is drawn over it, to find art that covers the round icon.
function Window:DescribeIcon()
  local say = function(...) Addon:PrintAs("icon", ...) end
  if not (self.frame and self.iconButton) then return say("open the window first") end
  local function describe(prefix, object)
    local kind = object:GetObjectType()
    local w, h = object:GetSize()
    local extra = ""
    if kind == "Texture" then
      local layer, sub = object:GetDrawLayer()
      extra = (" layer %s/%s texture %s atlas %s masks %d"):format(tostring(layer), tostring(sub),
        tostring(object:GetTexture()), tostring(object.GetAtlas and object:GetAtlas()),
        object.GetNumMaskTextures and object:GetNumMaskTextures() or -1)
    elseif object.GetFrameLevel then
      extra = (" level %d strata %s"):format(object:GetFrameLevel(), tostring(object:GetFrameStrata()))
    end
    say(("%s%s %s shown=%s alpha=%.2f size %dx%d%s"):format(prefix, tostring(object:GetDebugName()), kind,
      tostring(object:IsShown()), object:GetAlpha(), w or 0, h or 0, extra))
  end
  local button = self.iconButton
  describe("button: ", button)
  for _, region in ipairs({ button:GetRegions() }) do describe("  region: ", region) end
  for _, child in ipairs({ button:GetChildren() }) do
    describe("  child: ", child)
    for _, region in ipairs({ child:GetRegions() }) do describe("    region: ", region) end
  end
  -- Frames of the details pane that overlap the icon (anything else could be drawn over it).
  local left, top, right, bottom = button:GetLeft(), button:GetTop(), button:GetRight(), button:GetBottom()
  for _, child in ipairs({ self.details:GetChildren() }) do
    if child ~= button and child:IsShown() and child:GetLeft() and child:GetLeft() < right and child:GetRight() > left
        and child:GetBottom() < top and child:GetTop() > bottom then
      describe("  over it: ", child)
    end
  end
end

-- Makes the details' name a link to a creature's profile (its npc id), when the data has that creature; nil (or a
-- creature the data lacks) takes the link away. Set after the name's text, which it is sized to.
function Window:SetNameLink(npcId)
  local link = self.nameLink
  if not link then return end
  link.npcId = npcId and Addon:GetNPC(npcId) and tonumber(npcId) or nil
  link:SetShown(link.npcId ~= nil)
  if link.npcId then
    local width = self.name.GetUnboundedStringWidth and self.name:GetUnboundedStringWidth() or self.name:GetStringWidth()
    link:SetSize(math.max(10, math.min(width or 0, self.name:GetWidth() or width or 0)), self.name:GetStringHeight() or 16)
  end
end

-- Moves the top row (the icon, name and facts) down by `offset`, to make room above it: the ability tabs' Learnable
-- By row (tab-abilities.lua) sits at the top of the pane. 0 puts it back.
function Window:SetTopOffset(offset)
  offset = offset or 0
  if self.topOffset == offset then return end
  self.topOffset = offset
  self.iconButton:ClearAllPoints()
  self.iconButton:SetPoint("TOPLEFT", DETAILS_LEFT, -(DETAILS_TOP + offset))
  self.facts:ClearAllPoints()
  self.facts:SetPoint("TOPLEFT", self.details, "TOPLEFT", FACTS_X, -(DETAILS_TOP + 4 + offset))
  self.facts:SetPoint("RIGHT", -20, 0)
end

-- The description starts under the taller part of the top row: the icon (with the name and subtitle
-- beside it) or the details, which can run to several lines. On the ability tabs (`descriptionBeside`) it goes under
-- the name and rank instead, right of the icon, across to the pane's right edge (under the facts), and the creatures'
-- heading comes back to the pane's left edge under it.
function Window:PlaceDescription()
  local top = DETAILS_TOP + (self.topOffset or 0)
  local iconBottom = top + self.iconButton:GetHeight()
  local factsBottom = top + 4 + (self.facts:GetStringHeight() or 0)
  self.description:ClearAllPoints()
  if self.descriptionBeside then
    local indent = DETAILS_LEFT + self.iconButton:GetWidth() + 12 -- where the name starts (SetTopWide)
    local rankBottom = top + 6 + (self.name:GetStringHeight() or 0) + 6 + (self.subtitle:GetStringHeight() or 0)
    self.description:SetPoint("TOPLEFT", self.details, "TOPLEFT", indent, -(math.max(rankBottom, factsBottom) + 10))
    self.description:SetPoint("RIGHT", -20, 0)
    self.npcLabel:ClearAllPoints()
    self.npcLabel:SetPoint("TOPLEFT", self.description, "BOTTOMLEFT", DETAILS_LEFT - indent, -14)
    self.npcLabel:SetPoint("RIGHT", -20, 0)
    return
  end
  self.description:SetPoint("TOPLEFT", self.details, "TOPLEFT", DETAILS_LEFT, -(math.max(iconBottom, factsBottom) + 14))
  self.description:SetPoint("RIGHT", -20, 0)
end

-- ============================================================================
-- Options
-- ============================================================================

-- The saved UI Scale, kept within the slider's range.
function Window:SavedScale()
  local scale = tonumber(DB.global.ui_scale) or 1
  return math.min(MAX_SCALE, math.max(MIN_SCALE, scale))
end

-- Scales the window and keeps its center where it is on the screen, so it grows and shrinks in place.
function Window:ApplyScale(scale)
  local frame = self.frame
  if not frame or math.abs(frame:GetScale() - scale) < 0.001 then return end
  local x, y = frame:GetCenter()
  local before = frame:GetEffectiveScale()
  frame:SetScale(scale)
  if x and y then
    local after = frame:GetEffectiveScale()
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * before / after, y * before / after)
  end
end

-- UI Scale: a slider with steppers, inside `parent` (the Options tab places it). The percentage follows the slider;
-- the window is scaled when a step is clicked or the thumb is let go (scaling while dragging would move the slider out
-- from under the cursor), and `changed` runs then.
function Window:CreateScaleSlider(parent, changed)
  if not MinimalSliderWithSteppersMixin then return nil end
  local slider = CreateFrame("Frame", nil, parent, "MinimalSliderWithSteppersTemplate")
  slider:SetWidth(240)

  local percent = function(value) return ("%d%%"):format(math.floor(value * 100 + 0.5)) end
  slider:Init(self:SavedScale(), MIN_SCALE, MAX_SCALE, math.floor((MAX_SCALE - MIN_SCALE) / SCALE_STEP + 0.5),
    { [MinimalSliderWithSteppersMixin.Label.Right] = percent })

  local function save(value)
    value = math.floor(value / SCALE_STEP + 0.5) * SCALE_STEP -- Whole steps only.
    if math.abs(value - self:SavedScale()) < 0.001 then return end
    DB.global.ui_scale = value
    self:ApplyScale(value)
    if changed then changed() end
  end
  local dragging = function()
    return slider.Slider and slider.Slider.IsDraggingThumb and slider.Slider:IsDraggingThumb()
  end
  slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
    if not dragging() then save(value) end
  end, self)
  if slider.Slider then
    slider.Slider:HookScript("OnMouseUp", function(this) save(this:GetValue()) end)
  end
  self.scaleSlider = slider
  return slider
end

