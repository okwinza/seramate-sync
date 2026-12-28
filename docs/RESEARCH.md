# What else the addon could export

Checked against Blizzard's 12.1.7 UI source, not in a running game. Sizes are estimates. Rows are ranked by
value to PvP players, and data that neither the combat log nor Blizzard's web API is likely to give ranks higher.

"Outside restrictions" means not in combat, an encounter, a keystone or a PvP match, which is when the addon
collects. Most calls below carry no secrecy flag; exceptions are named.

"Strip" means small enough to send live. "File" means too big for
that, so out of scope: the addon is a live link and saves nothing but its settings and arena scoreboards.

| # | Data | API | Events | Readable when | Size | Privacy | Recommendation |
|---|---|---|---|---|---|---|---|
| 1 | Combat logging on, advanced logging on | `C_ChatInfo.IsLoggingCombat()` returns both; `C_CVar.GetCVar("advancedCombatLogging")` | `CVAR_UPDATE` for the setting; none found for `/combatlog`, so also check on entering the world | No flag | 40 B, strip | None | **Build next.** The addon turns logging on in arenas, but the desktop app can't see that, or that advanced logging is off |
| 2 | Damage meter per arena: damage, healing, interrupts, dispels, deaths, per player and spell | `C_DamageMeter.GetAvailableCombatSessions`, `GetCombatSessionFromID`, `GetCombatSessionSourceFromID`. Has session types for arena and multi-round arena | `DAMAGE_METER_COMBAT_SESSION_UPDATED`, `DAMAGE_METER_RESET` | Secret in combat. Names and GUIDs can stay secret; spec icon is always secret; class is never secret | 2 KB totals, 20 KB+ with spells | Other players' names | **Build** totals after a match, as a fallback when no log exists. Try in game first: the player must have the meter enabled |
| 3 | Saved talent loadouts, all specs | `C_ClassTalents.GetConfigIDsBySpecID`, `C_Traits.GetConfigInfo`, `C_Traits.GenerateImportString` | `TRAIT_CONFIG_LIST_UPDATED`, `TRAIT_CONFIG_CREATED`, `_UPDATED`, `_DELETED` | No flag. Unverified that export works for a spec that isn't active | 150 B each, 1-5 KB, strip | Loadout names are free text | **Build.** Send ids and strings, leave names out |
| 4 | PvP titles and achievements | `GetAchievementInfo(id)` for a fixed list; `IsTitleKnown(id)` | `ACHIEVEMENT_EARNED`, `KNOWN_TITLES_UPDATE` | No flag | 1 KB, strip | None | **Build** if the site lacks them. Needs a list of ids kept per season |
| 5 | Career statistics, highest ratings | `GetStatistic(id)` | `CRITERIA_UPDATE`, very frequent; read on login instead | No flag | 500 B, strip | None | **Build with 4.** Values are display text and the ids aren't in the UI source |
| 6 | Conquest, honor and other caps | `C_CurrencyInfo.GetCurrencyInfo(id)`; conquest is `Constants.CurrencyConsts.CONQUEST_CURRENCY_ID` | `CURRENCY_DISPLAY_UPDATE` | No flag | 200 B, strip | Low | Only if the app needs them live |
| 7 | PvP gear in bags | `C_Container.GetContainerNumSlots`, `GetContainerItemLink`, `GetContainerItemInfo` | `BAG_UPDATE_DELAYED`, `ITEM_DATA_LOAD_RESULT` | No flag | 200 B an item, 2-10 KB, file | Low if limited to gear | **Later**, with a gear advisor. Equippable items only |
| 8 | Equipment sets | `C_EquipmentSet.GetEquipmentSetIDs`, `GetEquipmentSetInfo`, `GetEquipmentSetAssignedSpec` | `EQUIPMENT_SETS_CHANGED` | No flag | 1-3 KB, file | Set names are free text | **Later**, with 7. Shows which gear goes with which spec |
| 9 | Action bars | `GetActionInfo(slot)` | `ACTIONBAR_SLOT_CHANGED`, frequent | No flag | 3-5 KB, file | None | **Later**, opt-in. People do ask for top players' setups |
| 10 | Keybinds | `GetBindingKey(action)` | `UPDATE_BINDINGS` | No flag | 2-4 KB, file | Low | **Later**, with 9. Useless without the bars |
| 11 | Edit mode and cooldown manager layouts | `C_EditMode.GetLayouts` with `ConvertLayoutInfoToString`; `C_CooldownViewer.GetLayoutData` | `EDIT_MODE_LAYOUTS_UPDATED`; none found for a changed cooldown layout | No flag | 2-10 KB each, file | Layout names are free text | **Later**, opt-in, for sharing setups |
| 12 | Macros | `GetNumMacros`, `GetMacroInfo(index)` | `UPDATE_MACROS` | No flag | Up to about 40 KB, file | **High:** free text, often names other players | **Only as an explicit "share this macro"** |
| 13 | Primary and secondary stats | `UnitStat`, `GetCombatRating`, `GetHaste`, `GetCritChance`, `GetMastery`, `GetVersatilityBonus` | `COMBAT_RATING_UPDATE`, `MASTERY_UPDATE`, `UNIT_STATS` | Flagged `SecretWhenUnitStatsRestricted` | 200 B, strip | None | **Skip for now.** Buffs move them constantly; work them out from gear. If needed, a separate section |
| 14 | Great Vault | `C_WeeklyRewards.GetActivities` | `WEEKLY_REWARDS_UPDATE` | No flag | 500 B, strip | None | **Skip.** Blizzard's own UI hides the PvP row whenever a World row exists, so PvP progress may be absent |
| 15 | Alts and warband | The app sees each character when it is played | None | At login | None extra | **Links a player's characters to each other** | **No new API needed.** Skip `C_CurrencyInfo.FetchCurrencyDataFromAccountCharacters`: it returns alts' names, GUIDs and currency amounts only. Ask before showing alts together on the site |
| 16 | Buffs on the player | `C_UnitAuras.GetUnitAuras` | `UNIT_AURA`, very frequent | Blocked in combat, encounters, keystones and matches | 1-3 KB | None | **Skip.** Unreadable when it matters, and the combat log has auras |
| 17 | UI scale and addon list | `UIParent:GetScale`; `C_AddOns.GetNumAddOns`, `GetAddOnInfo`, `IsAddOnLoaded` | `UI_SCALE_CHANGED`; the list is fixed until reload | No flag | 20 B; 2-5 KB, file | Addon list is personal | **Skip.** Addon list only in a support report the user sends |
| 18 | Mounts | `C_MountJournal.GetMountIDs`, `GetMountInfoByID` | `NEW_MOUNT_ADDED` | No flag | 5 KB, file | None | **Skip.** Gladiator mounts are covered by 4 |

## Match data

The scoreboard and result are **already saved**, and the rating change **already ships** in `match`.

| Data | API | Readable when | Recommendation |
|---|---|---|---|
| Queue state | `GetBattlefieldStatus(i)` on `UPDATE_BATTLEFIELD_STATUS` | Not documented | **Later**, for "queue popped" notifications |
| Conquest and item rewards | `C_PvP.GetPostMatchCurrencyRewards`, `GetPostMatchItemRewards` | Results screen, no flag | **Later** |
