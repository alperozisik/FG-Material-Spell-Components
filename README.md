# Material Components

![Material Components artwork](extension/thumbnail.png)

**Version 0.8.8 · Playtest · Fantasy Grounds Unity 5E**

Track material components for 2014 (Legacy) and 2024 spells. The extension checks a character’s inventory when they cast, records consumed materials, and provides an inventory checklist. The player-shareable module adds a spoiler-free reference book and catalogue under **Library → Books**. Both packages display the name **Material Components** in Fantasy Grounds.

## Install

Quit Fantasy Grounds and download both files from the same [GitHub release](https://github.com/alperozisik/FG-Material-Spell-Components/releases).

1. Copy `MaterialComponents.ext` to the `extensions` folder in your Fantasy Grounds data directory.
2. Copy `MaterialComponents.mod` to the `modules` folder in the same directory.
3. Enable **Material Components** in the campaign’s extension list before launching the campaign.
4. **Load the module in each campaign.** As GM, open **Library → Modules → Activation**, find **Material Components**, and click **Load**. Copying the `.mod` file only adds it to the module list.
5. Load your campaign’s 2014 and/or 2024 spell and equipment modules. The shared catalogue links to matching records from loaded sources.

**Enable the extension** in **My Campaigns → Extensions**.

![The checked Material Components entry in the Fantasy Grounds launcher](docs/screenshots/enable-extension.png)

**Load the module** in **Library → Modules → Activation**. Search for **Components** to find the module card. Click the player access icon on the module card until it shows the green **A**. This loads the module for players when they join.

![Module Activation shows the Material Components card with the GM’s Load button and the green Automatic A highlighted](docs/screenshots/module-activation.png)

### Troubleshoot an incomplete installation

| What you see | Likely cause | How to fix it |
| --- | --- | --- |
| The cast picker and **Check Material Components** work, but the **Material Components** book and its illustrated item records are missing. The shop may still show some items. | The extension is active, but the companion module is missing or unloaded. | If **Material Components** is missing from **Library → Modules → Activation**, quit Fantasy Grounds and place `MaterialComponents.mod` in the `modules` folder. Open the campaign, find the module in **Activation**, and click **Load**. |
| The book opens under **Library → Books**, but **Check Material Components** is missing from **Inventory** and casts follow the regular Fantasy Grounds flow. | The module is loaded, but the extension is missing or disabled for this campaign. | Return to **My Campaigns** and select the campaign. If **Material Components** is missing from **Extensions**, quit Fantasy Grounds and place `MaterialComponents.ext` in the `extensions` folder. Enable **Material Components** in the campaign’s extension list and launch the campaign. |
| The GM can open the book, but a player cannot see it under **Library → Books**. | The player does not have module access or has yet to load it. | In **Module Activation**, set access to the green **A** and have the player rejoin. With the green check selected, the player needs to click **Load** in their own **Module Activation** window. |

### Give players access

In **Module Activation**, we recommend the green **A** for this spoiler-free module. The GM still clicks **Load** to load the module in their own session.

| Player access icon | What players experience |
| --- | --- |
| Red **X** · Blocked | Players cannot load the module. |
| Green **✓** · Manual | Players can load the module by clicking **Load** in their own **Library → Modules → Activation** window. |
| Green **A** · Automatic | The module loads automatically when players join the campaign. |

Once the module is loaded, players can browse it under **Library → Books**. With the extension enabled, players can use **Check Material Components** to see what’s missing and open or drag available item records into their inventory.

![The Material Components book with its player guide and component catalogue](docs/screenshots/player-book.png)

## Cast a spell

Use the character’s standard **Use Power** or **Cast** button. When materials need a selection, **Use Material Components** opens for that spell. The link at the top opens the spell record on the character’s **Actions** tab, including any edits made there.

![The character sheet’s Actions tab with the native Use Power button and the Components button highlighted](docs/screenshots/actions-buttons.png)

1. Select a requirement on the left. The right side lists matching inventory items and any usable focus or pouch. Hover over an unavailable item to see why it cannot be selected.
2. Use **+** and **−** to select quantities. Double-click the quantity to type the selected amount. **Enter** applies the edit and **Esc** restores the previous amount. **Auto Select** fills the selections and leaves confirmation to you. **Refresh** rereads the inventory.
3. A green check appears beside each satisfied requirement. Once every requirement is satisfied, choose **Use Materials** to approve the selection. **Cancel** or closing the picker returns to the character sheet without confirming.

![Use Material Components shows the spell link, requirements on the left, inventory choices on the right, and Auto Select and Use Materials at the bottom](docs/screenshots/use-materials.png)

**Remember reusable items** saves the selected inventory records and their locations for that spell. Moving or changing the equipment status of an item or its container invalidates the remembered selection. If every requirement is still covered by remembered reusable items, the picker is skipped. Selecting **Ignore availability** and **Remember reusable items** together remembers the override for that selection. Material identity, value and quantity are checked again. If any requirement needs a new selection, the picker opens with the override unchecked. Use `/msc forget` to clear your saved selections for this campaign.

When a spell also triggers [Quick Summon](https://forge.fantasygrounds.com/shop/items/3895/view), the materials picker comes first. Fantasy Grounds and any existing slot automation continue to manage spell slots. Resolve Ready, Counterspell, and interrupted casts at the table.

### Equipment, hands, and containers

- Set materials you intend to use to **Equipped**. Materials inside an equipped **Spell Component Pouch** can also be **Carried**.
- To use a **Spell Component Pouch**, equip the pouch, set each material to **Carried** or **Equipped**, and set its **Location** to the pouch’s inventory name. Leave the pouch’s own location blank, use `Belt` or `Waist`, or enter the name of an equipped belt such as **Belt of Hill Giant Strength**. A belt is treated as worn when its location is blank or indicates a worn position such as `Waist`, `Torso`, `Belly`, `Hips`, `Across the chest` or `Over the shoulder`. A free hand can reach those contents without an extra retrieval action. If multiple component pouches share a name, Fantasy Grounds stores only that name and the extension uses the most accessible matching pouch. Give them distinct names, such as **Component Pouch (Worn)** and **Component Pouch (Spare)**, to record the exact pouch. A backpack or Bag of Holding still requires retrieval.
- A valid focus or a Component Pouch can substitute for ordinary materials. Bring the required materials for spells that specify a price or consume them. For a multiclass character, use **Tradition** (the spellcasting focus type for the class that grants the spell) in the **Components** window.
- **Ignore availability** overrides equipment, hand, and location checks in the picker. The selected items still need to meet the material, quantity, and value requirements. The per-user hand and location settings can be changed independently under **Options**.

### How the picker counts hands

The picker reads the character’s **Inventory** and assumes two hands. It counts items with at least one unit and the **Equipped** status. An item can occupy a hand before it has been identified.

| Equipped inventory row | Hands counted |
| --- | --- |
| Shield | 1, regardless of **Location**. |
| Item whose **Location** contains `Both Hands` | 2. |
| Item whose **Location** contains the whole word `Hand` or `Hands` | 1 by default. Examples include `Hand`, `Right Hand`, and `Held in hand (ready)`. |
| Weapon with a blank **Location** | 1 by default. **Two-Handed** weapons count as 2. |
| Weapon with a non-hand **Location**, such as `Belt`, `Sheath`, or `Backpack` | 0. |
| Handheld focus with a blank **Location** | 1 by default. This includes recognized arcane and druidic foci, musical instruments, and artisan’s tools. |
| Other gear with a blank or non-hand **Location** | 0 by default. |

Hand matching is case-insensitive. If **Location** matches an inventory container’s name, the picker follows the container. **Carried**, **None**, and empty stacks count as zero. For held items, `Two-Handed` and `Two Handed` default to two hands. Use `Both Hands` to indicate a two-handed grip on a Versatile weapon. A custom `sc_hands` value overrides the default count up to 2 for otherwise eligible items.

The picker adds these numbers once per inventory row. A stack counts as one row, and a total of 2 or more means both hands are occupied. Left and right labels mark an item as held. Two rows marked `Left Hand` still count as two occupied hands.

- Under the default hand rules, an equipped longsword and shield with blank locations fill both hands. A diamond stored in a worn Component Pouch still needs a free hand.
- An equipped greatsword with `Two-Handed` fills both hands. If that greatsword is the eligible material for **Booming Blade**, the picker lets the character use it for the spell.
- A character holding a shield and an eligible focus can cast a spell that accepts that focus. For a spell that requires a priced diamond, the focus cannot substitute for the diamond. An eligible material already marked as held can also cover the somatic component.
- A worn, equipped **Holy Symbol** at `Belt` or with a blank location counts as usable with both hands occupied when that spell accepts it as a focus. An ordinary material or focus held in hand also remains usable.

**Mounting an Emblem.** Add an **Emblem** to the character’s Inventory, equip it and the shield, and set the Emblem’s **Location** to the shield’s exact inventory name. The Emblem uses the shield hand as a Holy Symbol for spells that accept it. It can cover **M** with or without **S**, even for a caster without War Caster. A required priced or consumed material must still be supplied.

**War Caster and shields**

The GM chooses a mode under **Options → Material Components → War Caster: Allow Casting with Shield**. **Only M & S** and **Free Hand** apply only to characters with the **War Caster** feat and an **Equipped** shield.

- **Default.** The shield occupies one hand. The caster needs a free hand to access the material or an eligible focus they can already use. A shield-mounted Emblem can serve as the focus for an eligible spell.
- **Only M & S.** Both hands may be occupied if the spell’s **Actions** entry lists both Somatic (**S**) and Material (**M**) components. The normal hand check still applies to **[these spells](docs/material-without-somatic.md)**, which require **M** without **S**.
- **Free Hand.** The picker counts the shield hand as available for any spell with **M**, including spells without **S**.

In every mode, the selected material must still meet its equipment, location, quantity, and value requirements.

Spells with only verbal or somatic components use the regular Fantasy Grounds cast flow. The per-user **Ignore hand availability** setting skips the occupied-hand check while applying the other availability settings.

### Consumption and undo

**Remove consumed items from inventory** starts checked. **Use Materials** deducts the selected quantities and resumes the normal casting flow. Clear the checkbox to log the consumption in chat and handle the inventory yourself.

The public chat message identifies the character, spell, and materials. It reports any value spent above the spell’s minimum. Each distinct consumed item gets one clickable chat entry with its quantity. The link remains usable after the item is removed from inventory.

For **Revivify (2014)**, you can select 300 diamonds worth 1 gp each to meet the 300 gp total. **Revivify (2024)** requires one diamond worth at least 300 gp. Using a 500 gp diamond consumes that whole stone and reports the 200 gp above the minimum.

Use `/msc unconsume` to restore the most recent inventory deduction. Players can restore their own deductions. The GM can restore the latest deduction across the campaign. The command restores inventory only and can be used if you cancel a later Fantasy Grounds or [Quick Summon](https://forge.fantasygrounds.com/shop/items/3895/view) dialog after approving the materials.

**Snare** uses a single continuous 25-foot piece. Standard 50-foot Rope, Hempen Rope, and Silk Rope all qualify. A single coil is shortened in place and its weight is reduced in proportion. If you use one coil from a stack, the full-length coils stay stacked and the shortened coil gets its own row. A 25-foot piece is used up completely.

For spells with variable costs, use **Units** to set the applicable quantity, such as a target count or Hit Dice. The **Components** window also provides **Optional consumption**, **Consume Delayed**, and a switch for casts from items that waive components.

## Check your inventory

Open **Character Sheet → Inventory → Check Material Components**. The report lists the character’s spells with material requirements, grouped from cantrips through higher spell levels. Click a spell name or its link icon to open the character’s copy from **Actions**, including any edits made there. **Casts from stock** uses the materials owned for one target or unit per casting. A satisfied spell with entirely reusable materials shows `∞`. A number followed by `+` is a confirmed minimum for pooled materials. `?` means the report could not resolve the spell’s material requirements.

The report includes materials with no specified price. Ingredients have their own stock rows and link to their own item records when available. Loose materials count as owned. To prepare your own reusable component, set each ingredient's **Location** to the exact inventory name of the container and make sure the container is **Equipped** before casting. A **Filled Gilded Acorn** or **Filled Gold-Inlaid Vial** from the catalogue already supplies its contents. For recipes that use a prepared mixture or kit, the ingredient rows show what goes into the kit and casting uses the prepared item.

**Hide 0 cost materials** starts unchecked and saves your choice locally, separately for GM and player use. When checked, it hides unpriced lines and spells that have only unpriced materials. Casts from stock still checks every requirement.

![The Check Material Components button above Equipment on the Inventory tab](docs/screenshots/inventory-button.png)

| Color | Material status |
| --- | --- |
| Green | Enough material is equipped and reachable. |
| Yellow | Enough material is in the inventory and some needs to be retrieved or equipped. |
| Red | The inventory has insufficient stock. Missing materials show `(0)`. |

Each material row shows the quantity owned. Click its item link to open the record or drag the link to your inventory to record an acquisition. Click **Refresh** to recalculate after changing inventory or item locations.

**Compact** (default) puts all three colors in one materials column. In this example, the filled acorn is ready, the rope is in a backpack, and the pearl is missing. **Summon Beast** is centered beside the four material lines.

![Compact inventory report showing all four Summon Beast lines and the unchecked Hide 0 cost materials box](docs/screenshots/inventory-compact.png)

**Wide** puts the same entries under **Ready**, **Retrieve or equip**, and **Missing**. Choose the layout under [Settings](#settings).

![Wide inventory report with green diamonds under Ready, yellow rope under Retrieve or equip, and red pearl under Missing](docs/screenshots/inventory-wide.png)

Select **Hide 0 cost materials** to focus on priced requirements. The **Summon Beast** row then shows the 200 gp acorn, and rows such as **Fireball** are hidden.

![Inventory report with Hide 0 cost materials checked and only priced materials visible](docs/screenshots/inventory-priced.png)

## Find, buy, and exchange materials

### Browse the shared catalogue

**Items → Material Components** opens the shared catalogue with **Item**, **Price (gp)**, **Weight**, and **Spell** columns. An item can appear under several spells. Item and spell links open the corresponding records. A spell gets edition labels when both its 2014 and 2024 versions are listed.

![The Material Components button in the Items toolbar](docs/screenshots/items-button.png)

![Items – Material Components shows linked item records, prices in gp, weights, and linked spells](docs/screenshots/shared-catalogue.png)

Generic weapon requirements are checked during casting. A qualifying ordinary or magical weapon can satisfy the requirement when it meets the spell’s type and value.

### Shop from the character sheet

The GM enables buying under **Options → Material Components → Open component shop**. From the character’s **Actions → Components** window, select a spell and click **Shop for Spell**.

![The Components window with Select beside Revivify and Shop for Spell highlighted](docs/screenshots/shop-entry.png)

The **Shop for Spell Materials** window shows qualifying items and their unit prices. Select an offer, enter a quantity, and click **Buy**. This debits the character’s standard Treasure coins and adds the item to the inventory.

![Revivify (2024) purchase list with Diamond (300 gp) selected and the Buy button available](docs/screenshots/shop-for-spell.png)

If an offer says **Ask GM for price**, the GM can set the price on a campaign item record. Where loaded sources provide an exact match, offers use the original standard gear or gemstone record.

Switch to **Shop catalog** to browse the general stock. Select a diamond denomination and use **Exchange Diamonds** to trade carried stones for equal value in other denominations. Diamond dust and whole diamonds are separate materials.

![Shop catalog lists available components and shows Buy and Exchange Diamonds for the selected diamond](docs/screenshots/shop-catalog.png)

### Search and item details

In the shared catalogue and inventory checklist, the **Search** field applies a case-insensitive search across columns when you press **Enter**. Right-click the field to clear the filter. Click a heading to sort, then click it again to reverse the order. The checklist sorts within spell-level groups.

Open the **Pictures** tab on a catalogue item to see its illustration. Different prices for the same material share a picture. Newly dragged or purchased copies of illustrated items keep the picture while the module is available.

Weights are in pounds per unit. Standard equipment uses its source weight. Dedicated components use estimates based on comparable real-world objects. The GM can adjust the weight for a specific item in the campaign. The module's item descriptions give approximate sizes using familiar objects or an adult human's hands. Its diamond sizes and weights are examples for the listed denominations. Use the item's listed value when choosing a gem for a spell.

## Settings

Open **Options → Material Components**. GM settings apply to the entire campaign. Per-user settings apply only to the person who changes them, whether they are a player or the GM.

![The Fantasy Grounds Options window with the Material Components settings expanded and Compact selected](docs/screenshots/options.png)

| Setting | Default | Scope | Effect |
| --- | --- | --- | --- |
| **Cast validation** | **On** | GM · campaign-wide | **On** checks material requirements when casting and opens the picker as needed. **Off** passes casts to the normal Fantasy Grounds flow, skipping the extension’s material checks, picker, and inventory deductions on cast. |
| **Open component shop** | **Off** | GM · campaign-wide | **On** lets players buy materials and exchange diamonds through the Components shop. **Off** closes buying and exchanges. Players can still browse the catalogue. |
| **War Caster: Allow Casting with Shield** | **Default** | GM · campaign-wide | **Default** uses normal material access and accepts a suitable focus such as a shield-mounted Emblem. **Only M & S** skips the material hand check for spells with both components when the caster has War Caster and an equipped shield. **Free Hand** treats the equipped shield hand as available to a caster with War Caster for any spell with M. |
| **Ignore hand availability** | **Off** | Per user · GM and players | **Off** checks that the caster has a usable hand. **On** skips that check, so a caster can select a material even when both hands are occupied. Equipment and location checks still apply according to their settings. |
| **Ignore component location** | **Off** | Per user · GM and players | **Off** checks whether the material is immediately reachable. **On** allows selection even if retrieval would normally be required. The equipment and hand checks still apply, including the allowance for **Carried** items in an equipped pouch. |
| **Check Material Components (Inventory)** | **Compact** | Per user · GM and players | **Compact** shows all three status colors in one materials column. **Wide** puts **Ready**, **Retrieve or equip**, and **Missing** in separate columns. The layout affects only the inventory report. |

## Chat commands

Open the **Components** window from the character sheet’s **Actions → Components** button. Enter `/msc` to see the available commands.

| Command | What it does |
| --- | --- |
| `/msc forget` | Clears your remembered reusable selections for this campaign. |
| `/msc unconsume` | Restores your latest inventory deduction. The GM can restore the latest deduction across the campaign. |
| `/msc stock <key> <quantity>` | GM only. Sets how many units of an item the campaign’s component shop has available. |

### Set shop stock

In **Actions → Components**, select **Shop catalog**, then click an item. Its details show **Catalog key**. Use that exact value in the command. Each denomination has its own key.

| Example | Result |
| --- | --- |
| `/msc stock diamond_30000 3` | Sets the shop’s stock of **Diamond (300 gp)** to 3. If a player buys one, 2 remain for the whole campaign. |
| `/msc stock diamond_30000 0` | Marks **Diamond (300 gp)** as out of stock. |
| `/msc stock diamond_30000 -1` | Makes **Diamond (300 gp)** available in unlimited quantity, the default. |
| `/msc stock gildedacorn_20000 2` | Sets stock of **Filled Gilded Acorn (200 gp)** to 2. |

The quantity replaces the previous shop count. For example, entering `3` when 2 are left sets it to 3. Character inventories are unaffected.

## Playtest notes

A complete stack removal can leave an empty inventory row on a connected player’s sheet. The consumed quantity is removed from stock. If Fantasy Grounds recreates the empty row at the original record path, `/msc unconsume` fills it when restoring the item.

LAN playtests covered player and GM undo scopes and verified that players could open links to consumed items and immediately reuse a restored **Equipped** diamond.

## Build and test

Rebuilding the published archives requires the local spell catalogue inputs. The GitHub release includes both installable packages.

Fantasy Grounds matches spell records by identity, source, and edition. The material rules cover pooled value, whole items, alternatives, per-target costs, and optional consumption.

```powershell
python -B build/build.py
python -B tests/check.py
```

The tests use Lua 5.1 through Lupa. Run `python -B tests/fixture.py` for the local GM fixture or `python -B tests/client_fixture.py` for the private LAN fixture. For the LAN test, install the generated QA extension and catalogue, host `ZZ_Material_Components_Client_Test`, and select **Component LAN Test Cleric** in a second FG instance. The console records the client checks.
