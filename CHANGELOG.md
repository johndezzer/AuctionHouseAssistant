# Changelog

## Unreleased

- Sell tab: no more Lua error from the game's own window when Max finds nothing to post; Create Auction is grey then.
- Item tooltips: the table of prices is always as wide as the tooltip; beside a long text it ended halfway.
- Item tooltips: in a wide table of prices the names and the prices share the width in halves; all the room went to the names.
- Sell tab: the list shows where your price stands: a green frame around the auctions at the same price, a green line between two rows when there is none. A click on a price in "Price put in" scrolls the list there.
- Sell tab: "Price put in" is a table now, with a column Available: how many are on sale at just that price; a grey 0 where there is none. The price buttons are equally wide. No more holes between the coins in "On sale now".
- Sell tab: a choice in "Price put in" changes the price also while not all the auctions are in ("1421+"): only the mark moved, the old price stayed.
- Market moves: moves of 10% or more are listed, not 25%. A new column, On sale: how many there were on an average day before and how many now, beside the supply move, in the boxes too. The window is wider for it.
- Options: a new look: a round icon by the name, a deep blue ground, bronze frames, a thin line under the name, white words on the buttons and small square ticks.
- Market moves and the panels of the Sell tab let a little of the world through, as Damage Assistant's.
- Market moves and the panels of the Sell tab: heads and rows in one size of letters.
- Market moves: the same new look, in a double frame of bronze and gold, with a small square close button. Rising, Falling, List and Categories stand over the list now, not under the window.
- Sell tab: "On sale now", "Price history", "Price put in" and "Your markup" in the same new look, no longer in the auction house's metal frames.
- Market moves: items cheaper than 10 silver are in it too; only those with fewer than 3 on sale are left out.
- Market moves: no column heads over the category boxes, there is no table under them. The boxes are a little taller instead, and each shows its 4 biggest moves; a category opened as a list has its columns to sort by, as before.
- Opening the auction house asks for all its auctions at once, no more than every 15 minutes: the lowest price and the median of every item, not only of those you looked at in Sell. Bags and item tooltips go by them.
- Sell tab: "Lowest" in "Price put in" and in "Your markup" is the cheapest auction on sale, dumps too; it was the first one above the dumps. That one is a choice of its own now: "Lowest normal, a step under".
- Item tooltips: the prices stand one under another, a row each: Vendor, Auction min and Auction median, and beside them, under #, how many are on sale at exactly that price. The tooltip is narrower for it.
- Item tooltips: Vendor and Auction stand in a small table instead of lines with the prices at the far edge, as wide as the tables of Professions Assistant under it.
- Item tooltips: the game's own "Sell Price" line is gone, Auctionator's Vendor line says the same.
- Item tooltips: the Vendor and Auction lines no longer vanish from every item until a reload. Auctionator stopped adding them once it could not make out one item (a random suffix).
- Item tooltips: the Auction line has two prices, the lowest less 1 copper, then the median less 1 copper, from your last look in Sell. Never looked at there: only the lowest of Auctionator's last scan less 1 copper. A reagent in the profession window has one price there, the lowest on sale: what it costs to buy. Its Vendor line is what a vendor asks for it, not what one pays you, and is gone for what no vendor sells (bolts of cloth, leather); what vendors do sell (threads, dyes) has no Auction line there.
- Sell tab: when nobody sells exactly your item, the prices go by the variants with its main stat at the same value (+7 Stamina), listed on top as a group of their own; if there are none, by all variants as before. The price in bags and item tooltips goes by them too.

## 0.6.0

- Options: a tick by the addon's name turns all of it off and on again, with a reload of the interface; for this character only.
- Sell tab: pick which price goes in by itself: a step under the median (the default), the lowest, or a step under the lowest. Thanks to Diogen8.

- Market moves: no more 100-item cap. Rising and Falling list every item that moved 25% or more (worth 10 silver or more, 3 or more on sale); the tabs and the line at the bottom show the real counts.
- Market moves: a Categories view beside the List (tabs under the window on the right; the choice is kept per character), laid out as the auction house's Browse list: boxes in a grid, three across, for its categories in its order (Weapons, Armor, Containers, Consumables, Trade Goods, Ammo, Recipes, Quest Items, Miscellaneous, and Other last for items the game has no data on yet). Click a category for its subcategories as boxes (Armor: Cloth, Leather, Mail, Plate...; Weapons: One-Handed, Two-Handed, Ranged, Miscellaneous), click a subcategory for all its items as the list. Each box: the count on top and the first 4 items in the order of the column clicked (icon, name, price move; price now, demand, supply move), "+N more" under them. The Back button goes one step up, to where you were; the Categories tab goes to the top. Items no category takes go to Miscellaneous; items a category takes but none of its subcategories, to an "Other" box inside it. Once the auction house has been opened, its own category list is used.
- Market moves: long lists scroll smoothly: only the rows or boxes in view are drawn, and the order is worked out once, not on every scroll step.

## 0.5.0

- Auction House Assistant is now its own addon, split out of John Dezzer's Adventurer Assistant.
- While the old addon is on, this one stays off and copies its settings. Turn the old one off and /reload.
- Options page in Esc > Options > AddOns: Auctionator's state, what the addon does, a button for Market moves.
