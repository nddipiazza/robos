# Chapter 1 — Your first match and your first edit

In [Chapter 0](00-before-you-start.md) you installed Godot 4.8 and cloned the repository. Now you'll open Godot for the first time, look around the editor, play a match of Starfall Command, and then change the game: you'll make the workers twice as fast and watch the difference.

## What you'll learn

- How to open an existing project in Godot's Project Manager.
- What the main parts of the Godot editor are for.
- How to start a skirmish match in Starfall and play the first few minutes.
- How to read JSON and recognize what JSON-LD adds.
- Where Starfall keeps its unit stats, and how to change one safely on a Git branch.

There's no programming theory in this chapter. The aim is to get comfortable: to know where things are, and to see that changing the game is something you can do today.

## Step 1: Open Starfall in the Project Manager

Open the Godot editor from the download you extracted in [Before you start](00-before-you-start.md#what-you-need-to-install). The first window you see is the **Project Manager**. It lists the Godot projects on your machine, and right now it's probably empty.

A Godot project is simply a folder that contains a file called `project.godot`. That file holds the project's name, which scene to start with, the window size, and other settings. To open Starfall:

1. Click **Import**.
2. Browse to your clone of the repository and choose [`games/robos-rts/project.godot`](../project.godot).
3. Click **Import & Edit**.

The first time you open a project, Godot imports every asset in it: textures, sounds, models and fonts are converted into a format the engine can load quickly. Starfall has a lot of assets, so this can take a few minutes. You'll see a progress bar. Let it finish.

> **Use Godot 4.8.** If the Project Manager warns that the project was made with a different version and offers to convert it, cancel and check which Godot you started. Converting would rewrite files you don't want to change.

## Step 2: A quick tour of the editor

These screenshots show Starfall open in Godot 4.8. Click any screenshot to see it at full size.

### Open a scene and inspect a node

In the **FileSystem** dock at bottom left, expand [`scenes`](../scenes) and double-click [`RTSStart.tscn`](../scenes/RTSStart.tscn). The `res://` prefix in this dock means the folder that contains `project.godot`. You’ll also find game rules in [`scripts/engine`](../scripts/engine), maps and missions in [`scenarios`](../scenarios), and models, sounds and textures in [`assets`](../assets).

The **Scene** dock at top left shows the saved *scene tree*. A **node** is an object in that tree, such as a camera or label. Click the `RTSStart` root node to see its layout properties in the **Inspector** on the right. The middle is the **2D** workspace. You can use the buttons along the top to switch to **3D** or **Script**.

[![Godot’s 2D workspace with RTSStart selected in the Scene dock, the scenes folder expanded in FileSystem, and the node’s layout properties in the Inspector.](images/ch01-editor-scene.jpg)](images/ch01-editor-scene.jpg)

### Read the script attached to the scene

The canvas looks empty because Starfall builds its title screen when the scene starts. Click the scroll icon beside `RTSStart` in the Scene dock to open [`RTSStart.gd`](../scripts/RTSStart.gd) in the **Script** workspace. The methods list sits to the left of the code. Select the second `_ready` in the list to find the scene’s startup function. It calls `_build_background()`, `_build_top_bar()` and `_build_main_page()`.

[![The Script workspace with RTSStart.gd open and its _ready method selected in the methods list.](images/ch01-editor-script.jpg)](images/ch01-editor-script.jpg)

### Run the game and read its output

Click the **Run Project** triangle at top right or press **F5**. Godot opens Starfall’s title screen in the **Game** workspace or in a separate window, depending on your editor settings. The same toolbar has **Run Current Scene** (**F6**), which starts from the open scene, and the square **Stop** button.

While the game runs, choose **Remote** in the Scene dock to see the live scene tree. **Local** takes you back to the scene you’re editing. The **Output** tab below the game shows startup messages and `print()` output. The **Debugger** tab is where you’ll inspect errors and pause at breakpoints later in the book.

[![Starfall’s title screen running in the Game workspace, with the live Remote scene tree to the left and startup messages in Output below.](images/ch01-editor-game.jpg)](images/ch01-editor-game.jpg)

## Step 3: Start a skirmish

Keep Starfall running from the editor tour, or press **F5** to start it again.

Along the top you'll see the game's modes: **CAMPAIGN**, **CO-OP**, **VERSUS**, **CUSTOM** and **REPLAYS**, with **SETTINGS** and **QUIT** on the right. You want a **skirmish**: a single match on one map, you against a computer-controlled opponent.

Click **VERSUS**. The skirmish panel opens, titled "1v1 vs. AI". It has these options:

| Option | Default | What it means |
| --- | --- | --- |
| Your faction | Meridian Guard | Which side you play. |
| AI faction | Meridian Guard | Which side the computer plays. |
| Battlefield | Frontier Hunters | The map. |
| Resource deposits | Unlimited | Whether crystal fields run out. |
| AI difficulty | Normal | How well the computer plays. |
| AI strategy | Balanced | Whether it rushes, builds its economy, and so on. |
| Game speed | 1× | How fast the game clock runs. |

Starfall has three factions. **Meridian Guard** is the human faction, with soldiers, vehicles and buildings that look like a frontier colony. The other two are the **Gnarl Brood**, a swarm of creatures, and the **Aurelian Concord**, an alien civilization. This book uses the Meridian Guard throughout, because its units are the most familiar.

**Frontier Hunters** is a large map with eight possible starting positions. You and the computer each get one.

Leave everything at its defaults, and if you like, set **AI difficulty** to **Easy** so you have time to look around. Then click **Start new match**.

## Step 4: Play the first few minutes

The battle loads and the camera looks down at your base. Here's what you're looking at.

**Your Colony Hub** is the large building in the middle. It's your main base. It trains workers and receives the resources they gather.

**Your Pioneers** are the twelve small units around it. Pioneers are the Meridian Guard's workers. They gather resources and build structures, and they're fragile, so you keep them out of fights. They're already busy: every match starts with your Pioneers walking to the nearest crystal field to mine.

**Crystal** is the blue-green mineral in the fields near your base. It's the main resource; you spend it on units and buildings. (There's a second resource, aether, which you can ignore for now.)

The top-right corner of the screen shows how much crystal you have and your **supply**. Supply is how many units you're allowed to have. Each Pioneer uses one, and your Colony Hub provides fifteen. When you need more, you build more supply buildings.

### Move the camera

- **Arrow keys** or pushing the mouse to the **edge of the screen** scrolls the camera.
- The **mouse wheel** zooms in and out.
- **Hold the middle mouse button and drag** to pan.
- **Backspace** jumps back to your base.

### Select units and give orders

- **Left-click** a unit to select it.
- **Left-drag** to draw a box and select every unit inside it.
- **Right-click** the ground to move the selected units there. Right-click a crystal field with Pioneers selected to send them to mine it. Right-click an enemy to attack it.
- Hold **Shift** while right-clicking to *queue* an order: the units finish what they're doing first, then carry out the new order.

The panel at the bottom of the screen changes depending on what you've selected. On the right side is the **command card**: a grid of buttons for the things the selected units can do, such as Move (M), Stop (S), Hold (H), Attack (A) and Gather (G). The letters are the keyboard shortcuts.

### Train a Pioneer

Click your Colony Hub to select it. Its command card shows **Train Pioneer**. Click it, or press **S**. You start with 50 crystal, which is exactly what one Pioneer costs, so you can train one straight away. A progress bar appears in the bottom panel, and a short while later a new Pioneer walks out and heads for the crystal.

### Look at a unit's stats

Now click one Pioneer on its own. The middle of the bottom panel shows its details: its name, health, and a small table of stats. One of those stats is **Speed**, and for a Pioneer it reads **7.0**. Remember that number. You're about to change it.

### The match menu

Press **F8** to open the match menu. From here you can **Resume**, **Surrender**, open the map editor, or go back to the main menu. **F1** shows a help overlay with all the controls.

Play for as long as you like. When you're ready, close the game window or press the editor's Stop button.

> **Tip:** If the computer opponent is getting the better of you while you explore, play on **Easy**, or just keep the match short. Winning isn't the point of this chapter.

## Step 5: Make a branch for your change

You're about to change a file in the game. Before you do, make a Git branch. A branch is a separate line of work: your changes live on it, and you can switch back to the untouched game whenever you want.

Open a terminal in your clone’s root folder, `~/godot-projects/robos` if you followed the setup, and run the following command.

```sh
git switch -c faster-pioneers
```

That creates a branch called `faster-pioneers` and switches to it. Nothing in your files changes yet. You're just telling Git that what you do next belongs on this branch.

Get into this habit now. Every experiment in this book starts on its own branch.

## Step 6: Find the Pioneer's speed

Starfall loads the base stats of its units and buildings from [`config/units.json`](../config/units.json). You can open this catalog in a text editor and change a stat without changing a script.

### Read a JSON object

**JSON** stands for JavaScript Object Notation. It’s a plain-text format for storing and exchanging data. Here are a few Pioneer fields as plain JSON. [JSON specification](https://www.rfc-editor.org/rfc/rfc8259.html)

```json
{
  "name": "Pioneer",
  "speed": 7.0,
  "is_worker": true,
  "attributes": ["Light", "Biological", "Mechanical"],
  "weapon": {
    "name": "Arc Welder",
    "damage": 5.0
  }
}
```

Braces `{}` hold an **object**, like a dictionary written out as text. Each property has a double-quoted key, a colon and a value. Here, `"Pioneer"` is a string, `7.0` is a number and `true` is a Boolean. Keep the speed unquoted so it stays a number.

Brackets `[]` hold an **array**, an ordered list of values. The Pioneer’s attributes are an array of strings. Its `weapon` property holds a second object, so `weapon.damage` is the value inside that object. Indentation makes this nesting easier to see.

Commas separate properties and array entries. The last item before its closing brace or bracket has no comma. Standard JSON also requires double quotes around strings and keys and has no comment syntax. These rules apply to the rest of the file when you make your edit.

### Read the JSON-LD catalog

**JSON-LD** means JSON for Linked Data. It uses the same JSON syntax and adds keywords that let graph tools identify records and interpret their fields. Here is the shape of the actual catalog, shortened to one unit. The file still ends in `.json`. You can spot JSON-LD by the keywords in its contents. [JSON-LD 1.1](https://www.w3.org/TR/json-ld11/)

```json
{
  "@context": {
    "robos": "https://robos.dev/schema#",
    "@vocab": "https://robos.dev/schema#"
  },
  "@graph": [
    {
      "@id": "urn:robos:starfall:units:pioneer",
      "@type": "robos:RTSUnitDefinition",
      "id": "pioneer",
      "name": "Pioneer",
      "crystal_cost": 50,
      "supply_cost": 1,
      "build_time": 17.0,
      "max_hp": 45.0,
      "speed": 7.0
    }
  ]
}
```

| Field | What it does here |
| --- | --- |
| `@context` | Defines the `robos:` prefix and gives unprefixed keys such as `speed` a vocabulary. A graph tool reads that key as `https://robos.dev/schema#speed`. |
| `@graph` | Holds the catalog’s records. In the actual file, the Pioneer is one of many entries in this array. |
| `@id` | Identifies the Pioneer definition in the graph. |
| `@type` | Classifies it as a unit definition, so the validator can apply the rules for that class. |
| `id` | Gives Starfall a short key. The Meridian Guard faction file says `"worker": "pioneer"`, and the game looks up that key in the unit catalog. |

Open [`games/robos-rts/config/units.json`](../config/units.json) in your text editor and search for `"id": "pioneer"`. In that record, find the numeric `"speed": 7.0` field. It means seven map units per second. The neighboring data also tells you that a Pioneer costs 50 crystal and one supply, takes 17 seconds to train and has 45 health.

JSON supplies the syntax. JSON-LD gives the record an identity and the fields a vocabulary. The separate SHACL schema can then check the values, such as requiring speed to be at least zero. Follow all three layers in [Chapter 9A](09a-kgraph-config.md).

## Step 7: Double it

Change `7.0` to `14.0`:

```json
  "speed": 14.0,
```

Save the file. Keep the comma after `14.0` because another property follows it in the catalog.

Make sure you changed the line inside the Pioneer's entry. Every unit has a `"speed"` line, and the search may have taken you past the Pioneer if you pressed Enter more than once. The lines just above should still say `"radius": 0.85` and `"max_hp": 45.0`.

## Step 8: See the difference

Press **F5** and start a skirmish again, with the same settings as before.

Watch your Pioneers walk out to the crystal field at the start. They're noticeably quicker, and each trip back to the Colony Hub is shorter. Click a single Pioneer and look at its stats: **Speed** now reads **14.0**.

Try a fair test. Select one Pioneer and right-click a spot well away from your base, then count how long it takes to get there. Then do the same in a match on the original speed, which you'll get back in a moment. It should take about half as long.

The computer's Pioneers are faster too. Both sides use the same unit definition, so this edit changes the balance of the match.

That's your first change to an RTS. It was one number, but it's a real change, and you can already see the consequence: faster workers mean faster mining, so both players' economies grow quicker.

You might be wondering how one number in a data file ends up moving a unit on screen. Where is that number read? Who decides which way the Pioneer walks? Why does it walk around the Colony Hub instead of through it? You'll find out, but not by reading Starfall's code yet. It's large, and it's much easier to understand once you've built a small version yourself. In Part II you'll build your own little RTS from an empty project, and then in Part III you'll come back to Starfall and recognize the pieces.

## Step 9: Put it back

When you're done experimenting, see what you changed:

```sh
git status
git diff
```

`git status` should list [`config/units.json`](../config/units.json) as the changed game file. `git diff` shows the exact line, with the old value and the new one.

You have two choices.

**Throw the change away.** Restore the file and go back to the branch you started on:

```sh
git restore games/robos-rts/config/units.json
git switch main
```

**Keep it on its branch.** Commit it, then switch back:

```sh
git commit -am "Make Pioneers twice as fast"
git switch main
```

Either way, you're back on `main` with the original game. If you kept the commit, `git switch faster-pioneers` takes you back to the fast version any time you want.

Stop and rerun the project to load the restored catalog.

## When it goes wrong

**The Project Manager offers to convert or upgrade the project.** You're running a version of Godot other than 4.8. Cancel, close Godot, and start the 4.8 version instead.

**The game opens to a black or grey window.** Make sure your graphics drivers are up to date. Starfall uses Godot's Compatibility renderer, which works on most hardware, but very old drivers can still struggle. The Output panel will usually print an error that explains what went wrong.

**The first import seems stuck.** It's a big project, and the first import really can take several minutes. Watch the progress bar; as long as it moves, let it run. Later launches are much faster, because Godot keeps the imported files in a hidden `.godot` folder inside the project.

**Your Pioneers are no faster.** Check three things:

1. Check that you saved [`config/units.json`](../config/units.json).
2. Search for `"id": "pioneer"` and verify the speed on that record.
3. Stop the running game, press **F5**, and start a fresh skirmish. Starfall reads the catalog at startup.

**The editor shows a JSON error after your edit.** Check that property names are quoted and neighboring fields are separated by commas. Run `git diff` to see exactly what changed.

**`git switch -c` says the branch already exists.** You made it on an earlier try. Use `git switch faster-pioneers` (without `-c`) to go to it.

## Try it yourself

1. Find the **Rifleman** in [`config/units.json`](../config/units.json). It's the Meridian Guard's basic soldier. What's its speed? Is it faster or slower than an unchanged Pioneer?
2. Make Pioneers **cheaper** instead of faster. Train a few in a match and check that your crystal goes down by the new amount.
3. Change the Colony Hub's name to something of your own. Where does the new name show up in the game?

*Hint:* For the Rifleman, search for `"rifleman"` with the quotes. For the cost, look for the line that starts with `"crystal_cost"` in the Pioneer's entry. The Colony Hub's code name is `"colony_hub"`, and the name players see is on its `"name"` line.

Do each one on a branch, and put the file back afterwards.

## Recap and what's next

In this chapter you:

- Imported Starfall into Godot's Project Manager by choosing its [`project.godot`](../project.godot).
- Took a tour of the editor: the FileSystem and Scene docks, the Inspector, the Output and Debugger tabs, and the play buttons.
- Played a skirmish on Frontier Hunters as the Meridian Guard, with Pioneers mining crystal and a Colony Hub training more of them.
- Found the Pioneer's record in the KGraph catalog, doubled its speed on a Git branch, saw the result, and restored the data.

In [Chapter 2](02-gdscript-for-programmers.md) you'll learn the GDScript that reads these definitions and runs the game, including types, functions, signals and the callbacks Godot calls for you.
