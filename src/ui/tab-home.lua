local _, Addon = ...
local Colors = Addon:GetModule("Colors")
local Helpers = Addon:GetModule("Helpers")
local L = Addon:GetModule("Locale")
local Window = Addon:GetModule("Window")
local NewText = Helpers.NewText

-- The Home page: the window's own icon (top left, Window:CreatePortrait) opens it, like Options and Help's noSideTab
-- tabs. The banner is TrueshotLodge-Web's lodge header image, cropped down to media/banner.tga by
-- TrueshotLodge-Web/.tools/build/make_banner.py; the changelog below it is this version's player-facing entries,
-- generated from CHANGELOG.md into data/Changelog.lua by .tools/export_changelog.py -- never hand-edit either file,
-- re-run the generator that made it. Full width, like Stable and the pet profile (Window:LayoutTabs' "home" case).

local BANNER_WIDTH, BANNER_HEIGHT = 600, 156 -- media/banner.tga's own size (make_banner.py): drawn at 1:1, no scaling

function Window:CreateHome(frame)
  local home = CreateFrame("Frame", nil, frame)
  self.home = home
  home:SetPoint("TOPLEFT", 5, -72)
  home:SetPoint("BOTTOMRIGHT", -5, 5)
  home:Hide()

  local banner = home:CreateTexture(nil, "ARTWORK")
  banner:SetSize(BANNER_WIDTH, BANNER_HEIGHT)
  banner:SetPoint("TOP", home, "TOP", 0, 0)
  banner:SetTexture(Addon.BANNER)

  -- The version and date show under the "Home" title instead (Window's headerCount, set for this tab in the
  -- layout switch alongside Stable's and the pet profile's own use of that line).
  local heading = NewText(home, "GameFontNormal")
  heading:SetPoint("TOPLEFT", banner, "BOTTOMLEFT", 0, -10)
  heading:SetText(L.HOME_CHANGELOG)
  heading:SetTextColor(Colors.Gold:GetRGB())

  -- The changelog: a plain scroll frame with a real scrollbar (UIPanelScrollFrameTemplate, not the row-list widgets
  -- the creature tabs use) since this is one block of static text, not a selectable list, and it can run long.
  local scroll = CreateFrame("ScrollFrame", "TrueshotLodgeHomeScroll", home, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -8)
  scroll:SetPoint("BOTTOMRIGHT", home, "BOTTOMRIGHT", -28, 0) -- room for the scrollbar
  local bar = scroll.ScrollBar or _G[scroll:GetName() .. "ScrollBar"]
  local content = CreateFrame("Frame", nil, scroll)
  scroll:SetScrollChild(content)
  content:SetPoint("TOPLEFT")
  scroll:SetScript("OnSizeChanged", function() content:SetWidth(scroll:GetWidth()) end)
  -- The template wires the scrollbar's drag to the scroll frame already; the wheel still needs wiring by hand (as
  -- every plain, non-list ScrollFrame in Classic-descended clients does), both ways so dragging and the wheel agree.
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(this, delta)
    local range = math.max(0, content:GetHeight() - this:GetHeight())
    local newScroll = math.max(0, math.min(range, this:GetVerticalScroll() - delta * 34))
    this:SetVerticalScroll(newScroll)
    if bar then bar:SetValue(newScroll) end
  end)
  self.homeScroll, self.homeContent = scroll, content
end

-- The changelog's padding: clear of the scroll frame's own edges on both sides, not just the left.
local PAD_LEFT, PAD_RIGHT, DASH_GAP = 12, 12, 14

-- One changelog entry: a dash, then the text, word-wrapped under it (so a wrapped line lines up under the first,
-- not under the dash).
local function ChangelogLine(content, text, y, width)
  local line = NewText(content, "GameFontHighlight")
  line:SetPoint("TOPLEFT", content, "TOPLEFT", PAD_LEFT + DASH_GAP, -y)
  line:SetWidth(width - PAD_LEFT - DASH_GAP - PAD_RIGHT)
  line:SetText(text)
  local dash = NewText(content, "GameFontHighlight")
  dash:SetPoint("TOPLEFT", content, "TOPLEFT", PAD_LEFT, -y)
  dash:SetText("-")
  return math.ceil(line:GetStringHeight()) + 10
end

function Window:RefreshHome()
  local content = self.homeContent
  content:SetWidth(self.homeScroll:GetWidth())
  for _, child in ipairs({ content:GetChildren() }) do child:Hide(); child:SetParent(nil) end

  local y, width = 4, content:GetWidth()
  for _, entry in ipairs(Addon.ChangelogEntries or {}) do
    y = y + ChangelogLine(content, entry, y, width)
  end
  content:SetHeight(math.max(y, self.homeScroll:GetHeight()))
end
