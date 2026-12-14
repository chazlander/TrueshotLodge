local _, Addon = ...
local Colors = Addon:GetModule("Colors")
local DB = Addon:GetModule("DB")
local L = Addon:GetModule("Locale")

-- Pet families hunters can tame: the generated family data, by English name.
local function IsHunterFamily(family)
  return Addon.TameableFamilies ~= nil and Addon.TameableFamilies[family] ~= nil
end

local R, G, B = unpack(Colors.TextRGB)
local format = string.format

-- The lines under a creature's or a pet's tooltip (each can be turned off in Options, Tooltips). Every line carries
-- its own color (defaulting to the text color) so the Options preview can draw the same data without a real
-- tooltip object (Window:RenderTooltipPreview, src/ui/tab-options.lua).
local function NewLines()
  local lines = {}
  -- A line with a label (indented) and a value, the value in the text color unless given one.
  function lines.add(field, label, value, r, g, b)
    if not Addon:TooltipShows(field) then return end
    lines[#lines + 1] = { label = "  " .. label, value = value, r = r or R, g = g or G, b = b or B }
  end
  -- A line on its own (an ability).
  function lines.addText(field, text, r, g, b)
    if not Addon:TooltipShows(field) then return end
    lines[#lines + 1] = { text = "  " .. text, r = r or R, g = g or G, b = b or B }
  end
  function lines.into(tooltip)
    for _, line in ipairs(lines) do
      if line.text then
        tooltip:AddLine(line.text, line.r, line.g, line.b)
      else
        tooltip:AddDoubleLine(line.label, line.value, nil, nil, nil, line.r, line.g, line.b)
      end
    end
  end
  return lines
end

-- The family and attack speed lines.
local function AddInfoLines(lines, unit, family)
  if family then
    lines.add("family", L.FAMILY, Addon:FamilyLabel(family))
  end

  -- The speed may be a "secret" value, which can't be compared or used in
  -- arithmetic. Formatting it is allowed; pcall covers a nil or blocked value.
  if unit then
    local ok, speed = pcall(format, "%.2f", UnitAttackSpeed(unit))
    if ok then
      -- The speed's spell tier, e.g. "1.20 (Faster Attack VI)"; the speed is read as text so a hidden value
      -- cannot error here.
      local _, rounded = pcall(format, "%.1f", UnitAttackSpeed(unit))
      local tier = Addon:GetAttackTierName(rounded) -- none for a secret speed (in combat)
      if tier then speed = ("%s (%s)"):format(speed, tier) end
      lines.add("speed", L.ATTACK_SPEED, speed)
    end
  end
end

-- A creature a TrueshotLodge hunter has tamed: just the day (the green dot goes on the name line itself, see
-- MarkTamedName below).
local function AddTamedLine(lines, npc)
  if Addon:NPCMark(npc) ~= "tamed" then return end
  lines.add("tamed", L.TAMED, npc.tamed)
end

-- The dot/eye the window's own creature lists use (pin-helper.lua, tab-pet.lua), added to the tooltip's own name
-- line (the game's, not ours): the green dot for a creature a TrueshotLodge hunter has tamed, the grey eye for one
-- only seen in the wild. Its own line (Options, Tooltips), separate from the Tamed date (AddTamedLine). The eye
-- needs the inline tint tab-pet.lua also uses (media/eye.tga is drawn white); the green dot's own texture is
-- already the color it should be.
local function MarkName(tooltip, npc)
  local mark = Addon:NPCMark(npc)
  if not mark or not Addon:TooltipShows("tamed_dot") then return end
  local nameLine = tooltip.GetName and _G[tooltip:GetName() .. "TextLeft1"]
  if not nameLine then return end
  local icon = mark == "tamed" and ("|T%s:12:12:0:0|t"):format(Addon.GREEN_DOT)
    or ("|T%s:12:12:0:0:32:32:0:32:0:32:157:157:157|t"):format(Addon.SIGHTED_EYE)
  nameLine:SetText(("%s %s"):format(nameLine:GetText() or "", icon))
end

local function AddAbilityLines(lines, npc)
  for _, ability in ipairs(Addon:TaughtLines(npc)) do
    lines.addText("abilities", ability)
  end
end

local function OnTooltipSetUnit(self, data)
  if not DB.global.npc_tooltips then return end

  -- Get guid. Newer clients pass it in the tooltip data.
  local _, unit = self:GetUnit()
  local guid = data and data.guid or (unit and UnitGUID(unit))
  if not guid then return Addon:Debug("tooltip: no unit") end

  -- Get unit type and id.
  local unitType, _, _, _, _, id = strsplit("-", guid)
  if not (id and (unitType == "Creature" or unitType == "Pet")) then
    return -- (players, objects, ...: nothing to add, and too common to report)
  end

  -- Get live unit info.
  if not unit and UnitTokenFromGUID then unit = UnitTokenFromGUID(guid) end
  local family = unit and Addon:UnitFamily(unit) -- English, whatever the client's language; nil for demons
  local npc = Addon:GetNPC(id)
  local lines = NewLines()

  -- Pets owned by a player. Only hunter families count (not warlock demons).
  if unitType == "Pet" or (unit and UnitPlayerControlled(unit)) then
    if not (family and IsHunterFamily(family)) then return end

    AddInfoLines(lines, unit, family)
    lines.add("tameable", L.TAMEABLE, L.ALREADY_OWNED)
    if npc then AddAbilityLines(lines, npc) end
    return lines.into(self)
  end

  if not npc then
    Addon:Debug("tooltip: npc not in data", id)

    -- Fall back to live unit info. Only creatures with a pet family are shown.
    if not family then return end

    AddInfoLines(lines, unit, family)
    lines.add("tameable", L.TAMEABLE, L.LIKELY)
    lines.add("abilities", L.ABILITIES, L.UNKNOWN, Colors.Muted:GetRGB())
    return lines.into(self)
  end
  Addon:Debug("tooltip: npc found", id, npc.name)

  AddInfoLines(lines, unit, family or npc.family)
  MarkName(self, npc)
  -- The game refused to tame it (the website's red Not tameable badge).
  if npc.not_tameable then
    lines.add("tameable", L.TAMEABLE, L.TAME_CHECK_NOT_TAMEABLE, Colors.Bad:GetRGB())
  end
  AddTamedLine(lines, npc)
  AddAbilityLines(lines, npc)
  lines.into(self)
end

-- The Tooltips options' live preview (Window:RenderTooltipPreview, src/ui/tab-options.lua): fixed sample text, not
-- real game data, so every line can be shown regardless of what is tamed or targeted. Built the same way the real
-- tooltips are (NewLines, Addon:TooltipShows), so a checkbox there updates this immediately, same as the real thing.
-- Returns the sample name line and the lines table itself, rather than writing into a real tooltip object: a cloned
-- GameTooltip-type frame does not reliably render as a plain child frame on this client, so the preview draws these
-- by hand (Window:RenderTooltipPreview), the same way Helpers.TipLine never clones GameTooltip either -- it always
-- uses the single global one.
function Addon:PreviewNPCTooltip()
  local lines = NewLines()
  lines.add("family", L.FAMILY, L.TOOLTIP_PREVIEW_FAMILY)
  lines.add("speed", L.ATTACK_SPEED, "2.00")
  lines.add("tameable", L.TAMEABLE, L.YES)
  lines.add("tamed", L.TAMED, "2026-01-15")
  -- Icon and state color, exactly as Addon:TaughtLines builds the real ones -- one Complete (known), one Available
  -- (not yet), so the preview shows both.
  lines.addText("abilities", ("|T%s:0|t %s"):format("Interface\\Icons\\Ability_Racial_Cannibalize",
    Colors.Complete(("Bite (%s 3)"):format(L.RANK))))
  lines.addText("abilities", ("|T%s:0|t %s"):format("Interface\\Icons\\Ability_Rogue_Sprint",
    Colors.Available(("Dash (%s 1)"):format(L.RANK))))
  -- The name line's own green dot (MarkTamedName), its own line now, separate from Tamed's date.
  local dot = Addon:TooltipShows("tamed_dot") and (" |T%s:12:12:0:0|t"):format(Addon.GREEN_DOT) or ""
  return L.TOOLTIP_PREVIEW_NPC .. dot, lines
end

function Addon:PreviewAbilityTooltip()
  local lines = NewLines()
  lines.add("pet_level", L.REQUIRED_PET_LEVEL, 10)
  lines.add("training", L.TRAINING_COST, 5)
  return L.TOOLTIP_PREVIEW_ABILITY, lines
end

-- Pet Ability Tooltips: under a pet ability's own tooltip (the spellbook, the pet bar, Beast Training, a chat link, the
-- addon's tabs), the pet level and training points its rank needs, from the addon's data. Other spells are left alone.
local function AddSpellLines(tooltip, spellId)
  if not DB.global.ability_tooltips then return end
  local ability = spellId and Addon:AbilityOfSpell(spellId)
  Addon:Debug("tooltip: spell", spellId, ability and ability.name or "(not a pet ability)")
  if not ability or ability.attack_speed then return end
  local lines = NewLines()
  if ability.pet_level then lines.add("pet_level", L.REQUIRED_PET_LEVEL, ability.pet_level) end
  if ability.training_cost then lines.add("training", L.TRAINING_COST, ability.training_cost) end
  if #lines == 0 then return end
  lines.into(tooltip)
  tooltip:Show() -- (resized for the new lines)
end

-- The spell a tooltip shows: from the tooltip data, else the tooltip itself.
local function TooltipSpell(tooltip, data)
  if data and type(data.id) == "number" then return data.id end
  if tooltip.GetSpell then
    local _, spellId = tooltip:GetSpell()
    return spellId
  end
end

local function OnTooltipSetSpell(tooltip, data)
  local ok, err = pcall(function() AddSpellLines(tooltip, TooltipSpell(tooltip, data)) end)
  if not ok then Addon:Debug("tooltip error:", err) end
end

if TooltipDataProcessor and Enum and Enum.TooltipDataType then
  -- Spells, and the pet bar's buttons where the client gives them their own type.
  for _, kind in ipairs({ "Spell", "PetAction" }) do
    local id = Enum.TooltipDataType[kind]
    if id then
      TooltipDataProcessor.AddTooltipPostCall(id, function(tooltip, data)
        if tooltip == GameTooltip or tooltip == ItemRefTooltip then OnTooltipSetSpell(tooltip, data) end
      end)
    end
  end
else
  GameTooltip:HookScript("OnTooltipSetSpell", OnTooltipSetSpell)
  if ItemRefTooltip then ItemRefTooltip:HookScript("OnTooltipSetSpell", OnTooltipSetSpell) end
end

if TooltipDataProcessor and Enum and Enum.TooltipDataType then
  -- Newer clients no longer fire the `OnTooltipSetUnit` script.
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip, data)
    if tooltip == GameTooltip then
      -- Unit info may be "secret" on newer clients; don't let that error out.
      local ok, err = pcall(OnTooltipSetUnit, tooltip, data)
      if not ok then Addon:Debug("tooltip error:", err) end
    end
  end)
else
  GameTooltip:HookScript("OnTooltipSetUnit", OnTooltipSetUnit)
end
