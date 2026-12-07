local _, Addon = ...
local Colors = Addon:GetModule("Colors")
local DB = Addon:GetModule("DB")
local Helpers = Addon:GetModule("Helpers")
local L = Addon:GetModule("Locale")
local PinHelper = Addon:GetModule("PinHelper")
local Window = Addon:GetModule("Window")
local CreatePanel, NewText, PlayClick = Helpers.CreatePanel, Helpers.NewText, Helpers.PlayClick
local QUESTION_MARK_ICON = Helpers.QUESTION_MARK_ICON

-- The pet profile: everything TrueshotLodge knows about one tameable creature, on a page of its own. A creature's name
-- opens it wherever the window lists one (the creature lists under an ability, a family, a bounty or a look; Collected
-- Data; the Stable's pets, for the beast they were tamed from). Laid out like the Stable tab: on the left Back, the
-- name and level, and its facts, abilities and looks (each ability and look opens on its own tab); on the right its 3D
-- model (model-viewer.lua) and its Map button. Back goes to the tab, selection or profile you came from.

local MAP_WIDTH, MAP_HEIGHT = 104, 22

-- Each creature's looks, from data/Looks.lua: npc id -> { { family, look } }, built the first time it is needed.
local npcLooks
local function LooksOf(id)
  if not npcLooks then
    npcLooks = {}
    for family, looks in pairs(Addon.TameableLooks or {}) do
      for _, look in ipairs(looks) do
        for _, npcId in ipairs(look.npcs or {}) do
          npcLooks[npcId] = npcLooks[npcId] or {}
          table.insert(npcLooks[npcId], { family = family, look = look })
        end
      end
    end
  end
  return npcLooks[id] or {}
end

-- ----------------------------------------------------------------------------
-- Going there and back
-- ----------------------------------------------------------------------------

-- Opens a creature's profile (its npc id). Where you were is kept for Back: the tab and its selection, or the profile
-- you were on.
function Window:ShowPetProfile(id)
  local npc = Addon:GetNPC(id)
  if not (npc and self:IsAvailable()) then return end
  self:Show()
  if self.tab == "PET" and self.profileNpc == npc.id then return end
  self.petHistory = self.petHistory or {}
  if self.tab == "PET" then
    table.insert(self.petHistory, { tab = "PET", npc = self.profileNpc })
  else
    table.insert(self.petHistory, { tab = self.tab, selected = self.selected })
  end
  self.profileNpc = npc.id
  self.tab = "PET" -- (not saved as the last tab: a profile is not where the window opens)
  self:UpdateTabs()
  self:Refresh()
end

-- Back: to the profile or the tab before, as you left it.
function Window:GoBack()
  local entry = table.remove(self.petHistory or {})
  if not entry then return end
  if entry.tab == "PET" then
    self.profileNpc = entry.npc
  else
    self.tab = entry.tab
    self.selected = entry.selected -- (the ability tabs' selection; the other tabs keep their own)
    self:UpdateTabs()
  end
  self:Refresh()
end

-- Leaves the profile for a tab with something selected there (`select` sets it): an ability, a look or a family. The
-- way back is forgotten, as when a side tab is clicked.
function Window:OpenOnTab(tab, select)
  self.petHistory = nil
  self.tab = tab
  DB.global.last_tab = tab
  self.selected = nil
  select()
  self:Remember()
  self:UpdateTabs()
  self:Refresh()
end

local function OpenAbility(ability, rankIndex)
  Window:OpenOnTab(Addon:GetAbilityTab(ability), function()
    Window.selected = { ability = ability, rankIndex = rankIndex }
    Window.expanded[ability] = true
  end)
end

local function OpenLook(family, look)
  Window:OpenOnTab("LOOKS", function()
    Window.selectedLook = family .. ":" .. look.display
    Window.expanded["looks:" .. family] = true
  end)
end

local function OpenFamily(family)
  local info = Addon.TameableFamilies and Addon.TameableFamilies[family]
  Window:OpenOnTab("FAMILIES", function()
    Window.selectedFamily = family
    Window.expanded["families:" .. ((info and info.type) or L.OTHER)] = true
  end)
end

-- ----------------------------------------------------------------------------
-- Building the page
-- ----------------------------------------------------------------------------

function Window:CreatePetProfile(frame)
  local page = CreateFrame("Frame", nil, frame)
  self.profile = page
  page:SetPoint("TOPLEFT", 5, -72)
  page:SetPoint("BOTTOMRIGHT", -5, 5)
  page:Hide()

  -- Left: Back, the name and level, and the facts.
  local left = CreatePanel(page)
  left:SetPoint("TOPLEFT")
  left:SetPoint("BOTTOMLEFT")
  left:SetWidth(Helpers.LIST_WIDTH)

  local back = Helpers.NewOutlineButton(left)
  back:SetSize(70, 22)
  back:SetPoint("TOPLEFT", 10, -10)
  back:SetText(L.BACK)
  back:SetScript("OnClick", function()
    PlayClick()
    self:GoBack()
  end)
  self.profileBack = back

  -- The favorite star, at the far left of the title row (fixed there, not beside the name itself: the title is
  -- centered text spanning the pane's full width, so there is no one place next to the name to anchor it once the
  -- name's own length changes). The title's own left margin is pulled in to clear it.
  local favorite = Helpers.NewFavoriteButton(left)
  favorite:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -39)
  favorite:SetScript("OnClick", function(button)
    PlayClick()
    Addon:ToggleFavorite(button.npcId)
    Helpers.UpdateFavoriteButton(button, button.npcId)
  end)
  self.profileFavorite = favorite

  self.profileTitle = NewText(left, "GameFontHighlightLarge", "CENTER")
  self.profileTitle:SetPoint("TOP", 0, -40)
  self.profileTitle:SetPoint("LEFT", 28, 0)
  self.profileTitle:SetPoint("RIGHT", -8, 0)
  self.profileSubtitle = NewText(left, "GameFontNormal", "CENTER")
  self.profileSubtitle:SetPoint("TOP", self.profileTitle, "BOTTOM", 0, -4)
  self.profileSubtitle:SetPoint("LEFT", 8, 0)
  self.profileSubtitle:SetPoint("RIGHT", -8, 0)

  -- The facts: the Stable tab's list of headers and "label ... value" rows (Window:InitStableRow), some of them links.
  local box = CreateFrame("Frame", nil, left, "WowScrollBoxList")
  box:SetPoint("TOPLEFT", 8, -86)
  box:SetPoint("BOTTOMRIGHT", -22, 8)
  local bar = CreateFrame("EventFrame", nil, left, "MinimalScrollBar")
  bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 4, 0)
  bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 4, 0)
  local view = CreateScrollBoxListTreeListView(10, 5, 5, 0, 5, 1)
  view:SetElementFactory(function(factory, node)
    local data = node:GetData()
    if data.categoryInfo then
      factory("ProfessionsRecipeListCategoryTemplate", function(button)
        button:Init(node)
        button:SetScript("OnClick", function()
          node:ToggleCollapsed()
          self.expanded[data.key] = not node:IsCollapsed() or nil
          button:UpdateCollapsedState(node:IsCollapsed())
        end)
      end)
    else
      factory("Frame", function(row) self:InitStableRow(row, data) end)
    end
  end)
  view:SetElementExtentCalculator(function(_, node)
    local data = node:GetData()
    return data.categoryInfo and 25 or data.kind == "note" and 40 or 24
  end)
  ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
  self.profileBox = box

  -- Right: the model, filling the pane (its hint, "Drag to turn, ...", sits under it).
  local right = CreatePanel(page)
  right:SetPoint("TOPLEFT", left, "TOPRIGHT", 2, 0)
  right:SetPoint("BOTTOMRIGHT")
  local viewer = Helpers.NewModelViewer(right)
  viewer:SetPoint("TOPLEFT", 10, -10)
  viewer:SetPoint("BOTTOMRIGHT", -10, 10)
  self.profileViewer = viewer

  -- The Map button: at the top right of the left pane, across from Back (it grows leftwards with its word).
  local map = Helpers.NewOutlineButton(left)
  map:SetSize(MAP_WIDTH, MAP_HEIGHT)
  map:SetPoint("TOPRIGHT", -10, -10)
  map:SetMotionScriptsWhileDisabled(true) -- the greyed-out button still says why
  map:RegisterForClicks("LeftButtonUp", "RightButtonUp") -- (right-click clears the pins)
  map:SetScript("OnClick", function(button, mouseButton) PinHelper:MapClick(button.npc, mouseButton) end)
  map:SetScript("OnEnter", function(button) PinHelper:ShowMapTooltip(button) end)
  map:SetScript("OnLeave", GameTooltip_Hide)
  self.profileMap = map

  self:CreateTargetButton(left)
end

-- ----------------------------------------------------------------------------
-- The Target button
-- ----------------------------------------------------------------------------

-- Targets the creature shown, between Back and Map. Only the game's own secure buttons may change your target, so this
-- is one (SecureActionButtonTemplate), running the macro "/cleartarget" then "/targetexact <name>", as RestedXP's
-- Active Targets buttons do. The game finds the creature by its exact name, the nearest one it can see; a creature
-- too far away is not found, and the chat says so.
--
-- A secure button inside the window would make the whole window protected in combat: it could not be closed or moved
-- until the fight ended. So as a fight starts (PLAYER_REGEN_DISABLED, the last moment the game allows it) the button
-- leaves the window for UIParent, hidden, and a plain stand-in takes its place that only says why it cannot target;
-- when the fight is over it comes back. Nor may its macro change in combat, so a profile opened mid-fight gets its
-- macro then.
local TARGET_WIDTH = 70

function Window:CreateTargetButton(left)
  -- The stand-in, shown in combat: greyed out, with the reason on hover.
  local standIn = Helpers.NewOutlineButton(left)
  standIn:SetSize(TARGET_WIDTH, MAP_HEIGHT)
  standIn:SetText(L.TARGET)
  standIn:Disable()
  standIn:SetMotionScriptsWhileDisabled(true)
  standIn:SetScript("OnEnter", function(button)
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    GameTooltip:SetText(L.TARGET, 1, 1, 1)
    Helpers.TipLine(L.TARGET_IN_COMBAT, Colors.Muted, true)
    GameTooltip:Show()
  end)
  standIn:SetScript("OnLeave", GameTooltip_Hide)
  standIn:Hide()
  self.profileTargetStandIn = standIn
  self.targetLeft = left

  -- The name to target: the game's own (its language), else the data's.
  local function TargetName()
    local id = self.profileNpc
    local npc = id and Addon:GetNPC(id)
    return npc and (Addon:NPCGameName(id) or npc.name)
  end
  self.TargetName = TargetName

  local events = CreateFrame("Frame")
  events:RegisterEvent("PLAYER_REGEN_DISABLED")
  events:RegisterEvent("PLAYER_REGEN_ENABLED")
  events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
      self:StowTargetButton()
    else
      self:UpdateTargetButton()
    end
  end)
  self:UpdateTargetButton()
end

-- The secure button itself, made the first time it is needed out of combat.
function Window:GetTargetButton()
  if self.profileTarget then return self.profileTarget end
  if InCombatLockdown() then return nil end
  local target = Helpers.NewOutlineButton(self.targetLeft, "TrueshotLodgeTargetButton", "SecureActionButtonTemplate")
  target:SetSize(TARGET_WIDTH, MAP_HEIGHT)
  target:SetText(L.TARGET)
  target:RegisterForClicks("AnyUp", "AnyDown") -- (the game acts on one of them, by its key-down setting)
  target:SetAttribute("type", "macro")
  target:HookScript("OnEnter", function(button)
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    GameTooltip:SetText(L.TARGET, 1, 1, 1)
    if button.name then GameTooltip:AddLine(L.TARGET_TOOLTIP:format(Colors.NPC(button.name)), nil, nil, nil, true) end
    GameTooltip:Show()
  end)
  target:HookScript("OnLeave", GameTooltip_Hide)
  -- After the click: a word in the chat when nothing by that name was near enough.
  target:HookScript("PostClick", function(button, _, down)
    if down then return end
    PlayClick()
    local name = button.name
    C_Timer.After(0.1, function()
      local targeted = UnitExists("target") and Addon:Plain(UnitName("target"))
      if name and targeted ~= name then Addon:Print(L.TARGET_NOT_FOUND:format(name)) end
    end)
  end)
  self.profileTarget = target
  return target
end

-- Out of combat: the secure button in the window, set to the creature shown, and the stand-in away.
function Window:UpdateTargetButton()
  if InCombatLockdown() then
    self.profileTargetStandIn:Show()
    return
  end
  local target = self:GetTargetButton()
  if not target then return end
  if target:GetParent() ~= self.targetLeft then target:SetParent(self.targetLeft) end
  local name = self.TargetName()
  target.name = name
  target:SetAttribute("macrotext", name and ("/cleartarget\n/targetexact " .. name) or nil)
  target:SetEnabled(name ~= nil)
  self.profileTargetStandIn:Hide()
  target:Show()
  self:PlaceProfileButtons()
end

-- A fight starting: the secure button out of the window, hidden, and the stand-in in its place.
function Window:StowTargetButton()
  local target = self.profileTarget
  if target then
    target:Hide()
    target:ClearAllPoints()
    target:SetParent(UIParent)
  end
  self.profileTargetStandIn:Show()
  self:PlaceProfileButtons()
end

-- ----------------------------------------------------------------------------
-- The rows for a creature
-- ----------------------------------------------------------------------------

local function ProfileRows(npc)
  local rows = {}
  local function header(label) rows[#rows + 1] = { kind = "header", label = label, key = "pet:" .. label } end
  local function stat(label, value, icon, extra)
    if (value == nil or value == "") and not (extra and extra.foods) then return end
    local row = { kind = "stat", label = label, value = value ~= nil and tostring(value) or nil, icon = icon,
      stripe = #rows % 2 == 0 }
    for k, v in pairs(extra or {}) do row[k] = v end
    rows[#rows + 1] = row
  end

  local family = Addon.TameableFamilies and Addon.TameableFamilies[npc.family]
  header(L.GENERAL)
  -- The family's icon sits right before its name in the value, not as the row's own leading icon (Window:InitStableRow's
  -- Swatch): this is the only row that wants it there.
  local familyIcon = family and family.icon or QUESTION_MARK_ICON
  stat(L.FAMILY, ("|T%s:18:18:0:0|t %s"):format(familyIcon, Addon:FamilyLabel(npc.family)), nil,
    { onClick = function() OpenFamily(npc.family) end, hint = L.PROFILE_OPEN_FAMILY })
  stat(L.TYPE, npc.type)
  -- One icon per food, its name on hover (Window:InitStableRow's `foods`), not words: there is no room for them.
  stat(L.DIET, nil, nil, { foods = family and family.foods })
  stat(L.LEVEL, npc.level_range)
  stat(L.ATTACK_SPEED, npc.speed_text, nil, npc.speed and not npc.speed_tamed and { hint = L.SPEED_UNCONFIRMED } or nil)
  stat(L.LOCATION, npc.location or L.UNKNOWN_ZONE)
  if type(npc.tamed) == "string" and npc.tamed ~= "" then
    -- "Tamed by", the green dot after it, and the hunter's name, sized down when it is too long for the row (`fit`);
    -- the day is in the row's tooltip ("Verified Tame: <date> by <hunter>"), as on the creature lists' green dot. A
    -- hunter who tamed it with Send Name off left no name: "Anonymous", in grey.
    local by = type(npc.tamed_by) == "string" and npc.tamed_by ~= "" and npc.tamed_by or nil
    local dot = (" |T%s:12:12:0:0|t"):format(Addon.GREEN_DOT)
    if by then
      stat(L.TAMED_BY .. dot, by, nil, { hint = L.VERIFIED_TAME_BY:format(npc.tamed, by), fit = true })
    else
      stat(L.TAMED_BY .. dot, Colors.Muted(L.ANONYMOUS), nil, { hint = L.VERIFIED_TAME:format(npc.tamed), fit = true })
    end
  end
  if Addon:NPCMark(npc) == "sighted" then
    -- Seen in the wild but not tamed yet: the grey eye after the label, as in the lists.
    stat(L.SIGHTED .. (" |T%s:12:12:0:0:32:32:0:32:0:32:157:157:157|t"):format(Addon.SIGHTED_EYE), L.YES, nil,
      { hint = L.SIGHTED_TOOLTIP })
  end
  if npc.not_tameable then stat(L.TAME_CHECK_NOT_TAMEABLE, npc.not_tameable) end -- (the day the game refused it)
  stat(L.NPC_ID, npc.id)

  -- The ability ranks it teaches, each opening on its own tab.
  header(L.ABILITIES)
  if #(npc.taught or {}) == 0 then
    rows[#rows + 1] = { kind = "note", label = L.PROFILE_NO_ABILITIES }
  end
  for _, entry in ipairs(npc.taught or {}) do
    local ability, rankIndex = entry.ability, entry.rankIndex
    local rank = ability.ranks[rankIndex]
    local label = ability.attack_speed and ability.name or ("%s %s %d"):format(ability.name, L.RANK, rank.rank or rankIndex)
    rows[#rows + 1] = {
      kind = "stat", label = label, value = Addon:IsRankKnown(ability, rankIndex) and L.KNOWN or "",
      stripe = #rows % 2 == 0, icon = ability.icon, spell = rank.spell_id,
      onClick = function() OpenAbility(ability, rankIndex) end, hint = L.PROFILE_OPEN_ABILITY,
    }
  end

  -- Its looks, each opening on the Looks tab.
  local looks = LooksOf(npc.id)
  if #looks > 0 then
    header(L.LOOKS)
    for _, entry in ipairs(looks) do
      local count = #entry.look.npcs
      rows[#rows + 1] = {
        kind = "stat", label = Addon:LookName(entry.look, entry.family), value = ("(%d)"):format(count),
        stripe = #rows % 2 == 0, onClick = function() OpenLook(entry.family, entry.look) end,
        hint = count == 1 and L.LOOK_UNIQUE_TOOLTIP or L.PROFILE_OPEN_LOOK,
      }
    end
  end
  return rows
end

-- Fills the page for the creature shown (self.profileNpc). The list is the Stable tab's tree: each header open the
-- first time it appears.
function Window:RefreshPetProfile()
  local npc = self.profileNpc and Addon:GetNPC(self.profileNpc)
  if not npc then
    -- Nothing to show (the creature left the data): back where you came from, else the first tab.
    if self.petHistory and #self.petHistory > 0 then return self:GoBack() end
    return self:SelectTab(self:KnownTab(nil))
  end
  self.headerCount:SetText("")
  self.profileBack:SetShown(self.petHistory ~= nil and #self.petHistory > 0)
  Helpers.UpdateFavoriteButton(self.profileFavorite, npc.id)
  -- The name, with the infinity mark before it for a creature new in WoW Forever (as in the creature lists).
  self.profileTitle:SetText(npc.forever and ("|T%s:16:16:0:0|t %s"):format(Addon.FOREVER_ICON, npc.name) or npc.name)
  self.profileSubtitle:SetText(("%s %s %s"):format(L.LEVEL, npc.level_range or L.UNKNOWN, Addon:FamilyLabel(npc.family)))
  self.profileBox:SetDataProvider(self:BuildStableTree(ProfileRows(npc)), true)

  -- The model: its first look's display, else the game's own creature (which it may not have loaded).
  local looks = LooksOf(npc.id)
  self.profileViewer:ShowModel(looks[1] and looks[1].look.display, npc.id)

  -- The Map button, as in the creature lists (Window:InitNPCRow).
  self:SetMapButton(self.profileMap, npc)
  self:UpdateTargetButton() -- (its macro for this creature; placed with Back and Map)
  self:PlaceProfileButtons()
end

-- Back, Target and Map across the top of the left pane. Back is as wide as Map when there is room (they look a pair),
-- and Target sits in the middle of what is left between them, narrower when Map's word is long ("Unknown Zone").
local BUTTON_GAP, BACK_MIN = 6, 60
function Window:PlaceProfileButtons()
  local back, map = self.profileBack, self.profileMap
  local inner = Helpers.LIST_WIDTH - 20 -- (the pane less its 10-pixel margins)
  local mapWidth = map:GetWidth()
  local backWidth = math.max(BACK_MIN, math.min(mapWidth, inner - mapWidth - TARGET_WIDTH - 2 * BUTTON_GAP))
  back:SetWidth(backWidth)
  local from = back:IsShown() and (backWidth + BUTTON_GAP) or 0
  local room = inner - mapWidth - BUTTON_GAP - from
  local width = math.min(TARGET_WIDTH, room)
  -- The secure Target button while it is in the window (out of combat), and the stand-in.
  for _, target in pairs({ secure = self.profileTarget, standIn = self.profileTargetStandIn }) do
    if target:GetParent() == self.targetLeft then
      target:SetWidth(width)
      target:ClearAllPoints()
      target:SetPoint("TOPLEFT", 10 + from + (room - width) / 2, -10)
    end
  end
end
