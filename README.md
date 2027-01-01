# space-homm (working title)

Turn-based sci-fi strategy: a Civ-style galaxy map, Heroes-style tactical battles
and Mass Effect-style hero missions, all built on **one shared tactical engine**.

**Status:**
- **Step 1 (done):** tactical battles. Two ship types, six abilities, four status effects,
  terrain, line of sight, a rule-based AI and auto-resolve.
- **Step 2 (done):** the galaxy map. Fleets with persistent ships, fog of war, planets to
  capture and repair at, hidden-fleet ambushes, a strategic AI, and moving into an enemy
  fleet to start a battle you can **Fight** (battle screen) or **Auto-resolve**. Hull
  damage carries over between battles.
- **Step 3 (done):** heroes and the first mission. Named heroes with classes, levels, skills,
  gear, traits, loyalty, injuries and optional permadeath. Heroes command fleets and lead away teams.
  A commander gives every ship of the fleet a passive **doctrine** (Vanguard: less damage taken; Marksman:
  more damage dealt; Technician: shields restored each turn), stronger from level 5, and the flagship a
  once-per-battle **hero order**: *Hold the Line* (nearby ships take 40% less damage for 2 turns), *Focus
  Fire* (a group of enemies takes 35% more for 3 turns) or *Emergency Repairs* (35 hull to nearby ships). Anomalies on the galaxy map launch missions:
  ground missions on a square grid with fog of war, dormant enemy groups, story choices,
  reinforcements and objectives. A failed mission turns into a rescue mission for captured heroes.
  Two of them: the **Derelict Station** (reach the data core) and the **Silent Relay**
  (hold the relay room for 8 rounds against raider waves), each with its own rescue follow-up.
  Three more squad missions add variety: **Smuggler's Freighter** (board a cargo ship, fight
  through its holds, and choose between a hostage and the cargo), **Plague Lab** (a quarantined
  station run mostly on Tech checks, with infected drones breaking out in timed waves while you
  reach the evacuation lock) and **Ambush at the Wreck** (survive raiders arriving from every
  side of a crash site; failure leaves a rescue mission at the raiders' salvage camp).
- **Step 4 (done):** empire systems. Credits, alloys and research from planets and buildings;
  build queues for buildings and ships; a tech tree (ship upgrades, faster fleets, sensors,
  yields, defense platforms, the Destroyer, and colony techs that deepen the body economy:
  Terraforming, Orbital Habitats, Asteroid Refining, Deep Core Taps, Cryogenic Labs); a third faction, the Ceres Free Traders, with
  war/peace, opinion, peace proposals and gifts; defended planets that fight back.
- **Step 5 (done):** a deeper galaxy. Colonies grow in **population** (yields scale with it),
  ships cost **upkeep**, the tech tree has 32 techs in three **eras**, five **megaprojects**
  (wonders) can be built, there are three ways to win (conquest, **science**, **score**) and
  twenty **galactic events** ask you to make choices.
- **Step 6 (done):** the system layer. Inside a star system you work on a **system map**:
  **Colony Ships** found colonies, **Constructors** build developments on the bodies, and nothing is
  claimed by flying a fleet in. Every system fights back, colonies need **Troop Transports** (or fall
  into a **blockade**).
- **Step 7 (in progress):** one continuous game. Every power starts at the dawn of its space age in its
  own home system (see [Your home system](#your-home-system)), with **strategic resources** (volatiles,
  rare elements, exotic matter) dug from deposits on particular bodies, and needs **Hyperdrive** to use
  the jump gate to the rest of the sector.

## Running it

1. Install **Godot 4.5** (standard build, not .NET): <https://godotengine.org/download>.
   On a Mac, drag it into Applications. It runs natively on Apple Silicon.
2. Open Godot, click **Import**, and select this folder's `project.godot`.
3. Press **F5** (or the ▶ button). On the title screen, pick **New game** (choose your species,
   permadeath and an optional seed), or **Continue** the latest save.

**Settings** (title screen, or the in-game menu): fullscreen (also `F11` / `Alt+Enter`),
volume, and whether the galaxy map and battles open in 3D or 2D. They're remembered between runs.

Saving: the game autosaves at the start of each of your turns. `Esc` (with nothing selected)
or the **Menu** button opens the in-game menu with Save (three slots), Load, Main menu and
Quit. `F5` quicksaves and `F9` loads the quicksave. Saves live in Godot's user data folder
(`user://saves/`; on a Mac that's `~/Library/Application Support/Godot/app_userdata/space-homm/`).

To jump straight into a single battle, open `src/presentation/tactical/battle_screen.tscn`
and press **F6** (run current scene).

### Galaxy controls

| Input | Action |
| --- | --- |
| Click your fleet | Select it (blue hexes = move, red = attack) |
| Click a blue / red hex | Move there / attack the fleet there |
| Click a planet or visible enemy | Show info (click your own system, or one you have ships working in, to open the system map) |
| Click your selected fleet again / `S` | Open the system it's parked in (yours, or an unclaimed one to settle or claim it) |
| `Tab` / **Next Fleet** | Next fleet with moves left (the button counts them; fleets that can still move have a bouncing arrow, spent ones fade) |
| Click your other fleet | Merge into it (asks first; up to 6 ships, one commander) |
| `D` | Detach ships into a new fleet on a neighbouring system |
| Right-click / `Esc` | Deselect (`Esc` with nothing selected opens the menu) |
| `F5` / `F9` | Quicksave / load the quicksave |
| `Space` / `Enter` | Next fleet or idle colony waiting for you; end turn when nothing is (`Shift+Space` always ends it) |
| `E` | Empire panel: systems (population, upkeep), research by era, diplomacy, victory progress |
| `H` | Heroes panel: gear, levels, assign/relieve fleet commanders |
| `T` / research chip | Tech tree: every technology by era, with the turns it would take; click one to research it (a tech always takes a few turns, and costs more the more you know) |
| Attention list (top left) | What needs you this turn: research to choose, idle systems, heroes waiting, debt. Click to jump there |
| `A` | Toggle autoplay (AI plays your faction too) |
| `Y` | Show what every explored hex gives |
| `F` | Found a colony or a space station where the selected Colony Ship stands |
| `V` | Switch between the 2.5D (3D) and top-down (2D) galaxy map |
| Mouse wheel / `Q` `R` / right-drag / arrows / middle-drag | 3D map: zoom / rotate / rotate and tilt / pan / pan |

The map shows one star system at a time: it opens on the area you've explored, and zooming out shows
the whole system. The **tabs** along the top are the systems you hold worlds in or have fleets in (a dot:
a fleet there needs orders; `→ 2`: one arrives in 2 turns). Any other system you know of opens from the
galaxy map (`G`). The view follows you: cycling to a fleet in another system, or a fleet of yours coming
out of a gate, opens that system.

Battle and mission offers show the **auto-resolve odds** (from a dozen simulated runs) so you
can decide whether to fight it yourself.

One continuous game (**New game** on the title screen, `data/strategic/campaigns/new_game.json`):
- **The dawn.** You start with a homeworld in an uncharted star system, a small fleet with a commander, a
  Constructor and a Colony Ship. Survey and settle the system one body at a time, build up, research, and
  hold off the **Free Colonies Front** (a stronghold in your own system) and the **Vrask** scavengers, who
  raid through the **jump gate** from a lair in a neighbouring system. Two rival powers, the Vel'tari and
  the Kesh, start the same way in systems of their own. Mission Control's milestones (chart the system,
  industry, the Front, the Vrask, exotic matter, the Wardens, Hyperdrive, a second system, Ascension)
  guide you; they never block anything.
- **The gate.** The gate works from turn 1, but a major power's ships need **Hyperdrive** to use it.
  Raiders and traders use it from the start, and if you never research Hyperdrive, your rivals will, and
  they will come to you. The sector is a 3x3 grid of star systems, each a full system map. There are no
  lanes: fly a fleet to its system's gate (**Fly to the gate** on its card), then **Jump to...** (**J**) any
  system you know of: it is in transit for a few turns (more the farther it goes) and comes out beside the
  target's gate. **G** opens the galaxy map: your suns, whose
  territory they lie in, the worlds around them (dots in their holder's colour), and fleets you can see,
  there or in transit. Point at a system for its details and the trip there; click it to open its own map. Fleets in transit are invisible, but two turns before
  anyone comes through, the gate of a system where you hold a world **wakes**: it pulses blue and the
  attention list warns you (not who, or how many). Research **Gate Monitoring** to see fleets heading for
  your systems for their whole trip (who, how many, when they arrive), and **Subspace Tracking** to see
  every one. You always see your trade partners' fleets. In trouble, **ask for help**
  (diplomacy): a friend joins your war and sends its strongest fleet to your home system for 15 turns.
- **Rival temperaments.** Every game each rival empire rolls a temperament, shown on its diplomacy screen
  (hover for details). **Peaceful** powers start friendly, seldom start wars and ally readily;
  **Pragmatic** ones attack the weak and ally with friends who have earned it; **Hostile** ones start wars
  early and are hard to win over. Time at peace builds trust only so far (a Hostile power's barely at
  all): beyond that it takes gifts, trade convoys and help in their wars.
- **Border wars.** When the free worlds run out, empires that share star systems start to rub. Their
  opinion of you slides a little every turn, and one day a rival **claims a system you share**. Hand it over,
  pay tribute, or refuse and defend it: they may attack from five turns later. The war is about that one
  system, and it ends when they hold it, when you hand it over, or when they tire of it. Gifts, trade, an
  alliance or a strong fleet keep the claims away. If a war costs you your last shipyard, any colony
  can fit a new one, even a full one. You can **claim systems from them** too:
  contact a rival, pick one of the systems you share, and it hands it over, pays you to drop the claim, or
  refuses, depending on how your fleets compare (and likes you less for asking). After a refusal you have 18
  turns to declare war over it; a badly beaten rival gives the system up. Disputed systems are flagged in the
  list at the top left and on the galaxy map.
- **Alliances.** Once you trade with an empire and it trusts you enough, **propose an alliance**.
  Allies defend each other: declaring war on one brings in the others. The AI empires make alliances
  among themselves too, so check who your target's friends are before you attack. Stay allied 20 turns
  and you **share a victory**: if either of you wins, you both do.
- **Winning.** By **conquest** (the last major power standing, or the last powers standing all
  long-standing allies) or by **science**: research Ascension Theory and build the **Ascension Gate**
  megaproject, which everyone can see you building and which takes 30 turns, long enough for the others
  to gang up on you. Nobody makes peace with a power that close to ascending.

**Hero operations.** A fleet with a commander can send its commander's squad into a system within 2
hexes: a squad mission (fight it yourself or auto-resolve) whose success changes the map. **Raid the
nest / Storm the base**: take a raider den, so no more raiders come from it. **Steal their research**:
take a technology a rival knows and you don't (at peace they'll suspect you; get caught and it's a
scandal). **Seize the outpost**: take an enemy outpost (a system with no colony) from the inside,
guns and all, without a fight in orbit. A failed operation's team comes back hurt, not captured. After
any operation your agents need 10 turns before the next one. Targets show the option on their card;
the AI mounts operations too.

**Boarding.** In a space battle a commander's flagship can **Board** (a hero order, once per battle) an
enemy capital ship (destroyer, cruiser, battleship) within 2 hexes once its shields are down to a
quarter or less. The ship drops out of the battle: leave it alone to take it, or shoot it to destroy
it. If your fleet and commander come through the battle, the boarding action follows (a squad
mission): clear the decks and the ship joins your fleet.

**Trade, raids and the market.** At peace, propose a **trade agreement** to a rival empire (Contact
in the Empire panel): both of you earn credits every turn (more the bigger your partner) until one of
you ends it or war breaks out; they sign once they like you enough. The **Free Traders** run a
**market**: contact them to sell strategic resources you have piled up, or buy what you're short of
(at twice the price). At war, a warfleet that has beaten a system's defenses **blockades** it; instead
of waiting for a Troop Transport it can **Raid** (a button on its card) once a turn: credits and
strategic resources go into your stores and a development is knocked offline for two turns. The AI
trades, sells its surpluses and raids too.

**Visiting traders.** The Free Traders send **freighters** through the jump gates to the powers they
are at peace with. A freighter flies to your best trading world, docks for a turn and pays: credits, more
for worlds that draw traders (a **Trade Hub** most, a **Commerce Exchange**, colonies and shipyards too),
plus the goods your buildings draw (mining bases bring ore traders who pay in alloys, research stations
science traders who pay in research, refineries and ice mines volatiles, containment exotic matter).
Sometimes they offer a **permanent trade route** (the list on the left): credits every turn, and their
freighters keep coming. Raiders love freighters: lose one bound for you and your route is suspended for
8 turns, so keep your space lanes clear.

**Trade convoys.** With **Trade Protocols** any colony can build a **Freighter**. Fly it (escorted:
raiders love freighters) next to a trading port or a colony of a power at peace with you, outside your home
system, and **Sell cargo** (a button on its card): a one-off payment, bigger the farther it came from home
and half again at a trading port. The freighter is used up; its escort stays.

**Civilian ships are units on the map.** A finished Constructor, Colony Ship, transport or freighter
starts on a free hex beside the world that built it, selected and waiting for orders (it stays in dock only
while raiders are within 2 hexes). Each is a unit of its own and **never joins a fleet by itself**, nor do
fleets passing by: to put one under escort, use **Join...** on its card (then click the fleet), or
Shift-click the fleet. **Detach** takes it out again. Warships do still join the warfleet in orbit where they
are built, and warfleets that meet become one.

**Fleet names.** A warfleet has a name of its own (each species has its list) and keeps it whatever joins or
leaves; when a fleet splits, the name goes with the warships and a second warfleet gets a new one. A lone
civilian ship goes by its own name ("Constructor 2").

Constructors and Colony Ships move like any fleet: clicking
a world just flies them there. Nothing happens until you say so: the selected ship's card (right) has a
button per job it can do where it stands or at the world next to it (**Build Mining Base**, **Build Outpost**, **Found colony**;
hotkeys **B** builds the first, **F** founds). While working, the ship sits in the system; when the job
is done it takes off again as a unit awaiting orders, so it can't be forgotten. **Send to...** gives a
standing order instead: click a world anywhere and the ship flies there over as many turns as it takes
and gets to work on arrival (a dotted course line shows where it's headed; moving it by hand cancels).

**Automation.** Hand routine work to the AI from the selection card: **Automate** a Constructor or
Colony Ship and it picks its own jobs and flies to them every turn (finishing one, it moves on to the
next); **Auto-explore** sends a fleet to the nearest uncharted space (in a system: the nearest
unsurveyed body), steering clear of fights it can't win; a colony's **Governor** queues its next build
whenever it is idle. Automated units act at the start of your turn and drop out of "Next Fleet" and the
attention list; switch them back from the same card.

**Moving far.** Click anywhere on the map, not just within this turn's moves: hovering says how many
turns it is, and the fleet sets course (dotted line), flies as far as it can now and carries on by itself
at the start of each turn (its card has **Cancel course**). **Tab** / **Next** step through everything
waiting for you: fleets with moves and no orders, then colonies building nothing; **C** cycles through
your colonies. Colonies open a new building slot for every 2 population (up to what the world can hold):
the log and a "+1 pop · room to build" tag tell you when one does. The **Governor** switch is in each
colony's Production panel (and on its card).

**Space does the next thing.** Like Civ: while any fleet waits for orders or a colony builds nothing,
**Space** takes you to the next one (an idle colony's screen opens; Space there ends the turn, Tab goes to
the next idle colony); when nothing is waiting, Space ends the turn. The main turn button in the top bar
does the same and shows where you are: **Fleet needs orders (n)** (hollow, blue), **Choose production (n)**
(hollow, amber), then a lit, pulsing **End Turn**. **Shift+Space** or the small End Turn beside it always
end the turn. Once the selected fleet is done for the turn (out of moves, sent on a course, skipped or put
on hold) the next waiting fleet is selected for you. **Z** skips a fleet for this turn; **Hold** (on its
card) parks it on guard duty until you release it.

**Production queues.** A colony's screen has a **Production** queue and a build menu of tiles (Buildings /
Ships / Wonders). Click a tile to queue it; **Shift-click** queues five (a batch), **Ctrl/Cmd-click** a
standing order that repeats for good. Orders behind the current build are paid when they start, so a long
queue doesn't tie up your treasury; one that can't be paid yet waits (the queue says what for). Each row can
be moved up, set to repeat or removed; the current build can be cancelled (all of it back before any work
went in, half after).

**Rush building.** Short of time, not of money? **Rush** next to the current build (also in the empire
panel's list of colonies) pays credits to have it finished at the start of your next turn. It costs twice what
the item is worth for the share of the work it skips, so the price falls as the work goes on. Wonders can't be
rushed, nor can anything in a blockaded system. Rivals with full treasuries rush too.

**Stacks.** Warships of the same class in a fleet form one **stack** (Heroes-style): eight Interceptors are
one entry, "8× Interceptor", taking one slot of a fleet's six and one turn in battle. A stack hits with the
combined weight of its ships, its shields are pooled, and damage chews through the hull of the top ship
first, then the next; the attack preview says how many ships a shot would destroy, and the battle board
shows a ×N badge on each stack. Detaching from a stack can split it (half, or one ship at a time).
Civilian ships never stack.

**Screening.** Escorts (corvettes, frigates) cover every ship within 2 hexes of them, themselves
included. When strike craft attack a covered ship, each covering escort fires point defence at them
first (its flak if it has some, at a little over half strength), once per round per escort; ships
shot down on the way in don't fire, and a wing shot down entirely never lands its attack. So park
escorts next to your capital ships, and send a cheap wing in first to draw the flak before the
bombers go in. While a strike craft acts, the area the enemy's escorts cover is outlined in red on the board
(with a red ring on each escort that still has its point defence this round), every ship it would
be screened from attacking carries a red shield badge ("PD", or the number of escorts covering it), the target card says so, and the
attack preview shows the point defence you would fly into. The AI weighs it.

**Damage rolls.** Every weapon rolls its damage in a range of its own, with the same average as
before but a different character: strike craft guns (Pulse Lasers 7–17) and bomber torpedoes (16–38)
are swingy, capital ship railguns and spinal lances are steady. A stack rolls for each ship (up to ten,
then scales), so a big stack lands close to the average while a lone ship can hit hard or glance off.
Hits near the top of the range show **Solid hit** (with a jolt of the camera), near the bottom
**glancing**. Attack previews give the worst-to-best range: "−6–102 hull, 0–1 of 4 ships lost",
"may be destroyed"; ability tooltips give the range and whether the weapon is steady or swingy.

**Selecting and merging.** Clicking another of your fleets selects it; **Shift-click** a fleet within
reach to merge into it. The right-hand card shows the selection at a glance: moves and sensors, the
commander, one row per ship (class chip, hull bar) or per body (development, deposits); details are in
the tooltips. On the system map only colonies (and enemy bases) carry full banners; mines, research
stations and outposts show a small icon tag, with names when you hover or zoom in.

### Living space

Space is a coloured map worth reading, not a backdrop.

- **Regions.** Every star system is filled with its own mix: violet nebulae (research), ember nebulae and
  rubble (alloys), verdant blooms (growth), ice fields (volatiles), crystal reefs (rare elements), sunlit
  reaches near the star (credits), ion storms. Point at a hex to see what it gives.
- **People work hexes.** Each colony works as many of the hexes within 2 of it as it has people, best
  first. Little lights run between a colony and the hexes it works. Click a colony of yours to see its
  hexes; **Y** shows the yields of everything you've explored.
- **Wonders of space.** One in every system, eleven kinds: a black hole, a pulsar, a leviathan's bones, a
  shattered world... The first empire to find one gets a prize, and whoever settles within 2 hexes
  keeps its bonus. Nobody can build there or fly through it.
- **Unknown worlds.** You start knowing your own world and little else. Planets, belts and moons are
  found by flying there.
- **Space stations.** A Colony Ship can settle a world, or found a **space station** on any open hex, at
  least 3 hexes from another colony. Select one and the map shows where it would thrive: gold is superb,
  green rich, blue good. Point at a hex to see what 5 people would bring in. **F** founds it where
  the ship stands; **Send to...** and a click flies there and founds it. A station grows new wheels,
  gardens and solar wings as its people multiply.
- **Modules.** A colony or station builds **modules** on the hexes round it (the **Modules** tab): Sun
  Farm, Ore Works, Observatory, Garden Ring, Ice Harvester, Resonator, Trade Spindle and Bastion. You
  pick the hex, and the neighbours decide the yield: a Sun Farm wants sunlight on every side, an
  Observatory a wonder next door, a Trade Spindle other modules. One of each kind per colony, and one
  more module for every 2 people.

### Renown and legacies

Everything people will talk about earns **renown**: wonders found, homes founded, battles won, breakthroughs,
dens cleared. The star beside the turn number fills up, and at every level you pick **one of three legacy
cards** to keep: common, rare or epic, some for good (more credits, faster fleets, room for another module in
every colony), some at once (a free ship, a finished technology, a golden decade). The three are fixed by the
game's seed, so loading a save doesn't change them. **L** opens your legacies and what you are famous for;
"Decide later" keeps the choice in the list at the top left. The other powers earn and pick legacies too.

**Coming up**, along the bottom of the map, shows a picture of everything that finishes, grows or arrives in
the next few turns, soonest first; click one to go there. What finishes slides in as a card at the lower right.
Beyond five colonies, running the empire costs some credits a turn.

### Incoming!

From about turn 20 the raiders stop pecking and send **warbands**: named warlords with a target, one of your
worlds, sighted six turns before they arrive.

- **The clock.** A red panel under the system tabs counts down, with what is known of their ships, and their
  strength against yours. On the map a reticle closes on the world and chevrons show where they will come out.
- **Know them.** At first only their rough number is known. **Scan** (credits) shows their classes and strength,
  then every ship; an Observatory in the system, Gate Monitoring and the last turn before they arrive each help.
- **Stand together.** Fleets next to a world, or next to another fleet, join its defence: yours, your allies'
  and those sent to help. Gather them within one hex of the target.
- **Call friends.** Allies, trade partners and powers who like you well enough send a fleet that flies straight
  there. When raiders go for a friend of yours, the list at the top left asks for your help in turn.
- **Privateers.** Hired guns, about half as strong as the warband, who fight for you and leave when it is over.
- **How it ends.** Break the warband and there is a bounty and renown. If it gets through, it sacks the world:
  credits gone, and its modules dark for five turns. Left alone for six turns, it goes home.
- **Dens.** Every den the raiders still hold makes the next warband stronger. With no den left, there are none.
- **Salvage.** Whoever wins a battle in space recovers part of what the wrecks cost to build, and sometimes a
  piece of gear.

The other powers have warbands coming for them too.

### Delves

Every star system hides one **old place to go into**: the Drowned Ark, the Hollow Moon, the Singing Vault, the
Quiet Hive or the Tomb of Engines, marked by a shaft of light. Fly a warfleet onto it and go down.

- **Two doors.** Every chamber has a careful one and a bold one. You see what lies behind each, and the risk.
- **It isn't yours yet.** What you find is carried, not banked. **Take it and leave** makes it yours and closes
  the place for good. One bad door and you lose all of it, with your ships hurt, and sometimes followed.
- **The last door** holds a **relic**. There are ten, each one of a kind and lasting for the whole game: if another
  power brings one up first, it is theirs. **L** shows yours beside your legacies.
- **Better odds.** An experienced commander makes every door safer (2% a level, up to 10%); so do the Deep Divers
  legacy and the Old Key.
- The outcome behind each door is fixed by the game's seed, so loading a save doesn't change it. Keys: **1** and
  **2** for the doors, **3** to leave.

### Your home system

Every system of the sector is a full star system map, generated from the seed. Yours is where the game
starts.

- **The system.** The sun blazes in the middle (impassable, ringed by a corona that costs 3 moves).
  Around it, on circular orbits: two inner rocky worlds, your **homeworld** (a colony of 3 with a
  shipyard and a defense platform) and its moon, one or two marginal worlds (desert or arctic) for a
  Colony Ship, an **asteroid belt** (an arc of slow terrain with two or three big belt bodies to mine),
  one or two **gas giants** with ice moons, and a dwarf planet in the cold outer dark. Your species
  names it: humans live on Terra round Sol (Sol I, Sol II, Sol V a, Sol Belt B, ...).
- **Every body is claimed on its own**, like a Civ tile: fly a Constructor to it (a mining base on
  rocks and belts, a research station on ice and gas giants, a refinery on a gas giant, or a plain
  outpost), or a Colony Ship to a habitable world. Each claimed body has its own orbital battery and
  its owner's banner. Click a body you hold (or a ship parked on one, then **S**) to open it: a close-up
  of that one world with your ships in orbit and its build options.
- **Survey.** A body's traits (rich deposits, ruins, subsurface ocean, ...) and strategic deposits stay hidden
  until one of your ships has been at or next to it ("Deposits: ?"). Only your homeworld and the sun are
  charted; everything else is out in the dark until you fly there.
- **Strategic resources** (see below): volatiles lie close to home, rare elements a little farther out, and
  exotic matter in exactly one place, out in the contested dark next to a hostile base. Hyperdrive burns 16
  exotic matter and 30 volatiles, so you have to get out there, hold it and extract it.
- **Hostiles.** The **Free Colonies Front** (human separatists) hold a fortified base on an outer moon and
  the **Vrask Scavengers** (alien salvagers) raid through the jump gate from a lair in a neighbouring system. Both send small raider packs that
  plunder your outposts (credits stolen, a development wrecked) for as long as their bases stand. Storm a
  base to take it and its loot. They never negotiate.
- **Finds.** Eight to ten things to fly out to: derelict probes, comets, rogue asteroids, an old station, a
  dead hulk, a ghost ship, a distress beacon (sometimes bait for an ambush), a pulsing egg cluster and an
  ancient satellite (both ask you what to do: study it, destroy it, strip it for parts...); a derelict
  station on an outer moon (and sometimes a wreck field) are squad missions for a commanded fleet.
- **The Wardens.** Containing exotic matter wakes the jump points' guardians: sentinel fleets come through
  and head for your worlds. Beat them twice and their cores put the Hyperdrive team far ahead.
- **Orbital structures.** Around any body you hold, a Constructor can add one orbital structure beside its
  development: a **Solar Array** (+2 credits), an **Orbital Lab** (+2 research), a **Defense Satellite**
  (another gun) or, over a Mining Base, an **Ore Processor** (+2 alloys).
- **The gate.** Research **Hyperdrive** (the final era of the tech tree: era gates still apply; it needs Exotic
  Physics) to use the **jump gate** at the edge of the map. It completes only with its exotic matter and
  volatiles in store (until then the research waits at 100%, and the research chip says what's missing).
- **Battles happen where the ships are.** The battle map is the local area round the fight, blown up:
  the worlds there become planet discs (impassable, they block line of sight), the sun's side is a wall of
  glare, the belt a band of asteroids and debris; you enter from the side you attacked from.

- **Story.** The early game unfolds in milestones (first survey, first contact with each hostile, the exotic matter
  find, ...) that bring events and three more squad missions: an **ice cave** under a frozen moon, a separatist
  **listening post**, and the Vrask **scavenger nest**. Separatist militia and officers, Vrask drones, warriors
  and broodmothers, and dormant precursor sentinels fight in them. The separatists are led by Marshal Idris
  Kane, the Vrask by Skraa-Vel the Gnawer.

Controls are the galaxy controls below; on this map **S** opens the body your selected ship is at.

**Ship classes.** Warships come in three roles that counter each other like rock-paper-scissors:
**strike craft** (interceptors, bombers) tear into **capital ships** (destroyers, cruisers, battleships),
which crush **escorts** (corvettes, frigates, ion frigates), whose flak shreds strike craft. At equal cost the
counter wins nearly every time, so a mixed fleet is safest. Specialists bend the rules: bombers torpedo
stations, ion frigates scramble shields and systems. Build lists, the battle HUD and attack previews show each
ship's role and what it is strong and weak against; the AI reads your fleets and builds the counter. Squads,
heroes and drones have no class and are unaffected. Tables live in `data/tactical/roles.json`
(`tools/simulate_battles.gd -- --matrix` prints the equal-cost win matrix).

**Species.** Pick who you play on the New Campaign screen. All are humanoid; the differences
are deliberately subtle:

| Species | Empire | Bonus | Ships | Squad ability |
| --- | --- | --- | --- | --- |
| Human | Terran Alliance | +10% credits, +1 sensor range | standard; gunmetal naval ships: long spines, engine blocks, rotating rings | Mark Target (enemy takes +25% damage) |
| Vel'tari | Vel'tari Concord | +20% research | +15% shields; pearl blades and crescents, crystal veins | Mind Ward (you and adjacent allies: shields and -25% damage) |
| Kesh | Kesh Dominion | +15% alloys | +10% damage; bronze birds of prey, crimson armour, weapon pods | Blood Oath (heal and +20% damage) |
| Sorn | Sorn Directorate | +1 fleet speed | 8% less damage; slate monoliths in level rings, teal light | Shadow Veil (-50% damage for a turn) |

Each species also has its own names (`names` in `data/strategic/species.json`): your home
system, starting fleets, ships and heroes are renamed to match the species you pick, and the AI
power that would have had your species gets the human names instead.

**Other powers.** The raiders are **barbarians**: their dens launch new raider fleets every few
turns; they plunder systems (stealing credits and wrecking a building) rather than holding
them, never negotiate and can't win, and clearing a den pays loot. The Free Traders are a
**minor power**: they stay near home and don't compete for victory, and pay trade income
(+3 credits at opinion 30, +6 at 60) to empires at peace with them. Only the major powers win.

**Every game is different:** the seed scatters one-time **discoveries** across the sector
(derelict hulks to salvage, strange signals, smugglers' caches, escape pods). Fly a fleet in to
find out what's there: resources, research, a free ship, star charts, an item, or now and then
a trap. Bodies in unclaimed systems may roll **traits** (rich deposits, ancient ruins, rare
gases, vast continents, subsurface ocean, hostile biosphere) that pay once you develop them.

**Strategic resources.** Besides credits, alloys and research there are three strategic resources, found
only in certain places, so different worlds have different advantages. They are stockpiled like alloys
(top bar chips with diamond pips appear once you have or produce some; the tooltip says where they come
from and what they're for) and spent by costs:

| Resource | Found on | Extracted by | Needed for |
| --- | --- | --- | --- |
| **Volatiles** (ice, helium-3) | ice moons, gas giants, arctic and ocean worlds, icy asteroids | Gas Refinery, the new **Ice Mine**, a Mining Base on an icy asteroid, a colony on its own world | Colony Ships, Hydroponic Farms, Orbital Habitats, the Galactic Exchange, Hyperdrive fuel |
| **Rare Elements** | volcanic worlds, asteroid belts, some barren rocks and deserts | Mining Base (or a colony on its own world) | Destroyers, Cruisers, Defense Platforms, Planetary Shields, the Stellar Forge, Fleet Command Nexus, Ascension Gate |
| **Exotic Matter** | very rare: anomalous moons and rocks, deep belt pockets | **Exotic Containment** (needs the Exotic Physics tech; may be built over another development); without a deposit in reach, a **Particle Collider** on a colony (Exotic Physics; 240 credits, 140 alloys) makes +1 a turn | Hyperdrive, the Ascension Gate |

Every body has 0-2 **deposits** with a richness of 1-3 (shown as pips: "◆ Rare Elements ●●○"), rolled by body
type. A development that extracts a deposit yields its richness per turn on top of its normal yield (a
Mining Base on rare elements x2: +4 alloys and +2 rare elements). A body's view lists its deposits, what taps
them or would, and the Constructor's buttons say what each development would extract there; by default a
Constructor builds the extractor that taps the body's best deposit (its one-click order too). On the system map, surveyed
bodies carry small diamonds in the resource colours (filled when tapped). Can't-afford reasons name the
missing resource ("Not enough rare elements (8 needed, 3 in store)"). In the galaxy-scale campaigns strategic
costs are halved (`"strategic_cost_mul": 0.5`) and every power's home system has a modest starter deposit.

**Star systems.** The map's systems each have a star and a few bodies: habitable worlds
(terran, ocean, desert, arctic), rocks (barren, volcanic), asteroid belts, gas giants and ice
moons. **Flying a fleet into an empty system claims nothing.** A system becomes yours when a
**Colony Ship** founds a colony on one of its habitable worlds, or when a **Constructor** finishes a
development there (the system becomes an **outpost**). Undeveloped bodies produce nothing, so a system
with a habitable world and rich rocks is worth fighting over.

*The system map.* Click your system (or select a fleet or system and press **S**) to open it: a big
3D view of the star and its bodies. Click a body to select it (or `Tab` / arrow keys / `1`-`9`); the
side panel shows its type, traits, buildings and yield, and what your ships can do there. Your
civilian ships are drawn beside the bodies they are at (a hex for a Colony Ship, a diamond for a
Constructor, with a progress arc while they work). Your civilian ships fly between the bodies as you give orders; each system has a **jump gate**:
ships arrive through it, wait beside it, and fly out through it when they join a fleet in orbit.

- **Colony Ship** (a colony of 2+ pop builds it and gives up 1 pop): *Found a colony here* (`F`) on an
  unclaimed or your own habitable world. The ship is used up; the colony starts at 1 pop and, if the
  system was unclaimed, claims it. A habitable world can only be settled this way.
- **Constructor** (any colony builds it): builds **mining bases** (rocks, belts), **research stations**
  (ice, gas, barren rocks), **gas refineries** and cheap **outposts** on a body in a system you own or
  an unclaimed one (which it claims when it finishes). It works for the building's build time, keeps
  its place and takes another job when done. A real development may replace an outpost.
- **Colony buildings** (shipyard, trade hub, academy, defenses...) and **megaprojects** stay in the
  system's one-at-a-time build queue, along with ships: civilian ships need a colony, warships a
  shipyard. A new civilian ship appears on the map beside the world.
- **Civilian fleets are unarmed.** Enemy warships entering a hex with an unescorted civilian fleet destroy
  it without a battle; an enemy fleet is a wall to them. Put them in a warfleet to escort them (they
  fight as weak ships) or keep them behind your lines.

*Conquest.* Moving warships into a system of someone you are at war with **always starts a battle**:
every claimed system fields its defense platforms plus a **base garrison** of orbital batteries (one,
plus one per 4 population of its colonies, at most three). Win it and: an **outpost** (no colony), or a
raider den, is yours at once; a **colony** needs a **Troop Transport** in the winning fleet (it lands and
is used up, the system changes hands and loses a quarter of its people). Without troops your fleet
**blockades** the system for as long as it stays: no production, no growth, repairs and the build queue
paused; a Transport that arrives later (join the blockading fleet) takes it. If the fleet leaves, the
blockade lifts and the garrison is back. Raiders still plunder rather than hold systems (and a colony
stays with its owner).

Friendly fleets in your systems repair 25% hull per turn. Nebulae and asteroid fields cost 2 moves, ion storms
3, and rifts are impassable walls; battles in open terrain are fought on matching battle maps. A battle at a star system (an assault on its defenses, or two fleets meeting
in its hex) is fought **inside the system**: the star blazes beyond the far edge, worlds and moons
are impassable discs that block line of sight (one hex, three for gas giants and the largest worlds;
gas giants carry a broken ring of debris), belts are drifting bands of rock (impassable) and rubble (2 AP, half
cover). The attacker enters from the open west side; a defender that owns a colony deploys in a
crescent around it, with its defense platforms. The layout is fixed per system. In the 3D view
the bodies are real planet spheres (colonies glow with city lights) lit by their star.

Empire (E): four tabs. **Systems** (every system's output, population and growth, upkeep, active
effects, wonders), **Research** (the tech tree by era; points flow into the tech you pick),
**Diplomacy** and **Victory** (how close every major power is to each way of winning).
Diplomacy: The Free Traders start at peace with you and at war with
the raiders. At peace you can't attack each other or take each other's systems. Propose peace,
declare war or send gifts in the Diplomacy tab. The raiders never negotiate. The war ends when
nobody left is at war (the highest score wins) or when one faction stands alone.

**Leaders and diplomacy screens.** Every power has a face. When one of your fleets or systems
first comes into view of another power (or theirs of yours) you meet their leader on a
Civ-style diplomacy screen: a 3D bust (Terran admiral, Vel'tari archon with crystalline
brow, Kesh warlord with braids and heavy brow, Sorn director with a smooth cranial crest, the
raider warlord, the traders' factor) who speaks in their own voice, typewriter style, while their
mouth moves and their mood shifts. The same screen opens when an AI **declares war** on you, when
it **offers you peace** (accept or refuse; a losing or war-weary AI offers, and a refused offer
is not repeated for 8 turns) and from the **Contact** button on each faction in the Empire >
Diplomacy tab, where you can propose peace, send a gift or declare war and hear the answer.
Raiders only taunt. Leaders live in `data/strategic/leaders.json`; screens are skipped in
autoplay.

**Population and growth.** A colony starts at 1 population and grows toward a cap set by its world
(terran and ocean 8, desert 6, arctic 5, plus traits, buildings and techs: Colonial Medicine,
Arcology Planning, Genetic Uplift, Orbital Habitats and the Orbital Habitat building). New people
take several turns each and come slower as the colony fills (Hydroponics, Hydroponic Farms and
Genetic Uplift speed it up). Every extra pop adds credits, research and alloys, and buildings like the
Research Academy and Commerce Exchange scale with it. The system view shows a colony's population,
its growth and the turns to the next pop. Conquest costs a quarter of a colony's people and raiders'
plunder costs one.

**Upkeep.** Every ship costs credits each turn (interceptor 1, frigate 2, destroyer 3, cruiser 4).
Your colonies carry some of it for free (3, plus 2 per colony), and the top bar and Systems tab show
what you actually pay. If upkeep drives the treasury below zero you have a **budget crisis**:
colonies stop growing, fleets stop repairing and every ship loses 5% hull each turn until you are
back in the black. Logistics Corps cuts upkeep by 20%.

**Tech eras.** Frontier (11 techs), Expansion (14, opens after 5 Frontier techs, costs x1.6) and
Ascendant (7, opens after 6 Expansion techs, costs x2.5). New buildings: Research Academy, Commerce
Exchange, Hydroponic Farms, Orbital Habitat, Sensor Array, Planetary Shield (a tougher defense than the
platform) and Fleet Academy (commanders earn XP every turn). Capital Ships unlocks the **Cruiser**.

**Megaprojects.** Expensive, multi-turn wonders built in a system with a colony (the system's build
slot is busy meanwhile): the **Stellar Forge** (alloys), **Grand Archive** (research), **Fleet Command
Nexus** (fleet speed, repair, commander XP), **Galactic Exchange** (credits, trade and diplomacy; only
one in the whole galaxy) and the **Ascension Gate**. You can have one of each (except the Exchange).
Wonders count towards score, announce themselves to everyone, and pass to whoever captures the system.

**Ways to win.** *Conquest*: be the last major power (or finish the scenario's objective). *Science*:
research Ascension Theory and complete the Ascension Gate: everyone is told when it is begun, so
rivals can stop you by taking the system. *Score*: when the turn limit arrives the highest score wins.
The new game has no score win and treaties alone don't end it. A scenario can set an objective instead
(`"victory": {"eliminate": faction}`); AI warfleets hunt its quarry anywhere they can see it.

**Galactic events.** Every few turns each major power may be offered an event (a solar flare, a refugee
convoy, an outbreak, a market boom, a derelict signal, a mining strike, ...) with two or three choices
that cost resources, gamble on a chance, or change population, research, opinions, buildings, fleets,
or give a temporary modifier, a free ship or hero. The AI picks by scoring each choice.

Heroes: a hero commanding a fleet gives its ships a doctrine bonus in battle (Vanguard: -10%
damage taken, Marksman: +10% damage, Technician: shield regeneration) and earns XP. To pick
up a hero waiting at a planet, bring a fleet there and assign them in the Heroes panel.
Anomalies (purple **?**): end a move on one with a commanded fleet to get a mission briefing.
Launch it, auto-resolve it, or leave it for later. The hero is away for a couple of turns
afterwards, and the fleet loses its doctrine bonus meanwhile.

### Battle controls

| Input | Action |
| --- | --- |
| Click a blue hex | Move (costs AP; nebula hexes cost 2) |
| `1`–`4` or ability tile | Select ability, then click a red hex |
| `Tab` / `Shift+Tab` | Aim: the first usable ability at the nearest target, then cycle targets |
| `Space` / `Enter` | Fire at the aimed target while targeting; otherwise end turn (`Shift+Space` always ends it) |
| Right-click / `Esc` | Cancel targeting (`Esc` otherwise opens the menu: settings, let the AI finish, quit) |
| `L` | Open / close the full combat log (the last few events always show over the map) |
| `A` | Toggle autoplay |
| `R` | Restart (standalone battles only) |
| `V` | Switch between the 2.5D (3D) and top-down (2D) battle view |
| Mouse wheel / `Q` `E` / right-drag / arrows / middle-drag | 3D view: zoom / rotate / rotate and tilt / pan / pan |

Ships fly their moves as one smooth curve (swinging onto course, banking through turns, climbing
out and settling), strike craft make strafing runs, escorts turn broadside and capital ships fire
their spinal guns. Hover over targets to see the expected damage before you commit: a tip by the cursor gives shields and
hull lost, ships destroyed in a stack, class counters and cover. The bottom bar shows the acting unit
(AP as pips) on the left, its abilities as tiles in the middle, and the unit under the mouse (or under a
hovered turn-order chip) on the right. In missions, the green ★
marks the objective, yellow **?** marks something to investigate, and enemies stay hidden
(and mostly asleep) until your squad can see them.

Squad missions play like XCOM with story beats like a tabletop RPG:
- **Different every time.** A mission can happen in several places: its own hand-made map, or one drawn
  for this game (corridor ships, blocks of rooms, ring stations around a sealed core, container holds,
  caverns, burrows, pillared halls, wreck yards, bunkers, crossroads), in different light and materials.
  The guards, story beats and goal move with it. A place stays the same place if you come back to it.
- **Cover is directional.** Walls next to you are full cover (-50% damage) and crates half
  cover (-30%) against attacks from that side; get hit from an open side while hugging cover
  and you're **flanked** (+25%). Hovering a move shows the cover you'd have against each
  visible enemy; the attack preview shows the target's. Grenades and other area attacks ignore
  cover.
- **Hand to hand.** Everyone close to an enemy can fight: marines carry a **Combat Knife** and
  raiders a **Vibro-Blade** (2 AP, adjacent only), the infected tear with **Rending Claws**, and
  heroes have a signature move (Vanguard **Shield Bash** staggers, Technician **Stun Baton**,
  Marksman a knife). Melee **ignores cover**, so it is how you dig out someone behind a wall; the
  attacker visibly lunges in. Raiders and the infected like to rush you.
- **Explosives.** Red **fuel drums** (and the depot's big **fuel tanks**) give cover, but any gun or blast
  can set them off: everyone within 1 hex (2 for a tank) takes heavy damage that cover doesn't stop, and other
  explosives in the blast go up too. Aim at a drum like at an enemy; the preview shows who the blast would hit.
  The enemy knows this trick as well.
- **Cover at a glance.** While you pick a move, every hex you can reach is tinted: **green** for full cover,
  **amber** for half cover, against every enemy you can see (one clear shot means no cover).
- **Sabotage.** The **Separatist Fuel Depot** mission (some systems have one): blow its three
  fuel tanks, or take out the garrison.
- **Overwatch** (1 AP, ends your turn): the first enemy that moves within range and sight
  takes a reaction shot (75% damage). Raiders use it too.
- **Skill checks.** Some story choices test Combat, Tech or Command. The button shows the odds,
  from your squad's best aptitude (hero class + level; marines have a little Combat and Tech);
  failure has its own consequences. Bring the right hero for the job.
- **Loot.** Each mission hides a couple of random supply lockers (gold **$**): credits, parts,
  research data, gear or raider intel. Completing a mission also rolls a bonus. Intel charts
  the systems around enemy planets on the galaxy map.


### Graphics quality

On desktop the game runs on Godot's **Forward+** renderer (Metal on Apple Silicon) with a high-quality
look: on the **galaxy map**, a starfield sky, uncharted space under dark, drifting cloud banks, what fills
each stretch of space as a quiet wash of colour under the hexes (so ships, worlds and borders stand out), and
stars with churning surfaces that light their worlds; the **system view** is lit by its star (worlds get a real night side);
**battles** get the sky, soft shadows and ambient occlusion. **Settings > Graphics** switches to the
classic look. The web build uses the Compatibility renderer and always has the classic look.

**Running slowly?** **F3** shows the frame rate, how long scripts and drawing take, and the size 3D is drawn
at. **Settings > 3D detail** decides that size: *Balanced* (the default) draws the 3D scene at about 1920x1200
at most and scales it up, which matters on Retina screens (menus and text stay sharp), and stops at 60 frames
a second; *Fastest* goes lower; *Sharpest* uses every pixel and adds the sun's shadows. Playing from the
Godot editor is a debug build: scripts run roughly 1.5 times slower than in an exported one (see
[Builds and exports](#builds-and-exports)).

### Graphics showcase (proof of concept)

Main menu > **Graphics showcase** plays one practice battle two ways, to judge how far the look can go:

- **Artist ships**: textured, artist-made models (the CC0 *Ultimate Spaceships* pack by
  [Quaternius](https://quaternius.com), see `assets/ships/quaternius/CREDITS.md`) instead of the
  game's procedural ones.
- **High-quality battle look** on Godot's **Forward+** renderer (Metal on Apple Silicon, Vulkan or
  D3D12 elsewhere): a real space sky that also lights and reflects off the hulls, soft shadows,
  ambient occlusion, HDR bloom and a little volumetric dust. **Settings > Battle graphics** switches
  between it and the classic look mid-battle.

The game normally runs on the Compatibility renderer (so the web build matches the desktop one), and
Godot picks its renderer at startup, so on desktop the showcase buttons restart the game in Forward+
(command line: `--rendering-method forward_plus -- --showcase=showcase_hq`). In battle, Esc > Back to
the main menu returns. Press **F3** anywhere for a frame-rate readout.

## Art and credits

- UI font: **Exo 2** by Natanael Gama (SIL Open Font License 1.1, `assets/fonts/exo2/OFL.txt`).
- Ships, lasers, meteors, effect sprites, the Kenvector fonts and sound effects:
  **Kenney** "Space Shooter Redux" (CC0, `assets/kenney_space_shooter/`, see its README/LICENSE).
- Planets (2D and 3D), atmospheres, the fog of unexplored space and the space backdrop are
  procedural shaders (`src/presentation/shaders/`).
- 3D models are procedural: each is a recipe of parts (bevelled hulls, boxes, cylinders, cones,
  spheres, rocks, swept tubes and blades, rings and crescents) in `data/models/models.json`, built
  at load time by `src/presentation/models/model_factory.gd`. Units pick one with `visual.model`;
  every species flies its own design of each ship class (`frigate_kesh`, ...) and raiders fly
  salvaged ones; the `accent` material takes the team color. In 3D battles small warships fly as
  squadrons (interceptors 5, frigates 3, destroyers 2; fewer craft as the hull drops, like a
  Heroes stack) and cruisers and stations as one big ship. Engine parts get team-tinted exhaust plumes automatically;
  `light_red` / `light_green` / `beacon` parts blink and `stripe` parts glow. A model can name a `base` whose parts come first: the
  trooper, hero and boarder all build on `humanoid`. Add or reshape a model by editing JSON.
- The UI theme is built in code (`src/presentation/shared/game_theme.gd`); colors live in `palette.gd`.
- Ship sprites are set per unit in JSON (`visual.sprite`, with `{team}` replaced by the team's
  color variant). Battle maps can set `backdrop` colors and `floor: "deck"` for interiors; deck
  maps can set a `mood` (lamp, accent and haze colours, colour grade, emergency lights, fires,
  grime, cover theme, and what walls, floor and surroundings are made of: hull, lab, wreck, ruin,
  rock, ice, resin, dust) for the Forward+ look (see docs/architecture.md, "Station decks").
  Body types set `surface` colors for the planet shader.

## Tests and tools (headless, no editor needed)

```bash
# one-time: build Godot's class cache (also done automatically by opening the editor)
godot --headless --path . --import

# unit + integration tests (exit code 1 on failure)
godot --headless --path . -s res://tests/run_tests.gd

# balance: auto-resolve a battle scenario N times
godot --headless --path . -s res://tools/simulate_battles.gd -- --scenario=first_skirmish --runs=200

# balance: play whole campaigns AI-vs-AI
godot --headless --path . -s res://tools/simulate_campaign.gd -- --campaign=the_drift --runs=50
godot --headless --path . -s res://tools/simulate_campaign.gd -- --campaign=solar_age --runs=12 --verbose

# smoke tests of the real screens (AI on all sides)
godot --headless --path . -s res://tools/smoke_battle_screen.gd
godot --headless --path . -s res://tools/smoke_campaign.gd
godot --headless --path . -s res://tools/smoke_campaign.gd -- --campaign=solar_age

# a clumsy player: random mouse moves, clicks, keys and buttons (overwrites your autosave and quicksave)
godot --headless --path . -s res://tools/smoke_player.gd -- --seed=1 --seconds=60
```

On macOS the binary is `/Applications/Godot.app/Contents/MacOS/Godot`; alias it to `godot`.
CI runs the tests, the smoke tests and the random player on every push (`.github/workflows/tests.yml`).

## Adding content (no code)

- **New ship:** add `data/tactical/units/<id>.json` (including `strategic.speed` / `sensor`). A civilian
  ship adds `"civilian": true` and a `role` (`colony`, `constructor` or `transport`) to `strategic`;
  `min_pop` / `pop_cost` make a colony give up people for it. The base garrison unit is named in
  `data/empire/economy.json` (`garrison`).
- **New ability:** add `data/tactical/abilities/<id>.json`, composing existing effect types
  (`damage`, `heal`, `apply_status`), then list it on a unit.
- **New status:** `data/tactical/statuses/<id>.json` with `modifiers`, `flags` and/or `on_turn_start` effects.
- **New battle map:** `data/tactical/maps/<id>.json`, with `deployment.west`/`east` if galaxy battles use it.
  (Battles at star systems ignore these and use a generated system map, see `SystemBattleMap`.)
- **System-scale campaign:** a campaign with `"system_generate"` (see `solar_age.json`) is generated by
  `SystemLayout` as one star system: orbits (`radius` in hexes from the star, `type`, `moons`, `chance`,
  belts with `arc` and `belt_bodies`), dens, jump points, discoveries, fleets, civilians, heroes and
  missions. `"survey": true` hides traits until surveyed; `"victory": {"tech": id}` wins by research;
  `"research_cost_mul"` scales the shared tech tree for the campaign. A tech with `"scale": "system"`
  only exists in such campaigns.
- **New campaign:** `data/strategic/campaigns/<id>.json` (map, factions, planets, fleets). `"start":
  "colony_ship"` (with `"start_ships"`) makes generated major powers begin unclaimed with settlers instead of
  owning their homes; systems can list `"civilians"` to start with ships deployed.
- **Galaxy terrain, stars, bodies:** `data/strategic/terrain.json`, `star_types.json`,
  `body_types.json` (category, size, colony slots, bonus yields, strategic `deposits` tables, shader colours),
  `planet_traits.json`. Strategic resources: `kind: "strategic"` in `data/empire/resources.json`; any `cost` may
  name them, buildings `extracts` them (`needs_deposit`, `replaces`), techs may have `cost_resources`, campaign
  bodies may list `deposits` and a campaign `strategic_cost_mul`.
- **Warbands:** campaign flags `"warbands"`, `"battle_support"` and `"salvage"`; `data/strategic/warbands.json` holds the
  timing, strength, ship tables by turn, prices, bounty and the warlords' names. The share salvaged is in
  `economy.json` "salvage".
- **Delves:** a campaign with `"delves": true`; `data/strategic/delves.json` holds the odds, what a door can hide
  (`themes`: `gives` a resource, `ship`, `item` or `intel`), the sites (five chamber names and lines each, the last one
  the heart) and the relics (`effects`: lasting, the same kinds techs have). A site is placed through a discovery kind
  with `"delve": "<site>"` and a system's `"delves"` entry.
- **Renown:** a campaign with `"renown": true`; `data/empire/renown.json` holds the points per deed (event
  type), the level curve, the rarities and the legacy cards (`effects`: lasting, the same kinds techs have;
  `now`: at once, the kinds galactic events have plus `research_done`, `chart_home`, `hero_xp`, `random_item`;
  `times`: how often one can be taken; `scale`: growth of its numbers per level).
- **Living space:** a campaign with `"living_space": true`. Regions are terrain with `yields`, a `style` and
  colours in `terrain.json`; bodies have `hex_yields`; wonders are `data/strategic/wonders.json` (yields on
  its hex, `near` for the hexes beside it, `first` prize, `effects` for its holder) with a 3D builder in
  `wonder_3d.gd`; modules are `data/empire/modules.json` (`yields`, `adjacent` rules, cost) with a model in
  `station_kit.gd`. `system_generate` lists `archetypes` and `regions`.
- **Heroes:** classes, items, traits and XP thresholds in `data/heroes/`; named heroes, starting
  inventory and anomalies in the campaign file.
- **Economy:** `data/empire/` (resources, buildings with `on: [body categories]` or
  `needs: "colony"`, techs with an `era`, eras, megaprojects, `economy.json` tuning); ship
  `strategic.cost`/`build_turns`/`requires_tech`/`upkeep` in unit files; campaign `resources`,
  `relations`, `techs`, system `bodies` with `buildings` and a colony's starting `pop`.
- **Galactic events:** `data/strategic/events.json` (conditions, 2-3 choices with costs, chances and
  effects); a campaign switches them on with `"events": true`.
- **Victory:** a campaign's `victory` block (`eliminate`, `science`, `score`, `peace`).
- **New mission:** `data/missions/<id>.json` (map, enemies, objectives, story triggers with choices,
  rewards, follow-up on failure), plus a square-grid map with `deployment.squad`. `"layouts"` lists the
  kinds of place it can also be drawn as (`"map"` is the hand-made one) and `"places"` their looks
  (`data/tactical/places.json`). Write everything for the hand-made map; the rest is moved to match.

The content test catches broken references (unknown ability, status, map, unit, ...).
Field reference: [docs/architecture.md](docs/architecture.md#content-schema).

## Layout

```
data/                    content only (JSON)
src/core/                data registry, JSON loading
src/tactical/            shared tactical engine: pure logic, no nodes
src/strategic/           galaxy engine: pure logic, no nodes
src/heroes/              hero state, unit building, XP/levels
src/empire/              economy, research and diplomacy rules
src/missions/            mission -> tactical scenario factory, floor plans drawn per mission
src/presentation/        scenes and visuals (read engines, never change rules)
  game.gd, main.tscn     top-level flow: galaxy ⇄ battle
  shared/                hex map view (with fog), fx, starfield, palette, UI kit
  board3d/               shared 2.5D pieces: camera rig, board geometry and lighting
  models/                procedural 3D models from data/models/models.json
  tactical/              battle screen (2D and 3D boards)
  strategic/             galaxy screen (2D and 3D boards)
assets/                  sprites, fonts, audio (one folder + LICENSE per asset pack)
tests/                   headless tests
tools/                   balance simulators, smoke tests
```

See [docs/architecture.md](docs/architecture.md) for how the pieces fit together.

## Builds and exports

Every push runs the **builds** workflow, which exports the game for Linux, Windows, macOS and
the Web (presets in `export_presets.cfg`). Download them from the repository's **Actions** tab:
open the latest *builds* run and scroll to **Artifacts**.

- **Windows**: unzip, run `space-homm.exe`. SmartScreen may warn about an unknown publisher
  ("More info" -> "Run anyway").
- **macOS** (Intel and Apple Silicon): unzip twice to get `space-homm.app`. It isn't notarized,
  so macOS will say it's damaged or from an unidentified developer. Clear the download
  quarantine once in Terminal, then open it normally:

  ```bash
  xattr -dr com.apple.quarantine /path/to/space-homm.app
  ```
- **Linux**: unzip, `chmod +x space-homm.x86_64`, run it.
- **Web**: unzip and serve the folder over HTTP (browsers won't load it from `file://`), e.g.
  `python3 -m http.server` in that folder, then open <http://localhost:8000>. Saves go to the
  browser's storage. It's a single-threaded build, so it also works on hosts like itch.io that
  don't send cross-origin isolation headers.

To export locally: Editor -> Project -> Export (install the 4.5.1 export templates when asked), or
headless: `godot --headless --path . --export-release "Linux"` (also `Windows`, `macOS`, `Web`;
create `build/<platform>/` and an empty `build/.gdignore` first).

Notes:
- Desktop builds use the **Forward+** renderer, the web build **GL Compatibility**.
- The presets include `data/*` as non-resource files so the JSON content ships with the build;
  keep that filter if you add presets.
- macOS builds are universal and ad-hoc signed (needed on Apple Silicon); that's why ETC2/ASTC
  texture import is enabled in the project settings.
