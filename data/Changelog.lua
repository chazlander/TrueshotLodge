local _, Addon = ...

-- This version's player-facing changelog, for the Home page (src/ui/tab-home.lua). Generated from
-- CHANGELOG.md by .tools/export_changelog.py -- never hand-edit it.
Addon.ChangelogVersion = "1.60.1.53"
Addon.ChangelogDate = "2026-12-13"
Addon.ChangelogEntries = {
  "The creature tooltip's name line already showed the green dot for a creature you've tamed; it now shows the same grey eye the window's own lists use for one you've only seen in the wild. Both are the \"Tamed (dot) / Sighted (eye)\" line (Options, Tooltips).",
  "Each food in a pet's diet (the Stable tab, a pet's profile, and the Families tab) now shows its own icon -- bread, cheese, fish, fruit, fungus or meat -- instead of a question mark for every one.",
  "Standing near another class's active pet (a warlock's Imp, a mage's Water Elemental, and so on) no longer throws an error, and is no longer mistaken for one of your own tames.",
  "A couple of rare chat errors (mentioning \"secret string value\" or \"attempt to call a nil value\") that could appear while scanning nearby creatures are fixed.",
}
