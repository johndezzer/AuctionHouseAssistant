# Auction House Assistant

For World of Warcraft Forever.

## Install these too

- **[Auctionator](https://www.curseforge.com/wow/addons/auctionator)**:
  Market moves are read from its price history, and the price lines in item
  tooltips are drawn by it: Auction min is the lowest price on sale, Auction median the middle one,
  each less 1 copper; #, beside each, is how many there are at that price. They
  are read when you open the auction house (all of it at once, no more than
  every 15 minutes) and when you look at an item in Sell or open it to buy. For an item not on
  sale then, the lowest is from Auctionator's last scan. A reagent in the profession window shows one price, what
  it costs you to buy: the vendor's if vendors sell it, else the lowest on
  the auction. Without Auctionator only the help in the Sell tab is left.

Auction House Assistant still loads without it. With **[Bag Assistant](https://github.com/johndezzer/BagAssistant)**, the
price moves also show as arrows on your bag slots.

## What it's for

Selling on the auction house is mostly guessing: the game suggests a price
from whatever auction happens to be cheapest, mixes your "of the Eagle"
sword with every other suffix, and tells you nothing about whether prices
are going up or down. Auction House Assistant shows you what an item
really sells for, and which items are worth buying, holding or dumping
right now.

## How it helps

### Pricing what you sell

**The problem:** the game's Sell tab puts in a price from the cheapest
auction, even when that's one player dumping a stack far under everyone
else. For gear, it counts every variant of the item, whatever its suffix
or item level, so the price can come from a different item.

**How it's solved:** in the game's own Sell tab:

- **Your exact item first.** For gear, the list shows the auctions of your
  exact item (same suffix, same item level) on top, then a gold line, then
  the other variants.
- **None like yours? The same main stat.** When nobody sells your exact
  item, the variants with the same main stat at the same value (say, +7
  Stamina) go on top, and the prices are worked out from them. If there are
  none of those either, from all the variants.
- **A price panel** beside the window: how many are on sale, the lowest
  price and the median. Dumps, the few auctions far under the rest, are in
  red, with the lowest normal price, the first one above them, under it.
- **Price put in.** Under the panel, five prices: a step under the lowest,
  the lowest, a step under the lowest normal price (dumps left out), a step
  under the median, and the median, each with how many are on sale at just
  that price. Click one's button to put it in, or pick
  one to have it go in by itself (a step under the median by default).
  Posting is still your own click on Create Auction.
- **Your markup.** Right under it, your price against the lowest, in red
  when you're leaving money on the table.
- **Price history.** Every time you look at an item, its count, lowest and
  median are kept, and drawn as a chart, so you can see where the price has
  been. The auction house moves to the left edge to make room for it: the
  chart goes beside the panel, or under the window when the screen is too
  narrow or your bags are in the way.

### Which prices are moving

**The problem:** you scan with Auctionator, but a scan is one day's
snapshot. You can't see that ore has gone up 40% in a week while fewer and
fewer people are selling it.

**How it's solved:** Auction House Assistant reads Auctionator's price
history and compares your last two scanned days with the days before:

- **After a scan,** one line in chat: how many items rose and how many
  fell.
- **Market moves** (`/market` or the minimap button): every item that moved
  10% or more, in a Rising and a Falling tab. Items with fewer than 3 on
  sale are left out, so the list isn't noise. Each row shows the price now,
  the price move, the supply move and how many
  were on sale before and are now.
- **Demand.** Auctionator sees no sales, so demand is read from price and
  supply together: price up and supply down means demand is rising; the
  other way round, falling.
- **List or Categories.** The same items as one list, or laid out like the
  auction house's Browse tab: Weapons, Armor, Trade Goods and so on, then
  their subcategories, each box with its count and top items.

## Thanks

**[Auctionator](https://www.curseforge.com/wow/addons/auctionator)** by **plusmouse** and **Borjamacare**: its scans and price
history are what Market moves is made from. The minimap button uses
LibDBIcon-1.0 when another addon brings it. Thank you!
