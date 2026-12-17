# Recipe Planner — notes de développement

Mod Factorio 2.1 : on choisit un objet, la recette de chaque ingrédient, et on compare
les chaînes (ressources brutes, sous-produits, machines, énergie, recherches et choix
TURD restants), en diagramme de flux, en arbre ou en tableau comparatif.

Nom du mod `recipe-planner` (le dossier s'appelle `receipt_planner`, le lien de dev
porte le nom du mod). Version dans `info.json`.

## Architecture

- `scripts/index.lua` : index des prototypes (recettes par produit, ressources brutes,
  machines par catégorie, carburants), recalculé à la demande, jamais stocké dans
  `storage`. Filtre le bruit : barils, recyclage, recettes cachées ou sans produit.
- `scripts/chain.lua` : résolution d'une chaîne sans solveur linéaire. Parcours en
  profondeur, boucles coupées sur l'arête de retour, sous-produits affichés mais jamais
  déduits.
- `scripts/turd.lua` : Pyanodon. Lit les interfaces `fp-integration-pyalienlife`
  (bonus de machine, recettes et machines remplacées) et la table
  `__pyalienlife__/prototypes/turd`. Les recettes débloquées par un choix TURD sont
  déjà actives sur la force ; seul le mode « futur » a besoin de la table.
- `scripts/canvas.lua` + `scripts/sankey.lua` : le diagramme est dessiné avec
  LuaRendering sur une surface cachée, filmé par un élément caméra (zoom = échelle
  d'affichage du joueur, 1 px de mise en page = 1/32 de case). Les icônes et boutons
  sont des éléments GUI posés par-dessus, positionnés par marges (marge basse négative
  pour ne prendre aucune hauteur dans le flow vertical).
- `scripts/gui.lua` : fenêtres et événements. État par joueur : plusieurs projets
  (cible, mode ratio ou débit, choix de recettes, variantes), les marques « déjà
  produit » étant communes à tous. En mode ratio, la quantité est celle d'un cycle de
  la recette de la cible.

## Pièges

- En 2.1, une recette a plusieurs catégories (`categories`), un carburant plusieurs
  catégories (`fuel_categories`), et les probabilités de produit s'appellent
  `independent_probability` / `shared_probability`.
- Une capture `game.take_screenshot` montre l'état de **fin de tick** : agir sur un
  tick, capturer sur un tick suivant.

## Tests

`tests/visual.py` charge le mod dans le Factorio **autonome** du mod todo
(`../todo/.tools/factorio-standalone`, jamais le client Steam), lance
`tests/visual.lua` (contrôles chiffrés + captures dans `tests/visual-output/`).
Avec Py : `RP_VISUAL_LUA=tests/visual_py.lua RP_EXTRA_MODS="<zips Py>"`. Le client
autonome est en 2.1.24 : prendre pyalienlife 3.1.8 et pyalternativeenergy 3.2.11, les
versions suivantes exigent un jeu plus récent.
