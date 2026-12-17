<!--
  Description prête à coller dans le champ "Description" du mod portal Factorio.
  Différence avec le README : les images pointent sur des URLs ABSOLUES
  raw.githubusercontent.com (les chemins relatifs ne fonctionnent pas sur le portail).
  Les URLs supposent que les fichiers docs/*.png sont poussés sur la branche `master`.
  À la prochaine release, mets simplement ce fichier à jour et recolle-le.
-->

A Factorio 2.1 mod that answers one question: **which recipe chain should I build for this item?**

Pick an item or a fluid, choose the recipe of each ingredient, and see what the whole chain takes in and gives back, drawn as a flow diagram. Save the routes you are hesitating between and compare them side by side. Simpler than a full factory planner: there is no solver, you pick each recipe yourself.

Built with overhaul mods in mind, where the same plate can be made in five different ways. Pyanodon TURD choices are followed.

![Flow diagram](https://raw.githubusercontent.com/Kardorio/recipe-planner/master/docs/diagram.png)

## Opening it

- The shortcut bar button, or **Shift + Alt + R**.
- With the cursor over an item, a fluid or a recipe, **Shift + Alt + R** opens the planner on it.

## Building a chain

- **Produce:** pick the target item or fluid.
- Click any node of the diagram to open the recipe picker for it: every recipe that makes the item, its ingredients and by-products, its crafting time, and what still locks it. Pick one and the chain grows by one step. The machine and the fuel are chosen there too.
- A **yellow** node still has recipes to choose from. Right-click a node to mark it as **already produced**: the chain stops there, in every project.
- The **research button** in the title bar also offers the recipes you have not unlocked yet, with the research or TURD choice each one needs.

![Recipe picker](https://raw.githubusercontent.com/Kardorio/recipe-planner/master/docs/picker.png)

## Ratio or rate

- **Ratio** (default): what one craft of the target recipe gives, and what it costs. "8 iron ore and 10 s of stone furnace for 1 plate."
- **Rate**: produce a given amount over a given time, with the number of machines and the power.

## What it shows

- **Inputs**: everything the chain takes in: raw resources, items still to expand, items marked as already produced.
- **Results**: the target and every by-product, which have to leave the factory too. In the diagram they share the right-hand column.
- **Machines**, **electricity** and **fuel**.
- The **research and TURD choices** the chain still needs.

## Projects and variants

- Several **projects** side by side (iron, copper, lead...), each with its own recipe choices.
- **Save as variant** keeps the current route. The **Compare** tab lines every variant up for the same amount, inputs, results and costs in separate blocks, the cheapest value in green. Variants can be reordered, loaded back or deleted.

![Comparison](https://raw.githubusercontent.com/Kardorio/recipe-planner/master/docs/compare.png)

## Pyanodon

TURD choices are read from Pyanodon's own interfaces: recipes swapped out by a choice disappear, replaced machines are not offered, machine bonuses are applied. With the research button on, a recipe that a TURD choice would unlock shows which choice it is.

![Coke in Pyanodon](https://raw.githubusercontent.com/Kardorio/recipe-planner/master/docs/py-coke.png)

## Limits

- No linear solver: loops are cut where they close and shown in red; by-products are listed, never used to feed the chain back.
- Modules and beacons are not taken into account, only the machine base effects and TURD bonuses.

## Notes

- Factorio 2.1.
- English and French.
- Source and issue tracker: [github.com/Kardorio/recipe-planner](https://github.com/Kardorio/recipe-planner)
- MIT license.
