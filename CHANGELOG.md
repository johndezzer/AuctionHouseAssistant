# Changelog

## Unreleased

- Item tooltips: the Auction line has two prices, the lowest less 1 copper, then the median less 1 copper, from your last look in Sell. Never looked at there: only the lowest of Auctionator's last scan less 1 copper. The Vendor price stands right over the lowest. A reagent in the profession window has one price there, the lowest on sale: what it costs to buy. Its Vendor line is what a vendor asks for it, not what one pays you, and is gone for what no vendor sells (bolts of cloth, leather); what vendors do sell (threads, dyes) has no Auction line there.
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
