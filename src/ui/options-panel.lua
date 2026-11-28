local ADDON_NAME, Addon = ...
local Colors = Addon:GetModule("Colors")
local Helpers = Addon:GetModule("Helpers")
local L = Addon:GetModule("Locale")
local UI = Addon:GetModule("UI")

-- A short landing page under Game Menu > Options > AddOns > TrueshotLodge: logo, title, version and a button that
-- opens the addon's own Options tab in its real window -- the same way ForeverDungeonJournal and the other Forever
-- addons do it, rather than rebuilding every checkbox a second time in Blizzard's native widgets (one page to keep,
-- instead of two Options screens that can drift apart).
local panel = CreateFrame("Frame", "TrueshotLodgeOptionsPanel")
panel.name = Addon.TITLE -- the older InterfaceOptions_AddCategory fallback reads this for the category's label

local logo = panel:CreateTexture(nil, "ARTWORK")
logo:SetSize(48, 48)
logo:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -16)
logo:SetTexture(Addon.ICON)

local title = Helpers.NewText(panel, "GameFontNormalLarge")
title:SetPoint("LEFT", logo, "RIGHT", 12, 0)
title:SetText(Addon.TITLE)
title:SetTextColor(Colors.Gold:GetRGB())

local version = Helpers.NewText(panel, "GameFontHighlight")
version:SetPoint("TOPLEFT", logo, "BOTTOMLEFT", 0, -18)

local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
open:SetSize(180, 26)
open:SetPoint("TOPLEFT", version, "BOTTOMLEFT", 0, -16)
open:SetText(L.OPTIONS_PANEL_OPEN)
open:SetScript("OnClick", function() UI:ShowSection("OPTIONS") end)

-- The page is already "shown" when the player first opens it, so OnShow alone would leave the version blank the
-- first time (ForeverDungeonJournal's OptionsPanel.lua has the same note): fill it in right away too.
local function Refresh()
  version:SetText(L.OPTIONS_PANEL_VERSION:format(Addon.VERSION or "?"))
end
Refresh()
panel:SetScript("OnShow", Refresh)

local function RegisterPanel()
  if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
    local category = Settings.RegisterCanvasLayoutCategory(panel, Addon.TITLE)
    category.ID = ADDON_NAME
    Settings.RegisterAddOnCategory(category)
    return
  end
  if InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(panel)
  end
end

RegisterPanel()
